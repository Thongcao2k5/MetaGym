import { Router } from 'express';
import { z } from 'zod';

import { createAuthentication } from '../users/users.routes.js';
import { WeeklyPlanDateError } from './weekly-plan-dates.js';
import {
  WeeklyPlanServiceError,
  copyPreviousWeekToDraft,
  ensureDraftFromPublished,
  getCoachWeeklyPlanBundle,
  getWeeklyDraftById,
  saveWeeklyDraft,
} from './weekly-plan-draft.service.js';
import {
  previewWeeklyDraft,
  previewCurrentPlan,
  publishWeeklyDraft,
} from './weekly-plan-publish.service.js';

const uuid = z.uuid();
const kindSchema = z.enum(['TRAINING', 'NUTRITION']);
const dateSchema = z.iso.date();

function validateExpectedDraftConcurrency(data, ctx) {
  if (data.expectedDraftId === null && data.baselinePublishedId === undefined) {
    ctx.addIssue({
      code: 'custom',
      path: ['baselinePublishedId'],
      message: 'Cần truyền baselinePublishedId (null nếu chưa có giáo án đã gửi).',
    });
  }
  if (data.expectedDraftId === undefined) {
    ctx.addIssue({
      code: 'custom',
      path: ['expectedDraftId'],
      message: 'Cần truyền expectedDraftId (null khi tạo mới hoặc ID bản nháp khi cập nhật).',
    });
  } else if (data.expectedDraftId !== null && data.expectedRevision === undefined) {
    ctx.addIssue({
      code: 'custom',
      path: ['expectedRevision'],
      message: 'Cần truyền expectedRevision khi cập nhật bản nháp hiện có.',
    });
  }
}

const saveDraftBodySchema = z
  .strictObject({
    kind: kindSchema,
    weekStart: dateSchema,
    payload: z.record(z.string(), z.unknown()),
    expectedDraftId: uuid.nullable().optional(),
    expectedRevision: z.number().int().positive().optional(),
    baselinePublishedId: uuid.nullable().optional(),
    replaceExisting: z.boolean().optional(),
  })
  .superRefine(validateExpectedDraftConcurrency);

const copyPrevBodySchema = z
  .strictObject({
    kind: kindSchema,
    weekStart: dateSchema,
    expectedDraftId: uuid.nullable().optional(),
    expectedRevision: z.number().int().positive().optional(),
    baselinePublishedId: uuid.nullable().optional(),
    replaceExisting: z.boolean().optional(),
  })
  .superRefine(validateExpectedDraftConcurrency);

const fromPublishedBodySchema = z.strictObject({
  kind: kindSchema,
  weekStart: dateSchema,
});

const publishBodySchema = z.strictObject({
  expectedRevision: z.number().int().positive(),
  idempotencyKey: z.string().trim().min(1).max(128).optional(),
});

function handleWeeklyError(response, error) {
  if (error instanceof WeeklyPlanServiceError || error instanceof WeeklyPlanDateError) {
    return response.status(error.status).json({
      error: {
        code: error.code,
        message: error.message,
        details: error.details ?? {},
      },
    });
  }
  return response.status(500).json({
    error: {
      code: 'INTERNAL_SERVER_ERROR',
      message: 'Không xử lý được yêu cầu giáo án theo tuần.',
      details: {},
    },
  });
}

