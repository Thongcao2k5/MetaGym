import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import pg from 'pg';
import sharp from 'sharp';

import { createApp } from '../src/app.js';
import { createLocalImageStorage } from '../src/storage/local-image-storage.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'capi08b-outcomes-media-secret-32-chars';

function tokenFor(id, role, sessionVersion = 0) {
  return jwt.sign({ role, sessionVersion }, secret, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

async function callJson(base, apiPath, bearer, method = 'GET', body) {
  const response = await fetch(`${base}/api/v1${apiPath}`, {
    method,
    headers: {
      ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
      ...(body === undefined ? {} : { 'content-type': 'application/json' }),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  return { status: response.status, body: await response.json() };
}

async function uploadOutcomeImage(base, bearer, bytes, fileName) {
  const response = await fetch(`${base}/api/v1/media/images`, {
    method: 'POST',
    headers: {
      ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
      'content-type': 'image/png',
      'x-image-purpose': 'COACH_OUTCOME',
      'x-file-name': fileName,
    },
    body: bytes,
  });
  return { status: response.status, body: await response.json() };
}

test(
  'CAPI-08b (Postgres + LOCAL storage): outcome media upload, pre-consent privacy, anonymous/real-name consent, withdraw ACL/TTL/unlink, and DELETE ownership',
  { skip: !databaseUrl },
  async () => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const storageDir = await fs.mkdtemp(path.join(os.tmpdir(), 'metagym-capi08b-storage-'));
    const imageStorage = createLocalImageStorage(storageDir);
    const server = createApp({ database, jwtSecret: secret, imageStorage, enableLegacyWrites: false }).listen(0);
    const base = `http://127.0.0.1:${server.address().port}`;

    const coachAId = randomUUID();
    const coachBId = randomUUID();
    const memberActiveId = randomUUID();
    const memberPausedId = randomUUID();
    const outsiderId = randomUUID();

    const coachIds = [coachAId, coachBId];
    const memberIds = [memberActiveId, memberPausedId, outsiderId];
    const allUsers = [...coachIds, ...memberIds];
    const relActiveId = randomUUID();
    const relPausedId = randomUUID();
    const journalId = randomUUID();

    const coachAToken = tokenFor(coachAId, 'COACH');
    const coachBToken = tokenFor(coachBId, 'COACH');
    const memberActiveToken = tokenFor(memberActiveId, 'MEMBER');
    const outsiderToken = tokenFor(outsiderId, 'MEMBER');

    try {
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name)
         VALUES ($1, $2, 'hash', 'COACH', 'Coach A CAPI08b'),
                ($3, $4, 'hash', 'COACH', 'Coach B CAPI08b'),
                ($5, $6, 'hash', 'MEMBER', 'Trần Quốc Khang'),
                ($7, $8, 'hash', 'MEMBER', 'Học viên Paused 08b'),
                ($9, $10, 'hash', 'MEMBER', 'Khách Ngoài 08b')`,
        [
          coachAId, `${coachAId}@example.com`,
          coachBId, `${coachBId}@example.com`,
          memberActiveId, `${memberActiveId}@example.com`,
          memberPausedId, `${memberPausedId}@example.com`,
          outsiderId, `${outsiderId}@example.com`,
        ],
      );
      for (const cid of coachIds) {
        await database.query('INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)', [cid]);
      }
      for (const mid of memberIds) {
        await database.query('INSERT INTO member_profiles (user_id) VALUES ($1)', [mid]);
      }
      await database.query(
        `INSERT INTO coach_relationships (id, member_id, coach_id, status, paused_at, pause_reason)
         VALUES ($1, $2, $3, 'ACTIVE', NULL, NULL),
                ($4, $5, $3, 'PAUSED', now() - interval '1 day', 'MEMBERSHIP_EXPIRED')`,
        [relActiveId, memberActiveId, coachAId, relPausedId, memberPausedId],
      );

      // Private Member journal must never appear in Coach public outcomes
      await database.query(
        `INSERT INTO member_journal_entries (id, member_id, notes)
         VALUES ($1, $2, 'PRIVATE_JOURNAL_NOTE_08B')`,
        [journalId, memberActiveId],
      );

      const sampleBeforePng = await sharp({
        create: { width: 32, height: 32, channels: 3, background: { r: 230, g: 120, b: 40 } },
      }).png().toBuffer();
      const sampleAfterPng = await sharp({
        create: { width: 32, height: 32, channels: 3, background: { r: 40, g: 180, b: 140 } },
      }).png().toBuffer();

      // 1. Member cannot upload COACH_OUTCOME; Coach A uploads to real LOCAL disk storage
      assert.equal((await uploadOutcomeImage(base, memberActiveToken, sampleBeforePng, 'hack.png')).status, 422);
      const beforeUpload = await uploadOutcomeImage(base, coachAToken, sampleBeforePng, 'before.png');
      const afterUpload = await uploadOutcomeImage(base, coachAToken, sampleAfterPng, 'after.png');
      assert.equal(beforeUpload.status, 201);
      assert.equal(afterUpload.status, 201);
      assert.equal(beforeUpload.body.data.accessScope, 'PRIVATE');

      const beforeMediaId = beforeUpload.body.data.id;
      const afterMediaId = afterUpload.body.data.id;

      const mediaRows = (await database.query(
        `SELECT id, storage_key, status FROM media_assets WHERE id = ANY($1::uuid[])`,
        [[beforeMediaId, afterMediaId]],
      )).rows;
      assert.equal(mediaRows.length, 2);
      for (const row of mediaRows) {
        assert.equal(row.status, 'READY');
        await fs.access(path.join(storageDir, row.storage_key));
      }

      // 2. Ownership & ACTIVE relationship guards on outcome submission
      const coachBStealMedia = await callJson(
        base, `/coach/members/${outsiderId}/outcomes`, coachBToken, 'POST',
        { goal: 'Hack media', durationWeeks: 8, beforeWeightKg: 70, afterWeightKg: 72, beforeMediaId },
      );
      assert.equal(coachBStealMedia.status, 409); // no active relationship first

      const pausedSubmit = await callJson(
        base, `/coach/members/${memberPausedId}/outcomes`, coachAToken, 'POST',
        { goal: 'Paused submit', durationWeeks: 8, beforeWeightKg: 65, afterWeightKg: 68 },
      );
      assert.equal(pausedSubmit.status, 409);
      assert.equal(pausedSubmit.body.error.code, 'ACTIVE_RELATIONSHIP_REQUIRED');

      const memberSubmit = await callJson(
        base, `/coach/members/${memberActiveId}/outcomes`, memberActiveToken, 'POST',
        { goal: 'Member submit', durationWeeks: 8, beforeWeightKg: 65, afterWeightKg: 68 },
      );
      assert.equal(memberSubmit.status, 403);

      // Coach A creates outcome 1 (with removePhotos: false withdrawal later)
      const created1 = await callJson(
        base, `/coach/members/${memberActiveId}/outcomes`, coachAToken, 'POST',
        {
          goal: 'CAPI-08b Tăng cơ & giảm mỡ',
          durationWeeks: 10,
          beforeWeightKg: 74.5,
          afterWeightKg: 71.0,
          beforeBodyFatPercent: 21.5,
          afterBodyFatPercent: 16.0,
          beforeMediaId,
          afterMediaId,
        },
      );
      assert.equal(created1.status, 201);
      const outcome1Id = created1.body.data.id;
      assert.equal(created1.body.data.status, 'PENDING_MEMBER');

      // 3. Pre-consent privacy: hidden from public, Coach B, unauthenticated, and non-owners
      assert.deepEqual((await callJson(base, `/coaches/${coachAId}/outcomes`, outsiderToken)).body.data, []);
      assert.deepEqual((await callJson(base, `/coach/members/${memberActiveId}/outcomes`, coachBToken)).body.data, []);
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`)).status, 401);
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`, { headers: { authorization: `Bearer ${outsiderToken}` } })).status, 404);
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`, { headers: { authorization: `Bearer ${coachBToken}` } })).status, 404);

      assert.equal((await callJson(base, `/media/images/${beforeMediaId}/access-url`, outsiderToken)).status, 404);
      assert.equal((await callJson(base, `/media/images/${beforeMediaId}/access-url`, coachBToken)).status, 404);
      assert.equal((await callJson(base, `/media/images/${beforeMediaId}/access-url`, memberActiveToken)).status, 404);

      // Owner Coach A & target Member CAN view proxy photo while PENDING_MEMBER
      const coachAPhotoPre = await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`, {
        headers: { authorization: `Bearer ${coachAToken}` },
      });
      assert.equal(coachAPhotoPre.status, 200);
      assert.equal(coachAPhotoPre.headers.get('cache-control'), 'private, max-age=60');
      const preBuf = Buffer.from(await coachAPhotoPre.arrayBuffer());
      assert.equal(preBuf.subarray(0, 4).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47])), true);

      const memberPhotoPre = await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`, {
        headers: { authorization: `Bearer ${memberActiveToken}` },
      });
      assert.equal(memberPhotoPre.status, 200);

      // 4. Approve anonymous -> visible on public outcomes with Học viên ẩn danh + photo access
      const approvedAnon = await callJson(
        base, `/member/coach-outcomes/${outcome1Id}`, memberActiveToken, 'PATCH',
        { decision: 'APPROVED', allowRealName: false },
      );
      assert.equal(approvedAnon.status, 200);
      assert.equal(approvedAnon.body.data.status, 'APPROVED');

      const publicAnon = await callJson(base, `/coaches/${coachAId}/outcomes`, outsiderToken);
      assert.equal(publicAnon.body.data.length, 1);
      assert.equal(publicAnon.body.data[0].studentName, 'Học viên ẩn danh');
      assert.equal(publicAnon.body.data[0].studentInitials, 'HV');
      assert.equal(JSON.stringify(publicAnon.body.data).includes('PRIVATE_JOURNAL_NOTE_08B'), false);

      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`, { headers: { authorization: `Bearer ${outsiderToken}` } })).status, 200);
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`)).status, 401);

      // 5. Real name opt-in
      const realNamed = await callJson(
        base, `/member/coach-outcomes/${outcome1Id}`, memberActiveToken, 'PATCH',
        { allowRealName: true },
      );
      assert.equal(realNamed.status, 200);
      const publicNamed = await callJson(base, `/coaches/${coachAId}/outcomes`, outsiderToken);
      assert.equal(publicNamed.body.data[0].studentName, 'Trần Quốc Khang');
      assert.equal(publicNamed.body.data[0].studentInitials, 'TK');

      // Mint Coach A's HMAC-signed URL (300s TTL window)
      const signedRes = await callJson(base, `/media/images/${beforeMediaId}/access-url`, coachAToken);
      assert.equal(signedRes.status, 200);
      const signedPath1 = signedRes.body.data.url;
      assert.equal((await fetch(`http://127.0.0.1:${server.address().port}${signedPath1}`)).status, 200);

      // 6. Withdraw WITHOUT removePhotos -> public outcomes & outsider proxy immediately 404; signed URL still within 300s TTL while media READY
      const withdrawnKeep = await callJson(
        base, `/member/coach-outcomes/${outcome1Id}`, memberActiveToken, 'PATCH',
        { decision: 'WITHDRAWN', removePhotos: false },
      );
      assert.equal(withdrawnKeep.status, 200);
      assert.equal(withdrawnKeep.body.data.status, 'WITHDRAWN');
      assert.deepEqual((await callJson(base, `/coaches/${coachAId}/outcomes`, outsiderToken)).body.data, []);
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`, { headers: { authorization: `Bearer ${outsiderToken}` } })).status, 404);
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome1Id}/photos/before`, { headers: { authorization: `Bearer ${coachBToken}` } })).status, 404);
      assert.equal((await fetch(`http://127.0.0.1:${server.address().port}${signedPath1}`)).status, 200);

      // 7. Withdraw WITH removePhotos: true on second outcome -> media DELETED, local files unlinked, BOTH proxy AND old signed URL immediately 404
      const up2 = await uploadOutcomeImage(base, coachAToken, sampleBeforePng, 'before2.png');
      const media2Id = up2.body.data.id;
      const media2Key = (await database.query('SELECT storage_key FROM media_assets WHERE id = $1', [media2Id])).rows[0].storage_key;
      const created2 = await callJson(
        base, `/coach/members/${memberActiveId}/outcomes`, coachAToken, 'POST',
        { goal: 'Outcome xóa ảnh khi rút', durationWeeks: 6, beforeWeightKg: 70, afterWeightKg: 68, beforeMediaId: media2Id },
      );
      const outcome2Id = created2.body.data.id;
      await callJson(base, `/member/coach-outcomes/${outcome2Id}`, memberActiveToken, 'PATCH', { decision: 'APPROVED', allowRealName: true });
      const signedPath2 = (await callJson(base, `/media/images/${media2Id}/access-url`, coachAToken)).body.data.url;
      assert.equal((await fetch(`http://127.0.0.1:${server.address().port}${signedPath2}`)).status, 200);

      const withdrawnDrop = await callJson(
        base, `/member/coach-outcomes/${outcome2Id}`, memberActiveToken, 'PATCH',
        { decision: 'WITHDRAWN', removePhotos: true },
      );
      assert.equal(withdrawnDrop.status, 200);
      assert.equal(withdrawnDrop.body.data.beforePhotoUrl, null);
      assert.equal((await database.query('SELECT status FROM media_assets WHERE id = $1', [media2Id])).rows[0].status, 'DELETED');
      await assert.rejects(() => fs.access(path.join(storageDir, media2Key)), { code: 'ENOENT' });
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome2Id}/photos/before`, { headers: { authorization: `Bearer ${outsiderToken}` } })).status, 404);
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome2Id}/photos/before`, { headers: { authorization: `Bearer ${coachAToken}` } })).status, 404);
      assert.equal((await fetch(`http://127.0.0.1:${server.address().port}${signedPath2}`)).status, 404);

      // 8. DELETE /coach/outcomes/:outcomeId ownership & cleanup
      const up3 = await uploadOutcomeImage(base, coachAToken, sampleAfterPng, 'after3.png');
      const media3Id = up3.body.data.id;
      const media3Key = (await database.query('SELECT storage_key FROM media_assets WHERE id = $1', [media3Id])).rows[0].storage_key;
      const created3 = await callJson(
        base, `/coach/members/${memberActiveId}/outcomes`, coachAToken, 'POST',
        { goal: 'Outcome test DELETE', durationWeeks: 4, beforeWeightKg: 71, afterWeightKg: 70, afterMediaId: media3Id },
      );
      const outcome3Id = created3.body.data.id;

      assert.equal((await callJson(base, `/coach/outcomes/${outcome3Id}`, memberActiveToken, 'DELETE')).status, 403);
      assert.equal((await callJson(base, `/coach/outcomes/${outcome3Id}`, coachBToken, 'DELETE')).status, 404);
      const deleted = await callJson(base, `/coach/outcomes/${outcome3Id}`, coachAToken, 'DELETE');
      assert.equal(deleted.status, 200);
      assert.equal(deleted.body.data.deleted, true);
      assert.equal((await database.query('SELECT status FROM media_assets WHERE id = $1', [media3Id])).rows[0].status, 'DELETED');
      await assert.rejects(() => fs.access(path.join(storageDir, media3Key)), { code: 'ENOENT' });
      assert.equal((await fetch(`${base}/api/v1/coach-outcomes/${outcome3Id}/photos/after`, { headers: { authorization: `Bearer ${coachAToken}` } })).status, 404);
    } finally {
      await new Promise((resolve) => server.close(resolve));
      try {
        await database.query('DELETE FROM coach_outcome_cases WHERE coach_id = ANY($1::uuid[])', [coachIds]);
        await database.query('DELETE FROM media_assets WHERE owner_id = ANY($1::uuid[])', [allUsers]);
        await database.query('DELETE FROM member_journal_entries WHERE member_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM coach_relationships WHERE coach_id = ANY($1::uuid[])', [coachIds]);
        await database.query('DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])', [coachIds]);
        await database.query('DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [allUsers]);
      } finally {
        await database.end();
        await fs.rm(storageDir, { recursive: true, force: true });
      }
    }
  },
);
