import { createHash, randomUUID } from 'node:crypto';

import {
  createPostCommitNotificationCollector,
  dispatchNotification,
} from '../../services/notification-dispatcher.js';
import { assertMondayWeekStart, formatWeekRangeVi, getWeekEnd } from './weekly-plan-dates.js';
import {
  WeeklyPlanServiceError,
  assertWeeklyKind,
  buildMealGuideContent,
  collectFoodPairsFromPayload,
  formatWeeklyDraftRow,
  loadPublicationReceipt,
  hasMeaningfulTrainingContent,
  loadMemberHealthProfile,
  loadPublishedForWeek,
  loadPublishedNutritionGuideById,
  loadPublishedTrainingPlanById,
  resolveRelationshipForCoach,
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

async function enqueueWeeklyPublishNotification({ database, client, collector, draft, published }) {
  const isTraining = draft.kind === 'TRAINING';
  const weekLabel = formatWeekRangeVi(draft.weekStart);
  const metadata = {
    planId: published.id,
    ...(isTraining ? {} : { guideId: published.id }),
    kind: draft.kind,
    weekStart: draft.weekStart,
  };
  await dispatchNotification({
    database,
    client,
    collector,
    userId: draft.memberId,
    kind: isTraining ? 'TRAINING_PLAN_UPDATED' : 'NUTRITION_UPDATED',
    category: 'TRAINING',
    subjectId: published.id,
    title: isTraining ? 'Coach đã gửi giáo trình tuần mới' : 'Coach đã gửi thực đơn tuần mới',
    body: isTraining
      ? `Giáo trình "${published.title}" (tuần ${weekLabel}) đã sẵn sàng.`
      : `Thực đơn "${published.title}" (tuần ${weekLabel}) đã sẵn sàng.`,
    actionRoute: `${isTraining ? '/member/features/training' : '/member/features/nutrition'}?weekStart=${encodeURIComponent(draft.weekStart)}&planId=${encodeURIComponent(published.id)}&kind=${encodeURIComponent(draft.kind)}`,
    metadata,
    dedupeKey: `weekly_plan_pub:${published.id}`,
    highPriority: true,
  });
}

// Validate directly against the published baseline without inserting an intermediate OPEN draft.
export async function previewCurrentPlan({ database, coachId, update }) {
  const kind = assertWeeklyKind(update.kind);
  const weekStart = assertMondayWeekStart(update.weekStart);
  const relationship = await resolveRelationshipForCoach(database, {
    coachId,
    memberId: update.memberId,
    allowPaused: false,
    lock: false,
  });
  if (!relationship) {
    throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_INACTIVE', 'Chỉ Coach đang phụ trách hợp đồng ACTIVE mới được chỉnh sửa.');
  }
  const currentPublished = await loadPublishedForWeek(database, {
    memberId: update.memberId,
    kind,
    weekStart,
  });
  if ((currentPublished?.id ?? null) !== (update.baselinePublishedId ?? null)) {
    throw new WeeklyPlanServiceError(
      409,
      'STALE_WEEK_STATE',
      'Giáo án tuần này vừa được gửi hoặc thay đổi. Vui lòng tải lại trước khi lưu.',
      { currentPublishedId: currentPublished?.id ?? null },
    );
  }
  const preserveFoodPairs = collectFoodPairsFromPayload(currentPublished);
  const normalizedPayload = await validateAndNormalizeWeeklyPayload(database, {
    kind,
    weekStart,
    payload: update.payload,
    preserveFoodPairs,
    requireNonEmpty: false,
  });
  const profile = await loadMemberHealthProfile(database, update.memberId);
  const safety = evaluateWeeklyPlanHealth({
    profile: profile ?? {},
    kind,
    payload: normalizedPayload,
  });
  const isEmpty =
    kind === 'TRAINING'
      ? !hasMeaningfulTrainingContent(normalizedPayload.days)
      : normalizedPayload.items.length === 0;

  return {
    draft: {
      id: update.baselinePublishedId,
      relationshipId: relationship.id,
      memberId: update.memberId,
      coachId,
      kind,
      weekStart,
      weekEnd: getWeekEnd(weekStart),
      status: 'OPEN',
      source: 'MANUAL',
      title: normalizedPayload.title,
      payload: normalizedPayload,
      summary: null,
      sources: [],
      healthWarnings: safety.warnings,
      revision: 1,
      conversationId: null,
      publishedPlanId: null,
      publishedAt: null,
      supersededByDraftId: null,
    },
    member: profile,
    kind,
    weekStart,
    weekEnd: getWeekEnd(weekStart),
    weekLabel: formatWeekRangeVi(weekStart),
    currentPublished,
    healthWarnings: safety.warnings,
    hasBlockingDanger: safety.hasBlockingDanger,
    isEmpty,
    canPublish: !isEmpty,
  };
}

function canonicalJson(value) {
  if (value === null || typeof value !== 'object') {
    return JSON.stringify(value);
  }
  if (typeof value.toJSON === 'function') {
    return canonicalJson(value.toJSON());
  }
  if (Array.isArray(value)) {
    return `[${value.map((item) => (item === undefined ? 'null' : canonicalJson(item))).join(',')}]`;
  }
  const keys = Object.keys(value)
    .filter((key) => value[key] !== undefined)
    .sort();
  return `{${keys.map((key) => `${JSON.stringify(key)}:${canonicalJson(value[key])}`).join(',')}}`;
}

function buildCurrentUpdateFingerprint({ kind, weekStart, baselinePublishedId, payload }) {
  return createHash('sha256')
    .update(
      canonicalJson({
        operationType: 'CURRENT_UPDATE',
        kind,
        weekStart,
        baselinePublishedId: baselinePublishedId ?? null,
        payload: payload ?? null,
      }),
    )
    .digest('hex');
}

async function publishCurrentPlanUpdate({
  database,
  coachId,
  update,
  idempotencyKey = null,
  realtime = null,
  fcm = null,
  beforeCommitHook = null,
  afterCommitHook = null,
}) {
  const kind = assertWeeklyKind(update.kind);
  const weekStart = assertMondayWeekStart(update.weekStart);
  const weekEnd = getWeekEnd(weekStart);
  const baselinePublishedId = update.baselinePublishedId ?? null;
  const requestKey = typeof idempotencyKey === 'string' && idempotencyKey.trim() ? idempotencyKey.trim() : null;
  const requestFingerprint = buildCurrentUpdateFingerprint({
    kind,
    weekStart,
    baselinePublishedId,
    payload: update.payload,
  });

  const client = await database.connect();
  let committedResult = null;

  try {
    await client.query('BEGIN');

    const userLock = await client.query(`SELECT id FROM users WHERE id = $1 FOR UPDATE`, [update.memberId]);
    if (!userLock.rows.length) {
      throw new WeeklyPlanServiceError(404, 'MEMBER_NOT_FOUND', 'Không tìm thấy học viên.');
    }

    const relationship = await resolveRelationshipForCoach(client, {
      coachId,
      memberId: update.memberId,
      allowPaused: false,
      lock: true,
    });
    if (!relationship) {
      throw new WeeklyPlanServiceError(403, 'COACH_RELATIONSHIP_INACTIVE', 'Chỉ Coach đang phụ trách hợp đồng ACTIVE mới được gửi.');
    }

    if (requestKey) {
      const replayRes = await client.query(
        `SELECT id, published_id, metadata
           FROM coach_weekly_publish_receipts
          WHERE coach_id = $1
            AND metadata->>'last_publish_request_id' = $2
          LIMIT 1`,
        [coachId, requestKey],
      );
      if (replayRes.rows.length) {
        const row = replayRes.rows[0];
        const meta = row.metadata && typeof row.metadata === 'object' ? row.metadata : {};
        const matchesRequestBinding =
          meta.operation_type === 'CURRENT_UPDATE' &&
          meta.member_id === update.memberId &&
          meta.kind === kind &&
          meta.week_start_str === weekStart &&
          (meta.baseline_published_id ?? null) === baselinePublishedId &&
          typeof meta.request_fingerprint === 'string' &&
          meta.request_fingerprint === requestFingerprint;

        if (!matchesRequestBinding) {
          throw new WeeklyPlanServiceError(
            409,
            'IDEMPOTENCY_KEY_CONFLICT',
            'Khóa yêu cầu đã được dùng cho một thao tác hoặc nội dung khác. Vui lòng tải lại phiên bản mới nhất trước khi thử lại.',
            { existingReceiptId: row.id, existingPublishedId: row.published_id },
          );
        }

        const published =
          kind === 'TRAINING'
            ? await loadPublishedTrainingPlanById(client, row.published_id)
            : await loadPublishedNutritionGuideById(client, row.published_id);
        await client.query('COMMIT');
        return {
          draft: formatWeeklyDraftRow(meta),
          published,
          alreadyPublished: true,
        };
      }
    }

    const currentPublished = await loadPublishedForWeek(client, {
      memberId: update.memberId,
      kind,
      weekStart,
    });
    if (!currentPublished || currentPublished.id !== baselinePublishedId) {
      throw new WeeklyPlanServiceError(
        409,
        'STALE_WEEK_STATE',
        'Giáo án tuần này vừa được gửi hoặc thay đổi. Vui lòng tải lại trước khi lưu.',
        { currentPublishedId: currentPublished?.id ?? null },
      );
    }

    const preserveFoodPairs = collectFoodPairsFromPayload(currentPublished);
    const normalizedPayload = await validateAndNormalizeWeeklyPayload(client, {
      kind,
      weekStart,
      payload: update.payload,
      preserveFoodPairs,
      requireNonEmpty: true,
    });
    const profile = await loadMemberHealthProfile(client, update.memberId);
    const safety = evaluateWeeklyPlanHealth({
      profile: profile ?? {},
      kind,
      payload: normalizedPayload,
    });

    const publishedId = randomUUID();
    let publishedView;
    if (kind === 'TRAINING') {
      await client.query(
        `UPDATE training_plans
            SET status = 'ARCHIVED', archived_at = statement_timestamp()
          WHERE member_id = $1 AND week_start = $2 AND status = 'ACTIVE'`,
        [update.memberId, weekStart],
      );
      const verRes = await client.query(
        `SELECT COALESCE(MAX(version), 0) + 1 AS next_version FROM training_plans WHERE member_id = $1`,
        [update.memberId],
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
          relationship.id,
          update.memberId,
          coachId,
          normalizedPayload.title,
          normalizedPayload.goal ?? null,
          normalizedPayload.aiReviewNotes ?? null,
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
        [update.memberId, weekStart],
      );
      const verRes = await client.query(
        `SELECT COALESCE(MAX(version), 0) + 1 AS next_version FROM nutrition_guides WHERE member_id = $1`,
        [update.memberId],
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
          relationship.id,
          update.memberId,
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

    // Preserve any OPEN draft for this member/kind/week while bumping its revision so stale tabs receive 409 before overwriting.
    await client.query(
      `UPDATE coach_weekly_plan_drafts
          SET revision = revision + 1, updated_at = statement_timestamp()
        WHERE member_id = $1 AND kind = $2 AND week_start = $3 AND status = 'OPEN'`,
      [update.memberId, kind, weekStart],
    );

    const receiptId = randomUUID();
    const nowIso = new Date().toISOString();
    const metadata = {
      id: receiptId,
      operation_type: 'CURRENT_UPDATE',
      relationship_id: relationship.id,
      member_id: update.memberId,
      coach_id: coachId,
      kind,
      week_start_str: weekStart,
      status: 'PUBLISHED',
      source: 'MANUAL',
      title: normalizedPayload.title,
      summary: null,
      sources: [],
      health_warnings: safety.warnings,
      revision: 1,
      conversation_id: null,
      published_plan_id: publishedId,
      published_at: nowIso,
      last_publish_request_id: requestKey,
      baseline_published_id: baselinePublishedId,
      request_fingerprint: requestFingerprint,
      created_at: nowIso,
      updated_at: nowIso,
    };
    await client.query(
      `INSERT INTO coach_weekly_publish_receipts (id, coach_id, member_id, published_id, metadata)
       VALUES ($1,$2,$3,$4,$5)`,
      [receiptId, coachId, update.memberId, publishedId, metadata],
    );

    const committedDraft = formatWeeklyDraftRow(metadata);
    const notificationCollector = createPostCommitNotificationCollector();
    await enqueueWeeklyPublishNotification({
      database,
      client,
      collector: notificationCollector,
      draft: committedDraft,
      published: publishedView,
    });

    if (typeof beforeCommitHook === 'function') {
      await beforeCommitHook(client);
    }

    await client.query('COMMIT');
    committedResult = {
      draft: committedDraft,
      published: publishedView,
      alreadyPublished: false,
    };
    if (typeof afterCommitHook === 'function') {
      await afterCommitHook(committedResult);
    }
    await notificationCollector.flush({ database, realtime, fcm }).catch((err) => {
      const code = String(err?.code ?? err?.name ?? 'FLUSH_ERROR').slice(0, 48);
      console.warn(`[weekly-plan] post-commit notification flush failed code=${code}`);
    });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }

  return committedResult;
}

async function replayReceipt(client, coachId, draftId, key) {
  const receipt = await loadPublicationReceipt(client, coachId, draftId);
  if (!receipt || (receipt.operationType && receipt.operationType !== 'DRAFT_PUBLISH')) {
    throw new WeeklyPlanServiceError(404, 'DRAFT_NOT_FOUND', 'Không tìm thấy bản nháp để gửi.');
  }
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
  afterCommitHook = null,
  update = null,
}) {
  if (!Number.isInteger(expectedRevision) || expectedRevision <= 0) {
    throw new WeeklyPlanServiceError(
      400,
      'VALIDATION_ERROR',
      'Thiếu expectedRevision hợp lệ khi xác nhận gửi.',
    );
  }

  if (update) {
    return publishCurrentPlanUpdate({
      database,
      coachId,
      update,
      idempotencyKey,
      realtime,
      fcm,
      beforeCommitHook,
      afterCommitHook,
    });
  }

  const client = await database.connect();
  let committedResult = null;

  try {
    await client.query('BEGIN');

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

    const { payload: _payload, ...draftMetadata } = updatedDraftRes.rows[0];
    const metadata = { ...draftMetadata, operation_type: 'DRAFT_PUBLISH' };
    await client.query(
      `INSERT INTO coach_weekly_publish_receipts (id, coach_id, member_id, published_id, metadata)
       VALUES ($1,$2,$3,$4,$5)`, [draftId, coachId, rawDraft.member_id, publishedId, metadata],
    );
    await client.query('DELETE FROM coach_weekly_plan_drafts WHERE id=$1', [draftId]);

    const committedDraft = formatWeeklyDraftRow(updatedDraftRes.rows[0]);
    const notificationCollector = createPostCommitNotificationCollector();
    await enqueueWeeklyPublishNotification({
      database,
      client,
      collector: notificationCollector,
      draft: committedDraft,
      published: publishedView,
    });

    if (typeof beforeCommitHook === 'function') {
      await beforeCommitHook(client);
    }

    await client.query('COMMIT');
    committedResult = {
      draft: committedDraft,
      published: publishedView,
      alreadyPublished: false,
    };
    if (typeof afterCommitHook === 'function') {
      await afterCommitHook(committedResult);
    }
    await notificationCollector.flush({ database, realtime, fcm }).catch((err) => {
      const code = String(err?.code ?? err?.name ?? 'FLUSH_ERROR').slice(0, 48);
      console.warn(`[weekly-plan] post-commit notification flush failed code=${code}`);
    });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }

  return committedResult;
}
