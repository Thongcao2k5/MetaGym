import { createHash, randomUUID } from 'node:crypto';

import { Router } from 'express';
import { z } from 'zod';

import { createAuthentication } from '../users/users.routes.js';
import { loadAiHistory, loadAiUserContext } from './ai-context.js';
import {
  buildAiCacheKey,
  ensureMealSuggestionIfApplicable,
  ensureWorkoutSuggestionIfApplicable,
  getCachedAiReply,
  selectCompactPlaybookContext,
  setCachedAiReply,
  tryFastPathAiReply,
} from './ai-playbooks.js';

const uuid = z.uuid();
const paging = z.strictObject({
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(100).default(20),
});
const title = z.string().trim().min(1).max(150);

function fail(response, status, code, message) {
  return response.status(status).json({ error: { code, message, details: {} } });
}

function view(row) {
  return { id: row.id, title: row.title,
    createdAt: row.created_at, updatedAt: row.updated_at };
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
  provider: z.string().trim().min(1).max(50),
  modelName: z.string().trim().min(1).max(100),
  providerRequestId: z.string().trim().max(150).nullable().optional(),
  inputTokens: z.number().int().min(0).nullable().optional(),
  outputTokens: z.number().int().min(0).nullable().optional(),
  safetyCategory: z.string().trim().max(50).nullable().optional(),
  workoutSuggestion: workoutSuggestionSchema.nullable().optional(),
  mealSuggestion: mealSuggestionSchema.nullable().optional(),
});

