import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createApp } from '../src/app.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'local-admin-account-regression-secret-32-chars';

test('PostgreSQL: Admin manages Member/Coach credentials without exposing private profiles',
  { skip: !databaseUrl }, async () => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const ids = { ADMIN: randomUUID(), MEMBER: randomUUID(), COACH: randomUUID() };
    const oldPassword = 'PreviousPassword123!';
    const initialHash = await bcrypt.hash(oldPassword, 12);
    const server = createApp({ database, jwtSecret: secret }).listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const base = `http://127.0.0.1:${server.address().port}/api/v1`;
    const tokens = Object.fromEntries(Object.entries(ids).map(([role, id]) => [role,
      jwt.sign({ role, sessionVersion: 0 }, secret, {
        algorithm: 'HS256', audience: 'meta-gym-clients', issuer: 'meta-gym-api', subject: id,
      }),
    ]));
    async function call(path, bearer = tokens.ADMIN, method = 'GET', body) {
      const r = await fetch(base + path, { method, headers: {
        ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
        ...(body === undefined ? {} : { 'content-type': 'application/json' }),
      }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
      return { status: r.status, body: await r.json(), cacheControl: r.headers.get('cache-control') };
    }
    try {
      for (const [role, id] of Object.entries(ids)) {
        await database.query(`INSERT INTO users (id, email, password_hash, role, full_name)
          VALUES ($1, $2, $3, $4, $5)`, [id, `${id}@example.com`, initialHash, role, `TEST ${role}`]);
      }
      await database.query(`INSERT INTO member_profiles (user_id, height_cm, health_notes, injury_notes)
        VALUES ($1, 172, 'PRIVATE TEST HEALTH', 'PRIVATE TEST INJURY')
        ON CONFLICT (user_id) DO UPDATE SET height_cm = 172, health_notes = 'PRIVATE TEST HEALTH', injury_notes = 'PRIVATE TEST INJURY'`, [ids.MEMBER]);
      const profileBefore = (await database.query('SELECT * FROM member_profiles WHERE user_id = $1', [ids.MEMBER])).rows[0];

      for (const role of ['MEMBER', 'COACH']) {
        assert.equal((await call(`/admin/users/${ids.MEMBER}/password-resets`, tokens[role], 'POST', {})).status, 403);
      }
      assert.equal((await call(`/admin/users/${ids.MEMBER}/password-resets`, null, 'POST', {})).status, 401);
      assert.equal((await call(`/admin/users/${ids.ADMIN}/password-resets`, tokens.ADMIN, 'POST', {})).status, 404);

      for (const role of ['MEMBER', 'COACH']) {
        const id = ids[role];
        const email = `updated-${id}@example.com`;
        const update = await call(`/admin/users/${id}`, tokens.ADMIN, 'PATCH', {
          fullName: `Updated ${role}`, email, phone: '+84901234567',
        });
        assert.equal(update.status, 200);
        assert.equal(update.body.data.email, email);
        assert.equal(update.body.data.phone, '+84901234567');
        assert.equal(update.body.data.fullName, `Updated ${role}`);
        assert.equal(update.body.data.passwordHash, undefined);
        assert.equal(update.body.data.healthNotes, undefined);
        const password = `Assigned${role}123!`;
        const reset = await call(`/admin/users/${id}/password-resets`, tokens.ADMIN, 'POST', { password });
        assert.equal(reset.status, 201);
        assert.equal(reset.cacheControl, 'no-store');
        const stored = (await database.query('SELECT password_hash, session_version FROM users WHERE id = $1', [id])).rows[0];
        assert.equal(await bcrypt.compare(password, stored.password_hash), true);
        assert.equal(await bcrypt.compare(oldPassword, stored.password_hash), false);
        assert.equal(stored.session_version, 1);
        assert.equal((await call('/users/me', tokens[role])).status, 401);
        assert.equal((await call('/auth/sessions', null, 'POST', { email, password: oldPassword })).status, 401);
        const login = await call('/auth/sessions', null, 'POST', { email, password });
        assert.equal(login.status, 200);
        assert.equal((await call('/users/me', login.body.data.accessToken)).status, 200);
        const audit = (await database.query(`SELECT action, metadata FROM admin_audit_logs
          WHERE entity_id = $1 AND action = $2`, [id, `${role}_PASSWORD_RESET`])).rows;
        assert.equal(audit.length, 1);
        assert.deepEqual(audit[0].metadata, { sessionRevoked: true });
        assert.equal(JSON.stringify(audit).includes(password), false);
        assert.equal(JSON.stringify(audit).includes(stored.password_hash), false);
      }

      const generated = await call(`/admin/users/${ids.MEMBER}/password-resets`, tokens.ADMIN, 'POST', {});
      assert.equal(generated.status, 201);
      assert.ok(generated.body.data.temporaryPassword.length >= 20);
      const legacy = await call(`/admin/coaches/${ids.COACH}/password-resets`, tokens.ADMIN, 'POST', {});
      assert.equal(legacy.status, 201);
      assert.ok(legacy.body.data.temporaryPassword.length >= 20);
      assert.equal((await call(`/admin/coaches/${ids.MEMBER}/password-resets`, tokens.ADMIN, 'POST', {})).status, 404);
      assert.equal((await call(`/admin/users/${ids.MEMBER}`, tokens.ADMIN, 'PATCH', { healthNotes: 'forbidden' })).status, 422);
      const detail = await call(`/admin/users/${ids.MEMBER}`);
      assert.equal(detail.status, 200);
      assert.equal(detail.body.data.profile, undefined);
      assert.equal(JSON.stringify(detail.body).includes('PRIVATE TEST'), false);
      assert.deepEqual((await database.query('SELECT * FROM member_profiles WHERE user_id = $1', [ids.MEMBER])).rows[0], profileBefore);
    } finally {
      await new Promise((resolve) => server.close(resolve));
      await database.query('DELETE FROM admin_audit_logs WHERE admin_id = $1', [ids.ADMIN]);
      await database.query('DELETE FROM member_profiles WHERE user_id = $1', [ids.MEMBER]);
      await database.query('DELETE FROM coach_profiles WHERE user_id = $1', [ids.COACH]);
      await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [Object.values(ids)]);
      await database.end();
    }
  });
