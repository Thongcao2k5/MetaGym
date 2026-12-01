import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import express from 'express';
import jwt from 'jsonwebtoken';

import { createPaymentsRouter, createVnpayCallbacksRouter } from '../src/modules/payments/payments.routes.js';

const SECRET = 'payments-voucher-loyalty-secret-32chars';
const MEMBER_ID = '11111111-1111-4111-8111-111111111111';
const PLAN_ID = '22222222-2222-4222-8222-222222222222';
const PROMO_VOUCHER_ID = '33333333-3333-4333-8333-333333333333';
const LOYALTY_REDEMPTION_ID = '44444444-4444-4444-8444-444444444444';
const EXPIRED_LOYALTY_ID = '55555555-5555-4555-8555-555555555555';

function tokenFor(id, role) {
  return jwt.sign({ role, sessionVersion: 0 }, SECRET, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

function createCheckoutMemoryDb() {
  const plan = {
    id: PLAN_ID,
    name: 'Gói 3 Tháng',
    price: 1500000,
    duration_days: 90,
    status: 'ACTIVE',
    sales_start_at: null,
    sales_end_at: null,
  };
  const vouchers = [
    {
      id: PROMO_VOUCHER_ID,
      code: 'PROMO200',
      title: 'Giảm 200K gói Gym',
      discount_type: 'FIXED_AMOUNT',
      discount_value: 200000,
      max_discount_amount: null,
      apply_scope: 'GYM_PLAN',
      target_member_scope: 'ALL',
      plan_ids: null,
      min_order_amount: 500000,
      max_total_uses: 50,
      max_uses_per_member: 3,
      used_count: 0,
      starts_at: new Date(Date.now() - 60_000).toISOString(),
      ends_at: new Date(Date.now() + 86_400_000).toISOString(),
      status: 'ACTIVE',
    },
  ];
  const loyaltyRedemptions = [
    {
      id: LOYALTY_REDEMPTION_ID,
      member_id: MEMBER_ID,
      voucher_code: 'MG-LOY100',
      title_snapshot: 'Voucher Meta Points 100K',
      category_snapshot: 'VOUCHER',
      discount_amount_snapshot: 100000,
      status: 'UNUSED',
      expires_at: new Date(Date.now() + 86_400_000).toISOString(),
      used_at: null,
    },
    {
      id: EXPIRED_LOYALTY_ID,
      member_id: MEMBER_ID,
      voucher_code: 'MG-EXPIRED',
      title_snapshot: 'Voucher hết hạn',
      category_snapshot: 'VOUCHER',
      discount_amount_snapshot: 100000,
      status: 'UNUSED',
      expires_at: new Date(Date.now() - 86_400_000).toISOString(),
      used_at: null,
    },
  ];
  const loyaltyAccounts = new Map([
    [MEMBER_ID, { member_id: MEMBER_ID, available_points: 500, tier_points: 500 }],
  ]);
  const loyaltyTransactions = [];
  const voucherRedemptions = [];
  const payments = [];
  const memberships = [];

  const runQuery = async (sql, args = []) => {
    const q = sql.replace(/\s+/g, ' ').trim();
    if (
      q === 'BEGIN' ||
      q === 'COMMIT' ||
      q === 'ROLLBACK' ||
      q.startsWith('SELECT pg_advisory_xact_lock')
    ) {
      return { rows: [], rowCount: 0 };
    }
    if (q.startsWith('SELECT u.id,') && q.includes('FROM users u')) {
      return args[0] === MEMBER_ID
        ? { rows: [{ id: MEMBER_ID, role: 'MEMBER', status: 'ACTIVE', session_version: 0 }], rowCount: 1 }
        : { rows: [], rowCount: 0 };
    }
    if (q.startsWith('SELECT id FROM users WHERE id = $1')) {
      return args[0] === MEMBER_ID ? { rows: [{ id: MEMBER_ID }], rowCount: 1 } : { rows: [], rowCount: 0 };
    }
    if (q.includes('FROM membership_plans WHERE id = $1')) {
      return args[0] === plan.id ? { rows: [plan], rowCount: 1 } : { rows: [], rowCount: 0 };
    }
    if (q.startsWith('WITH business_day AS')) {
      const today = '2026-11-30';
      const duration = Number(args[1] ?? 30);
      const endDate = new Date(Date.UTC(2026, 10, 30 + duration - 1)).toISOString().slice(0, 10);
      return {
        rows: [{ today, start_date: today, end_date: endDate, renewal_membership_id: null }],
        rowCount: 1,
      };
    }
    if (q.startsWith('SELECT * FROM vouchers WHERE upper(code) = $1')) {
      const code = String(args[0] ?? '').toUpperCase();
      const found = vouchers.find((v) => v.code.toUpperCase() === code);
      return { rows: found ? [found] : [], rowCount: found ? 1 : 0 };
    }
    if (q.startsWith('SELECT id, voucher_code, title_snapshot') && q.includes('FROM loyalty_redemptions')) {
      const [memberId, code] = args;
      const found = loyaltyRedemptions.find(
        (r) => r.member_id === memberId && r.voucher_code.toUpperCase() === String(code).toUpperCase(),
      );
      return { rows: found ? [found] : [], rowCount: found ? 1 : 0 };
    }
    if (q.startsWith("SELECT 1 FROM payments WHERE member_id = $1 AND status = 'SUCCESS'")) {
      const found = payments.some((p) => p.member_id === args[0] && p.status === 'SUCCESS');
      return { rows: found ? [{ '?column?': 1 }] : [], rowCount: found ? 1 : 0 };
    }
    if (q.startsWith('SELECT count(*)::int AS count FROM voucher_redemptions')) {
      const [voucherId, memberId] = args;
      const count = voucherRedemptions.filter(
        (r) => r.voucher_id === voucherId && r.member_id === memberId && r.status !== 'RELEASED',
      ).length;
      return { rows: [{ count }], rowCount: 1 };
    }
    if (q.startsWith("SELECT 1 FROM payments WHERE loyalty_redemption_id = $1 AND status = 'PENDING'")) {
      const found = payments.some(
        (p) => p.loyalty_redemption_id === args[0] && p.status === 'PENDING',
      );
      return { rows: found ? [{ '?column?': 1 }] : [], rowCount: found ? 1 : 0 };
    }
    if (q.startsWith('SELECT * FROM payments WHERE created_by = $1 AND idempotency_key = $2')) {
      const found = payments.filter((p) => p.created_by === args[0] && p.idempotency_key === args[1]);
      return { rows: found, rowCount: found.length };
    }
    if (q.startsWith("SELECT 1 FROM payments WHERE member_id = $1 AND method = $2 AND status = 'PENDING'")) {
      const found = payments.filter(
        (p) => p.member_id === args[0] && p.method === args[1] && p.status === 'PENDING',
      );
      return { rows: found, rowCount: found.length };
    }
    if (q.startsWith('SELECT * FROM payments WHERE id = $1')) {
      const found = payments.filter((p) => p.id === args[0]);
      return { rows: found, rowCount: found.length };
    }
    if (q.startsWith('SELECT * FROM payments WHERE transaction_code = $1 AND method = $2')) {
      const found = payments.filter((p) => p.transaction_code === args[0] && p.method === args[1]);
      return { rows: found, rowCount: found.length };
    }
    if (q.startsWith('INSERT INTO payments')) {
      const isPromo = q.includes('voucher_id');
      const isLoyalty = q.includes('loyalty_redemption_id');
      const row = {
        id: args[0],
        member_id: args[1],
        plan_id: args[2],
        plan_name_snapshot: args[3],
        duration_days_snapshot: args[4],
        amount: args[5],
        method: args[6],
        status: 'PENDING',
        transaction_code: args[7],
        idempotency_key: args[8],
        request_hash: args[9],
        created_by: args[1],
        voucher_id: isPromo ? args[10] : null,
        voucher_code_snapshot: isPromo ? args[11] : isLoyalty ? args[10] : null,
        original_amount: isPromo ? args[12] : isLoyalty ? args[11] : args[5],
        discount_amount: isPromo ? args[13] : isLoyalty ? args[12] : 0,
        loyalty_redemption_id: isLoyalty ? args[13] : null,
        loyalty_discount_amount: isLoyalty ? args[12] : 0,
        renewed_membership_id: null,
        vnpay_checkout_url: null,
        confirmed_at: null,
        created_at: new Date().toISOString(),
      };
      payments.push(row);
      return { rows: [row], rowCount: 1 };
    }
    if (q.startsWith('INSERT INTO voucher_redemptions')) {
      voucherRedemptions.push({
        id: args[0],
        voucher_id: args[1],
        voucher_code_snapshot: args[2],
        member_id: args[3],
        payment_id: args[4],
        original_amount: args[5],
        discount_amount: args[6],
        final_amount: args[7],
        status: 'RESERVED',
      });
      return { rows: [], rowCount: 1 };
    }
    if (q.startsWith('UPDATE vouchers SET used_count = used_count + 1')) {
      const v = vouchers.find((x) => x.id === args[0]);
      if (v) v.used_count += 1;
      return { rows: [], rowCount: v ? 1 : 0 };
    }
    if (q.startsWith("UPDATE payments SET status = 'SUCCESS'")) {
      const p = payments.find((x) => x.id === args[0] && x.status === 'PENDING');
      if (!p) return { rows: [], rowCount: 0 };
      p.status = 'SUCCESS';
      p.confirmed_at = new Date().toISOString();
      return { rows: [p], rowCount: 1 };
    }
    if (q.startsWith('UPDATE payments SET vnpay_checkout_url') || q.startsWith('UPDATE payments SET status = \'FAILED\'')) {
      return { rows: [], rowCount: 1 };
    }
    if (q.startsWith("UPDATE member_memberships SET status = 'EXPIRED'")) {
      return { rows: [], rowCount: 0 };
    }
    if (q.startsWith('INSERT INTO member_memberships')) {
      const row = {
        id: args[0],
        member_id: args[1],
        plan_id: args[2],
        source_payment_id: args[3],
        start_date: args[4],
        end_date: '2027-02-27',
        status: args[6],
      };
      memberships.push(row);
      return { rows: [row], rowCount: 1 };
    }
    if (q.startsWith('SELECT m.id, m.member_id, m.plan_id, m.source_payment_id')) {
      const m = memberships.find((x) => x.source_payment_id === args[0] || x.id === args[1]);
      return { rows: m ? [{ ...m, plan_name_snapshot: plan.name }] : [], rowCount: m ? 1 : 0 };
    }
    if (q.startsWith('SELECT id, coach_id FROM coach_member_relationships') || q.startsWith('UPDATE coach_member_relationships')) {
      return { rows: [], rowCount: 0 };
    }
    if (q.startsWith("UPDATE loyalty_redemptions SET status = 'USED'")) {
      const [id, memberId] = args;
      const r = loyaltyRedemptions.find((x) => x.id === id && x.member_id === memberId && x.status === 'UNUSED');
      if (r) {
        r.status = 'USED';
        r.used_at = new Date().toISOString();
      }
      return { rows: r ? [{ id: r.id }] : [], rowCount: r ? 1 : 0 };
    }
    if (q.startsWith('SELECT id FROM loyalty_point_transactions') && q.includes("reference_type = 'MEMBERSHIP_PAYMENT'")) {
      const [memberId, refId] = args;
      const found = loyaltyTransactions.filter(
        (t) => t.member_id === memberId && t.reference_type === 'MEMBERSHIP_PAYMENT' && t.reference_id === refId,
      );
      return { rows: found, rowCount: found.length };
    }
    if (q.startsWith('INSERT INTO loyalty_accounts')) {
      if (!loyaltyAccounts.has(args[0])) {
        loyaltyAccounts.set(args[0], { member_id: args[0], available_points: 0, tier_points: 0 });
      }
      return { rows: [], rowCount: 1 };
    }
    if (q.startsWith('SELECT member_id, available_points, tier_points FROM loyalty_accounts')) {
      const row = loyaltyAccounts.get(args[0]);
      return { rows: row ? [row] : [], rowCount: row ? 1 : 0 };
    }
    if (q.startsWith('UPDATE loyalty_accounts SET available_points = available_points + $2')) {
      const acc = loyaltyAccounts.get(args[0]);
      if (acc) {
        acc.available_points += Number(args[1]);
        acc.tier_points += Number(args[1]);
      }
      return { rows: [], rowCount: acc ? 1 : 0 };
    }
    if (q.startsWith('INSERT INTO loyalty_point_transactions')) {
      loyaltyTransactions.push({
        id: args[0],
        member_id: args[1],
        tx_type: 'EARN',
        points_delta: Number(args[2]),
        reference_type: 'MEMBERSHIP_PAYMENT',
        reference_id: args[5],
      });
      return { rows: [], rowCount: 1 };
    }
    if (q.startsWith('INSERT INTO notifications') || q.includes('FROM notifications') || q.includes('notification_preferences')) {
      return { rows: [], rowCount: 0 };
    }
    return { rows: [], rowCount: 0 };
  };

  return {
    vouchers,
    loyaltyRedemptions,
    loyaltyAccounts,
    loyaltyTransactions,
    voucherRedemptions,
    payments,
    memberships,
    query: runQuery,
    async connect() {
      return {
        query: runQuery,
        release() {},
      };
    },
  };
}

async function startPaymentsServer({ vnpay } = {}) {
  const db = createCheckoutMemoryDb();
  const app = express();
  app.use(express.json());
  app.use('/api/v1/callbacks/vnpay', createVnpayCallbacksRouter({ database: db, vnpay }));
  app.use(
    '/api/v1',
    createPaymentsRouter({
      database: db,
      jwtSecret: SECRET,
      allowMockPayments: true,
      vnpay,
    }),
  );
  const server = await new Promise((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });
  const baseUrl = `http://127.0.0.1:${server.address().port}/api/v1`;
  return {
    db,
    baseUrl,
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}

test('payments quote and checkout work without voucher and award loyalty points once on confirm & duplicate confirm', async (t) => {
  const { db, baseUrl, close } = await startPaymentsServer();
  t.after(close);
  const headers = {
    Authorization: `Bearer ${tokenFor(MEMBER_ID, 'MEMBER')}`,
    'Content-Type': 'application/json',
  };

  const quoteRes = await fetch(`${baseUrl}/membership-plans/${PLAN_ID}/quote`, { headers });
  assert.equal(quoteRes.status, 200);
  const quoteJson = await quoteRes.json();
  assert.equal(quoteJson.data.price, 1500000);
  assert.equal(quoteJson.data.discountAmount, undefined);

  const createRes = await fetch(`${baseUrl}/payments`, {
    method: 'POST',
    headers: { ...headers, 'idempotency-key': 'idem-no-voucher-1' },
    body: JSON.stringify({ planId: PLAN_ID, method: 'MOCK_QR' }),
  });
  assert.equal(createRes.status, 201);
  const created = (await createRes.json()).data;
  assert.equal(created.amount, 1500000);

  const confirm1 = await fetch(`${baseUrl}/payments/${created.id}/mock-confirmations`, {
    method: 'POST',
    headers,
  });
  assert.equal(confirm1.status, 200);
  assert.equal((await confirm1.json()).data.payment.status, 'SUCCESS');
  assert.equal(db.loyaltyAccounts.get(MEMBER_ID).available_points, 750);
  assert.equal(db.loyaltyTransactions.length, 1);

  // Duplicate confirm does NOT award loyalty points twice
  const confirm2 = await fetch(`${baseUrl}/payments/${created.id}/mock-confirmations`, {
    method: 'POST',
    headers,
  });
  assert.equal(confirm2.status, 200);
  assert.equal(db.loyaltyAccounts.get(MEMBER_ID).available_points, 750);
  assert.equal(db.loyaltyTransactions.length, 1);
});

test('payments support 0040 promo voucher and keep gateway checkout amount consistent', async (t) => {
  let capturedGatewayRow = null;
  const mockVnpay = {
    checkoutUrl(row) {
      capturedGatewayRow = row;
      return `https://sandbox.vnpayment.vn/pay?amount=${Number(row.amount) * 100}`;
    },
    verifyCallback() {
      return null;
    },
  };
  const { db, baseUrl, close } = await startPaymentsServer({ vnpay: mockVnpay });
  t.after(close);
  const headers = {
    Authorization: `Bearer ${tokenFor(MEMBER_ID, 'MEMBER')}`,
    'Content-Type': 'application/json',
  };

  const quoteRes = await fetch(`${baseUrl}/membership-plans/${PLAN_ID}/quote?voucherCode=promo200`, { headers });
  assert.equal(quoteRes.status, 200);
  const quoteData = (await quoteRes.json()).data;
  assert.equal(quoteData.originalPrice, 1500000);
  assert.equal(quoteData.discountAmount, 200000);
  assert.equal(quoteData.price, 1300000);
  assert.equal(quoteData.voucher.code, 'PROMO200');

  const createRes = await fetch(`${baseUrl}/payments`, {
    method: 'POST',
    headers: { ...headers, 'idempotency-key': 'idem-promo-1' },
    body: JSON.stringify({ planId: PLAN_ID, method: 'VNPAY', voucherCode: 'promo200' }),
  });
  assert.equal(createRes.status, 201);
  const payment = (await createRes.json()).data;
  assert.equal(payment.amount, 1300000);
  assert.equal(payment.discountAmount, 200000);
  assert.equal(payment.voucherCode, 'PROMO200');
  assert.equal(Number(capturedGatewayRow.amount), 1300000);
  assert.equal(db.voucherRedemptions.length, 1);
  assert.equal(db.vouchers[0].used_count, 1);

  // Rejects unknown/invalid code cleanly
  const badQuote = await fetch(`${baseUrl}/membership-plans/${PLAN_ID}/quote?voucherCode=NOPE999`, { headers });
  assert.equal(badQuote.status, 422);
});

test('payments apply loyalty voucher, block duplicate PENDING use with 409 VOUCHER_IN_USE, and mark USED once on confirm', async (t) => {
  const { db, baseUrl, close } = await startPaymentsServer();
  t.after(close);
  const headers = {
    Authorization: `Bearer ${tokenFor(MEMBER_ID, 'MEMBER')}`,
    'Content-Type': 'application/json',
  };

  // Expired loyalty code is rejected
  const expiredRes = await fetch(`${baseUrl}/membership-plans/${PLAN_ID}/quote?voucherCode=mg-expired`, { headers });
  assert.equal(expiredRes.status, 422);

  // Valid loyalty code quotes discounted price
  const quoteRes = await fetch(`${baseUrl}/membership-plans/${PLAN_ID}/quote?voucherCode=mg-loy100`, { headers });
  assert.equal(quoteRes.status, 200);
  const quoteData = (await quoteRes.json()).data;
  assert.equal(quoteData.price, 1400000);
  assert.equal(quoteData.discountAmount, 100000);
  assert.equal(quoteData.voucher.source, 'LOYALTY');

  const createRes = await fetch(`${baseUrl}/payments`, {
    method: 'POST',
    headers: { ...headers, 'idempotency-key': 'idem-loyalty-1' },
    body: JSON.stringify({ planId: PLAN_ID, method: 'MOCK_QR', voucherCode: 'MG-LOY100' }),
  });
  assert.equal(createRes.status, 201);
  const payment = (await createRes.json()).data;
  assert.equal(payment.amount, 1400000);
  assert.equal(payment.discountAmount, 100000);

  // Second concurrent payment trying the same PENDING loyalty voucher is blocked with 409 VOUCHER_IN_USE
  const dupUse = await fetch(`${baseUrl}/payments`, {
    method: 'POST',
    headers: { ...headers, 'idempotency-key': 'idem-loyalty-2' },
    body: JSON.stringify({ planId: PLAN_ID, method: 'MOCK_QR', voucherCode: 'MG-LOY100' }),
  });
  assert.equal(dupUse.status, 409);
  assert.equal((await dupUse.json()).error.code, 'VOUCHER_IN_USE');

  // Confirm consumes loyalty voucher (USED) and awards points once
  const confirm = await fetch(`${baseUrl}/payments/${payment.id}/mock-confirmations`, {
    method: 'POST',
    headers,
  });
  assert.equal(confirm.status, 200);
  assert.equal(db.loyaltyRedemptions[0].status, 'USED');
  assert.equal(db.loyaltyAccounts.get(MEMBER_ID).available_points, 750);

  // Already-used loyalty voucher cannot be reused
  const reusedQuote = await fetch(`${baseUrl}/membership-plans/${PLAN_ID}/quote?voucherCode=MG-LOY100`, { headers });
  assert.equal(reusedQuote.status, 422);
});

test('payments confirmation rejects with 409 VOUCHER_ALREADY_USED if reserved voucher was mutated outside UNUSED', async (t) => {
  const { db, baseUrl, close } = await startPaymentsServer();
  t.after(close);
  const headers = {
    Authorization: `Bearer ${tokenFor(MEMBER_ID, 'MEMBER')}`,
    'Content-Type': 'application/json',
  };

  const createRes = await fetch(`${baseUrl}/payments`, {
    method: 'POST',
    headers: { ...headers, 'idempotency-key': 'idem-loyalty-race-1' },
    body: JSON.stringify({ planId: PLAN_ID, method: 'MOCK_QR', voucherCode: 'MG-LOY100' }),
  });
  assert.equal(createRes.status, 201);
  const payment = (await createRes.json()).data;

  db.loyaltyRedemptions[0].status = 'USED';
  const confirm = await fetch(`${baseUrl}/payments/${payment.id}/mock-confirmations`, {
    method: 'POST',
    headers,
  });
  assert.equal(confirm.status, 409);
  assert.equal((await confirm.json()).error.code, 'VOUCHER_ALREADY_USED');
});
