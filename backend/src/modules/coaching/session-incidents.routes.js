import { randomUUID } from 'node:crypto';
import { Router, raw } from 'express';
import multer from 'multer';
import { z } from 'zod';

import {
  createPostCommitNotificationCollector,
  dispatchNotification,
  formatVnDateTime,
} from '../../services/notification-dispatcher.js';
import { createAuthentication } from '../users/users.routes.js';
import {
  ADMIN_DECISION_CODES,
  ADMIN_SLA_HOURS,
  CONFIRM_WINDOW_HOURS,
  CONDUCT_ISSUE_TYPES,
  DAY_MS,
  DESIRED_OUTCOMES,
  EVIDENCE_MAX_BYTES,
  EVIDENCE_MAX_PER_USER,
  EVIDENCE_RETENTION_DAYS,
  EVIDENCE_URL_TTL_SECONDS,
  EXPLANATION_WINDOW_HOURS,
  FOLLOW_UP_ACTIONS,
  HOUR_MS,
  IMMEDIATE_ADMIN_REVIEW_ISSUES,
  ISSUE_TYPES,
  PROPOSAL_MAX_PER_CYCLE,
  PROPOSAL_TYPES,
  REPORT_WINDOW_HOURS,
  SESSION_OUTCOMES,
  SOURCE_CHANNELS,
  SUPPLEMENT_DEDUPE_WINDOW_MS,
  SUPPLEMENT_MAX_PER_CYCLE,
  applyIncidentCreditDelta,
  buildSessionSnapshot,
  computeEffectiveBookingStatus,
  deductEntitlementCreditAtomic,
  deriveInitialCreditStatus,
  deriveInitialDeltaApplied,
  emitIncidentNotifications,
  fetchSafeBookingRow,
  formatEntry,
  formatEvidence,
  formatIncidentSummary,
  formatProposal,
  generateCaseCode,
  getCurrentCycleStart,
  httpError,
  loadIncidentDetail,
  notifyActiveAdmins,
  processEvidenceImage,
  recordIncidentAudit,
  signEvidenceUrlToken,
  storeIncidentEvidenceFile,
  validateSameDayMakeupWindow,
  verifyEvidenceUrlToken,
} from './session-incidents.service.js';

const CREDIT_STATUS_VI = {
  UNCHARGED: 'Chưa trừ',
  HELD: 'Giữ chờ xử lý',
  CHARGED: 'Đã trừ',
  REFUNDED: 'Đã trả',
};

const PROPOSAL_TYPE_VI = {
  REFUND_AND_CANCEL: 'Trả lượt / Hủy buổi',
  SAME_DAY_MAKEUP: 'Bù thời gian trong ngày',
  CONFIRM_COMPLETED: 'Xác nhận hoàn thành',
  CHARGE_MEMBER_NO_SHOW: 'Tính lượt Hội viên vắng mặt',
};

const DECISION_CODE_VI = {
  KEEP_CHARGED: 'Giữ nguyên đã trừ lượt',
  CHARGE_HELD: 'Tính 1 lượt đang giữ',
  REFUND_CREDIT: 'Trả 1 lượt',
  RELEASE_HOLD_CANCEL: 'Giải phóng lượt giữ & hủy buổi',
  CONFIRM_COMPLETED: 'Xác nhận hoàn thành',
  MEMBER_NO_SHOW_CHARGE: 'Hội viên vắng mặt (trừ 1 lượt)',
  ALLOW_REBOOK: 'Trả lượt & cho đặt lại',
  PARTIAL_CHARGE: 'Tính 1 lượt (buổi một phần)',
  PARTIAL_REFUND: 'Trả 1 lượt (buổi một phần)',
  NO_CREDIT_CHANGE: 'Không thay đổi lượt',
};

const SOURCE_CHANNEL_VI = {
  APP: 'Ứng dụng',
  HOTLINE: 'Hotline',
  EMAIL: 'Email',
  ZALO: 'Zalo',
  IN_PERSON: 'Trực tiếp tại quầy',
  ADMIN_PORTAL: 'Trang quản trị',
};

function viLabel(map, code) {
  return map[code] || String(code ?? '');
}

const uuid = z.uuid();
const isoDateTime = z.iso.datetime({ offset: true });
const issueTypeEnum = z.enum(ISSUE_TYPES);
const sessionOutcomeEnum = z.enum(SESSION_OUTCOMES);
const desiredOutcomeEnum = z.enum(DESIRED_OUTCOMES);
const proposalTypeEnum = z.enum(PROPOSAL_TYPES);
const decisionCodeEnum = z.enum(ADMIN_DECISION_CODES);
const followUpActionEnum = z.enum(FOLLOW_UP_ACTIONS);
const sourceChannelEnum = z.enum(SOURCE_CHANNELS);

const attendanceSelfReportSchema = z.strictObject({
  reporterPresentAt: z.string().trim().max(64).nullable().optional(),
  otherPartyPresentAt: z.string().trim().max(64).nullable().optional(),
  otherPartyStatus: z.enum(['ARRIVED', 'NOT_PRESENT', 'UNKNOWN']).optional(),
  waitedMinutes: z.number().int().min(0).max(240).nullable().optional(),
  note: z.string().trim().max(300).nullable().optional(),
}).optional();

const createIncidentSchema = z.strictObject({
  primaryIssueType: issueTypeEnum,
  issueTypes: z.array(issueTypeEnum).min(1).max(6).optional(),
  sessionOutcome: sessionOutcomeEnum,
  desiredOutcomes: z.array(desiredOutcomeEnum).max(4).optional(),
  occurredAtNote: z.string().trim().max(200).nullable().optional(),
  description: z.string().trim().min(5).max(2000),
  attendanceSelfReport: attendanceSelfReportSchema,
  evidenceIds: z.array(uuid).max(EVIDENCE_MAX_PER_USER).optional(),
  acknowledgedDisclosure: z.boolean().optional(),
});

const explanationSchema = z.strictObject({
  content: z.string().trim().min(2).max(2000),
  confirmMemberNoShowAgree: z.boolean().optional(),
  attendanceSelfReport: attendanceSelfReportSchema,
  evidenceIds: z.array(uuid).max(EVIDENCE_MAX_PER_USER).optional(),
});

const supplementSchema = z.strictObject({
  content: z.string().trim().min(2).max(2000),
  occurredAtNote: z.string().trim().max(200).nullable().optional(),
  evidenceIds: z.array(uuid).max(EVIDENCE_MAX_PER_USER).optional(),
});

const createProposalSchema = z.strictObject({
  proposalType: proposalTypeEnum,
  summary: z.string().trim().min(5).max(1000),
  extraMinutes: z.number().int().min(5).max(180).optional(),
  makeupEndsAt: isoDateTime.optional(),
});

const respondProposalSchema = z.strictObject({
  accept: z.boolean(),
  version: z.number().int().min(1).optional(),
  note: z.string().trim().max(1000).optional(),
});

const confirmMakeupSchema = z.strictObject({
  completed: z.boolean(),
  note: z.string().trim().max(1000).optional(),
});

const escalateSchema = z.strictObject({
  reason: z.string().trim().min(3).max(1000).optional(),
});

const reconsiderationSchema = z.strictObject({
  reason: z.string().trim().min(5).max(1500),
});

const adminCreateIncidentSchema = z.strictObject({
  bookingId: uuid,
  primaryIssueType: issueTypeEnum.default('OVERDUE_REVIEW'),
  issueTypes: z.array(issueTypeEnum).min(1).max(6).optional(),
  sessionOutcome: sessionOutcomeEnum.default('UNKNOWN'),
  reason: z.string().trim().min(5).max(1500),
  requestExplanationFrom: z.enum(['MEMBER', 'COACH', 'BOTH']).default('BOTH'),
  outOfWindowException: z.boolean().optional(),
});

const adminResolveSchema = z.strictObject({
  decisionCode: decisionCodeEnum,
  reason: z.string().trim().min(5).max(1500),
  sessionCancelReason: z.string().trim().max(40).nullable().optional(),
  violationNoted: z.boolean().optional(),
  violationNote: z.string().trim().max(1000).nullable().optional(),
  followUpAction: followUpActionEnum.default('NONE'),
});

const adminReopenSchema = z.strictObject({
  reason: z.string().trim().min(5).max(1500),
  placeHoldIfAvailable: z.boolean().default(true),
  requestExplanationFrom: z.enum(['MEMBER', 'COACH', 'BOTH']).default('BOTH'),
});

const adminOfflineStatementSchema = z.strictObject({
  subjectPartyRole: z.enum(['MEMBER', 'COACH']),
  sourceChannel: sourceChannelEnum.refine((ch) => ch !== 'APP', 'Kênh ngoại tuyến phải khác APP'),
  content: z.string().trim().min(5).max(2000),
  receivedAtNote: z.string().trim().max(200).nullable().optional(),
});

const uploadEvidence = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: EVIDENCE_MAX_BYTES, files: 1 },
});

function fail(response, status, code, message, details = {}) {
  return response.status(status).json({ error: { code, message, details } });
}

function handleError(response, cause, fallbackMessage = 'Không xử lý được yêu cầu phản ánh buổi tập') {
  if (cause?.status) {
    return fail(response, cause.status, cause.code || 'REQUEST_ERROR', cause.message, cause.details || {});
  }
  if (cause?.code === '23505') {
    return fail(response, 409, 'CONFLICT', 'Dữ liệu đã tồn tại cho buổi tập này');
  }
  return fail(response, 500, 'INTERNAL_SERVER_ERROR', fallbackMessage);
}

async function withTx(database, response, work, fallbackMessage) {
  let client;
  try {
    client = await database.connect();
    await client.query('BEGIN');
    const result = await work(client);
    await client.query('COMMIT');
    if (typeof result?.afterCommit === 'function') {
      void Promise.resolve(result.afterCommit()).catch(() => {});
    }
    return response.status(result?.status ?? 200).json({ data: result?.data ?? null });
  } catch (cause) {
    if (client) await client.query('ROLLBACK').catch(() => {});
    return handleError(response, cause, fallbackMessage);
  } finally {
    client?.release();
  }
}

function requireStrictAdmin(request, response) {
  if (request.authUser?.role !== 'ADMIN') {
    fail(response, 403, 'FORBIDDEN', 'Chỉ quản trị viên (ADMIN) mới có quyền truy cập chức năng phản ánh buổi tập');
    return false;
  }
  return true;
}

async function attachStagedEvidence(client, { incidentId, entryId, uploaderUserId, evidenceIds }) {
  if (!Array.isArray(evidenceIds) || evidenceIds.length === 0) return [];
  const uniqueIds = [...new Set(evidenceIds)];
  const { rows } = await client.query(
    `UPDATE session_incident_evidence
     SET status = 'ATTACHED', entry_id = $3
     WHERE id = ANY($1::uuid[])
       AND incident_id = $2
       AND uploader_user_id = $4
       AND status = 'STAGED'
     RETURNING id`,
    [uniqueIds, incidentId, entryId, uploaderUserId],
  );
  return rows.map((r) => r.id);
}

function normalizeIssueList(primaryIssueType, issueTypes) {
  const set = new Set(Array.isArray(issueTypes) ? issueTypes : []);
  set.add(primaryIssueType);
  return [...set];
}

function hasConductIssue(issueTypes) {
  return (issueTypes ?? []).some((code) => CONDUCT_ISSUE_TYPES.has(code));
}

function requiresImmediateAdminReview(issueTypes) {
  return (issueTypes ?? []).some((code) => IMMEDIATE_ADMIN_REVIEW_ISSUES.has(code));
}

function computeAdminTargetOutcome(decisionCode, currentBookingStatus) {
  switch (decisionCode) {
    case 'KEEP_CHARGED':
      return {
        bookingStatusAfter: currentBookingStatus,
        creditStatusAfter: 'CHARGED',
        targetDelta: -1,
        cancelReasonCode: currentBookingStatus === 'CANCELLED' ? 'MEMBER_NO_SHOW' : null,
      };
    case 'CHARGE_HELD':
    case 'PARTIAL_CHARGE':
      return {
        bookingStatusAfter: currentBookingStatus === 'BOOKED' ? 'COMPLETED' : currentBookingStatus,
        creditStatusAfter: 'CHARGED',
        targetDelta: -1,
        cancelReasonCode: null,
      };
    case 'CONFIRM_COMPLETED':
      return {
        bookingStatusAfter: 'COMPLETED',
        creditStatusAfter: 'CHARGED',
        targetDelta: -1,
        cancelReasonCode: null,
      };
    case 'MEMBER_NO_SHOW_CHARGE':
      return {
        bookingStatusAfter: 'CANCELLED',
        creditStatusAfter: 'CHARGED',
        targetDelta: -1,
        cancelReasonCode: 'MEMBER_NO_SHOW',
      };
    case 'REFUND_CREDIT':
    case 'PARTIAL_REFUND':
    case 'ALLOW_REBOOK':
      // §9: preserve COMPLETED when refunding an already completed session!
      return {
        bookingStatusAfter: currentBookingStatus === 'COMPLETED' ? 'COMPLETED' : 'CANCELLED',
        creditStatusAfter: 'REFUNDED',
        targetDelta: 0,
        cancelReasonCode: currentBookingStatus === 'COMPLETED' ? null : 'COACH_FAULT',
      };
    case 'RELEASE_HOLD_CANCEL':
      return {
        bookingStatusAfter: currentBookingStatus === 'COMPLETED' ? 'COMPLETED' : 'CANCELLED',
        creditStatusAfter: 'REFUNDED',
        targetDelta: 0,
        cancelReasonCode: currentBookingStatus === 'COMPLETED' ? null : 'COACH_LATE_REFUND',
      };
    case 'NO_CREDIT_CHANGE':
    default:
      return {
        bookingStatusAfter: currentBookingStatus,
        creditStatusAfter: null, // keep existing
        targetDelta: null, // keep existing
        cancelReasonCode: null,
      };
  }
}

