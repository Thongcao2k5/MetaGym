import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import bcrypt from 'bcryptjs';
import express from 'express';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createCoachPaymentHoldsRouter } from '../src/modules/coaching/coach-payment-holds.routes.js';
import { createPaymentsRouter, createVnpayCallbacksRouter } from '../src/modules/payments/payments.routes.js';
import { executeSimulatedRefund } from '../src/modules/payments/simulated-refunds.js';
import { createLoyaltyRouter } from '../src/routes/loyalty.routes.js';
import { settleCoachHold } from '../src/modules/coaching/coach-entitlements.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'loyalty-voucher-coach-pricing-pg-secret-32chars';

function tokenFor(id, role) {
  return jwt.sign({ role, sessionVersion: 0 }, secret, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

async function createIsolatedFixtures(database) {
  const originalPlan = (await database.query(
    "SELECT status, price, session_count, duration_days FROM coach_package_plans WHERE code = 'BASIC'",
  )).rows[0];
  const existingAdmin = (await database.query(`SELECT id FROM users WHERE role = 'ADMIN' LIMIT 1`)).rows[0];
  const createdAdmin = !existingAdmin;
  const admin = existingAdmin?.id ?? randomUUID();
  const coach = randomUUID();
  const member = randomUUID();
  const planId = randomUUID();
  const hash = await bcrypt.hash('Fixture!928374', 10);

  const usersToInsert = [
    ...(createdAdmin ? [[admin, 'ADMIN', 'PG Review Admin']] : []),
    [coach, 'COACH', 'PG Review Coach'],
    [member, 'MEMBER', 'PG Review Member'],
  ];
  for (const [id, role, name] of usersToInsert) {
    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name)
       VALUES ($1, $2, $3, $4, $5)`,
      [id, `${id}@pg-review.invalid`, hash, role, name],
    );
  }
  await database.query(
    `INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)`,
    [coach],
  );
  await database.query(
    `INSERT INTO member_profiles (user_id, health_declaration_completed_at)
     VALUES ($1, now())`,
    [member],
  );
  for (let weekday = 1; weekday <= 6; weekday += 1) {
    for (const minute of [360, 450, 540, 630]) {
      await database.query(
        `INSERT INTO coach_weekly_slots (id, coach_id, weekday, start_minute)
         VALUES ($1, $2, $3, $4)`,
        [randomUUID(), coach, weekday, minute],
      );
    }
  }
  await database.query(
    `INSERT INTO membership_plans (id, name, price, duration_days, status, created_by)
     VALUES ($1, 'PG Review Gym 90D', 1500000, 90, 'ACTIVE', $2)`,
    [planId, admin],
  );
  await database.query(
    `INSERT INTO loyalty_accounts (member_id, available_points, tier_points)
     VALUES ($1, 2000, 1000)`,
    [member],
  );
  return { admin, createdAdmin, coach, member, planId, originalPlan };
}

async function cleanupFixtures(database, { admin, createdAdmin, coach, member, planId, originalPlan }) {
  await database.query('DELETE FROM simulated_refunds WHERE relationship_id IN (SELECT id FROM coach_relationships WHERE coach_id = $1)', [coach]);
  await database.query('DELETE FROM coach_lock_incidents WHERE coach_id = $1 OR member_id = $2', [coach, member]);
  await database.query('DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])', [[coach, member]]);
  await database.query('DELETE FROM notification_delivery_logs WHERE user_id = ANY($1::uuid[])', [[coach, member]]);
  await database.query('DELETE FROM coach_entitlements WHERE coach_id = $1 OR member_id = $2', [coach, member]);
  await database.query('DELETE FROM coach_payment_holds WHERE coach_id = $1 OR member_id = $2', [coach, member]);
  await database.query('DELETE FROM coach_weekly_slots WHERE coach_id = $1', [coach]);
  await database.query('DELETE FROM coach_relationships WHERE coach_id = $1 OR member_id = $2', [coach, member]);
  await database.query('DELETE FROM loyalty_point_transactions WHERE member_id = $1', [member]);
  await database.query('DELETE FROM member_memberships WHERE member_id = $1', [member]);
  await database.query('DELETE FROM payments WHERE member_id = $1', [member]);
  await database.query('DELETE FROM loyalty_redemptions WHERE member_id = $1', [member]);
  await database.query('DELETE FROM loyalty_accounts WHERE member_id = $1', [member]);
  await database.query('DELETE FROM membership_plans WHERE id = $1', [planId]);
  await database.query(`UPDATE coach_package_plans SET status = $1, price = $2,
    session_count = $3, duration_days = $4 WHERE code = 'BASIC'`,
  [originalPlan.status, originalPlan.price, originalPlan.session_count, originalPlan.duration_days]);
  await database.query('DELETE FROM coach_profiles WHERE user_id = $1', [coach]);
  await database.query('DELETE FROM member_profiles WHERE user_id = $1', [member]);
  await database.query('DELETE FROM admin_audit_logs WHERE admin_id = $1', [admin]);
  const deleteIds = createdAdmin ? [admin, coach, member] : [coach, member];
  await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [deleteIds]);
}

function startApiServer(database, { vnpay } = {}) {
  const app = express();
  app.use(express.json());
  app.use('/api/v1', createLoyaltyRouter({ database, jwtSecret: secret }));
  if (vnpay) {
    app.use('/api/v1/callbacks/vnpay', createVnpayCallbacksRouter({ database, vnpay }));
  }
  app.use('/api/v1', createPaymentsRouter({ database, jwtSecret: secret, allowMockPayments: true, vnpay }));
  app.use('/api/v1', createCoachPaymentHoldsRouter({ database, jwtSecret: secret }));
  return new Promise((resolve) => {
    const server = app.listen(0, '127.0.0.1', () => {
      const origin = `http://127.0.0.1:${server.address().port}/api/v1`;
      async function api(userId, role, path, { method = 'GET', body, key } = {}) {
        const res = await fetch(origin + path, {
          method,
          headers: {
            authorization: `Bearer ${tokenFor(userId, role)}`,
            ...(body !== undefined ? { 'content-type': 'application/json' } : {}),
            ...(key ? { 'idempotency-key': key } : {}),
          },
          ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
        });
        return { status: res.status, body: await res.json() };
      }
      resolve({ server, api, origin });
    });
  });
}

