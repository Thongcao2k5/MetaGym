import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import http from 'node:http';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';
import { loadAiUserContext } from '../src/modules/communication/ai-context.js';
import {
  isMultiWeekOrMonthlyRequest,
  resolveCoachPlanTurn,
} from '../src/modules/communication/coach-ai-conversation.js';
import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';
import {
  WeeklyPlanServiceError,
  saveWeeklyDraft,
} from '../src/modules/training/weekly-plan-draft.service.js';
import {
  previewWeeklyDraft,
  publishWeeklyDraft,
} from '../src/modules/training/weekly-plan-publish.service.js';
import { evaluateWeeklyPlanHealth } from '../src/modules/training/weekly-plan-safety.js';

async function callApi(baseUrl, path, token, method = 'GET', body = undefined) {
  const response = await fetch(`${baseUrl}/api/v1${path}`, {
    method,
    headers: {
      authorization: `Bearer ${token}`,
      'content-type': 'application/json',
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  const text = await response.text();
  return {
    status: response.status,
    json: text ? JSON.parse(text) : null,
  };
}

test('P0 #01 & P2 #09 unit: allergen synonyms, negation, chronic conditions, missing info & weekday phrase detection', () => {
  // Synonym "Bơ lạc" caught when profile only says "Dị ứng đậu phộng nặng"
  const peanutSynonym = evaluateWeeklyPlanHealth({
    profile: { dietaryPreferences: 'Dị ứng đậu phộng nặng' },
    kind: 'NUTRITION',
    payload: {
      title: 'Menu bơ lạc',
      items: [{ day: 1, meal: 'SNACK', foodId: randomUUID(), foodName: 'Bơ lạc', grams: 120, kcalPer100g: 588 }],
    },
  });
  assert.equal(peanutSynonym.hasBlockingDanger, true);
  assert.ok(peanutSynonym.warnings.some((w) => w.code === 'ALLERGEN_PEANUT' && w.severity === 'DANGER'));

  // Negation "Không dị ứng đậu phộng" must NOT falsely block "Bơ đậu phộng"
  const negatedAllergy = evaluateWeeklyPlanHealth({
    profile: { dietaryPreferences: 'Không dị ứng đậu phộng' },
    kind: 'NUTRITION',
    payload: {
      title: 'Menu thường',
      items: [{ day: 1, meal: 'SNACK', foodId: randomUUID(), foodName: 'Bơ đậu phộng', grams: 40, kcalPer100g: 588 }],
    },
  });
  assert.equal(negatedAllergy.hasBlockingDanger, false);

  // Mixed negated + positive clause still catches peanut
  const mixedClause = evaluateWeeklyPlanHealth({
    profile: { dietaryPreferences: 'Không dị ứng hải sản nhưng dị ứng đậu phộng nặng' },
    kind: 'NUTRITION',
    payload: {
      title: 'Menu tổng hợp',
      items: [
        { day: 1, meal: 'LUNCH', foodId: randomUUID(), foodName: 'Tôm hấp', grams: 150, kcalPer100g: 99 },
        { day: 1, meal: 'SNACK', foodId: randomUUID(), foodName: 'Bơ lạc', grams: 30, kcalPer100g: 588 },
      ],
    },
  });
  assert.equal(mixedClause.hasBlockingDanger, true);
  assert.equal(mixedClause.warnings.some((w) => w.code === 'ALLERGEN_SHELLFISH'), false);
  assert.equal(mixedClause.warnings.some((w) => w.code === 'ALLERGEN_PEANUT'), true);

  // Chronic condition checks
  const diabetes = evaluateWeeklyPlanHealth({
    profile: { healthNotes: 'Tiểu đường tuýp 2 cần kiểm soát đường huyết' },
    kind: 'NUTRITION',
    payload: {
      title: 'Thực đơn ngọt',
      items: [{ day: 1, meal: 'SNACK', foodId: randomUUID(), foodName: 'Trà sữa đường đen', grams: 300, kcalPer100g: 95 }],
    },
  });
  assert.equal(diabetes.hasBlockingDanger, true);
  assert.ok(diabetes.warnings.some((w) => w.code === 'CHRONIC_DIABETES_CONFLICT'));

  // Missing component / ambiguous generic food item emits non-blocking WARNING
  const unverified = evaluateWeeklyPlanHealth({
    profile: { dietaryPreferences: 'Dị ứng đậu phộng nặng' },
    kind: 'NUTRITION',
    payload: {
      title: 'Menu chưa rõ thành phần',
      items: [{ day: 1, meal: 'LUNCH', foodId: randomUUID(), foodName: 'Sốt bí mật chế biến sẵn', grams: 100 }],
    },
  });
  assert.equal(unverified.hasBlockingDanger, false);
  assert.ok(unverified.warnings.some((w) => w.code === 'NUTRITION_ALLERGEN_UNVERIFIED' && w.severity === 'WARNING'));

  // Structured allergens field check
  const structuredAllergen = evaluateWeeklyPlanHealth({
    profile: { dietaryPreferences: 'Dị ứng đậu phộng nặng' },
    kind: 'NUTRITION',
    payload: {
      title: 'Món trộn',
      items: [{ day: 1, meal: 'SNACK', foodId: randomUUID(), foodName: 'Thanh năng lượng', grams: 50, kcalPer100g: 420, allergens: ['peanut'] }],
    },
  });
  assert.equal(structuredAllergen.hasBlockingDanger, true);

  // P2 #09 weekday phrases vs true multi-week / monthly requests
  assert.equal(isMultiWeekOrMonthlyRequest('Chỉnh giáo án tập luyện thứ hai tuần này 45 phút'), false);
  assert.equal(isMultiWeekOrMonthlyRequest('Sửa lịch thứ ba tuần này và thứ năm tuần này'), false);
  assert.equal(isMultiWeekOrMonthlyRequest('Đổi bài tập thứ sáu tuần này'), false);
  assert.equal(isMultiWeekOrMonthlyRequest('Tạo giáo án 2 tuần cho học viên'), true);
  assert.equal(isMultiWeekOrMonthlyRequest('Lên thực đơn 1 tháng giảm mỡ'), true);
});

test(
  'Round 2 Postgres suite: covers P0 #01, P1 #02-#05, P1 #07, P2 #09 end-to-end',
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const secret = 'metagym-round2-verification-jwt-key-20261214';
    const [coach, member, relId, exBench, exRow, kneeCatalogEx, foodRice, foodButterNut, legacyPlanId, curPlanId, legacyGuideId, curGuideId] =
      Array.from({ length: 12 }, randomUUID);

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES ($1, $3, 'hash', 'COACH', 'Coach R2', 'ACTIVE'),
              ($2, $4, 'hash', 'MEMBER', 'Member R2', 'ACTIVE')`,
      [coach, member, `${coach}@test.local`, `${member}@test.local`],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)`, [coach]);
    await database.query(
      `INSERT INTO member_profiles (user_id, fitness_goal, injury_notes, dietary_preferences, health_notes)
       VALUES ($1, 'Tăng sức mạnh', '', 'Ăn uống bình thường', 'Ổn định')`,
      [member],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at)
       VALUES ($1, $2, $3, 'ACTIVE', now() - interval '30 days')`,
      [relId, member, coach],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Incline Bench Press', 'Lower slowly', 'ACTIVE', $3),
              ($2, 'Seated Cable Row', 'Pull cleanly', 'ACTIVE', $3)`,
      [exBench, exRow, coach],
    );
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES ($1, 'Cơm gạo lứt', 112, true),
              ($2, 'Bơ lạc', 588, true)`,
      [foodRice, foodButterNut],
    );

    const app = createApp({
      database,
      jwtSecret: secret,
      corsOrigin: 'http://127.0.0.1:3000',
    });
    const server = http.createServer(app);
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;
    const makeToken = (id, role) =>
      jwt.sign({ role, sessionVersion: 0 }, secret, {
        subject: id,
        audience: 'meta-gym-clients',
        issuer: 'meta-gym-api',
        expiresIn: 3600,
      });
    const coachToken = makeToken(coach, 'COACH');
    const memberToken = makeToken(member, 'MEMBER');

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_notifications WHERE user_id = $1`, [member]);
      await database.query(`DELETE FROM coach_ai_plan_results WHERE conversation_id IN (SELECT id FROM ai_conversations WHERE user_id = $1)`, [coach]);
      await database.query(`DELETE FROM ai_messages WHERE conversation_id IN (SELECT id FROM ai_conversations WHERE user_id = $1)`, [coach]);
      await database.query(`DELETE FROM ai_conversations WHERE user_id = $1`, [coach]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM member_nutrition_days WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM nutrition_guide_revisions WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM nutrition_guides WHERE member_id = $1`, [member]);
      await database.query(
        `DELETE FROM training_plan_day_meals WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1))`,
        [member],
      );
      await database.query(
        `DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1))`,
        [member],
      );
      await database.query(
        `DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1)`,
        [member],
      );
      await database.query(`DELETE FROM training_plans WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM nutrition_foods WHERE id IN ($1, $2)`, [foodRice, foodButterNut]);
      await database.query(`DELETE FROM exercises WHERE id IN ($1, $2, $3)`, [exBench, exRow, kneeCatalogEx]);
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [relId]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [member]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id = $1`, [coach]);
      await database.query(`DELETE FROM users WHERE id IN ($1, $2)`, [coach, member]);
      await database.end();
    });

    const curWeek = resolveCurrentWeekStart();
    const emptyWeek = '2027-01-11';
    const safetyWeek = '2027-01-04';

    // --- P1 #05: Legacy NULL week_start must NOT beat current week ACTIVE plan/guide ---
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
       VALUES
         ($1, $3, $4, $5, 'Legacy Null Plan', NULL, NULL, NULL, 1, 'ACTIVE', now()),
         ($2, $3, $4, $5, 'Current Week Plan', $6, $6, ($6::date + 6), 2, 'ACTIVE', now() - interval '1 day')`,
      [legacyPlanId, curPlanId, relId, member, coach, curWeek],
    );
    await database.query(
      `INSERT INTO nutrition_guides (id, relationship_id, member_id, coach_id, title, content, meal_items, week_start, version, status, published_at)
       VALUES
         ($1, $3, $4, $5, 'Legacy Null Guide', 'Legacy', $6::jsonb, NULL, 1, 'ACTIVE', now()),
         ($2, $3, $4, $5, 'Current Week Guide', 'Current', $6::jsonb, $7, 2, 'ACTIVE', now() - interval '1 day')`,
      [
        legacyGuideId,
        curGuideId,
        relId,
        member,
        coach,
        JSON.stringify([{ day: 1, meal: 'LUNCH', foodId: foodRice, foodName: 'Cơm gạo lứt', grams: 150, kcalPer100g: 112 }]),
        curWeek,
      ],
    );

    const activeTraining = await callApi(baseUrl, '/training-plans/me/active', memberToken);
    assert.equal(activeTraining.status, 200);
    assert.equal(activeTraining.json.data.id, curPlanId);

    const activeMealList = await callApi(baseUrl, '/meal-plans/me', memberToken);
    assert.equal(activeMealList.status, 200);
    assert.equal(activeMealList.json.data[0].id, curGuideId);

    const coachCurrentMeal = await callApi(baseUrl, `/coach/meal-plans/${member}`, coachToken);
    assert.equal(coachCurrentMeal.status, 200);
    assert.equal(coachCurrentMeal.json.data.id, curGuideId);

    const aiCtx = await loadAiUserContext(database, { id: member, role: 'MEMBER' });
    assert.equal(aiCtx.activePlan.title, 'Current Week Plan');
    assert.equal(aiCtx.nutrition.activePlan.title, 'Current Week Guide');

    // Legacy week_start IS NULL still acts as compatibility fallback on a week with no matching explicit week_start
    const legacyTrainingOnly = await callApi(baseUrl, '/training-plans/me/active', memberToken);
    assert.equal(legacyTrainingOnly.json.data.id, curPlanId);
    const legacyHistory = await callApi(baseUrl, '/training-plans/me/history', memberToken);
    assert.ok(legacyHistory.json.data.some((p) => p.id === legacyPlanId));

    // --- P1 #02: Strict concurrency contract (reject missing expectedDraftId / {} publish, atomic A vs B create) ---
    const missingDraftContract = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: emptyWeek,
      payload: { title: 'Thiếu hợp đồng', notes: '', items: [{ day: 1, meal: 'LUNCH', foodId: foodRice, grams: 100 }] },
    });
    assert.equal(missingDraftContract.status, 400);

    // Two clients edit the same revision. Only the winner may reach publication.
    for (const kind of ['TRAINING', 'NUTRITION']) {
      const weekStart = '2027-02-08';
      const path = `/coach/members/${member}/weekly-plans/draft`;
      const content = kind === 'TRAINING'
        ? { days: [{ dayNumber: 1, title: 'Mon', exercises: [{ exerciseId: exBench, displayOrder: 1, sets: 3, reps: '8' }] }] }
        : { items: [{ day: 1, meal: 'LUNCH', foodId: foodRice, grams: 150 }] };
      const create = { kind, weekStart, expectedDraftId: null, payload: { title: 'Initial', ...content } };
      assert.equal((await callApi(baseUrl, path, coachToken, 'PUT', create)).status, 400);
      const initial = await callApi(baseUrl, path, coachToken, 'PUT', { ...create, baselinePublishedId: null });
      assert.equal(initial.status, 200);
      const draft = initial.json.data.draft;
      const titles = ['Device A', 'Device B'];
      const edits = await Promise.all(titles.map((title) => callApi(baseUrl, path, coachToken, 'PUT', {
        kind, weekStart, expectedDraftId: draft.id, expectedRevision: draft.revision, payload: { title, ...content },
      })));
      assert.deepEqual(edits.map((r) => r.status).sort(), [200, 409]);
      assert.equal(edits.find((r) => r.status === 409).json.error.code, 'REVISION_CONFLICT');
      const index = edits.findIndex((r) => r.status === 200);
      const saved = edits[index].json.data.draft;
      assert.equal(saved.revision, draft.revision + 1);
      const publish = (expectedRevision) => callApi(baseUrl, `/coach/weekly-plan-drafts/${draft.id}/publish`,
        coachToken, 'POST', { expectedRevision, idempotencyKey: randomUUID() });
      assert.equal((await publish(draft.revision)).status, 409);
      const sent = await publish(saved.revision);
      assert.equal(sent.status, 200);
      assert.equal(sent.json.data.published.title, titles[index]);
      const stale = await callApi(baseUrl, path, coachToken, 'PUT', { ...create, baselinePublishedId: null });
      assert.equal(stale.status, 409);
      assert.equal(stale.json.error.code, 'STALE_WEEK_STATE');
      const fresh = await callApi(baseUrl, path, coachToken, 'PUT', { ...create, baselinePublishedId: sent.json.data.published.id });
      assert.equal(fresh.status, 200);
    }

    const [createA, createB] = await Promise.all([
      callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coachToken, 'PUT', {
        kind: 'NUTRITION',
        weekStart: emptyWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: { title: 'Bản A', notes: '', items: [{ day: 1, meal: 'LUNCH', foodId: foodRice, grams: 150 }] },
      }),
      callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coachToken, 'PUT', {
        kind: 'NUTRITION',
        weekStart: emptyWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: { title: 'Bản B', notes: '', items: [{ day: 1, meal: 'LUNCH', foodId: foodRice, grams: 200 }] },
      }),
    ]);
    const createStatuses = [createA.status, createB.status].sort();
    assert.deepEqual(createStatuses, [200, 409]);
    const winner = createA.status === 200 ? createA.json.data.draft : createB.json.data.draft;

    const emptyPublishRes = await callApi(baseUrl, `/coach/weekly-plan-drafts/${winner.id}/publish`, coachToken, 'POST', {});
    assert.equal(emptyPublishRes.status, 400);

    // Editing existing draft without expectedRevision is rejected with 400
    const missingRevEdit = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: emptyWeek,
      expectedDraftId: winner.id,
      payload: { title: 'Thiếu rev', notes: '', items: [{ day: 1, meal: 'LUNCH', foodId: foodRice, grams: 150 }] },
    });
    assert.equal(missingRevEdit.status, 400);

    // --- P1 #03: Concurrent saveWeeklyDraft & publishWeeklyDraft must NOT deadlock (40P01) ---
    const lockerClient = await database.connect();
    let lockerReleased = false;
    try {
      await lockerClient.query('BEGIN');
      await lockerClient.query(`SELECT id FROM users WHERE id = $1 FOR UPDATE`, [member]);

      const savePromise = saveWeeklyDraft({
        database,
        coachId: coach,
        memberId: member,
        kind: 'NUTRITION',
        weekStart: emptyWeek,
        expectedDraftId: winner.id,
        expectedRevision: winner.revision,
        payload: { title: 'Bản A (đã sửa trước)', notes: '', items: [{ day: 1, meal: 'LUNCH', foodId: foodRice, grams: 180 }] },
      });
      await new Promise((r) => setTimeout(r, 40));
      const publishPromise = publishWeeklyDraft({
        database,
        coachId: coach,
        draftId: winner.id,
        expectedRevision: winner.revision,
      });
      await new Promise((r) => setTimeout(r, 40));
      await lockerClient.query('COMMIT');
      lockerReleased = true;

      const [saveOut, pubOut] = await Promise.allSettled([savePromise, publishPromise]);
      assert.equal(saveOut.status, 'fulfilled');
      assert.equal(saveOut.value.draft.revision, winner.revision + 1);
      assert.equal(pubOut.status, 'rejected');
      assert.equal(pubOut.reason.code, 'REVISION_CONFLICT', `Expected REVISION_CONFLICT, got ${pubOut.reason.code} / ${pubOut.reason.message}`);
    } finally {
      if (!lockerReleased) await lockerClient.query('ROLLBACK').catch(() => {});
      lockerClient.release();
    }

    // --- P0 #01: Profile modified AFTER preview still blocks publish with 422 ---
    const manualNutri = await saveWeeklyDraft({
      database,
      coachId: coach,
      memberId: member,
      kind: 'NUTRITION',
      weekStart: safetyWeek,
      expectedDraftId: null,
      payload: {
        title: 'Menu bơ lạc manual',
        notes: 'Giàu năng lượng',
        items: [{ day: 1, meal: 'SNACK', foodId: foodButterNut, grams: 120 }],
      },
    });
    const safePreviewBefore = await previewWeeklyDraft({ database, coachId: coach, draftId: manualNutri.draft.id });
    assert.equal(safePreviewBefore.hasBlockingDanger, false);
    assert.equal(safePreviewBefore.canPublish, true);

    await database.query(`UPDATE member_profiles SET dietary_preferences = 'Dị ứng đậu phộng nặng' WHERE user_id = $1`, [member]);
    const manualNutriPublished = await publishWeeklyDraft({ database, coachId: coach, draftId: manualNutri.draft.id, expectedRevision: 1 });
    assert.equal(manualNutriPublished.draft.status, 'PUBLISHED');
    assert.ok(manualNutriPublished.draft.healthWarnings.some(w => w.severity === 'DANGER'));

    // Same post-preview profile check applies to AI-sourced drafts
    await database.query(`UPDATE member_profiles SET dietary_preferences = 'Ăn uống bình thường' WHERE user_id = $1`, [member]);
    const aiNutriWeek = '2027-01-25';
    const aiNutriDraft = await saveWeeklyDraft({
      database,
      coachId: coach,
      memberId: member,
      kind: 'NUTRITION',
      weekStart: aiNutriWeek,
      source: 'AI',
      expectedDraftId: null,
      payload: {
        title: 'AI Thực đơn hạt',
        notes: '',
        items: [{ day: 1, meal: 'SNACK', foodId: foodButterNut, grams: 60 }],
      },
    });
    assert.equal((await previewWeeklyDraft({ database, coachId: coach, draftId: aiNutriDraft.draft.id })).canPublish, true);
    await database.query(`UPDATE member_profiles SET dietary_preferences = 'Dị ứng đậu phộng nặng' WHERE user_id = $1`, [member]);
    const aiNutriDraftPublished = await publishWeeklyDraft({ database, coachId: coach, draftId: aiNutriDraft.draft.id, expectedRevision: 1 });
    assert.equal(aiNutriDraftPublished.draft.status, 'PUBLISHED');
    assert.ok(aiNutriDraftPublished.draft.healthWarnings.some(w => w.severity === 'DANGER'));

    // --- P1 #07: Empty session can be saved as draft, blocked at preview/publish; rest day alongside active day allowed ---
    const emptyTrain = await saveWeeklyDraft({
      database,
      coachId: coach,
      memberId: member,
      kind: 'TRAINING',
      weekStart: safetyWeek,
      expectedDraftId: null,
      payload: {
        title: 'Giáo án trống',
        days: [{ dayNumber: 1, title: 'Empty session', exercises: [], notes: '' }],
      },
    });
    const emptyPrev = await previewWeeklyDraft({ database, coachId: coach, draftId: emptyTrain.draft.id });
    assert.equal(emptyPrev.isEmpty, true);
    assert.equal(emptyPrev.canPublish, false);
    await assert.rejects(
      () => publishWeeklyDraft({ database, coachId: coach, draftId: emptyTrain.draft.id, expectedRevision: 1 }),
      (err) => err instanceof WeeklyPlanServiceError && err.status === 422 && err.code === 'EMPTY_PLAN',
    );

    // Rest day + active custom exercise day succeeds
    const restPlusCustom = await saveWeeklyDraft({
      database,
      coachId: coach,
      memberId: member,
      kind: 'TRAINING',
      weekStart: safetyWeek,
      expectedDraftId: emptyTrain.draft.id,
      expectedRevision: 1,
      payload: {
        title: 'Giáo án hợp lệ có ngày nghỉ',
        days: [
          {
            dayNumber: 1,
            title: 'Buổi tự nhập',
            notes: '[[MG_CUSTOM_EXERCISES]][{"o":1,"n":"Plank","s":3,"r":"45s"}]',
            exercises: [],
          },
          { dayNumber: 2, title: 'Ngày nghỉ phục hồi', exercises: [], notes: 'Nghỉ ngơi' },
        ],
      },
    });
    const pubRestPlusCustom = await publishWeeklyDraft({
      database,
      coachId: coach,
      draftId: restPlusCustom.draft.id,
      expectedRevision: 2,
    });
    assert.equal(pubRestPlusCustom.published.status, 'ACTIVE');

    // --- P1 #04 & P2 #09: AI edits Monday while keeping ALL Wednesday fields intact ---
    const weekWithWed = '2027-01-18';
    const wedDraft = await saveWeeklyDraft({
      database,
      coachId: coach,
      memberId: member,
      kind: 'TRAINING',
      weekStart: weekWithWed,
      expectedDraftId: null,
      payload: {
        title: 'Giáo án có Thứ 4 chi tiết',
        goal: 'Bền vững',
        days: [
          {
            dayNumber: 1,
            title: 'Thứ 2 cũ',
            notes: 'Ghi chú T2 cũ',
            exercises: [{ exerciseId: exBench, displayOrder: 1, sets: 3, reps: '10', restSeconds: 60 }],
            meals: [],
          },
          {
            dayNumber: 3,
            title: 'Thứ 4 Kéo Lưng',
            notes: 'Khóa bả vai ổn định',
            exercises: [
              {
                exerciseId: exRow,
                displayOrder: 1,
                sets: 4,
                reps: '12',
                durationSeconds: 50,
                restSeconds: 75,
                weightGuidance: '22kg',
                notes: 'Kéo chậm có kiểm soát',
              },
            ],
            meals: [
              { displayOrder: 1, mealType: 'SNACK', scheduledTime: '16:30', title: 'Sữa chua Hy Lạp', notes: 'Sau buổi tập' },
            ],
          },
        ],
      },
    });
    await publishWeeklyDraft({ database, coachId: coach, draftId: wedDraft.draft.id, expectedRevision: 1 });

    const aiTurn = await resolveCoachPlanTurn({
      database,
      authUser: { id: coach, role: 'COACH' },
      content: 'Chỉnh giáo án tập luyện thứ hai tuần này 45 phút',
      action: { type: 'START', memberId: member, weekStart: weekWithWed },
      aiPlanDrafter: async () => ({
        scope: 'GYM',
        answer: 'Đã điều chỉnh buổi Thứ 2 trong 45 phút.',
        plan: {
          title: 'Giáo án tuần cập nhật',
          goal: 'Bền vững',
          days: [
            {
              dayNumber: 1,
              title: 'Thứ 2 mới 45 phút',
              notes: 'Tối ưu 45 phút',
              exercises: [{ exerciseId: exBench, sets: 4, reps: '8', restSeconds: 90, notes: 'Tối ưu 45 phút' }],
            },
          ],
        },
      }),
      aiNutritionDrafter: async () => {
        throw new Error('should not call nutrition drafter');
      },
    });
    assert.equal(aiTurn.results.length, 1);
    const mergedDays = aiTurn.results[0].payload.days;
    assert.equal(mergedDays.length, 2);
    const wedDay = mergedDays.find((d) => d.dayNumber === 3);
    assert.equal(wedDay.title, 'Thứ 4 Kéo Lưng');
    assert.equal(wedDay.exercises[0].durationSeconds, 50);
    assert.equal(wedDay.exercises[0].weightGuidance, '22kg');
    assert.equal(wedDay.exercises[0].notes, 'Kéo chậm có kiểm soát');
    assert.equal(wedDay.meals.length, 1);
    assert.equal(wedDay.meals[0].title, 'Sữa chua Hy Lạp');

    // --- Round 3 Item A.1 & A.2: inline negation splitting & field isolation ---
    const andNegation = evaluateWeeklyPlanHealth({
      profile: { dietaryPreferences: 'Dị ứng đậu phộng và không dị ứng sữa' },
      kind: 'NUTRITION',
      payload: {
        title: 'Menu va negation',
        items: [
          { day: 1, meal: 'BREAKFAST', foodId: randomUUID(), foodName: 'Sữa tươi không đường', grams: 200, kcalPer100g: 60 },
          { day: 1, meal: 'SNACK', foodId: randomUUID(), foodName: 'Bơ lạc', grams: 30, kcalPer100g: 588 },
        ],
      },
    });
    assert.equal(andNegation.hasBlockingDanger, true);
    assert.equal(andNegation.warnings.some((w) => w.code === 'ALLERGEN_PEANUT'), true);
    assert.equal(andNegation.warnings.some((w) => w.code === 'ALLERGEN_DAIRY'), false);

    const fieldIsolated = evaluateWeeklyPlanHealth({
      profile: {
        dietaryPreferences: 'Dị ứng yến mạch',
        healthNotes: 'Nhịp tim ổn định',
      },
      kind: 'NUTRITION',
      payload: {
        title: 'Menu yến mạch',
        items: [
          { day: 1, meal: 'BREAKFAST', foodId: randomUUID(), foodName: 'Cháo yến mạch', grams: 120, kcalPer100g: 380 },
        ],
      },
    });
    assert.equal(fieldIsolated.hasBlockingDanger, true);
    assert.equal(
      fieldIsolated.warnings.some((w) => w.code === 'ALLERGEN_PROFILE_MATCH' && w.message.includes('yen mach')),
      true,
    );

    // --- Round 3 Item A.3: real catalog exercises.safety_notes + target_muscles enforced via DB & HTTP ---
    await database.query(
      `INSERT INTO exercises (id, name, target_muscles, instructions, safety_notes, difficulty, status, created_by)
       VALUES ($1, 'Động tác hạ trọng tâm A', ARRAY['Đùi trước', 'Khớp gối'], 'Hạ trọng tâm chậm và giữ lưng thẳng.', 'Tránh dùng khi chấn thương khớp gối hoặc đau gối nặng', 'BEGINNER', 'ACTIVE', $2)`,
      [kneeCatalogEx, coach],
    );
    await database.query(
      `UPDATE member_profiles SET injury_notes = 'Đau gối nặng', health_notes = 'Bình thường', dietary_preferences = 'Ăn uống bình thường' WHERE user_id = $1`,
      [member],
    );
    const catalogSafetyWeek = '2027-02-01';
    const catalogDraftRes = await callApi(baseUrl, `/coach/members/${member}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: catalogSafetyWeek,
      baselinePublishedId: null,
      expectedDraftId: null,
      payload: {
        title: 'Buổi phục hồi A',
        days: [
          {
            dayNumber: 1,
            title: 'Ngày 1',
            exercises: [{ exerciseId: kneeCatalogEx, displayOrder: 1, sets: 3, reps: '12' }],
          },
        ],
      },
    });
    assert.equal(catalogDraftRes.status, 200);
    assert.equal(catalogDraftRes.json.data.hasBlockingDanger, true);
    const catalogPublishRes = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${catalogDraftRes.json.data.draft.id}/publish`,
      coachToken,
      'POST',
      { expectedRevision: 1 },
    );
    assert.equal(catalogPublishRes.status, 200);
    assert.ok(catalogPublishRes.json.data.draft.healthWarnings.length > 0);
    await database.query(`UPDATE member_profiles SET injury_notes = NULL WHERE user_id = $1`, [member]);

    // --- Round 3 Item B: POST /draft/from-published works (no 500 ReferenceError) for both kinds & states ---
    const fromPubTrainNew = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/from-published`,
      coachToken,
      'POST',
      { kind: 'TRAINING', weekStart: safetyWeek },
    );
    assert.equal(fromPubTrainNew.status, 200, JSON.stringify(fromPubTrainNew.json));
    assert.equal(fromPubTrainNew.json.data.resumedExisting, false);

    const fromPubTrainResume = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/from-published`,
      coachToken,
      'POST',
      { kind: 'TRAINING', weekStart: safetyWeek },
    );
    assert.equal(fromPubTrainResume.status, 200);
    assert.equal(fromPubTrainResume.json.data.resumedExisting, true);
    assert.equal(fromPubTrainResume.json.data.draft.id, fromPubTrainNew.json.data.draft.id);

    const fromPubNutriNew = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/from-published`,
      coachToken,
      'POST',
      { kind: 'NUTRITION', weekStart: curWeek },
    );
    assert.equal(fromPubNutriNew.status, 200, JSON.stringify(fromPubNutriNew.json));
    assert.equal(fromPubNutriNew.json.data.resumedExisting, false);

    const fromPubNutriResume = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/from-published`,
      coachToken,
      'POST',
      { kind: 'NUTRITION', weekStart: curWeek },
    );
    assert.equal(fromPubNutriResume.status, 200);
    assert.equal(fromPubNutriResume.json.data.resumedExisting, true);

    // --- Round 3 Item C: replaceExisting & copy-previous strict concurrency checks (400 / 409) ---
    // emptyWeek (2027-01-11) has published previous week safetyWeek (2027-01-04) and no open TRAINING draft yet
    const copyInitial = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/copy-previous`,
      coachToken,
      'POST',
      { kind: 'TRAINING', weekStart: emptyWeek, baselinePublishedId: null, expectedDraftId: null, replaceExisting: false },
    );
    assert.equal(copyInitial.status, 200, JSON.stringify(copyInitial.json));
    const copiedDraftId = copyInitial.json.data.draft.id;

    const replaceMissingExpected = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft`,
      coachToken,
      'PUT',
      {
        kind: 'TRAINING',
        weekStart: emptyWeek,
        replaceExisting: true,
        payload: { title: 'Thiếu expectedDraftId với replaceExisting', days: [] },
      },
    );
    assert.equal(replaceMissingExpected.status, 400);

    const replaceNullStale = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft`,
      coachToken,
      'PUT',
      {
        kind: 'TRAINING',
        weekStart: emptyWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        replaceExisting: true,
        payload: { title: 'Chạm nháp đang mở', days: [] },
      },
    );
    assert.equal(replaceNullStale.status, 409);
    assert.equal(replaceNullStale.json.error.code, 'DRAFT_CONFLICT');

    const copyMissingExpected = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/copy-previous`,
      coachToken,
      'POST',
      { kind: 'TRAINING', weekStart: emptyWeek, replaceExisting: true },
    );
    assert.equal(copyMissingExpected.status, 400);

    const copyStaleNull = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/copy-previous`,
      coachToken,
      'POST',
      { kind: 'TRAINING', weekStart: emptyWeek, baselinePublishedId: null, expectedDraftId: null, replaceExisting: true },
    );
    assert.equal(copyStaleNull.status, 409);
    assert.equal(copyStaleNull.json.error.code, 'DRAFT_CONFLICT');

    const copyStaleRev = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/copy-previous`,
      coachToken,
      'POST',
      {
        kind: 'TRAINING',
        weekStart: emptyWeek,
        expectedDraftId: copiedDraftId,
        expectedRevision: 99,
        replaceExisting: true,
      },
    );
    assert.equal(copyStaleRev.status, 409);
    assert.equal(copyStaleRev.json.error.code, 'REVISION_CONFLICT');

    const copyValidReplace = await callApi(
      baseUrl,
      `/coach/members/${member}/weekly-plans/draft/copy-previous`,
      coachToken,
      'POST',
      {
        kind: 'TRAINING',
        weekStart: emptyWeek,
        expectedDraftId: copiedDraftId,
        expectedRevision: copyInitial.json.data.draft.revision,
        replaceExisting: true,
      },
    );
    assert.equal(copyValidReplace.status, 200, JSON.stringify(copyValidReplace.json));
    assert.equal(copyValidReplace.json.data.draft.source, 'COPY_PREVIOUS_WEEK');
    assert.notEqual(copyValidReplace.json.data.draft.id, copiedDraftId);
  },
);