export async function confirmBookingCompleteAtomic(client, {
  bookingId,
  actorUser,
  now = new Date(),
}) {
  const booking = await fetchSafeBookingRow(client, bookingId, { forUpdate: true });
  if (!booking) {
    throw httpError(404, 'NOT_FOUND', 'Không tìm thấy buổi tập');
  }
  if (actorUser.role !== 'COACH' || booking.coach_id !== actorUser.id) {
    throw httpError(403, 'FORBIDDEN', 'Chỉ Coach phụ trách buổi tập này mới được xác nhận hoàn thành');
  }

  // Idempotent retry when already COMPLETED
  if (booking.status === 'COMPLETED') {
    return {
      alreadyCompleted: true,
      booking,
      remainingSessions: Number(booking.remaining_sessions),
      collector: null,
    };
  }
  if (booking.status !== 'BOOKED') {
    throw httpError(409, 'BOOKING_RESOLVED', 'Buổi tập đã được xử lý trước đó');
  }

  // A1: Reject if ANY open session_incident exists for this booking
  const { rows: [openIncident] } = await client.query(
    `SELECT id, case_code, incident_status FROM session_incidents
     WHERE booking_id = $1 AND incident_status <> 'RESOLVED'
     LIMIT 1`,
    [bookingId],
  );
  if (openIncident) {
    throw httpError(
      409,
      'INCIDENT_LOCK_ACTIVE',
      `Buổi tập đang có hồ sơ phản ánh ${openIncident.case_code} chờ xử lý — tạm khóa xác nhận hoàn thành`,
      { incidentId: openIncident.id, caseCode: openIncident.case_code },
    );
  }

  const nowMs = now instanceof Date ? now.getTime() : new Date(now).getTime();
  const endsAtMs = new Date(booking.ends_at).getTime();
  const confirmDeadlineMs = endsAtMs + CONFIRM_WINDOW_HOURS * HOUR_MS;

  if (nowMs < endsAtMs) {
    throw httpError(
      409,
      'BOOKING_NOT_ENDED',
      'Chỉ được xác nhận hoàn thành từ giờ kết thúc dự kiến của buổi tập',
    );
  }
  if (booking.review_escalated_at || nowMs >= confirmDeadlineMs) {
    throw httpError(
      409,
      'CONFIRM_WINDOW_EXPIRED',
      'Đã quá hạn 24 giờ xác nhận. Buổi tập đã chuyển Admin kiểm tra',
    );
  }

  // Lock entitlement row atomically
  const { rows: [entitlement] } = await client.query(
    `SELECT * FROM coach_entitlements WHERE id = $1 FOR UPDATE`,
    [booking.entitlement_id],
  );
  if (!entitlement || Number(entitlement.remaining_sessions) < 1) {
    throw httpError(409, 'NO_SESSIONS', 'Không còn lượt khả dụng trong gói để trừ cho buổi tập này');
  }

  const { rows: [maxBefore] } = await client.query(
    `SELECT COALESCE(MAX(id), 0) AS max_id FROM coach_notifications`,
  ).catch(() => ({ rows: [{ max_id: 0 }] }));

  const { rows: [updatedBooking] } = await client.query(
    `UPDATE coach_bookings
     SET status = 'COMPLETED',
         resolved_at = $2::timestamptz,
         resolved_by = $3,
         charged_at = $2::timestamptz
     WHERE id = $1 AND status = 'BOOKED'
     RETURNING *`,
    [bookingId, new Date(nowMs).toISOString(), actorUser.id],
  );
  if (!updatedBooking) {
    throw httpError(409, 'BOOKING_RESOLVED', 'Buổi tập vừa được cập nhật bởi yêu cầu khác');
  }

  const updatedEntitlement = await deductEntitlementCreditAtomic(client, booking.entitlement_id, actorUser.id);
  if (!updatedEntitlement) {
    throw httpError(409, 'NO_SESSIONS', 'Không thể trừ lượt do gói không còn số dư');
  }

  // Suppress duplicate trigger row (`COMPLETED`) and emit canonical `SESSION_COMPLETED`
  await client.query(
    `DELETE FROM coach_notifications WHERE id > $1 AND subject_id = $2 AND kind = 'COMPLETED'`,
    [Number(maxBefore?.max_id ?? 0), bookingId],
  ).catch(() => {});

  const collector = createPostCommitNotificationCollector();
  const timeLabel = formatVnDateTime(booking.starts_at);
  await dispatchNotification({
    database: client,
    client,
    collector,
    userId: booking.member_id,
    kind: 'SESSION_COMPLETED',
    category: 'COACH',
    subjectId: bookingId,
    title: 'Buổi tập PT đã được xác nhận hoàn thành',
    body: `Coach ${booking.coach_name} đã xác nhận hoàn thành buổi tập lúc ${timeLabel} (-1 lượt). Bạn có 48 giờ để phản ánh nếu có sự cố.`,
    actionRoute: `/member/features/sessions/detail?bookingId=${encodeURIComponent(bookingId)}`,
    metadata: { bookingId },
    dedupeKey: `session_completed:${bookingId}`,
    bypassPreferences: true,
    highPriority: true,
  });

  return {
    alreadyCompleted: false,
    booking: { ...booking, ...updatedBooking },
    remainingSessions: Number(updatedEntitlement.remaining_sessions),
    collector,
  };
}

