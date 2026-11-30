import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'capi05a-schedule-blocks-pg-secret-32chars';

function tokenFor(id, role) {
  return jwt.sign({ role, sessionVersion: 0 }, secret, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

async function callApi(baseUrl, path, bearer, method = 'GET', body) {
  const response = await fetch(`${baseUrl}/api/v1${path}`, {
    method,
    headers: {
      ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
      ...(body === undefined ? {} : { 'content-type': 'application/json' }),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  let json = null;
  try {
    json = await response.json();
  } catch {}
  return { status: response.status, json };
}

function nextIsoDateForWeekday(isoWeekday, minDaysAhead = 2) {
  const vnNow = new Date(Date.now() + 7 * 3600 * 1000);
  for (let offset = minDaysAhead; offset <= minDaysAhead + 10; offset++) {
    const candidate = new Date(Date.UTC(
      vnNow.getUTCFullYear(),
      vnNow.getUTCMonth(),
      vnNow.getUTCDate() + offset,
    ));
    const wd = candidate.getUTCDay() === 0 ? 7 : candidate.getUTCDay();
    if (wd === isoWeekday) {
      return candidate.toISOString().slice(0, 10);
    }
  }
  throw new Error(`No date found for weekday ${isoWeekday}`);
}

test(
  'CAPI-05a (Postgres): work-slots validation, 409 commitment guard, blocks & Asia/Ho_Chi_Minh member availability, and RBAC',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const app = createApp({ database, jwtSecret: secret, nodeEnv: 'test' });
    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;

    const coachAId = randomUUID();
    const coachBId = randomUUID();
    const memberId = randomUUID();
    const reqId = randomUUID();
    const relId = randomUUID();
    const holdId = randomUUID();
    const entId = randomUUID();

    const coachAToken = tokenFor(coachAId, 'COACH');
    const coachBToken = tokenFor(coachBId, 'COACH');
    const memberToken = tokenFor(memberId, 'MEMBER');

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId, memberId]]).catch(() => {});
      await database.query(`DELETE FROM coach_slot_blocks WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM coach_bookings WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM coach_entitlements WHERE id = $1`, [entId]).catch(() => {});
      await database.query(`DELETE FROM coach_payment_holds WHERE id = $1`, [holdId]).catch(() => {});
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [relId]).catch(() => {});
      await database.query(`DELETE FROM coach_requests WHERE id = $1`, [reqId]).catch(() => {});
      await database.query(`DELETE FROM coach_weekly_slots WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [memberId]).catch(() => {});
      await database.query(`DELETE FROM users WHERE id = ANY($1::uuid[])`, [[coachAId, coachBId, memberId]]).catch(() => {});
      await database.end();
    });

    for (const [id, email, role, name] of [
      [coachAId, `coacha-${coachAId}@test.local`, 'COACH', 'Coach A'],
      [coachBId, `coachb-${coachBId}@test.local`, 'COACH', 'Coach B'],
      [memberId, `member-${memberId}@test.local`, 'MEMBER', 'Member 05a'],
    ]) {
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, $2, 'hash', $3, $4, 'ACTIVE')`,
        [id, email, role, name],
      );
    }
    await database.query(
      `INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8), ($2, 8)`,
      [coachAId, coachBId],
    );
    await database.query(
      `INSERT INTO member_profiles (user_id, gender, height_cm, weight_kg, fitness_goal, health_declaration_completed_at)
       VALUES ($1, 'MALE', 175, 70, 'Strength', now())`,
      [memberId],
    );

    // 1. Empty work-slots for Coach B initially
    const bEmpty = await callApi(baseUrl, `/coaches/${coachBId}/work-slots`);
    assert.equal(bEmpty.status, 200);
    assert.deepEqual(bEmpty.json.data, { days: [], configured: false });

    // 2. Member blocked (403) from modifying schedule or blocks
    const validDays6x4 = [1, 2, 3, 4, 5, 6].map((weekday) => ({
      weekday,
      starts: ['06:00', '07:30', '09:00', '10:30'],
    }));
    assert.equal((await callApi(baseUrl, '/coach/work-slots', memberToken, 'PUT', { days: validDays6x4 })).status, 403);
    assert.equal((await callApi(baseUrl, '/coach-bookings/blocks', memberToken, 'GET')).status, 403);
    assert.equal((await callApi(baseUrl, '/coach-bookings/blocks', memberToken, 'PUT', {
      startsAt: `${nextIsoDateForWeekday(1)}T06:00:00+07:00`,
      blocked: true,
      reason: 'Nope',
    })).status, 403);

    // 3. Invalid payloads -> 422 without changing DB
    assert.equal((await callApi(baseUrl, '/coach/work-slots', coachBToken, 'PUT', {
      days: validDays6x4.slice(0, 5),
    })).status, 422);
    assert.equal((await callApi(baseUrl, '/coach/work-slots', coachBToken, 'PUT', {
      days: [
        { weekday: 1, starts: ['06:00', '07:30', '09:30', '11:00'] },
        ...validDays6x4.slice(1),
      ],
    })).status, 422);
    assert.equal((await callApi(baseUrl, '/coach/work-slots', coachBToken, 'PUT', {
      days: [...validDays6x4.slice(0, 5), validDays6x4[0]],
    })).status, 422);
    assert.equal((await callApi(baseUrl, `/coaches/${coachBId}/work-slots`)).json.data.configured, false);

    // 4. Coach B saves valid 6x4 schedule -> 200 -> reload matches
    const bSave = await callApi(baseUrl, '/coach/work-slots', coachBToken, 'PUT', { days: validDays6x4 });
    assert.equal(bSave.status, 200);
    assert.equal(bSave.json.data.configured, true);
    assert.equal(bSave.json.data.days.length, 6);
    const bReload = await callApi(baseUrl, `/coaches/${coachBId}/work-slots`);
    assert.equal(bReload.status, 200);
    assert.deepEqual(bReload.json.data.days, validDays6x4);

    // 5. Coach A setup with active entitlement -> 409 SCHEDULE_HAS_COMMITMENTS preserves existing slots
    assert.equal((await callApi(baseUrl, '/coach/work-slots', coachAToken, 'PUT', { days: validDays6x4 })).status, 200);
    await database.query(
      `INSERT INTO coach_requests (id, member_id, coach_id, message, status, requested_at, decided_at)
       VALUES ($1, $2, $3, 'Commit', 'ACCEPTED', now(), now())`,
      [reqId, memberId, coachAId],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, source_request_id, status, started_at)
       VALUES ($1, $2, $3, $4, 'ACTIVE', now())`,
      [relId, memberId, coachAId, reqId],
    );
    await database.query(
      `INSERT INTO coach_payment_holds (id, member_id, coach_id, plan_code, plan_name, session_count, duration_days, amount, request_key, status, created_at, expires_at)
       VALUES ($1, $2, $3, 'BASIC', 'Basic', 10, 30, 1500000, $4, 'CONSUMED', now(), now() + interval '15 minutes')`,
      [holdId, memberId, coachAId, randomUUID()],
    );
    await database.query(
      `INSERT INTO coach_entitlements (id, hold_id, relationship_id, member_id, coach_id, status, total_sessions, remaining_sessions, duration_days, starts_on, original_ends_on, ends_on)
       VALUES ($1, $2, $3, $4, $5, 'ACTIVE', 10, 10, 30, CURRENT_DATE - 1, CURRENT_DATE + 28, CURRENT_DATE + 28)`,
      [entId, holdId, relId, memberId, coachAId],
    );

    const changedDays = [1, 2, 3, 4, 5, 6].map((weekday) => ({
      weekday,
      starts: ['14:00', '15:30', '17:00', '18:30'],
    }));
    const conflictSave = await callApi(baseUrl, '/coach/work-slots', coachAToken, 'PUT', { days: changedDays });
    assert.equal(conflictSave.status, 409);
    assert.equal(conflictSave.json?.error?.code, 'SCHEDULE_HAS_COMMITMENTS');
    const coachAReload = await callApi(baseUrl, `/coaches/${coachAId}/work-slots`);
    assert.deepEqual(coachAReload.json.data.days, validDays6x4);

    // 6. Block & unblock slot -> reflected in GET /coach-bookings/blocks & Member available-slots (+07:00 Asia/Ho_Chi_Minh)
    const targetDate = nextIsoDateForWeekday(1, 2);
    const targetStartsAt = `${targetDate}T06:00:00+07:00`;
    const targetStartsAtUtc = new Date(targetStartsAt).toISOString();

    const availBefore = await callApi(
      baseUrl,
      `/coach-bookings/available-slots?entitlementId=${entId}&date=${targetDate}`,
      memberToken,
    );
    assert.equal(availBefore.status, 200);
    assert.equal(availBefore.json.data.length, 4);
    assert.ok(availBefore.json.data.some((s) => new Date(s.startsAt).toISOString() === targetStartsAtUtc));

    // Missing reason -> 422
    assert.equal((await callApi(baseUrl, '/coach-bookings/blocks', coachAToken, 'PUT', {
      startsAt: targetStartsAt,
      blocked: true,
    })).status, 422);

    // Off-schedule weekday (Sunday=7) -> 409 SLOT_UNAVAILABLE
    const sundayDate = nextIsoDateForWeekday(7, 2);
    assert.equal((await callApi(baseUrl, '/coach-bookings/blocks', coachAToken, 'PUT', {
      startsAt: `${sundayDate}T06:00:00+07:00`,
      blocked: true,
      reason: 'Off day',
    })).status, 409);

    // Block valid slot on Coach A -> 200 -> appears in blocks -> disappears from Member available-slots -> Coach B sees []
    const blockedRes = await callApi(baseUrl, '/coach-bookings/blocks', coachAToken, 'PUT', {
      startsAt: targetStartsAt,
      blocked: true,
      reason: 'Họp nội bộ 05a',
    });
    assert.equal(blockedRes.status, 200);
    const coachABlocks = await callApi(baseUrl, '/coach-bookings/blocks', coachAToken);
    assert.equal(coachABlocks.status, 200);
    assert.equal(coachABlocks.json.data.length, 1);
    assert.equal(new Date(coachABlocks.json.data[0].startsAt).toISOString(), targetStartsAtUtc);

    const coachBBlocks = await callApi(baseUrl, '/coach-bookings/blocks', coachBToken);
    assert.equal(coachBBlocks.status, 200);
    assert.deepEqual(coachBBlocks.json.data, []);

    const availDuringBlock = await callApi(
      baseUrl,
      `/coach-bookings/available-slots?entitlementId=${entId}&date=${targetDate}`,
      memberToken,
    );
    assert.equal(availDuringBlock.status, 200);
    assert.equal(availDuringBlock.json.data.length, 3);
    assert.ok(!availDuringBlock.json.data.some((s) => new Date(s.startsAt).toISOString() === targetStartsAtUtc));

    // Unblock -> Member slot restored
    const unblockedRes = await callApi(baseUrl, '/coach-bookings/blocks', coachAToken, 'PUT', {
      startsAt: targetStartsAt,
      blocked: false,
    });
    assert.equal(unblockedRes.status, 200);
    const coachABlocksAfter = await callApi(baseUrl, '/coach-bookings/blocks', coachAToken);
    assert.deepEqual(coachABlocksAfter.json.data, []);
    const availAfterUnblock = await callApi(
      baseUrl,
      `/coach-bookings/available-slots?entitlementId=${entId}&date=${targetDate}`,
      memberToken,
    );
    assert.equal(availAfterUnblock.json.data.length, 4);
  },
);