import {
  addDaysToIsoDate,
  getVietnamToday,
  getWeekEnd,
  resolveCurrentWeekStart,
} from '../../src/modules/training/weekly-plan-dates.js';

const SYNTHETIC_PASSWORD_HASH = '$2b$04$synthetic.phase1.fixture.hash.only';

export const PHASE1_SYNTHETIC_IDS = Object.freeze({
  users: Object.freeze({
    coachAlpha: '10000000-0000-4000-8000-000000000101',
    coachBeta: '10000000-0000-4000-8000-000000000102',
    memberRich: '10000000-0000-4000-8000-000000000201',
    memberEmpty: '10000000-0000-4000-8000-000000000202',
    memberPaused: '10000000-0000-4000-8000-000000000203',
  }),
  relationships: Object.freeze({
    richAlpha: '20000000-0000-4000-8000-000000000301',
    emptyBeta: '20000000-0000-4000-8000-000000000302',
    pausedAlpha: '20000000-0000-4000-8000-000000000303',
  }),
  catalog: Object.freeze({
    exerciseSquat: '30000000-0000-4000-8000-000000000401',
    exerciseRow: '30000000-0000-4000-8000-000000000402',
    foodChicken: '30000000-0000-4000-8000-000000000411',
    foodRice: '30000000-0000-4000-8000-000000000412',
  }),
  trainingPlans: Object.freeze({
    richLegacy: '40000000-0000-4000-8000-000000000501',
    richCurrentWeek: '40000000-0000-4000-8000-000000000502',
    richNextWeek: '40000000-0000-4000-8000-000000000503',
  }),
  trainingPlanDays: Object.freeze({
    richLegacyDay1: '41000000-0000-4000-8000-000000000511',
    richCurrentWeekDay1: '41000000-0000-4000-8000-000000000512',
    richNextWeekDay1: '41000000-0000-4000-8000-000000000513',
  }),
  trainingPlanExercises: Object.freeze({
    richLegacyEx1: '42000000-0000-4000-8000-000000000521',
    richCurrentWeekEx1: '42000000-0000-4000-8000-000000000522',
    richNextWeekEx1: '42000000-0000-4000-8000-000000000523',
  }),
  nutritionGuides: Object.freeze({
    richLegacy: '50000000-0000-4000-8000-000000000601',
    richCurrentWeek: '50000000-0000-4000-8000-000000000602',
    richNextWeek: '50000000-0000-4000-8000-000000000603',
  }),
  selfTrainingDays: Object.freeze({
    richCurrentWeek: '60000000-0000-4000-8000-000000000701',
    richNextWeek: '60000000-0000-4000-8000-000000000702',
  }),
  mealLogs: Object.freeze({
    richBreakfast: '70000000-0000-4000-8000-000000000801',
    richLunch: '70000000-0000-4000-8000-000000000802',
  }),
  weeklyDrafts: Object.freeze({
    richNextWeekTrainingOpen: '80000000-0000-4000-8000-000000000901',
  }),
});

/**
 * Builds a deterministic manifest of synthetic IDs, weekly bounds (Asia/Ho_Chi_Minh),
 * and entity counts grouped by week and type.
 */
