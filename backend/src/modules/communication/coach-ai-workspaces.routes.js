import { Router } from 'express';
import { z } from 'zod';

import { createAuthentication } from '../users/users.routes.js';
import { WeeklyPlanDateError, getWeekEnd } from '../training/weekly-plan-dates.js';
import {
  WeeklyPlanServiceError,
  formatWeeklyDraftRow,
  getWeeklyDraftById,
  loadPublicationReceipt,
  saveWeeklyDraft,
} from '../training/weekly-plan-draft.service.js';
import { publishWeeklyDraft } from '../training/weekly-plan-publish.service.js';
import { workflowError } from './coach-ai-conversation.js';

const version = z.strictObject({
  revision: z.number().int().positive(),
  idempotencyKey: z.string().trim().min(1).max(128).optional(),
});

function formatWorkspaceDraftView(draft, memberName) {
  return {
    id: draft.id,
    draftId: draft.id,
    memberId: draft.memberId,
    memberName: memberName ?? '',
    kind: draft.kind,
    weekStart: draft.weekStart,
    weekEnd: draft.weekEnd,
    source: draft.source,
    status: draft.status,
    title: draft.title,
    payload: draft.payload,
    summary: draft.summary,
    sources: draft.sources ?? [],
    healthWarnings: draft.healthWarnings ?? [],
    revision: draft.revision,
    publishedId: draft.publishedPlanId ?? null,
    supersededByDraftId: draft.supersededByDraftId ?? null,
    updatedAt: draft.updatedAt,
  };
}

function formatLegacyResultView(row) {
  return {
    id: row.id,
    memberId: row.member_id,
    memberName: row.member_name,
    kind: row.kind,
    status: row.status,
    payload: row.payload,
    summary: row.summary,
    revision: row.revision,
    publishedId: row.published_id,
    updatedAt: row.updated_at,
    legacyReadOnly: true,
  };
}