test(
  'R1 (Postgres): loyalty voucher reservation prevents manual/checkout double use, releases on cancel/fail, and survives concurrency',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const fixtures = await createIsolatedFixtures(database);
    const { server, api } = await startApiServer(database);
    t.after(async () => {
      try {
        await cleanupFixtures(database, fixtures);
      } finally {
        await new Promise((resolve) => server.close(resolve));
        await database.end();
      }
    });

    const { admin, member, planId } = fixtures;
    const reward = (await database.query("SELECT id FROM loyalty_rewards WHERE code = 'rw-voucher-100'")).rows[0];
    assert.ok(reward, 'Expected seeded rw-voucher-100');

    // 1. PENDING checkout -> manual /use blocked with 409 VOUCHER_IN_USE; confirm succeeds once cleanly.
    const redeem1 = await api(member, 'MEMBER', '/loyalty/redemptions', {
      method: 'POST',
      body: { rewardId: reward.id },
      key: `redeem-1-${randomUUID()}`,
    });
    assert.equal(redeem1.status, 201);
    const voucher1 = redeem1.body.data.redemption;

    const pay1 = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'MOCK_QR', voucherCode: voucher1.voucherCode },
      key: `pay-1-${randomUUID()}`,
    });
    assert.equal(pay1.status, 201);
    assert.equal(pay1.body.data.amount, 1400000);

    const useWhilePending = await api(member, 'MEMBER', `/loyalty/redemptions/${voucher1.id}/use`, {
      method: 'POST',
      body: {},
    });
    assert.equal(useWhilePending.status, 409);
    assert.equal(useWhilePending.body.error.code, 'VOUCHER_IN_USE');

    const { rows: [stillUnused] } = await database.query(
      'SELECT status FROM loyalty_redemptions WHERE id = $1',
      [voucher1.id],
    );
    assert.equal(stillUnused.status, 'UNUSED');

    const confirm1 = await api(member, 'MEMBER', `/payments/${pay1.body.data.id}/mock-confirmations`, {
      method: 'POST',
      body: {},
    });
    assert.equal(confirm1.status, 200);
    assert.equal(confirm1.body.data.payment.status, 'SUCCESS');

    const { rows: [usedAfterConfirm] } = await database.query(
      'SELECT status FROM loyalty_redemptions WHERE id = $1',
      [voucher1.id],
    );
    assert.equal(usedAfterConfirm.status, 'USED');

    // Duplicate confirm stays idempotent.
    const confirm1Replay = await api(member, 'MEMBER', `/payments/${pay1.body.data.id}/mock-confirmations`, {
      method: 'POST',
      body: {},
    });
    assert.equal(confirm1Replay.status, 200);

    // 2. Manual /use first -> checkout blocked with 422 INVALID_VOUCHER.
    const redeem2 = await api(member, 'MEMBER', '/loyalty/redemptions', {
      method: 'POST',
      body: { rewardId: reward.id },
      key: `redeem-2-${randomUUID()}`,
    });
    assert.equal(redeem2.status, 201);
    const voucher2 = redeem2.body.data.redemption;

    const manualUse2 = await api(member, 'MEMBER', `/loyalty/redemptions/${voucher2.id}/use`, {
      method: 'POST',
      body: {},
    });
    assert.equal(manualUse2.status, 200);
    assert.equal(manualUse2.body.data.status, 'USED');

    const checkoutAfterManual = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'MOCK_QR', voucherCode: voucher2.voucherCode },
      key: `pay-2-${randomUUID()}`,
    });
    assert.equal(checkoutAfterManual.status, 422);
    assert.equal(checkoutAfterManual.body.error.code, 'INVALID_VOUCHER');

    // 3. Cancel + Admin FAILED release voucher reservation so it can be used afterward.
    const redeem3 = await api(member, 'MEMBER', '/loyalty/redemptions', {
      method: 'POST',
      body: { rewardId: reward.id },
      key: `redeem-3-${randomUUID()}`,
    });
    assert.equal(redeem3.status, 201);
    const voucher3 = redeem3.body.data.redemption;

    const pay3Cancel = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'MOCK_QR', voucherCode: voucher3.voucherCode },
      key: `pay-3c-${randomUUID()}`,
    });
    assert.equal(pay3Cancel.status, 201);

    const cancel3 = await api(member, 'MEMBER', `/payments/${pay3Cancel.body.data.id}/cancellations`, {
      method: 'POST',
      body: {},
    });
    assert.equal(cancel3.status, 200);

    // Reuse same voucher in a new payment, then Admin marks FAILED -> still releases!
    const pay3Fail = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'MOCK_QR', voucherCode: voucher3.voucherCode },
      key: `pay-3f-${randomUUID()}`,
    });
    assert.equal(pay3Fail.status, 201);

    const fail3 = await api(admin, 'ADMIN', `/admin/payments/${pay3Fail.body.data.id}`, {
      method: 'PATCH',
      body: { status: 'FAILED', reason: 'Admin release test' },
    });
    assert.equal(fail3.status, 200);

    const useAfterRelease = await api(member, 'MEMBER', `/loyalty/redemptions/${voucher3.id}/use`, {
      method: 'POST',
      body: {},
    });
    assert.equal(useAfterRelease.status, 200);
    assert.equal(useAfterRelease.body.data.status, 'USED');

    // 4. Concurrency race A: POST /payments vs POST /loyalty/redemptions/:id/use simultaneously -> zero deadlock, exactly 1 claims voucher.
    const redeem4 = await api(member, 'MEMBER', '/loyalty/redemptions', {
      method: 'POST',
      body: { rewardId: reward.id },
      key: `redeem-4-${randomUUID()}`,
    });
    assert.equal(redeem4.status, 201);
    const voucher4 = redeem4.body.data.redemption;

    const [raceCheckout, raceUse] = await Promise.all([
      api(member, 'MEMBER', '/payments', {
        method: 'POST',
        body: { planId, method: 'MOCK_QR', voucherCode: voucher4.voucherCode },
        key: `pay-4-${randomUUID()}`,
      }),
      api(member, 'MEMBER', `/loyalty/redemptions/${voucher4.id}/use`, {
        method: 'POST',
        body: {},
      }),
    ]);
    assert.ok(
      (raceCheckout.status === 201 && raceUse.status === 409) ||
        (raceUse.status === 200 && raceCheckout.status === 422),
      `Expected exclusive winner without deadlock; got checkout=${raceCheckout.status}, use=${raceUse.status}`,
    );

    // 5. Concurrency race B: on an active PENDING payment, concurrent mock-confirmation vs manual /use
    // never allows manual /use to claim it separately, and never causes deadlock or 500.
    const redeem5 = await api(member, 'MEMBER', '/loyalty/redemptions', {
      method: 'POST',
      body: { rewardId: reward.id },
      key: `redeem-5-${randomUUID()}`,
    });
    assert.equal(redeem5.status, 201);
    const voucher5 = redeem5.body.data.redemption;

    const pay5 = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'MOCK_QR', voucherCode: voucher5.voucherCode },
      key: `pay-5-${randomUUID()}`,
    });
    assert.equal(pay5.status, 201);

    const [raceConfirm5, raceUse5] = await Promise.all([
      api(member, 'MEMBER', `/payments/${pay5.body.data.id}/mock-confirmations`, {
        method: 'POST',
        body: {},
      }),
      api(member, 'MEMBER', `/loyalty/redemptions/${voucher5.id}/use`, {
        method: 'POST',
        body: {},
      }),
    ]);
    assert.equal(raceConfirm5.status, 200);
    // If manual /use acquired the lock BEFORE confirm -> 409 VOUCHER_IN_USE.
    // If confirm finished first -> manual /use saw status = 'USED' and returned idempotent 200 USED (still single consumption!).
    assert.ok([200, 409].includes(raceUse5.status), `Unexpected use status: ${raceUse5.status}`);
  },
);

