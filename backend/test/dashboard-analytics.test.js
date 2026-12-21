import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import jwt from 'jsonwebtoken';

import { createDashboardRouter } from '../src/modules/system/dashboard.routes.js';

const adminId = '11111111-1111-4111-8111-111111111111';
const secret = 'dashboard-analytics-test-secret-32c';

test('GET /admin/dashboard includes structured analytics for Tiers 2-4 without exposing raw UUIDs or private fields', async (t) => {
  const database = {
    async query(sql) {
      if (sql.includes('FROM users u')) {
        return { rows: [{ id: adminId, role: 'ADMIN', status: 'ACTIVE', session_version: 0 }] };
      }
      if (sql.includes('UPDATE coach_termination_requests')) {
        return { rows: [] };
      }
      if (sql.includes('GROUP BY role, status')) {
        return { rows: [{ role: 'MEMBER', status: 'ACTIVE', count: 50 }] };
      }
      if (sql.includes('FROM member_memberships')) {
        return { rows: [{ count: 35 }] };
      }
      if (sql.includes('FROM gym_visits')) {
        return { rows: [{ count: 12 }] };
      }
      if (sql.includes('FROM coach_relationships') && sql.includes('GROUP BY status')) {
        return { rows: [{ status: 'ACTIVE', pause_reason: null, count: 10 }] };
      }
      if (sql.includes('FROM coach_lock_incidents') && sql.includes('GROUP BY member_choice')) {
        return { rows: [] };
      }
      if (sql.includes('FROM coach_termination_requests')) {
        return { rows: [{ count: 0 }] };
      }
      if (sql.includes('FROM public.payments p') && sql.includes('GROUP BY p.method')) {
        return {
          rows: [
            { method: 'VNPAY', count: 4, amount: '8400000' },
            { method: 'FRONT_DESK', count: 3, amount: '3100000' },
          ],
        };
      }
      if (sql.includes('combined_pkgs')) {
        return {
          rows: [
            { name: 'Gói Pro 6 Tháng', kind: 'GYM', sales_count: 3, revenue: '7800000' },
            { name: 'Tiêu chuẩn (20 buổi)', kind: 'COACH', sales_count: 1, revenue: '4500000' },
          ],
        };
      }
      if (sql.includes('FROM public.gym_visits v') && sql.includes('GROUP BY v.visit_day')) {
        return {
          rows: [{ day: '2026-11-29', count: 12 }],
        };
      }
      if (sql.includes('FROM public.gym_visits v') && sql.includes('GROUP BY hour')) {
        return {
          rows: [
            { hour: 7, count: 5 },
            { hour: 18, count: 19 },
          ],
        };
      }
      if (sql.includes('FROM public.coach_profiles cp')) {
        return {
          rows: [
            {
              full_name: 'Trần Bảo Ngọc',
              specialties: ['Giảm mỡ', 'Body Recomposition'],
              used_slots: 5,
              open_holds: 1,
              completed_sessions: 8,
              period_revenue: '6200000',
            },
          ],
        };
      }
      if (sql.includes('recent_tx')) {
        return {
          rows: [
            {
              member_name: 'Nguyễn Trung Hậu',
              kind: 'GYM',
              label: 'Gói Pro 6 Tháng',
              method: 'FRONT_DESK',
              amount: '2600000',
              transaction_code: 'MG-001',
              occurred_at: '2026-11-29T08:00:00Z',
            },
          ],
        };
      }
      if (sql.includes('FROM public.member_memberships mm')) {
        return {
          rows: [
            {
              member_name: 'Đỗ Phương Thảo',
              plan_name: 'Gói Cơ Bản 1 Tháng',
              end_date: '2026-11-30',
              days_left: 1,
            },
          ],
        };
      }
      return { rows: [] };
    },
  };

  const app = express();
  app.use('/api/v1', createDashboardRouter({ database, jwtSecret: secret }));
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));

  const bearer = jwt.sign({ role: 'ADMIN', sessionVersion: 0 }, secret, {
    subject: adminId,
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    expiresIn: 60,
  });

  const response = await fetch(`http://127.0.0.1:${server.address().port}/api/v1/admin/dashboard?from=2026-11-01&to=2026-11-29`, {
    headers: { authorization: `Bearer ${bearer}` },
  });
  const body = await response.json();
  assert.equal(response.status, 200);
  const { analytics } = body.data;

  assert.equal(analytics.paymentMethods.length, 2);
  assert.equal(analytics.paymentMethods[0].amount, 8400000);
  assert.equal(analytics.topPackages[1].kind, 'COACH');
  assert.equal(analytics.checkinsByDay.length, 14);
  assert.equal(analytics.checkinsByDay[13].day, '2026-11-29');
  assert.equal(analytics.checkinsByDay[13].count, 12);

  assert.equal(analytics.checkinsByHour.length, 6);
  assert.equal(analytics.checkinsByHour.find((b) => b.key === '05-08').count, 5);
  assert.equal(analytics.checkinsByHour.find((b) => b.key === '17-20').count, 19);

  assert.deepEqual(analytics.coachCapacity[0], {
    fullName: 'Trần Bảo Ngọc',
    specialties: ['Giảm mỡ', 'Body Recomposition'],
    usedSlots: 6,
    openHoldCount: 1,
    completedSessions: 8,
    periodRevenue: 6200000,
  });

  assert.equal(analytics.recentTransactions[0].memberName, 'Nguyễn Trung Hậu');
  assert.equal(analytics.recentTransactions[0].amount, 2600000);
  assert.equal(analytics.expiringMemberships[0].daysLeft, 1);
});
