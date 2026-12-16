import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';

import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'capi06-training-v2-pg-secret-32chars';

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
  'CAPI-06 (Postgres): Weekly training draft -> publish -> ACTIVE, second publish -> ARCHIVED history, Member sync, PAUSED/ENDED/RBAC & retired V1/PUT 410',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const app = createApp({ database, jwtSecret: secret, enableLegacyWrites: false, nodeEnv: 'test' });
    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;

    const coachAId = randomUUID();
    const coachBId = randomUUID();
    const activeMemberId = randomUUID();
    const pausedMemberId = randomUUID();
    const endedMemberId = randomUUID();
    const relActiveId = randomUUID();
    const relPausedId = randomUUID();
    const relEndedId = randomUUID();
    const exercise1Id = randomUUID();
    const exercise2Id = randomUUID();

    const coachAToken = tokenFor(coachAId, 'COACH');
    const coachBToken = tokenFor(coachBId, 'COACH');
    const activeMemberToken = tokenFor(activeMemberId, 'MEMBER');

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(
        `DELETE FROM training_plan_day_meals WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE coach_id = ANY($1::uuid[])))`,
        [[coachAId, coachBId]],
      ).catch(() => {});
      await database.query(
        `DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE coach_id = ANY($1::uuid[])))`,
        [[coachAId, coachBId]],
      ).catch(() => {});
      await database.query(
        `DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE coach_id = ANY($1::uuid[]))`,
        [[coachAId, coachBId]],
      ).catch(() => {});
      await database.query(`DELETE FROM training_plans WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId, activeMemberId, pausedMemberId, endedMemberId]]).catch(() => {});
      await database.query(`DELETE FROM exercises WHERE id = ANY($1::uuid[])`, [[exercise1Id, exercise2Id]]).catch(() => {});
      await database.query(`DELETE FROM coach_relationships WHERE id = ANY($1::uuid[])`, [[relActiveId, relPausedId, relEndedId]]).catch(() => {});
      await database.query(`DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId]]).catch(() => {});
      await database.query(`DELETE FROM users WHERE id = ANY($1::uuid[])`, [[coachAId, coachBId, activeMemberId, pausedMemberId, endedMemberId]]).catch(() => {});
      await database.end();
    });

    for (const [id, email, role, name] of [
      [coachAId, `coacha-06-${coachAId}@test.local`, 'COACH', 'Coach A 06'],
      [coachBId, `coachb-06-${coachBId}@test.local`, 'COACH', 'Coach B 06'],
      [activeMemberId, `m-act-06-${activeMemberId}@test.local`, 'MEMBER', 'Active Member 06'],
      [pausedMemberId, `m-pau-06-${pausedMemberId}@test.local`, 'MEMBER', 'Paused Member 06'],
      [endedMemberId, `m-end-06-${endedMemberId}@test.local`, 'MEMBER', 'Ended Member 06'],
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
      `INSERT INTO coach_relationships (id, member_id, coach_id, status)
       VALUES ($1, $2, $3, 'ACTIVE')`,
      [relActiveId, activeMemberId, coachAId],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, paused_at, pause_reason)
       VALUES ($1, $2, $3, 'PAUSED', now(), 'MEMBERSHIP_EXPIRED')`,
      [relPausedId, pausedMemberId, coachAId],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, ended_at, ended_by, end_reason)
       VALUES ($1, $2, $3, 'ENDED', now(), $3, 'Completed test')`,
      [relEndedId, endedMemberId, coachAId],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, safety_notes, status, created_by)
       VALUES
         ($1, 'Barbell Back Squat', 'Sit back evenly', 'Keep brace tight', 'ACTIVE', $3),
         ($2, 'Romanian Deadlift', 'Hinge at hips', 'Neutral spine', 'ACTIVE', $3)`,
      [exercise1Id, exercise2Id, coachAId],
    );

    // 1. Retired V1 DRAFT/update/publish and legacy direct-save PUT /current return 410 when enableLegacyWrites=false
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/training-plans`, coachAToken, 'POST', {
        title: 'V1 Legacy Plan',
        days: [{ dayNumber: 1, title: 'Day 1', exercises: [{ exerciseId: exercise1Id, displayOrder: 1, sets: 3, reps: '10' }] }],
      })).status,
      410,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/training-plans/${randomUUID()}/publications`, coachAToken, 'POST', {})).status,
      410,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/training-plans/current`, coachAToken, 'PUT', {
        title: 'Direct PUT Disabled',
        days: [{ dayNumber: 1, title: 'Day 1', exercises: [{ exerciseId: exercise1Id, displayOrder: 1, sets: 3, reps: '10' }] }],
      })).status,
      410,
    );

    const currentWeek = resolveCurrentWeekStart();
    // Seed a prior ARCHIVED version 1 plan to verify history preservation
    const archivedSeedId = randomUUID();
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, goal, week_start, start_date, end_date, version, status, published_at, archived_at)
       VALUES ($1, $2, $3, $4, 'Giáo án Nền Tảng Cũ', 'Khởi động', $5, $5, $5::date + 6, 1, 'ARCHIVED', now() - interval '30 days', now() - interval '10 days')`,
      [archivedSeedId, relActiveId, activeMemberId, coachAId, currentWeek],
    );

    // 2. Save weekly draft (Member still sees null) -> publish creates ACTIVE version 2
    const v1Payload = {
      title: 'Giáo án Tăng sức mạnh V1',
      goal: 'Tăng 1RM Squat',
      days: [
        {
          dayNumber: 1,
          title: 'Thân dưới',
          exercises: [
            { exerciseId: exercise1Id, displayOrder: 1, sets: 4, reps: '8', restSeconds: 90, notes: 'Tempo 3-1-1' },
          ],
        },
      ],
    };
    const draft1 = await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: currentWeek,
      payload: v1Payload,
      expectedDraftId: null,
      baselinePublishedId: null,
    });
    assert.equal(draft1.status, 200);
    assert.equal((await callApi(baseUrl, '/training-plans/me/active', activeMemberToken, 'GET')).json.data, null);

    const pub1 = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${draft1.json.data.draft.id}/publish`,
      coachAToken,
      'POST',
      { expectedRevision: 1, idempotencyKey: 'capi06-pub-1' },
    );
    assert.equal(pub1.status, 200);
    const published1 = pub1.json.data.published;
    assert.equal(published1.status, 'ACTIVE');
    assert.equal(published1.version, 2);
    assert.equal(published1.days[0].exercises[0].exerciseName, 'Barbell Back Squat');

    // Member active & Coach list/detail match
    const memberActive1 = await callApi(baseUrl, '/training-plans/me/active', activeMemberToken, 'GET');
    assert.equal(memberActive1.status, 200);
    assert.equal(memberActive1.json.data.id, published1.id);
    assert.equal(memberActive1.json.data.days[0].exercises[0].exerciseId, exercise1Id);

    const coachDetail1 = await callApi(baseUrl, `/training-plans/${published1.id}`, coachAToken, 'GET');
    assert.equal(coachDetail1.status, 200);
    assert.equal(coachDetail1.json.data.title, 'Giáo án Tăng sức mạnh V1');

    // 3. Second weekly draft -> publish archives V1 and creates ACTIVE version 3 while preserving ARCHIVED history
    const v2Payload = {
      title: 'Giáo án Tăng sức mạnh V2',
      goal: 'Phát triển chuỗi sau',
      days: [
        {
          dayNumber: 1,
          title: 'Thân dưới nâng cao',
          exercises: [
            { exerciseId: exercise1Id, displayOrder: 1, sets: 5, reps: '5', restSeconds: 120 },
            { exerciseId: exercise2Id, displayOrder: 2, sets: 4, reps: '10', restSeconds: 90 },
          ],
        },
      ],
    };
    const draft2 = await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: currentWeek,
      payload: v2Payload,
      expectedDraftId: null,
      baselinePublishedId: published1.id,
    });
    assert.equal(draft2.status, 200);
    const pub2 = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${draft2.json.data.draft.id}/publish`,
      coachAToken,
      'POST',
      { expectedRevision: 1, idempotencyKey: 'capi06-pub-2' },
    );
    assert.equal(pub2.status, 200);
    const published2 = pub2.json.data.published;
    assert.equal(published2.status, 'ACTIVE');
    assert.notEqual(published2.id, published1.id);
    assert.equal(published2.version, 3);
    assert.equal(published2.days[0].exercises.length, 2);

    const memberActive2 = await callApi(baseUrl, '/training-plans/me/active', activeMemberToken, 'GET');
    assert.equal(memberActive2.status, 200);
    assert.equal(memberActive2.json.data.title, 'Giáo án Tăng sức mạnh V2');
    assert.equal(memberActive2.json.data.days[0].exercises.length, 2);

    const memberHistory = await callApi(baseUrl, '/training-plans/me/history', activeMemberToken, 'GET');
    assert.equal(memberHistory.status, 200);
    assert.equal(memberHistory.json.data.length, 3);
    const archivedV1 = memberHistory.json.data.find((p) => p.id === archivedSeedId);
    assert.equal(archivedV1.status, 'ARCHIVED');
    assert.ok(archivedV1.archivedAt);

    const coachPlans = await callApi(baseUrl, `/coach/members/${activeMemberId}/training-plans`, coachAToken, 'GET');
    assert.equal(coachPlans.status, 200);
    assert.equal(coachPlans.json.data.length, 3);

    // 4. PAUSED, ENDED, Coach B, and Member write attempts are all blocked on weekly draft endpoint
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${pausedMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
        kind: 'TRAINING', weekStart: currentWeek, expectedDraftId: null, baselinePublishedId: null, payload: v1Payload,
      })).status,
      403,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${endedMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
        kind: 'TRAINING', weekStart: currentWeek, expectedDraftId: null, baselinePublishedId: null, payload: v1Payload,
      })).status,
      403,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachBToken, 'PUT', {
        kind: 'TRAINING', weekStart: currentWeek, expectedDraftId: null, baselinePublishedId: null, payload: v1Payload,
      })).status,
      403,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, activeMemberToken, 'PUT', {
        kind: 'TRAINING', weekStart: currentWeek, expectedDraftId: null, baselinePublishedId: null, payload: v1Payload,
      })).status,
      403,
    );
  },
);
