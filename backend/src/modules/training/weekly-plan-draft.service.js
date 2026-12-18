import { randomUUID } from 'node:crypto';
import { z } from 'zod';

import {
  WeeklyPlanDateError,
  assertMondayWeekStart,
  getAdjacentWeekStart,
  getWeekEnd,
  isFutureWeek,
  resolveCurrentWeekStart,
  shiftNutritionItemsToWeek,
  shiftTrainingDaysToWeek,
  validateAndNormalizeTrainingDaysInWeek,
} from './weekly-plan-dates.js';
import { evaluateWeeklyPlanHealth, extractCustomExerciseNames } from './weekly-plan-safety.js';

export function hasMeaningfulTrainingContent(days) {
  if (!Array.isArray(days) || days.length === 0) return false;
  return days.some(
    (day) =>
      (Array.isArray(day?.exercises) && day.exercises.length > 0) ||
      extractCustomExerciseNames(day?.notes).length > 0,
  );
}

const uuid = z.uuid();
const dateSchema = z.iso.date();

const trainingExerciseSchema = z
  .strictObject({
    id: uuid.optional(),
    exerciseId: uuid,
    exerciseName: z.string().trim().max(120).nullable().optional(),
    description: z.string().trim().max(2000).nullable().optional(),
    targetMuscles: z.array(z.string().trim().max(60)).max(20).optional(),
    instructions: z.string().trim().max(5000).nullable().optional(),
    safetyNotes: z.string().trim().max(5000).nullable().optional(),
    displayOrder: z.number().int().min(1).max(32767),
    sets: z.number().int().min(1).max(32767).nullable().optional(),
    reps: z.string().trim().min(1).max(50).nullable().optional(),
    durationSeconds: z.number().int().positive().nullable().optional(),
    restSeconds: z.number().int().min(0).nullable().optional(),
    weightGuidance: z.string().trim().max(100).nullable().optional(),
    notes: z.string().trim().max(2000).nullable().optional(),
  })
  .refine((v) => Boolean(v.reps) || Boolean(v.durationSeconds), 'Cần số lần lặp hoặc thời lượng');

const trainingMealSchema = z.strictObject({
  id: uuid.optional(),
  displayOrder: z.number().int().min(1).max(32767),
  mealType: z.enum(['BREAKFAST', 'LUNCH', 'DINNER', 'SNACK', 'OTHER']),
  scheduledTime: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/).nullable().optional(),
  title: z.string().trim().min(1).max(120),
  notes: z.string().trim().max(2000).nullable().optional(),
});

const trainingDaySchema = z.strictObject({
  id: uuid.optional(),
  dayNumber: z.number().int().min(1).max(28),
  scheduledDate: dateSchema.nullable().optional(),
  title: z.string().trim().min(1).max(120),
  notes: z.string().trim().max(4000).nullable().optional(),
  exercises: z.array(trainingExerciseSchema).max(50),
  meals: z.array(trainingMealSchema).max(12).optional(),
});

export const weeklyTrainingPayloadSchema = z.strictObject({
  title: z.string().trim().min(1).max(150),
  goal: z.string().trim().max(5000).nullable().optional(),
  aiReviewNotes: z.string().trim().max(12000).nullable().optional(),
  days: z.array(trainingDaySchema).max(28),
});

const nutritionItemSchema = z.strictObject({
  day: z.number().int().min(1).max(7),
  meal: z.enum(['BREAKFAST', 'LUNCH', 'DINNER', 'SNACK']),
  foodId: uuid,
  grams: z.number().int().min(1).max(10000),
  unit: z.enum(['g']).optional(),
  foodName: z.string().trim().max(150).optional(),
  kcalPer100g: z.number().min(0).max(1000).optional(),
  kcal: z.number().min(0).optional(),
});

export const weeklyNutritionPayloadSchema = z.strictObject({
  title: z.string().trim().min(1).max(150),
  notes: z.string().trim().max(4000).nullable().optional(),
  items: z.array(nutritionItemSchema).max(210),
});

export class WeeklyPlanServiceError extends Error {
  constructor(status, code, message, details = {}) {
    super(message);
    this.name = 'WeeklyPlanServiceError';
    this.status = status;
    this.code = code;
    this.details = details;
  }
}

export function assertWeeklyKind(kind) {
  if (kind !== 'TRAINING' && kind !== 'NUTRITION') {
    throw new WeeklyPlanServiceError(400, 'INVALID_KIND', 'Loại giáo án phải là TRAINING hoặc NUTRITION.');
  }
  return kind;
}

export async function loadMemberHealthProfile(client, memberId) {
  const result = await client.query(
    `SELECT u.id AS member_id, u.full_name, u.status AS user_status,
            mp.fitness_goal, mp.experience_level, mp.activity_level,
            mp.health_notes, mp.injury_notes, mp.dietary_preferences,
            mp.weight_kg::float8 AS weight_kg, mp.height_cm::float8 AS height_cm
       FROM users u
       LEFT JOIN member_profiles mp ON mp.user_id = u.id
      WHERE u.id = $1`,
    [memberId],
  );
  if (!result.rows.length) return null;
  const row = result.rows[0];
  return {
    memberId: row.member_id,
    fullName: row.full_name,
    userStatus: row.user_status,
    fitnessGoal: row.fitness_goal ?? null,
    experienceLevel: row.experience_level ?? null,
    activityLevel: row.activity_level ?? null,
    healthNotes: row.health_notes ?? null,
    injuryNotes: row.injury_notes ?? null,
    dietaryPreferences: row.dietary_preferences ?? null,
    weightKg: row.weight_kg ?? null,
    heightKg: row.height_cm ?? null,
    heightCm: row.height_cm ?? null,
  };
}

