import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';
import { loadAiUserContext } from '../src/modules/communication/ai-context.js';
import {
  getAdjacentWeekStart,
  resolveCurrentWeekStart,
} from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'weekly-cross-module-secret-32chars';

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
  'B4: future-week publish does not hijack ai-context or coach-bookings, and coach transfer isolates old drafts',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const app = createApp({ database, jwtSecret: secret, enableLegacyWrites: false, nodeEnv: 'test' });
    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;

    const [coach1, coach2, member, rel1, rel2, exId, foodId] = Array.from({ length: 7 }, randomUUID);
    const coach1Token = tokenFor(coach1, 'COACH');
    const coach2Token = tokenFor(coach2, 'COACH');
    const curWeek = resolveCurrentWeekStart();
    const nextWeek = getAdjacentWeekStart(curWeek, 1);

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_notifications WHERE user_id IN ($1, $2, $3)`, [coach1, coach2, member]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM nutrition_guide_revisions WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM nutrition_guides WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1))`, [member]);
      await database.query(`DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1)`, [member]);
      await database.query(`DELETE FROM training_plans WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM nutrition_foods WHERE id = $1`, [foodId]);
      await database.query(`DELETE FROM exercises WHERE id = $1`, [exId]);
      await database.query(`DELETE FROM coach_relationships WHERE id IN ($1, $2)`, [rel1, rel2]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id IN ($1, $2)`, [coach1, coach2]);
      await database.query(`DELETE FROM users WHERE id IN ($1, $2, $3)`, [coach1, coach2, member]);
      await database.end();
    });

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES
         ($1, $4, 'hash', 'COACH', 'Coach 1', 'ACTIVE'),
         ($2, $5, 'hash', 'COACH', 'Coach 2', 'ACTIVE'),
         ($3, $6, 'hash', 'MEMBER', 'Member B4', 'ACTIVE')`,
      [coach1, coach2, member, `${coach1}@test.local`, `${coach2}@test.local`, `${member}@test.local`],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8), ($2, 8)`, [coach1, coach2]);
    await database.query(`INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`, [rel1, member, coach1]);
    await database.query(`INSERT INTO exercises (id, name, instructions, status, created_by) VALUES ($1, 'Row', 'Pull', 'ACTIVE', $2)`, [exId, coach1]);
    await database.query(`INSERT INTO nutrition_foods (id, name, kcal_per_100g, active) VALUES ($1, 'Gạo lứt B4', 112, true)`, [foodId]);

    // 1. Publish NEXT week BEFORE current week is published
    const nextTrainDraft = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coach1Token, 'PUT', {
      kind: 'TRAINING',
      weekStart: nextWeek,
      expectedDraftId: null,
      baselinePublishedId: null,
      payload: {
        title: 'Tuần sau Tập trước',
        days: [{ dayNumber: 1, title: 'Next Mon', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 3, reps: '10' }] }],
      },
    });
    assert.equal(nextTrainDraft.status, 200);
    const nextTraining = await callApi(baseUrl, `/coach/weekly-plan-drafts/${nextTrainDraft.json.data.draft.id}/publish`, coach1Token, 'POST', {
      expectedRevision: 1,
      idempotencyKey: 'b4-next-train',
    });

    const nextNutriDraft = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coach1Token, 'PUT', {
      kind: 'NUTRITION',
      weekStart: nextWeek,
      expectedDraftId: null,
      baselinePublishedId: null,
      payload: {
        title: 'Tuần sau Ăn trước',
        items: [{ day: 1, meal: 'LUNCH', foodId, grams: 150 }],
      },
    });
    await callApi(baseUrl, `/coach/weekly-plan-drafts/${nextNutriDraft.json.data.draft.id}/publish`, coach1Token, 'POST', {
      expectedRevision: 1,
      idempotencyKey: 'b4-next-nutri',
    });

    // Save an OPEN draft for current week (MUST NEVER leak to Member AI context!)
    const openCurDraft = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coach1Token, 'PUT', {
      kind: 'TRAINING',
      weekStart: curWeek,
      expectedDraftId: null,
      baselinePublishedId: null,
      payload: {
        title: 'Bản nháp bí mật tuần này',
        days: [{ dayNumber: 1, title: 'Secret Draft Day', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 3, reps: '12' }] }],
      },
    });
    assert.equal(openCurDraft.status, 200);

    // Member ai-context MUST NOT see next week OR open current week draft
    const ctxBefore = await loadAiUserContext(database, { id: member, role: 'MEMBER' });
    assert.equal(ctxBefore.activePlan, null);
    assert.equal(ctxBefore.nutrition.activePlan, null);

    // Now publish current week -> Member ai-context sees current week (NOT next week)
    await callApi(baseUrl, `/coach/weekly-plan-drafts/${openCurDraft.json.data.draft.id}/publish`, coach1Token, 'POST', {
      expectedRevision: 1,
      idempotencyKey: 'b4-cur-train',
    });
    const ctxAfter = await loadAiUserContext(database, { id: member, role: 'MEMBER' });
    assert.equal(ctxAfter.activePlan.title, 'Bản nháp bí mật tuần này');

    // 2. Coach transfer: open draft from Coach 1 gets DISCARDED, Coach 2 cannot read it and can create own draft
    const coach1NextDraft = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coach1Token, 'PUT', {
      kind: 'TRAINING',
      weekStart: nextWeek,
      expectedDraftId: null,
      baselinePublishedId: nextTraining.json.data.published.id,
      payload: {
        title: 'Nháp Coach 1 trước chuyển',
        days: [{ dayNumber: 2, title: 'Tue', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 3, reps: '10' }] }],
      },
    });
    assert.equal(coach1NextDraft.status, 200);
    const oldDraftId = coach1NextDraft.json.data.draft.id;

    await database.query(
      `UPDATE coach_relationships SET status = 'ENDED', ended_at = now(), ended_by = $2, end_reason = 'Transfer test' WHERE id = $1`,
      [rel1, coach1],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`,
      [rel2, member, coach2],
    );

    const oldDraftRow = await database.query(`SELECT status FROM coach_weekly_plan_drafts WHERE id = $1`, [oldDraftId]);
    assert.equal(oldDraftRow.rows[0].status, 'DISCARDED');
    assert.equal((await callApi(baseUrl, `/coach/weekly-plan-drafts/${oldDraftId}`, coach1Token)).status, 403);
    assert.equal((await callApi(baseUrl, `/coach/weekly-plan-drafts/${oldDraftId}`, coach2Token)).status, 404);

    const coach2Draft = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coach2Token, 'PUT', {
      kind: 'TRAINING',
      weekStart: nextWeek,
      expectedDraftId: null,
      baselinePublishedId: null,
      payload: {
        title: 'Nháp mới của Coach 2',
        days: [{ dayNumber: 2, title: 'Tue C2', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 4, reps: '8' }] }],
      },
    });
    assert.equal(coach2Draft.status, 200);
    assert.equal(coach2Draft.json.data.draft.coachId, coach2);
  },
);
