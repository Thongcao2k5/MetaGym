import { createHmac, randomUUID, timingSafeEqual } from 'node:crypto';
import sharp from 'sharp';

import {
  createPostCommitNotificationCollector,
  dispatchNotification,
  formatVnDateTime,
} from '../../services/notification-dispatcher.js';
import { buildMediaStorageKey } from '../../storage/storage-key.js';
import { detectImageType } from '../media/image-validation.js';

export const HOUR_MS = 60 * 60 * 1000;
export const MINUTE_MS = 60 * 1000;
export const DAY_MS = 24 * HOUR_MS;

export const CONFIRM_WINDOW_HOURS = 24;
export const REPORT_WINDOW_HOURS = 48;
export const EXPLANATION_WINDOW_HOURS = 24;
export const ADMIN_SLA_HOURS = 48;
export const EVIDENCE_MAX_PER_USER = 5;
export const EVIDENCE_MAX_BYTES = 10 * 1024 * 1024;
export const EVIDENCE_RETENTION_DAYS = 180;
export const EVIDENCE_ORPHAN_HOURS = 24;
export const EVIDENCE_URL_TTL_SECONDS = 15 * 60; // 15 minutes max
export const PROPOSAL_MAX_PER_CYCLE = 3;
export const SUPPLEMENT_MAX_PER_CYCLE = 5;
export const SUPPLEMENT_DEDUPE_WINDOW_MS = 2 * MINUTE_MS;

export const GYM_OPEN_MINUTE = 5 * 60; // 05:00 ICT
export const GYM_CLOSE_MINUTE = 22 * 60; // 22:00 ICT

export const ISSUE_TYPES = Object.freeze([
  'LATE',
  'NO_SHOW',
  'STOPPED_EARLY',
  'DISTRACTED',
  'INAPPROPRIATE_BEHAVIOR',
  'OTHER',
  'OVERDUE_REVIEW',
]);

export const CONDUCT_ISSUE_TYPES = new Set(['INAPPROPRIATE_BEHAVIOR']);
export const IMMEDIATE_ADMIN_REVIEW_ISSUES = new Set(['INAPPROPRIATE_BEHAVIOR', 'DISTRACTED']);

export const SESSION_OUTCOMES = Object.freeze(['CONTINUED', 'STOPPED', 'NOT_HAPPENED', 'UNKNOWN']);
export const DESIRED_OUTCOMES = Object.freeze([
  'EXPLANATION',
  'RESCHEDULE_MAKEUP',
  'REFUND_CREDIT',
  'CHANGE_COACH',
]);
export const PROPOSAL_TYPES = Object.freeze([
  'REFUND_AND_CANCEL',
  'SAME_DAY_MAKEUP',
  'CONFIRM_COMPLETED',
  'CHARGE_MEMBER_NO_SHOW',
]);
export const ADMIN_DECISION_CODES = Object.freeze([
  'KEEP_CHARGED',
  'CHARGE_HELD',
  'REFUND_CREDIT',
  'RELEASE_HOLD_CANCEL',
  'CONFIRM_COMPLETED',
  'MEMBER_NO_SHOW_CHARGE',
  'ALLOW_REBOOK',
  'PARTIAL_CHARGE',
  'PARTIAL_REFUND',
  'NO_CREDIT_CHANGE',
]);
export const FOLLOW_UP_ACTIONS = Object.freeze([
  'NONE',
  'ALLOW_REBOOK',
  'TRANSFER_COACH',
  'END_RELATIONSHIP',
  'CONDUCT_MONITORING',
]);
export const SOURCE_CHANNELS = Object.freeze([
  'APP',
  'HOTLINE',
  'EMAIL',
  'ZALO',
  'IN_PERSON',
  'ADMIN_PORTAL',
]);
export const EVIDENCE_ALLOWED_FORMATS = new Set(['jpeg', 'png', 'webp']);

export function httpError(status, code, message, details = {}) {
  return Object.assign(new Error(message), { status, code, details });
}

