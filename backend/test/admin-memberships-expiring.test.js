import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import jwt from 'jsonwebtoken';

import { createPaymentsRouter } from '../src/modules/payments/payments.routes.js';

const adminId = '11111111-1111-4111-8111-111111111111';
const memberId = '22222222-2222-4222-8222-222222222222';
const secret = 'admin-memberships-expiring-secret-32c';

async function createTestServer({ role = 'ADMIN' } = {}) {
  const queries = [];
  const database = {
    async query(sql, args = []) {
      queries.push({ sql, args });
      if (sql.includes('FROM users u')) {
        return { rows: [{ id: adminId, role, status: 'ACTIVE', session_version: 0 }] };
      }
      if (sql.includes('SELECT count(*)::int AS count')) {
        return { rows: [{ count: 1 }] };
      }
      if (sql.includes('expiring_in_7_days_count')) {
        return {
          rows: [{
            active_count: 10,
            expiring_in_3_days_count: 2,
            expiring_in_7_days_count: 4,
            expiring_in_14_days_count: 6,
            scheduled_count: 1,
          }],
        };
      }
      if (sql.includes('FROM member_memberships m')) {
        return {
          rows: [{
            id: '33333333-3333-4333-8333-333333333333',
            member_id: memberId,
            member_name: 'Nguyễn Văn A',
            member_email: 'a@metagym.vn',
            member_phone: '0909111222',
            plan_id: '44444444-4444-4444-8444-444444444444',
            source_payment_id: '55555555-5555-4555-8555-555555555555',
            plan_name_snapshot: 'Gói Gym 30 ngày',
            amount: '650000',
            start_date: '2026-11-01',
            end_date: '2026-11-30',
            status: 'ACTIVE',
            days_remaining: 1,
            has_scheduled_renewal: false,
            activated_at: '2026-11-01T00:00:00.000Z',
            expired_at: null,
          }],
        };
      }
      throw new Error(`Unexpected query: ${sql}`);
    },
  };

  const app = express();
  app.use(express.json());
  app.use('/api/v1', createPaymentsRouter({ database, jwtSecret: secret }));

  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  const { port } = server.address();
  const bearer = jwt.sign({ role, sessionVersion: 0 }, secret, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: adminId,
    expiresIn: 600,
  });

  return {
    baseUrl: `http://127.0.0.1:${port}/api/v1`,
    bearer,
    queries,
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}

test('GET /admin/memberships supports expiringWithinDays, sort, phone search, and returns summary + daysRemaining', async () => {
  const srv = await createTestServer({ role: 'ADMIN' });
  try {
    const res = await fetch(
      `${srv.baseUrl}/admin/memberships?expiringWithinDays=7&search=0909&page=1&pageSize=10`,
      { headers: { authorization: `Bearer ${srv.bearer}` } },
    );
    assert.equal(res.status, 200);
    const body = await res.json();

    assert.equal(body.data.length, 1);
    assert.equal(body.data[0].memberName, 'Nguyễn Văn A');
    assert.equal(body.data[0].memberPhone, '0909111222');
    assert.equal(body.data[0].amount, 650000);
    assert.equal(body.data[0].daysRemaining, 1);
    assert.equal(body.data[0].hasScheduledRenewal, false);
    assert.deepEqual(body.summary, {
      activeCount: 10,
      expiringIn3DaysCount: 2,
      expiringIn7DaysCount: 4,
      expiringIn14DaysCount: 6,
      scheduledCount: 1,
    });

    const listQuery = srv.queries.find((q) => q.sql.includes('ORDER BY'));
    assert.ok(listQuery);
    assert.equal(listQuery.sql.includes("m.status = 'ACTIVE'"), true);
    assert.equal(listQuery.sql.includes("Asia/Ho_Chi_Minh"), true);
    assert.equal(listQuery.sql.includes('COALESCE(u.phone'), true);
    assert.equal(listQuery.sql.includes('ORDER BY m.end_date ASC'), true);
    assert.equal(listQuery.args[0], 7);
    assert.equal(listQuery.args[1], '%0909%');

    // Empty expiringWithinDays query param must not coerce to 0
    srv.queries.length = 0;
    const emptyRes = await fetch(
      `${srv.baseUrl}/admin/memberships?expiringWithinDays=&sort=`,
      { headers: { authorization: `Bearer ${srv.bearer}` } },
    );
    assert.equal(emptyRes.status, 200);
    const emptyListQuery = srv.queries.find((q) => q.sql.includes('ORDER BY'));
    assert.equal(emptyListQuery.sql.includes('ORDER BY m.start_date DESC'), true);
    assert.equal(emptyListQuery.sql.includes('m.end_date <='), false);

    // Expiring today (0) is valid
    srv.queries.length = 0;
    const todayRes = await fetch(
      `${srv.baseUrl}/admin/memberships?expiringWithinDays=0`,
      { headers: { authorization: `Bearer ${srv.bearer}` } },
    );
    assert.equal(todayRes.status, 200);
    const todayListQuery = srv.queries.find((q) => q.sql.includes('ORDER BY'));
    assert.equal(todayListQuery.args[0], 0);

    // Out of bounds expiringWithinDays returns 422
    const badRes = await fetch(
      `${srv.baseUrl}/admin/memberships?expiringWithinDays=120`,
      { headers: { authorization: `Bearer ${srv.bearer}` } },
    );
    assert.equal(badRes.status, 422);
  } finally {
    await srv.close();
  }
});

test('GET /admin/memberships rejects non-ADMIN callers with 403', async () => {
  const srv = await createTestServer({ role: 'MEMBER' });
  try {
    const res = await fetch(`${srv.baseUrl}/admin/memberships?expiringWithinDays=7`, {
      headers: { authorization: `Bearer ${srv.bearer}` },
    });
    assert.equal(res.status, 403);
  } finally {
    await srv.close();
  }
});
