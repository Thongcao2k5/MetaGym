import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import pg from 'pg';
import sharp from 'sharp';

import { createApp } from '../src/app.js';
import {
  EVIDENCE_MAX_BYTES,
  EVIDENCE_URL_TTL_SECONDS,
  applyIncidentCreditDelta,
  buildCaseCode,
  buildSessionSnapshot,
  computeEffectiveBookingStatus,
  deriveInitialCreditStatus,
  deriveInitialDeltaApplied,
  processEvidenceImage,
  runSessionIncidentMaintenanceTick,
  signEvidenceUrlToken,
  validateSameDayMakeupWindow,
  verifyEvidenceUrlToken,
} from '../src/modules/coaching/session-incidents.service.js';
import { buildMediaStorageKey, isValidStorageKey } from '../src/storage/storage-key.js';

const SECRET = 'session-incidents-test-secret-32chars!';
const liveDbUrl = process.env.TEST_DATABASE_URL || '';

function tokenFor(id, role, sessionVersion = 0) {
  return jwt.sign({ role, sessionVersion }, SECRET, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

async function callApi(baseUrl, path, bearer, method = 'GET', body, extraHeaders = {}) {
  const isBuffer = Buffer.isBuffer(body);
  const response = await fetch(`${baseUrl}/api/v1${path}`, {
    method,
    headers: {
      ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
      ...(body === undefined ? {} : isBuffer ? {} : { 'content-type': 'application/json' }),
      ...extraHeaders,
    },
    ...(body === undefined ? {} : { body: isBuffer ? body : JSON.stringify(body) }),
  });
  let json = null;
  try {
    json = await response.json();
  } catch {}
  return { status: response.status, json };
}

function createMemoryStorage() {
  const store = new Map();
  return {
    store,
    async put(key, buffer) {
      store.set(key, buffer);
    },
    async get(key) {
      if (!store.has(key)) throw Object.assign(new Error('ENOENT'), { code: 'ENOENT' });
      return store.get(key);
    },
    async remove(key) {
      store.delete(key);
    },
  };
}

// ---------- UNIT TESTS ----------

test('storage key follows coaching/session-incidents/<uuid>.<ext>', () => {
  const id = randomUUID();
  const key = buildMediaStorageKey('SESSION_INCIDENT', id, 'jpeg');
  assert.equal(key, `coaching/session-incidents/${id}.jpg`);
  assert.equal(isValidStorageKey(key), true);
});

test('processEvidenceImage validates magic bytes, enforces 10MB limit, strips EXIF/GPS', async () => {
  // Create a JPEG containing synthetic EXIF data
  const jpegWithExif = await sharp({
    create: { width: 64, height: 64, channels: 3, background: { r: 255, g: 94, b: 54 } },
  })
    .withMetadata({ exif: { IFD0: { ImageDescription: 'GPS-SECRET-LOCATION' } } })
    .jpeg({ quality: 90 })
    .toBuffer();

  const beforeMeta = await sharp(jpegWithExif).metadata();
  assert.ok(beforeMeta.exif && beforeMeta.exif.length > 0, 'source fixture should contain EXIF');

  const processed = await processEvidenceImage(jpegWithExif, 'photo.jpg');
  assert.equal(processed.mimeType, 'image/jpeg');
  assert.equal(processed.extension, 'jpg');
  const afterMeta = await sharp(processed.buffer).metadata();
  assert.equal(afterMeta.exif, undefined, 'EXIF metadata must be stripped');

  // Accept valid PNG and WebP
  const pngBuf = await sharp({
    create: { width: 16, height: 16, channels: 4, background: { r: 10, g: 20, b: 30, alpha: 1 } },
  }).png().toBuffer();
  assert.equal((await processEvidenceImage(pngBuf, 'a.png')).mimeType, 'image/png');

  const webpBuf = await sharp({
    create: { width: 16, height: 16, channels: 3, background: { r: 10, g: 20, b: 30 } },
  }).webp().toBuffer();
  assert.equal((await processEvidenceImage(webpBuf, 'a.webp')).mimeType, 'image/webp');

  // Reject spoofed/non-allowed formats (SVG, PDF, GIF)
  await assert.rejects(
    () => processEvidenceImage(Buffer.from('<svg xmlns="http://www.w3.org/2000/svg"></svg>'), 'evil.jpg'),
    (err) => err.code === 'INVALID_EVIDENCE_FORMAT' && err.status === 422,
  );
  await assert.rejects(
    () => processEvidenceImage(Buffer.from('GIF89a\x01\x00\x01\x00'), 'anim.gif'),
    (err) => err.code === 'INVALID_EVIDENCE_FORMAT' && err.status === 422,
  );
  // Reject > 10MB
  await assert.rejects(
    () => processEvidenceImage(Buffer.alloc(EVIDENCE_MAX_BYTES + 1, 0xff), 'big.jpg'),
    (err) => err.code === 'EVIDENCE_TOO_LARGE' && err.status === 413,
  );
});

test('evidence signed URL token enforces 15-minute TTL and rejects tampering', () => {
  const incId = randomUUID();
  const evId = randomUUID();
  const nowUnix = Math.floor(Date.now() / 1000);
  const expires = nowUnix + EVIDENCE_URL_TTL_SECONDS;
  const sig = signEvidenceUrlToken(SECRET, incId, evId, expires);

  assert.equal(verifyEvidenceUrlToken(SECRET, incId, evId, expires, sig), true);
  assert.equal(verifyEvidenceUrlToken(SECRET, incId, evId, expires, `${sig.slice(0, -1)}x`), false);
  assert.equal(verifyEvidenceUrlToken(SECRET, incId, evId, nowUnix - 1, sig), false);
  // Reject > 15m TTL even if signed
  const tooLong = nowUnix + EVIDENCE_URL_TTL_SECONDS + 120;
  const tooLongSig = signEvidenceUrlToken(SECRET, incId, evId, tooLong);
  assert.equal(verifyEvidenceUrlToken(SECRET, incId, evId, tooLong, tooLongSig), false);
});

test('buildSessionSnapshot never leaks private Member journal, health, injury, or measurement fields', () => {
  const snap = buildSessionSnapshot({
    id: randomUUID(),
    entitlement_id: randomUUID(),
    starts_at: '2026-12-24T09:00:00+07:00',
    ends_at: '2026-12-24T10:30:00+07:00',
    booking_date: '2026-12-24',
    status: 'COMPLETED',
    charged_at: '2026-12-24T10:35:00+07:00',
    member_id: randomUUID(),
    member_name: 'Nguyễn Minh',
    coach_id: randomUUID(),
    coach_name: 'Lê Nam',
    // Sensitive fields that MUST be ignored
    health_notes: 'SECRET_HEALTH',
    injury_notes: 'SECRET_INJURY',
    journal_entries: 'SECRET_JOURNAL',
    weight_kg: 72,
    body_fat_percent: 18,
    dietary_preferences: 'SECRET_DIET',
  });
  const json = JSON.stringify(snap);
  assert.ok(!json.includes('SECRET_'));
  assert.equal('healthNotes' in snap, false);
  assert.equal('injuryNotes' in snap, false);
  assert.equal('journalEntries' in snap, false);
  assert.equal('weightKg' in snap, false);
  assert.equal('bodyFatPercent' in snap, false);
  assert.equal(buildCaseCode(15, new Date('2026-12-24T00:00:00Z')), 'PA-2026-015');
  assert.equal(
    computeEffectiveBookingStatus('BOOKED', '2026-12-24T03:00:00Z', new Date('2026-12-24T03:01:00Z')),
    'AWAITING_CONFIRMATION',
  );
  assert.equal(deriveInitialCreditStatus({ status: 'BOOKED', charged_at: null }), 'HELD');
  assert.equal(deriveInitialCreditStatus({ status: 'COMPLETED', charged_at: '2026-12-24T04:00:00Z' }), 'CHARGED');
  assert.equal(deriveInitialDeltaApplied({ charged_at: null }), 0);
  assert.equal(deriveInitialDeltaApplied({ charged_at: '2026-12-24T04:00:00Z' }), -1);
});

test('validateSameDayMakeupWindow enforces same-day, gym hours, Coach working hours, and overlap', async () => {
  const booking = {
    id: randomUUID(),
    coach_id: randomUUID(),
    starts_at: '2026-12-24T17:00:00+07:00',
    ends_at: '2026-12-24T18:30:00+07:00',
  };

  // Valid +30m (18:30 -> 19:00) within coach slots (17:00..20:00) and zero overlap
  const validClient = {
    async query(sql) {
      if (sql.includes('coach_weekly_slots')) {
        return { rows: [{ start_minute: 17 * 60 }, { start_minute: 18 * 60 + 30 }] };
      }
      return { rows: [] };
    },
  };
  const ok = await validateSameDayMakeupWindow(validClient, { booking, extraMinutes: 30 });
  assert.equal(ok.extraMinutes, 30);
  assert.equal(ok.makeupEndsAt, '2026-12-24T12:00:00.000Z'); // 19:00 ICT

  // Reject cross-day
  await assert.rejects(
    () => validateSameDayMakeupWindow(validClient, {
      booking: { ...booking, starts_at: '2026-12-24T21:30:00+07:00', ends_at: '2026-12-24T23:00:00+07:00' },
      extraMinutes: 90,
    }),
    (err) => err.code === 'MAKEUP_CROSS_DAY_NOT_ALLOWED',
  );

  // Reject outside gym hours (after 22:00 ICT)
  await assert.rejects(
    () => validateSameDayMakeupWindow(validClient, {
      booking: { ...booking, starts_at: '2026-12-24T20:00:00+07:00', ends_at: '2026-12-24T21:30:00+07:00' },
      extraMinutes: 45,
    }),
    (err) => err.code === 'MAKEUP_OUTSIDE_GYM_HOURS',
  );

  // Reject outside Coach working hours
  await assert.rejects(
    () => validateSameDayMakeupWindow(validClient, { booking, extraMinutes: 120 }), // ends 20:30 > 20:00
    (err) => err.code === 'MAKEUP_OUTSIDE_COACH_HOURS',
  );

  // Reject overlapping booking
  const conflictClient = {
    async query(sql) {
      if (sql.includes('coach_weekly_slots')) {
        return { rows: [{ start_minute: 17 * 60 }, { start_minute: 18 * 60 + 30 }] };
      }
      if (sql.includes('coach_bookings')) {
        return { rows: [{ id: randomUUID() }] };
      }
      return { rows: [] };
    },
  };
  await assert.rejects(
    () => validateSameDayMakeupWindow(conflictClient, { booking, extraMinutes: 30 }),
    (err) => err.code === 'MAKEUP_SLOT_CONFLICT',
  );
});

test('applyIncidentCreditDelta handles idempotency, release-hold, completed refund, reopen unrecoverable without negative balance', async () => {
  const mkClient = (state) => ({
    async query(sql, params) {
      if (sql.includes('FROM coach_entitlements') && sql.includes('FOR UPDATE')) {
        return { rows: [{ ...state }] };
      }
      if (sql.includes('UPDATE coach_entitlements') && sql.includes('remaining_sessions - 1')) {
        if (state.remaining_sessions <= 0) return { rows: [] };
        state.remaining_sessions -= 1;
        return { rows: [{ ...state }] };
      }
      if (sql.includes('UPDATE coach_entitlements') && sql.includes('remaining_sessions + 1')) {
        if (state.remaining_sessions >= state.total_sessions) return { rows: [] };
        state.remaining_sessions += 1;
        return { rows: [{ ...state }] };
      }
      if (sql.includes('UPDATE coach_relationships')) return { rowCount: 0, rows: [] };
      if (sql.includes('FROM coach_bookings') && sql.includes('count(*)')) {
        return { rows: [{ count: state.otherBooked ?? 0 }] };
      }
      if (sql.includes('FROM session_incidents si')) {
        return { rows: [{ count: state.otherHeld ?? 0 }] };
      }
      return { rows: [] };
    },
  });

  // 1) Release hold on uncharged booking: 0 -> 0 (NO +1!)
  const s1 = { id: randomUUID(), relationship_id: randomUUID(), remaining_sessions: 4, total_sessions: 10, status: 'ACTIVE' };
  const r1 = await applyIncidentCreditDelta(mkClient(s1), {
    incident: { id: randomUUID(), entitlement_id: s1.id, entitlement_delta_applied: 0 },
    targetDelta: 0,
    actorId: randomUUID(),
  });
  assert.equal(r1.deltaApplied, 0);
  assert.equal(s1.remaining_sessions, 4);

  // 2) Refund completed booking: -1 -> 0 (+1)
  const r2 = await applyIncidentCreditDelta(mkClient(s1), {
    incident: { id: randomUUID(), entitlement_id: s1.id, entitlement_delta_applied: -1 },
    targetDelta: 0,
    actorId: randomUUID(),
  });
  assert.equal(r2.deltaApplied, 1);
  assert.equal(s1.remaining_sessions, 5);

  // 3) Reopen charge when refunded credit was already spent on another booking -> UNRECOVERABLE_USED_CREDIT
  const s3 = { id: randomUUID(), relationship_id: randomUUID(), remaining_sessions: 1, total_sessions: 10, status: 'ACTIVE', otherBooked: 1 };
  const r3 = await applyIncidentCreditDelta(mkClient(s3), {
    incident: { id: randomUUID(), entitlement_id: s3.id, entitlement_delta_applied: 0 },
    targetDelta: -1,
    actorId: randomUUID(),
    isReopen: true,
  });
  assert.equal(r3.exception, 'UNRECOVERABLE_USED_CREDIT');
  assert.equal(r3.deltaApplied, 0);
  assert.equal(s3.remaining_sessions, 1, 'must never create negative balance or steal booked credit');

  // 4) Refund when already at total_sessions -> NEEDS_RECONCILIATION
  const s4 = { id: randomUUID(), relationship_id: randomUUID(), remaining_sessions: 10, total_sessions: 10, status: 'ACTIVE' };
  const r4 = await applyIncidentCreditDelta(mkClient(s4), {
    incident: { id: randomUUID(), entitlement_id: s4.id, entitlement_delta_applied: -1 },
    targetDelta: 0,
    actorId: randomUUID(),
  });
  assert.equal(r4.exception, 'NEEDS_RECONCILIATION');
  assert.equal(s4.remaining_sessions, 10);
});

test('runSessionIncidentMaintenanceTick cleans 24h orphans & purges 180d evidence', async () => {
  const storage = createMemoryStorage();
  await storage.put('coaching/session-incidents/orphan.jpg', Buffer.from('orphan'));
  await storage.put('coaching/session-incidents/old.jpg', Buffer.from('old'));

  const deletedQueries = [];
  const fakeDb = {
    async query(sql) {
      if (sql.includes('UPDATE session_incidents si') && sql.includes('evidence_purged_at')) {
        return { rows: [{ id: 'inc-old' }] };
      }
      if (sql.includes("ev.status = 'STAGED'")) {
        return { rows: [{ id: 'ev-orphan', media_asset_id: 'm-orphan', storage_key: 'coaching/session-incidents/orphan.jpg' }] };
      }
      if (sql.includes("ev.status = 'ATTACHED'")) {
        return { rows: [{ incident_id: 'inc-old', evidence_id: 'ev-old', media_asset_id: 'm-old', storage_key: 'coaching/session-incidents/old.jpg' }] };
      }
      if (sql.includes('INSERT INTO session_incident_audit_logs')) {
        deletedQueries.push('audit');
        return { rows: [] };
      }
      return { rows: [] };
    },
  };

  const stats = await runSessionIncidentMaintenanceTick({ database: fakeDb, imageStorage: storage });
  assert.equal(stats.orphansCleaned, 1);
  assert.equal(stats.evidencePurged, 1);
  assert.equal(storage.store.has('coaching/session-incidents/orphan.jpg'), false);
  assert.equal(storage.store.has('coaching/session-incidents/old.jpg'), false);
  assert.ok(deletedQueries.includes('audit'));
});

test('HTTP RBAC: strict ADMIN gate, unilateral NO_SHOW blocked (409), new Coach blocked (403)', async (t) => {
  const users = new Map();
  const memberId = randomUUID();
  const oldCoachId = randomUUID();
  const newCoachId = randomUUID();
  const staffId = randomUUID();
  const adminId = randomUUID();
  const bookingId = randomUUID();
  const incId = randomUUID();

  for (const [id, role] of [
    [memberId, 'MEMBER'],
    [oldCoachId, 'COACH'],
    [newCoachId, 'COACH'],
    [staffId, 'STAFF'],
    [adminId, 'ADMIN'],
  ]) {
    users.set(id, { id, role, status: 'ACTIVE', session_version: 0, full_name: `${role} User`, position_code: role === 'STAFF' ? 'MANAGER' : null });
  }

  const fakeClient = {
    async query(sql, params) {
      if (sql === 'BEGIN' || sql === 'COMMIT' || sql === 'ROLLBACK') return { rows: [] };
      if (sql.includes('FROM coach_bookings b')) {
        return {
          rows: [{
            id: bookingId,
            entitlement_id: randomUUID(),
            member_id: memberId,
            coach_id: oldCoachId,
            starts_at: '2026-12-24T09:00:00+07:00',
            ends_at: '2026-12-24T10:30:00+07:00',
            booking_date: '2026-12-24',
            status: 'BOOKED',
            member_name: 'Member',
            coach_name: 'Old Coach',
            plan_name: 'Gói 12 buổi',
            entitlement_status: 'ACTIVE',
            total_sessions: 12,
            remaining_sessions: 5,
            relationship_status: 'ENDED',
          }],
        };
      }
      if (sql.includes('FROM session_incidents si')) {
        return {
          rows: [{
            id: incId,
            case_code: 'PA-2026-001',
            booking_id: bookingId,
            entitlement_id: randomUUID(),
            member_id: memberId,
            coach_id: oldCoachId,
            incident_status: 'AWAITING_EXPLANATION',
            credit_status: 'HELD',
            booking_status: 'BOOKED',
            booking_starts_at: '2026-12-24T09:00:00+07:00',
            booking_ends_at: '2026-12-24T10:30:00+07:00',
            relationship_status: 'ENDED',
          }],
        };
      }
      return { rows: [] };
    },
    release() {},
  };

  const fakeDb = {
    async connect() { return fakeClient; },
    async query(sql, params) {
      if (sql.includes('FROM users') && params?.[0]) {
        const u = users.get(params[0]);
        return { rows: u ? [u] : [] };
      }
      return { rows: [] };
    },
  };

  const app = createApp({ database: fakeDb, jwtSecret: SECRET, nodeEnv: 'test' });
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  const baseUrl = `http://127.0.0.1:${server.address().port}`;
  t.after(() => new Promise((resolve) => server.close(resolve)));

  // 1) Unilateral NO_SHOW blocked with 409
  const noShow = await callApi(baseUrl, `/coach-bookings/${bookingId}`, tokenFor(oldCoachId, 'COACH'), 'PATCH', {
    action: 'NO_SHOW',
  });
  assert.equal(noShow.status, 409);
  assert.equal(noShow.json.error.code, 'USE_SESSION_INCIDENT_FLOW');

  // 2) Strict ADMIN gate rejects STAFF/MANAGER, COACH, MEMBER
  for (const [uid, role] of [[staffId, 'STAFF'], [oldCoachId, 'COACH'], [memberId, 'MEMBER']]) {
    const res1 = await callApi(baseUrl, '/admin/session-incidents', tokenFor(uid, role));
    assert.equal(res1.status, 403, `${role} must not access /admin/session-incidents`);
    const res2 = await callApi(baseUrl, '/admin/coach-bookings/review-queue', tokenFor(uid, role));
    assert.equal(res2.status, 403, `${role} must not access review-queue`);
  }

  // 3) New Coach gets 403 on booking detail & incident detail
  const newCoachBooking = await callApi(baseUrl, `/coach-bookings/${bookingId}/detail`, tokenFor(newCoachId, 'COACH'));
  assert.equal(newCoachBooking.status, 403);
  const newCoachIncident = await callApi(baseUrl, `/session-incidents/${incId}`, tokenFor(newCoachId, 'COACH'));
  assert.equal(newCoachIncident.status, 403);

  // 4) Expired signed evidence URL returns 403
  const expiredRes = await callApi(baseUrl, `/session-incidents/${incId}/evidence/${randomUUID()}/content?expires=1000&sig=bad`, null);
  assert.equal(expiredRes.status, 403);
  assert.equal(expiredRes.json.error.code, 'EVIDENCE_URL_EXPIRED');
});

// ---------- FULL POSTGRESQL INTEGRATION TEST ----------

test(
  'Session Incidents (Postgres): full A1–A5, §9, §10.3, §10.4, §10.6, §10.7 lifecycle',
  { skip: !liveDbUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: liveDbUrl });
    const storage = createMemoryStorage();
    const app = createApp({ database, jwtSecret: SECRET, nodeEnv: 'test', imageStorage: storage });
    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;

    const adminId = randomUUID();
    const memberId = randomUUID();
    const oldCoachId = randomUUID();
    const newCoachId = randomUUID();
    const reqId = randomUUID();
    const relId = randomUUID();
    const holdId = randomUUID();
    const entId = randomUUID();
    const bkConfirmId = randomUUID();
    const bkA1Id = randomUUID();
    const bkCompletedId = randomUUID();
    const bkNoShowId = randomUUID();
    const bkMakeupId = randomUUID();

    const extraMemberIds = [];
    const extraEntIds = [];
    const extraHoldIds = [];
    const extraRelIds = [];
    const extraReqIds = [];

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      const allMemberIds = [memberId, ...extraMemberIds];
      const allEntIds = [entId, ...extraEntIds];
      const allHoldIds = [holdId, ...extraHoldIds];
      const allRelIds = [relId, ...extraRelIds];
      const allReqIds = [reqId, ...extraReqIds];
      const userIds = [...allMemberIds, oldCoachId, newCoachId, ...(createdAdmin ? [adminId] : [])];
      await database.query(`DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])`, [userIds]);
      await database.query(`UPDATE session_incidents SET current_resolution_id = NULL WHERE member_id = ANY($1::uuid[])`, [allMemberIds]);
      await database.query(`DELETE FROM session_incidents WHERE member_id = ANY($1::uuid[])`, [allMemberIds]);
      await database.query(`DELETE FROM media_assets WHERE owner_id = ANY($1::uuid[])`, [userIds]);
      await database.query(`DELETE FROM coach_bookings WHERE member_id = ANY($1::uuid[])`, [allMemberIds]);
      await database.query(`DELETE FROM coach_entitlements WHERE id = ANY($1::uuid[])`, [allEntIds]);
      await database.query(`DELETE FROM coach_payment_holds WHERE id = ANY($1::uuid[])`, [allHoldIds]);
      await database.query(`DELETE FROM coach_relationships WHERE id = ANY($1::uuid[])`, [allRelIds]);
      await database.query(`DELETE FROM coach_requests WHERE id = ANY($1::uuid[])`, [allReqIds]);
      await database.query(`DELETE FROM coach_weekly_slots WHERE coach_id = ANY($1::uuid[])`, [[oldCoachId, newCoachId]]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [[oldCoachId, newCoachId]]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])`, [allMemberIds]);
      await database.query(`DELETE FROM users WHERE id = ANY($1::uuid[])`, [userIds]);
      await database.end();
    });

    let effectiveAdminId = adminId;
    let createdAdmin = false;
    const existingAdmin = (await database.query(`SELECT id FROM users WHERE role = 'ADMIN' AND status = 'ACTIVE' LIMIT 1`)).rows[0];
    if (existingAdmin) {
      effectiveAdminId = existingAdmin.id;
    } else {
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, $2, 'hash', 'ADMIN', 'Admin Test', 'ACTIVE')`,
        [adminId, `si-${adminId}@test.local`],
      );
      createdAdmin = true;
    }
    for (const [id, role, name] of [
      [memberId, 'MEMBER', 'Member Test'],
      [oldCoachId, 'COACH', 'Old Coach'],
      [newCoachId, 'COACH', 'New Coach'],
    ]) {
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, $2, 'hash', $3, $4, 'ACTIVE')`,
        [id, `si-${id}@test.local`, role, name],
      );
    }
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8), ($2, 8)`, [oldCoachId, newCoachId]);
    await database.query(
      `INSERT INTO member_profiles (user_id, gender, height_cm, weight_kg, fitness_goal, health_notes, health_declaration_completed_at)
       VALUES ($1, 'MALE', 175, 70, 'Strength', 'PRIVATE_HEALTH_SECRET', now())`,
      [memberId],
    );
    await database.query(
      `INSERT INTO coach_requests (id, member_id, coach_id, message, status, requested_at, decided_at)
       VALUES ($1, $2, $3, 'SI Test', 'ACCEPTED', now(), now())`,
      [reqId, memberId, oldCoachId],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`,
      [relId, memberId, oldCoachId],
    );
    await database.query(
      `INSERT INTO coach_payment_holds (id, member_id, coach_id, plan_code, plan_name, amount, session_count, duration_days, request_key, status, created_at, expires_at, settled_at)
       VALUES ($1, $2, $3, 'BASIC', 'Gói 10 buổi', 5000000, 10, 60, $4, 'CONSUMED', now() - interval '10 days', now() - interval '10 days' + interval '15 minutes', now() - interval '10 days' + interval '1 minute')`,
      [holdId, memberId, oldCoachId, randomUUID()],
    );
    await database.query(
      `INSERT INTO coach_entitlements (id, hold_id, original_hold_id, relationship_id, member_id, coach_id, plan_code, plan_name, snapshot_price, status, total_sessions, remaining_sessions, duration_days, starts_on, original_ends_on, ends_on)
       VALUES ($1, $2, $2, $3, $4, $5, 'PT10', 'Gói 10 buổi', 5000000, 'ACTIVE', 10, 6, 60, CURRENT_DATE - 10, CURRENT_DATE + 49, CURRENT_DATE + 49)`,
      [entId, holdId, relId, memberId, oldCoachId],
    );

    const now = Date.now();
    const iso = (offsetHours) => new Date(now + offsetHours * 3600000).toISOString();

    async function seedScenarioMember(label) {
      const mId = randomUUID();
      const rqId = randomUUID();
      const rlId = randomUUID();
      const hId = randomUUID();
      const eId = randomUUID();
      extraMemberIds.push(mId);
      extraReqIds.push(rqId);
      extraRelIds.push(rlId);
      extraHoldIds.push(hId);
      extraEntIds.push(eId);
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, $2, 'hash', 'MEMBER', $3, 'ACTIVE')`,
        [mId, `si-${label}-${mId}@test.local`, `Member ${label}`],
      );
      await database.query(
        `INSERT INTO member_profiles (user_id, gender, height_cm, weight_kg, fitness_goal, health_notes, health_declaration_completed_at)
         VALUES ($1, 'MALE', 175, 70, 'Strength', 'PRIVATE_HEALTH_SECRET', now())`,
        [mId],
      );
      await database.query(
        `INSERT INTO coach_requests (id, member_id, coach_id, message, status, requested_at, decided_at)
         VALUES ($1, $2, $3, 'SI Test', 'ACCEPTED', now(), now())`,
        [rqId, mId, oldCoachId],
      );
      await database.query(
        `INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`,
        [rlId, mId, oldCoachId],
      );
      await database.query(
        `INSERT INTO coach_payment_holds (id, member_id, coach_id, plan_code, plan_name, amount, session_count, duration_days, request_key, status, created_at, expires_at, settled_at)
         VALUES ($1, $2, $3, 'BASIC', 'Gói 10 buổi', 5000000, 10, 60, $4, 'CONSUMED', now() - interval '10 days', now() - interval '10 days' + interval '15 minutes', now() - interval '10 days' + interval '1 minute')`,
        [hId, mId, oldCoachId, randomUUID()],
      );
      await database.query(
        `INSERT INTO coach_entitlements (id, hold_id, original_hold_id, relationship_id, member_id, coach_id, plan_code, plan_name, snapshot_price, status, total_sessions, remaining_sessions, duration_days, starts_on, original_ends_on, ends_on)
         VALUES ($1, $2, $2, $3, $4, $5, 'BASIC', 'Gói 10 buổi', 5000000, 'ACTIVE', 10, 6, 60, CURRENT_DATE - 10, CURRENT_DATE + 49, CURRENT_DATE + 49)`,
        [eId, hId, rlId, mId, oldCoachId],
      );
      return { mId, eId, token: tokenFor(mId, 'MEMBER') };
    }

    // Main member covers bkConfirmId (-3h..-1.5h) and bkA1Id (-27h..-25.5h)
    await database.query(
      `INSERT INTO coach_bookings (id, entitlement_id, member_id, coach_id, starts_at, ends_at, status) VALUES
       ($1, $3, $4, $5, $6, $7, 'BOOKED'),
       ($2, $3, $4, $5, $8, $9, 'BOOKED')`,
      [bkConfirmId, bkA1Id, entId, memberId, oldCoachId, iso(-3), iso(-1.5), iso(-27), iso(-25.5)],
    );
    const mComp = await seedScenarioMember('comp');
    await database.query(
      `INSERT INTO coach_bookings (id, entitlement_id, member_id, coach_id, starts_at, ends_at, status, charged_at, resolved_at, resolved_by)
       VALUES ($1, $2, $3, $4, $5, $6, 'COMPLETED', $6, $6, $4)`,
      [bkCompletedId, mComp.eId, mComp.mId, oldCoachId, iso(-10), iso(-8.5)],
    );
    const mNoShow = await seedScenarioMember('noshow');
    await database.query(
      `INSERT INTO coach_bookings (id, entitlement_id, member_id, coach_id, starts_at, ends_at, status)
       VALUES ($1, $2, $3, $4, $5, $6, 'BOOKED')`,
      [bkNoShowId, mNoShow.eId, mNoShow.mId, oldCoachId, iso(-14), iso(-12.5)],
    );

    const adminTok = tokenFor(effectiveAdminId, 'ADMIN');
    const memberTok = tokenFor(memberId, 'MEMBER');
    const oldCoachTok = tokenFor(oldCoachId, 'COACH');
    const newCoachTok = tokenFor(newCoachId, 'COACH');

    // 1. KB1: Confirm complete idempotency (-1 credit once!)
    const [c1, c2] = await Promise.all([
      callApi(baseUrl, `/coach-bookings/${bkConfirmId}/confirm-complete`, oldCoachTok, 'POST'),
      callApi(baseUrl, `/coach-bookings/${bkConfirmId}/confirm-complete`, oldCoachTok, 'POST'),
    ]);
    assert.equal(c1.status, 200);
    assert.equal(c2.status, 200);
    const { rows: [entAfterConfirm] } = await database.query(`SELECT remaining_sessions FROM coach_entitlements WHERE id = $1`, [entId]);
    assert.equal(Number(entAfterConfirm.remaining_sessions), 5, 'concurrent confirm must only deduct 1 credit');

    // 2. A1: Report on unconfirmed booking locks Coach confirm with 409 INCIDENT_LOCK_ACTIVE
    const a1Rep = await callApi(baseUrl, `/coach-bookings/${bkA1Id}/incident`, memberTok, 'POST', {
      primaryIssueType: 'INAPPROPRIATE_BEHAVIOR',
      sessionOutcome: 'STOPPED',
      desiredOutcomes: ['REFUND_CREDIT'],
      description: 'Coach có thái độ chưa phù hợp trong buổi tập.',
    });
    assert.equal(a1Rep.status, 201);
    assert.equal(a1Rep.json.data.creditStatus, 'HELD');
    assert.equal(a1Rep.json.data.conductMonitoringFlag, true);

    const lockedConfirm = await callApi(baseUrl, `/coach-bookings/${bkA1Id}/confirm-complete`, oldCoachTok, 'POST');
    assert.equal(lockedConfirm.status, 409);
    assert.equal(lockedConfirm.json.error.code, 'INCIDENT_LOCK_ACTIVE');

    // 3. A2+A3+§9: Completed session self-refund preserves COMPLETED, +1 credit, sets conduct + self-refund flags
    const compRep = await callApi(baseUrl, `/coach-bookings/${bkCompletedId}/incident`, mComp.token, 'POST', {
      primaryIssueType: 'INAPPROPRIATE_BEHAVIOR',
      sessionOutcome: 'CONTINUED',
      desiredOutcomes: ['REFUND_CREDIT'],
      description: 'Buổi đã xác nhận hoàn thành nhưng Coach làm việc riêng.',
    });
    assert.equal(compRep.status, 201);
    const compIncId = compRep.json.data.id;

    const compProp = await callApi(baseUrl, `/session-incidents/${compIncId}/proposals`, oldCoachTok, 'POST', {
      proposalType: 'REFUND_AND_CANCEL',
      summary: 'Coach xin lỗi và đề xuất hoàn lại 1 lượt cho Hội viên.',
    });
    assert.equal(compProp.status, 201);
    const propId = compProp.json.data.activeProposal.id;

    const compAccept = await callApi(baseUrl, `/session-incidents/${compIncId}/proposals/${propId}/respond`, mComp.token, 'POST', {
      accept: true,
      version: 1,
    });
    assert.equal(compAccept.status, 200);
    assert.equal(compAccept.json.data.rawBookingStatus, 'COMPLETED', '§9 must preserve COMPLETED');
    assert.equal(compAccept.json.data.incidentStatus, 'RESOLVED');
    assert.equal(compAccept.json.data.creditStatus, 'REFUNDED');
    assert.equal(compAccept.json.data.settlementType, 'SELF_AGREED');
    assert.equal(compAccept.json.data.conductMonitoringFlag, true);
    assert.equal(compAccept.json.data.selfRefundMonitoringFlag, true);
    const { rows: [entAfterRefund] } = await database.query(`SELECT remaining_sessions FROM coach_entitlements WHERE id = $1`, [mComp.eId]);
    assert.equal(Number(entAfterRefund.remaining_sessions), 7, 'refunding completed session must add +1 credit');

    // 4. §10.7: Admin reopen preserves previous resolution, halts 180d purge, does NOT auto-reverse credit
    const reopen = await callApi(baseUrl, `/admin/session-incidents/${compIncId}/reopen`, adminTok, 'POST', {
      reason: 'Có căn cứ mới cần đối soát lại quyền lợi.',
    });
    assert.equal(reopen.status, 200);
    assert.equal(reopen.json.data.incidentStatus, 'ADMIN_REVIEW');
    assert.equal(reopen.json.data.evidencePurgeAt, null, 'reopen must halt 180d purge');
    assert.equal(reopen.json.data.previousResolutions.length, 1);
    const { rows: [entAfterReopen] } = await database.query(`SELECT remaining_sessions FROM coach_entitlements WHERE id = $1`, [mComp.eId]);
    assert.equal(Number(entAfterReopen.remaining_sessions), 7, 'reopen must NOT auto-reverse credit');

    // 5. A4+A5: Coach NO_SHOW -> Member agrees -> CANCELLED + MEMBER_NO_SHOW + CHARGED (-1)
    const nsRep = await callApi(baseUrl, `/coach-bookings/${bkNoShowId}/incident`, oldCoachTok, 'POST', {
      primaryIssueType: 'NO_SHOW',
      sessionOutcome: 'NOT_HAPPENED',
      description: 'Hội viên không có mặt sau 15 phút chờ.',
    });
    assert.equal(nsRep.status, 201);
    const nsIncId = nsRep.json.data.id;

    const nsAgree = await callApi(baseUrl, `/session-incidents/${nsIncId}/explanations`, mNoShow.token, 'POST', {
      content: 'Tôi xác nhận vắng mặt và đồng ý trừ 1 lượt.',
      confirmMemberNoShowAgree: true,
    });
    assert.equal(nsAgree.status, 200);
    assert.equal(nsAgree.json.data.rawBookingStatus, 'CANCELLED');
    assert.equal(nsAgree.json.data.sessionCancelReason, 'MEMBER_NO_SHOW');
    assert.equal(nsAgree.json.data.creditStatus, 'CHARGED');
    assert.equal(nsAgree.json.data.settlementType, 'SELF_AGREED');

    // 6. §10.4: 5-photo cap & signed URL
    const samplePng = await sharp({
      create: { width: 12, height: 12, channels: 3, background: { r: 200, g: 100, b: 50 } },
    }).png().toBuffer();
    for (let i = 0; i < 5; i += 1) {
      const up = await callApi(
        baseUrl,
        `/session-incidents/${a1Rep.json.data.id}/evidence`,
        memberTok,
        'POST',
        samplePng,
        { 'content-type': 'image/png', 'x-file-name': `ev-${i}.png` },
      );
      assert.equal(up.status, 201);
      if (i === 0) {
        const access = await callApi(
          baseUrl,
          `/session-incidents/${a1Rep.json.data.id}/evidence/${up.json.data.id}/access-url`,
          memberTok,
        );
        assert.equal(access.status, 200);
        assert.ok(access.json.data.url.includes('/content?expires='));
        const contentRes = await fetch(`${baseUrl}${access.json.data.url}`);
        assert.equal(contentRes.status, 200);
      }
    }
    const overCap = await callApi(
      baseUrl,
      `/session-incidents/${a1Rep.json.data.id}/evidence`,
      memberTok,
      'POST',
      samplePng,
      { 'content-type': 'image/png', 'x-file-name': 'ev-6.png' },
    );
    assert.equal(overCap.status, 409);
    assert.equal(overCap.json.error.code, 'EVIDENCE_LIMIT_REACHED');

    // 7. §10.6: Privacy & New Coach blocked on live DB
    const detailSafe = await callApi(baseUrl, `/coach-bookings/${bkA1Id}/detail`, oldCoachTok);
    assert.equal(detailSafe.status, 200);
    assert.ok(!JSON.stringify(detailSafe.json).includes('PRIVATE_HEALTH_SECRET'));
    assert.equal(detailSafe.json.data.permissions.canViewPrivateJournal, false);

    const ncBlocked = await callApi(baseUrl, `/session-incidents/${a1Rep.json.data.id}`, newCoachTok);
    assert.equal(ncBlocked.status, 403);

    // 8. Dashboard counters
    const dash = await callApi(baseUrl, '/admin/dashboard', adminTok);
    assert.equal(dash.status, 200);
    assert.ok(dash.json.data.sessionIncidents.pendingCount >= 2);

    // 9. Anti-spam & role-state guards (#71)
    const a1IncId = a1Rep.json.data.id;
    // a) Reporter (Member) cannot self-explain their own report
    const selfExp = await callApi(baseUrl, `/session-incidents/${a1IncId}/explanations`, memberTok, 'POST', {
      content: 'Tôi tự giải trình báo cáo của mình.',
    });
    assert.equal(selfExp.status, 409);
    assert.equal(selfExp.json.error.code, 'NOT_EXPECTED_TO_EXPLAIN');
    assert.equal(a1Rep.json.data.permissions.canSubmitExplanation, false);

    // b) Escalate already in ADMIN_REVIEW -> 409 ALREADY_IN_ADMIN_REVIEW (no duplicate audit row)
    const escDup = await callApi(baseUrl, `/session-incidents/${a1IncId}/escalate`, oldCoachTok, 'POST', {
      reason: 'Nhờ Admin hỗ trợ lần 2.',
    });
    assert.equal(escDup.status, 409);
    assert.equal(escDup.json.error.code, 'ALREADY_IN_ADMIN_REVIEW');

    // c) Responder (Coach) submits 1 explanation -> second attempt blocked with EXPLANATION_ALREADY_SUBMITTED
    const coachExp1 = await callApi(baseUrl, `/session-incidents/${a1IncId}/explanations`, oldCoachTok, 'POST', {
      content: 'Coach giải trình lý do kẹt xe.',
    });
    assert.equal(coachExp1.status, 200);
    assert.equal(coachExp1.json.data.permissions.hasSubmittedExplanation, true);
    assert.equal(coachExp1.json.data.permissions.canSubmitExplanation, false);
    const coachExp2 = await callApi(baseUrl, `/session-incidents/${a1IncId}/explanations`, oldCoachTok, 'POST', {
      content: 'Coach cố gửi giải trình lần 2.',
    });
    assert.equal(coachExp2.status, 409);
    assert.equal(coachExp2.json.error.code, 'EXPLANATION_ALREADY_SUBMITTED');

    // d) Pending proposal spam blocked (409 PROPOSAL_ALREADY_PENDING)
    const prop1 = await callApi(baseUrl, `/session-incidents/${a1IncId}/proposals`, oldCoachTok, 'POST', {
      proposalType: 'REFUND_AND_CANCEL',
      summary: 'Đề xuất lần 1 trả lại lượt tập.',
    });
    assert.equal(prop1.status, 201);
    assert.equal(prop1.json.data.permissions.hasPendingProposalByMe, true);
    assert.equal(prop1.json.data.permissions.canSendProposal, false);
    const prop2 = await callApi(baseUrl, `/session-incidents/${a1IncId}/proposals`, oldCoachTok, 'POST', {
      proposalType: 'REFUND_AND_CANCEL',
      summary: 'Đề xuất trùng khi đang chờ.',
    });
    assert.equal(prop2.status, 409);
    assert.equal(prop2.json.error.code, 'PROPOSAL_ALREADY_PENDING');

    // e) Supplement duplicate within 2m blocked (409) & cycle cap 5 enforced (429)
    const sup1 = await callApi(baseUrl, `/session-incidents/${a1IncId}/supplements`, memberTok, 'POST', {
      content: 'Bổ sung chi tiết số 1.',
    });
    assert.equal(sup1.status, 200);
    assert.equal(sup1.json.data.permissions.remainingSupplements, 4);
    const supDup = await callApi(baseUrl, `/session-incidents/${a1IncId}/supplements`, memberTok, 'POST', {
      content: 'Bổ sung chi tiết số 1.',
    });
    assert.equal(supDup.status, 409);
    assert.equal(supDup.json.error.code, 'DUPLICATE_SUPPLEMENT');
    for (let i = 2; i <= 5; i += 1) {
      const s = await callApi(baseUrl, `/session-incidents/${a1IncId}/supplements`, memberTok, 'POST', {
        content: `Bổ sung chi tiết số ${i}.`,
      });
      assert.equal(s.status, 200);
    }
    const supOver = await callApi(baseUrl, `/session-incidents/${a1IncId}/supplements`, memberTok, 'POST', {
      content: 'Bổ sung vượt giới hạn 6.',
    });
    assert.equal(supOver.status, 429);
    assert.equal(supOver.json.error.code, 'SUPPLEMENT_LIMIT_REACHED');
  },
);