export function createWeeklyPlansRouter({ database, jwtSecret, realtime, fcm }) {
  const router = Router();
  const authenticate = createAuthentication({ database, jwtSecret });

  function requireCoach(request, response) {
    if (request.authUser.role !== 'COACH') {
      response.status(403).json({
        error: { code: 'FORBIDDEN', message: 'Chỉ Coach được thao tác bản nháp tuần.', details: {} },
      });
      return false;
    }
    return true;
  }

  router.get('/coach/members/:memberId/weekly-plans', authenticate, async (request, response) => {
    if (!requireCoach(request, response)) return;
    if (!uuid.safeParse(request.params.memberId).success) {
      return response.status(422).json({
        error: { code: 'VALIDATION_ERROR', message: 'Mã học viên không hợp lệ.', details: {} },
      });
    }
    const kindParsed = kindSchema.safeParse(request.query.kind);
    if (!kindParsed.success) {
      return response.status(400).json({
        error: { code: 'INVALID_KIND', message: 'Tham số kind phải là TRAINING hoặc NUTRITION.', details: {} },
      });
    }
    const weekStart = typeof request.query.weekStart === 'string' && request.query.weekStart.trim()
      ? request.query.weekStart.trim()
      : undefined;
    try {
      const bundle = await getCoachWeeklyPlanBundle({
        database,
        coachId: request.authUser.id,
        memberId: request.params.memberId,
        kind: kindParsed.data,
        weekStart,
      });
      return response.json({ data: bundle });
    } catch (error) {
      return handleWeeklyError(response, error);
    }
  });

  const editSchema = z.strictObject({
    kind: kindSchema, weekStart: dateSchema, baselinePublishedId: uuid,
    payload: z.record(z.string(), z.unknown()),
  });
  for (const preview of [true, false]) {
    const schema = preview ? editSchema : editSchema.extend({ idempotencyKey: z.string().trim().min(1).max(128) });
    router.post('/coach/members/:memberId/weekly-plans/current/' + (preview ? 'preview' : 'update'),
      authenticate, async (request, response) => {
        if (!requireCoach(request, response)) return;
        const parsed = schema.safeParse(request.body);
        if (!parsed.success || !uuid.safeParse(request.params.memberId).success) {
          return response.status(400).json({ error: { code: 'VALIDATION_ERROR', message: 'Dữ liệu cập nhật không hợp lệ.' } });
        }
        const args = { database, coachId: request.authUser.id, update: { ...parsed.data, memberId: request.params.memberId } };
        try {
          const data = preview ? await previewCurrentPlan(args) : await publishWeeklyDraft({
            ...args, realtime, fcm, expectedRevision: 1, idempotencyKey: parsed.data.idempotencyKey,
          });
          return response.json({ data });
        } catch (error) {
          return handleWeeklyError(response, error);
        }
      });
  }

  router.put('/coach/members/:memberId/weekly-plans/draft', authenticate, async (request, response) => {
    if (!requireCoach(request, response)) return;
    if (!uuid.safeParse(request.params.memberId).success) {
      return response.status(422).json({
        error: { code: 'VALIDATION_ERROR', message: 'Mã học viên không hợp lệ.', details: {} },
      });
    }
    const parsed = saveDraftBodySchema.safeParse(request.body);
    if (!parsed.success) {
      return response.status(400).json({
        error: { code: 'VALIDATION_ERROR', message: 'Dữ liệu lưu bản nháp không hợp lệ.', details: {} },
      });
    }
    try {
      const result = await saveWeeklyDraft({
        database,
        coachId: request.authUser.id,
        memberId: request.params.memberId,
        kind: parsed.data.kind,
        weekStart: parsed.data.weekStart,
        payload: parsed.data.payload,
        source: 'MANUAL',
        expectedDraftId: parsed.data.expectedDraftId,
        expectedRevision: parsed.data.expectedRevision,
        baselinePublishedId: parsed.data.baselinePublishedId,
        replaceExisting: parsed.data.replaceExisting ?? false,
      });
      return response.json({ data: result });
    } catch (error) {
      return handleWeeklyError(response, error);
    }
  });

  router.post('/coach/members/:memberId/weekly-plans/draft/copy-previous', authenticate, async (request, response) => {
    if (!requireCoach(request, response)) return;
    if (!uuid.safeParse(request.params.memberId).success) {
      return response.status(422).json({
        error: { code: 'VALIDATION_ERROR', message: 'Mã học viên không hợp lệ.', details: {} },
      });
    }
    const parsed = copyPrevBodySchema.safeParse(request.body);
    if (!parsed.success) {
      return response.status(400).json({
        error: { code: 'VALIDATION_ERROR', message: 'Thông tin sao chép tuần trước không hợp lệ.', details: {} },
      });
    }
    try {
      const result = await copyPreviousWeekToDraft({
        database,
        coachId: request.authUser.id,
        memberId: request.params.memberId,
        kind: parsed.data.kind,
        weekStart: parsed.data.weekStart,
        expectedDraftId: parsed.data.expectedDraftId,
        expectedRevision: parsed.data.expectedRevision,
        baselinePublishedId: parsed.data.baselinePublishedId,
        replaceExisting: parsed.data.replaceExisting ?? true,
      });
      return response.json({ data: result });
    } catch (error) {
      return handleWeeklyError(response, error);
    }
  });

  router.post('/coach/members/:memberId/weekly-plans/draft/from-published', authenticate, async (request, response) => {
    if (!requireCoach(request, response)) return;
    if (!uuid.safeParse(request.params.memberId).success) {
      return response.status(422).json({
        error: { code: 'VALIDATION_ERROR', message: 'Mã học viên không hợp lệ.', details: {} },
      });
    }
    const parsed = fromPublishedBodySchema.safeParse(request.body);
    if (!parsed.success) {
      return response.status(400).json({
        error: { code: 'VALIDATION_ERROR', message: 'Thông tin mở bản nháp không hợp lệ.', details: {} },
      });
    }
    try {
      const result = await ensureDraftFromPublished({
        database,
        coachId: request.authUser.id,
        memberId: request.params.memberId,
        kind: parsed.data.kind,
        weekStart: parsed.data.weekStart,
      });
      return response.json({ data: result });
    } catch (error) {
      return handleWeeklyError(response, error);
    }
  });

  router.get('/coach/weekly-plan-drafts/:draftId', authenticate, async (request, response) => {
    if (!requireCoach(request, response)) return;
    if (!uuid.safeParse(request.params.draftId).success) {
      return response.status(422).json({
        error: { code: 'VALIDATION_ERROR', message: 'Mã bản nháp không hợp lệ.', details: {} },
      });
    }
    try {
      const result = await getWeeklyDraftById({
        database,
        coachId: request.authUser.id,
        draftId: request.params.draftId,
      });
      return response.json({ data: result });
    } catch (error) {
      return handleWeeklyError(response, error);
    }
  });

  router.get('/coach/weekly-plan-drafts/:draftId/preview', authenticate, async (request, response) => {
    if (!requireCoach(request, response)) return;
    if (!uuid.safeParse(request.params.draftId).success) {
      return response.status(422).json({
        error: { code: 'VALIDATION_ERROR', message: 'Mã bản nháp không hợp lệ.', details: {} },
      });
    }
    try {
      const result = await previewWeeklyDraft({
        database,
        coachId: request.authUser.id,
        draftId: request.params.draftId,
      });
      return response.json({ data: result });
    } catch (error) {
      return handleWeeklyError(response, error);
    }
  });

  router.post('/coach/weekly-plan-drafts/:draftId/publish', authenticate, async (request, response) => {
    if (!requireCoach(request, response)) return;
    if (!uuid.safeParse(request.params.draftId).success) {
      return response.status(422).json({
        error: { code: 'VALIDATION_ERROR', message: 'Mã bản nháp không hợp lệ.', details: {} },
      });
    }
    const parsed = publishBodySchema.safeParse(request.body ?? {});
    if (!parsed.success) {
      return response.status(400).json({
        error: { code: 'VALIDATION_ERROR', message: 'Thông tin xác nhận gửi không hợp lệ.', details: {} },
      });
    }
    try {
      const result = await publishWeeklyDraft({
        database,
        coachId: request.authUser.id,
        draftId: request.params.draftId,
        expectedRevision: parsed.data.expectedRevision,
        idempotencyKey: parsed.data.idempotencyKey ?? null,
        realtime,
        fcm,
      });
      return response.json({ data: result });
    } catch (error) {
      return handleWeeklyError(response, error);
    }
  });

  return router;
}