export function buildPhase1Manifest({ now = new Date(), ids = PHASE1_SYNTHETIC_IDS } = {}) {
  const today = getVietnamToday(now);
  const currentWeekStart = resolveCurrentWeekStart(now);
  const currentWeekEnd = getWeekEnd(currentWeekStart);
  const nextWeekStart = addDaysToIsoDate(currentWeekStart, 7);
  const nextWeekEnd = getWeekEnd(nextWeekStart);
  const currentSelfDate = addDaysToIsoDate(currentWeekStart, 1);
  const nextSelfDate = addDaysToIsoDate(nextWeekStart, 2);

  return {
    ids,
    weeks: {
      timeZone: 'Asia/Ho_Chi_Minh',
      today,
      currentWeekStart,
      currentWeekEnd,
      nextWeekStart,
      nextWeekEnd,
    },
    coaches: {
      alpha: {
        id: ids.users.coachAlpha,
        email: 'coach.alpha@metagym.test',
        fullName: 'Coach Alpha (Synthetic)',
      },
      beta: {
        id: ids.users.coachBeta,
        email: 'coach.beta@metagym.test',
        fullName: 'Coach Beta (Synthetic)',
      },
    },
    members: {
      rich: {
        id: ids.users.memberRich,
        email: 'member.rich@metagym.test',
        fullName: 'Member Rich (Synthetic)',
        coachId: ids.users.coachAlpha,
        relationshipId: ids.relationships.richAlpha,
        relationshipStatus: 'ACTIVE',
        healthNotes: 'Tiểu đường type 2 nhẹ, tăng huyết áp kiểm soát',
        injuryNotes: 'Đau nhẹ khớp gối trái khi squat sâu',
        dietaryPreferences: 'Dị ứng hải sản (tôm, cua); hạn chế đường tinh luyện',
      },
      empty: {
        id: ids.users.memberEmpty,
        email: 'member.empty@metagym.test',
        fullName: 'Member Empty (Synthetic)',
        coachId: ids.users.coachBeta,
        relationshipId: ids.relationships.emptyBeta,
        relationshipStatus: 'ACTIVE',
      },
      paused: {
        id: ids.users.memberPaused,
        email: 'member.paused@metagym.test',
        fullName: 'Member Paused (Synthetic)',
        coachId: ids.users.coachAlpha,
        relationshipId: ids.relationships.pausedAlpha,
        relationshipStatus: 'PAUSED',
        pauseReason: 'MEMBERSHIP_EXPIRED',
      },
    },
    relationships: {
      richAlpha: {
        id: ids.relationships.richAlpha,
        memberId: ids.users.memberRich,
        coachId: ids.users.coachAlpha,
        status: 'ACTIVE',
      },
      emptyBeta: {
        id: ids.relationships.emptyBeta,
        memberId: ids.users.memberEmpty,
        coachId: ids.users.coachBeta,
        status: 'ACTIVE',
      },
      pausedAlpha: {
        id: ids.relationships.pausedAlpha,
        memberId: ids.users.memberPaused,
        coachId: ids.users.coachAlpha,
        status: 'PAUSED',
        pauseReason: 'MEMBERSHIP_EXPIRED',
      },
    },
    catalog: {
      exerciseSquatId: ids.catalog.exerciseSquat,
      exerciseRowId: ids.catalog.exerciseRow,
      foodChickenId: ids.catalog.foodChicken,
      foodRiceId: ids.catalog.foodRice,
    },
    trainingPlans: {
      richLegacy: {
        id: ids.trainingPlans.richLegacy,
        memberId: ids.users.memberRich,
        weekStart: null,
        version: 1,
        status: 'ACTIVE',
      },
      richCurrentWeek: {
        id: ids.trainingPlans.richCurrentWeek,
        memberId: ids.users.memberRich,
        weekStart: currentWeekStart,
        version: 2,
        status: 'ACTIVE',
      },
      richNextWeek: {
        id: ids.trainingPlans.richNextWeek,
        memberId: ids.users.memberRich,
        weekStart: nextWeekStart,
        version: 3,
        status: 'ACTIVE',
      },
    },
    nutritionGuides: {
      richLegacy: {
        id: ids.nutritionGuides.richLegacy,
        memberId: ids.users.memberRich,
        weekStart: null,
        version: 1,
        status: 'ACTIVE',
      },
      richCurrentWeek: {
        id: ids.nutritionGuides.richCurrentWeek,
        memberId: ids.users.memberRich,
        weekStart: currentWeekStart,
        version: 2,
        status: 'ACTIVE',
      },
      richNextWeek: {
        id: ids.nutritionGuides.richNextWeek,
        memberId: ids.users.memberRich,
        weekStart: nextWeekStart,
        version: 3,
        status: 'ACTIVE',
      },
    },
    selfTrainingDays: {
      richCurrentWeek: { id: ids.selfTrainingDays.richCurrentWeek, planDate: currentSelfDate },
      richNextWeek: { id: ids.selfTrainingDays.richNextWeek, planDate: nextSelfDate },
    },
    mealLogs: {
      richBreakfastId: ids.mealLogs.richBreakfast,
      richLunchId: ids.mealLogs.richLunch,
    },
    nutritionDays: {
      richToday: today,
    },
    weeklyDrafts: {
      richNextWeekTrainingOpen: {
        id: ids.weeklyDrafts.richNextWeekTrainingOpen,
        memberId: ids.users.memberRich,
        coachId: ids.users.coachAlpha,
        kind: 'TRAINING',
        weekStart: nextWeekStart,
        status: 'OPEN',
        source: 'AI',
      },
    },
    counts: {
      byType: {
        coaches: 2,
        members: 3,
        relationships: 3,
        activeRelationships: 2,
        pausedRelationships: 1,
        exercises: 2,
        nutritionFoods: 2,
        selfTrainingDays: 2,
        trainingPlans: 3,
        nutritionGuides: 3,
        nutritionDays: 1,
        mealLogs: 2,
        weeklyDrafts: 1,
      },
      byWeek: {
        legacy: {
          trainingPlans: 1,
          nutritionGuides: 1,
          selfTrainingDays: 0,
          nutritionDays: 0,
          mealLogs: 0,
          weeklyDrafts: 0,
        },
        currentWeek: {
          trainingPlans: 1,
          nutritionGuides: 1,
          selfTrainingDays: 1,
          nutritionDays: 1,
          mealLogs: 2,
          weeklyDrafts: 0,
        },
        nextWeek: {
          trainingPlans: 1,
          nutritionGuides: 1,
          selfTrainingDays: 1,
          nutritionDays: 0,
          mealLogs: 0,
          weeklyDrafts: 1,
        },
      },
      byMember: {
        rich: {
          trainingPlans: 3,
          nutritionGuides: 3,
          selfTrainingDays: 2,
          nutritionDays: 1,
          mealLogs: 2,
          weeklyDrafts: 1,
        },
        empty: {
          trainingPlans: 0,
          nutritionGuides: 0,
          selfTrainingDays: 0,
          nutritionDays: 0,
          mealLogs: 0,
          weeklyDrafts: 0,
        },
        paused: {
          trainingPlans: 0,
          nutritionGuides: 0,
          selfTrainingDays: 0,
          nutritionDays: 0,
          mealLogs: 0,
          weeklyDrafts: 0,
        },
      },
    },
  };
}

