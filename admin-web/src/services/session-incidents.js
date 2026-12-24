import { api, buildQuery } from './api.js';

/* ---------- Pure Vietnamese label maps aligned to locked backend enums (#34) ---------- */

export const SESSION_STATUS_LABELS = Object.freeze({
  BOOKED: 'Đã đặt',
  AWAITING_CONFIRMATION: 'Chờ xác nhận kết quả',
  PENDING_CONFIRMATION: 'Chờ xác nhận kết quả',
  OVERDUE_ADMIN_REVIEW: 'Chờ Admin kiểm tra',
  COMPLETED: 'Hoàn thành',
  CANCELLED: 'Đã hủy',
  CANCELED: 'Đã hủy',
  NO_SHOW: 'Vắng mặt',
  ADMIN_REVIEW: 'Chờ Admin kiểm tra',
});

export const CANCEL_REASON_LABELS = Object.freeze({
  MEMBER_NO_SHOW: 'Hội viên vắng mặt',
  COACH_NO_SHOW: 'Coach vắng mặt',
  COACH_FAULT: 'Lỗi lịch Coach',
  COACH_CANCELLED: 'Coach hủy buổi',
  MEMBER_CANCELLED: 'Hội viên hủy buổi',
  MUTUAL_AGREEMENT: 'Hai bên tự thỏa thuận',
  INCIDENT_RESOLUTION: 'Theo kết luận xử lý',
  ADMIN_RESOLVED: 'Theo kết luận xử lý',
  LOCKED_ACCOUNT: 'Tài khoản bị khóa',
});

export const INCIDENT_STATUS_LABELS = Object.freeze({
  SUBMITTED: 'Đã gửi',
  AWAITING_EXPLANATION: 'Chờ giải trình',
  ADMIN_REVIEW: 'Admin xem xét',
  RESOLVED: 'Đã giải quyết',
});

export const CREDIT_STATUS_LABELS = Object.freeze({
  UNCHARGED: 'Chưa trừ',
  HELD: 'Giữ chờ xử lý',
  CHARGED: 'Đã trừ',
  REFUNDED: 'Đã trả',
});

export const SETTLEMENT_TYPE_LABELS = Object.freeze({
  SELF_AGREED: 'Hai bên tự thỏa thuận',
  ADMIN_DECIDED: 'Admin kết luận',
});

export const ISSUE_TYPE_LABELS = Object.freeze({
  LATE: 'Đến trễ',
  NO_SHOW: 'Không có mặt',
  STOPPED_EARLY: 'Dừng giữa buổi',
  DISTRACTED: 'Thiếu tập trung / làm việc riêng',
  INAPPROPRIATE_BEHAVIOR: 'Thái độ hoặc hành vi không phù hợp',
  OTHER: 'Khác',
  OVERDUE_REVIEW: 'Quá hạn 24 giờ chưa xác nhận',
});

export const ISSUE_TYPE_OPTIONS = Object.freeze(
  Object.entries(ISSUE_TYPE_LABELS).map(([value, label]) => ({ value, label })),
);

export const CREDIT_ACTION_LABELS = Object.freeze({
  REFUND_CREDIT: 'Trả lại 1 lượt đã trừ',
  RELEASE_HOLD_CANCEL: 'Giải phóng lượt giữ & hủy buổi',
  MEMBER_NO_SHOW_CHARGE: 'Tính 1 lượt do Hội viên vắng mặt',
  CONFIRM_COMPLETED: 'Xác nhận hoàn thành (trừ 1 lượt)',
  CHARGE_HELD: 'Tính 1 lượt đang giữ theo kết luận',
  KEEP_CHARGED: 'Giữ lượt đã tính',
  ALLOW_REBOOK: 'Cho phép đặt lại buổi đầy đủ',
  PARTIAL_CHARGE: 'Tính lượt theo mức điều chỉnh',
  PARTIAL_REFUND: 'Hoàn lượt theo mức điều chỉnh',
  NO_CREDIT_CHANGE: 'Không thay đổi lượt',
});

