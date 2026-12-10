import assert from 'node:assert/strict';
import { randomInt, randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';
import {
  buildVietQrPayload,
  crc16CcittFalse,
  createVietqrFromEnv,
  extractTransferCode,
} from '../src/config/vietqr.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const jwtSecret = 'vietqr-integration-jwt-secret-32-characters';
const webhookApiKey = 'sepay-test-webhook-secret-key-32-chars';

test('buildVietQrPayload produces valid EMVCo NAPAS 247 string with CRC-16', () => {
  const payload = buildVietQrPayload({
    bankBin: '970422',
    accountNumber: '0389123456',
    amount: 2000,
    transferContent: 'MG1A2B3C4D5E',
  });
  assert.ok(payload.startsWith('000201010212'));
  assert.ok(payload.includes('A000000727'));
  assert.ok(payload.includes('970422'));
  assert.ok(payload.includes('0389123456'));
  assert.ok(payload.includes('QRIBFTTA'));
  assert.ok(payload.includes('5303704'));
  assert.ok(payload.includes('54042000'));
  assert.ok(payload.includes('5802VN'));
  assert.ok(payload.includes('MG1A2B3C4D5E'));

  const bodyWithoutCrc = payload.slice(0, -4);
  const crc = payload.slice(-4);
  assert.equal(crc, crc16CcittFalse(bodyWithoutCrc));
});

test('extractTransferCode matches standard and whitespace-normalized bank memos', () => {
  assert.equal(extractTransferCode('MBVCB.12345.MG1A2B3C4D5E.CT tu MB', 'MG'), 'MG1A2B3C4D5E');
  assert.equal(extractTransferCode('Chuyen khoan mg 1a2b 3c4d 5e', 'MG'), 'MG1A2B3C4D5E');
  assert.equal(extractTransferCode('Khong co ma hop le', 'MG'), null);
});

test('createVietqrFromEnv validates credentials and SePay webhook authentication', () => {
  assert.equal(createVietqrFromEnv({}), undefined);
  assert.throws(() => createVietqrFromEnv({ VIETQR_BANK_BIN: '123', VIETQR_ACCOUNT_NUMBER: '12345', VIETQR_ACCOUNT_NAME: 'META GYM' }));

  const cfg = createVietqrFromEnv({
    VIETQR_BANK_BIN: '970422',
    VIETQR_BANK_CODE: 'MB',
    VIETQR_BANK_NAME: 'MB Bank',
    VIETQR_ACCOUNT_NUMBER: '0389123456',
    VIETQR_ACCOUNT_NAME: 'CONG TY TNHH META GYM',
    SEPAY_WEBHOOK_API_KEY: webhookApiKey,
  });
  assert.equal(cfg.authenticateWebhook(`Apikey ${webhookApiKey}`), true);
  assert.equal(cfg.authenticateWebhook(`Bearer ${webhookApiKey}`), true);
  assert.equal(cfg.authenticateWebhook('Apikey wrong-key'), false);
  assert.equal(cfg.authenticateWebhook(undefined), false);

  assert.deepEqual(
    cfg.parseSepayWebhook({ id: 99, transferType: 'out', transferAmount: 2000, content: 'MG1A2B3C4D5E' }),
    { ignored: true, reason: 'NON_INCOMING_TRANSFER' },
  );
  assert.deepEqual(
    cfg.parseSepayWebhook({ id: 99, transferType: 'in', transferAmount: 2000, accountNumber: '999999', content: 'MG1A2B3C4D5E' }),
    { ignored: true, reason: 'ACCOUNT_MISMATCH' },
  );
});

test('VietQR creates in-app QR, settles once via SePay webhook, and supports cancellation', { skip: !databaseUrl }, async (t) => {
  const database = new pg.Pool({ connectionString: databaseUrl });
  const vietqr = createVietqrFromEnv({
    VIETQR_BANK_BIN: '970422',
    VIETQR_BANK_CODE: 'MB',
    VIETQR_BANK_NAME: 'MB Bank',
    VIETQR_ACCOUNT_NUMBER: '0389123456',
    VIETQR_ACCOUNT_NAME: 'CONG TY TNHH META GYM',
    VIETQR_TRANSFER_PREFIX: 'MG',
    SEPAY_WEBHOOK_API_KEY: webhookApiKey,
  });

  const server = createApp({
    database,
    jwtSecret,
    vietqr,
    preferredPaymentGateway: 'VIETQR',
  }).listen(0);
  t.after(() => new Promise((resolve) => server.close(resolve)));

  const api = `http://127.0.0.1:${server.address().port}/api/v1`;
  const [admin, member, plan] = Array.from({ length: 3 }, () => randomUUID());
  const insertedAdmin = await database.query(
    `INSERT INTO users (id, email, password_hash, role, full_name)
     VALUES ($1, $2, 'hash', 'ADMIN', 'Admin') ON CONFLICT DO NOTHING RETURNING id`,
    [admin, `${admin}@example.com`],
  );
  t.after(async () => {
    try {
      await database.query('DELETE FROM member_memberships WHERE member_id = $1', [member]);
      await database.query('DELETE FROM payments WHERE member_id = $1', [member]);
      await database.query('DELETE FROM membership_plans WHERE id = $1', [plan]);
      await database.query('DELETE FROM coach_notifications WHERE user_id IN ($1, $2)', [admin, member]);
      await database.query('DELETE FROM users WHERE id = $1', [member]);
      if (insertedAdmin.rowCount > 0) {
        await database.query('DELETE FROM users WHERE id = $1', [admin]);
      }
    } finally {
      await database.end();
    }
  });

  await database.query(
    `INSERT INTO users (id, email, password_hash, role, full_name)
     VALUES ($1, $2, 'hash', 'MEMBER', 'VietQR Member')`,
    [member, `${member}@example.com`],
  );
  await database.query(
    `INSERT INTO membership_plans (id, name, duration_days, price, status, created_by)
     VALUES ($1, $2, 30, 2000, 'ACTIVE',
       (SELECT id FROM users WHERE role = 'ADMIN' LIMIT 1))`,
    [plan, `Gói VietQR 2K ${randomInt(1000, 9999)}`],
  );

  const token = jwt.sign(
    { role: 'MEMBER', sessionVersion: 0 },
    jwtSecret,
    {
      algorithm: 'HS256',
      audience: 'meta-gym-clients',
      issuer: 'meta-gym-api',
      subject: member,
      expiresIn: 300,
    },
  );
  const authHeaders = {
    Authorization: `Bearer ${token}`,
    'Content-Type': 'application/json',
  };

  // 1. Create VietQR payment
  const createRes = await fetch(`${api}/payments`, {
    method: 'POST',
    headers: { ...authHeaders, 'Idempotency-Key': `vqr-${randomUUID()}` },
    body: JSON.stringify({ planId: plan, method: 'VIETQR' }),
  });
  assert.equal(createRes.status, 201);
  const { data: created } = await createRes.json();
  assert.equal(created.method, 'VIETQR');
  assert.equal(created.status, 'PENDING');
  assert.ok(created.qrPayload.includes('A000000727'));
  assert.equal(created.bankTransfer.bankBin, '970422');
  assert.equal(created.bankTransfer.bankCode, 'MB');
  assert.equal(created.bankTransfer.accountNumber, '0389123456');
  assert.equal(created.bankTransfer.transferContent, created.transactionCode);

  // 2. Duplicate pending VIETQR blocked with 409
  const dupRes = await fetch(`${api}/payments`, {
    method: 'POST',
    headers: { ...authHeaders, 'Idempotency-Key': `vqr-${randomUUID()}` },
    body: JSON.stringify({ planId: plan, method: 'VIETQR' }),
  });
  assert.equal(dupRes.status, 409);

  // 3. Unauthorized SePay webhook rejected with 401
  const badAuth = await fetch(`${api}/payments/sepay/webhook`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: 'Apikey invalid' },
    body: JSON.stringify({
      id: 1001,
      transferType: 'in',
      transferAmount: 2000,
      accountNumber: '0389123456',
      content: `Chuyen khoan ${created.bankTransfer.transferContent}`,
    }),
  });
  assert.equal(badAuth.status, 401);

  // 4. Underpaid webhook ignored, payment remains PENDING
  const underpaid = await fetch(`${api}/payments/sepay/webhook`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Apikey ${webhookApiKey}` },
    body: JSON.stringify({
      id: 1002,
      transferType: 'in',
      transferAmount: 1000,
      accountNumber: '0389123456',
      content: `Chuyen khoan ${created.bankTransfer.transferContent}`,
    }),
  });
  assert.equal(underpaid.status, 200);
  const underpaidBody = await underpaid.json();
  assert.equal(underpaidBody.ignored, true);

  // 5. Valid SePay webhook confirms payment and activates 1 membership
  const settle = await fetch(`${api}/payments/sepay/webhook`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Apikey ${webhookApiKey}` },
    body: JSON.stringify({
      id: 1003,
      gateway: 'MBBank',
      transferType: 'in',
      transferAmount: 2000,
      accountNumber: '0389123456',
      referenceCode: 'FT2634312345',
      content: `MBVCB.9988.${created.bankTransfer.transferContent}.CT`,
    }),
  });
  assert.equal(settle.status, 200);
  const settleBody = await settle.json();
  assert.equal(settleBody.success, true);
  assert.equal(settleBody.paymentId, created.id);

  // 6. Duplicate webhook is idempotent
  const replay = await fetch(`${api}/payments/sepay/webhook`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Apikey ${webhookApiKey}` },
    body: JSON.stringify({
      id: 1003,
      transferType: 'in',
      transferAmount: 2000,
      accountNumber: '0389123456',
      content: created.bankTransfer.transferContent,
    }),
  });
  assert.equal(replay.status, 200);
  const replayBody = await replay.json();
  assert.equal(replayBody.duplicate, true);

  const memberships = await database.query(
    'SELECT id, status FROM member_memberships WHERE member_id = $1',
    [member],
  );
  assert.equal(memberships.rowCount, 1);
  assert.equal(memberships.rows[0].status, 'ACTIVE');

  // 7. Status check returns SUCCESS
  const statusRes = await fetch(`${api}/payments/${created.id}/vietqr-status`, {
    method: 'POST',
    headers: authHeaders,
  });
  assert.equal(statusRes.status, 200);
  const { data: statusData } = await statusRes.json();
  assert.equal(statusData.status, 'SUCCESS');

  // 8. Member can cancel a new pending VIETQR payment
  const secondRes = await fetch(`${api}/payments`, {
    method: 'POST',
    headers: { ...authHeaders, 'Idempotency-Key': `vqr-${randomUUID()}` },
    body: JSON.stringify({ planId: plan, method: 'VIETQR' }),
  });
  assert.equal(secondRes.status, 201);
  const { data: second } = await secondRes.json();
  const cancelRes = await fetch(`${api}/payments/${second.id}/cancellations`, {
    method: 'POST',
    headers: authHeaders,
  });
  assert.equal(cancelRes.status, 200);
  const { data: cancelled } = await cancelRes.json();
  assert.equal(cancelled.status, 'CANCELLED');
});
