import { resolveCoachPlanTurn } from './coach-ai-conversation.js';
import { createHash, randomUUID } from 'node:crypto';
import { performance } from 'node:perf_hooks';
import { isTransientAiError } from '../../config/ai-retry.js';
import { getWeekEnd } from '../training/weekly-plan-dates.js';

import { Router } from 'express';
import { z } from 'zod';

import { createAuthentication } from '../users/users.routes.js';
import { loadAiHistory, loadAiUserContext } from './ai-context.js';
import { guardMemberNutritionReply } from './member-nutrition-evidence.js';
import { scheduledWorkoutReply } from './ai-scheduled-workout.js';
import {
  buildAiCacheKey,
  ensureMealSuggestionIfApplicable,
  ensureWorkoutSuggestionIfApplicable,
  getCachedAiReply,
  selectCompactPlaybookContext,
  setCachedAiReply,
  tryFastPathAiReply,
} from './ai-playbooks.js';
import { analyzeAiWebIntent, formatAiWebReply } from './ai-web-research.js';

const uuid = z.uuid();
const paging = z.strictObject({
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(100).default(20),
});
const title = z.string().trim().min(1).max(150);
const ATTEMPT_TOKEN_PATTERN = /^attempt:[^:]+:(\d+)$/;

function fail(response, status, code, message) {
  return response.status(status).json({ error: { code, message, details: {} } });
}

function view(row) {
  return { id: row.id, title: row.title,
    createdAt: row.created_at, updatedAt: row.updated_at };
}

function resolveNowMs(nowFn) {
  const value = typeof nowFn === 'function' ? nowFn() : Date.now();
  return value instanceof Date ? value.getTime() : Number(value);
}

function createAttemptToken(startedAtMs) {
  return `attempt:${randomUUID()}:${Math.trunc(startedAtMs)}`;
}

/**
 * Extracts the attempt start epoch ms from a USER message's fencing token,
 * falling back to `created_at` for legacy rows without a token.
 */
export function getProcessingStartedAtMs(row) {
  const token = typeof row?.provider_request_id === 'string' ? row.provider_request_id : '';
  const match = ATTEMPT_TOKEN_PATTERN.exec(token);
  if (match) {
    const parsed = Number(match[1]);
    if (Number.isFinite(parsed)) return parsed;
  }
  const createdMs = new Date(row?.created_at).getTime();
  return Number.isFinite(createdMs) ? createdMs : 0;
}

/**
 * Returns true once a PROCESSING USER message has exceeded `processingTimeoutMs`.
 */
export function isProcessingStale(row, nowMs, processingTimeoutMs) {
  return nowMs - getProcessingStartedAtMs(row) >= processingTimeoutMs;
}

function formatReply(row) {
  return {
    id: row.id,
    content: row.content,
    provider: row.provider,
    modelName: row.model_name,
    workoutSuggestion: row.workout_suggestion ?? null,
    mealSuggestion: row.meal_suggestion ?? null,
    coachAction: row.coach_action ?? null,
    createdAt: row.created_at,
  };
}

function roundMs(value) {
  if (value == null) return null;
  const num = Number(value);
  if (!Number.isFinite(num)) return null;
  return Math.round(Math.max(0, num) * 1000) / 1000;
}

/**
 * Strips all identifiers, prompts, replies, tokens, and user fields so only
 * anonymized aggregate timing and status metadata leave the AI route.
 */
export function sanitizeAiTurnMetrics(metrics) {
  const phases = metrics?.phases ?? {};
  return {
    role: metrics?.role ?? null,
    outcome: metrics?.outcome ?? null,
    statusCode: metrics?.statusCode ?? null,
    provider: metrics?.provider ?? null,
    modelName: metrics?.modelName ?? null,
    cacheHit: Boolean(metrics?.cacheHit),
    fastPathHit: Boolean(metrics?.fastPathHit),
    webResearchStatus: metrics?.webResearchStatus ?? null,
    phases: {
      dbClaimMs: roundMs(phases.dbClaimMs),
      contextLoadMs: roundMs(phases.contextLoadMs),
      webResearchMs: roundMs(phases.webResearchMs),
      coachOrchestrationMs: roundMs(phases.coachOrchestrationMs),
      generationMs: roundMs(phases.generationMs),
      parseValidateMs: roundMs(phases.parseValidateMs),
      dbSaveMs: roundMs(phases.dbSaveMs),
    },
    totalMs: roundMs(metrics?.totalMs),
  };
}

function emitTurnMetrics(onTurnMetrics, metrics) {
  if (typeof onTurnMetrics !== 'function') return;
  try {
    onTurnMetrics(sanitizeAiTurnMetrics(metrics));
  } catch {
    // Telemetry listeners must never break API responses.
  }
}

async function markAttemptFailed(database, messageId, attemptToken) {
  await database.query(
    `UPDATE ai_messages SET status = 'FAILED', failed_at = now()
     WHERE id = $1 AND status = 'PROCESSING' AND provider_request_id = $2`,
    [messageId, attemptToken],
  ).catch(() => {});
}