export function createAiConversationsRouter({ database, jwtSecret, aiResponder }) {
  const router = Router();
  router.use(createAuthentication({ database, jwtSecret }));
  router.use('/ai-conversations', (request, response, next) =>
    ['MEMBER', 'COACH'].includes(request.authUser.role) ? next()
      : fail(response, 403, 'FORBIDDEN', 'Chỉ Member và Coach được dùng AI'));

  router.get('/ai-conversations', async (request, response) => {
    const parsed = paging.safeParse(request.query);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Phân trang không hợp lệ');
    const { page, pageSize } = parsed.data;
    try {
      const total = await database.query(
        `SELECT count(*)::int AS count FROM ai_conversations
         WHERE user_id = $1 AND deleted_at IS NULL`, [request.authUser.id],
      );
      const result = await database.query(
        `SELECT * FROM ai_conversations WHERE user_id = $1 AND deleted_at IS NULL
         ORDER BY updated_at DESC, id DESC LIMIT $2 OFFSET $3`,
        [request.authUser.id, pageSize, (page - 1) * pageSize],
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
        `INSERT INTO ai_conversations (id, user_id, title)
         VALUES ($1, $2, $3) RETURNING *`,
        [randomUUID(), request.authUser.id,
          parsed.data.title ?? 'Cuộc trò chuyện mới'],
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
        `UPDATE ai_conversations SET title = $1 WHERE id = $2 AND user_id = $3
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
        `SELECT id, role, content, status, workout_suggestion, meal_suggestion, created_at, completed_at, failed_at
         FROM ai_messages WHERE conversation_id = $1
         ORDER BY created_at, id LIMIT $2 OFFSET $3`,
        [request.params.conversationId, pageSize, (page - 1) * pageSize],
      );
      const totalItems = total.rows[0].count;
      return response.json({ data: result.rows.map((row) => ({
        id: row.id, role: row.role, content: row.content,
        status: row.status,
        workoutSuggestion: row.workout_suggestion ?? null,
        mealSuggestion: row.meal_suggestion ?? null,
        createdAt: row.created_at,
        completedAt: row.completed_at, failedAt: row.failed_at,
      })), pagination: { page, pageSize, totalItems,
        totalPages: Math.ceil(totalItems / pageSize) } });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được lịch sử AI'); }
  });

  router.post('/ai-conversations/:conversationId/messages', async (request, response) => {
    if (!uuid.safeParse(request.params.conversationId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã không hợp lệ');
    const parsed = z.strictObject({
      clientRequestId: uuid,
      content: z.string().trim().min(1).max(10000),
    }).safeParse(request.body);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Câu hỏi không hợp lệ');
    if (typeof aiResponder !== 'function') {
      return fail(response, 503, 'SERVICE_UNAVAILABLE', 'Dịch vụ AI chưa được cấu hình');
    }
    const { content, clientRequestId } = parsed.data;
    const requestHash = createHash('sha256').update(content).digest('hex');
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    let messageId;
    let history;
    try {
      await client.query('BEGIN');
      const owner = await client.query(
        `SELECT id FROM ai_conversations WHERE id = $1 AND user_id = $2
         AND deleted_at IS NULL FOR UPDATE`,
        [request.params.conversationId, request.authUser.id],
      );
      if (!owner.rows.length) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy cuộc trò chuyện AI');
      }
      const previous = await client.query(
        `SELECT * FROM ai_messages WHERE conversation_id = $1
         AND client_request_id = $2 AND role = 'USER'`,
        [request.params.conversationId, clientRequestId],
      );
      if (previous.rows.length) {
        const row = previous.rows[0];
        if (row.request_hash !== requestHash) {
          await client.query('ROLLBACK');
          return fail(response, 409, 'REQUEST_ID_CONFLICT', 'Mã yêu cầu đã được dùng');
        }
        if (row.status !== 'FAILED') {
          const reply = await client.query(
            `SELECT id, content, provider, model_name, workout_suggestion, meal_suggestion, created_at
             FROM ai_messages WHERE reply_to_message_id = $1`, [row.id],
          );
          await client.query('COMMIT');
          return response.status(reply.rows.length ? 200 : 202).json({ data: {
            requestId: row.id, status: row.status,
            reply: reply.rows.length ? {
              id: reply.rows[0].id, content: reply.rows[0].content,
              provider: reply.rows[0].provider,
              modelName: reply.rows[0].model_name,
              workoutSuggestion: reply.rows[0].workout_suggestion ?? null,
              mealSuggestion: reply.rows[0].meal_suggestion ?? null,
              createdAt: reply.rows[0].created_at,
            } : null,
          } });
        }
        messageId = row.id;
      }
      history = await loadAiHistory(client, {
        conversationId: request.params.conversationId, userId: request.authUser.id,
      });
      if (messageId) {
        await client.query(
          `UPDATE ai_messages SET status = 'PROCESSING', failed_at = NULL
           WHERE id = $1 AND status = 'FAILED'`, [messageId],
        );
      } else {
        messageId = randomUUID();
        await client.query(
          `INSERT INTO ai_messages
           (id, conversation_id, role, content, client_request_id,
            request_hash, status)
           VALUES ($1, $2, 'USER', $3, $4, $5, 'PROCESSING')`,
          [messageId, request.params.conversationId, content,
            clientRequestId, requestHash],
        );
      }
      await client.query('COMMIT');
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không gửi được câu hỏi');
    } finally { client.release(); }

    let context;
    try {
      context = await loadAiUserContext(database, request.authUser);
    } catch {
      await database.query(
        `UPDATE ai_messages SET status = 'FAILED', failed_at = now()
         WHERE id = $1 AND status = 'PROCESSING'`, [messageId],
      ).catch(() => {});
      return fail(response, 500, 'AI_CONTEXT_ERROR', 'Không tải được hồ sơ và lịch tập cho AI, vui lòng thử lại');
    }
    let reply;
    try {
      const fastReply = tryFastPathAiReply({
        content,
        context,
        role: request.authUser.role,
      });
      if (fastReply) {
        reply = replySchema.parse(fastReply);
      } else {
        const cacheKey = buildAiCacheKey({
          userId: request.authUser.id,
          content,
          today: context.today,
          historyLength: history.length,
        });
        const cached = getCachedAiReply(cacheKey);
        if (cached) {
          reply = cached;
        } else {
          const enrichedContext = request.authUser.role === 'MEMBER'
            ? { ...context, matchedPlaybook: selectCompactPlaybookContext(context, content) }
            : context;
          const rawReply = await aiResponder({
            content,
            history,
            context: enrichedContext,
            conversationId: request.params.conversationId,
            userId: request.authUser.id,
          });
          const fallbackWorkout = ['GYM', 'MIXED'].includes(rawReply?.safetyCategory)
            ? ensureWorkoutSuggestionIfApplicable({
                content: rawReply.content,
                question: content,
                context,
                role: request.authUser.role,
                existing: rawReply.workoutSuggestion,
              })
            : null;
          const fallbackMeal = ['GYM', 'MIXED'].includes(rawReply?.safetyCategory)
            ? ensureMealSuggestionIfApplicable({
                content: rawReply.content,
                question: content,
                context,
                role: request.authUser.role,
                existing: rawReply.mealSuggestion,
              })
            : null;
          reply = replySchema.parse({
            ...rawReply,
            workoutSuggestion: fallbackWorkout ?? rawReply?.workoutSuggestion ?? null,
            mealSuggestion: fallbackMeal ?? rawReply?.mealSuggestion ?? null,
          });
          setCachedAiReply(cacheKey, reply);
        }
      }
    } catch (error) {
      await database.query(
        `UPDATE ai_messages SET status = 'FAILED', failed_at = now()
         WHERE id = $1 AND status = 'PROCESSING'`, [messageId],
      ).catch(() => {});
      if (error?.status === 429) {
        return fail(response, 429, 'AI_RATE_LIMITED', 'AI đã đạt giới hạn lượt dùng, vui lòng đợi rồi thử lại');
      }
      return fail(response, 502, 'AI_PROVIDER_ERROR', 'Dịch vụ AI không trả được câu trả lời hợp lệ');
    }
    const saving = await database.connect().catch(() => null);
    if (!saving) {
      await database.query(
        `UPDATE ai_messages SET status = 'FAILED', failed_at = now()
         WHERE id = $1 AND status = 'PROCESSING'`, [messageId],
      ).catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    }
    try {
      await saving.query('BEGIN');
      const replyId = randomUUID();
      const result = await saving.query(
        `INSERT INTO ai_messages
         (id, conversation_id, role, content, status, provider,
          model_name, provider_request_id, input_tokens, output_tokens,
          safety_category, workout_suggestion, meal_suggestion, reply_to_message_id, completed_at)
         VALUES ($1, $2, 'ASSISTANT', $3, 'COMPLETED', $4, $5,
                 $6, $7, $8, $9, $10::jsonb, $11::jsonb, $12, now()) RETURNING *`,
        [replyId, request.params.conversationId, reply.content,
          reply.provider, reply.modelName, reply.providerRequestId ?? null,
          reply.inputTokens ?? null, reply.outputTokens ?? null,
          reply.safetyCategory ?? null,
          reply.workoutSuggestion ? JSON.stringify(reply.workoutSuggestion) : null,
          reply.mealSuggestion ? JSON.stringify(reply.mealSuggestion) : null,
          messageId],
      );
      await saving.query(
        `UPDATE ai_messages SET status = 'COMPLETED', completed_at = now()
         WHERE id = $1 AND status = 'PROCESSING'`, [messageId],
      );
      await saving.query(
        'UPDATE ai_conversations SET updated_at = now() WHERE id = $1',
        [request.params.conversationId],
      );
      await saving.query('COMMIT');
      return response.status(201).json({ data: {
        requestId: messageId, status: 'COMPLETED', reply: {
          id: result.rows[0].id, content: result.rows[0].content,
          provider: result.rows[0].provider,
          modelName: result.rows[0].model_name,
          workoutSuggestion: result.rows[0].workout_suggestion ?? null,
          mealSuggestion: result.rows[0].meal_suggestion ?? null,
          createdAt: result.rows[0].created_at,
        },
      } });
    } catch {
      await saving.query('ROLLBACK').catch(() => {});
      await database.query(
        `UPDATE ai_messages SET status = 'FAILED', failed_at = now()
         WHERE id = $1 AND status = 'PROCESSING'`, [messageId],
      ).catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không lưu được câu trả lời AI');
    } finally { saving.release(); }
  });
  return router;
}
