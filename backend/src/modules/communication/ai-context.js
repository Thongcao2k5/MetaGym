import { getWeekStart } from '../training/weekly-plan-dates.js';

// Only completed question/answer pairs from this conversation enter model memory.
// Limits are deliberately server-owned so clients cannot expand cost or data scope.
export const AI_HISTORY_TURNS = 10;
export const AI_HISTORY_CHARACTERS = 24_000;

export const AI_CONTEXT_CHARACTERS = 32_000;

function text(value, limit = 1000) {
  if (value == null) return null;
  const valueText = String(value);
  return valueText.length > limit ? `${valueText.slice(0, limit - 1)}…` : valueText;
}

export async function loadAiHistory(database, { conversationId, userId }) {
  const result = await database.query(
    `SELECT left(q.content, 4000) AS question, left(a.content, 6000) AS answer
     FROM ai_messages q
     JOIN ai_conversations c ON c.id = q.conversation_id
     JOIN ai_messages a ON a.reply_to_message_id = q.id
       AND a.conversation_id = q.conversation_id
       AND a.role = 'ASSISTANT' AND a.status = 'COMPLETED'
     WHERE q.conversation_id = $1 AND c.user_id = $2 AND c.deleted_at IS NULL
       AND q.role = 'USER' AND q.status = 'COMPLETED'
     ORDER BY q.created_at DESC, q.id DESC LIMIT $3`,
    [conversationId, userId, AI_HISTORY_TURNS],
  );
  const turns = [];
  let characters = 0;
  for (const row of result.rows) {
    const size = row.question.length + row.answer.length;
    if (characters + size > AI_HISTORY_CHARACTERS) break;
    characters += size;
    turns.push([
      { role: 'user', content: row.question },
      { role: 'assistant', content: row.answer },
    ]);
  }
  return turns.reverse().flat();
}

function businessDate(now) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat('en-US', {
    timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(now).map(({ type, value }) => [type, value]));
  return `${parts.year}-${parts.month}-${parts.day}`;
}

function ageOn(dateOfBirth, today) {
  if (!dateOfBirth) return null;
  const birth = String(dateOfBirth).slice(0, 10);
  const age = Number(today.slice(0, 4)) - Number(birth.slice(0, 4))
    - (today.slice(5) < birth.slice(5) ? 1 : 0);
  return Number.isInteger(age) && age >= 0 && age <= 120 ? age : null;
}

function nutritionItems(items, weekday) {
  if (!Array.isArray(items)) return [];
  return items.filter((item) => item && (weekday == null || Number(item.day) === weekday))
    .slice(0, 210).map((item) => ({
      day: item.day, meal: item.meal, foodName: text(item.foodName, 150),
      grams: item.grams ?? null, kcalPer100g: item.kcalPer100g ?? null,
    }));
}

