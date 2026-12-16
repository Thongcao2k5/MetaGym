import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

import {
  WeeklyPlanServiceError,
  saveWeeklyDraft,
} from '../src/modules/training/weekly-plan-draft.service.js';
import {
  previewWeeklyDraft,
  publishWeeklyDraft,
} from '../src/modules/training/weekly-plan-publish.service.js';

test(
  'B1: publishWeeklyDraft is atomic, idempotent on double tap/retry, isolates weeks/kinds, and blocks health dangers',
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const [coach, memberA, memberB, relA, relB, exSquat, exPushup, foodRice, foodPeanut] =
      Array.from({ length: 9 }, randomUUID);

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES
         ($1, $4, 'hash', 'COACH', 'Coach Pub', 'ACTIVE'),
         ($2, $5, 'hash', 'MEMBER', 'Member A', 'ACTIVE'),
         ($3, $6, 'hash', 'MEMBER', 'Member B', 'ACTIVE')`,
      [coach, memberA, memberB, `${coach}@test.local`, `${memberA}@test.local`, `${memberB}@test.local`],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)`, [coach]);
    await database.query(
      `INSERT INTO member_profiles (user_id, fitness_goal, injury_notes, dietary_preferences)
       VALUES ($1, 'Giảm mỡ', 'Chấn thương đầu gối nặng, tránh Squat', 'Dị ứng đậu phộng')`,
      [memberA],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at)
       VALUES ($1, $3, $5, 'ACTIVE', now()), ($2, $4, $5, 'ACTIVE', now())`,
      [relA, relB, memberA, memberB, coach],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Barbell Squat', 'Squat', 'ACTIVE', $3), ($2, 'Push-up', 'Push', 'ACTIVE', $3)`,
      [exSquat, exPushup, coach],
    );
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES ($1, 'Cơm gạo lứt', 112, true), ($2, 'Đậu phộng rang', 567, true)`,
      [foodRice, foodPeanut],
    );

    t.after(async () => {
      await database.query(`DELETE FROM coach_notifications WHERE user_id IN ($1, $2)`, [memberA, memberB]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id IN ($1, $2)`, [memberA, memberB]);
      await database.query(`DELETE FROM nutrition_guide_revisions WHERE member_id IN ($1, $2)`, [memberA, memberB]);
      await database.query(`DELETE FROM nutrition_guides WHERE member_id IN ($1, $2)`, [memberA, memberB]);
      await database.query(
        `DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id IN ($1, $2)))`,
        [memberA, memberB],
      );
      await database.query(
        `DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id IN ($1, $2))`,
        [memberA, memberB],
      );
      await database.query(`DELETE FROM training_plans WHERE member_id IN ($1, $2)`, [memberA, memberB]);
      await database.query(`DELETE FROM nutrition_foods WHERE id IN ($1, $2)`, [foodRice, foodPeanut]);
      await database.query(`DELETE FROM exercises WHERE id IN ($1, $2)`, [exSquat, exPushup]);
      await database.query(`DELETE FROM coach_relationships WHERE id IN ($1, $2)`, [relA, relB]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [memberA]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id = $1`, [coach]);
      await database.query(`DELETE FROM users WHERE id IN ($1, $2, $3)`, [coach, memberA, memberB]);
      await database.end();
    });

    // Seed baseline ACTIVE plans for Member A (week1, week2, nutrition week1) and Member B (week1)
    const [oldAWeek1, oldAWeek2, oldBWeek1, oldANutri1] = Array.from({ length: 4 }, randomUUID);
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
       VALUES
         ($1, $4, $6, $8, 'A W1 Old', '2026-12-14', '2026-12-14', '2026-12-20', 1, 'ACTIVE', now()),
         ($2, $4, $6, $8, 'A W2 Keep', '2026-12-21', '2026-12-21', '2026-12-27', 2, 'ACTIVE', now()),
         ($3, $5, $7, $8, 'B W1 Keep', '2026-12-14', '2026-12-14', '2026-12-20', 1, 'ACTIVE', now())`,
      [oldAWeek1, oldAWeek2, oldBWeek1, relA, relB, memberA, memberB, coach],
    );
    await database.query(
      `INSERT INTO nutrition_guides (id, relationship_id, member_id, coach_id, title, content, meal_items, week_start, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'A Nutri W1 Keep', 'Content', '[]'::jsonb, '2026-12-14', 1, 'ACTIVE', now())`,
      [oldANutri1, relA, memberA, coach],
    );

    // 1. Save draft for A week1 with knee danger -> preview keeps the warning and permits Coach confirmation
    const dangerSaved = await saveWeeklyDraft({
      database,
      coachId: coach,
      memberId: memberA,
      kind: 'TRAINING',
      weekStart: '2026-12-14',
      expectedDraftId: null,
      payload: {
        title: 'A W1 New Danger',
        days: [{ dayNumber: 1, title: 'Legs', exercises: [{ exerciseId: exSquat, displayOrder: 1, sets: 3, reps: '10' }] }],
      },
    });
    const dangerPreview = await previewWeeklyDraft({ database, coachId: coach, draftId: dangerSaved.draft.id });
    assert.equal(dangerPreview.hasBlockingDanger, true);
    assert.equal(dangerPreview.canPublish, true);

    assert.ok(dangerPreview.healthWarnings.some(w => w.severity === 'DANGER'));

    // Fix draft to safe exercise
    const safeSaved = await saveWeeklyDraft({
      database,
      coachId: coach,
      memberId: memberA,
      kind: 'TRAINING',
      weekStart: '2026-12-14',
      expectedDraftId: dangerSaved.draft.id,
      expectedRevision: 1,
      payload: {
        title: 'A W1 Safe 5 Sessions',
        days: [{ dayNumber: 1, title: 'Upper', exercises: [{ exerciseId: exPushup, displayOrder: 1, sets: 4, reps: '12' }] }],
      },
    });
    assert.equal(safeSaved.draft.revision, 2);

    // 2. Simulate mid-transaction failure -> full rollback, old A W1 still ACTIVE, draft still OPEN, 0 notifications
    await assert.rejects(
      () =>
        publishWeeklyDraft({
          database,
          coachId: coach,
          draftId: safeSaved.draft.id,
          expectedRevision: 2,
          idempotencyKey: 'req-fail-1',
          beforeCommitHook: async () => {
            throw new Error('SIMULATED_CRASH_BEFORE_COMMIT');
          },
        }),
      /SIMULATED_CRASH_BEFORE_COMMIT/,
    );

    const afterFailPlan = await database.query(`SELECT status FROM training_plans WHERE id = $1`, [oldAWeek1]);
    assert.equal(afterFailPlan.rows[0].status, 'ACTIVE');
    const afterFailDraft = await database.query(`SELECT status, revision FROM coach_weekly_plan_drafts WHERE id = $1`, [safeSaved.draft.id]);
    assert.equal(afterFailDraft.rows[0].status, 'OPEN');
    assert.equal(afterFailDraft.rows[0].revision, 2);
    const notifAfterFail = await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberA]);
    assert.equal(notifAfterFail.rows[0].cnt, 0);

    // 3. Double tap / retry with same idempotencyKey -> 1 new version, 1 notification, 0 open drafts
    const pubKey = 'pub-idem-key-1';
    const [r1, r2] = await Promise.allSettled([
      publishWeeklyDraft({ database, coachId: coach, draftId: safeSaved.draft.id, expectedRevision: 2, idempotencyKey: pubKey }),
      publishWeeklyDraft({ database, coachId: coach, draftId: safeSaved.draft.id, expectedRevision: 2, idempotencyKey: pubKey }),
    ]);
    assert.equal(r1.status, 'fulfilled');
    assert.equal(r2.status, 'fulfilled');
    const retryRes = await publishWeeklyDraft({
      database,
      coachId: coach,
      draftId: safeSaved.draft.id,
      expectedRevision: 2,
      idempotencyKey: pubKey,
    });
    assert.equal(retryRes.alreadyPublished, true);

    const openCount = await database.query(
      `SELECT COUNT(*)::int AS cnt FROM coach_weekly_plan_drafts WHERE member_id = $1 AND kind = 'TRAINING' AND week_start = '2026-12-14' AND status = 'OPEN'`,
      [memberA],
    );
    assert.equal(openCount.rows[0].cnt, 0);

    const notifAfterSuccess = await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberA]);
    assert.equal(notifAfterSuccess.rows[0].cnt, 1);

    // 4. Verify old A W1 archived, while A W2, A Nutri W1, and B W1 remain ACTIVE!
    const states = await database.query(
      `SELECT id, status FROM training_plans WHERE id IN ($1, $2, $3)`,
      [oldAWeek1, oldAWeek2, oldBWeek1],
    );
    const stateMap = new Map(states.rows.map((r) => [r.id, r.status]));
    assert.equal(stateMap.get(oldAWeek1), 'ARCHIVED');
    assert.equal(stateMap.get(oldAWeek2), 'ACTIVE');
    assert.equal(stateMap.get(oldBWeek1), 'ACTIVE');
    const nutriState = await database.query(`SELECT status FROM nutrition_guides WHERE id = $1`, [oldANutri1]);
    assert.equal(nutriState.rows[0].status, 'ACTIVE');

    // 5. Re-publishing already-published draft with DIFFERENT key fails with 409 ALREADY_PUBLISHED
    await assert.rejects(
      () => publishWeeklyDraft({ database, coachId: coach, draftId: safeSaved.draft.id, expectedRevision: 2, idempotencyKey: 'different-key' }),
      (err) => err instanceof WeeklyPlanServiceError && err.status === 409 && err.code === 'ALREADY_PUBLISHED',
    );
  },
);
