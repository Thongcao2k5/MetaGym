import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';

import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'capi07-meal-plans-pg-secret-32chars';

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
  'CAPI-07 (Postgres): structured meal plans add/edit/delete->Member/PG kcal sync, hidden/invalid 422, PAUSED/ENDED/RBAC & retired V1 410',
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
    const foodChickenId = randomUUID();
    const foodOatsId = randomUUID();
    const foodHiddenId = randomUUID();

    const coachAToken = tokenFor(coachAId, 'COACH');
    const coachBToken = tokenFor(coachBId, 'COACH');
    const memberToken = tokenFor(activeMemberId, 'MEMBER');

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.end();
      const cleanup = new pg.Pool({ connectionString: databaseUrl });
      try {
        await cleanup.query(`DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId, activeMemberId, pausedMemberId, endedMemberId]]);
        await cleanup.query(`DELETE FROM coach_weekly_plan_drafts WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]);
        await cleanup.query(`DELETE FROM nutrition_guide_revisions WHERE guide_id IN
          (SELECT id FROM nutrition_guides WHERE coach_id = ANY($1::uuid[]))`, [[coachAId, coachBId]]);
        await cleanup.query(`DELETE FROM nutrition_guides WHERE coach_id = ANY($1::uuid[])`, [[coachAId, coachBId]]);
        await cleanup.query(`DELETE FROM nutrition_foods WHERE id = ANY($1::uuid[])`, [[foodChickenId, foodOatsId, foodHiddenId]]);
        await cleanup.query(`DELETE FROM coach_relationships WHERE id = ANY($1::uuid[])`, [[relActiveId, relPausedId, relEndedId]]);
        await cleanup.query(`DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [[coachAId, coachBId]]);
        await cleanup.query(`DELETE FROM users WHERE id = ANY($1::uuid[])`, [[coachAId, coachBId, activeMemberId, pausedMemberId, endedMemberId]]);
      } finally { await cleanup.end(); }
    });

    for (const [id, email, role, name] of [
      [coachAId, `coacha-07-${coachAId}@test.local`, 'COACH', 'Coach A 07'],
      [coachBId, `coachb-07-${coachBId}@test.local`, 'COACH', 'Coach B 07'],
      [activeMemberId, `m-act-07-${activeMemberId}@test.local`, 'MEMBER', 'Active Member 07'],
      [pausedMemberId, `m-pau-07-${pausedMemberId}@test.local`, 'MEMBER', 'Paused Member 07'],
      [endedMemberId, `m-end-07-${endedMemberId}@test.local`, 'MEMBER', 'Ended Member 07'],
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
       VALUES ($1, $2, $3, 'ENDED', now(), $3, 'Finished test')`,
      [relEndedId, endedMemberId, coachAId],
    );
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES
         ($1, 'Ức gà CAPI07', 165, true),
         ($2, 'Yến mạch CAPI07', 389, true),
         ($3, 'Món đã ẩn CAPI07', 250, false)`,
      [foodChickenId, foodOatsId, foodHiddenId],
    );

    // 1. GET /nutrition-foods returns active foods only for Coach, 403 for Member
    assert.equal((await callApi(baseUrl, '/nutrition-foods', memberToken, 'GET')).status, 403);
    const foodsRes = await callApi(baseUrl, '/nutrition-foods', coachAToken, 'GET');
    assert.equal(foodsRes.status, 200);
    const returnedFoodIds = new Set(foodsRes.json.data.map((f) => f.id));
    assert.ok(returnedFoodIds.has(foodChickenId));
    assert.ok(returnedFoodIds.has(foodOatsId));
    assert.ok(!returnedFoodIds.has(foodHiddenId));

    const currentWeek = resolveCurrentWeekStart();
    // 2. Hidden food / missing food / invalid payload -> 422/400 without saving; legacy PUT returns 410
    assert.equal(
      (await callApi(baseUrl, `/coach/meal-plans/${activeMemberId}`, coachAToken, 'PUT', {
        title: 'Legacy Put',
        items: [{ day: 1, meal: 'LUNCH', foodId: foodChickenId, grams: 200 }],
      })).status,
      410,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
        kind: 'NUTRITION',
        weekStart: currentWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: {
          title: 'Invalid Hidden Food',
          items: [{ day: 1, meal: 'LUNCH', foodId: foodHiddenId, grams: 200 }],
        },
      })).status,
      422,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
        kind: 'NUTRITION',
        weekStart: currentWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: {
          title: 'Invalid Missing Food',
          items: [{ day: 1, meal: 'LUNCH', foodId: randomUUID(), grams: 200 }],
        },
      })).status,
      422,
    );
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
        kind: 'NUTRITION',
        weekStart: currentWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: {
          title: 'Invalid Grams',
          items: [{ day: 1, meal: 'LUNCH', foodId: foodChickenId, grams: 0 }],
        },
      })).status,
      422,
    );

    // 3. Coach A saves draft then publishes -> Member & PG match grams & kcal
    const draft1 = await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: currentWeek,
      payload: {
        title: 'Thực đơn CAPI07 V1',
        notes: 'Uống 2.5L nước/ngày',
        items: [
          { day: 1, meal: 'BREAKFAST', foodId: foodOatsId, grams: 100 },
          { day: 1, meal: 'LUNCH', foodId: foodChickenId, grams: 200 },
        ],
      },
      expectedDraftId: null,
      baselinePublishedId: null,
    });
    assert.equal(draft1.status, 200);
    assert.equal(draft1.json.data.draft.payload.items.length, 2);
    assert.equal(draft1.json.data.draft.payload.items[0].kcalPer100g, 389);
    assert.equal(draft1.json.data.draft.payload.items[1].kcalPer100g, 165);
    assert.equal((await callApi(baseUrl, '/meal-plans/me', memberToken, 'GET')).json.data.length, 0);

    const pub1 = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${draft1.json.data.draft.id}/publish`,
      coachAToken,
      'POST',
      { expectedRevision: 1, idempotencyKey: 'capi07-pub-1' },
    );
    assert.equal(pub1.status, 200);

    const memberMe1 = await callApi(baseUrl, '/meal-plans/me', memberToken, 'GET');
    assert.equal(memberMe1.status, 200);
    assert.equal(memberMe1.json.data.length, 1);
    assert.equal(memberMe1.json.data[0].title, 'Thực đơn CAPI07 V1');
    assert.equal(memberMe1.json.data[0].items.length, 2);

    // 4. Coach A edits grams & deletes 1 item via draft -> publish -> Member & PG reflect updated items
    const draft2 = await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: currentWeek,
      payload: {
        title: 'Thực đơn CAPI07 V2',
        notes: 'Đã điều chỉnh gram đạm',
        items: [
          { day: 2, meal: 'DINNER', foodId: foodChickenId, grams: 250 },
        ],
      },
      expectedDraftId: null,
      baselinePublishedId: pub1.json.data.published.id,
    });
    assert.equal(draft2.status, 200);
    const pub2 = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${draft2.json.data.draft.id}/publish`,
      coachAToken,
      'POST',
      { expectedRevision: 1, idempotencyKey: 'capi07-pub-2' },
    );
    assert.equal(pub2.status, 200);
    assert.equal(pub2.json.data.published.items.length, 1);
    assert.equal(pub2.json.data.published.items[0].grams, 250);
    assert.equal(pub2.json.data.published.items[0].day, 2);
    assert.equal(pub2.json.data.published.items[0].meal, 'DINNER');

    const memberMe2 = await callApi(baseUrl, '/meal-plans/me', memberToken, 'GET');
    assert.equal(memberMe2.status, 200);
    const activeV2 = memberMe2.json.data.find((g) => g.status === 'ACTIVE');
    assert.equal(activeV2.items.length, 1);
    assert.equal(activeV2.items[0].grams, 250);
    assert.equal(activeV2.items[0].kcalPer100g, 165);

    const { rows: dbRows } = await database.query(
      `SELECT title, meal_items FROM nutrition_guides WHERE member_id = $1 AND status = 'ACTIVE'`,
      [activeMemberId],
    );
    assert.equal(dbRows.length, 1);
    assert.equal(dbRows[0].title, 'Thực đơn CAPI07 V2');
    assert.equal(dbRows[0].meal_items.length, 1);
    assert.equal(dbRows[0].meal_items[0].grams, 250);

    // 5. PAUSED, ENDED, Coach B, and Member writes blocked; retired V1 returns 410
    const sampleBody = {
      kind: 'NUTRITION',
      weekStart: currentWeek,
      expectedDraftId: null,
      baselinePublishedId: null,
      payload: {
        title: 'Blocked Write',
        items: [{ day: 1, meal: 'LUNCH', foodId: foodChickenId, grams: 150 }],
      },
    };
    assert.equal((await callApi(baseUrl, `/coach/members/${pausedMemberId}/weekly-plans/draft`, coachAToken, 'PUT', sampleBody)).status, 403);
    assert.equal((await callApi(baseUrl, `/coach/members/${endedMemberId}/weekly-plans/draft`, coachAToken, 'PUT', sampleBody)).status, 403);
    assert.equal((await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, coachBToken, 'PUT', sampleBody)).status, 403);
    assert.equal((await callApi(baseUrl, `/coach/members/${activeMemberId}/weekly-plans/draft`, memberToken, 'PUT', sampleBody)).status, 403);
    assert.equal(
      (await callApi(baseUrl, `/coach/members/${activeMemberId}/nutrition-guides`, coachAToken, 'POST', {
        title: 'Legacy V1 Guide',
        content: 'Retired',
      })).status,
      410,
    );
  },
);