export const CREDIT_ACTION_OPTIONS = Object.freeze([
  { value: 'REFUND_CREDIT', label: CREDIT_ACTION_LABELS.REFUND_CREDIT },
  { value: 'RELEASE_HOLD_CANCEL', label: CREDIT_ACTION_LABELS.RELEASE_HOLD_CANCEL },
  { value: 'MEMBER_NO_SHOW_CHARGE', label: CREDIT_ACTION_LABELS.MEMBER_NO_SHOW_CHARGE },
  { value: 'CONFIRM_COMPLETED', label: CREDIT_ACTION_LABELS.CONFIRM_COMPLETED },
  { value: 'CHARGE_HELD', label: CREDIT_ACTION_LABELS.CHARGE_HELD },
  { value: 'KEEP_CHARGED', label: CREDIT_ACTION_LABELS.KEEP_CHARGED },
  { value: 'ALLOW_REBOOK', label: CREDIT_ACTION_LABELS.ALLOW_REBOOK },
  { value: 'NO_CREDIT_CHANGE', label: CREDIT_ACTION_LABELS.NO_CREDIT_CHANGE },
]);

export const RECONCILIATION_FLAG_LABELS = Object.freeze({
  NONE: 'Không phát sinh ngoại lệ',
  NEEDS_RECONCILIATION: 'Cần đối soát quyền lợi',
  UNRECOVERABLE_USED_CREDIT: 'Không thu hồi được lượt đã sử dụng',
});

export const FOLLOW_UP_ACTION_OPTIONS = Object.freeze([
  { value: 'NONE', label: 'Không kèm biện pháp bổ sung' },
  { value: 'CONDUCT_MONITORING', label: 'Theo dõi tác phong Coach' },
  { value: 'ALLOW_REBOOK', label: 'Hỗ trợ đặt lại buổi tập' },
  { value: 'TRANSFER_COACH', label: 'Chuyển quy trình đổi Coach' },
  { value: 'END_RELATIONSHIP', label: 'Chuyển quy trình kết thúc sớm' },
]);

export const FOLLOW_UP_ACTION_LABELS = Object.freeze(
  Object.fromEntries(FOLLOW_UP_ACTION_OPTIONS.map((o) => [o.value, o.label])),
);

export const PROPOSAL_TYPE_LABELS = Object.freeze({
  REFUND_AND_CANCEL: 'Trả lượt và đặt lại buổi đầy đủ',
  SAME_DAY_MAKEUP: 'Bù thời gian ngay trong ngày',
  CONFIRM_COMPLETED: 'Xác nhận buổi tập hoàn thành bình thường',
  CHARGE_MEMBER_NO_SHOW: 'Tính 1 lượt do Hội viên vắng mặt',
});

export const PROPOSAL_STATUS_LABELS = Object.freeze({
  PENDING: 'Chờ xác nhận',
  ACCEPTED_AWAITING_EXECUTION: 'Đã đồng ý — Chờ xác nhận đã bù',
  CONFIRMED_EXECUTED: 'Đã xác nhận hoàn thành bù',
  ACCEPTED_SETTLED: 'Đã đồng ý — Đã chốt',
  DECLINED: 'Không đồng ý',
  SUPERSEDED: 'Đã thay bằng phiên bản mới',
});

export const ENTRY_TYPE_LABELS = Object.freeze({
  ORIGINAL_REPORT: 'Bản gốc',
  INITIAL_REPORT: 'Bản gốc',
  EXPLANATION: 'Giải trình',
  SUPPLEMENT: 'Bổ sung thông tin',
  OFFLINE_STATEMENT: 'Giải trình ngoại tuyến',
  RECONSIDERATION: 'Yêu cầu xem xét lại',
  ADMIN_OPENED: 'Admin mở hồ sơ',
  ADMIN_NOTE: 'Ghi nhận của Admin',
});

export const ROLE_LABELS = Object.freeze({
  MEMBER: 'Hội viên',
  COACH: 'Coach',
  ADMIN: 'Quản trị viên',
});

