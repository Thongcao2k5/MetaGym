import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'capi05b-bookings-lifecycle-secret-32c';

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

test(
  'CAPI-05b (Postgres): V2 booking lifecycle COMPLETE/NO_SHOW/CANCEL, exhaustion->QUEUED, concurrency, notifications, V1 isolation and RBAC',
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
    const holdActiveId = randomUUID();
    const holdQueuedId = randomUUID();
    const entActiveId = randomUUID();
    const entQueuedId = randomUUID();

    const coachAToken = tokenFor(coachAId, 'COACH');
    const coachBToken = tokenFor(coachBId, 'COACH');
    const memberToken = tokenFor(memberId, 'MEMBER');

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId, memberId]]).catch(() => {});
      await database.query(`DELETE FROM session_incidents WHERE member_id = $1`, [memberId]).catch(() => {});
      await database.query(`DELETE FROM training_sessions WHERE relationship_id = $1`, [relId]).catch(() => {});
      await database.query(`DELETE FROM coach_bookings WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM coach_entitlements WHERE id = ANY($1::uuid[])`, [[entActiveId, entQueuedId]]).catch(() => {});
      await database.query(`DELETE FROM coach_payment_holds WHERE id = ANY($1::uuid[])`, [[holdActiveId, holdQueuedId]]).catch(() => {});
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [relId]).catch(() => {});
      await database.query(`DELETE FROM coach_requests WHERE id = $1`, [reqId]).catch(() => {});
      await database.query(`DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [memberId]).catch(() => {});
      await database.query(`DELETE FROM users WHERE id = ANY($1::uuid[])`, [[coachAId, coachBId, memberId]]).catch(() => {});
      await database.end();
    });

    for (const [id, email, role, name] of [
      [coachAId, `coacha-${coachAId}@test.local`, 'COACH', 'Coach A 05b'],
      [coachBId, `coachb-${coachBId}@test.local`, 'COACH', 'Coach B 05b'],
      [memberId, `member-${memberId}@test.local`, 'MEMBER', 'Member 05b'],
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
    await database.query(
      `INSERT INTO coach_requests (id, member_id, coach_id, message, status, requested_at, decided_at)
       VALUES ($1, $2, $3, 'Commit 05b', 'ACCEPTED', now(), now())`,
      [reqId, memberId, coachAId],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, source_request_id, status, started_at)
       VALUES ($1, $2, $3, $4, 'ACTIVE', now())`,
      [relId, memberId, coachAId, reqId],
    );
    await database.query(
      `INSERT INTO coach_payment_holds (id, member_id, coach_id, plan_code, plan_name, session_count, duration_days, amount, request_key, status, created_at, expires_at)
       VALUES
         ($1, $3, $4, 'BASIC', 'Basic', 3, 30, 1500000, $5, 'CONSUMED', now(), now() + interval '15 minutes'),
         ($2, $3, $4, 'STANDARD', 'Standard', 6, 45, 2500000, $6, 'CONSUMED', now(), now() + interval '15 minutes')`,
      [holdActiveId, holdQueuedId, memberId, coachAId, randomUUID(), randomUUID()],
    );
    await database.query(
      `INSERT INTO coach_entitlements (id, hold_id, relationship_id, member_id, coach_id, status, total_sessions, remaining_sessions, duration_days, starts_on, original_ends_on, ends_on)
       VALUES
         ($1, $3, $5, $6, $7, 'ACTIVE', 3, 3, 30, CURRENT_DATE - 2, CURRENT_DATE + 27, CURRENT_DATE + 27),
         ($2, $4, $5, $6, $7, 'QUEUED', 6, 6, 45, NULL, NULL, NULL)`,
      [entActiveId, entQueuedId, holdActiveId, holdQueuedId, relId, memberId, coachAId],
    );

    const pastCompleteId = randomUUID();
    const pastNoShowId = randomUUID();
    const futureCancelId = randomUUID();
    const pastExhaustId = randomUUID();
    const nowMs = Date.now();
    // Place pastCompleteId inside [ends_at, ends_at+24h) on yesterday ICT,
    // pastExhaustId inside [ends_at, ends_at+24h) on today ICT (or yesterday when < 01:40 ICT),
    // and pastNoShowId inside the 48h incident report window.
    const vnParts = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit',
    }).format(new Date(nowMs));
    const today00Ms = Date.parse(`${vnParts}T00:00:00+07:00`);
    const exhaustStartMs = nowMs - 100 * 60 * 1000;
    const completeStartMs = today00Ms - 90 * 60 * 1000; // day -1 22:30 -> ends 00:00 today (always < 24h!)
    const noShowStartMs = today00Ms - 24 * 3600 * 1000 - 90 * 60 * 1000; // day -2 22:30 -> ends day -1 00:00 (always 24h..48h!)
    const bookingRows = [
      [pastCompleteId, new Date(completeStartMs)],
      [pastNoShowId, new Date(noShowStartMs)],
      [pastExhaustId, new Date(exhaustStartMs)],
      [futureCancelId, new Date(nowMs + 3 * 24 * 3600 * 1000)],
    ];
    for (const [bId, startDt] of bookingRows) {
      const endDt = new Date(startDt.getTime() + 90 * 60 * 1000);
      await database.query(
        `INSERT INTO coach_bookings (id, entitlement_id, member_id, coach_id, starts_at, ends_at, status)
         VALUES ($1, $2, $3, $4, $5, $6, 'BOOKED')`,
        [bId, entActiveId, memberId, coachAId, startDt.toISOString(), endDt.toISOString()],
      );
    }

    // 1. RBAC & action validation on future booking
    const memberTryComplete = await callApi(baseUrl, `/coach-bookings/${pastCompleteId}`, memberToken, 'PATCH', {
      action: 'COMPLETE',
    });
    assert.equal(memberTryComplete.status, 403);

    const coachBTryComplete = await callApi(baseUrl, `/coach-bookings/${pastCompleteId}`, coachBToken, 'PATCH', {
      action: 'COMPLETE',
    });
    assert.equal(coachBTryComplete.status, 403);

    const coachTryReschedule = await callApi(baseUrl, `/coach-bookings/${futureCancelId}`, coachAToken, 'PATCH', {
      action: 'RESCHEDULE',
      startsAt: new Date(nowMs + 4 * 24 * 3600 * 1000).toISOString(),
    });
    assert.equal(coachTryReschedule.status, 403);

    const earlyComplete = await callApi(baseUrl, `/coach-bookings/${futureCancelId}`, coachAToken, 'PATCH', {
      action: 'COMPLETE',
    });
    assert.equal(earlyComplete.status, 409);
    assert.equal(earlyComplete.json?.error?.code, 'BOOKING_NOT_ENDED');

    const earlyNoShow = await callApi(baseUrl, `/coach-bookings/${futureCancelId}`, coachAToken, 'PATCH', {
      action: 'NO_SHOW',
    });
    assert.equal(earlyNoShow.status, 409);
    assert.equal(earlyNoShow.json?.error?.code, 'USE_SESSION_INCIDENT_FLOW');

    const cancelNoReason = await callApi(baseUrl, `/coach-bookings/${futureCancelId}`, coachAToken, 'PATCH', {
      action: 'CANCEL',
      reason: '   ',
    });
    assert.equal(cancelNoReason.status, 422);

    // 2. Coach CANCEL with mandatory reason preserves remaining_sessions and writes notification
    const cancelOk = await callApi(baseUrl, `/coach-bookings/${futureCancelId}`, coachAToken, 'PATCH', {
      action: 'CANCEL',
      reason: 'Coach bận lịch đột xuất',
    });
    assert.equal(cancelOk.status, 200);
    const { rows: cancelDb } = await database.query(
      `SELECT status, charged_at, reason FROM coach_bookings WHERE id = $1`,
      [futureCancelId],
    );
    assert.equal(cancelDb[0].status, 'CANCELLED');
    assert.equal(cancelDb[0].charged_at, null);
    assert.equal(cancelDb[0].reason, 'Coach bận lịch đột xuất');

    // 3. Concurrent COMPLETE on same past booking -> exactly one decrement (3 -> 2)
    const [conc1, conc2] = await Promise.all([
      callApi(baseUrl, `/coach-bookings/${pastCompleteId}`, coachAToken, 'PATCH', { action: 'COMPLETE' }),
      callApi(baseUrl, `/coach-bookings/${pastCompleteId}`, coachAToken, 'PATCH', { action: 'COMPLETE' }),
    ]);
    assert.ok([200, 409].includes(conc1.status));
    assert.ok([200, 409].includes(conc2.status));
    assert.ok(conc1.status === 200 || conc2.status === 200);

    // Repeat COMPLETE is idempotent (no double charge)
    const repeatComplete = await callApi(baseUrl, `/coach-bookings/${pastCompleteId}`, coachAToken, 'PATCH', {
      action: 'COMPLETE',
    });
    assert.equal(repeatComplete.status, 200);

    const { rows: entAfterComplete } = await database.query(
      `SELECT remaining_sessions, status FROM coach_entitlements WHERE id = $1`,
      [entActiveId],
    );
    assert.equal(entAfterComplete[0].remaining_sessions, 2);
    assert.equal(entAfterComplete[0].status, 'ACTIVE');

    const { rows: completedDb } = await database.query(
      `SELECT status, charged_at FROM coach_bookings WHERE id = $1`,
      [pastCompleteId],
    );
    assert.equal(completedDb[0].status, 'COMPLETED');
    assert.ok(completedDb[0].charged_at);

    // 4. Unilateral Coach NO_SHOW is blocked (409 USE_SESSION_INCIDENT_FLOW);
    //    NO_SHOW charges credit (2 -> 1) via the 2-party session incident flow (A4 + A5).
    const unilateralNoShow = await callApi(baseUrl, `/coach-bookings/${pastNoShowId}`, coachAToken, 'PATCH', {
      action: 'NO_SHOW',
    });
    assert.equal(unilateralNoShow.status, 409);
    assert.equal(unilateralNoShow.json?.error?.code, 'USE_SESSION_INCIDENT_FLOW');

    const noShowIncident = await callApi(baseUrl, `/coach-bookings/${pastNoShowId}/incident`, coachAToken, 'POST', {
      primaryIssueType: 'NO_SHOW',
      sessionOutcome: 'NOT_HAPPENED',
      description: 'Hội viên không có mặt sau 15 phút chờ.',
    });
    assert.equal(noShowIncident.status, 201);
    const noShowAgree = await callApi(baseUrl, `/session-incidents/${noShowIncident.json.data.id}/explanations`, memberToken, 'POST', {
      content: 'Tôi xác nhận vắng mặt và đồng ý trừ 1 lượt.',
      confirmMemberNoShowAgree: true,
    });
    assert.equal(noShowAgree.status, 200);
    const { rows: noShowDb } = await database.query(
      `SELECT status, charged_at, cancel_reason_code FROM coach_bookings WHERE id = $1`,
      [pastNoShowId],
    );
    assert.equal(noShowDb[0].status, 'CANCELLED');
    assert.equal(noShowDb[0].cancel_reason_code, 'MEMBER_NO_SHOW');
    assert.ok(noShowDb[0].charged_at);

    // 5. Exhaustion 1 -> 0 ends ACTIVE entitlement and activates QUEUED entitlement
    const exhaustOk = await callApi(baseUrl, `/coach-bookings/${pastExhaustId}`, coachAToken, 'PATCH', {
      action: 'COMPLETE',
    });
    assert.equal(exhaustOk.status, 200);

    const { rows: entsAfterExhaust } = await database.query(
      `SELECT id, status, remaining_sessions, ended_at, starts_on
       FROM coach_entitlements WHERE id = ANY($1::uuid[])`,
      [[entActiveId, entQueuedId]],
    );
    const oldEnt = entsAfterExhaust.find((r) => r.id === entActiveId);
    const nextEnt = entsAfterExhaust.find((r) => r.id === entQueuedId);
    assert.equal(oldEnt.status, 'ENDED');
    assert.equal(oldEnt.remaining_sessions, 0);
    assert.ok(oldEnt.ended_at);
    assert.equal(nextEnt.status, 'ACTIVE');
    assert.equal(nextEnt.remaining_sessions, 6);
    assert.ok(nextEnt.starts_on);

    // 6. Member notifications received updates from lifecycle transitions
    const memberNotifs = await callApi(baseUrl, '/coach-notifications', memberToken, 'GET');
    assert.equal(memberNotifs.status, 200);
    assert.ok(Array.isArray(memberNotifs.json?.data));
    assert.ok(memberNotifs.json.data.length >= 3);

    // 7. V1 training_sessions.id cannot be mutated through V2 /coach-bookings/:id
    //    and retired V1 create remains 410 when ENABLE_COACH_WORKFLOWS is disabled
    const v1Start = new Date(nowMs + 5 * 24 * 3600 * 1000);
    const v1End = new Date(v1Start.getTime() + 60 * 60 * 1000);
    const createV1 = await callApi(baseUrl, '/coach/training-sessions', coachAToken, 'POST', {
      memberId,
      title: 'Legacy V1 Session',
      scheduledStartAt: v1Start.toISOString(),
      scheduledEndAt: v1End.toISOString(),
    });
    assert.equal(createV1.status, 410);

    const v1Id = randomUUID();
    await database.query(
      `INSERT INTO training_sessions (id, relationship_id, member_id, title, scheduled_start_at, scheduled_end_at, notes)
       VALUES ($1, $2, $3, 'Legacy V1 Session', $4, $5, 'Historical V1')`,
      [v1Id, relId, memberId, v1Start.toISOString(), v1End.toISOString()],
    );
    const v1List = await callApi(baseUrl, '/coach/training-sessions', coachAToken, 'GET');
    assert.equal(v1List.status, 200);
    assert.ok(v1List.json.data.some((s) => s.id === v1Id));

    const v2CallWithV1Id = await callApi(baseUrl, `/coach-bookings/${v1Id}`, coachAToken, 'PATCH', {
      action: 'CANCEL',
      reason: 'Should not hit V2',
    });
    assert.equal(v2CallWithV1Id.status, 404);
  },
);
