import { randomUUID } from 'node:crypto';

import { dispatchNotification } from '../../services/notification-dispatcher.js';
import { formatWeekRangeVi, getWeekEnd } from './weekly-plan-dates.js';
import {
  WeeklyPlanServiceError,
  buildMealGuideContent,
  formatWeeklyDraftRow,
  loadPublicationReceipt,
  saveWeeklyDraft,
  hasMeaningfulTrainingContent,
  loadMemberHealthProfile,
  loadPublishedForWeek,
  loadPublishedNutritionGuideById,
  loadPublishedTrainingPlanById,
  validateAndNormalizeWeeklyPayload,
} from './weekly-plan-draft.service.js';
import { evaluateWeeklyPlanHealth } from './weekly-plan-safety.js';

export async function replaceTrainingPlanDays(client, planId, days) {
  await client.query(
    `DELETE FROM training_plan_day_meals WHERE plan_day_id IN
     (SELECT id FROM training_plan_days WHERE plan_id = $1)`,
    [planId],
  );
  await client.query(
    `DELETE FROM training_plan_exercises WHERE plan_day_id IN
     (SELECT id FROM training_plan_days WHERE plan_id = $1)`,
    [planId],
  );
  await client.query('DELETE FROM training_plan_days WHERE plan_id = $1', [planId]);

  for (const item of days) {
    const dayId = randomUUID();
    await client.query(
      `INSERT INTO training_plan_days
       (id, plan_id, day_number, scheduled_date, title, notes)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [dayId, planId, item.dayNumber, item.scheduledDate ?? null, item.title, item.notes ?? null],
    );
    for (const detail of item.exercises ?? []) {
      const catalog = await client.query(
        `SELECT name, instructions, safety_notes FROM exercises WHERE id = $1 AND status = 'ACTIVE'`,
        [detail.exerciseId],
      );
      if (!catalog.rows.length) {
        throw new WeeklyPlanServiceError(422, 'INVALID_EXERCISE', 'Bài tập không tồn tại hoặc đang ẩn.', {
          exerciseId: detail.exerciseId,
        });
      }
      await client.query(
        `INSERT INTO training_plan_exercises
         (id, plan_day_id, exercise_id, exercise_name_snapshot,
          instructions_snapshot, safety_notes_snapshot, display_order,
          sets, reps, duration_seconds, rest_seconds, weight_guidance, notes)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)`,
        [
          randomUUID(),
          dayId,
          detail.exerciseId,
          catalog.rows[0].name,
          catalog.rows[0].instructions,
          catalog.rows[0].safety_notes,
          detail.displayOrder,
          detail.sets ?? null,
          detail.reps ?? null,
          detail.durationSeconds ?? null,
          detail.restSeconds ?? null,
          detail.weightGuidance ?? null,
          detail.notes ?? null,
        ],
      );
    }
    for (const meal of item.meals ?? []) {
      await client.query(
        `INSERT INTO training_plan_day_meals
         (id, plan_day_id, display_order, meal_type, scheduled_time, title, notes)
         VALUES ($1, $2, $3, $4, $5, $6, $7)`,
        [
          randomUUID(),
          dayId,
          meal.displayOrder,
          meal.mealType,
          meal.scheduledTime ?? null,
          meal.title,
          meal.notes ?? null,
        ],
      );
    }
  }
}

export async function previewWeeklyDraft({ database, coachId, draftId }) {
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
  if (row.relationship_status !== 'ACTIVE') {
    throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_INACTIVE', 'Chỉ hợp đồng ACTIVE mới được xem trước và gửi.');
  }
  if (row.status === 'SUPERSEDED') {
    throw new WeeklyPlanServiceError(409, 'DRAFT_SUPERSEDED', 'Bản nháp này đã bị thay thế bởi bản mới hơn.', {
      supersededByDraftId: row.superseded_by_draft_id,
    });
  }
  if (row.status === 'DISCARDED') {
    throw new WeeklyPlanServiceError(409, 'DRAFT_CLOSED', 'Bản nháp này không còn hiệu lực.');
  }
  if (row.status === 'PUBLISHED') {
    throw new WeeklyPlanServiceError(409, 'ALREADY_PUBLISHED', 'Bản nháp này đã được gửi trước đó.');
  }

  const draft = formatWeeklyDraftRow(row);
  const profile = await loadMemberHealthProfile(database, draft.memberId);
  const currentPublished = await loadPublishedForWeek(database, {
    memberId: draft.memberId,
    kind: draft.kind,
    weekStart: draft.weekStart,
  });

  const preserveFoodPairs = new Set(
    (currentPublished?.items ?? []).map((item) => `${item.day}:${item.meal}:${item.foodId}`),
  );
  const normalizedPayload = await validateAndNormalizeWeeklyPayload(database, {
    kind: draft.kind,
    weekStart: draft.weekStart,
    payload: draft.payload,
    preserveFoodPairs,
    requireNonEmpty: false,
  });

  const safety = evaluateWeeklyPlanHealth({
    profile: profile ?? {},
    kind: draft.kind,
    payload: normalizedPayload,
  });
  const isEmpty =
    draft.kind === 'TRAINING'
      ? !hasMeaningfulTrainingContent(normalizedPayload.days)
      : normalizedPayload.items.length === 0;

  return {
    draft: { ...draft, payload: normalizedPayload, healthWarnings: safety.warnings },
    member: profile,
    kind: draft.kind,
    weekStart: draft.weekStart,
    weekEnd: getWeekEnd(draft.weekStart),
    weekLabel: formatWeekRangeVi(draft.weekStart),
    currentPublished,
    healthWarnings: safety.warnings,
    hasBlockingDanger: safety.hasBlockingDanger,
    isEmpty,
    // Health findings are advisory. Content and concurrency validation still apply.
    canPublish: !isEmpty,
  };
}

async function stageCurrentPlan(client, coachId, update) {
  return saveWeeklyDraft({
    database: client, client, coachId, memberId: update.memberId, kind: update.kind,
    weekStart: update.weekStart, baselinePublishedId: update.baselinePublishedId,
    expectedDraftId: null, source: 'MANUAL', payload: update.payload,
  });
}

// Reuse normalization and safety checks. No intermediate edits are visible to other sessions.
export async function previewCurrentPlan({ database, coachId, update }) {
  const client = await database.connect();
  try {
    await client.query('BEGIN');
    const { draft } = await stageCurrentPlan(client, coachId, update);
    return await previewWeeklyDraft({ database: client, coachId, draftId: draft.id });
  } finally {
    await client.query('ROLLBACK').catch(() => {});
    client.release();
  }
}

async function replayReceipt(client, coachId, draftId, key) {
  const receipt = await loadPublicationReceipt(client, coachId, draftId);
  if (!receipt) throw new WeeklyPlanServiceError(404, 'DRAFT_NOT_FOUND', 'Không tìm thấy bản nháp để gửi.');
  if (!key || key !== receipt.requestKey) {
    throw new WeeklyPlanServiceError(409, 'ALREADY_PUBLISHED', 'Bản nháp này đã được gửi.');
  }
  await client.query('COMMIT');
  return { draft: receipt.draft, published: receipt.published, alreadyPublished: true };
}

export async function publishWeeklyDraft({
  database,
  coachId,
  draftId,
  expectedRevision,
  idempotencyKey = null,
  realtime = null,
  fcm = null,
  beforeCommitHook = null,
  update = null,
}) {
  if (!Number.isInteger(expectedRevision) || expectedRevision <= 0) {
    throw new WeeklyPlanServiceError(
      400,
      'VALIDATION_ERROR',
      'Thiếu expectedRevision hợp lệ khi xác nhận gửi.',
    );
  }

  const client = await database.connect();
  let committedResult = null;
  let shouldNotify = false;

  try {
    await client.query('BEGIN');

    if (update) {
      const staged = await stageCurrentPlan(client, coachId, update);
      draftId = staged.draft.id;
      expectedRevision = staged.draft.revision;
    }

    // Read ownership identifiers without row lock first so all writers acquire locks
    // in one global order: users -> coach_relationships -> coach_weekly_plan_drafts.
    const metaLookup = await client.query(
      `SELECT id, member_id, relationship_id
         FROM coach_weekly_plan_drafts
        WHERE id = $1 AND coach_id = $2`,
      [draftId, coachId],
    );
    if (!metaLookup.rows.length) {
      return await replayReceipt(client, coachId, draftId, idempotencyKey);
    }
    const meta = metaLookup.rows[0];

    await client.query(`SELECT id FROM users WHERE id = $1 FOR UPDATE`, [meta.member_id]);

    const relRes = await client.query(
      `SELECT id, status FROM coach_relationships
        WHERE id = $1 AND coach_id = $2 AND member_id = $3 AND status = 'ACTIVE'
        FOR UPDATE`,
      [meta.relationship_id, coachId, meta.member_id],
    );
    if (!relRes.rows.length) {
      throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_INACTIVE', 'Chỉ Coach đang phụ trách hợp đồng ACTIVE mới được gửi.');
    }

    const draftLookup = await client.query(
      `SELECT *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str
         FROM coach_weekly_plan_drafts
        WHERE id = $1 AND coach_id = $2
        FOR UPDATE`,
      [draftId, coachId],
    );
    if (!draftLookup.rows.length) {
      return await replayReceipt(client, coachId, draftId, idempotencyKey);
    }
    const rawDraft = draftLookup.rows[0];

    // Idempotent replay check
    if (rawDraft.status === 'PUBLISHED') {
      if (idempotencyKey && rawDraft.last_publish_request_id === idempotencyKey) {
        const published =
          rawDraft.kind === 'TRAINING'
            ? await loadPublishedTrainingPlanById(client, rawDraft.published_plan_id)
            : await loadPublishedNutritionGuideById(client, rawDraft.published_plan_id);
        await client.query('COMMIT');
        return {
          draft: formatWeeklyDraftRow(rawDraft),
          published,
          alreadyPublished: true,
        };
      }
      throw new WeeklyPlanServiceError(409, 'ALREADY_PUBLISHED', 'Bản nháp này đã được gửi.');
    }

    if (rawDraft.status === 'SUPERSEDED') {
      throw new WeeklyPlanServiceError(409, 'DRAFT_SUPERSEDED', 'Thẻ/bản nháp này đã bị thay thế bởi bản mới hơn.', {
        supersededByDraftId: rawDraft.superseded_by_draft_id,
      });
    }
    if (rawDraft.status !== 'OPEN') {
      throw new WeeklyPlanServiceError(409, 'DRAFT_CLOSED', 'Bản nháp này không còn hiệu lực.');
    }

    if (expectedRevision !== undefined && rawDraft.revision !== expectedRevision) {
      throw new WeeklyPlanServiceError(
        409,
        'REVISION_CONFLICT',
        'Bản nháp đã thay đổi trước khi gửi. Vui lòng xem lại phiên bản mới nhất.',
        { currentRevision: rawDraft.revision },
      );
    }

    const weekStart = rawDraft.week_start_str;
    const weekEnd = getWeekEnd(weekStart);
    const currentPublished = await loadPublishedForWeek(client, {
      memberId: rawDraft.member_id,
      kind: rawDraft.kind,
      weekStart,
    });
    const preserveFoodPairs = new Set(
      (currentPublished?.items ?? []).map((item) => `${item.day}:${item.meal}:${item.foodId}`),
    );

    const normalizedPayload = await validateAndNormalizeWeeklyPayload(client, {
      kind: rawDraft.kind,
      weekStart,
      payload: rawDraft.payload,
      preserveFoodPairs,
      requireNonEmpty: true,
    });

    const profile = await loadMemberHealthProfile(client, rawDraft.member_id);
    const safety = evaluateWeeklyPlanHealth({
      profile: profile ?? {},
      kind: rawDraft.kind,
      payload: normalizedPayload,
    });

    const publishedId = randomUUID();
    let publishedView;

    if (rawDraft.kind === 'TRAINING') {
      await client.query(
        `UPDATE training_plans
            SET status = 'ARCHIVED', archived_at = statement_timestamp()
          WHERE member_id = $1 AND week_start = $2 AND status = 'ACTIVE'`,
        [rawDraft.member_id, weekStart],
      );

      const verRes = await client.query(
        `SELECT COALESCE(MAX(version), 0) + 1 AS next_version FROM training_plans WHERE member_id = $1`,
        [rawDraft.member_id],
      );
      const nextVersion = verRes.rows[0].next_version;

      await client.query(
        `INSERT INTO training_plans (
           id, relationship_id, member_id, coach_id, title, goal, ai_review_notes,
           week_start, start_date, end_date, version, status, published_at
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $8, $9, $10, 'ACTIVE', statement_timestamp())`,
        [
          publishedId,
          rawDraft.relationship_id,
          rawDraft.member_id,
          coachId,
          normalizedPayload.title,
          normalizedPayload.goal ?? null,
          normalizedPayload.aiReviewNotes ?? rawDraft.summary ?? null,
          weekStart,
          weekEnd,
          nextVersion,
        ],
      );
      await replaceTrainingPlanDays(client, publishedId, normalizedPayload.days);
      publishedView = await loadPublishedTrainingPlanById(client, publishedId);
    } else {
      await client.query(
        `UPDATE nutrition_guides
            SET status = 'ARCHIVED', archived_at = statement_timestamp()
          WHERE member_id = $1 AND week_start = $2 AND status = 'ACTIVE'`,
        [rawDraft.member_id, weekStart],
      );

      const verRes = await client.query(
        `SELECT COALESCE(MAX(version), 0) + 1 AS next_version FROM nutrition_guides WHERE member_id = $1`,
        [rawDraft.member_id],
      );
      const nextVersion = verRes.rows[0].next_version;
      const content = buildMealGuideContent(normalizedPayload.notes, normalizedPayload.items);

      await client.query(
        `INSERT INTO nutrition_guides (
           id, relationship_id, member_id, coach_id, title, content, meal_items,
           week_start, version, status, published_at
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb, $8, $9, 'ACTIVE', statement_timestamp())`,
        [
          publishedId,
          rawDraft.relationship_id,
          rawDraft.member_id,
          coachId,
          normalizedPayload.title,
          content,
          JSON.stringify(normalizedPayload.items),
          weekStart,
          nextVersion,
        ],
      );
      publishedView = await loadPublishedNutritionGuideById(client, publishedId);
    }

    const updatedDraftRes = await client.query(
      `UPDATE coach_weekly_plan_drafts
          SET status = 'PUBLISHED',
              payload = $2::jsonb,
              health_warnings = $3::jsonb,
              published_plan_id = $4,
              published_at = statement_timestamp(),
              last_publish_request_id = $5,
              revision = revision + 1
        WHERE id = $1
       RETURNING *, to_char(week_start, 'YYYY-MM-DD') AS week_start_str`,
      [
        rawDraft.id,
        JSON.stringify(normalizedPayload),
        JSON.stringify(safety.warnings),
        publishedId,
        idempotencyKey,
      ],
    );

    await client.query(
      `UPDATE coach_ai_plan_results
          SET status = 'SENT',
              published_id = $2,
              revision = revision + 1,
              updated_at = statement_timestamp()
        WHERE weekly_draft_id = $1 AND status <> 'SENT'`,
      [rawDraft.id, publishedId],
    );

    const { payload: _payload, ...metadata } = updatedDraftRes.rows[0];
    await client.query(
      `INSERT INTO coach_weekly_publish_receipts (id, coach_id, member_id, published_id, metadata)
       VALUES ($1,$2,$3,$4,$5)`, [draftId, coachId, rawDraft.member_id, publishedId, metadata],
    );
    await client.query('DELETE FROM coach_weekly_plan_drafts WHERE id=$1', [draftId]);

    if (typeof beforeCommitHook === 'function') {
      await beforeCommitHook(client);
    }

    await client.query('COMMIT');
    shouldNotify = true;
    committedResult = {
      draft: formatWeeklyDraftRow(updatedDraftRes.rows[0]),
      published: publishedView,
      alreadyPublished: false,
    };
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }

  if (shouldNotify && committedResult) {
    const isTraining = committedResult.draft.kind === 'TRAINING';
    const weekLabel = formatWeekRangeVi(committedResult.draft.weekStart);
    await dispatchNotification({
      database,
      realtime,
      fcm,
      userId: committedResult.draft.memberId,
      kind: isTraining ? 'TRAINING_PLAN_UPDATED' : 'NUTRITION_UPDATED',
      category: 'TRAINING',
      subjectId: committedResult.published.id,
      title: isTraining ? 'Coach đã gửi giáo trình tuần mới' : 'Coach đã gửi thực đơn tuần mới',
      body: isTraining
        ? `Giáo trình "${committedResult.published.title}" (tuần ${weekLabel}) đã sẵn sàng.`
        : `Thực đơn "${committedResult.published.title}" (tuần ${weekLabel}) đã sẵn sàng.`,
      actionRoute: `${isTraining ? '/member/features/training' : '/member/features/nutrition'}?weekStart=${encodeURIComponent(committedResult.draft.weekStart)}&planId=${encodeURIComponent(committedResult.published.id)}&kind=${encodeURIComponent(committedResult.draft.kind)}`,
      metadata: {
        planId: committedResult.published.id,
        kind: committedResult.draft.kind,
        weekStart: committedResult.draft.weekStart,
      },
      dedupeKey: `weekly_plan_pub:${committedResult.published.id}`,
      highPriority: true,
    }).catch(() => {});
  }

  return committedResult;
}