export const SOURCE_CHANNEL_OPTIONS = Object.freeze([
  { value: 'HOTLINE', label: 'Đường dây nóng / Điện thoại' },
  { value: 'IN_PERSON', label: 'Trực tiếp tại quầy' },
  { value: 'EMAIL', label: 'Thư điện tử' },
  { value: 'ZALO', label: 'Zalo hỗ trợ' },
  { value: 'ADMIN_PORTAL', label: 'Cổng quản trị' },
]);

export const SOURCE_CHANNEL_LABELS = Object.freeze(
  Object.fromEntries(SOURCE_CHANNEL_OPTIONS.map((o) => [o.value, o.label])),
);

export const MONITORING_FLAG_LABELS = Object.freeze({
  CONDUCT_MONITORING: 'Theo dõi tác phong Coach',
  SELF_REFUND_MONITORING: 'Giám sát hoàn lượt tự thỏa thuận',
  RECONCILIATION: 'Cần đối soát quyền lợi',
});

export const SESSION_OUTCOME_LABELS = Object.freeze({
  CONTINUED: 'Tiếp tục tập',
  STOPPED: 'Đã dừng giữa buổi',
  NOT_HAPPENED: 'Không diễn ra',
  UNKNOWN: 'Chưa xác định',
});

export const DESIRED_OUTCOME_LABELS = Object.freeze({
  EXPLANATION: 'Được giải thích',
  RESCHEDULE_MAKEUP: 'Đặt lại / tập bù',
  REFUND_CREDIT: 'Xem xét trả lượt',
  CHANGE_COACH: 'Hỗ trợ đổi Coach',
});

export const SETTLEMENT_FILTER_OPTIONS = Object.freeze([
  { value: 'ALL', label: 'Tất cả nguồn chốt' },
  { value: 'ADMIN_DECIDED', label: 'Admin kết luận' },
  { value: 'SELF_AGREED', label: 'Hai bên tự thỏa thuận' },
  { value: 'MONITORING', label: 'Có cảnh báo giám sát' },
]);

export const INCIDENT_STATUS_FILTER_OPTIONS = Object.freeze([
  { value: 'ALL', label: 'Tất cả trạng thái' },
  { value: 'SUBMITTED', label: 'Đã gửi' },
  { value: 'AWAITING_EXPLANATION', label: 'Chờ giải trình' },
  { value: 'ADMIN_REVIEW', label: 'Admin xem xét' },
  { value: 'RESOLVED', label: 'Đã giải quyết' },
]);

/* ---------- Safe Label Resolvers (never leak raw English enum codes) ---------- */

export function sessionStatusLabel(code, { overdue24h = false } = {}) {
  const key = String(code || '').toUpperCase();
  if (overdue24h && (!key || key === 'BOOKED' || key === 'AWAITING_CONFIRMATION' || key === 'PENDING_CONFIRMATION')) {
    return SESSION_STATUS_LABELS.ADMIN_REVIEW;
  }
  return SESSION_STATUS_LABELS[key] || 'Đang cập nhật';
}

export function cancelReasonLabel(code) {
  if (!code) return '';
  const key = String(code).toUpperCase();
  return CANCEL_REASON_LABELS[key] || 'Đã hủy theo quy định';
}

export function incidentStatusLabel(code) {
  const key = String(code || '').toUpperCase();
  return INCIDENT_STATUS_LABELS[key] || 'Không có';
}

export function creditStatusLabel(code) {
  const key = String(code || '').toUpperCase();
  return CREDIT_STATUS_LABELS[key] || 'Chưa trừ';
}

export function settlementTypeLabel(code) {
  if (!code) return '';
  const key = String(code).toUpperCase();
  return SETTLEMENT_TYPE_LABELS[key] || '';
}

export function issueTypeLabel(code) {
  const key = String(code || '').toUpperCase();
  return ISSUE_TYPE_LABELS[key] || 'Khác';
}

