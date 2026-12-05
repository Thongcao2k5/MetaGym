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
    const userId = randomUUID(), otherId = randomUUID(), planId = randomUUID();
    const email = `${userId}@example.com`;
    const password = 'FaceTest123!';
    const binding = { deviceId: randomBytes(32).toString('hex'), deviceSecret: randomBytes(32).toString('hex') };
    const photo = Buffer.alloc(100, 1).toString('base64');
    let match = true;
    let currentSessionVersion = 0;
    const feature = createFaceIdFeature({ database, jwtSecret: secret, encryptionKey: randomBytes(32).toString('hex'),
      engine: { extract: async () => [1, 2, 3], matches: async () => match } });
    const app = express();
    app.use(express.json());
    app.use('/face-id', feature.router);
    app.use(createPaymentsRouter({ database, jwtSecret: secret, allowMockPayments: true, authorizeFaceIdPayment: feature.authorizePayment }));
    const server = app.listen(0);
    const base = `http://127.0.0.1:${server.address().port}`;
    function token(id = userId, sessionVersion = currentSessionVersion) {
      return jwt.sign({ role: 'MEMBER', sessionVersion }, secret, { subject: id, audience: 'meta-gym-clients',
        issuer: 'meta-gym-api', expiresIn: 3600 });
    }
    async function call(path, body = {}, { bearer = token(), headers = {} } = {}) {
      const response = await fetch(base + path, { method: 'POST', headers: { 'content-type': 'application/json',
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
      const hash = await bcrypt.hash(password, 4);
      await database.query(`INSERT INTO users (id,email,password_hash,role,full_name) VALUES
        ($1,$2,$3,'MEMBER','Face Test'),($4,$5,$3,'MEMBER','Other Face Test')`, [userId, email, hash, otherId, `${otherId}@example.com`]);
      await database.query("INSERT INTO membership_plans (id,name,price,duration_days,status,created_by) VALUES ($1,$2,100000,30,'ACTIVE',$3)", [planId, `Face ${planId}`, userId]);
      assert.equal((await call('/face-id/status')).body.data.enrolled, false);
      assert.equal((await call('/face-id/enrollment', { ...binding, password: 'wrong', image: photo })).status, 422);
      assert.equal((await call('/face-id/enrollment', { ...binding, password, image: photo })).status, 200);
      const stored = (await database.query('SELECT encrypted_template FROM face_id_profiles WHERE user_id = $1', [userId])).rows[0];
      assert.ok(!stored.encrypted_template.toString().includes('[1,2,3]'));
      assert.equal((await call('/face-id/status')).body.data.paymentEnabled, true);
      assert.equal((await call('/face-id/status', {}, { bearer: token(otherId) })).body.data.enrolled, false);

      const invalidBinding = await call('/face-id/login/challenges', { email, ...binding, deviceSecret: '0'.repeat(64) }, { bearer: null });
      assert.equal(invalidBinding.status, 200);
      assert.equal((await call('/face-id/login/verify', { challengeId: invalidBinding.body.data.challengeId, image: photo }, { bearer: null })).status, 422);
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
      assert.equal((await database.query('SELECT count(*)::int AS n FROM payments WHERE member_id = $1', [userId])).rows[0].n, 1);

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
      assert.equal((await call('/face-id/login/verify', {
        challengeId: revokedDevice.body.data.challengeId, image: photo,
      }, { bearer: null })).status, 422);
      assert.equal((await call('/face-id/status')).body.data.enrolled, false);
      assert.equal((await call('/face-id/remove', { password: 'wrong' })).status, 422);
      assert.equal((await call('/face-id/remove', { password })).status, 200);
      assert.equal((await call('/face-id/status')).body.data.enrolled, false);
      assert.equal((await database.query('SELECT count(*)::int AS n FROM face_id_devices WHERE user_id=$1', [userId])).rows[0].n, 0);
      assert.equal((await checkout(undefined, randomUUID())).status, 201); // Existing non-opted-in flow preserved.

      await resetLimits();
      for (let i = 0; i < 30; i++) assert.equal((await call('/face-id/status')).status, 200);
      assert.equal((await call('/face-id/status')).status, 429);
    } finally {
      await new Promise((resolve) => server.close(resolve));
      // This suite is intended for an isolated TEST_DATABASE_URL, as with existing PostgreSQL tests.
      await database.query('DELETE FROM payments WHERE member_id = ANY($1::uuid[])', [[userId, otherId]]);
      await database.query('DELETE FROM membership_plans WHERE id = $1', [planId]);
      await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [[userId, otherId]]);
      await database.end();
    }
  });
