import { randomUUID } from 'node:crypto';
import {
  assertMondayWeekStart,
  dateForWeekdayInWeek,
  formatWeekRangeVi,
  getAdjacentWeekStart,
  getWeekEnd,
  getWeekStart,
  isValidIsoDate,
  resolveCurrentWeekStart,
} from '../training/weekly-plan-dates.js';
import {
  loadPublishedForWeek,
} from '../training/weekly-plan-draft.service.js';
import { evaluateWeeklyPlanHealth } from '../training/weekly-plan-safety.js';
import {
  parseCoachAiPlanResponse,
  validateAiPlanWithinWeek,
} from './coach-ai-plan-contract.js';
import {
  parseCoachAiNutritionResponse,
  validateAiNutritionWithinWeek,
} from './coach-ai-nutrition-contract.js';
import { analyzeCoachWebIntent, formatAiWebReplyWithSources } from './ai-web-research.js';
import { derivePlanRequirements } from './coach-ai-plan-requirements.js';

export function workflowError(status, code, message, details = {}) {
  return Object.assign(new Error(message), { status, apiCode: code, details });
}

const normalize = (value) =>
  String(value ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replaceAll('đ', 'd')
    .replaceAll('Đ', 'd')
    .toLowerCase();

export function coachPlanIntent(content) {
  const text = normalize(content);
  return (
    /(?:tao|lap|len|thiet ke|chinh|sua|dieu chinh|doi)/.test(text) &&
    /(?:giao an|lich tap|thuc don|ke hoach tap|ke hoach an|buoi thu|ngay thu)/.test(text)
  );
}

function inferKind(content) {
  const text = normalize(content);
  const food = /(?:dinh duong|thuc don|bua an|ke hoach an)/.test(text);
  const training =
    /(?:tap luyen|lich tap|bai tap|giao an tap)/.test(text) ||
    (!food && /(?:tang co|giam tai)/.test(text));
  return food && training
    ? 'BOTH'
    : food
      ? 'NUTRITION'
      : training
        ? 'TRAINING'
        : null;
}

// Scope each new instruction independently of the earlier BOTH selection.
function inferRequestedKind(content, previousKind = null) {
  const preserved = new Set();
  const names = 'dinh duong|thuc don|bua an|tap luyen|lich tap|bai tap';
  const preservation = 'giu nguyen|de nguyen|khong (?:chinh(?: sua)?|sua|doi|thay doi|dieu chinh)';
  let active = normalize(content);
  const exclude = (_, name) => {
    preserved.add(/dinh duong|thuc don|bua an/.test(name) ? 'NUTRITION' : 'TRAINING');
    return ' ';
  };
  active = active.replace(
    new RegExp(`\\b(?:${preservation})\\s+(?:(?:phan|giao an|ke hoach)\\s+)?(${names})\\b`, 'g'),
    exclude,
  ).replace(
    new RegExp(`\\b(${names})\\s+(?:thi\\s+)?(?:${preservation})\\b`, 'g'),
    exclude,
  );
  const explicit = /\bca hai\b/.test(active) ? 'BOTH' : inferKind(active);
  const selection = explicit ?? previousKind;
  const kinds = (selection === 'BOTH' ? ['TRAINING', 'NUTRITION'] : selection ? [selection] : [])
    .filter(kind => !preserved.has(kind));
  return kinds.length === 2 ? 'BOTH' : kinds[0] ?? null;
}

export function isMultiWeekOrMonthlyRequest(content) {
  const text = normalize(content);
  if (/\b(?:\d+|mot|ca|nguyen|tron)?\s*thang\b/.test(text)) return true;
  const textWithoutWeekdays = text.replace(/\bthu\s+(?:hai|ba|tu|nam|sau|bay|2|3|4|5|6|7)\b/g, ' ');
  if (/\b(?:hai|ba|bon|nam|sau|nhieu|vai)\s*tuan\b/.test(textWithoutWeekdays)) return true;
  const numericWeekMatch = textWithoutWeekdays.match(/\b(\d+)\s*tuan\b/);
  if (numericWeekMatch && Number(numericWeekMatch[1]) >= 2) return true;
  return false;
}

export function buildWeekOptions(now = new Date()) {
  const current = resolveCurrentWeekStart(now);
  return [0, 1, 2, 3].map((offset) => {
    const weekStart = getAdjacentWeekStart(current, offset);
    const weekEnd = getWeekEnd(weekStart);
    const prefix =
      offset === 0
        ? 'Tuần này'
        : offset === 1
          ? 'Tuần sau'
          : `Sau ${offset} tuần`;
    return {
      weekStart,
      weekEnd,
      isCurrent: offset === 0,
      label: `${prefix} (${formatWeekRangeVi(weekStart)})`,
    };
  });
}

export function inferWeekStartFromText(content, now = new Date()) {
  const text = normalize(content);
  const current = resolveCurrentWeekStart(now);
  if (/tuan sau nua/.test(text)) return getAdjacentWeekStart(current, 2);
  if (/tuan sau|tuan toi|tuan ke/.test(text)) return getAdjacentWeekStart(current, 1);
  if (/tuan nay|tuan hien tai/.test(text)) return current;

  const isoMatch = text.match(/\b(\d{4}-\d{2}-\d{2})\b/);
  if (isoMatch && isValidIsoDate(isoMatch[1])) {
    return getWeekStart(isoMatch[1]);
  }

  const vnFullMatch = text.match(/\b(\d{1,2})\/(\d{1,2})\/(\d{4})\b/);
  if (vnFullMatch) {
    const iso = `${vnFullMatch[3]}-${vnFullMatch[2].padStart(2, '0')}-${vnFullMatch[1].padStart(2, '0')}`;
    if (isValidIsoDate(iso)) return getWeekStart(iso);
  }

  const vnShortMatch = text.match(/\b(\d{1,2})\/(\d{1,2})\b/);
  if (vnShortMatch) {
    const year = current.slice(0, 4);
    const iso = `${year}-${vnShortMatch[2].padStart(2, '0')}-${vnShortMatch[1].padStart(2, '0')}`;
    if (isValidIsoDate(iso)) return getWeekStart(iso);
  }

  return null;
}

export function detectSingleDayWeekday(content) {
  const text = normalize(content);
  const matches = new Set();
  const weekdayPatterns = [
    [1, /\b(?:thu\s*2|thu hai|t2|ngay\s*1)\b/],
    [2, /\b(?:thu\s*3|thu ba|t3|ngay\s*2)\b/],
    [3, /\b(?:thu\s*4|thu tu|t4|ngay\s*3)\b/],
    [4, /\b(?:thu\s*5|thu nam|t5|ngay\s*4)\b/],
    [5, /\b(?:thu\s*6|thu sau|t6|ngay\s*5)\b/],
    [6, /\b(?:thu\s*7|thu bay|t7|ngay\s*6)\b/],
    [7, /\b(?:chu nhat|cn|ngay\s*7)\b/],
  ];
  for (const [weekday, pattern] of weekdayPatterns) {
    if (pattern.test(text)) matches.add(weekday);
  }
  return matches.size === 1 ? [...matches][0] : null;
}

function chat(content, coachAction) {
  return {
    content,
    provider: 'metagym',
    modelName: 'coach-workflow',
    safetyCategory: 'GYM',
    coachAction,
  };
}

function mergeSingleDayTraining(currentPlan, aiPlan, targetWeekday, weekStart) {
  const existingDays = Array.isArray(currentPlan?.days) ? currentPlan.days : [];
  if (!existingDays.length) return aiPlan;

  const aiTargetDay = aiPlan.days.find((d) => ((d.dayNumber - 1) % 7) + 1 === targetWeekday);
  if (!aiTargetDay) {
    throw new Error('AI_SINGLE_DAY_MISSING');
  }
  const kept = existingDays
    .filter((d) => ((Number(d.dayNumber) - 1) % 7) + 1 !== targetWeekday)
    .map((d) => {
      const cloned = structuredClone(d);
      const weekday = ((Number(cloned.dayNumber) - 1) % 7) + 1;
      return {
        ...cloned,
        dayNumber: Number(cloned.dayNumber),
        scheduledDate: cloned.scheduledDate ?? dateForWeekdayInWeek(weekStart, weekday),
        __preserveFromCurrent: true,
      };
    });
  const updatedDay = {
    ...aiTargetDay,
    dayNumber: targetWeekday,
    scheduledDate: dateForWeekdayInWeek(weekStart, targetWeekday),
  };
  const mergedDays = [...kept, updatedDay].sort((a, b) => a.dayNumber - b.dayNumber);
  return {
    ...aiPlan,
    title: currentPlan.title || aiPlan.title,
    goal: currentPlan.goal ?? aiPlan.goal,
    days: mergedDays,
  };
}

function mergeSingleDayNutrition(currentPlan, aiPlan, targetWeekday) {
  const existingItems = Array.isArray(currentPlan?.items) ? currentPlan.items : [];
  if (!existingItems.length) return aiPlan;
  const aiDayItems = aiPlan.items.filter((i) => i.day === targetWeekday);
  if (!aiDayItems.length) {
    throw new Error('AI_SINGLE_DAY_MISSING');
  }
  const keptItems = existingItems.filter((i) => i.day !== targetWeekday);
  return {
    ...aiPlan,
    title: currentPlan.title || aiPlan.title,
    notes: aiPlan.notes || currentPlan.notes || '',
    items: [...keptItems, ...aiDayItems],
  };
}

export async function resolveCoachPlanTurn({
  database,
  authUser,
  content,
  action,
  previousTask,
  aiPlanDrafter,
  aiNutritionDrafter,
  aiWebSearcher,
  now = new Date(),
}) {
  if (authUser.role !== 'COACH') {
    if (action) {
      throw workflowError(403, 'FORBIDDEN', 'Chỉ Coach được chọn học viên để tạo giáo án.');
    }
    return null;
  }
  if (!action && !previousTask && !coachPlanIntent(content)) return null;

  if (action?.type === 'STOP') {
    return {
      reply: chat('Đã kết thúc tác vụ giáo án. Bạn có thể đặt câu hỏi mới.', null),
      task: null,
      results: [],
      errors: [],
    };
  }

  let task = previousTask
    ? structuredClone(previousTask)
    : {
        kind: inferRequestedKind(content),
        mode: /chinh|sua|dieu chinh|doi/.test(normalize(content)) ? 'REVISE' : 'CREATE',
        instructions: [],
      };

  if (action?.type === 'START') {
    task = {
      kind: action.kind ?? null,
      memberId: action.memberId ?? null,
      weekStart: action.weekStart ? assertMondayWeekStart(action.weekStart) : null,
      mode: 'CREATE',
      instructions: [],
    };
  }
  if (!action) task.kind = inferRequestedKind(content, task.kind);
  if (action?.type === 'SET_KIND') task.kind = action.kind;
  if (action?.weekStart && action.type !== 'START') {
    task.weekStart = assertMondayWeekStart(action.weekStart);
  }
  if (!task.kind) {
    task.kind = inferRequestedKind(content);
  }
  if (!action || action.type === 'START') {
    task.instructions = [...(task.instructions ?? []), content].slice(-12);
  }

  if (!task.kind) {
    return {
      reply: chat('Bạn muốn tạo giáo án tập luyện, giáo án dinh dưỡng hay cả hai?', { type: 'SELECT_KIND' }),
      task,
      results: [],
      errors: [],
    };
  }

  if (action?.type === 'SELECT_STUDENT') {
    task.memberId = action.memberId;
    task.relationshipId = null;
  }

  if (!task.memberId) {
    const members = (
      await database.query(
        `SELECT r.member_id AS "memberId", u.full_name AS "memberName"
           FROM coach_relationships r
           JOIN users u ON u.id = r.member_id AND u.status = 'ACTIVE'
          WHERE r.coach_id = $1 AND r.status = 'ACTIVE'
          ORDER BY u.full_name, r.member_id`,
        [authUser.id],
      )
    ).rows;
    return {
      reply: chat(
        members.length
          ? 'Bạn chọn học viên cần tạo giáo án trong danh sách dưới đây nhé.'
          : 'Bạn chưa có học viên đang hoạt động để tạo giáo án.',
        { type: 'SELECT_STUDENT', members },
      ),
      task,
      results: [],
      errors: [],
    };
  }

  const {
    rows: [relationship],
  } = await database.query(
    `SELECT r.id, u.full_name AS name, to_jsonb(m) - 'user_id' AS profile
       FROM coach_relationships r
       JOIN users u ON u.id = r.member_id AND u.status = 'ACTIVE'
       LEFT JOIN member_profiles m ON m.user_id = r.member_id
      WHERE r.coach_id = $1 AND r.member_id = $2 AND r.status = 'ACTIVE'`,
    [authUser.id, task.memberId],
  );
  if (!relationship || (task.relationshipId && task.relationshipId !== relationship.id)) {
    throw workflowError(403, 'RELATIONSHIP_REQUIRED', 'Quan hệ phụ trách đã thay đổi. Hãy chọn lại học viên.');
  }
  task.relationshipId = relationship.id;

  if (action?.type === 'SELECT_WEEK') {
    task.weekStart = assertMondayWeekStart(action.weekStart);
  } else if (isMultiWeekOrMonthlyRequest(content)) {
    return {
      reply: chat(
        'Mỗi yêu cầu AI chỉ tạo tối đa 1 tuần (7 ngày) để đảm bảo an toàn và độ chính xác. Bạn chọn 1 tuần cụ thể để bắt đầu nhé:',
        {
          type: 'SELECT_WEEK',
          memberId: task.memberId,
          memberName: relationship.name,
          weekOptions: buildWeekOptions(now),
        },
      ),
      task,
      results: [],
      errors: [],
    };
  } else if (!task.weekStart) {
    const inferredWeek = inferWeekStartFromText(task.instructions.join('\n'), now);
    if (inferredWeek) {
      task.weekStart = inferredWeek;
    } else {
      return {
        reply: chat(
          `Chọn tuần áp dụng cho ${relationship.name} để AI tạo đề xuất.`,
          {
            type: 'SELECT_WEEK',
            memberId: task.memberId,
            memberName: relationship.name,
            weekOptions: buildWeekOptions(now),
          },
        ),
        task,
        results: [],
        errors: [],
      };
    }
  }

  const targetWeekStart = assertMondayWeekStart(task.weekStart);
  const targetWeekEnd = getWeekEnd(targetWeekStart);
  const previousWeekStart = getAdjacentWeekStart(targetWeekStart, -1);
  const kinds = task.kind === 'BOTH' ? ['TRAINING', 'NUTRITION'] : [task.kind];
  const singleDayTarget = detectSingleDayWeekday(content);

  let research = null;
  const instruction = task.instructions.join('\n').slice(-18_000);
  const webIntent = analyzeCoachWebIntent(task.instructions);
  if (webIntent.query) {
    try {
      research =
        typeof aiWebSearcher === 'function'
          ? await aiWebSearcher(webIntent.query)
          : { status: 'UNAVAILABLE', sources: [] };
    } catch {
      research = { status: 'UNAVAILABLE', sources: [] };
    }
  } else if (webIntent.requested && webIntent.reason === 'TOPIC_UNSPECIFIED') {
    research = { status: 'UNSPECIFIED_TOPIC', sources: [] };
  }

  const settled = await Promise.allSettled(
    kinds.map(async (kind) => {
      const drafter = kind === 'TRAINING' ? aiPlanDrafter : aiNutritionDrafter;
      if (typeof drafter !== 'function') {
        throw workflowError(503, 'SERVICE_UNAVAILABLE', 'Dịch vụ tạo giáo án AI chưa được cấu hình.');
      }

      const openDraftRes = await database.query(
        `SELECT id, revision, payload
           FROM coach_weekly_plan_drafts
          WHERE member_id = $1 AND relationship_id = $2 AND kind = $3 AND week_start = $4 AND status = 'OPEN'
          LIMIT 1`,
        [task.memberId, relationship.id, kind, targetWeekStart],
      );
      const openDraft = openDraftRes.rows[0] ?? null;
      const publishedWeek = await loadPublishedForWeek(database, {
        memberId: task.memberId,
        kind,
        weekStart: targetWeekStart,
      });
      const previousWeekPlan = await loadPublishedForWeek(database, {
        memberId: task.memberId,
        kind,
        weekStart: previousWeekStart,
      });

      let currentPlan = openDraft?.payload ?? publishedWeek ?? null;
      const prior = task.lastResults?.find((r) => r.kind === kind && r.weekStart === targetWeekStart);
      if (prior) {
        const proposal = await database.query(
          `SELECT payload FROM coach_ai_plan_results WHERE id=$1 AND coach_id=$2 AND relationship_id=$3
           AND kind=$4 AND week_start=$5 AND weekly_draft_id IS NULL AND status='RESULT' AND proposal_meta IS NOT NULL
           AND proposal_meta->>'baselineDraftId' IS NOT DISTINCT FROM $6::text
           AND proposal_meta->>'baselineRevision' IS NOT DISTINCT FROM $7::text
           AND proposal_meta->>'baselinePublishedId' IS NOT DISTINCT FROM $8::text`,
          [prior.id, authUser.id, relationship.id, kind, targetWeekStart,
            openDraft?.id, openDraft?.revision, publishedWeek?.id],
        );
        currentPlan = proposal.rows[0]?.payload ?? currentPlan;
      }
      let catalog;

      if (kind === 'TRAINING') {
        if (
          currentPlan &&
          (currentPlan.days?.length > 7 ||
            currentPlan.days?.some((d) => d.dayNumber > 7 || (d.exercises?.length ?? 0) > 12))
        ) {
          throw workflowError(
            409,
            'AI_PLAN_LIMIT',
            'Giáo án tuần hiện tại có nhiều buổi trong ngày hoặc nhiều bài; hãy chỉnh trong màn hình thủ công để giữ đủ dữ liệu.',
          );
        }
        const priorityIds =
          currentPlan?.days?.flatMap((d) => (d.exercises ?? []).map((e) => e.exerciseId)).filter(Boolean) ?? [];
        catalog = (
          await database.query(
            `SELECT id, name, left(instructions, 250) AS instructions, left(safety_notes, 250) AS "safetyNotes"
               FROM exercises
              WHERE status = 'ACTIVE'
              ORDER BY (id = ANY($1::uuid[])) DESC, name, id
              LIMIT 100`,
            [priorityIds],
          )
        ).rows;
      } else {
        catalog = (
          await database.query(
            `SELECT id, name, kcal_per_100g::float8 AS "kcalPer100g"
               FROM nutrition_foods
              WHERE active = true
              ORDER BY name, id
              LIMIT 150`,
          )
        ).rows;
      }

      if (!catalog.length) {
        throw workflowError(
          409,
          'CATALOG_EMPTY',
          kind === 'TRAINING' ? 'Danh mục chưa có bài tập hoạt động.' : 'Danh mục chưa có thực phẩm hoạt động.',
        );
      }

      const profile = relationship.profile ?? {};
      const context = {
        role: 'COACH',
        mode: currentPlan ? 'REVISE' : task.mode,
        targetWeekStart,
        targetWeekEnd,
        ...(singleDayTarget ? { focusSingleWeekday: singleDayTarget } : {}),
        student: { profile, currentPlan, previousWeekPlan },
        catalog,
        planRequirements: derivePlanRequirements(instruction, kind, singleDayTarget),
        ...(research ? { webResearch: research } : {}),
      };

      const raw = await drafter({
        content:
          instruction +
          `\nTuần mục tiêu: ${targetWeekStart}..${targetWeekEnd}.` +
          (singleDayTarget ? `\nChỉ cập nhật ngày thứ ${singleDayTarget === 7 ? 'CN' : singleDayTarget + 1}, giữ nguyên các ngày khác nếu có currentPlan.` : '') +
          (task.clarification ? '\nAI đã hỏi: ' + task.clarification : ''),
        context,
      });

      const structured = {
        scope: raw.scope,
        answer: raw.answer,
        plan: raw.plan,
      };
      const reply =
        kind === 'TRAINING'
          ? parseCoachAiPlanResponse(structured)
          : parseCoachAiNutritionResponse(structured);

      if (reply.scope !== 'GYM') {
        return {
          kind,
          clarification:
            reply.scope === 'CLARIFY'
              ? reply.answer?.trim() ||
                'Bạn bổ sung mục tiêu, thời lượng và lưu ý sức khỏe để mình tạo giáo án an toàn nhé.'
              : 'Yêu cầu này nằm ngoài phạm vi tập luyện và dinh dưỡng. Bạn muốn hỗ trợ giáo án tuần như thế nào?',
        };
      }

      if (kind === 'TRAINING') {
        validateAiPlanWithinWeek(reply.plan, targetWeekStart);
      } else {
        validateAiNutritionWithinWeek(reply.plan, targetWeekStart);
      }

      const allowed = new Map(catalog.map((item) => [item.id, item]));
      let plan = reply.plan;

      if (kind === 'TRAINING' && plan.days.some((d) => d.exercises.some((e) => !allowed.has(e.exerciseId)))) {
        throw workflowError(422, 'INVALID_EXERCISE', 'AI trả về bài tập ngoài danh mục hợp lệ.');
      }
      if (kind === 'NUTRITION' && plan.items.some((e) => !allowed.has(e.foodId))) {
        throw workflowError(422, 'INVALID_FOOD', 'AI trả về thực phẩm ngoài danh mục hợp lệ.');
      }

      if (singleDayTarget && currentPlan) {
        plan =
          kind === 'TRAINING'
            ? mergeSingleDayTraining(currentPlan, plan, singleDayTarget, targetWeekStart)
            : mergeSingleDayNutrition(currentPlan, plan, singleDayTarget);
      }

      const { reply: formattedWeb, usedSources } = formatAiWebReplyWithSources(
        { content: reply.answer, safetyCategory: 'GYM' },
        research,
        { appendSourceList: false },
      );
      const summary = formattedWeb.content;
      const verifiedSources = usedSources;

      const payload =
        kind === 'TRAINING'
          ? {
              title: plan.title,
              goal: plan.goal ?? null,
              aiReviewNotes: summary,
              days: plan.days.map((d) => {
                const weekday = ((Number(d.dayNumber) - 1) % 7) + 1;
                if (d.__preserveFromCurrent) {
                  return {
                    dayNumber: Number(d.dayNumber),
                    scheduledDate: d.scheduledDate ?? dateForWeekdayInWeek(targetWeekStart, weekday),
                    title: d.title,
                    notes: d.notes ?? '',
                    exercises: (Array.isArray(d.exercises) ? d.exercises : []).map((e, i) => ({
                      exerciseId: e.exerciseId,
                      exerciseName: e.exerciseName ?? allowed.get(e.exerciseId)?.name ?? '',
                      instructions: e.instructions ?? allowed.get(e.exerciseId)?.instructions ?? null,
                      safetyNotes: e.safetyNotes ?? allowed.get(e.exerciseId)?.safetyNotes ?? null,
                      displayOrder: e.displayOrder ?? i + 1,
                      sets: e.sets ?? null,
                      reps: e.reps ?? null,
                      durationSeconds: e.durationSeconds ?? null,
                      restSeconds: e.restSeconds ?? null,
                      weightGuidance: e.weightGuidance ?? null,
                      notes: e.notes ?? null,
                    })),
                    meals: Array.isArray(d.meals) ? structuredClone(d.meals) : [],
                  };
                }
                return {
                  dayNumber: Number(d.dayNumber),
                  scheduledDate: d.scheduledDate ?? dateForWeekdayInWeek(targetWeekStart, weekday),
                  title: d.title,
                  notes: d.notes ?? '',
                  exercises: d.exercises.map((e, i) => ({
                    exerciseId: e.exerciseId,
                    exerciseName: allowed.get(e.exerciseId)?.name ?? e.exerciseName ?? '',
                    instructions: allowed.get(e.exerciseId)?.instructions ?? e.instructions ?? null,
                    safetyNotes: allowed.get(e.exerciseId)?.safetyNotes ?? e.safetyNotes ?? null,
                    displayOrder: i + 1,
                    sets: e.sets ?? null,
                    reps: e.reps ?? null,
                    durationSeconds: e.durationSeconds ?? null,
                    restSeconds: e.restSeconds ?? null,
                    weightGuidance: e.weightGuidance ?? null,
                    notes: e.notes ?? null,
                  })),
                  meals: Array.isArray(d.meals) ? structuredClone(d.meals) : [],
                };
              }),
            }
          : {
              title: plan.title,
              notes: plan.notes ?? '',
              items: plan.items.map((item) => {
                const food = allowed.get(item.foodId);
                const kcalPer100g = Number(food?.kcalPer100g ?? item.kcalPer100g ?? 0);
                const grams = Number(item.grams);
                return {
                  day: item.day,
                  meal: item.meal,
                  foodId: item.foodId,
                  foodName: food?.name ?? item.foodName ?? '',
                  grams,
                  unit: 'g',
                  kcalPer100g,
                  kcal: Math.round(((kcalPer100g * grams) / 100) * 10) / 10,
                };
              }),
            };

      const safety = evaluateWeeklyPlanHealth({ profile, kind, payload });

      return {
        id: randomUUID(),
        kind,
        weekStart: targetWeekStart,
        weekEnd: targetWeekEnd,
        baselineDraftId: openDraft?.id ?? null,
        baselineRevision: openDraft?.revision ?? null,
        baselinePublishedId: publishedWeek?.id ?? null,
        payload,
        summary,
        sources: verifiedSources,
        healthWarnings: safety.warnings,
        hasBlockingDanger: safety.hasBlockingDanger,
        memberId: task.memberId,
        memberName: relationship.name,
        relationshipId: relationship.id,
      };
    }),
  );

  const fulfilled = settled.filter((r) => r.status === 'fulfilled').map((r) => r.value);
  const rejected = settled
    .map((r, idx) => (r.status === 'rejected' ? { kind: kinds[idx], reason: r.reason } : null))
    .filter(Boolean);

  const clarifications = fulfilled.filter((o) => o.clarification).map((o) => o.clarification);
  const outcomes = fulfilled.filter((o) => !o.clarification);

  if (clarifications.length) {
    const clarification = clarifications.join('\n');
    task.clarification = clarification;
    return {
      reply: chat(clarification, {
        type: 'AWAIT_INFORMATION',
        memberId: task.memberId,
        memberName: relationship.name,
        weekStart: targetWeekStart,
        weekEnd: targetWeekEnd,
      }),
      task,
      results: [],
      errors: [],
    };
  }

  if (outcomes.length === 0 && rejected.length > 0) {
    throw rejected[0].reason;
  }

  // Verify relationship still ACTIVE after slow model calls
  const {
    rows: [stillRelated],
  } = await database.query(
    `SELECT id FROM coach_relationships WHERE id = $1 AND coach_id = $2 AND member_id = $3 AND status = 'ACTIVE'`,
    [relationship.id, authUser.id, task.memberId],
  );
  if (!stillRelated) {
    throw workflowError(403, 'RELATIONSHIP_REQUIRED', 'Quan hệ phụ trách đã thay đổi.');
  }

  const errors = rejected.map((entry) => ({
    kind: entry.kind,
    code: entry.reason?.apiCode ?? 'AI_PROVIDER_ERROR',
    message:
      entry.reason?.apiCode
        ? entry.reason.message
        : `Không tạo được phần ${entry.kind === 'TRAINING' ? 'tập luyện' : 'dinh dưỡng'} do lỗi AI.`,
  }));

  task.clarification = null;
  task.lastResults = [
    ...outcomes.map((o) => ({ id: o.id, kind: o.kind, weekStart: targetWeekStart })),
    ...(task.lastResults ?? []).filter((r) =>
      r.weekStart === targetWeekStart && !outcomes.some((o) => o.kind === r.kind)),
  ];

  const weekLabel = formatWeekRangeVi(targetWeekStart);
  const errorNote = errors.length
    ? `\nLưu ý lỗi riêng: ${errors.map((e) => `${e.kind === 'TRAINING' ? 'Tập luyện' : 'Dinh dưỡng'}: ${e.message}`).join(' ')}`
    : '';

  return {
    reply: chat(
      `Đã tạo đề xuất tuần ${weekLabel} cho ${relationship.name}. Mở từng thẻ để xem và lưu vào bản nháp nếu phù hợp.${errorNote}`,
      {
        type: 'PLAN_RESULTS',
        memberId: task.memberId,
        memberName: relationship.name,
        weekStart: targetWeekStart,
        weekEnd: targetWeekEnd,
        results: outcomes.map((o) => ({
          id: o.id,
          kind: o.kind,
          title: o.payload.title,
          weekStart: targetWeekStart,
          weekEnd: targetWeekEnd,
          source: 'AI',
          status: 'PROPOSED',
          revision: 1,
          sources: o.sources,
          healthWarningsCount: o.healthWarnings.length,
        })),
        ...(errors.length ? { errors } : {}),
      },
    ),
    task,
    results: outcomes,
    errors,
  };
}