export function getVietnamDateParts(date) {
  const d = date instanceof Date ? date : new Date(date);
  const vn = new Date(d.getTime() + 7 * HOUR_MS);
  const yyyy = vn.getUTCFullYear();
  const mm = String(vn.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(vn.getUTCDate()).padStart(2, '0');
  const hour = vn.getUTCHours();
  const minute = vn.getUTCMinutes();
  const jsDay = vn.getUTCDay();
  return {
    isoDate: `${yyyy}-${mm}-${dd}`,
    isoWeekday: jsDay === 0 ? 7 : jsDay,
    minuteOfDay: hour * 60 + minute,
    year: yyyy,
  };
}

export function computeEffectiveBookingStatus(rawStatus, endsAt, now = new Date()) {
  if (rawStatus === 'BOOKED') {
    const endMs = new Date(endsAt).getTime();
    const nowMs = now instanceof Date ? now.getTime() : new Date(now).getTime();
    if (Number.isFinite(endMs) && nowMs >= endMs) {
      return 'AWAITING_CONFIRMATION';
    }
  }
  return rawStatus;
}

export function deriveInitialCreditStatus(booking) {
  if (booking.charged_at) return 'CHARGED';
  if (booking.status === 'BOOKED') return 'HELD';
  return 'UNCHARGED';
}

export function deriveInitialDeltaApplied(booking) {
  return booking.charged_at ? -1 : 0;
}

export function buildCaseCode(seqNumber, now = new Date()) {
  const { year } = getVietnamDateParts(now);
  return `PA-${year}-${String(seqNumber).padStart(3, '0')}`;
}

export function signEvidenceUrlToken(secret, incidentId, evidenceId, expiresUnix) {
  return createHmac('sha256', `${secret}:session-incident-evidence`)
    .update(`${incidentId}:${evidenceId}:${expiresUnix}`)
    .digest('hex');
}

export function verifyEvidenceUrlToken(secret, incidentId, evidenceId, expiresUnix, signature) {
  if (typeof signature !== 'string' || !signature || !Number.isFinite(expiresUnix)) {
    return false;
  }
  const nowUnix = Math.floor(Date.now() / 1000);
  if (expiresUnix < nowUnix || expiresUnix > nowUnix + EVIDENCE_URL_TTL_SECONDS + 30) {
    return false;
  }
  const expected = signEvidenceUrlToken(secret, incidentId, evidenceId, expiresUnix);
  const a = Buffer.from(signature, 'utf8');
  const b = Buffer.from(expected, 'utf8');
  if (a.length !== b.length) return false;
  return timingSafeEqual(a, b);
}

/**
 * Validates magic bytes (JPEG/PNG/WebP only), enforces <= 10MB, and strips EXIF/GPS metadata with Sharp.
 */
export async function processEvidenceImage(inputBuffer, originalFilename = 'evidence') {
  if (!Buffer.isBuffer(inputBuffer) || inputBuffer.length === 0) {
    throw httpError(422, 'VALIDATION_ERROR', 'Tệp ảnh bằng chứng rỗng hoặc không hợp lệ');
  }
  if (inputBuffer.length > EVIDENCE_MAX_BYTES) {
    throw httpError(413, 'EVIDENCE_TOO_LARGE', 'Ảnh bằng chứng vượt quá giới hạn 10 MB');
  }
  const detected = detectImageType(inputBuffer);
  if (!detected || !EVIDENCE_ALLOWED_FORMATS.has(detected.format)) {
    throw httpError(
      422,
      'INVALID_EVIDENCE_FORMAT',
      'Chỉ chấp nhận ảnh định dạng JPEG, PNG hoặc WebP',
    );
  }

  let metadata;
  try {
    metadata = await sharp(inputBuffer, { limitInputPixels: 40_000_000 }).metadata();
  } catch {
    throw httpError(422, 'INVALID_IMAGE', 'Không thể giải mã nội dung ảnh bằng chứng');
  }
  if (!metadata?.width || !metadata?.height) {
    throw httpError(422, 'INVALID_IMAGE', 'Kích thước ảnh bằng chứng không hợp lệ');
  }

  // Re-encode with auto-orient and NO withMetadata() so EXIF/GPS/location tags are stripped completely.
  let pipeline = sharp(inputBuffer, { limitInputPixels: 40_000_000 })
    .rotate()
    .resize({ width: 1920, height: 1920, fit: 'inside', withoutEnlargement: true });

  if (detected.format === 'jpeg') {
    pipeline = pipeline.jpeg({ quality: 82, mozjpeg: true });
  } else if (detected.format === 'png') {
    pipeline = pipeline.png({ compressionLevel: 8 });
  } else {
    pipeline = pipeline.webp({ quality: 82, effort: 5 });
  }

  const out = await pipeline.toBuffer({ resolveWithObject: true });
  return {
    buffer: out.data,
    mimeType: detected.mimeType,
    extension: detected.extension,
    width: out.info.width,
    height: out.info.height,
    sizeBytes: out.data.length,
    originalFilename: String(originalFilename || `evidence.${detected.extension}`).slice(0, 255),
  };
}

export async function generateCaseCode(client, now = new Date()) {
  const res = await client.query(`SELECT nextval('session_incident_code_seq') AS seq`);
  const seq = Number(res.rows[0]?.seq ?? 1);
  return buildCaseCode(seq, now);
}

/**
 * Strictly non-private session snapshot (NEVER contains Member journal, health, injury, or measurements).
 */
export function buildSessionSnapshot(row) {
  return {
    bookingId: row.id,
    entitlementId: row.entitlement_id,
    startsAt: row.starts_at,
    endsAt: row.ends_at,
    bookingDate: row.booking_date ?? getVietnamDateParts(row.starts_at).isoDate,
    bookingStatus: row.status,
    chargedAt: row.charged_at ?? null,
    resolvedAt: row.resolved_at ?? null,
    cancelReasonCode: row.cancel_reason_code ?? null,
    memberId: row.member_id,
    memberName: row.member_name ?? 'Hội viên',
    memberAvatarThumbnailUrl: row.member_avatar_media_id
      ? `/api/v1/users/${row.member_id}/avatar?size=120&v=${row.member_avatar_media_id}`
      : null,
    coachId: row.coach_id,
    coachName: row.coach_name ?? 'Coach',
    coachAvatarThumbnailUrl: row.coach_avatar_media_id
      ? `/api/v1/users/${row.coach_id}/avatar?size=120&v=${row.coach_avatar_media_id}`
      : null,
    planName: row.plan_name ?? 'Gói Coach 1:1',
    totalSessions: row.total_sessions != null ? Number(row.total_sessions) : null,
    remainingSessionsAtOpen: row.remaining_sessions != null ? Number(row.remaining_sessions) : null,
    entitlementStatus: row.entitlement_status ?? null,
    entitlementEndsOn: row.entitlement_ends_on ?? null,
    graceDaysAdded: row.grace_days_added != null ? Number(row.grace_days_added) : 0,
    relationshipStatus: row.relationship_status ?? null,
  };
}

export async function fetchSafeBookingRow(client, bookingId, { forUpdate = false } = {}) {
  const { rows: [row] } = await client.query(
    `SELECT b.id, b.entitlement_id, b.member_id, b.coach_id,
            b.starts_at, b.ends_at, b.booking_date::text AS booking_date,
            b.status, b.charged_at, b.resolved_by, b.resolved_at, b.reason,
            b.review_escalated_at, b.reminder_30m_sent_at, b.reminder_12h_sent_at,
            b.cancel_reason_code,
            m.full_name AS member_name, m.avatar_media_id AS member_avatar_media_id,
            m.status AS member_account_status,
            c.full_name AS coach_name, c.avatar_media_id AS coach_avatar_media_id,
            c.status AS coach_account_status,
            COALESCE(e.plan_name, h.plan_name) AS plan_name,
            e.status AS entitlement_status,
            e.total_sessions, e.remaining_sessions,
            e.starts_on::text AS entitlement_starts_on,
            e.ends_on::text AS entitlement_ends_on,
            e.grace_days_added,
            e.relationship_id,
            r.status AS relationship_status
     FROM coach_bookings b
     JOIN users m ON m.id = b.member_id
     JOIN users c ON c.id = b.coach_id
     JOIN coach_entitlements e ON e.id = b.entitlement_id
     LEFT JOIN coach_payment_holds h ON h.id = e.hold_id
     JOIN coach_relationships r ON r.id = e.relationship_id
     WHERE b.id = $1
     ${forUpdate ? 'FOR UPDATE OF b' : ''}`,
    [bookingId],
  );
  return row ?? null;
}

export async function recordIncidentAudit(client, {
  incidentId,
  actorUserId = null,
  actorRole = 'SYSTEM',
  action,
  summary,
  beforeState = null,
  afterState = null,
  metadata = {},
}) {
  await client.query(
    `INSERT INTO session_incident_audit_logs
       (id, incident_id, actor_user_id, actor_role, action, summary, before_state, after_state, metadata)
     VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb, $8::jsonb, $9::jsonb)`,
    [
      randomUUID(),
      incidentId,
      actorUserId,
      actorRole,
      action,
      summary,
      beforeState ? JSON.stringify(beforeState) : null,
      afterState ? JSON.stringify(afterState) : null,
      JSON.stringify(metadata ?? {}),
    ],
  );
}

/**
 * Counts extra held credits from open incidents whose underlying booking is no longer `BOOKED`
 * (e.g. reopened incident after cancellation), preventing double-counting of `BOOKED` slots.
 */
export async function countExtraHeldIncidentCredits(client, entitlementId, excludeIncidentId = null) {
  const { rows: [row] } = await client.query(
    `SELECT count(*)::int AS count
     FROM session_incidents si
     JOIN coach_bookings b ON b.id = si.booking_id
     WHERE si.entitlement_id = $1
       AND si.credit_status = 'HELD'
       AND si.incident_status <> 'RESOLVED'
       AND b.status <> 'BOOKED'
       AND ($2::uuid IS NULL OR si.id <> $2::uuid)`,
    [entitlementId, excludeIncidentId],
  );
  return Number(row?.count ?? 0);
}

export async function deductEntitlementCreditAtomic(client, entitlementId, actorId) {
  const { rows: [item] } = await client.query(
    `UPDATE coach_entitlements
     SET remaining_sessions = remaining_sessions - 1,
         status = CASE WHEN remaining_sessions = 1 AND status = 'ACTIVE' THEN 'ENDED' ELSE status END,
         ended_at = CASE WHEN remaining_sessions = 1 AND status = 'ACTIVE' THEN statement_timestamp() ELSE ended_at END,
         close_reason = CASE WHEN remaining_sessions = 1 AND status = 'ACTIVE' THEN 'COMPLETED_SESSIONS' ELSE close_reason END
     WHERE id = $1 AND remaining_sessions > 0
     RETURNING *`,
    [entitlementId],
  );
  if (!item) {
    return null;
  }
  if (item.status === 'ENDED' && Number(item.remaining_sessions) === 0) {
    const queued = await client.query(
      `UPDATE coach_entitlements
       SET status = 'ACTIVE',
           starts_on = (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,
           original_ends_on = (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date + duration_days - 1,
           ends_on = (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date + duration_days - 1
       WHERE relationship_id = $1 AND status = 'QUEUED'
       RETURNING id`,
      [item.relationship_id],
    );
    if (!queued.rowCount) {
      await client.query(
        `UPDATE coach_relationships
         SET status = 'ENDED', ended_at = statement_timestamp(),
             ended_by = $2, end_reason = 'Đã dùng hết số buổi Coach'
         WHERE id = $1 AND status IN ('ACTIVE', 'PAUSED')`,
        [item.relationship_id, actorId],
      );
    }
  }
  return item;
}

/**
 * Applies exact transactional credit delta (`targetDelta` in {-1, 0}) relative to
 * `incident.entitlement_delta_applied` so double-charge and double-refund are impossible.
 */
export async function applyIncidentCreditDelta(client, {
  incident,
  targetDelta, // -1 (CHARGED) or 0 (UNCHARGED/REFUNDED)
  actorId,
  isReopen = false,
  excludeBookingId = null,
}) {
  const { rows: [entitlement] } = await client.query(
    `SELECT * FROM coach_entitlements WHERE id = $1 FOR UPDATE`,
    [incident.entitlement_id],
  );
  if (!entitlement) {
    return {
      deltaApplied: 0,
      newDeltaTotal: incident.entitlement_delta_applied,
      remainingBefore: null,
      remainingAfter: null,
      exception: 'NEEDS_RECONCILIATION',
    };
  }

  const remainingBefore = Number(entitlement.remaining_sessions);
  const totalSessions = Number(entitlement.total_sessions);
  const currentDelta = Number(incident.entitlement_delta_applied ?? 0);
  const step = targetDelta - currentDelta;

  if (step === 0) {
    return {
      deltaApplied: 0,
      newDeltaTotal: currentDelta,
      remainingBefore,
      remainingAfter: remainingBefore,
      exception: 'NONE',
    };
  }

  if (step === -1) {
    if (isReopen) {
      const { rows: [reserved] } = await client.query(
        `SELECT count(*)::int AS count FROM coach_bookings
         WHERE entitlement_id = $1 AND status = 'BOOKED'
           AND ($2::uuid IS NULL OR id <> $2::uuid)`,
        [incident.entitlement_id, excludeBookingId],
      );
      const otherHeld = await countExtraHeldIncidentCredits(client, incident.entitlement_id, incident.id);
      const freeCredits = remainingBefore - Number(reserved?.count ?? 0) - otherHeld;
      if (freeCredits < 1) {
        return {
          deltaApplied: 0,
          newDeltaTotal: currentDelta,
          remainingBefore,
          remainingAfter: remainingBefore,
          exception: 'UNRECOVERABLE_USED_CREDIT',
        };
      }
    }
    if (remainingBefore < 1) {
      return {
        deltaApplied: 0,
        newDeltaTotal: currentDelta,
        remainingBefore,
        remainingAfter: remainingBefore,
        exception: 'UNRECOVERABLE_USED_CREDIT',
      };
    }
    const updated = await deductEntitlementCreditAtomic(client, incident.entitlement_id, actorId);
    if (!updated) {
      return {
        deltaApplied: 0,
        newDeltaTotal: currentDelta,
        remainingBefore,
        remainingAfter: remainingBefore,
        exception: 'UNRECOVERABLE_USED_CREDIT',
      };
    }
    return {
      deltaApplied: -1,
      newDeltaTotal: targetDelta,
      remainingBefore,
      remainingAfter: Number(updated.remaining_sessions),
      exception: 'NONE',
    };
  }

  // step === +1 (refund 1 credit back to the original entitlement without exceeding total_sessions)
  if (remainingBefore >= totalSessions) {
    return {
      deltaApplied: 0,
      newDeltaTotal: currentDelta,
      remainingBefore,
      remainingAfter: remainingBefore,
      exception: 'NEEDS_RECONCILIATION',
    };
  }

  const { rows: [refunded] } = await client.query(
    `UPDATE coach_entitlements
     SET remaining_sessions = remaining_sessions + 1
     WHERE id = $1 AND remaining_sessions < total_sessions
     RETURNING remaining_sessions`,
    [incident.entitlement_id],
  );
  if (!refunded) {
    return {
      deltaApplied: 0,
      newDeltaTotal: currentDelta,
      remainingBefore,
      remainingAfter: remainingBefore,
      exception: 'NEEDS_RECONCILIATION',
    };
  }
  return {
    deltaApplied: 1,
    newDeltaTotal: targetDelta,
    remainingBefore,
    remainingAfter: Number(refunded.remaining_sessions),
    exception: 'NONE',
  };
}

/**
 * Validates same-day makeup constraints (§10.3):
 * 1) Same calendar day in Asia/Ho_Chi_Minh as booking.starts_at
 * 2) Ends strictly after booking.ends_at
 * 3) Inside gym opening hours (05:00–22:00 ICT)
 * 4) Inside Coach working hours (when configured for that weekday)
 * 5) Zero overlap with Coach's other BOOKED/COMPLETED bookings or SCHEDULED training_sessions
 */
export async function validateSameDayMakeupWindow(client, { booking, extraMinutes, makeupEndsAt }) {
  const startMs = new Date(booking.starts_at).getTime();
  const baseEndMs = new Date(booking.ends_at).getTime();
  let resolvedEndMs;
  let resolvedExtra;

  if (makeupEndsAt) {
    resolvedEndMs = new Date(makeupEndsAt).getTime();
    if (!Number.isFinite(resolvedEndMs)) {
      throw httpError(422, 'VALIDATION_ERROR', 'Giờ kết thúc bù không hợp lệ');
    }
    resolvedExtra = Math.round((resolvedEndMs - baseEndMs) / MINUTE_MS);
  } else if (Number.isInteger(extraMinutes)) {
    resolvedExtra = extraMinutes;
    resolvedEndMs = baseEndMs + extraMinutes * MINUTE_MS;
  } else {
    throw httpError(422, 'VALIDATION_ERROR', 'Cần cung cấp số phút bù hoặc giờ kết thúc mới');
  }

  if (resolvedExtra < 5 || resolvedExtra > 180 || resolvedEndMs <= baseEndMs) {
    throw httpError(422, 'VALIDATION_ERROR', 'Thời gian bù phải từ 5 đến 180 phút sau giờ kết thúc gốc');
  }

  const startParts = getVietnamDateParts(new Date(startMs));
  const endParts = getVietnamDateParts(new Date(resolvedEndMs));

  if (endParts.isoDate !== startParts.isoDate) {
    throw httpError(
      409,
      'MAKEUP_CROSS_DAY_NOT_ALLOWED',
      'Chỉ hỗ trợ bù thời gian ngay trong cùng ngày, không chuyển sang ngày khác',
    );
  }
  if (startParts.minuteOfDay < GYM_OPEN_MINUTE || endParts.minuteOfDay > GYM_CLOSE_MINUTE) {
    throw httpError(
      409,
      'MAKEUP_OUTSIDE_GYM_HOURS',
      'Khung giờ bù nằm ngoài giờ mở cửa phòng tập (05:00–22:00)',
    );
  }

  // Check Coach working hours for that weekday if Coach has configured slots
  const { rows: slotRows } = await client.query(
    `SELECT start_minute FROM coach_weekly_slots WHERE coach_id = $1 AND weekday = $2 ORDER BY start_minute`,
    [booking.coach_id, startParts.isoWeekday],
  );
  if (slotRows.length > 0) {
    const minStart = Math.min(...slotRows.map((r) => Number(r.start_minute)));
    const maxEnd = Math.max(...slotRows.map((r) => Number(r.start_minute) + 90));
    if (startParts.minuteOfDay < minStart || endParts.minuteOfDay > maxEnd) {
      throw httpError(
        409,
        'MAKEUP_OUTSIDE_COACH_HOURS',
        'Khung giờ bù nằm ngoài giờ làm việc của Coach trong ngày này',
      );
    }
  }

  const resolvedEndIso = new Date(resolvedEndMs).toISOString();
  const baseEndIso = new Date(baseEndMs).toISOString();

  // Check overlap with other bookings of the same Coach
  const { rows: bookingConflicts } = await client.query(
    `SELECT id FROM coach_bookings
     WHERE coach_id = $1 AND id <> $2 AND status IN ('BOOKED', 'COMPLETED')
       AND starts_at < $4::timestamptz AND ends_at > $3::timestamptz
     LIMIT 1`,
    [booking.coach_id, booking.id, baseEndIso, resolvedEndIso],
  );
  if (bookingConflicts.length > 0) {
    throw httpError(
      409,
      'MAKEUP_SLOT_CONFLICT',
      'Khung giờ bù bị trùng với buổi tập khác của Coach',
    );
  }

  // Check overlap with legacy scheduled training sessions if present
  const { rows: sessionConflicts } = await client.query(
    `SELECT t.id FROM training_sessions t
     JOIN coach_relationships r ON r.id = t.relationship_id
     WHERE r.coach_id = $1 AND t.status = 'SCHEDULED'
       AND t.scheduled_start_at < $3::timestamptz
       AND COALESCE(t.scheduled_end_at, t.scheduled_start_at + interval '90 minutes') > $2::timestamptz
     LIMIT 1`,
    [booking.coach_id, baseEndIso, resolvedEndIso],
  ).catch(() => ({ rows: [] }));
  if (sessionConflicts.length > 0) {
    throw httpError(
      409,
      'MAKEUP_SLOT_CONFLICT',
      'Khung giờ bù bị trùng với lịch tập đã cam kết của Coach',
    );
  }

  return {
    extraMinutes: resolvedExtra,
    makeupEndsAt: resolvedEndIso,
  };
}

export function formatEntry(row) {
  return {
    id: row.id,
    incidentId: row.incident_id,
    entryType: row.entry_type,
    authorUserId: row.author_user_id ?? null,
    authorName: row.author_name ?? null,
    authorRole: row.author_role,
    sourceChannel: row.source_channel,
    recordedByAdminId: row.recorded_by_admin_id ?? null,
    recordedByAdminName: row.recorded_by_admin_name ?? null,
    subjectPartyRole: row.subject_party_role ?? null,
    issueTypes: Array.isArray(row.issue_types) ? row.issue_types : [],
    sessionOutcome: row.session_outcome ?? null,
    desiredOutcomes: Array.isArray(row.desired_outcomes) ? row.desired_outcomes : [],
    occurredAtNote: row.occurred_at_note ?? null,
    content: row.content,
    attendanceSelfReport: row.attendance_self_report ?? null,
    isLate: Boolean(row.is_late),
    deadlineAtSubmission: row.deadline_at_submission ?? null,
    createdAt: row.created_at,
  };
}

export function formatProposal(row) {
  return {
    id: row.id,
    incidentId: row.incident_id,
    version: Number(row.version),
    proposalType: row.proposal_type,
    proposedByUserId: row.proposed_by_user_id,
    proposedByName: row.proposed_by_name ?? null,
    proposedByRole: row.proposed_by_role,
    targetResponderRole: row.target_responder_role,
    summary: row.summary,
    extraMinutes: row.extra_minutes != null ? Number(row.extra_minutes) : null,
    makeupEndsAt: row.makeup_ends_at ?? null,
    status: row.status,
    respondedByUserId: row.responded_by_user_id ?? null,
    respondedAt: row.responded_at ?? null,
    responseNote: row.response_note ?? null,
    makeupConfirmedByUserIds: Array.isArray(row.makeup_confirmed_by_user_ids)
      ? row.makeup_confirmed_by_user_ids
      : [],
    makeupExecutedAt: row.makeup_executed_at ?? null,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

export function formatEvidence(row) {
  const isPurged = row.status === 'PURGED';
  return {
    id: row.id,
    incidentId: row.incident_id,
    entryId: row.entry_id ?? null,
    mediaAssetId: isPurged ? null : (row.media_asset_id ?? null),
    uploaderUserId: row.uploader_user_id,
    uploaderName: row.uploader_name ?? null,
    uploaderRole: row.uploader_role,
    originalFilename: row.original_filename,
    fileSizeBytes: Number(row.file_size_bytes),
    mimeType: row.mime_type,
    status: row.status,
    purgedAt: row.purged_at ?? null,
    expiredLabel: isPurged ? 'Bằng chứng đã hết thời hạn lưu' : null,
    createdAt: row.created_at,
  };
}

export function formatResolution(row) {
  return {
    id: row.id,
    incidentId: row.incident_id,
    cycleNumber: Number(row.cycle_number),
    settlementType: row.settlement_type,
    decisionCode: row.decision_code,
    bookingStatusBefore: row.booking_status_before,
    bookingStatusAfter: row.booking_status_after,
    creditStatusBefore: row.credit_status_before,
    creditStatusAfter: row.credit_status_after,
    sessionCancelReason: row.session_cancel_reason ?? null,
    entitlementDelta: Number(row.entitlement_delta),
    remainingSessionsBefore: row.remaining_sessions_before != null ? Number(row.remaining_sessions_before) : null,
    remainingSessionsAfter: row.remaining_sessions_after != null ? Number(row.remaining_sessions_after) : null,
    violationNoted: Boolean(row.violation_noted),
    violationNote: row.violation_note ?? null,
    followUpAction: row.follow_up_action ?? 'NONE',
    reconciliationException: row.reconciliation_exception ?? 'NONE',
    reason: row.reason,
    decidedByUserId: row.decided_by_user_id,
    decidedByName: row.decided_by_name ?? null,
    decidedByRole: row.decided_by_role,
    supersededByReopenAt: row.superseded_by_reopen_at ?? null,
    reopenReason: row.reopen_reason ?? null,
    reopenedByAdminId: row.reopened_by_admin_id ?? null,
    createdAt: row.created_at,
  };
}

export function formatAuditLog(row) {
  return {
    id: row.id,
    incidentId: row.incident_id,
    actorUserId: row.actor_user_id ?? null,
    actorName: row.actor_name ?? null,
    actorRole: row.actor_role,
    action: row.action,
    summary: row.summary,
    beforeState: row.before_state ?? null,
    afterState: row.after_state ?? null,
    metadata: row.metadata ?? {},
    createdAt: row.created_at,
  };
}

export function formatIncidentSummary(row, now = new Date()) {
  const nowMs = now instanceof Date ? now.getTime() : new Date(now).getTime();
  const bookingStatus = computeEffectiveBookingStatus(
    row.booking_status ?? row.session_snapshot?.bookingStatus ?? 'BOOKED',
    row.booking_ends_at ?? row.session_snapshot?.endsAt,
    now,
  );
  const slaMs = row.admin_sla_deadline_at ? new Date(row.admin_sla_deadline_at).getTime() : null;
  const isOverdueSla = row.incident_status === 'ADMIN_REVIEW' && slaMs != null && nowMs > slaMs;
  const expMs = row.explanation_deadline_at ? new Date(row.explanation_deadline_at).getTime() : null;
  const isExplanationOverdue = row.incident_status === 'AWAITING_EXPLANATION' && expMs != null && nowMs > expMs;

  return {
    id: row.id,
    caseCode: row.case_code,
    bookingId: row.booking_id,
    entitlementId: row.entitlement_id,
    memberId: row.member_id,
    coachId: row.coach_id,
    memberName: row.member_name ?? row.session_snapshot?.memberName ?? 'Hội viên',
    coachName: row.coach_name ?? row.session_snapshot?.coachName ?? 'Coach',
    openedByUserId: row.opened_by_user_id,
    openedByRole: row.opened_by_role,
    primaryIssueType: row.primary_issue_type,
    issueTypes: Array.isArray(row.issue_types) ? row.issue_types : [],
    sessionOutcome: row.session_outcome,
    desiredOutcomes: Array.isArray(row.desired_outcomes) ? row.desired_outcomes : [],
    bookingStatus,
    rawBookingStatus: row.booking_status ?? row.session_snapshot?.bookingStatus ?? 'BOOKED',
    incidentStatus: row.incident_status,
    creditStatus: row.credit_status,
    sessionCancelReason: row.session_cancel_reason ?? null,
    settlementType: row.settlement_type ?? null,
    blocksCoachConfirm: Boolean(row.blocks_coach_confirm) && row.incident_status !== 'RESOLVED',
    conductMonitoringFlag: Boolean(row.conduct_monitoring_flag),
    selfRefundMonitoringFlag: Boolean(row.self_refund_monitoring_flag),
    reconciliationFlag: Boolean(row.reconciliation_flag),
    reconciliationNote: row.reconciliation_note ?? null,
    hasCompletedSelfRefund: Boolean(row.has_completed_self_refund),
    explanationDeadlineAt: row.explanation_deadline_at ?? null,
    expectedExplanationByRole: row.expected_explanation_by_role ?? null,
    isExplanationOverdue,
    adminReviewEnteredAt: row.admin_review_entered_at ?? null,
    adminSlaDeadlineAt: row.admin_sla_deadline_at ?? null,
    isOverdueSla,
    reopenCount: Number(row.reopen_count ?? 0),
    reconsiderationRequestedAt: row.reconsideration_requested_at ?? null,
    resolvedAt: row.resolved_at ?? null,
    evidencePurgeAt: row.evidence_purge_at ?? null,
    evidencePurgedAt: row.evidence_purged_at ?? null,
    evidenceCount: row.evidence_count != null ? Number(row.evidence_count) : undefined,
    sessionStartsAt: row.booking_starts_at ?? row.session_snapshot?.startsAt ?? null,
    sessionEndsAt: row.booking_ends_at ?? row.session_snapshot?.endsAt ?? null,
    planName: row.plan_name ?? row.session_snapshot?.planName ?? null,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

export async function getCurrentCycleStart(client, incidentId) {
  const { rows: [row] } = await client.query(
    `SELECT created_at FROM session_incident_audit_logs
     WHERE incident_id = $1 AND action = 'ADMIN_REOPENED'
     ORDER BY created_at DESC LIMIT 1`,
    [incidentId],
  );
  return row?.created_at ?? null;
}

export async function loadIncidentDetail(client, incidentId, viewerUser, now = new Date()) {
  const { rows: [inc] } = await client.query(
    `SELECT si.*,
            b.status AS booking_status, b.starts_at AS booking_starts_at, b.ends_at AS booking_ends_at,
            b.charged_at AS booking_charged_at, b.resolved_at AS booking_resolved_at,
            b.cancel_reason_code AS booking_cancel_reason_code,
            m.full_name AS member_name, c.full_name AS coach_name,
            COALESCE(e.plan_name, h.plan_name) AS plan_name,
            e.remaining_sessions, e.total_sessions, e.status AS entitlement_status,
            e.ends_on::text AS entitlement_ends_on, e.grace_days_added,
            r.status AS relationship_status
     FROM session_incidents si
     JOIN coach_bookings b ON b.id = si.booking_id
     JOIN users m ON m.id = si.member_id
     JOIN users c ON c.id = si.coach_id
     JOIN coach_entitlements e ON e.id = si.entitlement_id
     LEFT JOIN coach_payment_holds h ON h.id = e.hold_id
     JOIN coach_relationships r ON r.id = e.relationship_id
     WHERE si.id = $1`,
    [incidentId],
  );
  if (!inc) return null;

  // §10.6 strict participant / ADMIN access check
  const isAdmin = viewerUser.role === 'ADMIN';
  const isMember = viewerUser.role === 'MEMBER' && inc.member_id === viewerUser.id;
  const isCoach = viewerUser.role === 'COACH' && inc.coach_id === viewerUser.id;
  if (!isAdmin && !isMember && !isCoach) {
    throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền truy cập hồ sơ phản ánh này');
  }

  const entriesRes = await client.query(
    `SELECT e.*, u.full_name AS author_name, adm.full_name AS recorded_by_admin_name
     FROM session_incident_entries e
     LEFT JOIN users u ON u.id = e.author_user_id
     LEFT JOIN users adm ON adm.id = e.recorded_by_admin_id
     WHERE e.incident_id = $1
     ORDER BY e.created_at ASC`,
    [incidentId],
  );
  const proposalsRes = await client.query(
    `SELECT p.*, u.full_name AS proposed_by_name
     FROM session_incident_proposals p
     JOIN users u ON u.id = p.proposed_by_user_id
     WHERE p.incident_id = $1
     ORDER BY p.version DESC`,
    [incidentId],
  );
  const evidenceRes = await client.query(
    `SELECT ev.*, u.full_name AS uploader_name
     FROM session_incident_evidence ev
     JOIN users u ON u.id = ev.uploader_user_id
     WHERE ev.incident_id = $1
       AND (ev.status IN ('ATTACHED', 'PURGED') OR ev.uploader_user_id = $2)
     ORDER BY ev.created_at ASC`,
    [incidentId, viewerUser.id],
  );
  const resolutionsRes = await client.query(
    `SELECT res.*, u.full_name AS decided_by_name
     FROM session_incident_resolutions res
     JOIN users u ON u.id = res.decided_by_user_id
     WHERE res.incident_id = $1
     ORDER BY res.cycle_number DESC`,
    [incidentId],
  );
  const auditRes = await client.query(
    `SELECT a.*, u.full_name AS actor_name
     FROM session_incident_audit_logs a
     LEFT JOIN users u ON u.id = a.actor_user_id
     WHERE a.incident_id = $1
     ORDER BY a.created_at ASC`,
    [incidentId],
  );

  const nowMs = now instanceof Date ? now.getTime() : new Date(now).getTime();
  const reportDeadlineAt = new Date(new Date(inc.booking_ends_at).getTime() + REPORT_WINDOW_HOURS * HOUR_MS).toISOString();
  const withinReportWindow = nowMs <= Date.parse(reportDeadlineAt);
  const isOpen = inc.incident_status !== 'RESOLVED';
  const myActiveEvidenceCount = evidenceRes.rows.filter(
    (ev) => ev.uploader_user_id === viewerUser.id && ['STAGED', 'ATTACHED'].includes(ev.status),
  ).length;
  const activeProposal = proposalsRes.rows.find((p) =>
    ['PENDING', 'ACCEPTED_AWAITING_EXECUTION'].includes(p.status),
  ) ?? null;

  const resolutions = resolutionsRes.rows.map(formatResolution);
  const currentResolution = resolutions.find((r) => r.id === inc.current_resolution_id) ?? null;
  const previousResolutions = resolutions.filter((r) => r.id !== inc.current_resolution_id);

  const isHistoricalAccess = !isAdmin && inc.relationship_status !== 'ACTIVE';

  // Compute current cycle start (since latest ADMIN_REOPENED, or start of incident)
  let cycleStartMs = 0;
  for (const a of auditRes.rows) {
    if (a.action === 'ADMIN_REOPENED') {
      const ts = new Date(a.created_at).getTime();
      if (Number.isFinite(ts) && ts > cycleStartMs) cycleStartMs = ts;
    }
  }
  const inCurrentCycle = (row) => {
    const ts = new Date(row.created_at).getTime();
    return Number.isFinite(ts) && ts >= cycleStartMs;
  };
  const viewerExpectedRole =
    inc.expected_explanation_by_role === 'BOTH' ||
    inc.expected_explanation_by_role === viewerUser.role ||
    (!inc.expected_explanation_by_role && inc.opened_by_role !== viewerUser.role);
  const hasSubmittedExplanation = !isAdmin && entriesRes.rows.some(
    (e) => e.entry_type === 'EXPLANATION' && e.author_user_id === viewerUser.id && inCurrentCycle(e),
  );
  const canSubmitExplanation = Boolean(
    isOpen && !isAdmin && viewerExpectedRole && !hasSubmittedExplanation,
  );
  const myProposalsThisCycle = isAdmin
    ? 0
    : proposalsRes.rows.filter((p) => p.proposed_by_user_id === viewerUser.id && inCurrentCycle(p)).length;
  const hasPendingProposalByMe = !isAdmin && proposalsRes.rows.some(
    (p) => p.proposed_by_user_id === viewerUser.id && p.status === 'PENDING' && inCurrentCycle(p),
  );
  const mySupplementsThisCycle = isAdmin
    ? 0
    : entriesRes.rows.filter(
      (e) => e.entry_type === 'SUPPLEMENT' && e.author_user_id === viewerUser.id && inCurrentCycle(e),
    ).length;
  const remainingSupplements = isAdmin
    ? SUPPLEMENT_MAX_PER_CYCLE
    : Math.max(0, SUPPLEMENT_MAX_PER_CYCLE - mySupplementsThisCycle);
  const canSendProposal = Boolean(
    isOpen &&
    (isCoach || isAdmin) &&
    !hasPendingProposalByMe &&
    (isAdmin || myProposalsThisCycle < PROPOSAL_MAX_PER_CYCLE) &&
    !canSubmitExplanation,
  );
  const alreadyEscalated = inc.incident_status === 'ADMIN_REVIEW';

  return {
    ...formatIncidentSummary(inc, now),
    sessionSnapshot: inc.session_snapshot ?? {},
    packageSummary: {
      entitlementId: inc.entitlement_id,
      planName: inc.plan_name ?? inc.session_snapshot?.planName ?? 'Gói Coach 1:1',
      status: inc.entitlement_status,
      remainingSessions: Number(inc.remaining_sessions),
      totalSessions: Number(inc.total_sessions),
      endsOn: inc.entitlement_ends_on ?? null,
      graceDaysAdded: Number(inc.grace_days_added ?? 0),
    },
    entries: entriesRes.rows.map(formatEntry),
    proposals: proposalsRes.rows.map(formatProposal),
    activeProposal: activeProposal ? formatProposal(activeProposal) : null,
    evidence: evidenceRes.rows.map(formatEvidence),
    currentResolution,
    previousResolutions,
    auditLogs: auditRes.rows.map(formatAuditLog),
    reportDeadlineAt,
    permissions: {
      viewerRole: viewerUser.role,
      isHistoricalAccess,
      isReadOnly: !isOpen && !isAdmin,
      canExplain: canSubmitExplanation,
      canSubmitExplanation,
      hasSubmittedExplanation,
      canSupplement: isOpen && !isAdmin && remainingSupplements > 0,
      remainingSupplements,
      canCounterReport: isOpen && !isAdmin && withinReportWindow,
      canUploadEvidence: isOpen && !isAdmin && myActiveEvidenceCount < EVIDENCE_MAX_PER_USER,
      remainingEvidenceQuota: Math.max(0, EVIDENCE_MAX_PER_USER - myActiveEvidenceCount),
      canPropose: canSendProposal,
      canSendProposal,
      hasPendingProposalByMe,
      canRespondProposal: Boolean(
        isOpen &&
        activeProposal &&
        activeProposal.status === 'PENDING' &&
        !isAdmin &&
        activeProposal.target_responder_role === viewerUser.role,
      ),
      canConfirmMakeupDone: Boolean(
        isOpen &&
        activeProposal &&
        activeProposal.status === 'ACCEPTED_AWAITING_EXECUTION' &&
        (isMember || isCoach || isAdmin),
      ),
      canEscalate: isOpen && !isAdmin && !alreadyEscalated,
      alreadyEscalated,
      canRequestReconsideration: !isOpen && !isAdmin && withinReportWindow && !inc.reconsideration_requested_at,
      canAdminResolve: isAdmin && isOpen,
      canAdminReopen: isAdmin && !isOpen,
      canAdminAddOfflineStatement: isAdmin,
      canViewPrivateJournal: false, // Hard privacy invariant §1, §10.6
    },
  };
}

export async function emitIncidentNotifications(client, collector, {
  recipients,
  kind,
  subjectId,
  incidentId,
  bookingId,
  caseCode,
  title,
  body,
  metadata = {},
  dedupeKey = null,
}) {
  for (const recipient of recipients) {
    if (!recipient?.userId) continue;
    const isCoach = recipient.role === 'COACH';
    const isAdmin = recipient.role === 'ADMIN';
    const route = isAdmin
      ? `#/admin/session-incidents/${encodeURIComponent(incidentId)}`
      : `${isCoach ? '/coach' : '/member'}/features/incidents/${encodeURIComponent(incidentId)}`;
    await dispatchNotification({
      database: client,
      client,
      collector,
      userId: recipient.userId,
      kind,
      category: 'COACH',
      subjectId: subjectId ?? incidentId,
      title,
      body,
      actionRoute: route,
      metadata: {
        incidentId,
        bookingId,
        caseCode,
        ...metadata,
      },
      dedupeKey: dedupeKey ? `${dedupeKey}:${recipient.userId}` : null,
      bypassPreferences: true,
      highPriority: true,
    });
  }
}

export async function notifyActiveAdmins(client, collector, payload) {
  const { rows: admins } = await client.query(
    `SELECT id FROM users WHERE role = 'ADMIN' AND status = 'ACTIVE'`,
  );
  if (!admins.length) return;
  await emitIncidentNotifications(client, collector, {
    ...payload,
    recipients: admins.map((a) => ({ userId: a.id, role: 'ADMIN' })),
  });
}

/**
 * Scheduled maintenance tick for session confirmation reminders, overdue escalation,
 * explanation timeout -> ADMIN_REVIEW, 24h orphan evidence cleanup, and 180d evidence purge.
 */
export async function runSessionIncidentMaintenanceTick({
  database,
  realtime = null,
  fcm = null,
  imageStorage = null,
  now = new Date(),
} = {}) {
  const stats = {
    reminders30mSent: 0,
    reminders12hSent: 0,
    overdueEscalated: 0,
    explanationsTimedOut: 0,
    orphansCleaned: 0,
    evidencePurged: 0,
  };
  if (!database?.query) return stats;

  const nowIso = now instanceof Date ? now.toISOString() : new Date(now).toISOString();

  // 1. +30m Coach reminder (only once, skip if already confirmed, past +24h, or open incident exists)
  const r30 = await database.query(
    `UPDATE coach_bookings b
     SET reminder_30m_sent_at = $1::timestamptz
     FROM users m, users c
     WHERE b.status = 'BOOKED'
       AND b.reminder_30m_sent_at IS NULL
       AND b.review_escalated_at IS NULL
       AND $1::timestamptz >= b.ends_at + interval '30 minutes'
       AND $1::timestamptz < b.ends_at + interval '24 hours'
       AND m.id = b.member_id
       AND c.id = b.coach_id AND c.status = 'ACTIVE'
       AND NOT EXISTS (
         SELECT 1 FROM session_incidents si
         WHERE si.booking_id = b.id AND si.incident_status <> 'RESOLVED'
       )
     RETURNING b.id, b.coach_id, b.starts_at, m.full_name AS member_name`,
    [nowIso],
  ).catch(() => ({ rows: [] }));

  for (const row of r30.rows ?? []) {
    const timeLabel = formatVnDateTime(row.starts_at);
    const sent = await dispatchNotification({
      database,
      realtime,
      fcm,
      userId: row.coach_id,
      kind: 'SESSION_REMINDER_30M',
      category: 'COACH',
      subjectId: row.id,
      title: 'Nhắc xác nhận buổi tập PT',
      body: `Buổi tập lúc ${timeLabel} cùng ${row.member_name} đã kết thúc 30 phút. Vui lòng xác nhận hoàn thành hoặc báo sự cố.`,
      actionRoute: `/coach/features/sessions/detail?bookingId=${encodeURIComponent(row.id)}`,
      metadata: { bookingId: row.id },
      dedupeKey: `session_rem_30m:${row.id}`,
      bypassPreferences: true,
      highPriority: true,
    });
    if (sent) stats.reminders30mSent += 1;
  }

  // 2. +12h Coach reminder (only once, skip if already escalated or incident exists)
  const r12 = await database.query(
    `UPDATE coach_bookings b
     SET reminder_12h_sent_at = $1::timestamptz
     FROM users m, users c
     WHERE b.status = 'BOOKED'
       AND b.reminder_12h_sent_at IS NULL
       AND b.review_escalated_at IS NULL
       AND $1::timestamptz >= b.ends_at + interval '12 hours'
       AND $1::timestamptz < b.ends_at + interval '24 hours'
       AND m.id = b.member_id
       AND c.id = b.coach_id AND c.status = 'ACTIVE'
       AND NOT EXISTS (
         SELECT 1 FROM session_incidents si
         WHERE si.booking_id = b.id AND si.incident_status <> 'RESOLVED'
       )
     RETURNING b.id, b.coach_id, b.starts_at, m.full_name AS member_name`,
    [nowIso],
  ).catch(() => ({ rows: [] }));

  for (const row of r12.rows ?? []) {
    const timeLabel = formatVnDateTime(row.starts_at);
    const sent = await dispatchNotification({
      database,
      realtime,
      fcm,
      userId: row.coach_id,
      kind: 'SESSION_REMINDER_12H',
      category: 'COACH',
      subjectId: row.id,
      title: 'Nhắc lần 2: Xác nhận buổi tập PT',
      body: `Buổi tập lúc ${timeLabel} cùng ${row.member_name} còn dưới 12 giờ trước khi chuyển Admin kiểm tra.`,
      actionRoute: `/coach/features/sessions/detail?bookingId=${encodeURIComponent(row.id)}`,
      metadata: { bookingId: row.id },
      dedupeKey: `session_rem_12h:${row.id}`,
      bypassPreferences: true,
      highPriority: true,
    });
    if (sent) stats.reminders12hSent += 1;
  }

  // 3. +24h overdue escalation (DO NOT auto-complete or auto-charge!)
  const escalated = await database.query(
    `UPDATE coach_bookings b
     SET review_escalated_at = $1::timestamptz
     FROM users m, users c
     WHERE b.status = 'BOOKED'
       AND b.review_escalated_at IS NULL
       AND $1::timestamptz >= b.ends_at + interval '24 hours'
       AND m.id = b.member_id
       AND c.id = b.coach_id
       AND NOT EXISTS (
         SELECT 1 FROM session_incidents si
         WHERE si.booking_id = b.id AND si.incident_status <> 'RESOLVED'
       )
     RETURNING b.id, b.coach_id, b.member_id, b.starts_at,
               m.full_name AS member_name, c.full_name AS coach_name`,
    [nowIso],
  ).catch(() => ({ rows: [] }));

  if ((escalated.rows ?? []).length > 0) {
    const { rows: admins } = await database.query(
      `SELECT id FROM users WHERE role = 'ADMIN' AND status = 'ACTIVE'`,
    ).catch(() => ({ rows: [] }));
    for (const row of escalated.rows) {
      stats.overdueEscalated += 1;
      const timeLabel = formatVnDateTime(row.starts_at);
      await dispatchNotification({
        database,
        realtime,
        fcm,
        userId: row.coach_id,
        kind: 'SESSION_OVERDUE_ADMIN_REVIEW',
        category: 'COACH',
        subjectId: row.id,
        title: 'Buổi tập đã chuyển Admin kiểm tra',
        body: `Buổi tập lúc ${timeLabel} cùng ${row.member_name} đã quá 24 giờ chưa xác nhận. Bạn không thể tự xác nhận muộn.`,
        actionRoute: `/coach/features/sessions/detail?bookingId=${encodeURIComponent(row.id)}`,
        metadata: { bookingId: row.id },
        dedupeKey: `session_overdue_coach:${row.id}`,
        bypassPreferences: true,
        highPriority: true,
      });
      for (const admin of admins) {
        await dispatchNotification({
          database,
          realtime,
          fcm,
          userId: admin.id,
          kind: 'SESSION_OVERDUE_ADMIN_REVIEW',
          category: 'COACH',
          subjectId: row.id,
          title: 'Buổi PT quá hạn 24h chưa xác nhận',
          body: `Buổi tập lúc ${timeLabel} (${row.member_name} · Coach ${row.coach_name}) cần Admin kiểm tra.`,
          actionRoute: `#/admin/coach-schedule?tab=review&bookingId=${encodeURIComponent(row.id)}`,
          metadata: { bookingId: row.id },
          dedupeKey: `session_overdue_admin:${row.id}:${admin.id}`,
          bypassPreferences: true,
          highPriority: true,
        });
      }
    }
  }

  // 4. 24h explanation deadline expired -> ADMIN_REVIEW (never auto-conclude fault!)
  const timedOut = await database.query(
    `UPDATE session_incidents
     SET incident_status = 'ADMIN_REVIEW',
         admin_review_entered_at = COALESCE(admin_review_entered_at, $1::timestamptz),
         admin_sla_deadline_at = COALESCE(admin_sla_deadline_at, $1::timestamptz + interval '48 hours')
     WHERE incident_status IN ('SUBMITTED', 'AWAITING_EXPLANATION')
       AND explanation_deadline_at IS NOT NULL
       AND explanation_deadline_at <= $1::timestamptz
     RETURNING id, case_code, booking_id, member_id, coach_id`,
    [nowIso],
  ).catch(() => ({ rows: [] }));

  for (const inc of timedOut.rows ?? []) {
    stats.explanationsTimedOut += 1;
    await recordIncidentAudit(database, {
      incidentId: inc.id,
      actorRole: 'SYSTEM',
      action: 'EXPLANATION_DEADLINE_EXPIRED',
      summary: 'Hết hạn giải trình 24 giờ — chuyển Admin xem xét (không tự kết luận lỗi).',
      afterState: { incidentStatus: 'ADMIN_REVIEW' },
    }).catch(() => {});
    const collector = createPostCommitNotificationCollector();
    await notifyActiveAdmins(database, collector, {
      kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
      incidentId: inc.id,
      bookingId: inc.booking_id,
      caseCode: inc.case_code,
      title: `Hồ sơ ${inc.case_code} hết hạn giải trình`,
      body: 'Đã hết 24 giờ chờ giải trình, hồ sơ được chuyển sang Admin xem xét.',
      dedupeKey: `incident_exp_timeout:${inc.id}`,
    });
    await collector.flush({ database, realtime, fcm }).catch(() => {});
  }

  // 5. 24h orphan STAGED evidence cleanup
  const orphans = await database.query(
    `SELECT ev.id, ev.media_asset_id, ma.storage_key
     FROM session_incident_evidence ev
     LEFT JOIN media_assets ma ON ma.id = ev.media_asset_id
     WHERE ev.status = 'STAGED'
       AND ev.created_at <= $1::timestamptz - interval '24 hours'
     LIMIT 100`,
    [nowIso],
  ).catch(() => ({ rows: [] }));

  for (const ev of orphans.rows ?? []) {
    await database.query(`DELETE FROM session_incident_evidence WHERE id = $1`, [ev.id]).catch(() => {});
    if (ev.media_asset_id) {
      await database.query(`DELETE FROM media_assets WHERE id = $1`, [ev.media_asset_id]).catch(() => {});
    }
    if (ev.storage_key && imageStorage && typeof imageStorage.remove === 'function') {
      await imageStorage.remove(ev.storage_key).catch(() => {});
    }
    stats.orphansCleaned += 1;
  }

  // 6. 180-day post-resolution evidence purge (only when RESOLVED and purge time reached)
  const purgeTargets = await database.query(
    `SELECT si.id AS incident_id, ev.id AS evidence_id, ev.media_asset_id, ma.storage_key
     FROM session_incidents si
     JOIN session_incident_evidence ev ON ev.incident_id = si.id
     LEFT JOIN media_assets ma ON ma.id = ev.media_asset_id
     WHERE si.incident_status = 'RESOLVED'
       AND si.evidence_purge_at IS NOT NULL
       AND si.evidence_purge_at <= $1::timestamptz
       AND si.evidence_purged_at IS NULL
       AND ev.status = 'ATTACHED'
     LIMIT 200`,
    [nowIso],
  ).catch(() => ({ rows: [] }));

  const purgedIncidentIds = new Set();
  for (const row of purgeTargets.rows ?? []) {
    await database.query(
      `UPDATE session_incident_evidence
       SET status = 'PURGED', purged_at = $2::timestamptz, media_asset_id = NULL
       WHERE id = $1`,
      [row.evidence_id, nowIso],
    ).catch(() => {});
    if (row.media_asset_id) {
      await database.query(
        `UPDATE media_assets SET status = 'DELETED', deleted_at = $2::timestamptz WHERE id = $1`,
        [row.media_asset_id, nowIso],
      ).catch(() => {});
    }
    if (row.storage_key && imageStorage && typeof imageStorage.remove === 'function') {
      await imageStorage.remove(row.storage_key).catch(() => {});
    }
    purgedIncidentIds.add(row.incident_id);
    stats.evidencePurged += 1;
  }

  // Mark incidents whose evidence is fully purged (or resolved >180d with no attached evidence left)
  const readyIncidents = await database.query(
    `UPDATE session_incidents si
     SET evidence_purged_at = $1::timestamptz
     WHERE si.incident_status = 'RESOLVED'
       AND si.evidence_purge_at IS NOT NULL
       AND si.evidence_purge_at <= $1::timestamptz
       AND si.evidence_purged_at IS NULL
       AND NOT EXISTS (
         SELECT 1 FROM session_incident_evidence ev
         WHERE ev.incident_id = si.id AND ev.status = 'ATTACHED'
       )
     RETURNING si.id`,
    [nowIso],
  ).catch(() => ({ rows: [] }));

  for (const inc of readyIncidents.rows ?? []) {
    if (purgedIncidentIds.has(inc.id)) {
      await recordIncidentAudit(database, {
        incidentId: inc.id,
        actorRole: 'SYSTEM',
        action: 'EVIDENCE_PURGED_180D',
        summary: 'Đã xóa ảnh bằng chứng khỏi kho lưu trữ sau 180 ngày kể từ lần giải quyết gần nhất.',
      }).catch(() => {});
    }
  }

  return stats;
}

export async function storeIncidentEvidenceFile({
  imageStorage,
  mediaId,
  processed,
}) {
  const storageKey = buildMediaStorageKey('SESSION_INCIDENT', mediaId, processed.extension);
  await imageStorage.put(storageKey, processed.buffer, processed.mimeType);
  return storageKey;
}