export function extractMealNotesFromContent(content) {
  if (!content) return '';
  const marker = '[NGUYÊN TẮC ĂN UỐNG]\n';
  if (!content.startsWith(marker)) return '';
  const body = content.slice(marker.length);
  const split = body.indexOf('\n[CHI TIẾT THỰC ĐƠN]');
  return (split >= 0 ? body.slice(0, split) : body).trim();
}

export function buildMealGuideContent(notes, items) {
  const mealLabels = {
    BREAKFAST: 'Bữa sáng',
    LUNCH: 'Bữa trưa',
    DINNER: 'Bữa tối',
    SNACK: 'Bữa phụ',
  };
  const dayLabels = ['Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'Chủ nhật'];
  const header = notes ? `[NGUYÊN TẮC ĂN UỐNG]\n${notes}\n` : '';
  const lines = (items ?? []).map((item) => {
    const dayLabel = dayLabels[(item.day ?? 1) - 1] ?? `Ngày ${item.day}`;
    const mealLabel = mealLabels[item.meal] ?? item.meal;
    const foodLabel = item.foodName ?? item.foodId;
    return `${dayLabel} · ${mealLabel}: ${foodLabel} (${item.grams}g)`;
  });
  return `${header}[CHI TIẾT THỰC ĐƠN]\n${lines.join('\n') || 'Chưa có món ăn.'}`.trim();
}

export async function loadPublishedTrainingPlanById(client, planId) {
  const found = await client.query(
    `SELECT id, relationship_id, member_id, coach_id, title, goal, ai_review_notes,
            to_char(week_start, 'YYYY-MM-DD') AS week_start,
            to_char(start_date, 'YYYY-MM-DD') AS start_date,
            to_char(end_date, 'YYYY-MM-DD') AS end_date,
            version, status, published_at, archived_at, created_at, updated_at
       FROM training_plans WHERE id = $1`,
    [planId],
  );
  if (!found.rows.length) return null;
  const row = found.rows[0];
  const dayRows = await client.query(
    `SELECT d.id AS day_id, d.day_number,
            to_char(d.scheduled_date, 'YYYY-MM-DD') AS scheduled_date,
            d.title AS day_title, d.notes AS day_notes,
            e.id AS item_id, e.exercise_id, e.exercise_name_snapshot,
            e.instructions_snapshot, e.safety_notes_snapshot, e.display_order,
            e.sets, e.reps, e.duration_seconds, e.rest_seconds,
            e.weight_guidance, e.notes AS item_notes
       FROM training_plan_days d
       LEFT JOIN training_plan_exercises e ON e.plan_day_id = d.id
      WHERE d.plan_id = $1
      ORDER BY d.day_number, e.display_order`,
    [planId],
  );
  const days = [];
  for (const r of dayRows.rows) {
    let cur = days.at(-1);
    if (cur?.id !== r.day_id) {
      cur = {
        id: r.day_id,
        dayNumber: r.day_number,
        scheduledDate: r.scheduled_date,
        title: r.day_title,
        notes: r.day_notes,
        exercises: [],
        meals: [],
      };
      days.push(cur);
    }
    if (r.item_id) {
      cur.exercises.push({
        id: r.item_id,
        exerciseId: r.exercise_id,
        exerciseName: r.exercise_name_snapshot,
        instructions: r.instructions_snapshot,
        safetyNotes: r.safety_notes_snapshot,
        displayOrder: r.display_order,
        sets: r.sets,
        reps: r.reps,
        durationSeconds: r.duration_seconds,
        restSeconds: r.rest_seconds,
        weightGuidance: r.weight_guidance,
        notes: r.item_notes,
      });
    }
  }
  if (days.length) {
    const meals = await client.query(
      `SELECT id, plan_day_id, display_order, meal_type,
              to_char(scheduled_time, 'HH24:MI') AS scheduled_time,
              title, notes
         FROM training_plan_day_meals
        WHERE plan_day_id = ANY($1::uuid[])
        ORDER BY plan_day_id, display_order`,
      [days.map((d) => d.id)],
    );
    const byDay = new Map(days.map((d) => [d.id, d]));
    for (const m of meals.rows) {
      byDay.get(m.plan_day_id)?.meals.push({
        id: m.id,
        displayOrder: m.display_order,
        mealType: m.meal_type,
        scheduledTime: m.scheduled_time,
        title: m.title,
        notes: m.notes,
      });
    }
  }
  return {
    id: row.id,
    kind: 'TRAINING',
    relationshipId: row.relationship_id,
    memberId: row.member_id,
    coachId: row.coach_id,
    weekStart: row.week_start,
    weekEnd: row.week_start ? getWeekEnd(row.week_start) : null,
    title: row.title,
    goal: row.goal,
    aiReviewNotes: row.ai_review_notes ?? null,
    startDate: row.start_date,
    endDate: row.end_date,
    version: row.version,
    status: row.status,
    publishedAt: row.published_at,
    archivedAt: row.archived_at,
    days,
  };
}

export async function loadPublishedNutritionGuideById(client, guideId) {
  const found = await client.query(
    `SELECT id, relationship_id, member_id, coach_id, title, content, meal_items,
            to_char(week_start, 'YYYY-MM-DD') AS week_start,
            version, status, published_at, archived_at, created_at, updated_at
       FROM nutrition_guides WHERE id = $1`,
    [guideId],
  );
  if (!found.rows.length) return null;
  const row = found.rows[0];
  const rawItems = Array.isArray(row.meal_items) ? row.meal_items : [];
  const foodIds = [...new Set(rawItems.map((i) => i.foodId).filter(Boolean))];
  const foodMap = new Map();
  if (foodIds.length) {
    const foods = await client.query(
      `SELECT id, name, kcal_per_100g::float8 AS "kcalPer100g" FROM nutrition_foods WHERE id = ANY($1::uuid[])`,
      [foodIds],
    );
    for (const f of foods.rows) foodMap.set(f.id, f);
  }
  const items = rawItems.map((item) => {
    const live = row.status === 'ACTIVE' ? foodMap.get(item.foodId) : null;
    const kcalPer100g = Number(live?.kcalPer100g ?? item.kcalPer100g ?? foodMap.get(item.foodId)?.kcalPer100g ?? 0);
    const grams = Number(item.grams ?? 0);
    return {
      day: item.day,
      meal: item.meal,
      foodId: item.foodId,
      foodName: live?.name ?? item.foodName ?? foodMap.get(item.foodId)?.name ?? '',
      grams,
      unit: 'g',
      kcalPer100g,
      kcal: Math.round(((kcalPer100g * grams) / 100) * 10) / 10,
    };
  });
  return {
    id: row.id,
    kind: 'NUTRITION',
    relationshipId: row.relationship_id,
    memberId: row.member_id,
    coachId: row.coach_id,
    weekStart: row.week_start,
    weekEnd: row.week_start ? getWeekEnd(row.week_start) : null,
    title: row.title,
    notes: extractMealNotesFromContent(row.content),
    content: row.content,
    version: row.version,
    status: row.status,
    publishedAt: row.published_at,
    archivedAt: row.archived_at,
    items,
  };
}

export function formatWeeklyDraftRow(row) {
  if (!row) return null;
  const weekStart =
    row.week_start_str ??
    (typeof row.week_start === 'string'
      ? row.week_start.slice(0, 10)
      : row.week_start instanceof Date
        ? `${row.week_start.getFullYear()}-${String(row.week_start.getMonth() + 1).padStart(2, '0')}-${String(row.week_start.getDate()).padStart(2, '0')}`
        : null);
  return {
    id: row.id,
    relationshipId: row.relationship_id,
    memberId: row.member_id,
    coachId: row.coach_id,
    kind: row.kind,
    weekStart,
    weekEnd: weekStart ? getWeekEnd(weekStart) : null,
    status: row.status,
    source: row.source,
    title: row.title,
    payload: row.payload,
    summary: row.summary ?? null,
    sources: Array.isArray(row.sources) ? row.sources : [],
    healthWarnings: Array.isArray(row.health_warnings) ? row.health_warnings : [],
    revision: row.revision,
    conversationId: row.conversation_id ?? null,
    publishedPlanId: row.published_plan_id ?? null,
    publishedAt: row.published_at ?? null,
    supersededByDraftId: row.superseded_by_draft_id ?? null,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

export async function validateAndNormalizeWeeklyPayload(
  client,
  { kind, weekStart, payload, preserveFoodPairs = new Set(), requireNonEmpty = false },
) {
  assertWeeklyKind(kind);
  const monday = assertMondayWeekStart(weekStart);

  if (kind === 'TRAINING') {
    let parsed;
    try {
      parsed = weeklyTrainingPayloadSchema.parse(payload);
    } catch (error) {
      throw new WeeklyPlanServiceError(422, 'VALIDATION_ERROR', 'Dữ liệu giáo án tập luyện không hợp lệ.', {
        issues: error.issues ?? [],
      });
    }
    if (requireNonEmpty && !hasMeaningfulTrainingContent(parsed.days)) {
      throw new WeeklyPlanServiceError(
        422,
        'EMPTY_PLAN',
        'Giáo án tập luyện phải có ít nhất một bài tập hoặc bài tự nhập trước khi gửi.',
      );
    }

    let normalizedDays;
    try {
      normalizedDays = validateAndNormalizeTrainingDaysInWeek(parsed.days, monday);
    } catch (error) {
      if (error instanceof WeeklyPlanDateError) {
        throw new WeeklyPlanServiceError(error.status, error.code, error.message, error.details);
      }
      throw error;
    }

    const exerciseIds = [
      ...new Set(
        normalizedDays.flatMap((d) => (d.exercises ?? []).map((e) => e.exerciseId)).filter(Boolean),
      ),
    ];
    const exerciseMap = new Map();
    if (exerciseIds.length) {
      const catalogRes = await client.query(
        `SELECT id, name, description, target_muscles, instructions, safety_notes, status
           FROM exercises
          WHERE id = ANY($1::uuid[])`,
        [exerciseIds],
      );
      for (const row of catalogRes.rows) {
        exerciseMap.set(row.id, row);
      }
    }

    for (const day of normalizedDays) {
      day.exercises = (day.exercises ?? []).map((ex) => {
        const found = exerciseMap.get(ex.exerciseId);
        if (!found || found.status !== 'ACTIVE') {
          throw new WeeklyPlanServiceError(422, 'INVALID_EXERCISE', 'Bài tập không tồn tại hoặc đang ẩn.', {
            exerciseId: ex.exerciseId,
          });
        }
        return {
          exerciseId: ex.exerciseId,
          exerciseName: found.name,
          description: found.description ?? null,
          targetMuscles: Array.isArray(found.target_muscles) ? found.target_muscles : [],
          instructions: found.instructions,
          safetyNotes: found.safety_notes ?? null,
          displayOrder: ex.displayOrder,
          sets: ex.sets ?? null,
          reps: ex.reps ?? null,
          durationSeconds: ex.durationSeconds ?? null,
          restSeconds: ex.restSeconds ?? null,
          weightGuidance: ex.weightGuidance ?? null,
          notes: ex.notes ?? null,
        };
      });
      day.meals = day.meals ?? [];
    }

    return {
      title: parsed.title,
      goal: parsed.goal ?? null,
      aiReviewNotes: parsed.aiReviewNotes ?? null,
      days: normalizedDays,
    };
  }

  // NUTRITION
  let parsed;
  try {
    parsed = weeklyNutritionPayloadSchema.parse(payload);
  } catch (error) {
    throw new WeeklyPlanServiceError(422, 'VALIDATION_ERROR', 'Dữ liệu thực đơn dinh dưỡng không hợp lệ.', {
      issues: error.issues ?? [],
    });
  }
  if (requireNonEmpty && parsed.items.length === 0) {
    throw new WeeklyPlanServiceError(422, 'EMPTY_PLAN', 'Thực đơn dinh dưỡng phải có ít nhất một món.');
  }

  const foodIds = [...new Set(parsed.items.map((i) => i.foodId))];
  const foodMap = new Map();
  if (foodIds.length) {
    const foodsRes = await client.query(
      `SELECT id, name, kcal_per_100g::float8 AS "kcalPer100g", active FROM nutrition_foods WHERE id = ANY($1::uuid[])`,
      [foodIds],
    );
    for (const row of foodsRes.rows) foodMap.set(row.id, row);
  }

  const normalizedItems = parsed.items.map((item) => {
    const found = foodMap.get(item.foodId);
    const pairKey = `${item.day}:${item.meal}:${item.foodId}`;
    if (!found || (!found.active && !preserveFoodPairs.has(pairKey))) {
      throw new WeeklyPlanServiceError(422, 'INVALID_FOOD', 'Thực phẩm không tồn tại hoặc đã ngừng sử dụng.', {
        foodId: item.foodId,
      });
    }
    const kcalPer100g = Number(found.kcalPer100g);
    const kcal = Math.round(((kcalPer100g * item.grams) / 100) * 10) / 10;
    return {
      day: item.day,
      meal: item.meal,
      foodId: item.foodId,
      foodName: found.name,
      grams: item.grams,
      unit: 'g',
      kcalPer100g,
      kcal,
    };
  });

  return {
    title: parsed.title,
    notes: parsed.notes ?? '',
    items: normalizedItems,
  };
}

export function collectFoodPairsFromPayload(payload) {
  const pairs = new Set();
  const items = Array.isArray(payload?.items) ? payload.items : [];
  for (const item of items) {
    pairs.add(`${item.day}:${item.meal}:${item.foodId}`);
  }
  return pairs;
}

export async function resolveRelationshipForCoach(client, { coachId, memberId, allowPaused = false, lock = false }) {
  const statuses = allowPaused ? ['ACTIVE', 'PAUSED'] : ['ACTIVE'];
  const relRes = await client.query(
    `SELECT id, member_id, coach_id, status
       FROM coach_relationships
      WHERE coach_id = $1 AND member_id = $2 AND status = ANY($3::varchar[])
      ${lock ? 'FOR UPDATE' : ''}`,
    [coachId, memberId, statuses],
  );
  return relRes.rows[0] ?? null;
}

export async function loadPublishedForWeek(client, { memberId, kind, weekStart }) {
  if (kind === 'TRAINING') {
    const res = await client.query(
      `SELECT id FROM training_plans WHERE member_id = $1 AND week_start = $2 AND status = 'ACTIVE' LIMIT 1`,
      [memberId, weekStart],
    );
    return res.rows.length ? loadPublishedTrainingPlanById(client, res.rows[0].id) : null;
  }
  const res = await client.query(
    `SELECT id FROM nutrition_guides WHERE member_id = $1 AND week_start = $2 AND status = 'ACTIVE' LIMIT 1`,
    [memberId, weekStart],
  );
  return res.rows.length ? loadPublishedNutritionGuideById(client, res.rows[0].id) : null;
}

async function loadCopySourceForWeek(client, { memberId, kind, previousWeekStart }) {
  if (kind === 'TRAINING') {
    const res = await client.query(
      `SELECT id FROM training_plans
        WHERE member_id = $1 AND week_start = $2 AND status IN ('ACTIVE', 'ARCHIVED')
        ORDER BY (status = 'ACTIVE') DESC, version DESC LIMIT 1`,
      [memberId, previousWeekStart],
    );
    return res.rows.length ? loadPublishedTrainingPlanById(client, res.rows[0].id) : null;
  }
  const res = await client.query(
    `SELECT id FROM nutrition_guides
      WHERE member_id = $1 AND week_start = $2 AND status IN ('ACTIVE', 'ARCHIVED')
      ORDER BY (status = 'ACTIVE') DESC, version DESC LIMIT 1`,
    [memberId, previousWeekStart],
  );
  return res.rows.length ? loadPublishedNutritionGuideById(client, res.rows[0].id) : null;
}

export async function getCoachWeeklyPlanBundle({ database, coachId, memberId, kind, weekStart }) {
  assertWeeklyKind(kind);
  const monday = weekStart ? assertMondayWeekStart(weekStart) : resolveCurrentWeekStart();
  const relationship = await resolveRelationshipForCoach(database, { coachId, memberId, allowPaused: true });
  if (!relationship) {
    throw new WeeklyPlanServiceError(404, 'RELATIONSHIP_NOT_FOUND', 'Học viên không thuộc quyền huấn luyện hiện tại.');
  }

  const profile = await loadMemberHealthProfile(database, memberId);
  const published = await loadPublishedForWeek(database, { memberId, kind, weekStart: monday });

  const draftRes = await database.query(
    `SELECT *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str
       FROM coach_weekly_plan_drafts
      WHERE member_id = $1 AND coach_id = $2 AND relationship_id = $3 AND kind = $4 AND week_start = $5 AND status = 'OPEN'
      LIMIT 1`,
    [memberId, coachId, relationship.id, kind, monday],
  );
  const draft = formatWeeklyDraftRow(draftRes.rows[0] ?? null);

  const previousWeekStart = getAdjacentWeekStart(monday, -1);
  const previousSource = await loadCopySourceForWeek(database, { memberId, kind, previousWeekStart });

  const historyTable = kind === 'TRAINING' ? 'training_plans' : 'nutrition_guides';
  const historyRes = await database.query(
    `SELECT id, title, version, status,
            to_char(week_start, 'YYYY-MM-DD') AS week_start,
            published_at, archived_at
       FROM ${historyTable}
      WHERE member_id = $1 AND week_start = $2 AND status IN ('ACTIVE', 'ARCHIVED')
      ORDER BY version DESC
      LIMIT 50`,
    [memberId, monday],
  );
  const legacyRes = await database.query(
    `SELECT COUNT(*)::int AS cnt FROM ${historyTable} WHERE member_id = $1 AND week_start IS NULL AND status IN ('ACTIVE', 'ARCHIVED')`,
    [memberId],
  );

  const checkPayload = draft?.payload ?? published ?? null;
  const safety = checkPayload
    ? evaluateWeeklyPlanHealth({ profile: profile ?? {}, kind, payload: checkPayload })
    : { warnings: [], hasBlockingDanger: false };

  return {
    member: profile,
    relationshipId: relationship.id,
    relationshipStatus: relationship.status,
    kind,
    weekStart: monday,
    weekEnd: getWeekEnd(monday),
    currentWeekStart: resolveCurrentWeekStart(),
    isCurrentWeek: monday === resolveCurrentWeekStart(),
    isFutureWeek: isFutureWeek(monday),
    published,
    draft,
    history: historyRes.rows.map((r) => ({
      id: r.id,
      title: r.title,
      version: r.version,
      status: r.status,
      weekStart: r.week_start,
      publishedAt: r.published_at,
      archivedAt: r.archived_at,
    })),
    canCopyPreviousWeek: Boolean(previousSource) && relationship.status === 'ACTIVE',
    previousWeekStart,
    copyDisabledReason: !previousSource
      ? 'Tuần trước chưa có giáo án đã gửi để sao chép.'
      : relationship.status !== 'ACTIVE'
        ? 'Quan hệ huấn luyện đang tạm dừng.'
        : null,
    legacyUnmappedCount: legacyRes.rows[0]?.cnt ?? 0,
    healthWarnings: safety.warnings,
    hasBlockingDanger: safety.hasBlockingDanger,
  };
}

export async function saveWeeklyDraft({
  database,
  client: existingClient = null,
  coachId,
  memberId,
  kind,
  weekStart,
  payload,
  source = 'MANUAL',
  expectedDraftId,
  expectedRevision,
  baselinePublishedId,
  replaceExisting = false,
  conversationId = null,
  summary = null,
  sources = [],
}) {
  assertWeeklyKind(kind);
  const monday = assertMondayWeekStart(weekStart);

  if (expectedDraftId === undefined) {
    throw new WeeklyPlanServiceError(
      400,
      'VALIDATION_ERROR',
      'Thiếu expectedDraftId (null khi tạo mới hoặc ID bản nháp khi chỉnh sửa).',
    );
  }
  if (expectedDraftId !== null && (expectedRevision === undefined || expectedRevision === null)) {
    throw new WeeklyPlanServiceError(
      400,
      'VALIDATION_ERROR',
      'Thiếu expectedRevision khi cập nhật bản nháp hiện có.',
    );
  }

  const ownsClient = !existingClient;
  const client = existingClient ?? (await database.connect());
  const savepointName = `sp_weekly_draft_${randomUUID().replaceAll('-', '')}`;
  try {
    if (ownsClient) {
      await client.query('BEGIN');
    } else {
      await client.query(`SAVEPOINT ${savepointName}`);
    }

    // Serialize all mutations for this member across manual & AI flows
    const userLock = await client.query(`SELECT id FROM users WHERE id = $1 FOR UPDATE`, [memberId]);
    if (!userLock.rows.length) {
      throw new WeeklyPlanServiceError(404, 'MEMBER_NOT_FOUND', 'Không tìm thấy học viên.');
    }

    const relationship = await resolveRelationshipForCoach(client, { coachId, memberId, allowPaused: false, lock: true });
    if (!relationship) {
      throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_INACTIVE', 'Chỉ Coach đang phụ trách hợp đồng ACTIVE mới được chỉnh sửa.');
    }

    const published = await loadPublishedForWeek(client, { memberId, kind, weekStart: monday });

    // Lock any existing OPEN draft for this business key (member_id, kind, week_start)
    const openDraftRes = await client.query(
      `SELECT *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str
         FROM coach_weekly_plan_drafts
        WHERE member_id = $1 AND kind = $2 AND week_start = $3 AND status = 'OPEN'
        FOR UPDATE`,
      [memberId, kind, monday],
    );
    const currentDraft = openDraftRes.rows[0] ?? null;

    if (currentDraft && currentDraft.relationship_id !== relationship.id) {
      throw new WeeklyPlanServiceError(409, 'DRAFT_OWNED_BY_OTHER_RELATIONSHIP', 'Bản nháp thuộc hợp đồng huấn luyện khác.');
    }

    if (baselinePublishedId !== undefined && (published?.id ?? null) !== (baselinePublishedId ?? null)) {
      throw new WeeklyPlanServiceError(
        409,
        'STALE_WEEK_STATE',
        'Giáo án tuần này vừa được gửi hoặc thay đổi. Vui lòng tải lại trước khi lưu.',
        { currentPublishedId: published?.id ?? null },
      );
    }

    if (expectedDraftId !== undefined) {
      if (expectedDraftId === null && currentDraft) {
        throw new WeeklyPlanServiceError(
          409,
          'DRAFT_CONFLICT',
          'Tuần này đã có bản nháp mới. Vui lòng tải lại để tiếp tục.',
          { currentDraftId: currentDraft.id, currentRevision: currentDraft.revision },
        );
      }
      if (expectedDraftId !== null && (!currentDraft || currentDraft.id !== expectedDraftId)) {
        throw new WeeklyPlanServiceError(
          409,
          'DRAFT_SUPERSEDED',
          'Bản nháp này đã bị thay thế hoặc đã được gửi.',
          { currentDraftId: currentDraft?.id ?? null, currentRevision: currentDraft?.revision ?? null },
        );
      }
    }

    if (expectedRevision !== undefined && expectedRevision !== null) {
      if (!currentDraft || currentDraft.revision !== expectedRevision) {
        throw new WeeklyPlanServiceError(
          409,
          'REVISION_CONFLICT',
          'Bản nháp đã có thay đổi mới hơn. Vui lòng tải lại trước khi lưu.',
          { currentDraftId: currentDraft?.id ?? null, currentRevision: currentDraft?.revision ?? null },
        );
      }
    }

    const preserveFoodPairs = new Set([
      ...collectFoodPairsFromPayload(currentDraft?.payload),
      ...collectFoodPairsFromPayload(published),
    ]);

    const normalizedPayload = await validateAndNormalizeWeeklyPayload(client, {
      kind,
      weekStart: monday,
      payload,
      preserveFoodPairs,
      requireNonEmpty: false,
    });

    const profile = await loadMemberHealthProfile(client, memberId);
    const safety = evaluateWeeklyPlanHealth({ profile: profile ?? {}, kind, payload: normalizedPayload });

    const safeSources = Array.isArray(sources) ? sources : [];
    let savedRow;

    if (currentDraft && replaceExisting) {
      // Must close old OPEN row before inserting new OPEN row due to uq_coach_weekly_draft_open_key
      await client.query(`UPDATE coach_weekly_plan_drafts SET status = 'SUPERSEDED' WHERE id = $1`, [currentDraft.id]);
      const newId = randomUUID();
      const inserted = await client.query(
        `INSERT INTO coach_weekly_plan_drafts (
           id, relationship_id, member_id, coach_id, kind, week_start,
           status, source, title, payload, summary, sources, health_warnings,
           revision, conversation_id
         )
         VALUES ($1, $2, $3, $4, $5, $6, 'OPEN', $7, $8, $9::jsonb, $10, $11::jsonb, $12::jsonb, 1, $13)
         RETURNING *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str`,
        [
          newId,
          relationship.id,
          memberId,
          coachId,
          kind,
          monday,
          source,
          normalizedPayload.title,
          JSON.stringify(normalizedPayload),
          summary,
          JSON.stringify(safeSources),
          JSON.stringify(safety.warnings),
          conversationId,
        ],
      );
      await client.query(`UPDATE coach_weekly_plan_drafts SET superseded_by_draft_id = $2 WHERE id = $1`, [
        currentDraft.id,
        newId,
      ]);
      savedRow = inserted.rows[0];
    } else if (currentDraft) {
      const updated = await client.query(
        `UPDATE coach_weekly_plan_drafts
            SET source = CASE WHEN $2 = 'AI' THEN 'AI' ELSE source END,
                title = $3,
                payload = $4::jsonb,
                summary = COALESCE($5, summary),
                sources = CASE WHEN jsonb_array_length($6::jsonb) > 0 THEN $6::jsonb ELSE sources END,
                health_warnings = $7::jsonb,
                revision = revision + 1,
                conversation_id = COALESCE($8, conversation_id)
          WHERE id = $1
         RETURNING *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str`,
        [
          currentDraft.id,
          source,
          normalizedPayload.title,
          JSON.stringify(normalizedPayload),
          summary,
          JSON.stringify(safeSources),
          JSON.stringify(safety.warnings),
          conversationId,
        ],
      );
      savedRow = updated.rows[0];
    } else {
      const inserted = await client.query(
        `INSERT INTO coach_weekly_plan_drafts (
           id, relationship_id, member_id, coach_id, kind, week_start,
           status, source, title, payload, summary, sources, health_warnings,
           revision, conversation_id
         )
         VALUES ($1, $2, $3, $4, $5, $6, 'OPEN', $7, $8, $9::jsonb, $10, $11::jsonb, $12::jsonb, 1, $13)
         RETURNING *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str`,
        [
          randomUUID(),
          relationship.id,
          memberId,
          coachId,
          kind,
          monday,
          source,
          normalizedPayload.title,
          JSON.stringify(normalizedPayload),
          summary,
          JSON.stringify(safeSources),
          JSON.stringify(safety.warnings),
          conversationId,
        ],
      );
      savedRow = inserted.rows[0];
    }

    if (ownsClient) {
      await client.query('COMMIT');
    } else {
      await client.query(`RELEASE SAVEPOINT ${savepointName}`);
    }
    return {
      draft: formatWeeklyDraftRow(savedRow),
      hasBlockingDanger: safety.hasBlockingDanger,
    };
  } catch (error) {
    if (ownsClient) {
      await client.query('ROLLBACK').catch(() => {});
    } else {
      await client.query(`ROLLBACK TO SAVEPOINT ${savepointName}`).catch(() => {});
    }
    throw error;
  } finally {
    if (ownsClient) {
      client.release();
    }
  }
}

export async function copyPreviousWeekToDraft({
  database,
  coachId,
  memberId,
  kind,
  weekStart,
  expectedDraftId,
  expectedRevision,
  baselinePublishedId,
  replaceExisting = true,
}) {
  assertWeeklyKind(kind);
  const monday = assertMondayWeekStart(weekStart);

  if (expectedDraftId === undefined) {
    throw new WeeklyPlanServiceError(
      400,
      'VALIDATION_ERROR',
      'Thiếu expectedDraftId (null khi tạo mới hoặc ID bản nháp khi thay thế).',
    );
  }
  if (expectedDraftId !== null && (expectedRevision === undefined || expectedRevision === null)) {
    throw new WeeklyPlanServiceError(
      400,
      'VALIDATION_ERROR',
      'Thiếu expectedRevision khi thay thế bản nháp hiện có.',
    );
  }
  const previousWeekStart = getAdjacentWeekStart(monday, -1);

  const rel = await resolveRelationshipForCoach(database, { coachId, memberId, allowPaused: false });
  if (!rel) {
    throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_INACTIVE', 'Chỉ Coach đang phụ trách hợp đồng ACTIVE mới được sao chép.');
  }

  const prevPublished = await loadCopySourceForWeek(database, { memberId, kind, previousWeekStart });
  if (!prevPublished) {
    throw new WeeklyPlanServiceError(404, 'NO_PREVIOUS_WEEK_SOURCE', 'Tuần trước chưa có giáo án đã gửi để sao chép.');
  }

  const payload =
    kind === 'TRAINING'
      ? {
          title: prevPublished.title,
          goal: prevPublished.goal ?? null,
          aiReviewNotes: prevPublished.aiReviewNotes ?? null,
          days: shiftTrainingDaysToWeek(prevPublished.days, monday),
        }
      : {
          title: prevPublished.title,
          notes: prevPublished.notes ?? '',
          items: shiftNutritionItemsToWeek(prevPublished.items, monday),
        };

  return saveWeeklyDraft({
    database,
    coachId,
    memberId,
    kind,
    weekStart: monday,
    payload,
    source: 'COPY_PREVIOUS_WEEK',
    expectedDraftId,
    expectedRevision,
    baselinePublishedId,
    replaceExisting,
  });
}

export async function ensureDraftFromPublished({ database, coachId, memberId, kind, weekStart }) {
  assertWeeklyKind(kind);
  const monday = assertMondayWeekStart(weekStart);

  const rel = await resolveRelationshipForCoach(database, { coachId, memberId, allowPaused: false });
  if (!rel) {
    throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_INACTIVE', 'Chỉ Coach đang phụ trách hợp đồng ACTIVE mới được chỉnh sửa.');
  }

  const existingOpen = await database.query(
    `SELECT *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str
       FROM coach_weekly_plan_drafts
      WHERE member_id = $1 AND coach_id = $2 AND relationship_id = $3 AND kind = $4 AND week_start = $5 AND status = 'OPEN'
      LIMIT 1`,
    [memberId, coachId, rel.id, kind, monday],
  );
  if (existingOpen.rows.length) {
    const formatted = formatWeeklyDraftRow(existingOpen.rows[0]);
    const profile = await loadMemberHealthProfile(database, memberId);
    const safety = evaluateWeeklyPlanHealth({ profile: profile ?? {}, kind, payload: formatted.payload });
    return { draft: formatted, hasBlockingDanger: safety.hasBlockingDanger, resumedExisting: true };
  }

  const published = await loadPublishedForWeek(database, { memberId, kind, weekStart: monday });
  if (!published) {
    throw new WeeklyPlanServiceError(404, 'NO_PUBLISHED_PLAN', 'Tuần này chưa có bản đã gửi để tạo bản sao nháp.');
  }

  const payload =
    kind === 'TRAINING'
      ? {
          title: published.title,
          goal: published.goal ?? null,
          aiReviewNotes: published.aiReviewNotes ?? null,
          days: shiftTrainingDaysToWeek(published.days, monday),
        }
      : {
          title: published.title,
          notes: published.notes ?? '',
          items: shiftNutritionItemsToWeek(published.items, monday),
        };

  const saved = await saveWeeklyDraft({
    database,
    coachId,
    memberId,
    kind,
    weekStart: monday,
    payload,
    source: 'MANUAL',
    expectedDraftId: null,
    baselinePublishedId: published.id,
  });
  return { ...saved, resumedExisting: false };
}

export async function getWeeklyDraftById({ database, coachId, draftId }) {
  const res = await database.query(
    `SELECT d.*, to_char(d.week_start, 'YYYY-MM-DD') AS week_start_str,
            r.status AS relationship_status
       FROM coach_weekly_plan_drafts d
       JOIN coach_relationships r ON r.id = d.relationship_id
      WHERE d.id = $1 AND d.coach_id = $2`,
    [draftId, coachId],
  );
  if (!res.rows.length) {
    throw new WeeklyPlanServiceError(404, 'DRAFT_NOT_FOUND', 'Không tìm thấy bản nháp.');
  }
  const row = res.rows[0];
  if (row.relationship_status !== 'ACTIVE' && row.relationship_status !== 'PAUSED') {
    throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_ENDED', 'Hợp đồng huấn luyện đã kết thúc.');
  }
  const draft = formatWeeklyDraftRow(row);
  const profile = await loadMemberHealthProfile(database, draft.memberId);
  const safety = evaluateWeeklyPlanHealth({ profile: profile ?? {}, kind: draft.kind, payload: draft.payload });
  return {
    draft,
    member: profile,
    relationshipStatus: row.relationship_status,
    healthWarnings: safety.warnings,
    hasBlockingDanger: safety.hasBlockingDanger,
  };
}


// A receipt is not a draft. Only historical AI cards and publish retries use it.
export async function loadPublicationReceipt(database, coachId, id) {
  const { rows: [row] } = await database.query(
    `SELECT p.metadata, r.status AS relationship_status, u.full_name
       FROM coach_weekly_publish_receipts p JOIN users u ON u.id=p.member_id
       JOIN coach_relationships r ON r.id=(p.metadata->>'relationship_id')::uuid
      WHERE p.id=$1 AND p.coach_id=$2`, [id, coachId],
  );
  if (!row) return null;
  if (!['ACTIVE', 'PAUSED'].includes(row.relationship_status)) {
    throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_ENDED', 'Hợp đồng huấn luyện đã kết thúc.');
  }
  const draft = formatWeeklyDraftRow(row.metadata);
  const published = draft.kind === 'TRAINING'
    ? await loadPublishedTrainingPlanById(database, draft.publishedPlanId)
    : await loadPublishedNutritionGuideById(database, draft.publishedPlanId);
  if (!published) return null;
  return {
    memberName: row.full_name,
    relationshipStatus: row.relationship_status,
    operationType: row.metadata?.operation_type ?? null,
    draft: { ...draft, payload: published },
    published,
    requestKey: row.metadata.last_publish_request_id,
  };
}