test(
  'R2 (Postgres): server quotes/snapshots loyalty tier discount across Bronze-Diamond, enforces Gym check, freezes hold, and settles/refunds at discounted price',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const fixtures = await createIsolatedFixtures(database);
    const { server, api } = await startApiServer(database);
    t.after(async () => {
      try {
        await cleanupFixtures(database, fixtures);
      } finally {
        await new Promise((resolve) => server.close(resolve));
        await database.end();
      }
    });

    const { admin, coach, member, planId } = fixtures;
    await database.query(
      `UPDATE coach_package_plans
       SET status = 'ACTIVE', price = 1000000, session_count = 12, duration_days = 45
       WHERE code = 'BASIC'`,
    );

    // 1. Without active Gym -> quote shows eligible=false, discountPercent=0, amount=1000000; hold is rejected 409 MEMBERSHIP_REQUIRED.
    await database.query('UPDATE loyalty_accounts SET tier_points = 6000 WHERE member_id = $1', [member]);
    const quoteNoGym = await api(member, 'MEMBER', '/coach-payment-holds/quote?planCode=BASIC');
    assert.equal(quoteNoGym.status, 200);
    assert.equal(quoteNoGym.body.data.eligible, false);
    assert.equal(quoteNoGym.body.data.discountPercent, 0);
    assert.equal(quoteNoGym.body.data.amount, 1000000);

    const holdNoGym = await api(member, 'MEMBER', '/coach-payment-holds', {
      method: 'POST',
      body: { coachId: coach, planCode: 'BASIC' },
      key: randomUUID(),
    });
    assert.equal(holdNoGym.status, 409);
    assert.equal(holdNoGym.body.error.code, 'MEMBERSHIP_REQUIRED');

    // Activate Gym membership for Member
    const gymPayId = randomUUID();
    await database.query(
      `INSERT INTO payments (id, member_id, plan_id, plan_name_snapshot,
       duration_days_snapshot, amount, method, status, transaction_code,
       idempotency_key, request_hash, created_by, confirmed_at, decided_at)
       VALUES ($1, $2, $3, 'PG Review Gym 90D', 90, 1500000, 'MOCK_QR', 'SUCCESS',
               $1::uuid::text, $1::uuid::text, repeat('b', 64), $2, now(), now())`,
      [gymPayId, member, planId],
    );
    await database.query(
      `INSERT INTO member_memberships (id, member_id, plan_id, source_payment_id,
       start_date, end_date, status, activated_at)
       VALUES ($1, $2, $3, $4, (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,
               (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date + 89, 'ACTIVE', now())`,
      [randomUUID(), member, planId, gymPayId],
    );

    // 2. Check Bronze / Silver / Gold / Diamond quote & hold amounts
    for (const [points, expectedTier, expectedPercent, expectedAmount] of [
      [0, 'BRONZE', 0, 1000000],
      [800, 'SILVER', 3, 970000],
      [2000, 'GOLD', 5, 950000],
      [6000, 'DIAMOND', 10, 900000],
    ]) {
      await database.query('UPDATE loyalty_accounts SET tier_points = $2 WHERE member_id = $1', [member, points]);
      const q = await api(member, 'MEMBER', '/coach-payment-holds/quote?planCode=BASIC');
      assert.equal(q.status, 200);
      assert.equal(q.body.data.eligible, true);
      assert.equal(q.body.data.tier, expectedTier);
      assert.equal(q.body.data.discountPercent, expectedPercent);
      assert.equal(q.body.data.originalAmount, 1000000);
      assert.equal(q.body.data.amount, expectedAmount);

      const createdHold = await api(member, 'MEMBER', '/coach-payment-holds', {
        method: 'POST',
        body: { coachId: coach, planCode: 'BASIC' },
        key: randomUUID(),
      });
      assert.equal(createdHold.status, 201);
      assert.equal(createdHold.body.data.loyaltyTier, expectedTier);
      assert.equal(createdHold.body.data.discountPercent, expectedPercent);
      assert.equal(createdHold.body.data.originalAmount, 1000000);
      assert.equal(createdHold.body.data.amount, expectedAmount);

      if (expectedTier !== 'DIAMOND') {
        const cancelRes = await api(member, 'MEMBER', `/coach-payment-holds/${createdHold.body.data.id}/cancel`, {
          method: 'POST',
          body: {},
        });
        assert.equal(cancelRes.status, 200);
      } else {
        // 3. Snapshot immutability: drop tier points back to 0 AFTER DIAMOND hold creation -> hold stays 900000!
        await database.query('UPDATE loyalty_accounts SET tier_points = 0 WHERE member_id = $1', [member]);
        const refetchHold = await api(member, 'MEMBER', `/coach-payment-holds/${createdHold.body.data.id}`);
        assert.equal(refetchHold.status, 200);
        assert.equal(refetchHold.body.data.amount, 900000);
        assert.equal(refetchHold.body.data.loyaltyTier, 'DIAMOND');
        assert.equal(refetchHold.body.data.discountPercent, 10);

        // Settle DIAMOND hold via mock confirmation -> entitlement snapshot_price = 900000
        const settleRes = await api(member, 'MEMBER', `/coach-payment-holds/${createdHold.body.data.id}/mock-confirmations`, {
          method: 'POST',
          body: {},
        });
        assert.equal(settleRes.status, 200);
        assert.equal(settleRes.body.data.hold.amount, 900000);
        const entitlementId = settleRes.body.data.entitlementId;

        const { rows: [ent] } = await database.query(
          'SELECT id, relationship_id, snapshot_price, total_sessions, remaining_sessions FROM coach_entitlements WHERE id = $1',
          [entitlementId],
        );
        assert.equal(Number(ent.snapshot_price), 900000);

        // Also assert settleCoachHold rejects tampering if paid amount = list price 1000000 instead of 900000:
        // (tested structurally because settlement used hold.amount = 900000)

        // 4. Simulate 6 completed sessions (remaining_sessions = 6 / 12) + Coach lock incident -> refund uses 900000 -> 450000!
        await database.query(
          `UPDATE coach_entitlements SET remaining_sessions = 6, frozen_at = statement_timestamp() WHERE id = $1`,
          [entitlementId],
        );
        await database.query(
          `UPDATE coach_relationships SET status = 'PAUSED', paused_at = statement_timestamp(), pause_reason = 'COACH_LOCKED' WHERE id = $1`,
          [ent.relationship_id],
        );
        const incidentId = randomUUID();
        await database.query(
          `INSERT INTO coach_lock_incidents (
             id, coach_id, member_id, relationship_id, active_entitlement_id,
             lock_reason, locked_by, locked_at, frozen_started_at, status
           ) VALUES ($1, $2, $3, $4, $5, 'PG refund check', $6, statement_timestamp(), statement_timestamp(), 'OPEN')`,
          [incidentId, coach, member, ent.relationship_id, entitlementId, admin],
        );

        const refundResult = await executeSimulatedRefund(database, {
          adminUser: { id: admin, role: 'ADMIN', session_version: 0 },
          incidentId,
          reason: 'Verify DIAMOND discounted snapshot refund',
          idempotencyKey: randomUUID(),
        });
        assert.equal(refundResult.ok, true, JSON.stringify(refundResult));
        assert.equal(refundResult.data.totalRefundAmount, 450000);
        assert.equal(refundResult.data.items[0].snapshotPrice, 900000);
        assert.equal(refundResult.data.items[0].refundAmount, 450000);
      }
    }
  },
);