export function creditActionLabel(code) {
  const key = String(code || '').toUpperCase();
  return CREDIT_ACTION_LABELS[key] || 'Không thay đổi lượt';
}

export function reconciliationFlagLabel(code) {
  if (!code || code === 'NONE') return '';
  const key = String(code).toUpperCase();
  return RECONCILIATION_FLAG_LABELS[key] || '';
}

export function followUpActionLabel(code) {
  const key = String(code || '').toUpperCase();
  return FOLLOW_UP_ACTION_LABELS[key] || 'Không kèm biện pháp bổ sung';
}

export function proposalTypeLabel(code) {
  const key = String(code || '').toUpperCase();
  return PROPOSAL_TYPE_LABELS[key] || 'Phương án xử lý';
}

export function proposalStatusLabel(code) {
  const key = String(code || '').toUpperCase();
  return PROPOSAL_STATUS_LABELS[key] || 'Chờ xác nhận';
}

export function entryTypeLabel(code) {
  const key = String(code || '').toUpperCase();
  return ENTRY_TYPE_LABELS[key] || 'Ghi nhận';
}

export function roleLabel(code) {
  const key = String(code || '').toUpperCase();
  return ROLE_LABELS[key] || 'Người tham gia';
}

export function sourceChannelLabel(code) {
  const key = String(code || '').toUpperCase();
  return SOURCE_CHANNEL_LABELS[key] || 'Đường dây nóng / Điện thoại';
}

export function sessionOutcomeLabel(code) {
  if (!code) return '';
  const key = String(code).toUpperCase();
  return SESSION_OUTCOME_LABELS[key] || 'Chưa xác định';
}

export function desiredOutcomeLabel(code) {
  if (!code) return '';
  const key = String(code).toUpperCase();
  return DESIRED_OUTCOME_LABELS[key] || 'Khác';
}

export function isOfflineEntry(entry = {}) {
  const typeKey = String(entry.entryType || entry.entry_type || '').toUpperCase();
  const channel = String(entry.sourceChannel || entry.source_channel || 'APP').toUpperCase();
  if (typeKey === 'OFFLINE_STATEMENT') return true;
  if (channel && channel !== 'APP') return true;
  return false;
}

export function getMonitoringFlags(inc = {}) {
  const flags = [];
  if (inc.conductMonitoringFlag || inc.conduct_monitoring_flag) {
    flags.push(MONITORING_FLAG_LABELS.CONDUCT_MONITORING);
  }
  if (inc.selfRefundMonitoringFlag || inc.self_refund_monitoring_flag) {
    flags.push(MONITORING_FLAG_LABELS.SELF_REFUND_MONITORING);
  }
  if (inc.reconciliationFlag === true || inc.reconciliation_flag === true) {
    flags.push(MONITORING_FLAG_LABELS.RECONCILIATION);
  }
  if (Array.isArray(inc.monitoringFlags)) {
    for (const raw of inc.monitoringFlags) {
      const mapped = MONITORING_FLAG_LABELS[String(raw).toUpperCase()];
      if (mapped && !flags.includes(mapped)) flags.push(mapped);
    }
  }
  return flags;
}

/* ---------- Pill Tone Classes ---------- */

export function sessionBadgeClass(code, { overdue24h = false } = {}) {
  const key = String(code || '').toUpperCase();
  if (overdue24h && (!key || key === 'BOOKED' || key === 'AWAITING_CONFIRMATION' || key === 'PENDING_CONFIRMATION')) {
    return 'meta-badge-danger';
  }
  if (key === 'COMPLETED') return 'meta-badge-success';
  if (key === 'AWAITING_CONFIRMATION' || key === 'PENDING_CONFIRMATION' || key === 'OVERDUE_ADMIN_REVIEW' || key === 'ADMIN_REVIEW') {
    return 'meta-badge-warning';
  }
  if (key === 'CANCELLED' || key === 'CANCELED' || key === 'NO_SHOW') return 'meta-badge-danger';
  return 'meta-badge-info';
}

