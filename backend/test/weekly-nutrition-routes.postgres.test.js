import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';
import {
  getAdjacentWeekStart,
  getIsoWeekday,
  getVietnamToday,
  resolveCurrentWeekStart,
} from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'weekly-nutrition-routes-secret-32chars';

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
  'B3: weekly nutrition routes save notes to draft only, preserve portions/kcal, retain advisory allergy warnings, and isolate future week from member/nutrition/day',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const app = createApp({ database, jwtSecret: secret, enableLegacyWrites: false, nodeEnv: 'test' });
    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;

    const [coachA, coachB, memberA, relA, foodChicken, foodOats, foodPeanut] = Array.from({ length: 7 }, randomUUID);
    const coachAToken = tokenFor(coachA, 'COACH');
    const coachBToken = tokenFor(coachB, 'COACH');
    const memberToken = tokenFor(memberA, 'MEMBER');
    const today = getVietnamToday();
    const todayWeekday = getIsoWeekday(today);
    const curWeek = resolveCurrentWeekStart();
    const nextWeek = getAdjacentWeekStart(curWeek, 1);

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_notifications WHERE user_id = $1`, [memberA]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM member_nutrition_days WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM nutrition_guide_revisions WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM nutrition_guides WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM nutrition_foods WHERE id IN ($1, $2, $3)`, [foodChicken, foodOats, foodPeanut]);
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [relA]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [memberA]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id IN ($1, $2)`, [coachA, coachB]);
      await database.query(`DELETE FROM users WHERE id IN ($1, $2, $3)`, [coachA, coachB, memberA]);
      await database.end();
    });

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES
         ($1, $4, 'hash', 'COACH', 'Coach A', 'ACTIVE'),
         ($2, $5, 'hash', 'COACH', 'Coach B', 'ACTIVE'),
         ($3, $6, 'hash', 'MEMBER', 'Member A', 'ACTIVE')`,
      [coachA, coachB, memberA, `${coachA}@test.local`, `${coachB}@test.local`, `${memberA}@test.local`],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8), ($2, 8)`, [coachA, coachB]);
    await database.query(
      `INSERT INTO member_profiles (user_id, fitness_goal, dietary_preferences)
       VALUES ($1, 'Giữ cơ', 'Dị ứng đậu phộng')`,
      [memberA],
    );
    await database.query(`INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`, [relA, memberA, coachA]);
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES
         ($1, 'Ức gà hấp', 165, true),
         ($2, 'Yến mạch', 389, true),
         ($3, 'Bơ đậu phộng', 588, true)`,
      [foodChicken, foodOats, foodPeanut],
    );

    // 1. Legacy PUT /coach/meal-plans/:memberId is disabled with 410
    assert.equal(
      (await callApi(baseUrl, `/coach/meal-plans/${memberA}`, coachAToken, 'PUT', {
        title: 'Legacy PUT',
        items: [{ day: 1, meal: 'LUNCH', foodId: foodChicken, grams: 150 }],
      })).status,
      410,
    );
    // Unrelated coach B gets 404 on GET /coach/meal-plans/:memberId
    assert.equal((await callApi(baseUrl, `/coach/meal-plans/${memberA}`, coachBToken)).status, 404);

    // 2. Coach saves nutrition draft for current week with notes -> Member still sees []
    const draft1 = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: curWeek,
      payload: {
        title: 'Thực đơn tuần hiện tại',
        notes: 'Uống 2.5L nước, không dùng đậu phộng',
        items: [{ day: todayWeekday, meal: 'LUNCH', foodId: foodChicken, grams: 200, unit: 'g' }],
      },
      expectedDraftId: null,
      baselinePublishedId: null,
    });
    assert.equal(draft1.status, 200);
    assert.equal(draft1.json.data.draft.payload.items[0].kcal, 330);
    assert.equal((await callApi(baseUrl, '/meal-plans/me', memberToken)).json.data.length, 0);

    // Publish current week
    const pub1 = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${draft1.json.data.draft.id}/publish`,
      coachAToken,
      'POST',
      { expectedRevision: 1, idempotencyKey: 'nutri-cur-1' },
    );
    assert.equal(pub1.status, 200);
    assert.equal(pub1.json.data.published.weekStart, curWeek);

    const staleBaseline = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'NUTRITION', weekStart: curWeek, expectedDraftId: null,
      baselinePublishedId: null,
      payload: {
        title: 'Client chưa thấy bản vừa gửi',
        items: [{ day: todayWeekday, meal: 'LUNCH', foodId: foodChicken, grams: 250 }],
      },
    });
    assert.equal(staleBaseline.status, 409);

    // 3. Coach saves draft editing ONLY notes for current week -> Member still sees old notes!
    const editNotesDraft = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: curWeek,
      payload: {
        title: 'Thực đơn tuần hiện tại (nháp mới)',
        notes: 'Ghi chú nháp riêng tư chưa gửi',
        items: [{ day: todayWeekday, meal: 'LUNCH', foodId: foodChicken, grams: 250 }],
      },
      expectedDraftId: null,
      baselinePublishedId: pub1.json.data.published.id,
    });
    assert.equal(editNotesDraft.status, 200);
    const memberMeWhileDraft = await callApi(baseUrl, '/meal-plans/me', memberToken);
    assert.equal(memberMeWhileDraft.json.data.length, 1);
    assert.equal(memberMeWhileDraft.json.data[0].title, 'Thực đơn tuần hiện tại');
    assert.equal(memberMeWhileDraft.json.data[0].notes, 'Uống 2.5L nước, không dùng đậu phộng');

    // 4. Draft containing peanut food -> blocked with 422 on publish
    const allergyDraft = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: nextWeek,
      payload: {
        title: 'Tuần sau có dị ứng',
        notes: '',
        items: [{ day: todayWeekday, meal: 'BREAKFAST', foodId: foodPeanut, grams: 40 }],
      },
      expectedDraftId: null,
      baselinePublishedId: null,
    });
    assert.equal(allergyDraft.status, 200);
    assert.equal(allergyDraft.json.data.hasBlockingDanger, true);
    const advisoryPreview = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${allergyDraft.json.data.draft.id}/preview`,
      coachAToken,
      'GET',
      undefined,
    );
    assert.equal(advisoryPreview.status, 200);
    assert.equal(advisoryPreview.json.data.canPublish, true);

    // Fix next week draft to safe Oats & publish -> MUST NOT change today's /meal-plans/me default OR /member/nutrition/day snapshot!
    const fixedNext = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: nextWeek,
      payload: {
        title: 'Thực đơn tuần sau an toàn',
        notes: 'An toàn cho tuần sau',
        items: [{ day: todayWeekday, meal: 'BREAKFAST', foodId: foodOats, grams: 80 }],
      },
      expectedDraftId: allergyDraft.json.data.draft.id,
      expectedRevision: 1,
    });
    assert.equal(fixedNext.status, 200);
    const pubNext = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${fixedNext.json.data.draft.id}/publish`,
      coachAToken,
      'POST',
      { expectedRevision: 2, idempotencyKey: 'nutri-next-ok' },
    );
    assert.equal(pubNext.status, 200);

    const memberDay = await callApi(baseUrl, `/member/nutrition/day?date=${today}`, memberToken);
    assert.equal(memberDay.status, 200);
    assert.equal(memberDay.json.data.plan.title, 'Thực đơn tuần hiện tại');
    assert.equal(memberDay.json.data.plan.items[0].foodId, foodChicken);

    const memberDefaultList = await callApi(baseUrl, '/meal-plans/me', memberToken);
    assert.equal(memberDefaultList.json.data.length, 1);
    assert.equal(memberDefaultList.json.data[0].weekStart, curWeek);

    const memberNextList = await callApi(baseUrl, `/meal-plans/me?weekStart=${nextWeek}`, memberToken);
    assert.equal(memberNextList.json.data.length, 1);
    assert.equal(memberNextList.json.data[0].title, 'Thực đơn tuần sau an toàn');

    const endpoint = `/coach/members/${memberA}/weekly-plans/current`;
    const changes = { kind: 'NUTRITION', weekStart: nextWeek, baselinePublishedId: pubNext.json.data.published.id,
      payload: {title:'New weekly plan',notes:'Updated',items:[{day:todayWeekday,meal:'BREAKFAST',foodId:foodOats,grams:110}]} };
    const countDrafts = async () => (await database.query(
      'SELECT count(*)::int AS n FROM coach_weekly_plan_drafts WHERE member_id=$1 AND week_start=$2', [memberA, nextWeek])).rows[0].n;
    assert.equal(await countDrafts(), 0);
    const review = await callApi(baseUrl, endpoint+'/preview', coachAToken, 'POST', changes);
    assert.equal(review.status, 200, JSON.stringify(review.json));
    assert.equal(review.json.data.draft.title, 'New weekly plan');
    assert.equal(await countDrafts(), 0);
    const update = () => callApi(baseUrl, endpoint+'/update', coachAToken, 'POST', {...changes,idempotencyKey:randomUUID()});
    const results = await Promise.all([update(),update()]);
    assert.deepEqual(results.map(r=>r.status).sort(), [200,409], JSON.stringify(results.map(r=>r.json.error)));
    assert.equal(await countDrafts(), 0);
    const afterUpdate = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans?kind=${changes.kind}&weekStart=${nextWeek}`, coachAToken);
    assert.equal(afterUpdate.json.data.published.title, 'New weekly plan');
    assert.equal(afterUpdate.json.data.draft, null);
  },
);