export async function loadAiUserContext(database, user, now = new Date()) {
  const today = businessDate(now);
  const context = { today, timeZone: 'Asia/Ho_Chi_Minh', role: user.role };
  // Whitelist fitness fields; never forward the authentication row, contacts or IDs.
  if (user.role === 'COACH') {
    return { ...context, profile: {
      specialties: (user.specialties ?? []).slice(0, 20).map((item) => text(item, 120)),
      qualifications: text(user.qualifications), experienceYears: user.experience_years ?? null,
    } };
  }
  context.profile = {
    age: ageOn(user.date_of_birth, today), gender: user.gender ?? null,
    heightCm: user.height_cm ?? null, weightKg: user.weight_kg ?? null,
    bodyFatPercent: user.body_fat_percent ?? null,
    fitnessGoal: text(user.fitness_goal), experienceLevel: user.experience_level ?? null,
    activityLevel: user.activity_level ?? null, healthNotes: text(user.health_notes),
    injuryNotes: text(user.injury_notes), dietaryPreferences: text(user.dietary_preferences),
  };
  const currentWeekStart = getWeekStart(today);
  const [plans, selfTraining, sessions, workouts, mealPlans, nutritionDays, meals] = await Promise.all([
    database.query(
      `SELECT id, left(title, 150) AS title, left(goal, 1000) AS goal,
              start_date::text, end_date::text
       FROM training_plans WHERE member_id = $1 AND status = 'ACTIVE'
         AND (week_start = $2::date OR week_start IS NULL)
       ORDER BY CASE WHEN week_start = $2::date THEN 0 ELSE 1 END ASC, published_at DESC, id LIMIT 1`, [user.id, currentWeekStart],
    ),
    database.query(
      `SELECT plan_date::text, title, start_time::text, left(notes, 500) AS notes,
              exercises
       FROM member_self_training_days WHERE member_id = $1
         AND plan_date BETWEEN $2::date - 7 AND $2::date + 14
       ORDER BY abs(plan_date - $2::date), plan_date, start_time NULLS LAST, id LIMIT 21`,
      [user.id, today],
    ),
    database.query(
      `SELECT title, scheduled_start_at, scheduled_end_at, status, left(notes, 500) AS notes
       FROM training_sessions WHERE member_id = $1 AND status <> 'CANCELLED'
         AND scheduled_start_at >= (($2::date - 7)::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')
         AND scheduled_start_at < (($2::date + 15)::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')
       ORDER BY abs(extract(epoch FROM (scheduled_start_at -
         ($2::date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')))), scheduled_start_at, id LIMIT 21`,
      [user.id, today],
    ),
    database.query(
      `SELECT performed_at, duration_minutes, completion_level, left(notes, 500) AS notes
       FROM workout_logs WHERE member_id = $1
         AND performed_at >= (($2::date - 14)::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')
         AND performed_at <= $3::timestamptz
       ORDER BY performed_at DESC, id DESC LIMIT 7`, [user.id, today, now],
    ),
    database.query(
      `SELECT left(g.title, 150) AS title, left(g.content, 4000) AS content,
         COALESCE((SELECT jsonb_agg(jsonb_build_object(
           'day', item.value->'day', 'meal', item.value->'meal',
           'foodName', left(COALESCE(f.name, item.value->>'foodName'), 150),
           'grams', item.value->'grams',
           'kcalPer100g', COALESCE(to_jsonb(f.kcal_per_100g), item.value->'kcalPer100g'))
           ORDER BY item.ordinality)
           FROM (SELECT value, ordinality FROM jsonb_array_elements(g.meal_items)
             WITH ORDINALITY LIMIT 210) item
           LEFT JOIN nutrition_foods f ON f.id::text = item.value->>'foodId'), '[]'::jsonb) AS items
       FROM nutrition_guides g
       WHERE g.member_id = $1 AND g.status = 'ACTIVE'
         AND (g.week_start = $2::date OR g.week_start IS NULL)
       ORDER BY CASE WHEN g.week_start = $2::date THEN 0 ELSE 1 END ASC, g.version DESC, g.id LIMIT 1`, [user.id, currentWeekStart],
    ),
    database.query(
      `SELECT log_date::text AS date, plan_snapshot FROM member_nutrition_days
       WHERE member_id = $1 AND log_date BETWEEN $2::date - 6 AND $2::date
       ORDER BY log_date DESC LIMIT 7`, [user.id, today],
    ),
    database.query(
      `SELECT (eaten_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date::text AS date,
         eaten_at AS "eatenAt", meal_type AS "mealType", meal_name AS "mealName",
         quantity::float8, unit, left(notes, 500) AS notes,
         COALESCE(CASE WHEN unit = 'g' AND food_id IS NOT NULL
           THEN quantity * kcal_per_100g / 100 END, estimated_calories)::float8 AS calories
       FROM meal_logs WHERE member_id = $1
         AND eaten_at >= (($2::date - 6)::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')
         AND eaten_at <= $3::timestamptz
       ORDER BY eaten_at DESC, id LIMIT 100`, [user.id, today, now],
    ),
  ]);
  const plan = plans.rows[0];
  context.activePlan = null;
  if (plan) {
    const days = await database.query(
      `SELECT d.day_number, d.scheduled_date::text, d.title, left(d.notes, 500) AS notes,
         COALESCE((SELECT jsonb_agg(to_jsonb(items) ORDER BY items.display_order) FROM (
           SELECT e.exercise_name_snapshot AS name, e.display_order, e.sets, e.reps,
                  e.duration_seconds, e.rest_seconds, e.weight_guidance,
                  left(e.safety_notes_snapshot, 500) AS safety_notes, left(e.notes, 500) AS notes
           FROM training_plan_exercises e WHERE e.plan_day_id = d.id
           ORDER BY e.display_order LIMIT 20
         ) items), '[]'::jsonb) AS exercises
       FROM training_plan_days d JOIN training_plans p ON p.id = d.plan_id
       WHERE d.plan_id = $1 AND p.member_id = $2 AND p.status = 'ACTIVE'
         AND (d.scheduled_date IS NULL OR d.scheduled_date BETWEEN $3::date - 7 AND $3::date + 14)
       ORDER BY abs(d.scheduled_date - $3::date) NULLS LAST, d.day_number LIMIT 14`,
      [plan.id, user.id, today],
    );
    context.activePlan = { title: plan.title, goal: plan.goal,
      startDate: plan.start_date, endDate: plan.end_date, days: days.rows };
  }
  context.selfTraining = selfTraining.rows.map((day) => ({ ...day,
    exercises: (day.exercises ?? []).slice(0, 20).map((exercise) => ({
      name: text(exercise.name, 120), sets: exercise.sets ?? null, reps: text(exercise.reps, 50),
    })),
  }));
  context.coachSessions = sessions.rows;
  context.recentWorkouts = workouts.rows;
  const mealPlan = mealPlans.rows[0];
  context.nutrition = {
    // Keep arithmetic for all fetched logs before individual detail rows are
    // trimmed. These are recorded items, not proof of meals eaten/compliance.
    logSummary: { queryLimitReached: meals.rows.length >= 100,
      days: Object.values(meals.rows.reduce((days, item) => {
        const day = days[item.date] ??= { date: item.date, recordedItems: 0, knownCalories: 0, unknownCalories: 0 };
        day.recordedItems++;
        if (item.calories == null) day.unknownCalories++;
        else day.knownCalories += Number(item.calories);
        return days;
      }, {})) },
    activePlan: mealPlan ? { title: text(mealPlan.title, 150), content: text(mealPlan.content, 4000),
      items: nutritionItems(mealPlan.items) } : null,
    days: nutritionDays.rows.map((day) => ({ date: day.date,
      plan: day.plan_snapshot ? { title: text(day.plan_snapshot.title, 150),
        items: nutritionItems(day.plan_snapshot.items, new Date(`${day.date}T12:00:00+07:00`).getUTCDay() || 7) } : null,
    })),
    entries: meals.rows,
  };
  context.scope = 'Lịch từ 7 ngày trước đến 14 ngày tới, tối đa 21 mục mỗi loại; '
    + 'tối đa 14 ngày giáo án và 7 nhật ký tập trong 14 ngày gần nhất. '
    + 'Dinh dưỡng: thực đơn ACTIVE hiện tại tối đa 210 món, bản thực đơn đối chiếu từng ngày và '
    + 'tối đa 100 món đã ghi trong 7 ngày gồm hôm nay theo giờ Việt Nam; chỉ xem đến thời điểm hiện tại. '
    + 'Các phần có thể bị rút gọn để giới hạn ngữ cảnh. Không có dữ liệu không có nghĩa là chưa tập/chưa ăn. '
    + 'Calories nhật ký là năng lượng từ khẩu phần và kcal đã lưu, hoặc ước tính người dùng; null là chưa biết. '
    + 'Không có dữ liệu protein/carbohydrate/chất béo thực đo trong nhật ký.';
  // Keep the nearest dates first and remove the tail of the largest section.
  // Profile (including injury/health notes) is always retained.
  const sections = [context.activePlan?.days ?? [], context.selfTraining,
    context.coachSessions, context.recentWorkouts,
    context.nutrition.activePlan?.items ?? [], context.nutrition.days, context.nutrition.entries];
  while (JSON.stringify(context).length > AI_CONTEXT_CHARACTERS) {
    const largest = sections.filter((items) => items.length)
      .sort((a, b) => JSON.stringify(b).length - JSON.stringify(a).length)[0];
    if (!largest) break;
    largest.pop();
  }
  return context;
}
