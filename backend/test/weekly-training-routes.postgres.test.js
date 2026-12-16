import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';
import { getAdjacentWeekStart, resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'weekly-training-routes-secret-32chars';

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
  'B2: weekly training routes protect drafts, preserve custom exercises, scope active/history by week, and block PUT /current',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const app = createApp({ database, jwtSecret: secret, enableLegacyWrites: false, nodeEnv: 'test' });
    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;

    const [coachA, coachB, memberA, relA, exId] = Array.from({ length: 5 }, randomUUID);
    const coachAToken = tokenFor(coachA, 'COACH');
    const coachBToken = tokenFor(coachB, 'COACH');
    const memberToken = tokenFor(memberA, 'MEMBER');
    const curWeek = resolveCurrentWeekStart();
    const nextWeek = getAdjacentWeekStart(curWeek, 1);

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_notifications WHERE user_id = $1`, [memberA]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1))`, [memberA]);
      await database.query(`DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1)`, [memberA]);
      await database.query(`DELETE FROM training_plans WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM exercises WHERE id = $1`, [exId]);
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [relA]);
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
    await database.query(`INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`, [relA, memberA, coachA]);
    await database.query(`INSERT INTO exercises (id, name, instructions, status, created_by) VALUES ($1, 'Bench Press', 'Press', 'ACTIVE', $2)`, [exId, coachA]);

    // A missing published baseline must not silently create a draft.
    for (const suffix of ['', '/copy-previous']) {
      const res = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft${suffix}`, coachAToken, suffix ? 'POST' : 'PUT', {
        kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null,
        ...(suffix ? {} : { payload: { title: 'Stale client', days: [] } }),
      });
      assert.equal(res.status, 400);
    }

    // 1. Legacy direct publish PUT /current returns 410
    const putLegacy = await callApi(baseUrl, `/coach/members/${memberA}/training-plans/current`, coachAToken, 'PUT', {
      title: 'Legacy',
      days: [{ dayNumber: 1, title: 'D1', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 3, reps: '10' }] }],
    });
    assert.equal(putLegacy.status, 410);

    // 2. Save draft for current week with custom exercise marker
    const customNotes = 'Giữ lưng thẳng\n[[MG_CUSTOM_EXERCISES]][{"o":2,"n":"Cable Fly Tự Do","s":3,"r":"15","rs":45}]';
    const saveCur = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: curWeek,
      payload: {
        title: 'Tuần hiện tại 3 buổi',
        goal: 'Sức mạnh',
        days: [
          {
            dayNumber: 1,
            title: 'Ngực',
            notes: customNotes,
            exercises: [{ exerciseId: exId, displayOrder: 1, sets: 4, reps: '8', restSeconds: 90 }],
          },
        ],
      },
      expectedDraftId: null,
      baselinePublishedId: null,
    });
    assert.equal(saveCur.status, 200);
    const curDraftId = saveCur.json.data.draft.id;
    assert.equal(saveCur.json.data.draft.source, 'MANUAL');

    // Member cannot see draft via active, history, or direct ID
    assert.equal((await callApi(baseUrl, `/training-plans/me/active?weekStart=${curWeek}`, memberToken)).json.data, null);
    assert.equal((await callApi(baseUrl, `/training-plans/me/history`, memberToken)).json.data.length, 0);
    assert.equal((await callApi(baseUrl, `/training-plans/${curDraftId}`, memberToken)).status, 404);
    assert.equal((await callApi(baseUrl, `/coach/weekly-plan-drafts/${curDraftId}`, coachBToken)).status, 404);

    // 3. Preview & publish current week
    const previewCur = await callApi(baseUrl, `/coach/weekly-plan-drafts/${curDraftId}/preview`, coachAToken);
    assert.equal(previewCur.status, 200);
    assert.equal(previewCur.json.data.canPublish, true);

    const pubCur = await callApi(baseUrl, `/coach/weekly-plan-drafts/${curDraftId}/publish`, coachAToken, 'POST', {
      expectedRevision: 1,
      idempotencyKey: 'pub-cur-1',
    });
    assert.equal(pubCur.status, 200);
    const curPlanId = pubCur.json.data.published.id;
    assert.equal(pubCur.json.data.published.weekStart, curWeek);
    assert.ok(pubCur.json.data.published.days[0].notes.includes('Cable Fly Tự Do'));

    // 4. Publish NEXT week -> current week active (when weekStart omitted) MUST still return curPlanId!
    const saveNext = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: nextWeek,
      payload: {
        title: 'Tuần sau 4 buổi',
        days: [
          {
            dayNumber: 2,
            title: 'Lưng',
            exercises: [{ exerciseId: exId, displayOrder: 1, sets: 3, reps: '10', restSeconds: 60 }],
          },
        ],
      },
      expectedDraftId: null,
      baselinePublishedId: null,
    });
    assert.equal(saveNext.status, 200);
    const nextDraftId = saveNext.json.data.draft.id;
    const pubNext = await callApi(baseUrl, `/coach/weekly-plan-drafts/${nextDraftId}/publish`, coachAToken, 'POST', {
      expectedRevision: 1,
      idempotencyKey: 'pub-next-1',
    });
    assert.equal(pubNext.status, 200);
    const nextPlanId = pubNext.json.data.published.id;

    const memberDefaultActive = await callApi(baseUrl, `/training-plans/me/active`, memberToken);
    assert.equal(memberDefaultActive.status, 200);
    assert.equal(memberDefaultActive.json.data.id, curPlanId);

    const memberNextActive = await callApi(baseUrl, `/training-plans/me/active?weekStart=${nextWeek}`, memberToken);
    assert.equal(memberNextActive.status, 200);
    assert.equal(memberNextActive.json.data.id, nextPlanId);

    const histCur = await callApi(baseUrl, `/training-plans/me/history?weekStart=${curWeek}`, memberToken);
    assert.equal(histCur.json.data.length, 1);
    assert.equal(histCur.json.data[0].id, curPlanId);

    // Direct ID read blocked for Coach B, allowed for Member & Coach A
    assert.equal((await callApi(baseUrl, `/training-plans/${curPlanId}`, coachBToken)).status, 404);
    assert.equal((await callApi(baseUrl, `/training-plans/${curPlanId}`, memberToken)).status, 200);

    const endpoint = `/coach/members/${memberA}/weekly-plans/current`;
    const changes = { kind: 'TRAINING', weekStart: nextWeek, baselinePublishedId: pubNext.json.data.published.id,
      payload: {title: 'New weekly plan', days: [{ dayNumber: 2, title: 'Lưng', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 5, reps: '10', restSeconds: 60 }] }]} };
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