export function createSessionIncidentsRouter({ database, jwtSecret, realtime, fcm, imageStorage }) {
  const router = Router();
  const authenticate = createAuthentication({ database, jwtSecret });

  // Signed private evidence content delivery (short-lived HMAC token <= 15m, no permanent public URL)
  router.get('/session-incidents/:id/evidence/:evidenceId/content', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const evidenceId = uuid.safeParse(request.params.evidenceId);
    const expires = Number(request.query.expires);
    const sig = String(request.query.sig ?? '');

    if (!incidentId.success || !evidenceId.success || !Number.isFinite(expires) || !sig) {
      return fail(response, 403, 'FORBIDDEN', 'Liên kết xem bằng chứng không hợp lệ');
    }
    if (!verifyEvidenceUrlToken(jwtSecret, incidentId.data, evidenceId.data, expires, sig)) {
      return fail(response, 403, 'EVIDENCE_URL_EXPIRED', 'Liên kết xem bằng chứng đã hết hạn hoặc không hợp lệ');
    }
    if (!imageStorage || typeof imageStorage.get !== 'function') {
      return fail(response, 503, 'SERVICE_UNAVAILABLE', 'Kho lưu trữ bằng chứng chưa sẵn sàng');
    }

    try {
      const { rows: [ev] } = await database.query(
        `SELECT ev.status, ev.mime_type, ev.original_filename, ma.storage_key
         FROM session_incident_evidence ev
         LEFT JOIN media_assets ma ON ma.id = ev.media_asset_id
         WHERE ev.id = $1 AND ev.incident_id = $2`,
        [evidenceId.data, incidentId.data],
      );
      if (!ev) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy bằng chứng');
      if (ev.status === 'PURGED' || !ev.storage_key) {
        return fail(response, 410, 'EVIDENCE_PURGED', 'Bằng chứng đã hết thời hạn lưu');
      }
      const bytes = await imageStorage.get(ev.storage_key);
      response.setHeader('Content-Type', ev.mime_type);
      response.setHeader('Cache-Control', 'no-store, private');
      response.setHeader('X-Content-Type-Options', 'nosniff');
      response.setHeader('Content-Disposition', 'inline');
      return response.send(bytes);
    } catch {
      return fail(response, 404, 'NOT_FOUND', 'Không tải được tệp bằng chứng');
    }
  });

  // Protected routes
  router.use(
    ['/coach-bookings', '/session-incidents', '/admin/session-incidents', '/admin/coach-bookings'],
    authenticate,
  );

  // 1. Safe Booking Detail (original participants + ADMIN only; new Coach gets 403; zero private journal/health leak)
  router.get('/coach-bookings/:bookingId/detail', async (request, response) => {
    const bookingId = uuid.safeParse(request.params.bookingId);
    if (!bookingId.success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã buổi tập không hợp lệ');

    return withTx(database, response, async (client) => {
      const booking = await fetchSafeBookingRow(client, bookingId.data);
      if (!booking) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy buổi tập');

      const user = request.authUser;
      const isAdmin = user.role === 'ADMIN';
      const isMember = user.role === 'MEMBER' && booking.member_id === user.id;
      const isCoach = user.role === 'COACH' && booking.coach_id === user.id;
      if (!isAdmin && !isMember && !isCoach) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền xem thông tin buổi tập này');
      }

      const { rows: [incidentRow] } = await client.query(
        `SELECT si.*, m.full_name AS member_name, c.full_name AS coach_name,
                b.status AS booking_status, b.starts_at AS booking_starts_at, b.ends_at AS booking_ends_at
         FROM session_incidents si
         JOIN coach_bookings b ON b.id = si.booking_id
         JOIN users m ON m.id = si.member_id
         JOIN users c ON c.id = si.coach_id
         WHERE si.booking_id = $1`,
        [booking.id],
      );

      let activeProposal = null;
      if (incidentRow) {
        const { rows: [prop] } = await client.query(
          `SELECT p.*, u.full_name AS proposed_by_name
           FROM session_incident_proposals p
           JOIN users u ON u.id = p.proposed_by_user_id
           WHERE p.incident_id = $1 AND p.status IN ('PENDING', 'ACCEPTED_AWAITING_EXECUTION')
           ORDER BY p.version DESC LIMIT 1`,
          [incidentRow.id],
        );
        activeProposal = prop ? formatProposal(prop) : null;
      }

      const now = new Date();
      const nowMs = now.getTime();
      const startsAtMs = new Date(booking.starts_at).getTime();
      const endsAtMs = new Date(booking.ends_at).getTime();
      const confirmDeadlineAt = new Date(endsAtMs + CONFIRM_WINDOW_HOURS * HOUR_MS).toISOString();
      const reportDeadlineAt = new Date(endsAtMs + REPORT_WINDOW_HOURS * HOUR_MS).toISOString();
      const effectiveStatus = computeEffectiveBookingStatus(booking.status, booking.ends_at, now);
      const isOpenIncident = Boolean(incidentRow && incidentRow.incident_status !== 'RESOLVED');
      const lockedByIncident = isOpenIncident;
      const isOverdueForAdmin = booking.status === 'BOOKED' && (
        Boolean(booking.review_escalated_at) || nowMs >= endsAtMs + CONFIRM_WINDOW_HOURS * HOUR_MS
      );
      const canConfirmComplete = Boolean(
        isCoach &&
        booking.status === 'BOOKED' &&
        !lockedByIncident &&
        nowMs >= endsAtMs &&
        !isOverdueForAdmin,
      );
      const canReport = Boolean(
        (isMember || isCoach) &&
        nowMs >= startsAtMs &&
        nowMs <= endsAtMs + REPORT_WINDOW_HOURS * HOUR_MS,
      );
      const creditStatus = incidentRow
        ? incidentRow.credit_status
        : deriveInitialCreditStatus(booking);

      const isHistoricalAccess = !isAdmin && booking.relationship_status !== 'ACTIVE';

      return {
        data: {
          booking: {
            id: booking.id,
            entitlementId: booking.entitlement_id,
            memberId: booking.member_id,
            memberName: booking.member_name,
            memberAvatarThumbnailUrl: booking.member_avatar_media_id
              ? `/api/v1/users/${booking.member_id}/avatar?size=120&v=${booking.member_avatar_media_id}`
              : null,
            coachId: booking.coach_id,
            coachName: booking.coach_name,
            coachAvatarThumbnailUrl: booking.coach_avatar_media_id
              ? `/api/v1/users/${booking.coach_id}/avatar?size=120&v=${booking.coach_avatar_media_id}`
              : null,
            startsAt: booking.starts_at,
            endsAt: booking.ends_at,
            bookingDate: booking.booking_date,
            status: effectiveStatus,
            rawStatus: booking.status,
            creditStatus,
            chargedAt: booking.charged_at ?? null,
            resolvedAt: booking.resolved_at ?? null,
            reason: booking.reason ?? null,
            cancelReasonCode: booking.cancel_reason_code ?? null,
            reviewEscalatedAt: booking.review_escalated_at ?? null,
            reminder30mSentAt: booking.reminder_30m_sent_at ?? null,
            reminder12hSentAt: booking.reminder_12h_sent_at ?? null,
            planName: booking.plan_name ?? 'Gói Coach 1:1',
            remainingSessions: Number(booking.remaining_sessions),
            totalSessions: Number(booking.total_sessions),
            entitlementStatus: booking.entitlement_status,
            entitlementEndsOn: booking.entitlement_ends_on,
            graceDaysAdded: Number(booking.grace_days_added ?? 0),
            relationshipStatus: booking.relationship_status,
          },
          incident: incidentRow ? formatIncidentSummary(incidentRow, now) : null,
          activeProposal,
          windows: {
            confirmStartsAt: booking.ends_at,
            confirmDeadlineAt,
            reportStartsAt: booking.starts_at,
            reportDeadlineAt,
            makeupWaitMinutes: 15,
            isOverdueForAdmin,
          },
          permissions: {
            viewerRole: user.role,
            isHistoricalAccess,
            canViewCurriculum: isMember && booking.relationship_status === 'ACTIVE',
            canConfirmComplete,
            lockedByIncident,
            lockReason: lockedByIncident
              ? `Buổi tập đang có hồ sơ phản ánh ${incidentRow.case_code} chờ xử lý`
              : (isOverdueForAdmin ? 'Đã quá 24 giờ xác nhận — chờ Admin kiểm tra' : null),
            canReport,
            canOpenExistingIncident: Boolean(incidentRow),
            canCancelOrReschedule: booking.status === 'BOOKED' && startsAtMs > nowMs && !lockedByIncident,
            canViewPrivateJournal: false,
          },
        },
      };
    }, 'Không tải được chi tiết buổi tập');
  });

  // 2. Hardened Coach Confirm Complete (atomic, A1 lock, 24h window, idempotent, -1 credit, Member notification)
  router.post('/coach-bookings/:bookingId/confirm-complete', async (request, response) => {
    const bookingId = uuid.safeParse(request.params.bookingId);
    if (!bookingId.success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã buổi tập không hợp lệ');

    return withTx(database, response, async (client) => {
      const result = await confirmBookingCompleteAtomic(client, {
        bookingId: bookingId.data,
        actorUser: request.authUser,
      });
      return {
        data: {
          id: result.booking.id,
          status: result.booking.status,
          creditStatus: 'CHARGED',
          chargedAt: result.booking.charged_at,
          resolvedAt: result.booking.resolved_at,
          remainingSessions: result.remainingSessions,
          alreadyCompleted: result.alreadyCompleted,
        },
        afterCommit: result.collector ? () => result.collector.flush({ database, realtime, fcm }) : null,
      };
    }, 'Không xác nhận được hoàn thành buổi tập');
  });

  // 3. Submit incident on booking (atomic upsert/append on booking_id, [starts_at, ends_at + 48h])
  router.post('/coach-bookings/:bookingId/incident', async (request, response) => {
    const bookingId = uuid.safeParse(request.params.bookingId);
    const parsed = createIncidentSchema.safeParse(request.body);
    if (!bookingId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Dữ liệu phản ánh không hợp lệ');
    }

    const user = request.authUser;
    if (!['MEMBER', 'COACH'].includes(user.role)) {
      return fail(response, 403, 'FORBIDDEN', 'Chỉ Hội viên hoặc Coach tham gia buổi tập mới được gửi phản ánh');
    }

    return withTx(database, response, async (client) => {
      const booking = await fetchSafeBookingRow(client, bookingId.data, { forUpdate: true });
      if (!booking) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy buổi tập');

      const isMember = user.role === 'MEMBER' && booking.member_id === user.id;
      const isCoach = user.role === 'COACH' && booking.coach_id === user.id;
      if (!isMember && !isCoach) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không phải người tham gia buổi tập này');
      }

      const now = new Date();
      const nowMs = now.getTime();
      const nowIso = now.toISOString();
      const startsAtMs = new Date(booking.starts_at).getTime();
      const endsAtMs = new Date(booking.ends_at).getTime();
      const reportDeadlineMs = endsAtMs + REPORT_WINDOW_HOURS * HOUR_MS;

      if (nowMs < startsAtMs) {
        throw httpError(409, 'REPORT_TOO_EARLY', 'Chỉ có thể gửi phản ánh từ giờ bắt đầu dự kiến của buổi tập');
      }

      const body = parsed.data;
      const issueTypes = normalizeIssueList(body.primaryIssueType, body.issueTypes);
      const conductFlag = hasConductIssue(issueTypes);
      const immediateAdmin = requiresImmediateAdminReview(issueTypes);
      const otherParty = isMember
        ? { userId: booking.coach_id, role: 'COACH', name: booking.coach_name }
        : { userId: booking.member_id, role: 'MEMBER', name: booking.member_name };
      const reporterName = isMember ? booking.member_name : booking.coach_name;

      // Check existing incident for this booking (UNIQUE booking_id invariant)
      const { rows: [existing] } = await client.query(
        `SELECT * FROM session_incidents WHERE booking_id = $1 FOR UPDATE`,
        [booking.id],
      );

      if (existing) {
        if (existing.incident_status === 'RESOLVED') {
          throw httpError(
            409,
            'INCIDENT_ALREADY_RESOLVED',
            'Buổi tập đã có hồ sơ phản ánh đã giải quyết. Vui lòng gửi yêu cầu xem xét lại.',
            { incidentId: existing.id, caseCode: existing.case_code },
          );
        }
        if (nowMs > reportDeadlineMs) {
          throw httpError(
            409,
            'REPORT_WINDOW_EXPIRED',
            'Đã hết hạn 48 giờ mở phản ánh mới. Bạn vẫn có thể bổ sung thông tin vào hồ sơ hiện có.',
            { incidentId: existing.id, caseCode: existing.case_code },
          );
        }

        // Append COUNTER_REPORT / additional report to the single case for this booking
        const entryId = randomUUID();
        const isCounterParty = existing.opened_by_role !== user.role;
        const entryType = isCounterParty ? 'COUNTER_REPORT' : 'SUPPLEMENT';
        const mergedIssues = [...new Set([...(existing.issue_types ?? []), ...issueTypes])];
        const mergedDesired = [...new Set([...(existing.desired_outcomes ?? []), ...(body.desiredOutcomes ?? [])])];
        const newDeadlineIso = isCounterParty
          ? new Date(nowMs + EXPLANATION_WINDOW_HOURS * HOUR_MS).toISOString()
          : existing.explanation_deadline_at;
        const nextStatus = immediateAdmin
          ? 'ADMIN_REVIEW'
          : (existing.incident_status === 'SUBMITTED' ? 'AWAITING_EXPLANATION' : existing.incident_status);

        await client.query(
          `INSERT INTO session_incident_entries (
             id, incident_id, entry_type, author_user_id, author_role, source_channel,
             issue_types, session_outcome, desired_outcomes, occurred_at_note,
             content, attendance_self_report, is_late, deadline_at_submission
           ) VALUES ($1, $2, $3, $4, $5, 'APP', $6, $7, $8, $9, $10, $11::jsonb, false, $12)`,
          [
            entryId,
            existing.id,
            entryType,
            user.id,
            user.role,
            issueTypes,
            body.sessionOutcome,
            body.desiredOutcomes ?? [],
            body.occurredAtNote ?? null,
            body.description,
            body.attendanceSelfReport ? JSON.stringify(body.attendanceSelfReport) : null,
            existing.explanation_deadline_at,
          ],
        );

        await attachStagedEvidence(client, {
          incidentId: existing.id,
          entryId,
          uploaderUserId: user.id,
          evidenceIds: body.evidenceIds,
        });

        await client.query(
          `UPDATE session_incidents
           SET issue_types = $2,
               desired_outcomes = $3,
               conduct_monitoring_flag = conduct_monitoring_flag OR $4,
               incident_status = $5,
               explanation_deadline_at = COALESCE($6::timestamptz, explanation_deadline_at),
               expected_explanation_by_role = CASE WHEN $7 THEN $8 ELSE expected_explanation_by_role END,
               admin_review_entered_at = CASE WHEN $9 THEN COALESCE(admin_review_entered_at, $10::timestamptz) ELSE admin_review_entered_at END,
               admin_sla_deadline_at = CASE WHEN $9 THEN COALESCE(admin_sla_deadline_at, $11::timestamptz) ELSE admin_sla_deadline_at END
           WHERE id = $1`,
          [
            existing.id,
            mergedIssues,
            mergedDesired,
            conductFlag,
            nextStatus,
            newDeadlineIso,
            isCounterParty,
            otherParty.role,
            immediateAdmin,
            nowIso,
            new Date(nowMs + ADMIN_SLA_HOURS * HOUR_MS).toISOString(),
          ],
        );

        await recordIncidentAudit(client, {
          incidentId: existing.id,
          actorUserId: user.id,
          actorRole: user.role,
          action: entryType === 'COUNTER_REPORT' ? 'COUNTER_REPORT_ADDED' : 'SUPPLEMENT_ADDED',
          summary: `${reporterName} gửi thêm ${entryType === 'COUNTER_REPORT' ? 'phản ánh đối ứng' : 'bổ sung'} vào hồ sơ ${existing.case_code}.`,
          afterState: { incidentStatus: nextStatus, conductMonitoringFlag: existing.conduct_monitoring_flag || conductFlag },
        });

        const collector = createPostCommitNotificationCollector();
        await emitIncidentNotifications(client, collector, {
          recipients: [{ userId: otherParty.userId, role: otherParty.role }],
          kind: 'SESSION_INCIDENT_EXPLANATION_NEEDED',
          incidentId: existing.id,
          bookingId: booking.id,
          caseCode: existing.case_code,
          title: `Cập nhật phản ánh ${existing.case_code}`,
          body: `${reporterName} vừa gửi thêm nội dung trong hồ sơ buổi tập.`,
          dedupeKey: `incident_entry:${entryId}`,
        });
        if (immediateAdmin) {
          await notifyActiveAdmins(client, collector, {
            kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
            incidentId: existing.id,
            bookingId: booking.id,
            caseCode: existing.case_code,
            title: `Hồ sơ ${existing.case_code} cần Admin xem xét`,
            body: 'Phản ánh liên quan thái độ/chất lượng đã được chuyển Admin.',
            dedupeKey: `incident_admin_flag:${entryId}`,
          });
        }

        const detail = await loadIncidentDetail(client, existing.id, user, now);
        return {
          status: 200,
          data: detail,
          afterCommit: () => collector.flush({ database, realtime, fcm }),
        };
      }

      // Opening a brand-new incident requires being within 48h window
      if (nowMs > reportDeadlineMs) {
        throw httpError(
          409,
          'REPORT_WINDOW_EXPIRED',
          'Đã quá hạn 48 giờ sau giờ kết thúc buổi tập để mở hồ sơ phản ánh mới',
        );
      }

      const incidentId = randomUUID();
      const entryId = randomUUID();
      const caseCode = await generateCaseCode(client, now);
      const initialCreditStatus = deriveInitialCreditStatus(booking);
      const initialDelta = deriveInitialDeltaApplied(booking);
      const incidentStatus = immediateAdmin ? 'ADMIN_REVIEW' : 'AWAITING_EXPLANATION';
      const explanationDeadlineAt = new Date(nowMs + EXPLANATION_WINDOW_HOURS * HOUR_MS).toISOString();
      const adminSlaDeadlineAt = immediateAdmin
        ? new Date(nowMs + ADMIN_SLA_HOURS * HOUR_MS).toISOString()
        : null;
      const snapshot = buildSessionSnapshot(booking);

      await client.query(
        `INSERT INTO session_incidents (
           id, case_code, booking_id, entitlement_id, member_id, coach_id,
           opened_by_user_id, opened_by_role, session_snapshot,
           primary_issue_type, issue_types, session_outcome, desired_outcomes,
           incident_status, credit_status, initial_booking_status, initial_credit_status,
           entitlement_delta_applied, blocks_coach_confirm, conduct_monitoring_flag,
           explanation_deadline_at, expected_explanation_by_role,
           admin_review_entered_at, admin_sla_deadline_at
         ) VALUES (
           $1, $2, $3, $4, $5, $6,
           $7, $8, $9::jsonb,
           $10, $11, $12, $13,
           $14, $15, $16, $17,
           $18, true, $19,
           $20::timestamptz, $21,
           $22::timestamptz, $23::timestamptz
         )`,
        [
          incidentId,
          caseCode,
          booking.id,
          booking.entitlement_id,
          booking.member_id,
          booking.coach_id,
          user.id,
          user.role,
          JSON.stringify(snapshot),
          body.primaryIssueType,
          issueTypes,
          body.sessionOutcome,
          body.desiredOutcomes ?? [],
          incidentStatus,
          initialCreditStatus,
          booking.status,
          initialCreditStatus,
          initialDelta,
          conductFlag,
          explanationDeadlineAt,
          otherParty.role,
          immediateAdmin ? nowIso : null,
          adminSlaDeadlineAt,
        ],
      );

      await client.query(
        `INSERT INTO session_incident_entries (
           id, incident_id, entry_type, author_user_id, author_role, source_channel,
           issue_types, session_outcome, desired_outcomes, occurred_at_note,
           content, attendance_self_report, is_late
         ) VALUES ($1, $2, 'INITIAL_REPORT', $3, $4, 'APP', $5, $6, $7, $8, $9, $10::jsonb, false)`,
        [
          entryId,
          incidentId,
          user.id,
          user.role,
          issueTypes,
          body.sessionOutcome,
          body.desiredOutcomes ?? [],
          body.occurredAtNote ?? null,
          body.description,
          body.attendanceSelfReport ? JSON.stringify(body.attendanceSelfReport) : null,
        ],
      );

      await attachStagedEvidence(client, {
        incidentId,
        entryId,
        uploaderUserId: user.id,
        evidenceIds: body.evidenceIds,
      });

      await recordIncidentAudit(client, {
        incidentId,
        actorUserId: user.id,
        actorRole: user.role,
        action: 'INCIDENT_CREATED',
        summary: `${reporterName} mở hồ sơ phản ánh ${caseCode}. Trạng thái lượt: ${viLabel(CREDIT_STATUS_VI, initialCreditStatus)}.`,
        beforeState: { bookingStatus: booking.status, creditStatus: booking.charged_at ? 'CHARGED' : 'UNCHARGED' },
        afterState: { incidentStatus, creditStatus: initialCreditStatus, blocksCoachConfirm: true },
        metadata: { primaryIssueType: body.primaryIssueType, issueTypes, conductMonitoringFlag: conductFlag },
      });

      const collector = createPostCommitNotificationCollector();
      const deadlineLabel = formatVnDateTime(explanationDeadlineAt);
      await emitIncidentNotifications(client, collector, {
        recipients: [{ userId: otherParty.userId, role: otherParty.role }],
        kind: 'SESSION_INCIDENT_CREATED',
        incidentId,
        bookingId: booking.id,
        caseCode,
        title: `Có phản ánh buổi tập (${caseCode})`,
        body: `${reporterName} đã gửi phản ánh về buổi tập. Vui lòng xác nhận hoặc giải trình trước ${deadlineLabel}.`,
        metadata: { explanationDeadlineAt },
        dedupeKey: `incident_created:${incidentId}`,
      });
      if (immediateAdmin) {
        await notifyActiveAdmins(client, collector, {
          kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
          incidentId,
          bookingId: booking.id,
          caseCode,
          title: `Phản ánh mới cần Admin xem xét (${caseCode})`,
          body: 'Hồ sơ về thái độ/chất lượng đã chuyển Admin xem xét ngay.',
          dedupeKey: `incident_created_admin:${incidentId}`,
        });
      }

      const detail = await loadIncidentDetail(client, incidentId, user, now);
      return {
        status: 201,
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không gửi được phản ánh buổi tập');
  });

  // 4. List participant's own session incidents (works even after relationship ended / Coach switched)
  router.get('/session-incidents', async (request, response) => {
    const user = request.authUser;
    if (!['MEMBER', 'COACH'].includes(user.role)) {
      return fail(response, 403, 'FORBIDDEN', 'Chỉ Hội viên hoặc Coach sử dụng endpoint này');
    }

    const statusFilter = typeof request.query.status === 'string' ? request.query.status.toUpperCase() : null;
    const params = [user.id];
    let where = user.role === 'MEMBER' ? 'si.member_id = $1' : 'si.coach_id = $1';
    if (statusFilter && ['SUBMITTED', 'AWAITING_EXPLANATION', 'ADMIN_REVIEW', 'RESOLVED'].includes(statusFilter)) {
      params.push(statusFilter);
      where += ` AND si.incident_status = $${params.length}`;
    }

    try {
      const { rows } = await database.query(
        `SELECT si.*, m.full_name AS member_name, c.full_name AS coach_name,
                b.status AS booking_status, b.starts_at AS booking_starts_at, b.ends_at AS booking_ends_at,
                COALESCE(e.plan_name, h.plan_name) AS plan_name,
                (SELECT count(*)::int FROM session_incident_evidence ev
                 WHERE ev.incident_id = si.id AND ev.status IN ('ATTACHED', 'PURGED')) AS evidence_count
         FROM session_incidents si
         JOIN coach_bookings b ON b.id = si.booking_id
         JOIN users m ON m.id = si.member_id
         JOIN users c ON c.id = si.coach_id
         JOIN coach_entitlements e ON e.id = si.entitlement_id
         LEFT JOIN coach_payment_holds h ON h.id = e.hold_id
         WHERE ${where}
         ORDER BY si.created_at DESC
         LIMIT 100`,
        params,
      );
      const now = new Date();
      return response.json({ data: rows.map((r) => formatIncidentSummary(r, now)) });
    } catch (cause) {
      return handleError(response, cause, 'Không tải được danh sách phản ánh');
    }
  });

  // 5. Get single incident detail (strict original participant / ADMIN check per §10.6)
  router.get('/session-incidents/:id', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    if (!incidentId.success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã hồ sơ không hợp lệ');

    return withTx(database, response, async (client) => {
      const detail = await loadIncidentDetail(client, incidentId.data, request.authUser);
      if (!detail) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      return { data: detail };
    }, 'Không tải được chi tiết hồ sơ phản ánh');
  });

  // 6. Submit explanation (handles isLate & A4+A5 Member no-show agree vs dispute)
  router.post('/session-incidents/:id/explanations', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = explanationSchema.safeParse(request.body);
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Nội dung giải trình không hợp lệ');
    }
    const user = request.authUser;
    if (!['MEMBER', 'COACH'].includes(user.role)) {
      return fail(response, 403, 'FORBIDDEN', 'Chỉ bên liên quan mới gửi giải trình qua endpoint này');
    }

    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');

      const isMember = user.role === 'MEMBER' && inc.member_id === user.id;
      const isCoach = user.role === 'COACH' && inc.coach_id === user.id;
      if (!isMember && !isCoach) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền giải trình cho hồ sơ này');
      }
      if (inc.incident_status === 'RESOLVED') {
        throw httpError(409, 'INCIDENT_RESOLVED', 'Hồ sơ đã được giải quyết, không thể gửi giải trình mới');
      }

      // Guard 1: enforce expected_explanation_by_role (reporter cannot explain their own report)
      const roleExpected =
        inc.expected_explanation_by_role === 'BOTH' ||
        inc.expected_explanation_by_role === user.role ||
        (!inc.expected_explanation_by_role && inc.opened_by_role !== user.role);
      if (!roleExpected) {
        throw httpError(
          409,
          'NOT_EXPECTED_TO_EXPLAIN',
          'Bạn là người gửi phản ánh, không cần tự giải trình cho báo cáo của mình.',
        );
      }

      // Guard 2: at most 1 explanation per user per cycle (since creation or latest ADMIN_REOPENED)
      const cycleStart = await getCurrentCycleStart(client, inc.id);
      const { rows: [existingExp] } = await client.query(
        `SELECT id FROM session_incident_entries
         WHERE incident_id = $1 AND entry_type = 'EXPLANATION' AND author_user_id = $2
           AND ($3::timestamptz IS NULL OR created_at >= $3::timestamptz)
         LIMIT 1`,
        [inc.id, user.id, cycleStart],
      );
      if (existingExp) {
        throw httpError(
          409,
          'EXPLANATION_ALREADY_SUBMITTED',
          'Bạn đã gửi giải trình cho lần xử lý này. Hãy dùng mục Bổ sung nếu cần thêm thông tin.',
        );
      }

      const now = new Date();
      const nowIso = now.toISOString();
      const deadlineMs = inc.explanation_deadline_at ? new Date(inc.explanation_deadline_at).getTime() : null;
      const isLate = deadlineMs != null && now.getTime() > deadlineMs;
      const body = parsed.data;
      const entryId = randomUUID();

      await client.query(
        `INSERT INTO session_incident_entries (
           id, incident_id, entry_type, author_user_id, author_role, source_channel,
           content, attendance_self_report, is_late, deadline_at_submission
         ) VALUES ($1, $2, 'EXPLANATION', $3, $4, 'APP', $5, $6::jsonb, $7, $8)`,
        [
          entryId,
          inc.id,
          user.id,
          user.role,
          body.content,
          body.attendanceSelfReport ? JSON.stringify(body.attendanceSelfReport) : null,
          isLate,
          inc.explanation_deadline_at,
        ],
      );

      await attachStagedEvidence(client, {
        incidentId: inc.id,
        entryId,
        uploaderUserId: user.id,
        evidenceIds: body.evidenceIds,
      });

      const collector = createPostCommitNotificationCollector();
      const otherParty = isMember
        ? { userId: inc.coach_id, role: 'COACH' }
        : { userId: inc.member_id, role: 'MEMBER' };

      // A4 + A5: Member confirming Coach's NO_SHOW report -> immediate self-settle CANCELLED + MEMBER_NO_SHOW + CHARGED
      const isNoShowAgree = Boolean(
        isMember &&
        body.confirmMemberNoShowAgree === true &&
        inc.opened_by_role === 'COACH' &&
        (inc.primary_issue_type === 'NO_SHOW' || (inc.issue_types ?? []).includes('NO_SHOW')) &&
        !inc.conduct_monitoring_flag,
      );

      if (isNoShowAgree) {
        const booking = await fetchSafeBookingRow(client, inc.booking_id, { forUpdate: true });
        if (booking.status !== 'BOOKED' && booking.status !== 'CANCELLED') {
          throw httpError(409, 'INVALID_STATE', 'Trạng thái buổi tập không cho phép tự chốt vắng mặt');
        }

        const creditResult = await applyIncidentCreditDelta(client, {
          incident: inc,
          targetDelta: -1,
          actorId: user.id,
        });

        await client.query(
          `UPDATE coach_bookings
           SET status = 'CANCELLED',
               resolved_at = COALESCE(resolved_at, $2::timestamptz),
               resolved_by = COALESCE(resolved_by, $3),
               charged_at = CASE WHEN $4 THEN COALESCE(charged_at, $2::timestamptz) ELSE charged_at END,
               cancel_reason_code = 'MEMBER_NO_SHOW',
               reason = 'Hội viên xác nhận vắng mặt (hai bên tự thỏa thuận)'
           WHERE id = $1`,
          [booking.id, nowIso, user.id, creditResult.exception === 'NONE'],
        );

        const resolutionId = randomUUID();
        const cycleNumber = Number(inc.reopen_count ?? 0) + 1;
        const purgeAt = new Date(now.getTime() + EVIDENCE_RETENTION_DAYS * DAY_MS).toISOString();
        const creditAfter = creditResult.exception === 'NONE' ? 'CHARGED' : inc.credit_status;
        const reconFlag = creditResult.exception !== 'NONE';

        await client.query(
          `INSERT INTO session_incident_resolutions (
             id, incident_id, cycle_number, settlement_type, decision_code,
             booking_status_before, booking_status_after,
             credit_status_before, credit_status_after,
             session_cancel_reason, entitlement_delta,
             remaining_sessions_before, remaining_sessions_after,
             reconciliation_exception, reason, decided_by_user_id, decided_by_role
           ) VALUES ($1, $2, $3, 'SELF_AGREED', 'MEMBER_NO_SHOW_CHARGE', $4, 'CANCELLED', $5, $6, 'MEMBER_NO_SHOW', $7, $8, $9, $10, $11, $12, 'MEMBER')`,
          [
            resolutionId,
            inc.id,
            cycleNumber,
            booking.status,
            inc.credit_status,
            creditAfter,
            creditResult.deltaApplied,
            creditResult.remainingBefore,
            creditResult.remainingAfter,
            creditResult.exception,
            body.content,
            user.id,
          ],
        );

        await client.query(
          `UPDATE session_incidents
           SET incident_status = 'RESOLVED',
               credit_status = $2,
               session_cancel_reason = 'MEMBER_NO_SHOW',
               settlement_type = 'SELF_AGREED',
               entitlement_delta_applied = $3,
               reconciliation_flag = reconciliation_flag OR $4,
               reconciliation_note = CASE WHEN $4 THEN 'Không thu hồi được lượt đã sử dụng' ELSE reconciliation_note END,
               current_resolution_id = $5,
               resolved_at = $6::timestamptz,
               evidence_purge_at = $7::timestamptz,
               blocks_coach_confirm = false
           WHERE id = $1`,
          [inc.id, creditAfter, creditResult.newDeltaTotal, reconFlag, resolutionId, nowIso, purgeAt],
        );

        await recordIncidentAudit(client, {
          incidentId: inc.id,
          actorUserId: user.id,
          actorRole: 'MEMBER',
          action: 'MEMBER_NO_SHOW_SELF_SETTLED',
          summary: 'Hội viên xác nhận vắng mặt và đồng ý trừ 1 lượt — hồ sơ tự động khép (Hai bên tự thỏa thuận).',
          beforeState: { bookingStatus: booking.status, creditStatus: inc.credit_status, remainingSessions: creditResult.remainingBefore },
          afterState: { bookingStatus: 'CANCELLED', creditStatus: creditAfter, remainingSessions: creditResult.remainingAfter },
        });

        await emitIncidentNotifications(client, collector, {
          recipients: [{ userId: otherParty.userId, role: otherParty.role }],
          kind: 'SESSION_INCIDENT_RESOLVED',
          incidentId: inc.id,
          bookingId: inc.booking_id,
          caseCode: inc.case_code,
          title: `Hồ sơ ${inc.case_code} đã tự thỏa thuận`,
          body: 'Hội viên đã xác nhận vắng mặt và đồng ý trừ 1 lượt.',
          dedupeKey: `incident_noshow_agree:${inc.id}`,
        });
      } else {
        // Disputed or standard explanation -> move to ADMIN_REVIEW if Member disputes NO_SHOW or already flagged
        const shouldEscalateToAdmin = Boolean(
          inc.incident_status === 'ADMIN_REVIEW' ||
          inc.conduct_monitoring_flag ||
          (isMember && inc.opened_by_role === 'COACH' && (inc.primary_issue_type === 'NO_SHOW' || (inc.issue_types ?? []).includes('NO_SHOW'))),
        );
        const nextStatus = shouldEscalateToAdmin ? 'ADMIN_REVIEW' : inc.incident_status;
        if (shouldEscalateToAdmin && inc.incident_status !== 'ADMIN_REVIEW') {
          await client.query(
            `UPDATE session_incidents
             SET incident_status = 'ADMIN_REVIEW',
                 admin_review_entered_at = COALESCE(admin_review_entered_at, $2::timestamptz),
                 admin_sla_deadline_at = COALESCE(admin_sla_deadline_at, $3::timestamptz)
             WHERE id = $1`,
            [inc.id, nowIso, new Date(now.getTime() + ADMIN_SLA_HOURS * HOUR_MS).toISOString()],
          );
        }

        await recordIncidentAudit(client, {
          incidentId: inc.id,
          actorUserId: user.id,
          actorRole: user.role,
          action: isLate ? 'LATE_EXPLANATION_SUBMITTED' : 'EXPLANATION_SUBMITTED',
          summary: `${user.role === 'COACH' ? 'Coach' : 'Hội viên'} đã gửi giải trình${isLate ? ' (gửi muộn)' : ''}${shouldEscalateToAdmin ? ' — chuyển Admin xem xét.' : '.'}`,
          afterState: { incidentStatus: nextStatus, isLate },
        });

        await emitIncidentNotifications(client, collector, {
          recipients: [{ userId: otherParty.userId, role: otherParty.role }],
          kind: 'SESSION_INCIDENT_EXPLANATION_SUBMITTED',
          incidentId: inc.id,
          bookingId: inc.booking_id,
          caseCode: inc.case_code,
          title: `Có giải trình mới (${inc.case_code})`,
          body: `${user.role === 'COACH' ? 'Coach' : 'Hội viên'} đã gửi giải trình${isLate ? ' (sau hạn 24 giờ)' : ''}.`,
          dedupeKey: `incident_exp:${entryId}`,
        });
        if (shouldEscalateToAdmin) {
          await notifyActiveAdmins(client, collector, {
            kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
            incidentId: inc.id,
            bookingId: inc.booking_id,
            caseCode: inc.case_code,
            title: `Hồ sơ ${inc.case_code} chờ Admin phân xử`,
            body: 'Hai bên chưa thống nhất — cần Admin xem xét và quyết định.',
            dedupeKey: `incident_exp_admin:${entryId}`,
          });
        }
      }

      const detail = await loadIncidentDetail(client, inc.id, user, now);
      return {
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không gửi được giải trình');
  });

  // 7. Supplement (never modifies original report!)
  router.post('/session-incidents/:id/supplements', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = supplementSchema.safeParse(request.body);
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Nội dung bổ sung không hợp lệ');
    }
    const user = request.authUser;
    if (!['MEMBER', 'COACH'].includes(user.role)) {
      return fail(response, 403, 'FORBIDDEN', 'Chỉ bên liên quan mới được bổ sung thông tin');
    }

    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (inc.member_id !== user.id && inc.coach_id !== user.id) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền bổ sung vào hồ sơ này');
      }
      if (inc.incident_status === 'RESOLVED') {
        throw httpError(409, 'INCIDENT_RESOLVED', 'Hồ sơ đã giải quyết — chỉ đọc');
      }

      // Anti-spam: cap supplements per cycle & block identical duplicate content within 2 minutes
      const cycleStart = await getCurrentCycleStart(client, inc.id);
      const { rows: [supCount] } = await client.query(
        `SELECT count(*)::int AS count FROM session_incident_entries
         WHERE incident_id = $1 AND entry_type = 'SUPPLEMENT' AND author_user_id = $2
           AND ($3::timestamptz IS NULL OR created_at >= $3::timestamptz)`,
        [inc.id, user.id, cycleStart],
      );
      if (Number(supCount?.count ?? 0) >= SUPPLEMENT_MAX_PER_CYCLE) {
        throw httpError(
          429,
          'SUPPLEMENT_LIMIT_REACHED',
          `Bạn đã đạt giới hạn ${SUPPLEMENT_MAX_PER_CYCLE} lần bổ sung trong lần xử lý này.`,
        );
      }
      const cutoffIso = new Date(Date.now() - SUPPLEMENT_DEDUPE_WINDOW_MS).toISOString();
      const { rows: [dupSup] } = await client.query(
        `SELECT id FROM session_incident_entries
         WHERE incident_id = $1 AND entry_type = 'SUPPLEMENT' AND author_user_id = $2
           AND trim(content) = trim($3) AND created_at >= $4::timestamptz
         LIMIT 1`,
        [inc.id, user.id, parsed.data.content, cutoffIso],
      );
      if (dupSup) {
        throw httpError(
          409,
          'DUPLICATE_SUPPLEMENT',
          'Nội dung bổ sung trùng lặp vừa được gửi. Vui lòng đợi hoặc nhập thông tin mới.',
        );
      }

      const entryId = randomUUID();
      await client.query(
        `INSERT INTO session_incident_entries (
           id, incident_id, entry_type, author_user_id, author_role, source_channel,
           occurred_at_note, content
         ) VALUES ($1, $2, 'SUPPLEMENT', $3, $4, 'APP', $5, $6)`,
        [entryId, inc.id, user.id, user.role, parsed.data.occurredAtNote ?? null, parsed.data.content],
      );

      await attachStagedEvidence(client, {
        incidentId: inc.id,
        entryId,
        uploaderUserId: user.id,
        evidenceIds: parsed.data.evidenceIds,
      });

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: user.id,
        actorRole: user.role,
        action: 'SUPPLEMENT_ADDED',
        summary: `${user.role === 'COACH' ? 'Coach' : 'Hội viên'} bổ sung thông tin (giữ nguyên bản gốc).`,
      });

      const detail = await loadIncidentDetail(client, inc.id, user);
      return { data: detail };
    }, 'Không bổ sung được thông tin hồ sơ');
  });

  // 8. Create versioned 2-party proposal (Coach or Admin -> Member responds)
  router.post('/session-incidents/:id/proposals', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = createProposalSchema.safeParse(request.body);
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Đề xuất không hợp lệ');
    }
    const user = request.authUser;
    if (!['COACH', 'ADMIN'].includes(user.role)) {
      return fail(response, 403, 'FORBIDDEN', 'Chỉ Coach phụ trách hoặc Admin mới tạo đề xuất giải quyết 2 bên');
    }

    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (user.role === 'COACH' && inc.coach_id !== user.id) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không phải Coach của buổi tập này');
      }
      if (inc.incident_status === 'RESOLVED') {
        throw httpError(409, 'INCIDENT_RESOLVED', 'Hồ sơ đã giải quyết, không thể tạo đề xuất mới');
      }

      // Anti-spam: block if same user already has a PENDING proposal or exceeded cycle cap
      const cycleStart = await getCurrentCycleStart(client, inc.id);
      const { rows: [pendingByMe] } = await client.query(
        `SELECT id FROM session_incident_proposals
         WHERE incident_id = $1 AND proposed_by_user_id = $2 AND status = 'PENDING'
           AND ($3::timestamptz IS NULL OR created_at >= $3::timestamptz)
         LIMIT 1`,
        [inc.id, user.id, cycleStart],
      );
      if (pendingByMe) {
        throw httpError(
          409,
          'PROPOSAL_ALREADY_PENDING',
          'Đề xuất trước đó đang chờ bên còn lại phản hồi.',
        );
      }
      if (user.role !== 'ADMIN') {
        const { rows: [propCount] } = await client.query(
          `SELECT count(*)::int AS count FROM session_incident_proposals
           WHERE incident_id = $1 AND proposed_by_user_id = $2
             AND ($3::timestamptz IS NULL OR created_at >= $3::timestamptz)`,
          [inc.id, user.id, cycleStart],
        );
        if (Number(propCount?.count ?? 0) >= PROPOSAL_MAX_PER_CYCLE) {
          throw httpError(
            429,
            'PROPOSAL_LIMIT_REACHED',
            `Bạn đã đạt giới hạn ${PROPOSAL_MAX_PER_CYCLE} đề xuất trong lần xử lý này.`,
          );
        }
      }

      const booking = await fetchSafeBookingRow(client, inc.booking_id, { forUpdate: true });
      const body = parsed.data;

      // A2 checks for self-refund on already COMPLETED sessions
      if (body.proposalType === 'REFUND_AND_CANCEL' && booking.status === 'COMPLETED') {
        if (booking.entitlement_status !== 'ACTIVE') {
          throw httpError(
            409,
            'SELF_REFUND_REQUIRES_ADMIN',
            'Gói Coach không còn hoạt động — trường hợp hoàn lượt buổi đã hoàn thành phải chuyển Admin xử lý',
          );
        }
        if (inc.has_completed_self_refund || Number(inc.entitlement_delta_applied) !== -1) {
          throw httpError(
            409,
            'ALREADY_REFUNDED',
            'Buổi tập đã hoàn thành này đã được hoàn lượt trước đó — không thể tự hoàn lượt lần hai',
          );
        }
      }

      let extraMinutes = null;
      let makeupEndsAt = null;
      if (body.proposalType === 'SAME_DAY_MAKEUP') {
        if (booking.status !== 'BOOKED') {
          throw httpError(409, 'MAKEUP_NOT_APPLICABLE', 'Chỉ áp dụng bù trong ngày cho buổi chưa chốt kết quả');
        }
        const validated = await validateSameDayMakeupWindow(client, {
          booking,
          extraMinutes: body.extraMinutes,
          makeupEndsAt: body.makeupEndsAt,
        });
        extraMinutes = validated.extraMinutes;
        makeupEndsAt = validated.makeupEndsAt;
      }

      // Supersede any existing active proposal (forcing fresh versioned consent!)
      await client.query(
        `UPDATE session_incident_proposals
         SET status = 'SUPERSEDED'
         WHERE incident_id = $1 AND status IN ('PENDING', 'ACCEPTED_AWAITING_EXECUTION')`,
        [inc.id],
      );

      const { rows: [verRow] } = await client.query(
        `SELECT COALESCE(MAX(version), 0)::int AS max_ver FROM session_incident_proposals WHERE incident_id = $1`,
        [inc.id],
      );
      const nextVersion = Number(verRow?.max_ver ?? 0) + 1;
      const proposalId = randomUUID();

      await client.query(
        `INSERT INTO session_incident_proposals (
           id, incident_id, version, proposal_type, proposed_by_user_id, proposed_by_role,
           target_responder_role, summary, extra_minutes, makeup_ends_at, status
         ) VALUES ($1, $2, $3, $4, $5, $6, 'MEMBER', $7, $8, $9::timestamptz, 'PENDING')`,
        [proposalId, inc.id, nextVersion, body.proposalType, user.id, user.role, body.summary, extraMinutes, makeupEndsAt],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: user.id,
        actorRole: user.role,
        action: 'PROPOSAL_CREATED',
        summary: `Tạo đề xuất phiên bản v${nextVersion} (${viLabel(PROPOSAL_TYPE_VI, body.proposalType)}) chờ Hội viên đồng ý.`,
        afterState: { proposalId, version: nextVersion, proposalType: body.proposalType, extraMinutes, makeupEndsAt },
      });

      const collector = createPostCommitNotificationCollector();
      await emitIncidentNotifications(client, collector, {
        recipients: [{ userId: inc.member_id, role: 'MEMBER' }],
        kind: 'SESSION_INCIDENT_PROPOSAL_RECEIVED',
        incidentId: inc.id,
        bookingId: inc.booking_id,
        caseCode: inc.case_code,
        title: `Có đề xuất xử lý mới (${inc.case_code} · v${nextVersion})`,
        body: 'Vui lòng xem và chọn Đồng ý hoặc Không đồng ý phương án. Im lặng không được xem là đồng ý.',
        metadata: { proposalId, version: nextVersion },
        dedupeKey: `incident_proposal:${proposalId}`,
      });

      const detail = await loadIncidentDetail(client, inc.id, user);
      return {
        status: 201,
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không tạo được đề xuất xử lý');
  });

  // 9. Respond to versioned 2-party proposal (A2, A3, §9, §10.3)
  router.post('/session-incidents/:id/proposals/:proposalId/respond', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const proposalId = uuid.safeParse(request.params.proposalId);
    const parsed = respondProposalSchema.safeParse(request.body);
    if (!incidentId.success || !proposalId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Phản hồi đề xuất không hợp lệ');
    }

    const user = request.authUser;
    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (inc.incident_status === 'RESOLVED') {
        throw httpError(409, 'INCIDENT_RESOLVED', 'Hồ sơ đã giải quyết');
      }

      const { rows: [proposal] } = await client.query(
        `SELECT * FROM session_incident_proposals WHERE id = $1 AND incident_id = $2 FOR UPDATE`,
        [proposalId.data, inc.id],
      );
      if (!proposal) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy đề xuất');
      if (proposal.status !== 'PENDING') {
        throw httpError(409, 'PROPOSAL_NOT_PENDING', 'Đề xuất không còn ở trạng thái chờ phản hồi');
      }
      if (proposal.target_responder_role !== user.role || (user.role === 'MEMBER' && inc.member_id !== user.id) || (user.role === 'COACH' && inc.coach_id !== user.id)) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không phải người có quyền phản hồi đề xuất này');
      }
      if (parsed.data.version != null && parsed.data.version !== Number(proposal.version)) {
        throw httpError(409, 'PROPOSAL_VERSION_MISMATCH', 'Đề xuất đã được cập nhật phiên bản mới — vui lòng tải lại và xác nhận phiên bản hiện hành');
      }

      const now = new Date();
      const nowIso = now.toISOString();
      const collector = createPostCommitNotificationCollector();

      if (!parsed.data.accept) {
        await client.query(
          `UPDATE session_incident_proposals
           SET status = 'DECLINED', responded_by_user_id = $2, responded_at = $3::timestamptz, response_note = $4
           WHERE id = $1`,
          [proposal.id, user.id, nowIso, parsed.data.note ?? null],
        );
        await client.query(
          `UPDATE session_incidents
           SET incident_status = 'ADMIN_REVIEW',
               admin_review_entered_at = COALESCE(admin_review_entered_at, $2::timestamptz),
               admin_sla_deadline_at = COALESCE(admin_sla_deadline_at, $3::timestamptz)
           WHERE id = $1`,
          [inc.id, nowIso, new Date(now.getTime() + ADMIN_SLA_HOURS * HOUR_MS).toISOString()],
        );
        await recordIncidentAudit(client, {
          incidentId: inc.id,
          actorUserId: user.id,
          actorRole: user.role,
          action: 'PROPOSAL_DECLINED',
          summary: `Từ chối đề xuất v${proposal.version} — chuyển Admin xem xét.`,
          afterState: { incidentStatus: 'ADMIN_REVIEW', proposalStatus: 'DECLINED' },
        });
        await emitIncidentNotifications(client, collector, {
          recipients: [{ userId: inc.coach_id, role: 'COACH' }],
          kind: 'SESSION_INCIDENT_PROPOSAL_RESPONDED',
          incidentId: inc.id,
          bookingId: inc.booking_id,
          caseCode: inc.case_code,
          title: `Đề xuất v${proposal.version} không được đồng ý (${inc.case_code})`,
          body: 'Hồ sơ đã được chuyển Admin xem xét và quyết định.',
          dedupeKey: `incident_prop_decline:${proposal.id}`,
        });
        await notifyActiveAdmins(client, collector, {
          kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
          incidentId: inc.id,
          bookingId: inc.booking_id,
          caseCode: inc.case_code,
          title: `Hồ sơ ${inc.case_code} cần Admin phân xử`,
          body: `Hội viên không đồng ý đề xuất v${proposal.version}.`,
          dedupeKey: `incident_prop_decline_admin:${proposal.id}`,
        });

        const detail = await loadIncidentDetail(client, inc.id, user, now);
        return {
          data: detail,
          afterCommit: () => collector.flush({ database, realtime, fcm }),
        };
      }

      // ACCEPT path
      const booking = await fetchSafeBookingRow(client, inc.booking_id, { forUpdate: true });

      // §10.3: SAME_DAY_MAKEUP Step 1 — re-validate schedule/hours and hold in ACCEPTED_AWAITING_EXECUTION
      if (proposal.proposal_type === 'SAME_DAY_MAKEUP') {
        await validateSameDayMakeupWindow(client, {
          booking,
          extraMinutes: proposal.extra_minutes != null ? Number(proposal.extra_minutes) : undefined,
          makeupEndsAt: proposal.makeup_ends_at ? new Date(proposal.makeup_ends_at).toISOString() : undefined,
        });
        await client.query(
          `UPDATE session_incident_proposals
           SET status = 'ACCEPTED_AWAITING_EXECUTION',
               responded_by_user_id = $2,
               responded_at = $3::timestamptz,
               response_note = $4
           WHERE id = $1`,
          [proposal.id, user.id, nowIso, parsed.data.note ?? null],
        );
        await recordIncidentAudit(client, {
          incidentId: inc.id,
          actorUserId: user.id,
          actorRole: user.role,
          action: 'MAKEUP_PROPOSAL_ACCEPTED',
          summary: `Hội viên đồng ý đề xuất bù trong ngày v${proposal.version} — chờ xác nhận đã thực hiện xong (chưa trừ lượt).`,
          afterState: { proposalStatus: 'ACCEPTED_AWAITING_EXECUTION', creditStatus: inc.credit_status },
        });
        await emitIncidentNotifications(client, collector, {
          recipients: [{ userId: inc.coach_id, role: 'COACH' }],
          kind: 'SESSION_INCIDENT_PROPOSAL_RESPONDED',
          incidentId: inc.id,
          bookingId: inc.booking_id,
          caseCode: inc.case_code,
          title: `Hội viên đã đồng ý bù trong ngày (${inc.case_code})`,
          body: 'Sau khi bù xong, vui lòng xác nhận hoàn tất trong hồ sơ sự cố.',
          dedupeKey: `incident_makeup_accept:${proposal.id}`,
        });
        const detail = await loadIncidentDetail(client, inc.id, user, now);
        return {
          data: detail,
          afterCommit: () => collector.flush({ database, realtime, fcm }),
        };
      }

      // Immediate 2-party self-settle proposals (REFUND_AND_CANCEL, CONFIRM_COMPLETED, CHARGE_MEMBER_NO_SHOW)
      let bookingStatusAfter = booking.status;
      let creditStatusAfter = inc.credit_status;
      let targetDelta = Number(inc.entitlement_delta_applied);
      let decisionCode = 'NO_CREDIT_CHANGE';
      let cancelReasonCode = null;
      let setSelfRefundMonitoring = false;
      let setCompletedSelfRefund = false;
      const keepConductFlag = Boolean(inc.conduct_monitoring_flag || hasConductIssue(inc.issue_types));

      if (proposal.proposal_type === 'REFUND_AND_CANCEL') {
        if (booking.status === 'COMPLETED') {
          if (booking.entitlement_status !== 'ACTIVE' || inc.has_completed_self_refund || Number(inc.entitlement_delta_applied) !== -1) {
            throw httpError(
              409,
              'SELF_REFUND_REQUIRES_ADMIN',
              'Trường hợp hoàn lượt này không đủ điều kiện tự thỏa thuận — vui lòng chuyển Admin',
            );
          }
          // §9: Preserve COMPLETED when refunding an already completed session!
          bookingStatusAfter = 'COMPLETED';
          creditStatusAfter = 'REFUNDED';
          targetDelta = 0; // -1 -> 0 (+1 credit refunded!)
          decisionCode = 'REFUND_CREDIT';
          setSelfRefundMonitoring = true;
          setCompletedSelfRefund = true;
        } else {
          bookingStatusAfter = 'CANCELLED';
          creditStatusAfter = 'REFUNDED';
          targetDelta = 0; // 0 -> 0 (release hold only, NO +1!)
          decisionCode = 'RELEASE_HOLD_CANCEL';
          cancelReasonCode = 'TWO_PARTY_REFUND';
        }
      } else if (proposal.proposal_type === 'CONFIRM_COMPLETED') {
        bookingStatusAfter = 'COMPLETED';
        creditStatusAfter = 'CHARGED';
        targetDelta = -1;
        decisionCode = 'CONFIRM_COMPLETED';
      } else if (proposal.proposal_type === 'CHARGE_MEMBER_NO_SHOW') {
        bookingStatusAfter = 'CANCELLED';
        creditStatusAfter = 'CHARGED';
        targetDelta = -1;
        decisionCode = 'MEMBER_NO_SHOW_CHARGE';
        cancelReasonCode = 'MEMBER_NO_SHOW';
      }

      const creditResult = await applyIncidentCreditDelta(client, {
        incident: inc,
        targetDelta,
        actorId: user.id,
      });
      const reconFlag = creditResult.exception !== 'NONE';
      const effectiveCreditAfter = reconFlag && targetDelta === -1 ? inc.credit_status : creditStatusAfter;

      if (bookingStatusAfter !== booking.status || cancelReasonCode) {
        await client.query(
          `UPDATE coach_bookings
           SET status = $2,
               resolved_at = COALESCE(resolved_at, $3::timestamptz),
               resolved_by = COALESCE(resolved_by, $4),
               charged_at = CASE
                 WHEN $2 = 'COMPLETED' THEN COALESCE(charged_at, $3::timestamptz)
                 WHEN $5 = -1 AND $6 THEN COALESCE(charged_at, $3::timestamptz)
                 ELSE charged_at
               END,
               cancel_reason_code = COALESCE($7, cancel_reason_code)
           WHERE id = $1`,
          [
            booking.id,
            bookingStatusAfter,
            nowIso,
            user.id,
            targetDelta,
            creditResult.exception === 'NONE',
            cancelReasonCode,
          ],
        );
      }

      await client.query(
        `UPDATE session_incident_proposals
         SET status = 'ACCEPTED_SETTLED',
             responded_by_user_id = $2,
             responded_at = $3::timestamptz,
             response_note = $4
         WHERE id = $1`,
        [proposal.id, user.id, nowIso, parsed.data.note ?? null],
      );

      const resolutionId = randomUUID();
      const cycleNumber = Number(inc.reopen_count ?? 0) + 1;
      const purgeAt = new Date(now.getTime() + EVIDENCE_RETENTION_DAYS * DAY_MS).toISOString();

      await client.query(
        `INSERT INTO session_incident_resolutions (
           id, incident_id, cycle_number, settlement_type, decision_code,
           booking_status_before, booking_status_after,
           credit_status_before, credit_status_after,
           session_cancel_reason, entitlement_delta,
           remaining_sessions_before, remaining_sessions_after,
           reconciliation_exception, reason, decided_by_user_id, decided_by_role
         ) VALUES ($1, $2, $3, 'SELF_AGREED', $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16)`,
        [
          resolutionId,
          inc.id,
          cycleNumber,
          decisionCode,
          booking.status,
          bookingStatusAfter,
          inc.credit_status,
          effectiveCreditAfter,
          cancelReasonCode,
          creditResult.deltaApplied,
          creditResult.remainingBefore,
          creditResult.remainingAfter,
          creditResult.exception,
          parsed.data.note || proposal.summary,
          user.id,
          user.role,
        ],
      );

      await client.query(
        `UPDATE session_incidents
         SET incident_status = 'RESOLVED',
             credit_status = $2,
             session_cancel_reason = $3,
             settlement_type = 'SELF_AGREED',
             entitlement_delta_applied = $4,
             conduct_monitoring_flag = $5,
             self_refund_monitoring_flag = self_refund_monitoring_flag OR $6,
             has_completed_self_refund = has_completed_self_refund OR $7,
             reconciliation_flag = reconciliation_flag OR $8,
             current_resolution_id = $9,
             resolved_at = $10::timestamptz,
             evidence_purge_at = $11::timestamptz,
             blocks_coach_confirm = false
         WHERE id = $1`,
        [
          inc.id,
          effectiveCreditAfter,
          cancelReasonCode,
          creditResult.newDeltaTotal,
          keepConductFlag,
          setSelfRefundMonitoring,
          setCompletedSelfRefund,
          reconFlag,
          resolutionId,
          nowIso,
          purgeAt,
        ],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: user.id,
        actorRole: user.role,
        action: 'PROPOSAL_ACCEPTED_SETTLED',
        summary: `Hai bên tự thỏa thuận đề xuất v${proposal.version} (${viLabel(DECISION_CODE_VI, decisionCode)}).`,
        beforeState: { bookingStatus: booking.status, creditStatus: inc.credit_status, remainingSessions: creditResult.remainingBefore },
        afterState: {
          bookingStatus: bookingStatusAfter,
          creditStatus: effectiveCreditAfter,
          remainingSessions: creditResult.remainingAfter,
          conductMonitoringFlag: keepConductFlag,
          selfRefundMonitoringFlag: setSelfRefundMonitoring || inc.self_refund_monitoring_flag,
        },
      });

      await emitIncidentNotifications(client, collector, {
        recipients: [
          { userId: inc.member_id, role: 'MEMBER' },
          { userId: inc.coach_id, role: 'COACH' },
        ],
        kind: 'SESSION_INCIDENT_RESOLVED',
        incidentId: inc.id,
        bookingId: inc.booking_id,
        caseCode: inc.case_code,
        title: `Hồ sơ ${inc.case_code} đã chốt (Tự thỏa thuận)`,
        body: 'Hai bên đã thống nhất phương án xử lý và cập nhật trạng thái lượt.',
        dedupeKey: `incident_settled:${proposal.id}`,
      });

      const detail = await loadIncidentDetail(client, inc.id, user, now);
      return {
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không phản hồi được đề xuất');
  });

  // 10. §10.3 Step 2: Confirm Same-Day Makeup Execution Done (or failed -> Admin review)
  router.post('/session-incidents/:id/proposals/:proposalId/confirm-makeup-done', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const proposalId = uuid.safeParse(request.params.proposalId);
    const parsed = confirmMakeupSchema.safeParse(request.body);
    if (!incidentId.success || !proposalId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Dữ liệu xác nhận bù giờ không hợp lệ');
    }

    const user = request.authUser;
    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (user.role !== 'ADMIN' && inc.member_id !== user.id && inc.coach_id !== user.id) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền xác nhận bù giờ cho hồ sơ này');
      }
      if (inc.incident_status === 'RESOLVED') {
        throw httpError(409, 'INCIDENT_RESOLVED', 'Hồ sơ đã giải quyết');
      }

      const { rows: [proposal] } = await client.query(
        `SELECT * FROM session_incident_proposals WHERE id = $1 AND incident_id = $2 FOR UPDATE`,
        [proposalId.data, inc.id],
      );
      if (!proposal || proposal.proposal_type !== 'SAME_DAY_MAKEUP' || proposal.status !== 'ACCEPTED_AWAITING_EXECUTION') {
        throw httpError(409, 'PROPOSAL_NOT_AWAITING_EXECUTION', 'Đề xuất bù trong ngày chưa ở trạng thái chờ xác nhận thực hiện');
      }

      const now = new Date();
      const nowIso = now.toISOString();
      const collector = createPostCommitNotificationCollector();

      if (!parsed.data.completed) {
        await client.query(
          `UPDATE session_incident_proposals
           SET status = 'DECLINED', response_note = COALESCE($2, response_note)
           WHERE id = $1`,
          [proposal.id, parsed.data.note ?? 'Bù không thành công — chuyển Admin'],
        );
        await client.query(
          `UPDATE session_incidents
           SET incident_status = 'ADMIN_REVIEW',
               admin_review_entered_at = COALESCE(admin_review_entered_at, $2::timestamptz),
               admin_sla_deadline_at = COALESCE(admin_sla_deadline_at, $3::timestamptz)
           WHERE id = $1`,
          [inc.id, nowIso, new Date(now.getTime() + ADMIN_SLA_HOURS * HOUR_MS).toISOString()],
        );
        await recordIncidentAudit(client, {
          incidentId: inc.id,
          actorUserId: user.id,
          actorRole: user.role,
          action: 'MAKEUP_FAILED_ESCALATED',
          summary: 'Bù thời gian trong ngày không thành công — chuyển Admin xem xét.',
        });
        await notifyActiveAdmins(client, collector, {
          kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
          incidentId: inc.id,
          bookingId: inc.booking_id,
          caseCode: inc.case_code,
          title: `Hồ sơ ${inc.case_code}: bù trong ngày không thành công`,
          body: 'Hai bên không hoàn tất bù trong ngày — cần Admin quyết định lượt.',
          dedupeKey: `incident_makeup_fail:${proposal.id}`,
        });
        const detail = await loadIncidentDetail(client, inc.id, user, now);
        return {
          data: detail,
          afterCommit: () => collector.flush({ database, realtime, fcm }),
        };
      }

      // Mark makeup executed & settle booking COMPLETED + CHARGED (1 credit total, no extra booking!)
      const booking = await fetchSafeBookingRow(client, inc.booking_id, { forUpdate: true });
      const creditResult = await applyIncidentCreditDelta(client, {
        incident: inc,
        targetDelta: -1,
        actorId: user.id,
      });

      const confirmedBy = [...new Set([...(proposal.makeup_confirmed_by_user_ids ?? []), user.id])];
      await client.query(
        `UPDATE session_incident_proposals
         SET status = 'CONFIRMED_EXECUTED',
             makeup_confirmed_by_user_ids = $2::uuid[],
             makeup_executed_at = $3::timestamptz
         WHERE id = $1`,
        [proposal.id, confirmedBy, nowIso],
      );

      await client.query(
        `UPDATE coach_bookings
         SET status = 'COMPLETED',
             resolved_at = COALESCE(resolved_at, $2::timestamptz),
             resolved_by = COALESCE(resolved_by, $3),
             charged_at = CASE WHEN $4 THEN COALESCE(charged_at, $2::timestamptz) ELSE charged_at END
         WHERE id = $1`,
        [booking.id, nowIso, user.id, creditResult.exception === 'NONE'],
      );

      const resolutionId = randomUUID();
      const cycleNumber = Number(inc.reopen_count ?? 0) + 1;
      const purgeAt = new Date(now.getTime() + EVIDENCE_RETENTION_DAYS * DAY_MS).toISOString();
      const effectiveCreditAfter = creditResult.exception === 'NONE' ? 'CHARGED' : inc.credit_status;

      await client.query(
        `INSERT INTO session_incident_resolutions (
           id, incident_id, cycle_number, settlement_type, decision_code,
           booking_status_before, booking_status_after,
           credit_status_before, credit_status_after,
           entitlement_delta, remaining_sessions_before, remaining_sessions_after,
           reconciliation_exception, reason, decided_by_user_id, decided_by_role
         ) VALUES ($1, $2, $3, 'SELF_AGREED', 'CONFIRM_COMPLETED', $4, 'COMPLETED', $5, $6, $7, $8, $9, $10, $11, $12, $13)`,
        [
          resolutionId,
          inc.id,
          cycleNumber,
          booking.status,
          inc.credit_status,
          effectiveCreditAfter,
          creditResult.deltaApplied,
          creditResult.remainingBefore,
          creditResult.remainingAfter,
          creditResult.exception,
          parsed.data.note || 'Đã hoàn thành bù thời gian trong ngày và chốt đúng 1 lượt.',
          user.id,
          user.role,
        ],
      );

      await client.query(
        `UPDATE session_incidents
         SET incident_status = 'RESOLVED',
             credit_status = $2,
             settlement_type = 'SELF_AGREED',
             entitlement_delta_applied = $3,
             reconciliation_flag = reconciliation_flag OR $4,
             current_resolution_id = $5,
             resolved_at = $6::timestamptz,
             evidence_purge_at = $7::timestamptz,
             blocks_coach_confirm = false
         WHERE id = $1`,
        [
          inc.id,
          effectiveCreditAfter,
          creditResult.newDeltaTotal,
          creditResult.exception !== 'NONE',
          resolutionId,
          nowIso,
          purgeAt,
        ],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: user.id,
        actorRole: user.role,
        action: 'MAKEUP_CONFIRMED_EXECUTED',
        summary: 'Xác nhận đã thực hiện bù thời gian trong ngày — chốt buổi Hoàn thành và trừ đúng 1 lượt.',
        beforeState: { bookingStatus: booking.status, creditStatus: inc.credit_status, remainingSessions: creditResult.remainingBefore },
        afterState: { bookingStatus: 'COMPLETED', creditStatus: effectiveCreditAfter, remainingSessions: creditResult.remainingAfter },
      });

      await emitIncidentNotifications(client, collector, {
        recipients: [
          { userId: inc.member_id, role: 'MEMBER' },
          { userId: inc.coach_id, role: 'COACH' },
        ],
        kind: 'SESSION_INCIDENT_MAKEUP_CONFIRMED',
        incidentId: inc.id,
        bookingId: inc.booking_id,
        caseCode: inc.case_code,
        title: `Đã xác nhận bù giờ (${inc.case_code})`,
        body: 'Buổi tập đã hoàn thành và tính đúng 1 lượt.',
        dedupeKey: `incident_makeup_done:${proposal.id}`,
      });

      const detail = await loadIncidentDetail(client, inc.id, user, now);
      return {
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không xác nhận được hoàn tất bù giờ');
  });

  // 11. Manual escalation to Admin Review
  router.post('/session-incidents/:id/escalate', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = escalateSchema.safeParse(request.body ?? {});
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Yêu cầu chuyển Admin không hợp lệ');
    }
    const user = request.authUser;
    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (inc.member_id !== user.id && inc.coach_id !== user.id) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền thao tác trên hồ sơ này');
      }
      if (inc.incident_status === 'RESOLVED') {
        throw httpError(409, 'INCIDENT_RESOLVED', 'Hồ sơ đã giải quyết');
      }
      if (inc.incident_status === 'ADMIN_REVIEW') {
        throw httpError(
          409,
          'ALREADY_IN_ADMIN_REVIEW',
          'Hồ sơ đã được chuyển Admin xem xét trước đó.',
        );
      }

      const now = new Date();
      const nowIso = now.toISOString();
      await client.query(
        `UPDATE session_incidents
         SET incident_status = 'ADMIN_REVIEW',
             admin_review_entered_at = COALESCE(admin_review_entered_at, $2::timestamptz),
             admin_sla_deadline_at = COALESCE(admin_sla_deadline_at, $3::timestamptz)
         WHERE id = $1`,
        [inc.id, nowIso, new Date(now.getTime() + ADMIN_SLA_HOURS * HOUR_MS).toISOString()],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: user.id,
        actorRole: user.role,
        action: 'ESCALATED_TO_ADMIN',
        summary: parsed.data.reason
          ? `Chuyển Admin xem xét: ${parsed.data.reason}`
          : 'Người tham gia yêu cầu Admin xem xét.',
      });

      const collector = createPostCommitNotificationCollector();
      await notifyActiveAdmins(client, collector, {
        kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
        incidentId: inc.id,
        bookingId: inc.booking_id,
        caseCode: inc.case_code,
        title: `Yêu cầu Admin xem xét (${inc.case_code})`,
        body: parsed.data.reason || 'Một bên đã chuyển hồ sơ lên Admin xem xét.',
        dedupeKey: `incident_escalate:${inc.id}`,
      });

      const detail = await loadIncidentDetail(client, inc.id, user, now);
      return {
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không chuyển được hồ sơ lên Admin');
  });

  // 12. Reconsideration request (1x within 48h after booking ends; Admin decides reopen)
  router.post('/session-incidents/:id/reconsideration', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = reconsiderationSchema.safeParse(request.body);
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Lý do xem xét lại không hợp lệ');
    }
    const user = request.authUser;
    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT si.*, b.ends_at AS booking_ends_at
         FROM session_incidents si
         JOIN coach_bookings b ON b.id = si.booking_id
         WHERE si.id = $1 FOR UPDATE OF si`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (inc.member_id !== user.id && inc.coach_id !== user.id) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền gửi yêu cầu xem xét lại');
      }
      if (inc.incident_status !== 'RESOLVED') {
        throw httpError(409, 'INCIDENT_OPEN', 'Hồ sơ vẫn đang mở xử lý');
      }
      if (inc.reconsideration_requested_at) {
        throw httpError(409, 'RECONSIDERATION_ALREADY_SENT', 'Bạn đã gửi yêu cầu xem xét lại cho hồ sơ này');
      }
      const reportDeadlineMs = new Date(inc.booking_ends_at).getTime() + REPORT_WINDOW_HOURS * HOUR_MS;
      const now = new Date();
      if (now.getTime() > reportDeadlineMs) {
        throw httpError(
          409,
          'RECONSIDERATION_WINDOW_EXPIRED',
          'Đã quá hạn 48 giờ gửi yêu cầu xem xét lại trên ứng dụng. Vui lòng liên hệ kênh hỗ trợ.',
        );
      }

      const entryId = randomUUID();
      await client.query(
        `INSERT INTO session_incident_entries (
           id, incident_id, entry_type, author_user_id, author_role, source_channel, content
         ) VALUES ($1, $2, 'RECONSIDERATION_REQUEST', $3, $4, 'APP', $5)`,
        [entryId, inc.id, user.id, user.role, parsed.data.reason],
      );
      await client.query(
        `UPDATE session_incidents
         SET reconsideration_requested_at = $2::timestamptz,
             reconsideration_requested_by_user_id = $3
         WHERE id = $1`,
        [inc.id, now.toISOString(), user.id],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: user.id,
        actorRole: user.role,
        action: 'RECONSIDERATION_REQUESTED',
        summary: `Gửi yêu cầu xem xét lại hồ sơ ${inc.case_code} (Admin quyết định mở lại).`,
      });

      const collector = createPostCommitNotificationCollector();
      await notifyActiveAdmins(client, collector, {
        kind: 'SESSION_INCIDENT_ADMIN_REVIEW',
        incidentId: inc.id,
        bookingId: inc.booking_id,
        caseCode: inc.case_code,
        title: `Yêu cầu xem xét lại (${inc.case_code})`,
        body: parsed.data.reason,
        dedupeKey: `incident_reconsider:${entryId}`,
      });

      const detail = await loadIncidentDetail(client, inc.id, user, now);
      return {
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không gửi được yêu cầu xem xét lại');
  });

  // 13. Upload private evidence image (JPEG/PNG/WebP magic-byte, <=10MB, Sharp EXIF strip, max 5/user/case)
  const evidenceUploadMiddleware = (request, response, next) => {
    const contentType = String(request.headers['content-type'] ?? '').toLowerCase();
    if (contentType.startsWith('multipart/form-data')) {
      return uploadEvidence.single('file')(request, response, (err) => {
        if (err) {
          if (err.code === 'LIMIT_FILE_SIZE') {
            return fail(response, 413, 'EVIDENCE_TOO_LARGE', 'Ảnh bằng chứng vượt quá giới hạn 10 MB');
          }
          return fail(response, 422, 'VALIDATION_ERROR', 'Tệp tải lên không hợp lệ');
        }
        return next();
      });
    }
    return raw({ type: ['image/jpeg', 'image/png', 'image/webp'], limit: EVIDENCE_MAX_BYTES })(
      request,
      response,
      (err) => {
        if (err) {
          if (err.status === 413) {
            return fail(response, 413, 'EVIDENCE_TOO_LARGE', 'Ảnh bằng chứng vượt quá giới hạn 10 MB');
          }
          return fail(response, 422, 'VALIDATION_ERROR', 'Ảnh bằng chứng không hợp lệ');
        }
        return next();
      },
    );
  };

  router.post('/session-incidents/:id/evidence', evidenceUploadMiddleware, async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    if (!incidentId.success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã hồ sơ không hợp lệ');

    if (!imageStorage || typeof imageStorage.put !== 'function') {
      return fail(response, 503, 'SERVICE_UNAVAILABLE', 'Lưu trữ ảnh chưa được cấu hình');
    }

    const rawBuffer = request.file?.buffer ?? (Buffer.isBuffer(request.body) ? request.body : null);
    const originalFilename = request.file?.originalname ?? request.get('x-file-name') ?? 'evidence';
    const attachImmediately = request.body?.attach !== 'false' && request.query?.staged !== 'true';
    const entryIdParam = request.body?.entryId ?? null;

    if (!rawBuffer || !Buffer.isBuffer(rawBuffer) || rawBuffer.length === 0) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Vui lòng chọn tệp ảnh bằng chứng');
    }

    let processed;
    try {
      processed = await processEvidenceImage(rawBuffer, originalFilename);
    } catch (cause) {
      return handleError(response, cause, 'Ảnh bằng chứng không hợp lệ');
    }

    const user = request.authUser;
    const mediaId = randomUUID();
    const evidenceId = randomUUID();
    let storedKey = null;

    let client;
    try {
      client = await database.connect();
      await client.query('BEGIN');

      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');

      const isAdmin = user.role === 'ADMIN';
      const isParticipant = inc.member_id === user.id || inc.coach_id === user.id;
      if (!isAdmin && !isParticipant) {
        throw httpError(403, 'FORBIDDEN', 'Bạn không có quyền tải bằng chứng lên hồ sơ này');
      }
      if (inc.incident_status === 'RESOLVED' && !isAdmin) {
        throw httpError(409, 'INCIDENT_RESOLVED', 'Hồ sơ đã giải quyết — không thể thêm bằng chứng');
      }

      // Enforce 5 photos/user/case across initial + supplement + reopen
      const { rows: [quota] } = await client.query(
        `SELECT count(*)::int AS count FROM session_incident_evidence
         WHERE incident_id = $1 AND uploader_user_id = $2 AND status IN ('STAGED', 'ATTACHED')`,
        [inc.id, user.id],
      );
      if (Number(quota?.count ?? 0) >= EVIDENCE_MAX_PER_USER) {
        throw httpError(
          409,
          'EVIDENCE_LIMIT_REACHED',
          `Mỗi người chỉ được gửi tối đa ${EVIDENCE_MAX_PER_USER} ảnh bằng chứng trong một hồ sơ`,
        );
      }

      storedKey = await storeIncidentEvidenceFile({
        imageStorage,
        mediaId,
        processed,
      });

      const now = new Date();
      const expiresAt = new Date(now.getTime() + EVIDENCE_RETENTION_DAYS * DAY_MS).toISOString();

      await client.query(
        `INSERT INTO media_assets (
           id, owner_id, purpose, access_scope, storage_key, original_name,
           mime_type, size_bytes, width, height, status, expires_at, ready_at, created_at
         ) VALUES ($1, $2, 'SESSION_INCIDENT', 'PRIVATE', $3, $4, $5, $6, $7, $8, 'READY', $9::timestamptz, $10::timestamptz, $10::timestamptz)`,
        [
          mediaId,
          user.id,
          storedKey,
          processed.originalFilename,
          processed.mimeType,
          processed.sizeBytes,
          processed.width,
          processed.height,
          expiresAt,
          now.toISOString(),
        ],
      );

      const status = attachImmediately ? 'ATTACHED' : 'STAGED';
      const { rows: [created] } = await client.query(
        `INSERT INTO session_incident_evidence (
           id, incident_id, entry_id, media_asset_id, uploader_user_id, uploader_role,
           original_filename, file_size_bytes, mime_type, status
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
         RETURNING *`,
        [
          evidenceId,
          inc.id,
          entryIdParam && uuid.safeParse(entryIdParam).success ? entryIdParam : null,
          mediaId,
          user.id,
          user.role,
          processed.originalFilename,
          processed.sizeBytes,
          processed.mimeType,
          status,
        ],
      );

      await client.query('COMMIT');
      return response.status(201).json({
        data: formatEvidence({ ...created, uploader_name: user.full_name }),
      });
    } catch (cause) {
      if (client) await client.query('ROLLBACK').catch(() => {});
      if (storedKey && typeof imageStorage.remove === 'function') {
        await imageStorage.remove(storedKey).catch(() => {});
      }
      return handleError(response, cause, 'Không tải lên được ảnh bằng chứng');
    } finally {
      client?.release();
    }
  });

  // 14. Short-lived signed URL (<= 15m) for evidence image (participant or ADMIN only)
  router.get('/session-incidents/:id/evidence/:evidenceId/access-url', async (request, response) => {
    const incidentId = uuid.safeParse(request.params.id);
    const evidenceId = uuid.safeParse(request.params.evidenceId);
    if (!incidentId.success || !evidenceId.success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã hồ sơ hoặc bằng chứng không hợp lệ');
    }

    try {
      const { rows: [row] } = await database.query(
        `SELECT ev.*, si.member_id, si.coach_id
         FROM session_incident_evidence ev
         JOIN session_incidents si ON si.id = ev.incident_id
         WHERE ev.id = $1 AND ev.incident_id = $2`,
        [evidenceId.data, incidentId.data],
      );
      if (!row) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy bằng chứng');

      const user = request.authUser;
      const isAdmin = user.role === 'ADMIN';
      const isParticipant = row.member_id === user.id || row.coach_id === user.id;
      if (!isAdmin && !isParticipant) {
        return fail(response, 403, 'FORBIDDEN', 'Bạn không có quyền xem ảnh bằng chứng này');
      }
      if (row.status === 'PURGED') {
        return response.json({
          data: {
            id: row.id,
            status: 'PURGED',
            purgedAt: row.purged_at,
            url: null,
            expiresAt: null,
            expiredLabel: 'Bằng chứng đã hết thời hạn lưu',
          },
        });
      }

      const expiresUnix = Math.floor(Date.now() / 1000) + EVIDENCE_URL_TTL_SECONDS;
      const sig = signEvidenceUrlToken(jwtSecret, incidentId.data, evidenceId.data, expiresUnix);
      const url = `/api/v1/session-incidents/${incidentId.data}/evidence/${evidenceId.data}/content?expires=${expiresUnix}&sig=${sig}`;
      return response.json({
        data: {
          id: row.id,
          status: row.status,
          url,
          expiresAt: new Date(expiresUnix * 1000).toISOString(),
          ttlSeconds: EVIDENCE_URL_TTL_SECONDS,
        },
      });
    } catch (cause) {
      return handleError(response, cause, 'Không tạo được liên kết xem bằng chứng');
    }
  });

  // ===================== ADMIN ENDPOINTS (STRICT ADMIN ROLE CHECK PER §10.6) =====================

  // A1. List session incidents with filters
  router.get('/admin/session-incidents', async (request, response) => {
    if (!requireStrictAdmin(request, response)) return;

    const { status, issueType, q, memberId, coachId, settlementType, monitoringOnly, overdueSlaOnly, from, to } = request.query;
    const params = [];
    const conditions = ['1=1'];

    if (typeof status === 'string' && ['SUBMITTED', 'AWAITING_EXPLANATION', 'ADMIN_REVIEW', 'RESOLVED'].includes(status.toUpperCase())) {
      params.push(status.toUpperCase());
      conditions.push(`si.incident_status = $${params.length}`);
    }
    if (typeof settlementType === 'string' && ['SELF_AGREED', 'ADMIN_DECIDED'].includes(settlementType.toUpperCase())) {
      params.push(settlementType.toUpperCase());
      conditions.push(`si.settlement_type = $${params.length}`);
    }
    if (typeof issueType === 'string' && ISSUE_TYPES.includes(issueType.toUpperCase())) {
      params.push(issueType.toUpperCase());
      conditions.push(`(si.primary_issue_type = $${params.length} OR $${params.length} = ANY(si.issue_types))`);
    }
    if (typeof memberId === 'string' && uuid.safeParse(memberId).success) {
      params.push(memberId);
      conditions.push(`si.member_id = $${params.length}`);
    }
    if (typeof coachId === 'string' && uuid.safeParse(coachId).success) {
      params.push(coachId);
      conditions.push(`si.coach_id = $${params.length}`);
    }
    if (monitoringOnly === 'true' || monitoringOnly === '1') {
      conditions.push(`(si.conduct_monitoring_flag = true OR si.self_refund_monitoring_flag = true OR si.reconciliation_flag = true)`);
    }
    if (overdueSlaOnly === 'true' || overdueSlaOnly === '1') {
      conditions.push(`(si.incident_status = 'ADMIN_REVIEW' AND si.admin_sla_deadline_at IS NOT NULL AND si.admin_sla_deadline_at < statement_timestamp())`);
    }
    if (typeof from === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(from)) {
      params.push(from);
      conditions.push(`(si.created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date >= $${params.length}::date`);
    }
    if (typeof to === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(to)) {
      params.push(to);
      conditions.push(`(si.created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date <= $${params.length}::date`);
    }
    if (typeof q === 'string' && q.trim()) {
      params.push(`%${q.trim()}%`);
      conditions.push(`(si.case_code ILIKE $${params.length} OR m.full_name ILIKE $${params.length} OR c.full_name ILIKE $${params.length})`);
    }

    try {
      const { rows } = await database.query(
        `SELECT si.*, m.full_name AS member_name, c.full_name AS coach_name,
                b.status AS booking_status, b.starts_at AS booking_starts_at, b.ends_at AS booking_ends_at,
                COALESCE(e.plan_name, h.plan_name) AS plan_name,
                (SELECT count(*)::int FROM session_incident_evidence ev
                 WHERE ev.incident_id = si.id AND ev.status IN ('ATTACHED', 'PURGED')) AS evidence_count
         FROM session_incidents si
         JOIN coach_bookings b ON b.id = si.booking_id
         JOIN users m ON m.id = si.member_id
         JOIN users c ON c.id = si.coach_id
         JOIN coach_entitlements e ON e.id = si.entitlement_id
         LEFT JOIN coach_payment_holds h ON h.id = e.hold_id
         WHERE ${conditions.join(' AND ')}
         ORDER BY
           CASE si.incident_status WHEN 'ADMIN_REVIEW' THEN 1 WHEN 'AWAITING_EXPLANATION' THEN 2 WHEN 'SUBMITTED' THEN 3 ELSE 4 END ASC,
           si.created_at DESC
         LIMIT 200`,
        params,
      );
      const now = new Date();
      return response.json({ data: rows.map((r) => formatIncidentSummary(r, now)) });
    } catch (cause) {
      return handleError(response, cause, 'Không tải được danh sách phản ánh buổi tập');
    }
  });

  // A2. Admin incident detail
  router.get('/admin/session-incidents/:id', async (request, response) => {
    if (!requireStrictAdmin(request, response)) return;
    const incidentId = uuid.safeParse(request.params.id);
    if (!incidentId.success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã hồ sơ không hợp lệ');

    return withTx(database, response, async (client) => {
      const detail = await loadIncidentDetail(client, incidentId.data, request.authUser);
      if (!detail) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      return { data: detail };
    }, 'Không tải được chi tiết hồ sơ phản ánh');
  });

  // A3. Admin open incident from review queue or operational exception (must store reason)
  router.post('/admin/session-incidents', async (request, response) => {
    if (!requireStrictAdmin(request, response)) return;
    const parsed = adminCreateIncidentSchema.safeParse(request.body);
    if (!parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error.issues[0]?.message || 'Dữ liệu mở hồ sơ không hợp lệ');
    }

    const admin = request.authUser;
    return withTx(database, response, async (client) => {
      const body = parsed.data;
      const booking = await fetchSafeBookingRow(client, body.bookingId, { forUpdate: true });
      if (!booking) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy buổi tập');

      const { rows: [existing] } = await client.query(
        `SELECT id, case_code FROM session_incidents WHERE booking_id = $1`,
        [booking.id],
      );
      if (existing) {
        throw httpError(
          409,
          'INCIDENT_EXISTS',
          `Buổi tập đã có hồ sơ phản ánh ${existing.case_code}`,
          { incidentId: existing.id, caseCode: existing.case_code },
        );
      }

      const now = new Date();
      const nowIso = now.toISOString();
      const incidentId = randomUUID();
      const entryId = randomUUID();
      const caseCode = await generateCaseCode(client, now);
      const issueTypes = normalizeIssueList(body.primaryIssueType, body.issueTypes);
      const initialCreditStatus = deriveInitialCreditStatus(booking);
      const initialDelta = deriveInitialDeltaApplied(booking);
      const explanationDeadlineAt = new Date(now.getTime() + EXPLANATION_WINDOW_HOURS * HOUR_MS).toISOString();
      const adminSlaDeadlineAt = new Date(now.getTime() + ADMIN_SLA_HOURS * HOUR_MS).toISOString();

      await client.query(
        `INSERT INTO session_incidents (
           id, case_code, booking_id, entitlement_id, member_id, coach_id,
           opened_by_user_id, opened_by_role, session_snapshot,
           primary_issue_type, issue_types, session_outcome, desired_outcomes,
           incident_status, credit_status, initial_booking_status, initial_credit_status,
           entitlement_delta_applied, blocks_coach_confirm, conduct_monitoring_flag,
           explanation_deadline_at, expected_explanation_by_role,
           admin_review_entered_at, admin_sla_deadline_at
         ) VALUES (
           $1, $2, $3, $4, $5, $6,
           $7, 'ADMIN', $8::jsonb,
           $9, $10, $11, ARRAY['EXPLANATION']::text[],
           'AWAITING_EXPLANATION', $12, $13, $14,
           $15, true, $16,
           $17::timestamptz, $18,
           $19::timestamptz, $20::timestamptz
         )`,
        [
          incidentId,
          caseCode,
          booking.id,
          booking.entitlement_id,
          booking.member_id,
          booking.coach_id,
          admin.id,
          JSON.stringify(buildSessionSnapshot(booking)),
          body.primaryIssueType,
          issueTypes,
          body.sessionOutcome,
          initialCreditStatus,
          booking.status,
          initialCreditStatus,
          initialDelta,
          hasConductIssue(issueTypes),
          explanationDeadlineAt,
          body.requestExplanationFrom,
          nowIso,
          adminSlaDeadlineAt,
        ],
      );

      await client.query(
        `INSERT INTO session_incident_entries (
           id, incident_id, entry_type, author_user_id, author_role, source_channel,
           recorded_by_admin_id, issue_types, session_outcome, content
         ) VALUES ($1, $2, 'ADMIN_NOTE', $3, 'ADMIN', 'ADMIN_PORTAL', $3, $4, $5, $6)`,
        [entryId, incidentId, admin.id, issueTypes, body.sessionOutcome, body.reason],
      );

      await recordIncidentAudit(client, {
        incidentId,
        actorUserId: admin.id,
        actorRole: 'ADMIN',
        action: 'ADMIN_OPENED_INCIDENT',
        summary: `Admin mở hồ sơ ${caseCode}: ${body.reason}`,
        afterState: { incidentStatus: 'AWAITING_EXPLANATION', creditStatus: initialCreditStatus, outOfWindowException: Boolean(body.outOfWindowException) },
      });

      const collector = createPostCommitNotificationCollector();
      const recipients = [];
      if (['MEMBER', 'BOTH'].includes(body.requestExplanationFrom)) {
        recipients.push({ userId: booking.member_id, role: 'MEMBER' });
      }
      if (['COACH', 'BOTH'].includes(body.requestExplanationFrom)) {
        recipients.push({ userId: booking.coach_id, role: 'COACH' });
      }
      const deadlineLabel = formatVnDateTime(explanationDeadlineAt);
      await emitIncidentNotifications(client, collector, {
        recipients,
        kind: 'SESSION_INCIDENT_EXPLANATION_NEEDED',
        incidentId,
        bookingId: booking.id,
        caseCode,
        title: `Admin yêu cầu giải trình (${caseCode})`,
        body: `Hồ sơ kiểm tra buổi tập đã được mở. Vui lòng phản hồi trước ${deadlineLabel}.`,
        metadata: { explanationDeadlineAt },
        dedupeKey: `admin_open_inc:${incidentId}`,
      });

      const detail = await loadIncidentDetail(client, incidentId, admin, now);
      return {
        status: 201,
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không mở được hồ sơ kiểm tra');
  });

  // A4. Admin resolve with transactional credit delta & reconciliation exception guards
  router.post('/admin/session-incidents/:id/resolve', async (request, response) => {
    if (!requireStrictAdmin(request, response)) return;
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = adminResolveSchema.safeParse(request.body);
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Quyết định xử lý không hợp lệ');
    }

    const admin = request.authUser;
    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (inc.incident_status === 'RESOLVED') {
        throw httpError(409, 'INCIDENT_ALREADY_RESOLVED', 'Hồ sơ đã được giải quyết — muốn điều chỉnh vui lòng mở lại hồ sơ');
      }

      const booking = await fetchSafeBookingRow(client, inc.booking_id, { forUpdate: true });
      const body = parsed.data;
      const now = new Date();
      const nowIso = now.toISOString();
      const outcome = computeAdminTargetOutcome(body.decisionCode, booking.status);

      let creditResult = {
        deltaApplied: 0,
        newDeltaTotal: Number(inc.entitlement_delta_applied ?? 0),
        remainingBefore: Number(booking.remaining_sessions),
        remainingAfter: Number(booking.remaining_sessions),
        exception: 'NONE',
      };
      if (outcome.targetDelta !== null) {
        creditResult = await applyIncidentCreditDelta(client, {
          incident: inc,
          targetDelta: outcome.targetDelta,
          actorId: admin.id,
          isReopen: Number(inc.reopen_count ?? 0) > 0,
          excludeBookingId: booking.id,
        });
      }

      const cancelReasonCode = body.sessionCancelReason ?? outcome.cancelReasonCode;
      const effectiveCreditAfter = outcome.creditStatusAfter ?? inc.credit_status;
      const hasException = creditResult.exception !== 'NONE';
      const reconciliationNote = creditResult.exception === 'UNRECOVERABLE_USED_CREDIT'
        ? 'Không thu hồi được lượt đã sử dụng'
        : (creditResult.exception === 'NEEDS_RECONCILIATION' ? 'Cần đối soát quyền lợi' : null);

      const finalBookingStatus = (outcome.bookingStatusAfter === 'COMPLETED' && outcome.targetDelta === -1 && hasException && booking.status !== 'COMPLETED')
        ? booking.status
        : outcome.bookingStatusAfter;

      if (finalBookingStatus !== booking.status || cancelReasonCode) {
        await client.query(
          `UPDATE coach_bookings
           SET status = $2,
               resolved_at = COALESCE(resolved_at, $3::timestamptz),
               resolved_by = COALESCE(resolved_by, $4),
               charged_at = CASE
                 WHEN $2 = 'COMPLETED' THEN COALESCE(charged_at, $3::timestamptz)
                 WHEN $5 = -1 AND $6 THEN COALESCE(charged_at, $3::timestamptz)
                 ELSE charged_at
               END,
               cancel_reason_code = COALESCE($7, cancel_reason_code),
               reason = $8
           WHERE id = $1`,
          [
            booking.id,
            finalBookingStatus,
            nowIso,
            admin.id,
            outcome.targetDelta,
            !hasException,
            cancelReasonCode,
            body.reason,
          ],
        );
      }

      // Supersede any still-pending proposals
      await client.query(
        `UPDATE session_incident_proposals
         SET status = 'SUPERSEDED'
         WHERE incident_id = $1 AND status IN ('PENDING', 'ACCEPTED_AWAITING_EXECUTION')`,
        [inc.id],
      );

      const resolutionId = randomUUID();
      const cycleNumber = Number(inc.reopen_count ?? 0) + 1;
      const purgeAt = new Date(now.getTime() + EVIDENCE_RETENTION_DAYS * DAY_MS).toISOString();

      await client.query(
        `INSERT INTO session_incident_resolutions (
           id, incident_id, cycle_number, settlement_type, decision_code,
           booking_status_before, booking_status_after,
           credit_status_before, credit_status_after,
           session_cancel_reason, entitlement_delta,
           remaining_sessions_before, remaining_sessions_after,
           violation_noted, violation_note, follow_up_action,
           reconciliation_exception, reason, decided_by_user_id, decided_by_role
         ) VALUES (
           $1, $2, $3, 'ADMIN_DECIDED', $4,
           $5, $6, $7, $8,
           $9, $10, $11, $12,
           $13, $14, $15,
           $16, $17, $18, 'ADMIN'
         )`,
        [
          resolutionId,
          inc.id,
          cycleNumber,
          body.decisionCode,
          booking.status,
          finalBookingStatus,
          inc.credit_status,
          effectiveCreditAfter,
          cancelReasonCode,
          creditResult.deltaApplied,
          creditResult.remainingBefore,
          creditResult.remainingAfter,
          Boolean(body.violationNoted),
          body.violationNote ?? null,
          body.followUpAction,
          creditResult.exception,
          body.reason,
          admin.id,
        ],
      );

      await client.query(
        `UPDATE session_incidents
         SET incident_status = 'RESOLVED',
             credit_status = $2,
             session_cancel_reason = $3,
             settlement_type = 'ADMIN_DECIDED',
             entitlement_delta_applied = $4,
             conduct_monitoring_flag = conduct_monitoring_flag OR $5,
             reconciliation_flag = reconciliation_flag OR $6,
             reconciliation_note = COALESCE($7, reconciliation_note),
             current_resolution_id = $8,
             resolved_at = $9::timestamptz,
             evidence_purge_at = $10::timestamptz,
             blocks_coach_confirm = false
         WHERE id = $1`,
        [
          inc.id,
          effectiveCreditAfter,
          cancelReasonCode,
          creditResult.newDeltaTotal,
          body.followUpAction === 'CONDUCT_MONITORING',
          hasException,
          reconciliationNote,
          resolutionId,
          nowIso,
          purgeAt,
        ],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: admin.id,
        actorRole: 'ADMIN',
        action: 'ADMIN_RESOLVED',
        summary: `Admin chốt hồ sơ ${inc.case_code} (${viLabel(DECISION_CODE_VI, body.decisionCode)}): ${body.reason}`,
        beforeState: {
          bookingStatus: booking.status,
          creditStatus: inc.credit_status,
          remainingSessions: creditResult.remainingBefore,
        },
        afterState: {
          bookingStatus: finalBookingStatus,
          creditStatus: effectiveCreditAfter,
          remainingSessions: creditResult.remainingAfter,
          entitlementDelta: creditResult.deltaApplied,
          reconciliationException: creditResult.exception,
        },
      });

      const collector = createPostCommitNotificationCollector();
      await emitIncidentNotifications(client, collector, {
        recipients: [
          { userId: inc.member_id, role: 'MEMBER' },
          { userId: inc.coach_id, role: 'COACH' },
        ],
        kind: 'SESSION_INCIDENT_RESOLVED',
        incidentId: inc.id,
        bookingId: inc.booking_id,
        caseCode: inc.case_code,
        title: `Đã có kết luận phản ánh ${inc.case_code}`,
        body: `Admin đã hoàn tất xem xét hồ sơ ${inc.case_code}. Vui lòng mở chi tiết để xem kết luận và quyền lợi.`,
        dedupeKey: `incident_admin_resolve:${resolutionId}`,
      });

      const detail = await loadIncidentDetail(client, inc.id, admin, now);
      return {
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không lưu được quyết định xử lý');
  });

  // A5. Admin reopen (§10.7: preserves previous resolution, resets 24h/48h timers, halts 180d purge, does NOT auto-reverse credit!)
  router.post('/admin/session-incidents/:id/reopen', async (request, response) => {
    if (!requireStrictAdmin(request, response)) return;
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = adminReopenSchema.safeParse(request.body);
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Lý do mở lại không hợp lệ');
    }

    const admin = request.authUser;
    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');
      if (inc.incident_status !== 'RESOLVED') {
        throw httpError(409, 'INCIDENT_NOT_RESOLVED', 'Chỉ mở lại được hồ sơ đã giải quyết');
      }

      const now = new Date();
      const nowIso = now.toISOString();
      const body = parsed.data;

      // Preserve previous resolution metadata
      if (inc.current_resolution_id) {
        await client.query(
          `UPDATE session_incident_resolutions
           SET superseded_by_reopen_at = $2::timestamptz,
               reopen_reason = $3,
               reopened_by_admin_id = $4
           WHERE id = $1`,
          [inc.current_resolution_id, nowIso, body.reason, admin.id],
        );
      }

      // Check whether a credit hold can be safely placed WITHOUT double-holding or causing negative balance
      let creditStatusAfter = inc.credit_status;
      let reconciliationFlag = Boolean(inc.reconciliation_flag);
      let reconciliationNote = inc.reconciliation_note;

      if (body.placeHoldIfAvailable && inc.credit_status === 'REFUNDED' && Number(inc.entitlement_delta_applied) === 0) {
        const { rows: [ent] } = await client.query(
          `SELECT remaining_sessions, status FROM coach_entitlements WHERE id = $1 FOR UPDATE`,
          [inc.entitlement_id],
        );
        const { rows: [bookedCountRow] } = await client.query(
          `SELECT count(*)::int AS count FROM coach_bookings WHERE entitlement_id = $1 AND status = 'BOOKED'`,
          [inc.entitlement_id],
        );
        const freeCredits = ent ? Number(ent.remaining_sessions) - Number(bookedCountRow?.count ?? 0) : 0;
        if (ent && ent.status === 'ACTIVE' && freeCredits >= 1) {
          creditStatusAfter = 'HELD';
        } else {
          // §10.7: Credit already used for another booking or package ended -> flag NEEDS_RECONCILIATION!
          reconciliationFlag = true;
          reconciliationNote = 'Cần đối soát quyền lợi — lượt đã trả trước đó không còn khả dụng để giữ chờ';
        }
      }

      const explanationDeadlineAt = new Date(now.getTime() + EXPLANATION_WINDOW_HOURS * HOUR_MS).toISOString();
      const adminSlaDeadlineAt = new Date(now.getTime() + ADMIN_SLA_HOURS * HOUR_MS).toISOString();

      await client.query(
        `UPDATE session_incidents
         SET incident_status = 'ADMIN_REVIEW',
             credit_status = $2,
             reopen_count = reopen_count + 1,
             current_resolution_id = NULL,
             resolved_at = NULL,
             evidence_purge_at = NULL,
             reconsideration_requested_at = NULL,
             explanation_deadline_at = $3::timestamptz,
             expected_explanation_by_role = $4,
             admin_review_entered_at = $5::timestamptz,
             admin_sla_deadline_at = $6::timestamptz,
             reconciliation_flag = $7,
             reconciliation_note = $8,
             blocks_coach_confirm = true
         WHERE id = $1`,
        [
          inc.id,
          creditStatusAfter,
          explanationDeadlineAt,
          body.requestExplanationFrom,
          nowIso,
          adminSlaDeadlineAt,
          reconciliationFlag,
          reconciliationNote,
        ],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: admin.id,
        actorRole: 'ADMIN',
        action: 'ADMIN_REOPENED',
        summary: `Admin mở lại hồ sơ ${inc.case_code} (không tự đảo lượt): ${body.reason}`,
        beforeState: { incidentStatus: 'RESOLVED', creditStatus: inc.credit_status },
        afterState: {
          incidentStatus: 'ADMIN_REVIEW',
          creditStatus: creditStatusAfter,
          evidencePurgeHalted: true,
          reconciliationFlag,
        },
      });

      const collector = createPostCommitNotificationCollector();
      const deadlineLabel = formatVnDateTime(explanationDeadlineAt);
      await emitIncidentNotifications(client, collector, {
        recipients: [
          { userId: inc.member_id, role: 'MEMBER' },
          { userId: inc.coach_id, role: 'COACH' },
        ],
        kind: 'SESSION_INCIDENT_REOPENED',
        incidentId: inc.id,
        bookingId: inc.booking_id,
        caseCode: inc.case_code,
        title: `Hồ sơ ${inc.case_code} đã được mở lại`,
        body: `Admin đã mở lại hồ sơ để xem xét thêm. Thời hạn giải trình bổ sung: ${deadlineLabel}.`,
        metadata: { explanationDeadlineAt },
        dedupeKey: `incident_reopen:${inc.id}:r${Number(inc.reopen_count ?? 0) + 1}`,
      });

      const detail = await loadIncidentDetail(client, inc.id, admin, now);
      return {
        data: detail,
        afterCommit: () => collector.flush({ database, realtime, fcm }),
      };
    }, 'Không mở lại được hồ sơ');
  });

  // A6. Record offline statement for locked accounts or external support channels (§10.6)
  router.post('/admin/session-incidents/:id/offline-statements', async (request, response) => {
    if (!requireStrictAdmin(request, response)) return;
    const incidentId = uuid.safeParse(request.params.id);
    const parsed = adminOfflineStatementSchema.safeParse(request.body);
    if (!incidentId.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues?.[0]?.message || 'Nội dung ghi nhận không hợp lệ');
    }

    const admin = request.authUser;
    return withTx(database, response, async (client) => {
      const { rows: [inc] } = await client.query(
        `SELECT * FROM session_incidents WHERE id = $1 FOR UPDATE`,
        [incidentId.data],
      );
      if (!inc) throw httpError(404, 'NOT_FOUND', 'Không tìm thấy hồ sơ phản ánh');

      const body = parsed.data;
      const entryId = randomUUID();
      await client.query(
        `INSERT INTO session_incident_entries (
           id, incident_id, entry_type, author_user_id, author_role, source_channel,
           recorded_by_admin_id, subject_party_role, occurred_at_note, content
         ) VALUES ($1, $2, 'OFFLINE_STATEMENT', NULL, 'ADMIN', $3, $4, $5, $6, $7)`,
        [
          entryId,
          inc.id,
          body.sourceChannel,
          admin.id,
          body.subjectPartyRole,
          body.receivedAtNote ?? null,
          body.content,
        ],
      );

      await recordIncidentAudit(client, {
        incidentId: inc.id,
        actorUserId: admin.id,
        actorRole: 'ADMIN',
        action: 'OFFLINE_STATEMENT_RECORDED',
        summary: `Admin ghi nhận giải trình ngoại tuyến của ${body.subjectPartyRole === 'COACH' ? 'Coach' : 'Hội viên'} qua kênh ${viLabel(SOURCE_CHANNEL_VI, body.sourceChannel)}.`,
        metadata: { sourceChannel: body.sourceChannel, subjectPartyRole: body.subjectPartyRole },
      });

      const detail = await loadIncidentDetail(client, inc.id, admin);
      return { status: 201, data: detail };
    }, 'Không lưu được giải trình ngoại tuyến');
  });

  // A7. Overdue unconfirmed bookings review queue (>24h)
  router.get('/admin/coach-bookings/review-queue', async (request, response) => {
    if (!requireStrictAdmin(request, response)) return;

    try {
      const { rows } = await database.query(
        `SELECT b.id, b.entitlement_id, b.member_id, b.coach_id,
                b.starts_at, b.ends_at, b.booking_date::text AS booking_date,
                b.status, b.review_escalated_at, b.reminder_30m_sent_at, b.reminder_12h_sent_at,
                m.full_name AS member_name, c.full_name AS coach_name,
                COALESCE(e.plan_name, h.plan_name) AS plan_name,
                e.remaining_sessions, e.total_sessions,
                si.id AS incident_id, si.case_code AS incident_case_code, si.incident_status
         FROM coach_bookings b
         JOIN users m ON m.id = b.member_id
         JOIN users c ON c.id = b.coach_id
         JOIN coach_entitlements e ON e.id = b.entitlement_id
         LEFT JOIN coach_payment_holds h ON h.id = e.hold_id
         LEFT JOIN session_incidents si ON si.booking_id = b.id
         WHERE b.status = 'BOOKED'
           AND (b.review_escalated_at IS NOT NULL OR statement_timestamp() >= b.ends_at + interval '24 hours')
         ORDER BY b.ends_at ASC
         LIMIT 200`,
      );
      const nowMs = Date.now();
      return response.json({
        data: rows.map((r) => ({
          id: r.id,
          entitlementId: r.entitlement_id,
          memberId: r.member_id,
          memberName: r.member_name,
          coachId: r.coach_id,
          coachName: r.coach_name,
          startsAt: r.starts_at,
          endsAt: r.ends_at,
          bookingDate: r.booking_date,
          bookingStatus: 'AWAITING_CONFIRMATION',
          creditStatus: r.incident_id ? 'HELD' : 'HELD',
          reviewEscalatedAt: r.review_escalated_at,
          overdueHours: Math.max(0, Math.floor((nowMs - new Date(r.ends_at).getTime()) / HOUR_MS)),
          reminder30mSentAt: r.reminder_30m_sent_at,
          reminder12hSentAt: r.reminder_12h_sent_at,
          planName: r.plan_name ?? 'Gói Coach 1:1',
          remainingSessions: Number(r.remaining_sessions),
          totalSessions: Number(r.total_sessions),
          incidentId: r.incident_id ?? null,
          incidentCaseCode: r.incident_case_code ?? null,
          incidentStatus: r.incident_status ?? null,
        })),
      });
    } catch (cause) {
      return handleError(response, cause, 'Không tải được danh sách buổi tập cần kiểm tra');
    }
  });

  return router;
}