export function incidentBadgeClass(code) {
  const key = String(code || '').toUpperCase();
  if (key === 'RESOLVED') return 'meta-badge-success';
  if (key === 'ADMIN_REVIEW') return 'meta-badge-danger';
  if (key === 'AWAITING_EXPLANATION') return 'meta-badge-warning';
  if (key === 'SUBMITTED') return 'meta-badge-info';
  return 'meta-badge-neutral';
}

export function creditBadgeClass(code) {
  const key = String(code || '').toUpperCase();
  if (key === 'REFUNDED') return 'meta-badge-success';
  if (key === 'HELD') return 'meta-badge-warning';
  if (key === 'CHARGED') return 'meta-badge-coral';
  return 'meta-badge-info';
}

/* ---------- Filter Query Builder (matches backend GET /admin/session-incidents #34) ---------- */

export function buildSessionIncidentQuery(filters = {}) {
  const params = {};
  const q = String(filters.q ?? filters.search ?? '').trim();
  if (q) params.q = q;

  if (filters.settlementType === 'MONITORING' || filters.monitoringOnly === true || filters.monitoringOnly === 'true') {
    params.monitoringOnly = 'true';
  } else if (filters.settlementType && ['SELF_AGREED', 'ADMIN_DECIDED'].includes(filters.settlementType)) {
    params.settlementType = filters.settlementType;
  }

  if (filters.status && filters.status !== 'ALL') {
    params.status = filters.status;
  }
  if (filters.issueType && filters.issueType !== 'ALL') {
    params.issueType = filters.issueType;
  }
  if (filters.from || filters.dateFrom) params.from = filters.from || filters.dateFrom;
  if (filters.to || filters.dateTo) params.to = filters.to || filters.dateTo;
  if (filters.overdueSlaOnly === true || filters.slaOverdue === true || filters.slaOverdue === '1' || filters.slaOverdue === 'true') {
    params.overdueSlaOnly = 'true';
  }
  return buildQuery(params);
}

/* ---------- Credit Impact Projection Math (matches backend decisionCode & §9 / §10.7) ---------- */

export function computeNextCreditStatus(currentCreditStatus, decisionCode) {
  const cur = String(currentCreditStatus || 'UNCHARGED').toUpperCase();
  const act = String(decisionCode || 'NO_CREDIT_CHANGE').toUpperCase();
  if (act === 'REFUND_CREDIT' || act === 'RELEASE_HOLD_CANCEL' || act === 'ALLOW_REBOOK' || act === 'PARTIAL_REFUND') {
    return 'REFUNDED';
  }
  if (act === 'MEMBER_NO_SHOW_CHARGE' || act === 'CONFIRM_COMPLETED' || act === 'CHARGE_HELD' || act === 'PARTIAL_CHARGE') {
    return 'CHARGED';
  }
  if (act === 'KEEP_CHARGED') return cur === 'CHARGED' ? 'CHARGED' : cur;
  return cur;
}

export function computeAvailableDelta(oldCreditStatus, nextCreditStatus) {
  const prev = String(oldCreditStatus || 'UNCHARGED').toUpperCase();
  const next = String(nextCreditStatus || prev).toUpperCase();
  if (prev === next) {
    return { availableDelta: 0, usedDelta: 0 };
  }
  if (next === 'CHARGED' && prev !== 'CHARGED') {
    return { availableDelta: -1, usedDelta: 1 };
  }
  if (next === 'REFUNDED' && prev === 'CHARGED') {
    // Only refunding an already-CHARGED credit restores 1 available & decrements used.
    // Releasing HELD / UNCHARGED credit does NOT over-credit available.
    return { availableDelta: 1, usedDelta: -1 };
  }
  return { availableDelta: 0, usedDelta: 0 };
}

