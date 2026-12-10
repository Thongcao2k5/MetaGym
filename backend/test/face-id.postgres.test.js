import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import test from 'node:test';
import bcrypt from 'bcryptjs';
import express from 'express';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createFaceIdFeature } from '../src/modules/face-id/face-id.routes.js';
import { createPaymentsRouter } from '../src/modules/payments/payments.routes.js';

test('FaceID PostgreSQL: enrollment, login, atomic checkout authorization and revocation',
  { skip: !process.env.TEST_DATABASE_URL }, async () => {
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const secret = 'face-integration-secret-with-32-characters';
    const userId = randomUUID(), otherId = randomUUID(), adminId = randomUUID(), planId = randomUUID();
    const concurrentIds = [randomUUID(), randomUUID()];
    const email = `${userId}@example.com`;
    const password = 'FaceTest123!';
    const binding = { deviceId: randomBytes(32).toString('hex'), deviceSecret: randomBytes(32).toString('hex') };
    const photo = Buffer.alloc(100, 1).toString('base64');
    let match = true;
    let embedding = [1, 2, 3];
    let currentSessionVersion = 0;
    const feature = createFaceIdFeature({ database, jwtSecret: secret, encryptionKey: randomBytes(32).toString('hex'),
      engine: { extract: async () => embedding, matches: async (left, right) => match && JSON.stringify(left) === JSON.stringify(right) } });
    const app = express();
    app.use(express.json());
    app.use('/face-id', feature.router);
    app.use(createPaymentsRouter({ database, jwtSecret: secret, allowMockPayments: true, authorizeFaceIdPayment: feature.authorizePayment }));
    const server = app.listen(0);
    const base = `http://127.0.0.1:${server.address().port}`;
    function token(id = userId, sessionVersion = currentSessionVersion, role = 'MEMBER') {
      return jwt.sign({ role, sessionVersion }, secret, { subject: id, audience: 'meta-gym-clients',
        issuer: 'meta-gym-api', expiresIn: 3600 });
    }
    async function call(path, body = {}, { bearer = token(), headers = {}, method = 'POST' } = {}) {
      const response = await fetch(base + path, { method, headers: { 'content-type': 'application/json',
        ...(bearer ? { authorization: `Bearer ${bearer}` } : {}), ...headers }, body: JSON.stringify(body) });
      return { status: response.status, body: await response.json() };
    }
    async function resetLimits() { await database.query('TRUNCATE face_id_rate_limits'); }
    async function paymentAuthorization(amount = 100000) {
      await resetLimits();
      const challenge = await call('/face-id/payment/challenges', { planId, amount, method: 'MOCK_QR' });
      assert.equal(challenge.status, 200, JSON.stringify(challenge.body));
      const verified = await call('/face-id/payment/verify', { challengeId: challenge.body.data.challengeId, image: photo });
      assert.equal(verified.status, 200, JSON.stringify(verified.body));
      return verified.body.data.authorization;
    }
    try {
      await resetLimits();
      const hash = await bcrypt.hash(password, 4);
      await database.query(`INSERT INTO users (id,email,password_hash,role,full_name) VALUES
        ($1,$2,$3,'MEMBER','Face Test'),($4,$5,$3,'MEMBER','Other Face Test')`, [userId, email, hash, otherId, `${otherId}@example.com`]);
      await database.query("INSERT INTO users (id,email,password_hash,role,full_name) VALUES ($1,$2,$3,'ADMIN','Face Admin')",
        [adminId, `${adminId}@example.com`, hash]);
      await database.query("INSERT INTO membership_plans (id,name,price,duration_days,status,created_by) VALUES ($1,$2,100000,30,'ACTIVE',$3)", [planId, `Face ${planId}`, userId]);
      const firstPaymentId = randomUUID();
      const enrollment = { ...binding, image: photo, paymentId: firstPaymentId };
      const status = async (paymentId = firstPaymentId, bearer = token()) =>
        (await call('/face-id/status', { paymentId }, { bearer })).body.data;
      assert.equal((await status()).canEnroll, false);
      assert.equal((await call('/face-id/enrollment', enrollment)).body.error.code, 'FACE_ENROLLMENT_NOT_ELIGIBLE');
      async function seedSuccess(id, memberId) {
        await database.query(
          `INSERT INTO payments
             (id,member_id,plan_id,plan_name_snapshot,duration_days_snapshot,amount,method,status,
              transaction_code,idempotency_key,request_hash,created_by,confirmed_at,decided_at)
           VALUES ($1,$2,$3,'Test',30,100000,'MOCK_QR','SUCCESS',$1::uuid::text,$1::uuid::text,$4,$2,now(),now())`,
          [id, memberId, planId, 'a'.repeat(64)],
        );
      }
      await seedSuccess(firstPaymentId, userId);
      assert.equal((await status()).canEnroll, true);
      assert.equal((await status(firstPaymentId, token(otherId))).canEnroll, false);
      assert.equal((await status(randomUUID())).canEnroll, false);
      const otherFirst = randomUUID(), otherSecond = randomUUID();
      await seedSuccess(otherFirst, otherId);
      await seedSuccess(otherSecond, otherId);
      assert.equal((await status(otherFirst, token(otherId))).canEnroll, true);
      assert.equal((await status(otherSecond, token(otherId))).canEnroll, true);
      assert.equal((await call('/face-id/status', {}, { bearer: token(otherId) })).body.data.canEnroll, true);
      assert.equal((await call('/face-id/enrollment', enrollment)).status, 200);
      const duplicate = await call('/face-id/enrollment', { ...binding, image: photo, paymentId: otherFirst }, { bearer: token(otherId) });
      assert.equal(duplicate.status, 409, JSON.stringify(duplicate.body));
      assert.equal(duplicate.body.error.code, 'FACE_ALREADY_REGISTERED');
      assert.equal((await database.query('SELECT count(*)::int AS n FROM face_id_profiles WHERE user_id=$1', [otherId])).rows[0].n, 0);
      embedding = [9, 8, 7];
      assert.equal((await call('/face-id/enrollment', { ...binding, image: photo, paymentId: otherFirst }, { bearer: token(otherId) })).status, 200);
      embedding = [1, 2, 3];

      assert.equal((await call('/face-id/enrollment', enrollment)).body.error.code, 'FACE_ENROLLMENT_NOT_ELIGIBLE');
      const stored = (await database.query('SELECT encrypted_template FROM face_id_profiles WHERE user_id = $1', [userId])).rows[0];
      assert.ok(!stored.encrypted_template.toString().includes('[1,2,3]'));
      assert.equal((await status()).canEnroll, false);
      assert.equal((await status()).paymentEnabled, false);
      assert.equal((await status()).loginEnabled, false);
      const disabled = await call('/face-id/login/challenges', { email, ...binding }, { bearer: null });
      assert.equal(disabled.body.error.code, 'FACE_LOGIN_UNAVAILABLE');
      assert.equal((await call('/face-id/settings', { password, loginEnabled: true, paymentEnabled: true })).status, 200);
      const beforeRevocation = await call('/face-id/login/challenges', { email, ...binding }, { bearer: null });
      await database.query('DELETE FROM payments WHERE id = $1', [firstPaymentId]);
      assert.equal((await call('/face-id/login/verify', {
        challengeId: beforeRevocation.body.data.challengeId, image: photo,
      }, { bearer: null })).status, 422);
      await seedSuccess(firstPaymentId, userId);
      await resetLimits();

      const invalidBinding = await call('/face-id/login/challenges', { email, ...binding, deviceSecret: '0'.repeat(64) }, { bearer: null });
      assert.equal(invalidBinding.status, 422);
      assert.equal(invalidBinding.body.error.code, 'FACE_LOGIN_UNAVAILABLE');
      const loginChallenge = await call('/face-id/login/challenges', { email, ...binding }, { bearer: null });
      const loginBody = { challengeId: loginChallenge.body.data.challengeId, image: photo };
      const login = await call('/face-id/login/verify', loginBody, { bearer: null });
      assert.equal(login.status, 200, JSON.stringify(login.body));
      assert.equal(jwt.verify(login.body.data.accessToken, secret, { audience: 'meta-gym-clients', issuer: 'meta-gym-api' }).sub, userId);
      assert.equal((await call('/face-id/login/verify', loginBody, { bearer: null })).status, 422);

      await resetLimits();
      match = false;
      const wrongFace = await call('/face-id/login/challenges', { email, ...binding }, { bearer: null });
      assert.equal((await call('/face-id/login/verify', { challengeId: wrongFace.body.data.challengeId, image: photo }, { bearer: null })).body.error.code, 'FACE_NOT_MATCHED');
      match = true;
      const expired = await call('/face-id/login/challenges', { email, ...binding }, { bearer: null });
      await database.query("UPDATE face_id_challenges SET expires_at = now() - interval '1 second' WHERE id = $1", [expired.body.data.challengeId]);
      assert.equal((await call('/face-id/login/verify', { challengeId: expired.body.data.challengeId, image: photo }, { bearer: null })).status, 422);

      let key = randomUUID();
      const checkout = (authorization, idem = key) => call('/payments', { planId, method: 'MOCK_QR' }, {
        headers: { 'idempotency-key': idem, ...(authorization ? { 'x-face-id-authorization': authorization } : {}) } });
      assert.equal((await checkout()).body.error.code, 'FACE_AUTH_REQUIRED');
      assert.equal((await checkout(await paymentAuthorization(99999))).body.error.code, 'FACE_AUTH_INVALID');
      const authorization = await paymentAuthorization();
      assert.equal((await call('/payments', { planId, method: 'MOCK_QR' }, { bearer: token(otherId),
        headers: { 'idempotency-key': randomUUID(), 'x-face-id-authorization': authorization } })).status, 201);
      const first = await checkout(authorization);
      assert.equal(first.status, 201, JSON.stringify(first.body));
      assert.equal(first.body.data.status, 'PENDING'); // FaceID cannot mark a payment successful.
      assert.equal((await checkout(authorization)).body.data.id, first.body.data.id); // Same idempotency key.
      assert.equal((await checkout(authorization, randomUUID())).body.error.code, 'FACE_AUTH_INVALID');
      assert.equal((await database.query('SELECT count(*)::int AS n FROM payments WHERE member_id = $1', [userId])).rows[0].n, 2);

      const concurrent = await paymentAuthorization();
      const results = await Promise.all([checkout(concurrent, randomUUID()), checkout(concurrent, randomUUID())]);
      assert.deepEqual(results.map((r) => r.status).sort(), [201, 403]);
      assert.equal((await call('/payments', { planId }, { headers: {
        'idempotency-key': randomUUID(), 'x-face-id-authorization': await paymentAuthorization(),
      } })).status, 201); // The existing implicit MOCK_QR default is preserved.
      const invalidated = await paymentAuthorization();
      await resetLimits();
      assert.equal((await call('/face-id/settings', { password, loginEnabled: true, paymentEnabled: true })).status, 200);
      assert.equal((await checkout(invalidated, randomUUID())).status, 403);
      await database.query('UPDATE users SET session_version = session_version + 1 WHERE id = $1', [userId]);
      currentSessionVersion = 1;
      const revokedDevice = await call('/face-id/login/challenges', { email, ...binding }, { bearer: null });
      assert.equal(revokedDevice.body.error.code, 'FACE_LOGIN_UNAVAILABLE');
      assert.equal((await call('/face-id/status')).body.data.enrolled, false);
      assert.equal((await call('/face-id/status')).body.data.needsAdminUpdate, true);
      assert.equal((await call('/face-id/remove', { password })).body.error.code, 'FACE_SELF_REMOVAL_DISABLED');
      const templatePath = `/face-id/admin/members/${userId}/template`;
      const admin = { method: 'PUT', bearer: token(adminId, 0, 'ADMIN') };
      assert.equal((await call(templatePath, { password, image: photo }, { method: 'PUT' })).body.error.code, 'FACE_ADMIN_ONLY');
      assert.equal((await call(templatePath, { password: 'wrong', image: photo }, admin)).body.error.code, 'FACE_PASSWORD_INVALID');
      const otherTemplatePath = `/face-id/admin/members/${otherId}/template`;
      assert.equal((await call(otherTemplatePath, { password, image: photo }, admin)).body.error.code, 'FACE_ALREADY_REGISTERED');
      embedding = [9, 8, 7];
      assert.equal((await call(templatePath, { password, image: photo }, admin)).body.error.code, 'FACE_ALREADY_REGISTERED');
      embedding = [3, 2, 1];
      const replacement = await call(templatePath, { password, image: photo }, admin);
      assert.equal(replacement.status, 200, JSON.stringify(replacement.body));
      const profiles = (await database.query('SELECT * FROM face_id_profiles WHERE user_id = $1', [userId])).rows;
      assert.equal(profiles.length, 1);
      assert.notDeepEqual(profiles[0].encrypted_template, stored.encrypted_template);
      assert.equal(profiles[0].enrolled_session_version, 1);
      assert.equal((await call('/face-id/status')).body.data.enrolled, true);
      assert.equal((await call('/face-id/status')).body.data.needsAdminUpdate, false);
      const audit = (await database.query('SELECT action FROM admin_audit_logs WHERE admin_id=$1 AND entity_id=$2', [adminId, userId])).rows;
      assert.deepEqual(audit, [{ action: 'FACE_TEMPLATE_REPLACED' }]);
      assert.equal((await database.query('SELECT count(*)::int AS n FROM face_id_devices WHERE user_id=$1', [userId])).rows[0].n, 0);
      assert.equal((await checkout(undefined, randomUUID())).status, 201); // Existing non-opted-in flow preserved.
      const newBinding = { deviceId: randomBytes(32).toString('hex'), deviceSecret: randomBytes(32).toString('hex') };
      assert.equal((await call('/face-id/settings', { password, loginEnabled: true, paymentEnabled: false, deviceBinding: newBinding })).status, 200);
      const newChallenge = await call('/face-id/login/challenges', { email, ...newBinding }, { bearer: null });
      assert.equal((await call('/face-id/login/verify', { challengeId: newChallenge.body.data.challengeId, image: photo }, { bearer: null })).status, 200);

      // Same identity submitted by different accounts at the same time: only
      // one may commit, even if both extracted before the other transaction.
      for (const id of concurrentIds) {
        await database.query("INSERT INTO users (id,email,password_hash,role,full_name) VALUES ($1,$2,$3,'MEMBER','Concurrent Face')", [id, `${id}@example.com`, hash]);
        await seedSuccess(randomUUID(), id);
      }
      embedding = [6, 6, 6];
      const concurrentEnrollments = await Promise.all(concurrentIds.map((id) =>
        call('/face-id/enrollment', { ...binding, image: photo }, { bearer: token(id, 0) })));
      assert.deepEqual(concurrentEnrollments.map((result) => result.status).sort(), [200, 409]);
      assert.equal(concurrentEnrollments.find((result) => result.status === 409).body.error.code, 'FACE_ALREADY_REGISTERED');
      await resetLimits();
      for (let i = 0; i < 120; i++) assert.equal((await call('/face-id/status')).status, 200);
      assert.equal((await call('/face-id/status')).status, 429);
    } finally {
      await new Promise((resolve) => server.close(resolve));
      // This suite is intended for an isolated TEST_DATABASE_URL, as with existing PostgreSQL tests.
      await database.query('DELETE FROM admin_audit_logs WHERE admin_id = $1', [adminId]);
      await database.query('DELETE FROM payments WHERE member_id = ANY($1::uuid[])', [[userId, otherId, ...concurrentIds]]);
      await database.query('DELETE FROM membership_plans WHERE id = $1', [planId]);
      await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [[userId, otherId, adminId, ...concurrentIds]]);
      await database.end();
    }
  });