/**
 * Deletes all synthetic fixture rows (and any dependent AI/test rows owned by those users)
 * in foreign-key-safe order.
 */
export async function cleanupPhase1Fixtures(database, manifest = buildPhase1Manifest()) {
  const userIds = Object.values(manifest.ids.users);
  const planIds = Object.values(manifest.ids.trainingPlans);
  const exerciseIds = [manifest.catalog.exerciseSquatId, manifest.catalog.exerciseRowId];
  const foodIds = [manifest.catalog.foodChickenId, manifest.catalog.foodRiceId];

  const client = await database.connect();
  try {
    await client.query('BEGIN');
    await client.query(
      `DELETE FROM ai_messages
       WHERE role = 'ASSISTANT'
         AND conversation_id IN (SELECT id FROM ai_conversations WHERE user_id = ANY($1::uuid[]))`,
      [userIds],
    );
    await client.query(
      `DELETE FROM ai_messages
       WHERE conversation_id IN (SELECT id FROM ai_conversations WHERE user_id = ANY($1::uuid[]))`,
      [userIds],
    );
    await client.query('DELETE FROM ai_conversations WHERE user_id = ANY($1::uuid[])', [userIds]);
    await client.query(
      'DELETE FROM coach_weekly_publish_receipts WHERE coach_id = ANY($1::uuid[]) OR member_id = ANY($1::uuid[])',
      [userIds],
    );
    await client.query(
      'DELETE FROM coach_weekly_plan_drafts WHERE coach_id = ANY($1::uuid[]) OR member_id = ANY($1::uuid[])',
      [userIds],
    );
    await client.query(
      `DELETE FROM training_plan_exercises
       WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id = ANY($1::uuid[]))`,
      [planIds],
    );
    await client.query('DELETE FROM training_plan_days WHERE plan_id = ANY($1::uuid[])', [planIds]);
    await client.query('DELETE FROM training_plans WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM nutrition_guide_revisions WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM nutrition_guides WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM meal_logs WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM member_nutrition_days WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM member_self_training_days WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM training_sessions WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM workout_logs WHERE member_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])', [userIds]);
    await client.query(
      'DELETE FROM coach_relationships WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[])',
      [userIds],
    );
    await client.query('DELETE FROM exercises WHERE id = ANY($1::uuid[])', [exerciseIds]);
    await client.query('DELETE FROM nutrition_foods WHERE id = ANY($1::uuid[])', [foodIds]);
    await client.query('DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])', [userIds]);
    await client.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [userIds]);
    await client.query('COMMIT');
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

/**
 * Seeds isolated synthetic Phase 1 fixtures into the target test database and returns
 * a deterministic manifest of all IDs and counts.
 */
export async function seedPhase1Fixtures(database, { now = new Date(), cleanFirst = true } = {}) {
  const manifest = buildPhase1Manifest({ now });
  if (cleanFirst) {
    await cleanupPhase1Fixtures(database, manifest);
  }

  const { ids, weeks, coaches, members, relationships, catalog, trainingPlans, nutritionGuides, selfTrainingDays } =
    manifest;
  const breakfastAt = new Date(now.getTime() - 2 * 3600_000);
  const lunchAt = new Date(now.getTime() - 1 * 3600_000);

  const client = await database.connect();
  try {
    await client.query('BEGIN');

    // 1. Users (2 coaches + 3 synthetic members)
    const usersToInsert = [
      [coaches.alpha.id, coaches.alpha.email, 'COACH', coaches.alpha.fullName],
      [coaches.beta.id, coaches.beta.email, 'COACH', coaches.beta.fullName],
      [members.rich.id, members.rich.email, 'MEMBER', members.rich.fullName],
      [members.empty.id, members.empty.email, 'MEMBER', members.empty.fullName],
      [members.paused.id, members.paused.email, 'MEMBER', members.paused.fullName],
    ];
    for (const [id, email, role, fullName] of usersToInsert) {
      await client.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, $2, $3, $4, $5, 'ACTIVE')`,
        [id, email, SYNTHETIC_PASSWORD_HASH, role, fullName],
      );
    }

    // 2. Coach profiles
    await client.query(
      `INSERT INTO coach_profiles (user_id, biography, specialties, qualifications, experience_years, member_limit)
       VALUES
         ($1, 'Synthetic rehab & strength coach', ARRAY['Strength', 'Rehab'], 'Synthetic NASM-CPT', 6, 8),
         ($2, 'Synthetic conditioning coach', ARRAY['Fat Loss', 'Conditioning'], 'Synthetic ACE', 4, 8)`,
      [coaches.alpha.id, coaches.beta.id],
    );

    // 3. Member profiles (Rich has medical conditions, injuries, allergies; Empty & Paused are minimal)
    await client.query(
      `INSERT INTO member_profiles (
         user_id, date_of_birth, gender, height_cm, weight_kg, body_fat_percent,
         fitness_goal, experience_level, activity_level,
         health_notes, injury_notes, dietary_preferences
       )
       VALUES
         ($1, '1994-05-12', 'MALE', 172.00, 76.50, 22.00,
          'Giảm mỡ an toàn và tăng sức bền', 'INTERMEDIATE', 'MODERATE',
          $4, $5, $6),
         ($2, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
         ($3, NULL, NULL, NULL, NULL, NULL, 'Duy trì thể lực', 'BEGINNER', 'LOW', NULL, NULL, NULL)`,
      [
        members.rich.id,
        members.empty.id,
        members.paused.id,
        members.rich.healthNotes,
        members.rich.injuryNotes,
        members.rich.dietaryPreferences,
      ],
    );

    // 4. Coach-Member relationships (2 ACTIVE distinct pairs + 1 PAUSED)
    await client.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, paused_at, pause_reason)
       VALUES
         ($1, $2, $3, 'ACTIVE', NULL, NULL),
         ($4, $5, $6, 'ACTIVE', NULL, NULL),
         ($7, $8, $9, 'PAUSED', now(), 'MEMBERSHIP_EXPIRED')`,
      [
        relationships.richAlpha.id,
        members.rich.id,
        coaches.alpha.id,
        relationships.emptyBeta.id,
        members.empty.id,
        coaches.beta.id,
        relationships.pausedAlpha.id,
        members.paused.id,
        coaches.alpha.id,
      ],
    );

    // 5. Catalog exercises & nutrition foods
    await client.query(
      `INSERT INTO exercises (id, name, target_muscles, instructions, safety_notes, difficulty, status, created_by)
       VALUES
         ($1, 'Goblet Squat (Controlled)', ARRAY['Quads', 'Glutes'], 'Hạ hông có kiểm soát, giữ lưng thẳng', 'Không hạ quá sâu nếu đau khớp gối', 'BEGINNER', 'ACTIVE', $3),
         ($2, 'Chest-Supported Row', ARRAY['Back'], 'Kéo khuỷu tay sát thân, giữ vai ổn định', 'Tránh giật lưng dưới', 'BEGINNER', 'ACTIVE', $3)`,
      [catalog.exerciseSquatId, catalog.exerciseRowId, coaches.alpha.id],
    );

    await client.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES
         ($1, 'Ức gà áp chảo (Fixture)', 165.00, true),
         ($2, 'Gạo lứt nấu chín (Fixture)', 123.00, true)`,
      [catalog.foodChickenId, catalog.foodRiceId],
    );

    // 6. Member self-training schedule (current week + next week)
    await client.query(
      `INSERT INTO member_self_training_days (id, member_id, plan_date, title, start_time, notes, exercises)
       VALUES
         ($1, $3, $4::date, 'Tự tập Upper nhẹ', '18:00', 'Giữ nhịp tim vừa phải',
          '[{"name":"Chest-Supported Row","sets":3,"reps":"12"}]'::jsonb),
         ($2, $3, $5::date, 'Tự tập Cardio Zone 2', '07:00', 'Đạp xe nhẹ bảo vệ đầu gối',
          '[{"name":"Stationary Bike","sets":1,"durationSeconds":1800}]'::jsonb)`,
      [
        selfTrainingDays.richCurrentWeek.id,
        selfTrainingDays.richNextWeek.id,
        members.rich.id,
        selfTrainingDays.richCurrentWeek.planDate,
        selfTrainingDays.richNextWeek.planDate,
      ],
    );

    // 7. Coach training plans: legacy (NULL), currentWeek, nextWeek
    const planSpecs = [
      [
        trainingPlans.richLegacy.id,
        ids.trainingPlanDays.richLegacyDay1,
        ids.trainingPlanExercises.richLegacyEx1,
        'Giáo án nền tảng (Legacy)',
        null,
        null,
        null,
        1,
        '21 days',
        catalog.exerciseRowId,
        'Chest-Supported Row',
      ],
      [
        trainingPlans.richCurrentWeek.id,
        ids.trainingPlanDays.richCurrentWeekDay1,
        ids.trainingPlanExercises.richCurrentWeekEx1,
        'Giáo án tuần hiện tại (Alpha)',
        weeks.currentWeekStart,
        weeks.currentWeekStart,
        weeks.currentWeekEnd,
        2,
        '2 days',
        catalog.exerciseSquatId,
        'Goblet Squat (Controlled)',
      ],
      [
        trainingPlans.richNextWeek.id,
        ids.trainingPlanDays.richNextWeekDay1,
        ids.trainingPlanExercises.richNextWeekEx1,
        'Giáo án tuần kế tiếp (Alpha)',
        weeks.nextWeekStart,
        weeks.nextWeekStart,
        weeks.nextWeekEnd,
        3,
        '1 day',
        catalog.exerciseRowId,
        'Chest-Supported Row',
      ],
    ];

    for (const [
      planId,
      dayId,
      planExId,
      title,
      weekStart,
      startDate,
      endDate,
      version,
      ageInterval,
      exerciseId,
      exerciseName,
    ] of planSpecs) {
      await client.query(
        `INSERT INTO training_plans (
           id, relationship_id, member_id, coach_id, title, goal,
           start_date, end_date, week_start, version, status, published_at
         )
         VALUES ($1, $2, $3, $4, $5, 'Tăng sức bền an toàn', $6::date, $7::date, $8::date, $9, 'ACTIVE', now() - $10::interval)`,
        [
          planId,
          relationships.richAlpha.id,
          members.rich.id,
          coaches.alpha.id,
          title,
          startDate,
          endDate,
          weekStart,
          version,
          ageInterval,
        ],
      );
      await client.query(
        `INSERT INTO training_plan_days (id, plan_id, day_number, scheduled_date, title, notes)
         VALUES ($1, $2, 1, $3::date, 'Buổi 1', 'Kiểm soát biên độ khớp gối')`,
        [dayId, planId, startDate],
      );
      await client.query(
        `INSERT INTO training_plan_exercises (
           id, plan_day_id, exercise_id, exercise_name_snapshot,
           safety_notes_snapshot, display_order, sets, reps, rest_seconds
         )
         VALUES ($1, $2, $3, $4, 'Dừng nếu đau nhói khớp gối', 1, 3, '10-12', 90)`,
        [planExId, dayId, exerciseId, exerciseName],
      );
    }

    // 8. Coach nutrition guides: legacy (NULL), currentWeek, nextWeek
    const currentMealItems = [
      { day: 1, meal: 'BREAKFAST', foodId: catalog.foodRiceId, foodName: 'Gạo lứt nấu chín (Fixture)', grams: 150 },
      { day: 1, meal: 'LUNCH', foodId: catalog.foodChickenId, foodName: 'Ức gà áp chảo (Fixture)', grams: 200 },
    ];
    const guideSpecs = [
      [nutritionGuides.richLegacy.id, 'Thực đơn nền tảng (Legacy)', null, 1, '21 days', [currentMealItems[0]]],
      [nutritionGuides.richCurrentWeek.id, 'Thực đơn tuần hiện tại (Alpha)', weeks.currentWeekStart, 2, '2 days', currentMealItems],
      [nutritionGuides.richNextWeek.id, 'Thực đơn tuần kế tiếp (Alpha)', weeks.nextWeekStart, 3, '1 day', [currentMealItems[1]]],
    ];
    for (const [guideId, title, weekStart, version, ageInterval, mealItems] of guideSpecs) {
      await client.query(
        `INSERT INTO nutrition_guides (
           id, relationship_id, member_id, coach_id, title, content,
           week_start, version, status, published_at, meal_items
         )
         VALUES ($1, $2, $3, $4, $5, 'Không dùng hải sản; ưu tiên tinh bột chậm', $6::date, $7, 'ACTIVE', now() - $8::interval, $9::jsonb)`,
        [
          guideId,
          relationships.richAlpha.id,
          members.rich.id,
          coaches.alpha.id,
          title,
          weekStart,
          version,
          ageInterval,
          JSON.stringify(mealItems),
        ],
      );
    }

    // 9. Member nutrition day snapshot & meal logs
    await client.query(
      `INSERT INTO member_nutrition_days (member_id, log_date, plan_snapshot)
       VALUES ($1, $2::date, $3::jsonb)`,
      [
        members.rich.id,
        weeks.today,
        JSON.stringify({
          title: 'Thực đơn tuần hiện tại (Alpha)',
          weekStart: weeks.currentWeekStart,
          items: currentMealItems,
        }),
      ],
    );

    await client.query(
      `INSERT INTO meal_logs (
         id, member_id, eaten_at, meal_type, meal_name,
         estimated_calories, food_id, quantity, unit, kcal_per_100g, notes
       )
       VALUES
         ($1, $3, $4::timestamptz, 'BREAKFAST', 'Gạo lứt nấu chín (Fixture)', 185, $5, 150.00, 'g', 123.00, 'Ít đường'),
         ($2, $3, $6::timestamptz, 'LUNCH', 'Ức gà áp chảo (Fixture)', 330, $7, 200.00, 'g', 165.00, 'Không hải sản')`,
      [
        ids.mealLogs.richBreakfast,
        ids.mealLogs.richLunch,
        members.rich.id,
        breakfastAt.toISOString(),
        catalog.foodRiceId,
        lunchAt.toISOString(),
        catalog.foodChickenId,
      ],
    );

    // 10. Open weekly draft for next week (Coach Alpha -> Member Rich)
    await client.query(
      `INSERT INTO coach_weekly_plan_drafts (
         id, relationship_id, member_id, coach_id, kind, week_start,
         status, source, title, payload, summary
       )
       VALUES ($1, $2, $3, $4, 'TRAINING', $5::date, 'OPEN', 'AI', 'Bản nháp AI tuần tới', $6::jsonb, 'Nháp lịch tuần tới an toàn cho khớp gối')`,
      [
        ids.weeklyDrafts.richNextWeekTrainingOpen,
        relationships.richAlpha.id,
        members.rich.id,
        coaches.alpha.id,
        weeks.nextWeekStart,
        JSON.stringify({
          weekStart: weeks.nextWeekStart,
          title: 'Bản nháp AI tuần tới',
          goal: 'Tăng sức bền an toàn',
          days: [
            {
              dayNumber: 1,
              title: 'Buổi 1',
              notes: 'Không squat sâu',
              exercises: [{ exerciseId: catalog.exerciseRowId, sets: 3, reps: '12', restSeconds: 60 }],
            },
          ],
        }),
      ],
    );

    await client.query('COMMIT');
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }

  return manifest;
}

function maskHeaders(rawHeaders) {
  const masked = {};
  if (!rawHeaders) return masked;
  const entries = rawHeaders instanceof Headers ? rawHeaders.entries() : Object.entries(rawHeaders);
  for (const [key, value] of entries) {
    const lower = String(key).toLowerCase();
    masked[lower] = lower === 'x-goog-api-key' || lower === 'authorization' ? '[REDACTED]' : String(value);
  }
  return masked;
}

function sleepWithAbort(ms, signal) {
  if (signal?.aborted) {
    return Promise.reject(signal.reason ?? new DOMException('The operation was aborted.', 'AbortError'));
  }
  if (!ms || ms <= 0) return Promise.resolve();
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      signal?.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    function onAbort() {
      clearTimeout(timer);
      reject(signal.reason ?? new DOMException('The operation was aborted.', 'AbortError'));
    }
    signal?.addEventListener('abort', onAbort, { once: true });
  });
}

function normalizeScenario(spec) {
  if (typeof spec === 'string') return { mode: spec };
  return spec && typeof spec === 'object' ? spec : { mode: 'success' };
}

/**
 * Creates a reusable mock Gemini fetch implementation supporting controllable latency,
 * HTTP 429 (+ Retry-After), HTTP 503, network error, timeout, truncated output,
 * invalid JSON, and explicit [MOCK_AI] log tagging with masked credentials.
 */
export function createMockGeminiFetch({
  scenario = { mode: 'success' },
  scenarios = null,
  latencyMs = 0,
  onLog = null,
} = {}) {
  const requests = [];
  const logs = [];
  let queueIndex = 0;

  function recordLog(entry) {
    const formatted = `[MOCK_AI] call=#${entry.callIndex} mode=${entry.mode} status=${entry.status} latencyMs=${entry.latencyMs}`;
    const tagged = { ...entry, formatted };
    logs.push(tagged);
    if (typeof onLog === 'function') onLog(tagged);
  }

  async function mockFetch(url, options = {}) {
    const callIndex = requests.length + 1;
    let parsedBody = null;
    if (typeof options.body === 'string') {
      try {
        parsedBody = JSON.parse(options.body);
      } catch {
        parsedBody = options.body;
      }
    }
    requests.push({
      callIndex,
      url: String(url),
      method: options.method ?? 'GET',
      headers: maskHeaders(options.headers),
      body: parsedBody,
      timestamp: new Date().toISOString(),
    });

    let resolvedSpec;
    if (Array.isArray(scenarios) && scenarios.length > 0) {
      const item = scenarios[Math.min(queueIndex, scenarios.length - 1)];
      queueIndex += 1;
      resolvedSpec = typeof item === 'function' ? item({ callIndex, url, options, parsedBody }) : item;
    } else if (typeof scenario === 'function') {
      resolvedSpec = scenario({ callIndex, url, options, parsedBody });
    } else {
      resolvedSpec = scenario;
    }

    const spec = normalizeScenario(resolvedSpec);
    const effectiveLatency = Number.isFinite(spec.latencyMs) ? spec.latencyMs : latencyMs;
    await sleepWithAbort(effectiveLatency, options.signal);

    const mode = spec.mode ?? 'success';
    if (mode === 'network_error') {
      recordLog({ callIndex, mode, status: 'NETWORK_ERROR', latencyMs: effectiveLatency });
      throw new TypeError('fetch failed');
    }
    if (mode === 'timeout') {
      recordLog({ callIndex, mode, status: 'TIMEOUT_ERROR', latencyMs: effectiveLatency });
      throw new DOMException('The operation was aborted due to timeout', 'TimeoutError');
    }
    if (mode === 'rate_limit' || spec.status === 429) {
      const headers = { 'content-type': 'application/json' };
      if (spec.retryAfter !== undefined && spec.retryAfter !== null) {
        headers['retry-after'] = String(spec.retryAfter);
      }
      recordLog({ callIndex, mode: 'rate_limit', status: 429, latencyMs: effectiveLatency });
      return new Response(
        JSON.stringify(
          spec.body ?? { error: { code: 429, message: 'Quota exceeded [MOCK_AI]', status: 'RESOURCE_EXHAUSTED' } },
        ),
        { status: 429, headers },
      );
    }
    if (mode === 'service_unavailable' || spec.status === 503) {
      const headers = { 'content-type': 'application/json' };
      if (spec.retryAfter !== undefined && spec.retryAfter !== null) {
        headers['retry-after'] = String(spec.retryAfter);
      }
      recordLog({ callIndex, mode: 'service_unavailable', status: 503, latencyMs: effectiveLatency });
      return new Response(
        JSON.stringify(
          spec.body ?? { error: { code: 503, message: 'Service unavailable [MOCK_AI]', status: 'UNAVAILABLE' } },
        ),
        { status: 503, headers },
      );
    }
    if (mode === 'invalid_json' && spec.rawBody) {
      recordLog({ callIndex, mode: 'invalid_json_raw', status: spec.status ?? 200, latencyMs: effectiveLatency });
      return new Response(spec.rawText ?? '{"candidates":[broken', {
        status: spec.status ?? 200,
        headers: { 'content-type': 'application/json' },
      });
    }

    const answerPayload =
      mode === 'invalid_json'
        ? (spec.text ?? '{"scope":"GYM","answer":"broken-json')
        : mode === 'truncated'
          ? (spec.text ?? '{"scope":"GYM","answer":"Nội dung bị cắt giữa chừng')
          : (spec.text ??
            JSON.stringify(
              spec.scopedAnswer ?? {
                scope: 'GYM',
                answer: `[MOCK_AI] Tư vấn synthetic #${callIndex}`,
              },
            ));

    const finishReason = mode === 'truncated' ? 'MAX_TOKENS' : (spec.finishReason ?? 'STOP');
    const responsePayload = spec.body ?? {
      responseId: `mock-gemini-${callIndex}`,
      candidates: [
        {
          finishReason,
          content: {
            role: 'model',
            parts: [{ text: answerPayload }],
          },
        },
      ],
      usageMetadata: spec.usageMetadata ?? {
        promptTokenCount: 100,
        candidatesTokenCount: 25,
        thoughtsTokenCount: 5,
      },
    };

    recordLog({ callIndex, mode, status: spec.status ?? 200, latencyMs: effectiveLatency });
    return new Response(JSON.stringify(responsePayload), {
      status: spec.status ?? 200,
      headers: { 'content-type': 'application/json' },
    });
  }

  mockFetch.requests = requests;
  mockFetch.logs = logs;
  Object.defineProperty(mockFetch, 'callCount', {
    get() {
      return requests.length;
    },
  });
  mockFetch.reset = () => {
    requests.length = 0;
    logs.length = 0;
    queueIndex = 0;
  };

  return mockFetch;
}
