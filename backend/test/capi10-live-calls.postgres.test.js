import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createApp } from '../src/app.js';
import { createLiveKitFromEnv } from '../src/config/livekit.js';

const databaseUrl = process.env.TEST_DATABASE_URL;

test('CAPI-10: local LiveKit grants, incoming/answer/end/reject/timeout and ownership guards',
  { skip: !databaseUrl }, async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const secret = 'capi10-test-auth-secret-for-local-only';
    const rtcSecret = 'capi10-local-signing-secret-no-provider';
    const [coach, member, outsider, relationshipId] = Array.from({ length: 4 }, randomUUID);
    const ids = [coach, member, outsider];
    const closed = [];
    const liveKit = {
      ...createLiveKitFromEnv({
        LIVEKIT_URL: 'wss://rtc.invalid', LIVEKIT_API_KEY: 'capi10-test',
        LIVEKIT_API_SECRET: rtcSecret,
      }),
      closeRoom: async (room, participants) => { closed.push({ room, participants }); },
    };
    const servers = [];
    async function start(rtc) {
      const server = createApp({ database, jwtSecret: secret, liveKit: rtc }).listen(0, '127.0.0.1');
      await new Promise((resolve) => server.once('listening', resolve));
      servers.push(server);
      return `http://127.0.0.1:${server.address().port}/api/v1`;
    }
    t.after(async () => {
      for (const server of servers) await new Promise((resolve) => server.close(resolve));
      try {
        await database.query('DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])', [ids]);
        await database.query('DELETE FROM call_logs WHERE relationship_id = $1', [relationshipId]);
        await database.query('DELETE FROM coach_relationships WHERE id = $1', [relationshipId]);
        await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [ids]);
      } finally { await database.end(); }
    });
    for (const [id, role] of [[coach, 'COACH'], [member, 'MEMBER'], [outsider, 'MEMBER']]) {
      await database.query(
        `INSERT INTO users (id,email,password_hash,role,full_name)
         VALUES ($1,$2,'test-hash',$3,'CAPI10 TEST')`, [id, `${id}@test.invalid`, role],
      );
    }
    await database.query(
      'INSERT INTO coach_relationships (id,member_id,coach_id) VALUES ($1,$2,$3)',
      [relationshipId, member, coach],
    );
    const tokens = Object.fromEntries(ids.map((id) => [id, jwt.sign(
      { role: id === coach ? 'COACH' : 'MEMBER', sessionVersion: 0 }, secret,
      { subject: id, issuer: 'meta-gym-api', audience: 'meta-gym-clients', expiresIn: 3600 },
    )]));
    async function call(base, path, actor, method = 'GET', body) {
      const response = await fetch(base + path, {
        method, headers: { authorization: `Bearer ${tokens[actor]}`, 'content-type': 'application/json' },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      return { status: response.status, body: await response.json() };
    }
    const disabledBase = await start(undefined);
    const base = await start(liveKit);
    const dial = (type) => ({ relationshipId, callType: type, live: true });
    assert.equal((await call(disabledBase, '/calls', coach, 'POST', dial('VOICE'))).status, 503);
    assert.equal((await call(base, '/calls', outsider, 'POST', dial('VOICE'))).status, 404);
    for (const type of ['VOICE', 'VIDEO']) {
      const created = await call(base, '/calls', coach, 'POST', dial(type));
      assert.equal(created.status, 201);
      const id = created.body.data.id;
      assert.equal(created.body.data.status, 'RINGING');
      assert.equal((await call(base, '/calls', member, 'POST', dial(type))).status, 409);
      assert.equal((await call(base, '/calls/incoming', member)).body.data[0].id, id);
      assert.deepEqual((await call(base, '/calls/incoming', outsider)).body.data, []);
      assert.equal((await call(base, `/calls/${id}/access-tokens`, coach, 'POST', {})).status, 409);
      assert.equal((await call(base, `/calls/${id}`, coach, 'PATCH', { status: 'ANSWERED' })).status, 409);
      assert.equal((await call(base, `/calls/${id}`, member, 'PATCH', { status: 'ANSWERED' })).status, 200);
      for (const actor of [coach, member]) {
        const access = await call(base, `/calls/${id}/access-tokens`, actor, 'POST', {});
        assert.equal(access.status, 200);
        const claims = jwt.verify(access.body.data.accessToken, rtcSecret, { algorithms: ['HS256'] });
        assert.equal(claims.sub, actor);
        assert.equal(claims.video.room, `metagym-call-${id}`);
        assert.deepEqual(claims.video.canPublishSources,
          type === 'VOICE' ? ['microphone'] : ['microphone', 'camera']);
        assert.equal(claims.video.canPublishData, false);
      }
      assert.equal((await call(base, `/calls/${id}/access-tokens`, outsider, 'POST', {})).status, 404);
      assert.equal((await call(base, `/calls/${id}`, coach, 'PATCH', { status: 'ENDED' })).status, 200);
      assert.equal((await call(base, `/calls/${id}/access-tokens`, member, 'POST', {})).status, 409);
    }
    assert.equal(closed.length, 2);
    const rejected = (await call(base, '/calls', coach, 'POST', dial('VOICE'))).body.data.id;
    assert.equal((await call(base, `/calls/${rejected}`, member, 'PATCH', { status: 'REJECTED' })).status, 200);
    const expired = (await call(base, '/calls', coach, 'POST', dial('VIDEO'))).body.data.id;
    await database.query("UPDATE call_logs SET initiated_at=now()-interval '5 minutes' WHERE id=$1", [expired]);
    assert.deepEqual((await call(base, '/calls/incoming', member)).body.data, []);
    assert.equal((await call(base, `/calls/${expired}`, member)).body.data.status, 'MISSED');
    assert.equal((await call(base, `/calls/${expired}`, member, 'PATCH', { status: 'ANSWERED' })).status, 409);
    const active = (await call(base, '/calls', coach, 'POST', dial('VOICE'))).body.data.id;
    await call(base, `/calls/${active}`, member, 'PATCH', { status: 'ANSWERED' });
    await database.query(
      `UPDATE coach_relationships SET status='ENDED',ended_at=now(),ended_by=$2,end_reason='CAPI10 test' WHERE id=$1`,
      [relationshipId, coach],
    );
    assert.equal((await call(base, `/calls/${active}/access-tokens`, coach, 'POST', {})).status, 409);
    await database.query(
      "UPDATE users SET status='DISABLED',disabled_at=now(),disabled_reason='CAPI10 test' WHERE id=$1", [member],
    );
    const disabledSession = await call(base, '/calls', member);
    assert.equal(disabledSession.status, 401);
    assert.equal(disabledSession.body.error.code, 'UNAUTHORIZED');
  });