export function createCoachAiWorkspacesRouter({ database, jwtSecret, realtime, fcm }) {
  const router = Router();
  router.use(
    '/coach/ai-plans',
    createAuthentication({ database, jwtSecret }),
    (req, res, next) =>
      req.authUser.role === 'COACH'
        ? next()
        : res.status(403).json({
            error: {
              code: 'FORBIDDEN',
              message: 'Chỉ Coach được quản lý bản nháp giáo án.',
              details: {},
            },
          }),
  );

  const failure = (res, error) => {
    if (error instanceof WeeklyPlanServiceError || error instanceof WeeklyPlanDateError) {
      return res.status(error.status).json({
        error: {
          code: error.code,
          message: error.message,
          details: error.details ?? {},
        },
      });
    }
    return res.status(error instanceof z.ZodError ? 422 : (error.status ?? 500)).json({
      error: {
        code:
          error instanceof z.ZodError
            ? 'VALIDATION_ERROR'
            : (error.apiCode ?? 'INTERNAL_SERVER_ERROR'),
        message:
          error instanceof z.ZodError
            ? 'Nội dung giáo án không hợp lệ.'
            : error.apiCode
              ? error.message
              : 'Không xử lý được giáo án. Hãy thử lại.',
        details: error.details ?? {},
      },
    });
  };

  router.get('/coach/ai-plans', async (req, res) => {
    if (!z.uuid().safeParse(req.query.memberId).success) {
      return failure(res, workflowError(422, 'VALIDATION_ERROR', 'Chọn học viên.'));
    }
    try {
      const rows = await database.query(
        `SELECT d.*, to_char(d.week_start, 'YYYY-MM-DD') AS week_start_str,
                u.full_name AS member_name
           FROM coach_weekly_plan_drafts d
           JOIN users u ON u.id = d.member_id
           JOIN coach_relationships r ON r.id = d.relationship_id AND r.status = 'ACTIVE'
          WHERE d.coach_id = $1 AND d.member_id = $2 AND d.status = 'OPEN'
          ORDER BY d.updated_at DESC
          LIMIT 100`,
        [req.authUser.id, req.query.memberId],
      );
      return res.json({
        data: rows.rows.map((r) => formatWorkspaceDraftView(formatWeeklyDraftRow(r), r.member_name)),
      });
    } catch (e) {
      return failure(res, e);
    }
  });

  router.get('/coach/ai-plans/:id', async (req, res) => {
    if (!z.uuid().safeParse(req.params.id).success) {
      return failure(res, workflowError(422, 'VALIDATION_ERROR', 'Mã giáo án không hợp lệ.'));
    }
    try {
      const draftRow = await database.query(
        `SELECT id FROM coach_weekly_plan_drafts WHERE id = $1 AND coach_id = $2`,
        [req.params.id, req.authUser.id],
      );
      if (draftRow.rows.length) {
        const loaded = await getWeeklyDraftById({
          database,
          coachId: req.authUser.id,
          draftId: req.params.id,
        });
        if (loaded.relationshipStatus !== 'ACTIVE') {
          return failure(res, workflowError(403, 'RELATIONSHIP_REQUIRED', 'Quan hệ phụ trách không còn hoạt động.'));
        }
        return res.json({
          data: formatWorkspaceDraftView(loaded.draft, loaded.member?.fullName),
        });
      }

      const receipt = await loadPublicationReceipt(database, req.authUser.id, req.params.id);
      if (receipt) {
        if (receipt.relationshipStatus !== 'ACTIVE') throw workflowError(403, 'RELATIONSHIP_REQUIRED', 'Quan hệ phụ trách không còn hoạt động.');
        return res.json({ data: formatWorkspaceDraftView(receipt.draft, receipt.memberName) });
      }
      // A saved suggestion follows its draft. Historical cards remain read-only.
      const legacy = await database.query(
        `SELECT a.*, to_char(a.week_start,'YYYY-MM-DD') AS monday, u.full_name AS member_name, r.status AS rel_status
           FROM coach_ai_plan_results a
           JOIN users u ON u.id = a.member_id
           JOIN coach_relationships r ON r.id = a.relationship_id
          LEFT JOIN ai_conversations ac ON ac.id = a.conversation_id
          WHERE a.id = $1 AND a.coach_id = $2 AND ac.deleted_at IS NULL`,
        [req.params.id, req.authUser.id],
      );
      if (!legacy.rows.length) {
        return failure(res, workflowError(404, 'NOT_FOUND', 'Không tìm thấy giáo án.'));
      }
      if (legacy.rows[0].rel_status !== 'ACTIVE') {
        return failure(res, workflowError(403, 'RELATIONSHIP_REQUIRED', 'Quan hệ phụ trách không còn hoạt động.'));
      }
      const row = legacy.rows[0];
      if (row.status === 'SENT' && row.published_id) {
        const sent = await database.query('SELECT id FROM coach_weekly_publish_receipts WHERE published_id=$1 AND coach_id=$2', [row.published_id, req.authUser.id]);
        if (sent.rows.length) {
          const item = await loadPublicationReceipt(database, req.authUser.id, sent.rows[0].id);
          if (item) return res.json({ data: formatWorkspaceDraftView(item.draft, row.member_name) });
        }
        return res.json({ data: formatLegacyResultView(row) });
      }
      if (row.weekly_draft_id) {
        const loaded = await getWeeklyDraftById({ database, coachId: req.authUser.id, draftId: row.weekly_draft_id });
        return res.json({ data: formatWorkspaceDraftView(loaded.draft, row.member_name) });
      }
      if (row.proposal_meta) {
        return res.json({ data: {
          ...formatLegacyResultView(row), legacyReadOnly: false, status: 'PROPOSED',
          source: 'AI', weekStart: row.monday, weekEnd: getWeekEnd(row.monday),
          sources: row.proposal_meta.sources, healthWarnings: row.proposal_meta.healthWarnings,
          hasExistingDraft: Boolean(row.proposal_meta.baselineDraftId),
        } });
      }
      return res.json({ data: formatLegacyResultView(row) });
    } catch (e) {
      return failure(res, e);
    }
  });

  router.post('/coach/ai-plans/:id/save-draft', async (req, res) => {
    let client;
    try {
      const id = z.uuid().parse(req.params.id);
      const input = version.extend({ replaceExisting: z.boolean().default(false) }).parse(req.body);
      const coachId = req.authUser.id;
      client = await database.connect();
      await client.query('BEGIN');
      const { rows: [row] } = await client.query(
        `SELECT a.*, to_char(a.week_start,'YYYY-MM-DD') AS monday, u.full_name AS member_name
         FROM coach_ai_plan_results a JOIN users u ON u.id=a.member_id
         JOIN coach_relationships r ON r.id=a.relationship_id AND r.status='ACTIVE'
         JOIN ai_conversations ac ON ac.id=a.conversation_id AND ac.deleted_at IS NULL
         WHERE a.id=$1 AND a.coach_id=$2 AND a.proposal_meta IS NOT NULL FOR UPDATE OF a`,
        [id, coachId],
      );
      if (!row) throw workflowError(404, 'NOT_FOUND', 'Không tìm thấy đề xuất.');
      if (row.status === 'SENT') throw workflowError(409, 'ALREADY_PUBLISHED', 'Đề xuất đã được gửi.');
      const meta = row.proposal_meta;
      if (row.revision !== input.revision) throw workflowError(409, 'DRAFT_CONFLICT', 'Hãy tải lại đề xuất.');
      if (!row.weekly_draft_id) {
        if (meta.baselineDraftId && !input.replaceExisting) {
          throw workflowError(409, 'REPLACE_REQUIRED', 'Cần xác nhận thay thế bản nháp hiện tại.');
        }
        const saved = await saveWeeklyDraft({
          database, client, coachId, memberId: row.member_id, kind: row.kind, weekStart: row.monday,
          source: 'AI', payload: row.payload, summary: row.summary, sources: meta.sources,
          conversationId: row.conversation_id, expectedDraftId: meta.baselineDraftId,
          expectedRevision: meta.baselineRevision, baselinePublishedId: meta.baselinePublishedId,
          replaceExisting: Boolean(meta.baselineDraftId),
        });
        row.weekly_draft_id = saved.draft.id;
        await client.query('UPDATE coach_ai_plan_results SET weekly_draft_id=$2, updated_at=now() WHERE id=$1',
          [id, saved.draft.id]);
      }
      await client.query('COMMIT');
      client.release();
      client = null;
      const loaded = await getWeeklyDraftById({ database, coachId, draftId: row.weekly_draft_id });
      return res.json({ data: formatWorkspaceDraftView(loaded.draft, row.member_name) });
    } catch (e) {
      if (client) await client.query('ROLLBACK');
      return failure(res, e);
    } finally {
      client?.release();
    }
  });

  router.post('/coach/ai-plans/:id/applications', (_req, res) =>
    res.status(410).json({
      error: {
        code: 'LEGACY_APPLY_STEP_RETIRED',
        message: 'Mở đề xuất và chọn Lưu vào bản nháp.',
        details: {},
      },
    }));

  router.post('/coach/ai-plans/:id/edits', async (req, res) => {
    if (!z.uuid().safeParse(req.params.id).success) {
      return failure(res, workflowError(422, 'VALIDATION_ERROR', 'Mã giáo án không hợp lệ.'));
    }
    const parsed = version.extend({ payload: z.record(z.string(), z.unknown()) }).safeParse(req.body);
    if (!parsed.success) return failure(res, parsed.error);

    try {
      const existing = await database.query(
        `SELECT d.*, to_char(d.week_start, 'YYYY-MM-DD') AS week_start_str,
                u.full_name AS member_name
           FROM coach_weekly_plan_drafts d
           JOIN users u ON u.id = d.member_id
          WHERE d.id = $1 AND d.coach_id = $2`,
        [req.params.id, req.authUser.id],
      );
      if (!existing.rows.length) {
        if (await loadPublicationReceipt(database, req.authUser.id, req.params.id)) {
          throw workflowError(409, 'ALREADY_PUBLISHED', 'Giáo án này đã được gửi.');
        }
        return failure(res, workflowError(404, 'NOT_FOUND', 'Không tìm thấy bản nháp.'));
      }
      const row = existing.rows[0];
      if (row.status === 'SUPERSEDED') {
        return failure(res, workflowError(409, 'DRAFT_SUPERSEDED', 'Bản nháp này đã bị thay thế bởi bản mới hơn.'));
      }
      if (row.status === 'PUBLISHED') {
        return failure(res, workflowError(409, 'ALREADY_PUBLISHED', 'Bản nháp này đã được gửi cho học viên.'));
      }
      if (row.status !== 'OPEN') {
        return failure(res, workflowError(409, 'DRAFT_CLOSED', 'Bản nháp này không còn hiệu lực.'));
      }

      const rawPayload = parsed.data.payload;
      const sanitizedPayload =
        row.kind === 'TRAINING'
          ? {
              title: rawPayload.title,
              goal: rawPayload.goal ?? null,
              aiReviewNotes: rawPayload.aiReviewNotes ?? null,
              days: Array.isArray(rawPayload.days)
                ? rawPayload.days.map((d) => {
                    if (!d || typeof d !== 'object' || Array.isArray(d)) return d;
                    if (Array.isArray(d.meals) && d.meals.length > 0) {
                      throw workflowError(
                        422,
                        'VALIDATION_ERROR',
                        'Bài tập không hợp lệ; thực đơn cần soạn trong giáo án dinh dưỡng riêng.',
                      );
                    }
                    const { startDate, endDate, ...rest } = d;
                    return {
                      ...rest,
                      exercises: Array.isArray(d.exercises)
                        ? d.exercises.map((e) => (e && typeof e === 'object' ? (({ exerciseName, ...ex }) => ex)(e) : e))
                        : d.exercises,
                    };
                  })
                : rawPayload.days,
            }
          : {
              title: rawPayload.title,
              notes: rawPayload.notes ?? '',
              items: Array.isArray(rawPayload.items)
                ? rawPayload.items.map((i) =>
                    i && typeof i === 'object' ? (({ foodName, kcalPer100g, kcal, ...item }) => item)(i) : i,
                  )
                : rawPayload.items,
            };

      const saved = await saveWeeklyDraft({
        database,
        coachId: req.authUser.id,
        memberId: row.member_id,
        kind: row.kind,
        weekStart: row.week_start_str,
        payload: sanitizedPayload,
        source: 'MANUAL',
        expectedDraftId: row.id,
        expectedRevision: parsed.data.revision,
      });

      return res.json({ data: formatWorkspaceDraftView(saved.draft, row.member_name) });
    } catch (e) {
      return failure(res, e);
    }
  });

  router.post('/coach/ai-plans/:id/send', async (req, res) => {
    if (!z.uuid().safeParse(req.params.id).success) {
      return failure(res, workflowError(422, 'VALIDATION_ERROR', 'Mã giáo án không hợp lệ.'));
    }
    const parsed = version.safeParse(req.body);
    if (!parsed.success) return failure(res, parsed.error);

    try {
      const existing = await database.query(
        `SELECT d.id, d.member_id, u.full_name AS member_name
           FROM coach_weekly_plan_drafts d
           JOIN users u ON u.id = d.member_id
          WHERE d.id = $1 AND d.coach_id = $2
          UNION ALL SELECT p.id, p.member_id, u.full_name FROM coach_weekly_publish_receipts p
          JOIN users u ON u.id=p.member_id WHERE p.id=$1 AND p.coach_id=$2`,
        [req.params.id, req.authUser.id],
      );
      if (!existing.rows.length) {
        return failure(res, workflowError(404, 'NOT_FOUND', 'Không tìm thấy bản nháp để gửi.'));
      }
      const idempotencyKey =
        parsed.data.idempotencyKey ?? `ai_ws:${req.params.id}:r${parsed.data.revision}`;

      const result = await publishWeeklyDraft({
        database,
        coachId: req.authUser.id,
        draftId: req.params.id,
        expectedRevision: parsed.data.revision,
        idempotencyKey,
        realtime,
        fcm,
      });

      return res.json({
        data: formatWorkspaceDraftView(result.draft, existing.rows[0].member_name),
      });
    } catch (e) {
      return failure(res, e);
    }
  });

  return router;
}
