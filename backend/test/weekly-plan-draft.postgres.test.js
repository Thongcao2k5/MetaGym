import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

import {
  WeeklyPlanServiceError,
  copyPreviousWeekToDraft,
  getCoachWeeklyPlanBundle,
  saveWeeklyDraft,
} from '../src/modules/training/weekly-plan-draft.service.js';
import { evaluateWeeklyPlanHealth } from '../src/modules/training/weekly-plan-safety.js';

test(
  'A3: weekly draft service enforces concurrency locks, relationship ownership, copy previous week, and health checks',
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const [coach1, coach2, member, rel1, exSquat, exPushup, foodRice, foodPeanut] = Array.from({ length: 8 }, randomUUID);

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES
         ($1, $4, 'hash', 'COACH', 'Coach 1', 'ACTIVE'),
         ($2, $5, 'hash', 'COACH', 'Coach 2', 'ACTIVE'),
         ($3, $6, 'hash', 'MEMBER', 'Member A', 'ACTIVE')`,
      [coach1, coach2, member, `${coach1}@test.local`, `${coach2}@test.local`, `${member}@test.local`],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8), ($2, 8)`, [coach1, coach2]);
    await database.query(
      `INSERT INTO member_profiles (user_id, fitness_goal, injury_notes, dietary_preferences)
       VALUES ($1, 'Giảm mỡ an toàn', 'Chấn thương đầu gối nặng, tránh Squat', 'Dị ứng đậu phộng')`,
      [member],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at)
       VALUES ($1, $2, $3, 'ACTIVE', now())`,
      [rel1, member, coach1],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES
         ($1, 'Barbell Squat', 'Squat down', 'ACTIVE', $3),
         ($2, 'Push-up', 'Push up', 'ACTIVE', $3)`,
      [exSquat, exPushup, coach1],
    );
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES
         ($1, 'Cơm gạo lứt', 112, true),
         ($2, 'Bơ đậu phộng', 588, true)`,
      [foodRice, foodPeanut],
    );

    t.after(async () => {
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1))`, [member]);
      await database.query(`DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1)`, [member]);
      await database.query(`DELETE FROM training_plans WHERE member_id = $1`, [member]);
      await database.query(`DELETE FROM nutrition_foods WHERE id IN ($1, $2)`, [foodRice, foodPeanut]);
      await database.query(`DELETE FROM exercises WHERE id IN ($1, $2)`, [exSquat, exPushup]);
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [rel1]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [member]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id IN ($1, $2)`, [coach1, coach2]);
      await database.query(`DELETE FROM users WHERE id IN ($1, $2, $3)`, [coach1, coach2, member]);
      await database.end();
    });

    // 1. Concurrent create race on same empty week -> 1 succeeds, 1 gets 409
    const createPayload = (title) => ({
      title,
      goal: 'Ổn định',
      days: [
        {
          dayNumber: 1,
          title: 'Upper Body',
          exercises: [{ exerciseId: exPushup, displayOrder: 1, sets: 3, reps: '12', restSeconds: 60 }],
        },
      ],
    });
    const createResults = await Promise.allSettled([
      saveWeeklyDraft({
        database,
        coachId: coach1,
        memberId: member,
        kind: 'TRAINING',
        weekStart: '2026-12-14',
        payload: createPayload('Tạo đồng thời A'),
        expectedDraftId: null,
      }),
      saveWeeklyDraft({
        database,
        coachId: coach1,
        memberId: member,
        kind: 'TRAINING',
        weekStart: '2026-12-14',
        payload: createPayload('Tạo đồng thời B'),
        expectedDraftId: null,
      }),
    ]);
    const createdOk = createResults.filter((r) => r.status === 'fulfilled');
    const createdFail = createResults.filter((r) => r.status === 'rejected');
    assert.equal(createdOk.length, 1, JSON.stringify(createResults, (_, v) => (v instanceof Error ? { name: v.name, message: v.message, code: v.code, details: v.details } : v)));
    assert.equal(createdFail.length, 1);
    assert.equal(createdFail[0].reason.status, 409);

    const createdDraft = createdOk[0].value.draft;
    assert.equal(createdDraft.revision, 1);
    assert.equal(createdDraft.payload.days[0].scheduledDate, '2026-12-14');

    // 2. Concurrent edit race with same revision=1 -> 1 succeeds (rev 2), 1 gets 409
    const editResults = await Promise.allSettled([
      saveWeeklyDraft({
        database,
        coachId: coach1,
        memberId: member,
        kind: 'TRAINING',
        weekStart: '2026-12-14',
        payload: createPayload('Sửa lần 1A'),
        expectedDraftId: createdDraft.id,
        expectedRevision: 1,
      }),
      saveWeeklyDraft({
        database,
        coachId: coach1,
        memberId: member,
        kind: 'TRAINING',
        weekStart: '2026-12-14',
        payload: createPayload('Sửa lần 1B'),
        expectedDraftId: createdDraft.id,
        expectedRevision: 1,
      }),
    ]);
    const editOk = editResults.filter((r) => r.status === 'fulfilled');
    const editFail = editResults.filter((r) => r.status === 'rejected');
    assert.equal(editOk.length, 1);
    assert.equal(editFail.length, 1);
    assert.equal(editFail[0].reason.status, 409);
    assert.equal(editFail[0].reason.code, 'REVISION_CONFLICT');
    assert.equal(editOk[0].value.draft.revision, 2);

    // 3. Rejects other coach
    await assert.rejects(
      () =>
        saveWeeklyDraft({
          database,
          coachId: coach2,
          memberId: member,
          kind: 'TRAINING',
          weekStart: '2026-12-14',
          expectedDraftId: null,
          payload: createPayload('Hack'),
        }),
      (err) => err instanceof WeeklyPlanServiceError && err.status === 403,
    );

    // 4. Copy previous week fails cleanly when no previous published plan exists
    const bundle = await getCoachWeeklyPlanBundle({
      database,
      coachId: coach1,
      memberId: member,
      kind: 'TRAINING',
      weekStart: '2026-12-14',
    });
    assert.equal(bundle.canCopyPreviousWeek, false);
    assert.ok(bundle.copyDisabledReason.includes('Tuần trước chưa có'));

    await assert.rejects(
      () =>
        copyPreviousWeekToDraft({
          database,
          coachId: coach1,
          memberId: member,
          kind: 'TRAINING',
          weekStart: '2026-12-14',
          expectedDraftId: bundle.draft.id,
          expectedRevision: bundle.draft.revision,
        }),
      (err) => err instanceof WeeklyPlanServiceError && err.status === 404,
    );

    // Seed previous week published plan (2026-12-07) and copy to 2026-12-14
    const prevPlanId = randomUUID();
    const prevDayId = randomUUID();
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'Tuần trước mẫu', '2026-12-07', '2026-12-07', '2026-12-13', 1, 'ACTIVE', now())`,
      [prevPlanId, rel1, member, coach1],
    );
    await database.query(
      `INSERT INTO training_plan_days (id, plan_id, day_number, scheduled_date, title)
       VALUES ($1, $2, 3, '2026-12-09', 'Thứ 4 Core')`,
      [prevDayId, prevPlanId],
    );
    await database.query(
      `INSERT INTO training_plan_exercises (id, plan_day_id, exercise_id, exercise_name_snapshot, display_order, sets, reps)
       VALUES ($1, $2, $3, 'Push-up', 1, 4, '15')`,
      [randomUUID(), prevDayId, exPushup],
    );

    const copied = await copyPreviousWeekToDraft({
      database,
      coachId: coach1,
      memberId: member,
      kind: 'TRAINING',
      weekStart: '2026-12-14',
      expectedDraftId: bundle.draft.id,
      expectedRevision: bundle.draft.revision,
    });
    assert.equal(copied.draft.source, 'COPY_PREVIOUS_WEEK');
    assert.equal(copied.draft.payload.days[0].scheduledDate, '2026-12-16');

    // 5. Safety evaluator detects DANGER for knee injury + Barbell Squat, and peanut allergy + Bơ đậu phộng,
    //    while allowing negated note "Không dùng đậu phộng" with safe rice item
    const dangerTrain = evaluateWeeklyPlanHealth({
      profile: { injuryNotes: 'Chấn thương đầu gối nặng, tránh Squat' },
      kind: 'TRAINING',
      payload: {
        title: 'Leg Day',
        days: [{ dayNumber: 1, title: 'Legs', exercises: [{ exerciseName: 'Barbell Squat' }] }],
      },
    });
    assert.equal(dangerTrain.hasBlockingDanger, true);

    const safeNutri = evaluateWeeklyPlanHealth({
      profile: { dietaryPreferences: 'Dị ứng đậu phộng' },
      kind: 'NUTRITION',
      payload: {
        title: 'Menu an toàn',
        notes: 'Không dùng đậu phộng',
        items: [{ day: 1, meal: 'LUNCH', foodId: foodRice, foodName: 'Cơm gạo lứt', grams: 200, kcalPer100g: 112 }],
      },
    });
    assert.equal(safeNutri.hasBlockingDanger, false);

    const dangerNutri = evaluateWeeklyPlanHealth({
      profile: { dietaryPreferences: 'Dị ứng đậu phộng' },
      kind: 'NUTRITION',
      payload: {
        title: 'Menu nguy hiểm',
        items: [{ day: 1, meal: 'SNACK', foodId: foodPeanut, foodName: 'Bơ đậu phộng', grams: 30, kcalPer100g: 588 }],
      },
    });
    assert.equal(dangerNutri.hasBlockingDanger, true);

    // 6. Ended relationship blocks saving
    await database.query(
      `UPDATE coach_relationships SET status = 'ENDED', ended_at = now(), ended_by = $2, end_reason = 'Test end' WHERE id = $1`,
      [rel1, coach1],
    );
    await assert.rejects(
      () =>
        saveWeeklyDraft({
          database,
          coachId: coach1,
          memberId: member,
          kind: 'TRAINING',
          weekStart: '2026-12-21',
          expectedDraftId: null,
          payload: createPayload('Sau khi kết thúc'),
        }),
      (err) => err instanceof WeeklyPlanServiceError && err.status === 403,
    );
  },
);