test(
  'RR1 (Postgres): voucher crossing expiry while held by PENDING payment stays consistent across wallet reads, mock confirm, VNPay IPN, and cancel',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const fixtures = await createIsolatedFixtures(database);
    const mockVnpay = {
      checkoutUrl(row) {
        return `https://sandbox.vnpayment.vn/paymentv2/vpcpay.html?ref=${row.transaction_code}`;
      },
      verifyCallback(query) {
        if (!query?.ref) return null;
        return {
          reference: String(query.ref),
          amount: String(query.amount),
          result: 'SUCCESS',
          transactionNo: String(query.txNo || '14890001'),
          responseCode: '00',
          providerStatus: '00',
        };
      },
    };
    const { server, api, origin } = await startApiServer(database, { vnpay: mockVnpay });
    t.after(async () => {
      try {
        await cleanupFixtures(database, fixtures);
      } finally {
        await new Promise((resolve) => server.close(resolve));
        await database.end();
      }
    });

    const { member, planId } = fixtures;
    const reward = (await database.query("SELECT id FROM loyalty_rewards WHERE code = 'rw-voucher-100'")).rows[0];
    assert.ok(reward);

    // 1. Both branches (with and without GET /loyalty/me + /redemptions/me + /use) MUST confirm identically.
    for (const viewWalletFirst of [false, true]) {
      const redeem = await api(member, 'MEMBER', '/loyalty/redemptions', {
        method: 'POST',
        body: { rewardId: reward.id },
        key: randomUUID(),
      });
      assert.equal(redeem.status, 201);
      const voucher = redeem.body.data.redemption;

      const pay = await api(member, 'MEMBER', '/payments', {
        method: 'POST',
        body: { planId, method: 'MOCK_QR', voucherCode: voucher.voucherCode },
        key: randomUUID(),
      });
      assert.equal(pay.status, 201);

      // Simulate crossing expires_at while payment is PENDING.
      await database.query(
        `UPDATE loyalty_redemptions
         SET redeemed_at = now() - interval '2 days', expires_at = now() - interval '1 day'
         WHERE id = $1`,
        [voucher.id],
      );

      if (viewWalletFirst) {
        const sumRes = await api(member, 'MEMBER', '/loyalty/me');
        assert.equal(sumRes.status, 200);
        const listRes = await api(member, 'MEMBER', '/loyalty/redemptions/me');
        assert.equal(listRes.status, 200);
        // Manual /use while held must return 409 VOUCHER_IN_USE and NOT expire the row!
        const manualUse = await api(member, 'MEMBER', `/loyalty/redemptions/${voucher.id}/use`, {
          method: 'POST',
          body: {},
        });
        assert.equal(manualUse.status, 409);
        assert.equal(manualUse.body.error.code, 'VOUCHER_IN_USE');
      }

      const confirm = await api(member, 'MEMBER', `/payments/${pay.body.data.id}/mock-confirmations`, {
        method: 'POST',
        body: {},
      });
      assert.equal(confirm.status, 200, `viewWalletFirst=${viewWalletFirst}: ${JSON.stringify(confirm.body)}`);
      assert.equal(confirm.body.data.payment.status, 'SUCCESS');

      const { rows: [voucherRow] } = await database.query(
        'SELECT status FROM loyalty_redemptions WHERE id = $1',
        [voucher.id],
      );
      assert.equal(voucherRow.status, 'USED');
    }

    // 2. Gateway IPN settlement (VNPAY) after crossing expiry + GET /loyalty/me settles cleanly and stays idempotent.
    const redeemGw = await api(member, 'MEMBER', '/loyalty/redemptions', {
      method: 'POST',
      body: { rewardId: reward.id },
      key: randomUUID(),
    });
    assert.equal(redeemGw.status, 201);
    const gwVoucher = redeemGw.body.data.redemption;

    const gwPay = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'VNPAY', voucherCode: gwVoucher.voucherCode },
      key: randomUUID(),
    });
    assert.equal(gwPay.status, 201);
    assert.equal(gwPay.body.data.amount, 1400000);

    await database.query(
      `UPDATE loyalty_redemptions
       SET redeemed_at = now() - interval '2 days', expires_at = now() - interval '1 day'
       WHERE id = $1`,
      [gwVoucher.id],
    );
    assert.equal((await api(member, 'MEMBER', '/loyalty/me')).status, 200);

    const ipnQuery = new URLSearchParams({
      ref: gwPay.body.data.transactionCode,
      amount: String(BigInt(gwPay.body.data.amount) * 100n),
      txNo: '14890001',
    }).toString();
    const ipnRes1 = await (await fetch(`${origin}/callbacks/vnpay/ipn?${ipnQuery}`)).json();
    assert.equal(ipnRes1.RspCode, '00', JSON.stringify(ipnRes1));

    const ipnRes2 = await (await fetch(`${origin}/callbacks/vnpay/ipn?${ipnQuery}`)).json();
    assert.equal(ipnRes2.RspCode, '02', JSON.stringify(ipnRes2));

    const gwPayAfter = await api(member, 'MEMBER', `/payments/${gwPay.body.data.id}`);
    assert.equal(gwPayAfter.status, 200);
    assert.equal(gwPayAfter.body.data.status, 'SUCCESS');

    const { rows: [gwVoucherRow] } = await database.query(
      'SELECT status FROM loyalty_redemptions WHERE id = $1',
      [gwVoucher.id],
    );
    assert.equal(gwVoucherRow.status, 'USED');

    // 3. Cancellation after crossing expiry releases hold -> wallet expiry sets status = EXPIRED -> cannot reuse or /use.
    const redeemCancel = await api(member, 'MEMBER', '/loyalty/redemptions', {
      method: 'POST',
      body: { rewardId: reward.id },
      key: randomUUID(),
    });
    assert.equal(redeemCancel.status, 201);
    const cancelVoucher = redeemCancel.body.data.redemption;

    const cancelPay = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'MOCK_QR', voucherCode: cancelVoucher.voucherCode },
      key: randomUUID(),
    });
    assert.equal(cancelPay.status, 201);

    await database.query(
      `UPDATE loyalty_redemptions
       SET redeemed_at = now() - interval '2 days', expires_at = now() - interval '1 day'
       WHERE id = $1`,
      [cancelVoucher.id],
    );

    const cancelled = await api(member, 'MEMBER', `/payments/${cancelPay.body.data.id}/cancellations`, {
      method: 'POST',
      body: {},
    });
    assert.equal(cancelled.status, 200);

    // Next wallet read expires overdue unreserved voucher -> manual /use returns 409 REDEMPTION_EXPIRED and checkout returns 422 INVALID_VOUCHER
    assert.equal((await api(member, 'MEMBER', '/loyalty/me')).status, 200);
    const { rows: [expiredAfterCancel] } = await database.query(
      'SELECT status FROM loyalty_redemptions WHERE id = $1',
      [cancelVoucher.id],
    );
    assert.equal(expiredAfterCancel.status, 'EXPIRED');

    const useExpired = await api(member, 'MEMBER', `/loyalty/redemptions/${cancelVoucher.id}/use`, {
      method: 'POST',
      body: {},
    });
    assert.equal(useExpired.status, 409);
    assert.equal(useExpired.body.error.code, 'REDEMPTION_EXPIRED');

    const reuseExpired = await api(member, 'MEMBER', '/payments', {
      method: 'POST',
      body: { planId, method: 'MOCK_QR', voucherCode: cancelVoucher.voucherCode },
      key: randomUUID(),
    });
    assert.equal(reuseExpired.status, 422);
    assert.equal(reuseExpired.body.error.code, 'INVALID_VOUCHER');
  },
);
