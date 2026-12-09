import assert from 'node:assert/strict';
import { createCipheriv, randomBytes, randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import sharp from 'sharp';
import { createApp } from '../src/app.js';
import { assertFacePresentation } from '../src/modules/face-id/face-engine.js';

const secret = 'test-only-secret-for-face-checkin-web';
const adminId = randomUUID();
const memberId = randomUUID();
const templateVersion = randomUUID();
const otherMemberId = randomUUID();
const encryptionKey = randomBytes(32);
const iv = randomBytes(12);
const cipher = createCipheriv('aes-256-gcm', encryptionKey, iv);
const encryptedTemplate = Buffer.concat([iv, cipher.update(JSON.stringify([1, 0])), cipher.final(), cipher.getAuthTag()]);
const token = (id, role) => jwt.sign({ role, sessionVersion: 0 }, secret, {
  algorithm: 'HS256', audience: 'meta-gym-clients', issuer: 'meta-gym-api',
  subject: id, expiresIn: '1h',
});
const photo = (await sharp({ create: { width: 2, height: 2, channels: 3, background: '#999' } })
  .png().toBuffer()).toString('base64');
const visit = { id: randomUUID(), day: '2026-12-07', checked_in_at: '2026-12-07T09:32:15Z',
  gym_name: 'Meta Gym', gym_address: 'Quầy lễ tân' };

test('Admin webcam check-in', async (t) => {
  let options;
  let statements;
  let insertedVisit;
  const audit = [];
  const database = {
    async query(sql, args) {
      if (sql.includes('INSERT INTO face_id_rate_limits') || sql.includes('DELETE FROM face_id_rate_limits')) return { rows: [] };
      if (sql.includes('FROM face_id_profiles p')) {
        const profile = { id: memberId, template_version: templateVersion, encrypted_template: encryptedTemplate };
        if (options.unenrolled) return { rows: [] };
        if (options.ambiguous) return { rows: [profile, { ...profile, id: otherMemberId }] };
        return { rows: [profile] };
      }
      if (sql.includes('FROM users u')) return { rows: [{
        id: args[0], role: args[0] === adminId ? 'ADMIN' : 'MEMBER',
        status: 'ACTIVE', session_version: 0,
      }] };
      if (sql.includes('today_visits AS')) {
        assert.match(sql, /Asia\/Ho_Chi_Minh/);
        assert.match(sql, /count\(DISTINCT member_id\)/);
        assert.match(sql, /LIMIT 200/);
        if (!options.today) return { rows: [{ day: visit.day, entry_count: 0, member_count: 0, id: null }] };
        return { rows: [{ ...visit, entry_count: 205, member_count: 201,
          member_id: memberId, member_name: 'Hội viên Test', member_email: 'member@example.test' }] };
      }
      if (sql.includes('eligible_days')) return { rows: [{ eligible_days: 1 }] };
      if (sql.includes('FROM gym_visits WHERE')) return { rows: insertedVisit ? [insertedVisit] : [] };
      throw new Error('Unexpected pool SQL: ' + sql);
    },
    async connect() {
      let lifecycle = false;
      return {
        release() {},
        async query(sql, args = []) {
          if (sql.includes('meta-gym-membership-lifecycle')) {
            lifecycle = true;
            statements.pop(); // Its BEGIN is separate from the check-in transaction.
          }
          if (lifecycle) return { rows: [] };
          statements.push(sql);
          assert.ok(!args.includes(photo));
          if (['BEGIN', 'COMMIT', 'ROLLBACK'].includes(sql)) return { rows: [] };
          if (sql.includes("role = 'ADMIN'")) {
            assert.match(sql, /FOR SHARE/);
            assert.deepEqual(args, [adminId, 0]);
            return { rows: options.expired ? [] : [{ id: adminId }] };
          }
          if (sql.includes("role = 'MEMBER'")) {
            assert.match(sql, /FOR (NO KEY )?UPDATE/);
            assert.deepEqual(args, [memberId]);
            return { rows: options.inactive ? [] : [{ id: memberId, full_name: 'Hội viên Test', session_version: 0 }] };
          }
          if (sql.includes('FROM face_id_profiles')) {
            assert.deepEqual(args, [memberId, templateVersion, 0]);
            return { rows: options.revoked ? [] : [{}] };
          }
          if (sql.includes('FROM member_memberships')) return { rows: options.noPlan ? [] : [{}] };
          if (sql.includes('FROM gym_visits')) return { rows: options.duplicate ? [visit] : [] };
          if (sql.includes('INSERT INTO gym_visits')) {
            assert.equal(args[1], memberId);
            if (options.noGym) return { rows: [] };
            insertedVisit = visit;
            return { rows: [visit] };
          }
          if (sql.includes('FROM loyalty_accounts')) return { rows: [{ tier_points: 0 }] };
          if (sql.includes('INSERT INTO loyalty_point_transactions')) {
            assert.equal(args[1], memberId);
            assert.equal(args[5], visit.id);
          }
          if (sql.includes('INSERT INTO admin_audit_logs')) audit.push({ sql, args });
          if (sql.includes('loyalty_') || sql.includes('INSERT INTO admin_audit_logs')) return { rows: [] };
          throw new Error('Unexpected transaction SQL: ' + sql);
        },
      };
    },
  };
  const app = createApp({
    database, jwtSecret: secret, nodeEnv: 'test', enableFaceId: true, faceIdEncryptionKey: encryptionKey.toString('hex'),
    faceEngine: {
      async extract(bytes) {
        assert.equal(bytes.toString('base64'), photo);
        if (options.presentationRejected) assertFacePresentation({ real: 0.2, live: 0.9 });
        return [1, 0];
      },
      async matches(_result, template) {
        assert.ok(!options.presentationRejected, 'a rejected capture must not reach face matching');
        assert.deepEqual(template, [1, 0]);
        return !options.wrongFace;
      },
    },
  });
  const server = app.listen(0, '127.0.0.1');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  await new Promise((resolve) => server.once('listening', resolve));
  const base = `http://127.0.0.1:${server.address().port}/api/v1/gym-visits`;
  t.beforeEach(() => { options = {}; statements = []; insertedVisit = undefined; audit.length = 0; });

  async function scan(role = 'ADMIN', image = `data:image/png;base64,${photo}`, extra = {}) {
    const response = await fetch(base + '/face-check-in', {
      method: 'POST',
      headers: { authorization: `Bearer ${token(role === 'ADMIN' ? adminId : memberId, role)}`,
        'content-type': 'application/json' },
      body: JSON.stringify({ image, ...extra }),
    });
    return { status: response.status, body: await response.json().catch(() => null) };
  }

  await t.test('Admin today exposes a bounded list and full totals without member IDs', async () => {
    options.today = true;
    const response = await fetch(base + '/admin/today', { headers: { authorization: `Bearer ${token(adminId, 'ADMIN')}` } });
    assert.equal(response.status, 200);
    assert.deepEqual((await response.json()).data, { day: visit.day, entryCount: 205, memberCount: 201,
      visits: [{ id: visit.id, checkedInAt: visit.checked_in_at, memberName: 'Hội viên Test', memberEmail: 'member@example.test' }] });
  });

  await t.test('Admin today returns the business day even when no one has checked in', async () => {
    const response = await fetch(base + '/admin/today', { headers: { authorization: `Bearer ${token(adminId, 'ADMIN')}` } });
    assert.equal(response.status, 200);
    assert.deepEqual((await response.json()).data, { day: visit.day, entryCount: 0, memberCount: 0, visits: [] });
  });

  await t.test('Admin today denies Members', async () => {
    const response = await fetch(base + '/admin/today', { headers: { authorization: `Bearer ${token(memberId, 'MEMBER')}` } });
    assert.equal(response.status, 403);
    assert.equal((await response.json()).error.code, 'FORBIDDEN');
  });

  await t.test('201 writes visit, loyalty, audit and exposes visit to member history', async () => {
    const result = await scan();
    assert.equal(result.status, 201);
    assert.deepEqual(result.body.data, { id: visit.id, day: visit.day, checkedInAt: visit.checked_in_at,
      gymName: visit.gym_name, gymAddress: visit.gym_address, memberName: 'Hội viên Test', duplicated: false, loyaltyPointsEarned: 10 });
    assert.equal(statements.at(-1), 'COMMIT');
    assert.equal(audit.length, 1);
    assert.match(audit[0].sql, /FACE_CHECKIN_RECORDED/);
    const history = await fetch(base + '/me?month=2026-12', {
      headers: { authorization: `Bearer ${token(memberId, 'MEMBER')}` },
    });
    assert.equal((await history.json()).data.visits[0].id, visit.id);
  });

  for (const [name, flags, role, status, code] of [
    ['non-Admin', {}, 'MEMBER', 403, 'FORBIDDEN'],
    ['revoked Admin session', { expired: true }, 'ADMIN', 401, 'UNAUTHORIZED'],
    ['inactive member', { inactive: true }, 'ADMIN', 404, 'MEMBER_NOT_FOUND'],
    ['revoked face template', { revoked: true }, 'ADMIN', 422, 'FACE_NOT_MATCHED'],
    ['inactive package', { noPlan: true }, 'ADMIN', 403, 'GYM_PACKAGE_REQUIRED'],
    ['unconfigured gym', { noGym: true }, 'ADMIN', 503, 'GYM_NOT_CONFIGURED'],
  ]) {
    await t.test(name, async () => {
      options = flags;
      const result = await scan(role);
      assert.equal(result.status, status);
      assert.equal(result.body.error.code, code);
      assert.equal(insertedVisit, undefined);
      assert.ok(!statements.some((sql) => sql.includes('loyalty_')));
      assert.equal(audit.length, 0);
      if (role === 'ADMIN') assert.equal(statements.at(-1), 'ROLLBACK');
      else assert.deepEqual(statements, []);
    });
  }

  await t.test('only a matched app template can create a visit', async () => {
    options.unenrolled = true;
    assert.equal((await scan()).body.error.code, 'FACE_NOT_MATCHED');
    options.unenrolled = false;
    options.wrongFace = true;
    assert.equal((await scan()).body.error.code, 'FACE_NOT_MATCHED');
    options.wrongFace = false;
    options.ambiguous = true;
    assert.equal((await scan()).body.error.code, 'FACE_AMBIGUOUS');
    assert.deepEqual(statements, []);
    assert.equal(insertedVisit, undefined);
  });

  await t.test('a rejected presentation never matches or records a visit', async () => {
    options.presentationRejected = true;
    const result = await scan();
    assert.equal(result.status, 422);
    assert.equal(result.body.error.code, 'FACE_PRESENTATION_REJECTED');
    assert.deepEqual(statements, []);
    assert.equal(insertedVisit, undefined);
    assert.equal(audit.length, 0);
  });

  await t.test('duplicate returns the existing visit and does not write again', async () => {
    options.duplicate = true;
    const result = await scan();
    assert.equal(result.status, 200);
    assert.equal(result.body.data.duplicated, true);
    assert.equal(result.body.data.visit.id, visit.id);
    assert.ok(!statements.some((sql) => sql.includes('INSERT')));
    assert.equal(audit.length, 0);
  });

  await t.test('validates image and bounds body size', async () => {
    assert.equal((await scan('ADMIN', Buffer.from('not a photo').toString('base64'))).status, 422);
    assert.equal((await scan('ADMIN', 'A'.repeat(2_100_000))).status, 413);
    assert.equal((await scan('ADMIN', undefined, { memberId })).status, 422);
    assert.deepEqual(statements, []);
  });
});