const workoutSuggestionSchema = z.strictObject({
  title: z.string().trim().min(1).max(120),
  notes: z.string().trim().max(500).optional().default(''),
  exercises: z.array(z.strictObject({
    name: z.string().trim().min(1).max(120),
    sets: z.coerce.number().int().min(1).max(20),
    reps: z.string().trim().min(1).max(40),
  })).min(1).max(20),
});

const mealSuggestionSchema = z.strictObject({
  title: z.string().trim().min(1).max(120),
  totalCalories: z.coerce.number().int().min(0).max(20000),
  proteinGrams: z.coerce.number().int().min(0).max(1000).optional().default(0),
  meals: z.array(z.strictObject({
    mealType: z.enum(['BREAKFAST', 'LUNCH', 'DINNER', 'SNACK']),
    mealName: z.string().trim().min(1).max(150),
    estimatedCalories: z.coerce.number().int().min(0).max(10000),
    notes: z.string().trim().max(500).optional().default(''),
  })).min(1).max(12),
});

const replySchema = z.strictObject({
  content: z.string().trim().min(1).max(20000),
  coachAction: z.record(z.string(), z.unknown()).nullable().optional(),
  provider: z.string().trim().min(1).max(50),
  modelName: z.string().trim().min(1).max(100),
  providerRequestId: z.string().trim().max(150).nullable().optional(),
  inputTokens: z.number().int().min(0).nullable().optional(),
  outputTokens: z.number().int().min(0).nullable().optional(),
  safetyCategory: z.string().trim().max(50).nullable().optional(),
  workoutSuggestion: workoutSuggestionSchema.nullable().optional(),
  mealSuggestion: mealSuggestionSchema.nullable().optional(),
});

