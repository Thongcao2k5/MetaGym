import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createApp } from '../src/app.js';
import { DEFAULT_NOTIFICATION_PREFERENCES, dispatchNotification } from '../src/services/notification-dispatcher.js';

const databaseUrl = process.env.TEST_DATABASE_URL;

test('CAPI-11: Coach AI ownership/retry and notification persistence, dedupe, preferences and token isolation',
  { skip: !databaseUrl }, async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const secret = 'capi11-local-auth-test-secret-only';
    const ids = [randomUUID(), randomUUID()];
    const [coach, other] = ids;
    let replies = 0;
    const pushes = [];
    const fcm = { sendToTokens: async (tokens) => {
      pushes.push(tokens);
      return { successCount: tokens.length, failureCount: 0, invalidTokens: [], retryableTokens: [] };
    } };
    const servers = [];
    async function start(aiResponder) {
      const server = createApp({ database, jwtSecret: secret, aiResponder, fcm }).listen(0, '127.0.0.1');
      await new Promise((resolve) => server.once('listening', resolve));
      servers.push(server);
      return `http://127.0.0.1:${server.address().port}/api/v1`;
    }
    t.after(async () => {
      for (const server of servers) await new Promise((resolve) => server.close(resolve));
      try {
        await database.query(`DELETE FROM ai_messages WHERE role='ASSISTANT' AND conversation_id IN
          (SELECT id FROM ai_conversations WHERE user_id=ANY($1::uuid[]))`, [ids]);
        await database.query(`DELETE FROM ai_messages WHERE conversation_id IN
          (SELECT id FROM ai_conversations WHERE user_id=ANY($1::uuid[]))`, [ids]);
        await database.query('DELETE FROM ai_conversations WHERE user_id=ANY($1::uuid[])', [ids]);
        await database.query('DELETE FROM coach_notifications WHERE user_id=ANY($1::uuid[])', [ids]);
        await database.query('DELETE FROM users WHERE id=ANY($1::uuid[])', [ids]);
      } finally { await database.end(); }
    });
    for (const id of ids) await database.query(
      "INSERT INTO users(id,email,password_hash,role,full_name) VALUES($1,$2,'hash','COACH','CAPI11 TEST')",
      [id, `${id}@test.invalid`],
    );
    const tokens = Object.fromEntries(ids.map((id) => [id, jwt.sign(
      { role: 'COACH', sessionVersion: 0 }, secret,
      { subject: id, audience: 'meta-gym-clients', issuer: 'meta-gym-api', expiresIn: 3600 },
    )]));
    async function call(base, path, actor = coach, method = 'GET', body) {
      const r = await fetch(base + path, { method,
        headers: { authorization: `Bearer ${tokens[actor]}`, 'content-type': 'application/json' },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      return { status: r.status, body: await r.json() };
    }
    const noProvider = await start(undefined);
    const base = await start(async ({ content }) => {
      replies += 1;
      return { content: `LOCAL TEST: ${content}`, provider: 'TEST', modelName: 'fixture' };
    });
    const ai = await call(base, '/ai-conversations', coach, 'POST', { title: 'Coach test' });
    assert.equal(ai.status, 201);
    const path = `/ai-conversations/${ai.body.data.id}`;
    assert.equal((await call(base, path, other)).status, 404);
    assert.equal((await call(base, path, coach, 'PATCH', { title: 'Updated Coach test' })).status, 200);
    const prompt = { clientRequestId: randomUUID(), content: 'TEST training question' };
    assert.equal((await call(noProvider, `${path}/messages`, coach, 'POST', prompt)).status, 503);
    assert.equal((await call(base, `${path}/messages`, coach, 'POST', prompt)).status, 201);
    assert.equal((await call(base, `${path}/messages`, coach, 'POST', prompt)).status, 200);
    assert.equal(replies, 1);
    assert.equal((await call(base, `${path}/messages`, coach, 'POST', { ...prompt, content: 'changed' })).status, 409);
    assert.equal((await call(base, `${path}/messages`)).body.data.length, 2);
    assert.equal((await call(base, path, coach, 'DELETE')).status, 200);
    assert.equal((await call(base, path)).status, 404);

    const preferences = { ...DEFAULT_NOTIFICATION_PREFERENCES, reminderTime: '06:30', callsEnabled: false };
    assert.equal((await call(base, '/notifications/preferences', coach, 'PUT', preferences)).status, 200);
    assert.equal((await call(base, '/notifications/preferences')).body.data.reminderTime, '06:30');
    const deviceToken = `CAPI11-TEST-${randomUUID()}`;
    assert.equal((await call(base, '/notifications/device-tokens', coach, 'POST',
      { token: deviceToken, platform: 'ANDROID', deviceLabel: 'Coach A test' })).status, 201);
    const actionRoute = `/coach/features/training?memberId=${randomUUID()}`;
    const notification = { database, fcm, userId: coach, kind: 'TRAINING_PLAN_UPDATED',
      category: 'TRAINING', title: 'CAPI11 TEST', body: 'Local notification', actionRoute, dedupeKey: randomUUID() };
    await dispatchNotification(notification);
    await dispatchNotification(notification);
    assert.equal(pushes.length, 1);
    const list = (await call(base, '/notifications')).body.data;
    assert.equal(list.length, 1);
    assert.equal(list[0].actionRoute, actionRoute);
    assert.equal((await call(base, '/notifications/unread-count')).body.data.unreadCount, 1);
    assert.equal((await call(base, `/notifications/${list[0].id}/read`, other, 'PATCH', {})).status, 404);
    assert.equal((await call(base, `/notifications/${list[0].id}/read`, coach, 'PATCH', {})).status, 200);
    assert.equal((await call(base, '/notifications/unread-count')).body.data.unreadCount, 0);
    await dispatchNotification({ ...notification, dedupeKey: randomUUID() });
    assert.equal((await call(base, '/notifications/read-all', coach, 'PATCH', {})).body.data.updatedCount, 1);
    assert.equal((await call(base, '/notifications/device-tokens', other, 'POST',
      { token: deviceToken, platform: 'ANDROID' })).status, 201);
    const device = (await database.query('SELECT user_id,device_label FROM user_device_tokens WHERE token=$1', [deviceToken])).rows[0];
    assert.equal(device.user_id, other);
    assert.equal(device.device_label, null);
    assert.equal((await call(base, '/notifications/device-tokens', other, 'DELETE', { token: deviceToken })).status, 200);
    assert.equal((await database.query('SELECT 1 FROM user_device_tokens WHERE token=$1 AND is_active', [deviceToken])).rowCount, 0);
  });