export function projectResolutionImpact({
  bookingStatus = 'AWAITING_CONFIRMATION',
  sessionCancelReason = null,
  incidentStatus = 'ADMIN_REVIEW',
  creditStatus = 'UNCHARGED',
  currentAvailable = null,
  decisionCode = 'RELEASE_HOLD_CANCEL',
} = {}) {
  const curSession = String(bookingStatus || 'AWAITING_CONFIRMATION').toUpperCase();
  const curIncident = String(incidentStatus || 'ADMIN_REVIEW').toUpperCase();
  const curCredit = String(creditStatus || 'UNCHARGED').toUpperCase();
  const action = String(decisionCode || 'NO_CREDIT_CHANGE').toUpperCase();

  let nextSessionStatus = curSession;
  let nextCancelReason = sessionCancelReason || null;

  if (action === 'MEMBER_NO_SHOW_CHARGE') {
    nextSessionStatus = 'CANCELLED';
    nextCancelReason = 'MEMBER_NO_SHOW';
  } else if (action === 'CONFIRM_COMPLETED') {
    nextSessionStatus = 'COMPLETED';
    nextCancelReason = null;
  } else if ((action === 'RELEASE_HOLD_CANCEL' || action === 'ALLOW_REBOOK') && curSession !== 'COMPLETED') {
    nextSessionStatus = 'CANCELLED';
    nextCancelReason = nextCancelReason || 'INCIDENT_RESOLUTION';
  } else if (action === 'REFUND_CREDIT' && curSession !== 'COMPLETED') {
    nextSessionStatus = 'CANCELLED';
    nextCancelReason = nextCancelReason || 'INCIDENT_RESOLUTION';
  }

  const nextCreditStatus = computeNextCreditStatus(curCredit, action);
  const { availableDelta, usedDelta } = computeAvailableDelta(curCredit, nextCreditStatus);
  const hasBalance = currentAvailable !== null && currentAvailable !== undefined && Number.isFinite(Number(currentAvailable));
  const nextAvailable = hasBalance ? Math.max(0, Number(currentAvailable) + availableDelta) : null;

  return {
    beforeSessionLabel: sessionStatusLabel(curSession),
    afterSessionLabel: sessionStatusLabel(nextSessionStatus),
    afterCancelReasonLabel: cancelReasonLabel(nextCancelReason),
    nextSessionStatus,
    nextCancelReason,
    beforeIncidentLabel: incidentStatusLabel(curIncident),
    afterIncidentLabel: incidentStatusLabel('RESOLVED'),
    beforeCreditLabel: creditStatusLabel(curCredit),
    afterCreditLabel: creditStatusLabel(nextCreditStatus),
    nextCreditStatus,
    currentAvailable: hasBalance ? Number(currentAvailable) : null,
    nextAvailable,
    availableDelta,
    usedDelta,
  };
}

/* ---------- API Client ---------- */

export function listAdminSessionIncidents(filters = {}) {
  const qs = buildSessionIncidentQuery(filters);
  return api(`/admin/session-incidents${qs}`);
}

export function getAdminSessionIncidentDetail(id) {
  return api(`/admin/session-incidents/${encodeURIComponent(id)}`);
}

export function createAdminSessionIncident(payload) {
  return api('/admin/session-incidents', 'POST', payload);
}

export function resolveAdminSessionIncident(id, payload) {
  return api(`/admin/session-incidents/${encodeURIComponent(id)}/resolve`, 'POST', payload);
}

export function reopenAdminSessionIncident(id, payload) {
  return api(`/admin/session-incidents/${encodeURIComponent(id)}/reopen`, 'POST', payload);
}

export function addAdminOfflineStatement(id, payload) {
  return api(`/admin/session-incidents/${encodeURIComponent(id)}/offline-statements`, 'POST', payload);
}

export function getEvidenceAccessUrl(incidentId, evidenceId) {
  return api(`/session-incidents/${encodeURIComponent(incidentId)}/evidence/${encodeURIComponent(evidenceId)}/access-url`);
}

export function listCoachBookingsReviewQueue({ page = 1, pageSize = 20, search = '' } = {}) {
  const qs = buildQuery({ page, pageSize, q: String(search || '').trim() });
  return api(`/admin/coach-bookings/review-queue${qs}`);
}