export function createAiConversationsRouter({
  database,
  jwtSecret,
  aiResponder,
  aiWebSearcher,
  aiPlanDrafter,
  aiNutritionDrafter,
  processingTimeoutMs = 180_000,
  now = () => Date.now(),
  onTurnMetrics = null,
}) {
  const router = Router();
  router.use(createAuthentication({ database, jwtSecret }));
  router.use('/ai-conversations', (request, response, next) =>
    ['MEMBER', 'COACH'].includes(request.authUser.role) ? next()
      : fail(response, 403, 'FORBIDDEN', 'Chỉ Member và Coach được dùng AI'));

  router.get('/ai-conversations', async (request, response) => {
    const parsed = paging.extend({ q: z.string().trim().max(150).optional() }).safeParse(request.query);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Phân trang không hợp lệ');
    const { page, pageSize } = parsed.data;
    try {
      const query = parsed.data.q;
      const search = query ? ` AND title ILIKE $2 ESCAPE E'\\\\'` : '';
      const searchParams = query ? [request.authUser.id, '%'+query.replaceAll('\\','\\\\').replaceAll('%','\\%').replaceAll('_','\\_')+'%'] : [request.authUser.id];
      const total = await database.query(
        `SELECT count(*)::int AS count FROM ai_conversations
         WHERE user_id = $1 AND deleted_at IS NULL${search}`, searchParams,
      );
      const result = await database.query(
        `SELECT * FROM ai_conversations WHERE user_id = $1 AND deleted_at IS NULL${search}
         ORDER BY updated_at DESC, id DESC LIMIT $${searchParams.length+1} OFFSET $${searchParams.length+2}`,
        [...searchParams, pageSize, (page - 1) * pageSize],
      );
      const totalItems = total.rows[0].count;
      return response.json({ data: result.rows.map(view), pagination: {
        page, pageSize, totalItems, totalPages: Math.ceil(totalItems / pageSize),
      } });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được cuộc trò chuyện AI'); }
  });

  router.post('/ai-conversations', async (request, response) => {
    const parsed = z.strictObject({ title: title.optional() }).safeParse(request.body);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Dữ liệu không hợp lệ');
    try {
      const result = await database.query(
        `INSERT INTO ai_conversations (id, user_id, title, title_is_custom)
         VALUES ($1, $2, $3, $4) RETURNING *`,
        [randomUUID(), request.authUser.id,
          parsed.data.title ?? 'Cuộc trò chuyện mới', parsed.data.title !== undefined],
      );
      return response.status(201).json({ data: view(result.rows[0]) });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tạo được cuộc trò chuyện AI'); }
  });

  router.get('/ai-conversations/:conversationId', async (request, response) => {
    if (!uuid.safeParse(request.params.conversationId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã không hợp lệ');
    try {
      const result = await database.query(
        `SELECT * FROM ai_conversations WHERE id = $1 AND user_id = $2
         AND deleted_at IS NULL`, [request.params.conversationId, request.authUser.id],
      );
      return result.rows.length ? response.json({ data: view(result.rows[0]) })
        : fail(response, 404, 'NOT_FOUND', 'Không tìm thấy cuộc trò chuyện AI');
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được cuộc trò chuyện AI'); }
  });

  router.patch('/ai-conversations/:conversationId', async (request, response) => {
    if (!uuid.safeParse(request.params.conversationId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã không hợp lệ');
    const parsed = z.strictObject({ title }).safeParse(request.body);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Tiêu đề không hợp lệ');
    try {
      const result = await database.query(
        `UPDATE ai_conversations SET title = $1, title_is_custom = true WHERE id = $2 AND user_id = $3
         AND deleted_at IS NULL RETURNING *`,
        [parsed.data.title, request.params.conversationId, request.authUser.id],
      );
      return result.rows.length ? response.json({ data: view(result.rows[0]) })
        : fail(response, 404, 'NOT_FOUND', 'Không tìm thấy cuộc trò chuyện AI');
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không sửa được cuộc trò chuyện AI'); }
  });

  router.delete('/ai-conversations/:conversationId', async (request, response) => {
    if (!uuid.safeParse(request.params.conversationId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã không hợp lệ');
    try {
      const result = await database.query(
        `UPDATE ai_conversations SET deleted_at = now()
         WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL RETURNING id`,
        [request.params.conversationId, request.authUser.id],
      );
      return result.rows.length ? response.json({ data: { deleted: true } })
        : fail(response, 404, 'NOT_FOUND', 'Không tìm thấy cuộc trò chuyện AI');
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không xóa được cuộc trò chuyện AI'); }
  });

  router.get('/ai-conversations/:conversationId/messages', async (request, response) => {
    if (!uuid.safeParse(request.params.conversationId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã không hợp lệ');
    const parsed = paging.safeParse(request.query);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Phân trang không hợp lệ');
    try {
      const owner = await database.query(
        `SELECT 1 FROM ai_conversations WHERE id = $1 AND user_id = $2
         AND deleted_at IS NULL`, [request.params.conversationId, request.authUser.id],
      );
      if (!owner.rows.length) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy cuộc trò chuyện AI');
      const { page, pageSize } = parsed.data;
      const total = await database.query(
        'SELECT count(*)::int AS count FROM ai_messages WHERE conversation_id = $1',
        [request.params.conversationId],
      );
      const result = await database.query(
        `SELECT id, role, content, status, workout_suggestion, meal_suggestion, coach_action, created_at, completed_at, failed_at
         FROM ai_messages WHERE conversation_id = $1
         ORDER BY created_at DESC, id DESC LIMIT $2 OFFSET $3`,
        [request.params.conversationId, pageSize, (page - 1) * pageSize],
      );
      // Resolve live titles, statuses, and revisions from unified weekly drafts (with legacy fallback).
      if (request.authUser.role === 'COACH') {
        const cards = result.rows.flatMap(({ coach_action: action }) =>
          action?.type === 'PLAN_RESULTS' && Array.isArray(action.results) ? action.results : []);
        if (cards.length) {
          const cardIds = cards.map((card) => card.draftId ?? card.id).filter(Boolean);
          const linked = await database.query(
            `SELECT id, weekly_draft_id FROM coach_ai_plan_results WHERE conversation_id=$1
             AND coach_id=$2 AND id=ANY($3::uuid[]) AND weekly_draft_id IS NOT NULL`,
            [request.params.conversationId, request.authUser.id, cardIds],
          );
          const links = new Map(linked.rows.map((r) => [r.id, r.weekly_draft_id]));
          for (const card of cards) {
            if (links.has(card.id)) card.draftId = links.get(card.id);
          }
          cardIds.push(...links.values());
          const weeklyDrafts = await database.query(
            `SELECT id, title, status, revision,
                    to_char(week_start, 'YYYY-MM-DD') AS week_start,
                    superseded_by_draft_id, published_plan_id, sources, health_warnings
               FROM coach_weekly_plan_drafts
              WHERE coach_id = $1 AND id = ANY($2::uuid[])`,
            [request.authUser.id, cardIds],
          );
          const published = await database.query(
            `SELECT p.metadata, a.id AS card_id FROM coach_weekly_publish_receipts p
             LEFT JOIN coach_ai_plan_results a ON a.published_id=p.published_id AND a.coach_id=p.coach_id
             WHERE p.coach_id=$1 AND (p.id=ANY($2::uuid[]) OR a.id=ANY($2::uuid[]))`,
            [request.authUser.id, cardIds],
          );
          const draftMap = new Map(weeklyDrafts.rows.map((d) => [d.id, d]));
          for (const { metadata, card_id } of published.rows) {
            draftMap.set(metadata.id, metadata);
            if (card_id) draftMap.set(card_id, metadata);
          }

          const missingIds = cardIds.filter((id) => !draftMap.has(id));
          let legacyMap = new Map();
          if (missingIds.length) {
            const legacy = await database.query(
              `SELECT id, payload->>'title' AS title, CASE WHEN proposal_meta IS NULL THEN status ELSE 'PROPOSED' END AS status, revision, published_id
                 FROM coach_ai_plan_results
                WHERE conversation_id = $1 AND coach_id = $2 AND id = ANY($3::uuid[])`,
              [request.params.conversationId, request.authUser.id, missingIds],
            );
            legacyMap = new Map(legacy.rows.map((plan) => [plan.id, plan]));
          }

          for (const card of cards) {
            const targetId = card.draftId ?? card.id;
            const d = draftMap.get(targetId);
            if (d) {
              card.draftId = d.id;
              card.title = d.title;
              card.status = d.status;
              card.revision = d.revision;
              card.weekStart = d.week_start_str ?? d.week_start;
              card.weekEnd = getWeekEnd(card.weekStart);
              card.supersededByDraftId = d.superseded_by_draft_id ?? null;
              card.publishedPlanId = d.published_plan_id ?? null;
              card.isStale = d.status === 'SUPERSEDED' || d.status === 'DISCARDED';
              card.sources = Array.isArray(d.sources) ? d.sources : (card.sources ?? []);
              card.healthWarningsCount = Array.isArray(d.health_warnings) ? d.health_warnings.length : 0;
            } else {
              const leg = legacyMap.get(targetId);
              if (leg) {
                card.title = leg.title ?? card.title;
                card.status = leg.status;
                card.revision = leg.revision;
                card.publishedPlanId = leg.published_id ?? null;
              }
            }
          }
        }
      }
      const totalItems = total.rows[0].count;
      return response.json({ data: result.rows.reverse().map((row) => ({
        id: row.id, role: row.role, content: row.content,
        status: row.status,
        workoutSuggestion: row.workout_suggestion ?? null,
        mealSuggestion: row.meal_suggestion ?? null,
        coachAction: row.coach_action ?? null,
        createdAt: row.created_at,
        completedAt: row.completed_at, failedAt: row.failed_at,
      })), pagination: { page, pageSize, totalItems,
        totalPages: Math.ceil(totalItems / pageSize) } });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được lịch sử AI'); }
  });

  router.get('/ai-conversations/:conversationId/requests/:clientRequestId', async (request, response) => {
    const { conversationId, clientRequestId } = request.params;
    if (!uuid.safeParse(conversationId).success || !uuid.safeParse(clientRequestId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã không hợp lệ');
    }
    try {
      const owner = await database.query(
        `SELECT 1 FROM ai_conversations WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL`,
        [conversationId, request.authUser.id],
      );
      if (!owner.rows.length) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy cuộc trò chuyện AI');
      const userRes = await database.query(
        `SELECT id, status, provider_request_id, created_at
         FROM ai_messages
         WHERE conversation_id = $1 AND client_request_id = $2 AND role = 'USER'`,
        [conversationId, clientRequestId],
      );
      if (!userRes.rows.length) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy yêu cầu AI');
      const row = userRes.rows[0];
      const replyRes = await database.query(
        `SELECT id, content, provider, model_name, workout_suggestion, meal_suggestion, coach_action, created_at
         FROM ai_messages WHERE reply_to_message_id = $1`,
        [row.id],
      );
      if (replyRes.rows.length) {
        return response.status(200).json({
          data: {
            requestId: row.id,
            clientRequestId,
            status: 'COMPLETED',
            reply: formatReply(replyRes.rows[0]),
          },
        });
      }
      if (row.status === 'PROCESSING') {
        const nowMs = resolveNowMs(now);
        if (isProcessingStale(row, nowMs, processingTimeoutMs)) {
          return response.status(200).json({
            data: { requestId: row.id, clientRequestId, status: 'FAILED', reply: null },
          });
        }
        return response.status(202).json({
          data: { requestId: row.id, clientRequestId, status: 'PROCESSING', reply: null },
        });
      }
      return response.status(200).json({
        data: {
          requestId: row.id,
          clientRequestId,
          status: row.status === 'COMPLETED' ? 'COMPLETED' : 'FAILED',
          reply: null,
        },
      });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kiểm tra được trạng thái yêu cầu AI');
    }
  });

  router.post('/ai-conversations/:conversationId/messages', async (request, response) => {
    if (!uuid.safeParse(request.params.conversationId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã không hợp lệ');
    const parsed = z.strictObject({
      clientRequestId: uuid,
      content: z.string().trim().min(1).max(10000),
      coachAction: z.discriminatedUnion('type', [
        z.strictObject({
          type: z.literal('START'),
          kind: z.enum(['TRAINING', 'NUTRITION', 'BOTH']).optional(),
          memberId: z.uuid().optional(),
          weekStart: z.iso.date().optional(),
        }),
        z.strictObject({
          type: z.literal('SET_KIND'),
          kind: z.enum(['TRAINING', 'NUTRITION', 'BOTH']),
          weekStart: z.iso.date().optional(),
        }),
        z.strictObject({
          type: z.literal('SELECT_STUDENT'),
          memberId: z.uuid(),
          weekStart: z.iso.date().optional(),
        }),
        z.strictObject({
          type: z.literal('SELECT_WEEK'),
          weekStart: z.iso.date(),
        }),
        z.strictObject({ type: z.literal('STOP') }),
      ]).optional(),
    }).safeParse(request.body);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Câu hỏi không hợp lệ');
    if (typeof aiResponder !== 'function' && !(request.authUser.role === 'COACH' && (aiPlanDrafter || aiNutritionDrafter))) {
      return fail(response, 503, 'SERVICE_UNAVAILABLE', 'Dịch vụ AI chưa được cấu hình');
    }
    const { content, clientRequestId } = parsed.data;
    const requestHash = createHash('sha256').update(content+(parsed.data.coachAction?JSON.stringify(parsed.data.coachAction):'')).digest('hex');

    const turnStartPerf = performance.now();
    let dbClaimMs = null;
    let contextLoadMs = null;
    let webResearchMs = null;
    let coachOrchestrationMs = null;
    let generationMs = null;
    let parseValidateMs = null;
    let dbSaveMs = null;
    let cacheHit = false;
    let fastPathHit = false;
    let webResearch = null;
    let reply = null;
    let messageId;
    let attemptToken;
    let history;
    let previousTask;
    let coachTurn;

    const sendMetrics = (outcome, statusCode) => emitTurnMetrics(onTurnMetrics, {
      role: request.authUser.role,
      outcome,
      statusCode,
      provider: reply?.provider ?? null,
      modelName: reply?.modelName ?? null,
      cacheHit,
      fastPathHit,
      webResearchStatus: webResearch?.status ?? null,
      phases: {
        dbClaimMs,
        contextLoadMs,
        webResearchMs,
        coachOrchestrationMs,
        generationMs,
        parseValidateMs,
        dbSaveMs,
      },
      totalMs: performance.now() - turnStartPerf,
    });

    const dbClaimStart = performance.now();
    const client = await database.connect().catch(() => null);
    if (!client) {
      dbClaimMs = performance.now() - dbClaimStart;
      sendMetrics('FAILED', 500);
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    }
    try {
      await client.query('BEGIN');
      const owner = await client.query(
        `SELECT id, coach_task FROM ai_conversations WHERE id = $1 AND user_id = $2
         AND deleted_at IS NULL FOR UPDATE`,
        [request.params.conversationId, request.authUser.id],
      );
      if (!owner.rows.length) {
        await client.query('ROLLBACK');
        dbClaimMs = performance.now() - dbClaimStart;
        sendMetrics('NOT_FOUND', 404);
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy cuộc trò chuyện AI');
      }
      const nowMs = resolveNowMs(now);
      attemptToken = createAttemptToken(nowMs);
      const previous = await client.query(
        `SELECT id, request_hash, status, provider_request_id, created_at
         FROM ai_messages WHERE conversation_id = $1
          AND client_request_id = $2 AND role = 'USER'`,
        [request.params.conversationId, clientRequestId],
      );
      if (previous.rows.length) {
        const row = previous.rows[0];
        messageId = row.id;
        if (row.request_hash !== requestHash) {
          await client.query('ROLLBACK');
          dbClaimMs = performance.now() - dbClaimStart;
          sendMetrics('CONFLICT', 409);
          return fail(response, 409, 'REQUEST_ID_CONFLICT', 'Mã yêu cầu đã được dùng');
        }
        const existingReply = await client.query(
          `SELECT id, content, provider, model_name, workout_suggestion, meal_suggestion, coach_action, created_at
           FROM ai_messages WHERE reply_to_message_id = $1`, [row.id],
        );
        if (existingReply.rows.length) {
          if (row.status !== 'COMPLETED') {
            await client.query(
              `UPDATE ai_messages
               SET status = 'COMPLETED', completed_at = COALESCE(completed_at, now()), failed_at = NULL
               WHERE id = $1 AND status <> 'COMPLETED'`,
              [row.id],
            );
          }
          await client.query('COMMIT');
          reply = formatReply(existingReply.rows[0]);
          dbClaimMs = performance.now() - dbClaimStart;
          sendMetrics('REPLAYED', 200);
          return response.status(200).json({
            data: { requestId: row.id, clientRequestId, status: 'COMPLETED', reply },
          });
        }
        if (row.status === 'COMPLETED') {
          await client.query('COMMIT');
          dbClaimMs = performance.now() - dbClaimStart;
          sendMetrics('REPLAYED', 200);
          return response.status(200).json({
            data: { requestId: row.id, clientRequestId, status: 'COMPLETED', reply: null },
          });
        }
        if (row.status === 'PROCESSING' && !isProcessingStale(row, nowMs, processingTimeoutMs)) {
          await client.query('COMMIT');
          dbClaimMs = performance.now() - dbClaimStart;
          sendMetrics('IN_PROGRESS', 202);
          return response.status(202).json({
            data: { requestId: row.id, clientRequestId, status: 'PROCESSING', reply: null },
          });
        }
      }
      previousTask = owner.rows[0].coach_task;
      const otherProcessing = await client.query(
        `SELECT u.id, u.provider_request_id, u.created_at,
                EXISTS (SELECT 1 FROM ai_messages a WHERE a.reply_to_message_id = u.id) AS has_reply
         FROM ai_messages u
         WHERE u.conversation_id = $1 AND u.role = 'USER'
           AND u.status = 'PROCESSING' AND u.client_request_id <> $2`,
        [request.params.conversationId, clientRequestId],
      );
      const staleWithReplyIds = [];
      const staleWithoutReplyIds = [];
      let hasFreshOtherProcessing = false;
      for (const otherRow of otherProcessing.rows) {
        if (isProcessingStale(otherRow, nowMs, processingTimeoutMs)) {
          if (otherRow.has_reply) staleWithReplyIds.push(otherRow.id);
          else staleWithoutReplyIds.push(otherRow.id);
        } else {
          hasFreshOtherProcessing = true;
        }
      }
      if (staleWithReplyIds.length) {
        await client.query(
          `UPDATE ai_messages
           SET status = 'COMPLETED', completed_at = COALESCE(completed_at, now()), failed_at = NULL
           WHERE id = ANY($1::uuid[]) AND status = 'PROCESSING'`,
          [staleWithReplyIds],
        );
      }
      if (staleWithoutReplyIds.length) {
        await client.query(
          `UPDATE ai_messages
           SET status = 'FAILED', failed_at = now()
           WHERE id = ANY($1::uuid[]) AND status = 'PROCESSING'`,
          [staleWithoutReplyIds],
        );
      }
      if (hasFreshOtherProcessing) {
        await client.query('ROLLBACK');
        dbClaimMs = performance.now() - dbClaimStart;
        sendMetrics('TURN_PROCESSING', 409);
        return fail(response, 409, 'AI_TURN_PROCESSING', 'AI đang xử lý yêu cầu trước trong hội thoại này.');
      }
      history = await loadAiHistory(client, {
        conversationId: request.params.conversationId, userId: request.authUser.id,
      });
      if (messageId) {
        await client.query(
          `UPDATE ai_messages
           SET status = 'PROCESSING', failed_at = NULL, provider_request_id = $2
           WHERE id = $1 AND status IN ('PROCESSING', 'FAILED')`,
          [messageId, attemptToken],
        );
      } else {
        messageId = randomUUID();
        await client.query(
          `INSERT INTO ai_messages
           (id, conversation_id, role, content, client_request_id,
            request_hash, status, provider_request_id)
           VALUES ($1, $2, 'USER', $3, $4, $5, 'PROCESSING', $6)`,
          [messageId, request.params.conversationId, content,
            clientRequestId, requestHash, attemptToken],
        );
      }
      await client.query(`UPDATE ai_conversations SET title = $2
        WHERE id = $1 AND title_is_custom = false AND title = 'Cuộc trò chuyện mới'
          AND (SELECT count(*) FROM ai_messages WHERE conversation_id = $1 AND role = 'USER') = 1`,
        [request.params.conversationId, Array.from(content.replace(/\s+/g,' ')).slice(0,80).join('')]);
      await client.query('COMMIT');
      dbClaimMs = performance.now() - dbClaimStart;
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      dbClaimMs = performance.now() - dbClaimStart;
      sendMetrics('FAILED', 500);
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không gửi được câu hỏi');
    } finally { client.release(); }

    const memberWebIntent = (request.authUser.role === 'MEMBER' && !parsed.data.coachAction)
      ? analyzeAiWebIntent(content, history)
      : { requested: false, blockedPersonal: false, query: null, reason: 'NO_WEB_INTENT' };
    const memberWebQuery = memberWebIntent.query;
    let context;
    if (memberWebQuery) {
      const [contextOutcome, webOutcome] = await Promise.allSettled([
        (async () => {
          const t0 = performance.now();
          try {
            return await loadAiUserContext(database, request.authUser, new Date(resolveNowMs(now)));
          } finally {
            contextLoadMs = performance.now() - t0;
          }
        })(),
        (async () => {
          const t0 = performance.now();
          try {
            return typeof aiWebSearcher === 'function'
              ? await aiWebSearcher(memberWebQuery)
              : { status: 'UNAVAILABLE', sources: [] };
          } finally {
            webResearchMs = performance.now() - t0;
          }
        })(),
      ]);
      if (contextOutcome.status === 'rejected') {
        await markAttemptFailed(database, messageId, attemptToken);
        sendMetrics('FAILED', 500);
        return fail(response, 500, 'AI_CONTEXT_ERROR', 'Không tải được hồ sơ và lịch tập cho AI, vui lòng thử lại');
      }
      context = contextOutcome.value;
      webResearch = webOutcome.status === 'fulfilled'
        ? webOutcome.value
        : { status: 'UNAVAILABLE', sources: [] };
    } else {
      const t0 = performance.now();
      try {
        context = await loadAiUserContext(database, request.authUser, new Date(resolveNowMs(now)));
      } catch {
        contextLoadMs = performance.now() - t0;
        await markAttemptFailed(database, messageId, attemptToken);
        sendMetrics('FAILED', 500);
        return fail(response, 500, 'AI_CONTEXT_ERROR', 'Không tải được hồ sơ và lịch tập cho AI, vui lòng thử lại');
      }
      contextLoadMs = performance.now() - t0;
    }

    try {
      const timedDrafter = (drafter) => (typeof drafter === 'function'
        ? async (...args) => {
            const t0 = performance.now();
            try {
              return await drafter(...args);
            } finally {
              generationMs = (generationMs ?? 0) + (performance.now() - t0);
            }
          }
        : drafter);
      const timedCoachWebSearcher = typeof aiWebSearcher === 'function'
        ? async (...args) => {
            const t0 = performance.now();
            try {
              return await aiWebSearcher(...args);
            } finally {
              webResearchMs = (webResearchMs ?? 0) + (performance.now() - t0);
            }
          }
        : aiWebSearcher;
      const tCoach = performance.now();
      try {
        coachTurn = await resolveCoachPlanTurn({
          database,
          authUser: request.authUser,
          content,
          action: parsed.data.coachAction,
          previousTask,
          aiPlanDrafter: timedDrafter(aiPlanDrafter),
          aiNutritionDrafter: timedDrafter(aiNutritionDrafter),
          aiWebSearcher: timedCoachWebSearcher,
        });
        if (coachTurn) coachOrchestrationMs = performance.now() - tCoach;
      } catch (error) {
        coachOrchestrationMs = performance.now() - tCoach;
        throw error;
      }
      if (coachTurn) {
        const tParse = performance.now();
        try {
          reply = replySchema.parse(coachTurn.reply);
        } finally {
          parseValidateMs = performance.now() - tParse;
        }
      } else {
        const webIntent = request.authUser.role === 'MEMBER' && !parsed.data.coachAction
          ? memberWebIntent
          : analyzeAiWebIntent(content, history);
        const webQuery = webIntent.query;
        if (webQuery && !memberWebQuery) {
          const tWeb = performance.now();
          try {
            webResearch = typeof aiWebSearcher === 'function'
              ? await aiWebSearcher(webQuery)
              : { status: 'UNAVAILABLE', sources: [] };
          } catch {
            webResearch = { status: 'UNAVAILABLE', sources: [] };
          } finally {
            webResearchMs = performance.now() - tWeb;
          }
        } else if (webIntent.requested && !webQuery && webIntent.reason === 'TOPIC_UNSPECIFIED') {
          webResearch = { status: 'UNSPECIFIED_TOPIC', sources: [] };
        }
        const fastReply = (webQuery || webIntent.requested) ? null : scheduledWorkoutReply({ content, context, role: request.authUser.role }) ?? tryFastPathAiReply({
          content,
          context,
          history,
          role: request.authUser.role,
        });
        if (fastReply) {
          fastPathHit = true;
          const tParse = performance.now();
          try {
            reply = replySchema.parse(fastReply);
          } finally {
            parseValidateMs = performance.now() - tParse;
          }
        } else {
          const cacheKey = (webQuery || webIntent.requested) ? null : buildAiCacheKey({
            userId: request.authUser.id,
            content,
            today: context.today,
            historyLength: history.length,
            context,
          });
          const cached = getCachedAiReply(cacheKey, resolveNowMs(now));
          if (cached) {
            cacheHit = true;
            reply = cached;
          } else {
            let enrichedContext = request.authUser.role === 'MEMBER'
              ? { ...context, matchedPlaybook: selectCompactPlaybookContext(context, content) }
              : context;
            if (webResearch) enrichedContext = { ...enrichedContext, webResearch };
            const tGen = performance.now();
            let rawReply;
            try {
              rawReply = await aiResponder({
                content,
                history,
                context: enrichedContext,
                conversationId: request.params.conversationId,
                userId: request.authUser.id,
              });
            } finally {
              generationMs = performance.now() - tGen;
            }
            const tParse = performance.now();
            try {
              const fallbackWorkout = !webQuery && ['GYM', 'MIXED'].includes(rawReply?.safetyCategory)
                ? ensureWorkoutSuggestionIfApplicable({
                    content: rawReply.content,
                    question: content,
                    context,
                    history,
                    role: request.authUser.role,
                    existing: rawReply.workoutSuggestion,
                  })
                : null;
              const fallbackMeal = !webQuery && ['GYM', 'MIXED'].includes(rawReply?.safetyCategory)
                ? ensureMealSuggestionIfApplicable({
                    content: rawReply.content,
                    question: content,
                    context,
                    history,
                    role: request.authUser.role,
                    existing: rawReply.mealSuggestion,
                  })
                : null;
              reply = replySchema.parse(formatAiWebReply({
                ...rawReply,
                workoutSuggestion: fallbackWorkout ?? rawReply?.workoutSuggestion ?? null,
                mealSuggestion: fallbackMeal ?? rawReply?.mealSuggestion ?? null,
              }, webResearch));
              setCachedAiReply(cacheKey, reply, resolveNowMs(now));
            } finally {
              parseValidateMs = performance.now() - tParse;
            }
          }
        }
      }
      reply = guardMemberNutritionReply({ reply, question: content, context, history });
    } catch (error) {
      await markAttemptFailed(database, messageId, attemptToken);
      if (error?.apiCode) {
        sendMetrics('FAILED', error.status);
        return fail(response, error.status, error.apiCode, error.message);
      }
      if (error?.status === 429) {
        sendMetrics('FAILED', 429);
        return fail(response, 429, 'AI_RATE_LIMITED', 'AI đã đạt giới hạn lượt dùng, vui lòng đợi rồi thử lại');
      }
      if (isTransientAiError(error)) {
        sendMetrics('FAILED', 503);
        return fail(response, 503, 'AI_TEMPORARILY_UNAVAILABLE', 'AI đang quá tải hoặc phản hồi chậm sau các lần thử tự động. Vui lòng thử lại câu hỏi.');
      }
      sendMetrics('FAILED', 502);
      return fail(response, 502, 'AI_PROVIDER_ERROR', 'Dịch vụ AI không trả được câu trả lời hợp lệ');
    }

    const dbSaveStart = performance.now();
    const saving = await database.connect().catch(() => null);
    if (!saving) {
      dbSaveMs = performance.now() - dbSaveStart;
      await markAttemptFailed(database, messageId, attemptToken);
      sendMetrics('FAILED', 500);
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    }
    try {
      await saving.query('BEGIN');
      const liveOwner = await saving.query('SELECT id FROM ai_conversations WHERE id=$1 AND user_id=$2 AND deleted_at IS NULL FOR UPDATE', [request.params.conversationId, request.authUser.id]);
      if (!liveOwner.rows.length) throw Object.assign(new Error('Hội thoại đã bị xóa.'), { status: 404, apiCode: 'NOT_FOUND' });
      const fence = await saving.query(
        `UPDATE ai_messages SET status = 'COMPLETED', completed_at = now()
         WHERE id = $1 AND status = 'PROCESSING' AND provider_request_id = $2
         RETURNING id`,
        [messageId, attemptToken],
      );
      if (fence.rowCount === 0) {
        await saving.query('ROLLBACK');
        const existingReply = await saving.query(
          `SELECT id, content, provider, model_name, workout_suggestion, meal_suggestion, coach_action, created_at
           FROM ai_messages WHERE reply_to_message_id = $1`,
          [messageId],
        );
        dbSaveMs = performance.now() - dbSaveStart;
        if (existingReply.rows.length) {
          const formatted = formatReply(existingReply.rows[0]);
          reply = formatted;
          sendMetrics('LEASE_LOST_COMPLETED', 200);
          return response.status(200).json({
            data: { requestId: messageId, clientRequestId, status: 'COMPLETED', reply: formatted },
          });
        }
        sendMetrics('LEASE_LOST_PROCESSING', 202);
        return response.status(202).json({
          data: { requestId: messageId, clientRequestId, status: 'PROCESSING', reply: null },
        });
      }
      if (coachTurn) {
        for (const item of coachTurn.results) {
          const { baselineDraftId, baselineRevision, baselinePublishedId, sources, healthWarnings } = item;
          await saving.query(
            `INSERT INTO coach_ai_plan_results
             (id, conversation_id, coach_id, member_id, relationship_id, kind, week_start, payload, summary, proposal_meta)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
            [item.id, request.params.conversationId, request.authUser.id, item.memberId,
              item.relationshipId, item.kind, item.weekStart, item.payload, item.summary,
              { baselineDraftId, baselineRevision, baselinePublishedId, sources, healthWarnings }],
          );
        }
        await saving.query('UPDATE ai_conversations SET coach_task = $2::jsonb WHERE id = $1', [
          request.params.conversationId,
          JSON.stringify(coachTurn.task),
        ]);
      }
      const replyId = randomUUID();
      const result = await saving.query(
        `INSERT INTO ai_messages
         (id, conversation_id, role, content, status, provider,
          model_name, provider_request_id, input_tokens, output_tokens,
          safety_category, workout_suggestion, meal_suggestion, reply_to_message_id, completed_at, coach_action)
         VALUES ($1, $2, 'ASSISTANT', $3, 'COMPLETED', $4, $5,
                 $6, $7, $8, $9, $10::jsonb, $11::jsonb, $12, now(), $13::jsonb) RETURNING *`,
        [replyId, request.params.conversationId, reply.content,
          reply.provider, reply.modelName, reply.providerRequestId ?? null,
          reply.inputTokens ?? null, reply.outputTokens ?? null,
          reply.safetyCategory ?? null,
          reply.workoutSuggestion ? JSON.stringify(reply.workoutSuggestion) : null,
          reply.mealSuggestion ? JSON.stringify(reply.mealSuggestion) : null,
          messageId, reply.coachAction ? JSON.stringify(reply.coachAction) : null],
      );
      await saving.query(
        'UPDATE ai_conversations SET updated_at = now() WHERE id = $1',
        [request.params.conversationId],
      );
      await saving.query('COMMIT');
      dbSaveMs = performance.now() - dbSaveStart;
      sendMetrics('COMPLETED', 201);
      return response.status(201).json({
        data: {
          requestId: messageId,
          clientRequestId,
          status: 'COMPLETED',
          reply: formatReply(result.rows[0]),
        },
      });
    } catch (error) {
      await saving.query('ROLLBACK').catch(() => {});
      dbSaveMs = performance.now() - dbSaveStart;
      await markAttemptFailed(database, messageId, attemptToken);
      if (error.apiCode) {
        sendMetrics('FAILED', error.status);
        return fail(response, error.status, error.apiCode, error.message);
      }
      sendMetrics('FAILED', 500);
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không lưu được câu trả lời AI');
    } finally { saving.release(); }
  });
  return router;
}
