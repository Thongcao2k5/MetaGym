import { getCurrentUser, resolveApiAssetUrl } from '../services/api.js';
import { isStrictAdmin } from '../services/permissions.js';
import {
  addAdminOfflineStatement,
  cancelReasonLabel,
  CREDIT_ACTION_OPTIONS,
  creditActionLabel,
  creditBadgeClass,
  creditStatusLabel,
  desiredOutcomeLabel,
  entryTypeLabel,
  FOLLOW_UP_ACTION_OPTIONS,
  followUpActionLabel,
  getAdminSessionIncidentDetail,
  getEvidenceAccessUrl,
  getMonitoringFlags,
  INCIDENT_STATUS_FILTER_OPTIONS,
  incidentBadgeClass,
  incidentStatusLabel,
  isOfflineEntry,
  ISSUE_TYPE_OPTIONS,
  issueTypeLabel,
  listAdminSessionIncidents,
  projectResolutionImpact,
  proposalStatusLabel,
  proposalTypeLabel,
  reconciliationFlagLabel,
  reopenAdminSessionIncident,
  resolveAdminSessionIncident,
  roleLabel,
  sessionBadgeClass,
  sessionOutcomeLabel,
  sessionStatusLabel,
  SETTLEMENT_FILTER_OPTIONS,
  settlementTypeLabel,
  SOURCE_CHANNEL_OPTIONS,
  sourceChannelLabel,
} from '../services/session-incidents.js';
import { debounce, esc, formatBytes, formatDateTimeVN, formatDateVN, initials, VN_TIMEZONE } from '../components/format.js';
import { icon } from '../components/icons.js';
import { openConfirmModal, openModal } from '../components/modal.js';
import { bindPagination, renderPagination } from '../components/pagination.js';
import {
  renderEmptyState,
  renderErrorState,
  renderFilterEmptyState,
  renderSkeletonPage,
  renderTableSkeleton,
} from '../components/states.js';
import { toast } from '../components/toast.js';
import { updateQuery } from '../state/router.js';

function statusPill(cls, text) {
  return `<span class="meta-badge ${cls} si-pill"><span class="badge-dot"></span>${esc(text)}</span>`;
}

function renderStatusTrioPills({
  sessionStatus,
  cancelReasonCode,
  incidentStatus,
  settlementType,
  creditStatus,
  monitoringFlags = [],
  overdue24h = false,
  compact = false,
}) {
  const sCls = sessionBadgeClass(sessionStatus, { overdue24h });
  const sLbl = sessionStatusLabel(sessionStatus, { overdue24h });
  const cLbl = cancelReasonLabel(cancelReasonCode);
  const iCls = incidentBadgeClass(incidentStatus);
  const iLbl = incidentStatusLabel(incidentStatus);
  const stLbl = settlementTypeLabel(settlementType);
  const crCls = creditBadgeClass(creditStatus);
  const crLbl = creditStatusLabel(creditStatus);

  const prefixSession = compact ? '' : 'Buổi: ';
  const prefixIncident = compact ? '' : 'Phản ánh: ';
  const prefixCredit = compact ? '' : 'Lượt: ';

  return `<div class="si-pill-group${compact ? ' is-compact' : ''}">
    ${statusPill(sCls, `${prefixSession}${sLbl}`)}
    ${cLbl ? statusPill('meta-badge-danger', cLbl) : ''}
    ${statusPill(iCls, `${prefixIncident}${iLbl}`)}
    ${stLbl === 'Hai bên tự thỏa thuận' ? statusPill('meta-badge-success', stLbl) : ''}
    ${statusPill(crCls, `${prefixCredit}${crLbl}`)}
    ${monitoringFlags.map((mf) => statusPill('meta-badge-warning', mf)).join('')}
  </div>`;
}

function normalizeIncidentItem(raw = {}) {
  const snap = raw.sessionSnapshot || raw.session_snapshot || {};
  const pkg = raw.packageSummary || raw.package || raw.entitlement || {};

  const issueTypesRaw = raw.issueTypes || raw.issue_types || (raw.primaryIssueType ? [raw.primaryIssueType] : []);
  const issueTypes = Array.isArray(issueTypesRaw) ? issueTypesRaw : (issueTypesRaw ? [issueTypesRaw] : []);
  const monitoringFlags = getMonitoringFlags(raw);

  const sessionStatus = raw.bookingStatus || raw.sessionStatus || raw.rawBookingStatus || snap.bookingStatus || 'AWAITING_CONFIRMATION';
  const cancelReasonCode = raw.sessionCancelReason || raw.session_cancel_reason || raw.cancelReasonCode || null;
  const incidentStatus = raw.incidentStatus || raw.incident_status || raw.status || 'SUBMITTED';
  const creditStatus = raw.creditStatus || raw.credit_status || 'UNCHARGED';
  const settlementType = raw.settlementType || raw.settlement_type || null;

  const explainDeadlineAt = raw.explanationDeadlineAt || raw.explanation_deadline_at || null;
  const slaDeadlineAt = raw.adminSlaDeadlineAt || raw.admin_sla_deadline_at || null;
  const slaOverdue = Boolean(
    raw.isOverdueSla
    ?? raw.slaOverdue
    ?? (incidentStatus !== 'RESOLVED' && slaDeadlineAt && Date.parse(slaDeadlineAt) < Date.now()),
  );

  return {
    id: raw.id,
    caseCode: raw.caseCode || raw.case_code || 'PA',
    bookingId: raw.bookingId || raw.booking_id || null,
    memberName: raw.memberName || raw.member_name || snap.memberName || 'Hội viên',
    memberLocked: Boolean(raw.memberLocked ?? snap.memberStatus === 'DISABLED'),
    coachName: raw.coachName || raw.coach_name || snap.coachName || 'Coach',
    coachLocked: Boolean(raw.coachLocked ?? snap.coachStatus === 'DISABLED'),
    startsAt: raw.sessionStartsAt || raw.session_starts_at || raw.bookingStartsAt || raw.startsAt || snap.startsAt || null,
    endsAt: raw.sessionEndsAt || raw.session_ends_at || raw.bookingEndsAt || raw.endsAt || snap.endsAt || null,
    sessionDate: raw.sessionDate || snap.bookingDate || snap.startsAt || null,
    timeLabel: raw.timeLabel || snap.timeLabel || '',
    sessionTitle: raw.planName || snap.planName || raw.sessionTitle || 'Buổi tập PT (90 phút)',
    sessionStatus,
    cancelReasonCode,
    incidentStatus,
    creditStatus,
    settlementType,
    issueTypes,
    monitoringFlags,
    reopenCount: Number(raw.reopenCount ?? raw.reopen_count ?? 0),
    reconciliationFlag: Boolean(raw.reconciliationFlag ?? raw.reconciliation_flag),
    reconciliationNote: raw.reconciliationNote || raw.reconciliation_note || null,
    explainDeadlineAt,
    slaDeadlineAt,
    slaOverdue,
    evidencePurgeAt: raw.evidencePurgeAt || raw.evidence_purge_at || null,
    evidencePurgedAt: raw.evidencePurgedAt || raw.evidence_purged_at || null,
    createdAt: raw.createdAt || raw.created_at || null,
    updatedAt: raw.updatedAt || raw.updated_at || null,
    availableCredits: pkg.availableCredits ?? pkg.remainingSessions ?? raw.availableCredits ?? raw.remainingSessions ?? null,
    packageName: pkg.planName || raw.planName || snap.planName || null,
    entries: Array.isArray(raw.entries) ? raw.entries : [],
    proposals: Array.isArray(raw.proposals) ? raw.proposals : [],
    evidence: Array.isArray(raw.evidence) ? raw.evidence : [],
    previousResolutions: Array.isArray(raw.previousResolutions) ? raw.previousResolutions : [],
    currentResolution: raw.currentResolution || raw.resolution || null,
    auditLogs: Array.isArray(raw.auditLogs) ? raw.auditLogs : [],
  };
}

function formatTimeVN(isoVal) {
  if (!isoVal) return '';
  const date = new Date(isoVal);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat('vi-VN', {
    timeZone: VN_TIMEZONE,
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).format(date);
}

function formatSessionWindow(inc) {
  if (inc.timeLabel && inc.startsAt) {
    return { dateText: formatDateVN(inc.startsAt), timeText: inc.timeLabel };
  }
  if (inc.startsAt && inc.endsAt) {
    const dateText = formatDateVN(inc.startsAt);
    const startTime = formatTimeVN(inc.startsAt);
    const endTime = formatTimeVN(inc.endsAt);
    return { dateText: dateText || '—', timeText: startTime && endTime ? `${startTime} – ${endTime}` : (startTime || '') };
  }
  if (inc.sessionDate) {
    return { dateText: formatDateVN(inc.sessionDate), timeText: inc.timeLabel || '' };
  }
  return { dateText: '—', timeText: '' };
}

function renderDeadlineCell(isoVal, emptyFallback = '—') {
  if (!isoVal) return `<span class="si-muted">${esc(emptyFallback)}</span>`;
  const dateText = formatDateVN(isoVal);
  const timeText = formatTimeVN(isoVal);
  if (dateText && timeText) {
    return `<span class="tabular si-nowrap">${esc(dateText)}</span><br><span class="tabular si-sub">${esc(timeText)}</span>`;
  }
  return `<span class="tabular">${esc(formatDateTimeVN(isoVal))}</span>`;
}

function renderAccessDenied(shell) {
  shell({
    section: 'session-incidents',
    title: 'Phản ánh buổi tập',
    subtitle: 'Giới hạn quyền truy cập Quản trị viên.',
    contentHtml: renderErrorState({
      title: 'Không có quyền truy cập (403)',
      message: 'Mục Phản ánh buổi tập chỉ dành riêng cho tài khoản Quản trị viên. Nhân sự các vị trí khác không có quyền xem hoặc xử lý hồ sơ tranh chấp.',
    }),
  });
}

/* ---------- Evidence Preview Modal (short-lived 15m signed URL) ---------- */

async function openEvidencePreviewModal(incidentId, ev) {
  const name = ev.originalFilename || ev.fileName || ev.originalName || 'Ảnh minh chứng';
  const ctrl = openModal({
    title: name,
    subtitle: `${roleLabel(ev.uploaderRole || ev.uploader_role)} · ${formatBytes(ev.fileSizeBytes ?? ev.file_size_bytes ?? 0)} · Liên kết bảo mật 15 phút`,
    maxWidth: '680px',
    bodyHtml: `<div class="meta-modal-body" id="si-ev-preview-body">
      <div class="skel" style="height:260px;width:100%;border-radius:12px"></div>
    </div>`,
    footerHtml: '<button type="button" class="btn btn-ghost" data-close-modal>Đóng</button>',
  });

  try {
    const res = await getEvidenceAccessUrl(incidentId, ev.id);
    const data = res?.data || res || {};
    const body = ctrl?.dialog?.querySelector('#si-ev-preview-body');
    if (!body) return;

    if (data.purged || data.status === 'PURGED' || !data.url) {
      body.innerHTML = renderEmptyState({
        iconName: 'clock',
        title: 'Bằng chứng đã hết thời hạn lưu',
        description: 'Ảnh minh chứng đã được tự động xóa theo chính sách lưu trữ 180 ngày sau khi hồ sơ đóng.',
      });
      return;
    }

    const expiresText = data.expiresAt ? `Hết hạn lúc ${formatDateTimeVN(data.expiresAt)}` : 'Liên kết tạm thời tối đa 15 phút';
    const resolvedUrl = resolveApiAssetUrl(data.url);
    body.innerHTML = `<div class="si-ev-modal-wrap">
      <img src="${esc(resolvedUrl)}" alt="${esc(name)}" class="si-ev-modal-img" />
      <p class="field-hint tabular" style="margin:8px 0 0">${esc(expiresText)} · Không lưu đường dẫn công khai.</p>
    </div>`;
  } catch (err) {
    const body = ctrl?.dialog?.querySelector('#si-ev-preview-body');
    if (body) {
      body.innerHTML = renderErrorState({
        title: 'Không mở được ảnh minh chứng',
        message: err?.message || 'Liên kết bảo mật không khả dụng.',
      });
    }
  }
}

/* ---------- Offline Statement Modal (§10.6 locked accounts) ---------- */

function openOfflineStatementModal(inc, onSaved) {
  openModal({
    title: `Nhập giải trình ngoại tuyến · ${inc.caseCode}`,
    subtitle: 'Dùng khi một bên bị khóa tài khoản hoặc không thể tự gửi trên ứng dụng.',
    maxWidth: '540px',
    bodyHtml: `<form id="si-offline-form" novalidate>
      <div class="meta-modal-body stack-12">
        <div class="field">
          <label class="field-label" for="si-off-role">Lời trình bày của bên</label>
          <select id="si-off-role" name="subjectPartyRole" class="form-select">
            <option value="MEMBER">Hội viên (${esc(inc.memberName)})</option>
            <option value="COACH">Coach (${esc(inc.coachName)})</option>
          </select>
        </div>
        <div class="field">
          <label class="field-label" for="si-off-channel">Kênh tiếp nhận</label>
          <select id="si-off-channel" name="sourceChannel" class="form-select">
            ${SOURCE_CHANNEL_OPTIONS.map((o) => `<option value="${esc(o.value)}">${esc(o.label)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <label class="field-label" for="si-off-content">
            <span>Nội dung giải trình (bắt buộc, tối thiểu 5 ký tự)</span>
            <span id="si-off-count" class="tabular">0/2000</span>
          </label>
          <textarea id="si-off-content" name="content" class="form-control" rows="4" maxlength="2000" required placeholder="VD: Ghi nhận qua đường dây nóng lúc 10:15 — Hội viên xác nhận có việc gia đình đột xuất và gửi kèm thông tin đối chiếu..."></textarea>
        </div>
        <div class="si-micro-strip is-info">
          ${icon('info', 15)}
          <span>Hồ sơ sẽ gắn nhãn <strong>Ngoại tuyến</strong> kèm tên Quản trị viên ghi nhận.</span>
        </div>
      </div>
      <div class="meta-modal-footer">
        <button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
        <button type="submit" class="btn btn-primary" id="si-off-submit" data-modal-submit disabled>${icon('plus', 16)} Lưu giải trình ngoại tuyến</button>
      </div>
    </form>`,
    onMount(ctrl) {
      const form = ctrl.dialog.querySelector('#si-offline-form');
      const contentEl = ctrl.dialog.querySelector('#si-off-content');
      const countEl = ctrl.dialog.querySelector('#si-off-count');
      const submitBtn = ctrl.dialog.querySelector('#si-off-submit');
      const sync = () => {
        const raw = contentEl?.value || '';
        if (countEl) countEl.textContent = `${raw.length}/2000`;
        if (submitBtn) submitBtn.disabled = raw.trim().length < 5;
      };
      if (contentEl) {
        contentEl.oninput = sync;
        contentEl.addEventListener?.('input', sync);
      }
      let inFlight = false;
      if (form) {
        form.onsubmit = async (event) => {
          event.preventDefault();
          if (inFlight) return;
          ctrl.showError('');
          const content = (contentEl?.value || '').trim();
          if (content.length < 5) {
            ctrl.showError('Vui lòng nhập nội dung giải trình ít nhất 5 ký tự.');
            return;
          }
          inFlight = true;
          ctrl.setBusy(true);
          try {
            await addAdminOfflineStatement(inc.id, {
              subjectPartyRole: form.querySelector('#si-off-role')?.value || 'MEMBER',
              sourceChannel: form.querySelector('#si-off-channel')?.value || 'HOTLINE',
              content,
            });
            ctrl.close();
            toast('Đã lưu giải trình ngoại tuyến vào hồ sơ.', 'success');
            await onSaved();
          } catch (err) {
            inFlight = false;
            ctrl.setBusy(false);
            ctrl.showError(err?.message || 'Không thể lưu giải trình ngoại tuyến.');
          }
        };
      }
    },
  });
}

/* ---------- Reopen Incident Modal (§10.7) ---------- */

function openReopenIncidentModal(inc, onSaved) {
  openConfirmModal({
    title: `Mở lại hồ sơ ${inc.caseCode}`,
    subtitle: 'Giữ nguyên kết luận trước đó, đặt lại đồng hồ 24g/48g và tạm dừng xóa ảnh 180 ngày.',
    bannerHtml: `<div class="si-micro-strip is-warn">
      ${icon('alert', 16)}
      <span>Mở lại <strong>không tự đảo lượt</strong> và không hủy buổi tập đã đặt lại bằng lượt đã trả.</span>
    </div>`,
    impactHtml: `<div class="impact-box">
      <div class="impact-row"><span class="impact-key">Phản ánh</span><span class="impact-val">Đã giải quyết → <strong>Admin xem xét</strong></span></div>
      <div class="impact-row"><span class="impact-key">Lượt hiện tại</span><span class="impact-val"><strong>${esc(creditStatusLabel(inc.creditStatus))}</strong> (giữ nguyên)</span></div>
      <div class="impact-row"><span class="impact-key">Kết luận cũ</span><span class="impact-val">Lưu vào mục "Kết luận trước đó (được giữ nguyên)"</span></div>
    </div>`,
    requireReason: true,
    reasonLabel: 'Lý do mở lại hồ sơ (bắt buộc)',
    reasonPlaceholder: 'VD: Hội viên bổ sung chứng cứ mới xác nhận thời điểm đến phòng tập...',
    reasonMaxLength: 1000,
    confirmLabel: 'Xác nhận mở lại hồ sơ',
    confirmVariant: 'primary',
    confirmIcon: 'refresh',
    onConfirm: (() => {
      let inFlight = false;
      return async ({ reason }) => {
        if (inFlight) return false;
        inFlight = true;
        try {
          await reopenAdminSessionIncident(inc.id, {
            reason,
            placeHoldIfAvailable: true,
            requestExplanationFrom: 'BOTH',
          });
          toast(`Đã mở lại hồ sơ ${inc.caseCode}.`, 'success');
          await onSaved();
        } catch (err) {
          inFlight = false;
          throw err;
        }
      };
    })(),
  });
}

/* ---------- Detail View (A3) ---------- */

function renderPreviousResolutionsBlock(previousResolutions) {
  if (!previousResolutions.length) return '';
  return `<div class="si-prev-res-box">
    <div class="si-prev-res-title">${icon('audit', 15)} Kết luận trước đó (được giữ nguyên)</div>
    ${previousResolutions.map((res, idx) => {
      const code = res.decisionCode || res.decision_code || res.creditAction || 'NO_CREDIT_CHANGE';
      const exc = res.reconciliationException || res.reconciliation_exception || 'NONE';
      const excLabel = reconciliationFlagLabel(exc);
      return `
      <div class="si-prev-res-item">
        <div class="si-prev-res-head">
          <strong>Lần ${res.cycleNumber ?? idx + 1}: ${esc(creditActionLabel(code))}</strong>
          <span class="si-sub tabular">${esc(formatDateTimeVN(res.resolvedAt || res.resolved_at || res.createdAt))}</span>
        </div>
        ${excLabel ? `<div style="margin:4px 0">${statusPill('meta-badge-warning', excLabel)}</div>` : ''}
        <p class="si-prev-res-reason">${esc(res.reason || '—')}</p>
        <div class="si-sub">${esc(res.decidedByName || res.resolvedByName || res.adminName || 'Quản trị viên')}</div>
      </div>`;
    }).join('')}
  </div>`;
}

function renderAvatarBadge(name, role = 'MEMBER', size = 32) {
  const cls = role === 'COACH' ? 'si-avatar si-avatar-coach' : 'si-avatar si-avatar-member';
  return `<span class="${cls}" style="width:${size}px;height:${size}px" aria-hidden="true">${esc(initials(name))}</span>`;
}

function renderKpiStrip({ counts, activeStatus, loading = false }) {
  const cards = [
    {
      key: 'ALL',
      label: 'Tổng hồ sơ',
      value: loading ? '–' : counts.total,
      meta: 'Toàn bộ phản ánh buổi tập',
      iconName: 'layers',
      tone: 'is-info',
    },
    {
      key: 'ADMIN_REVIEW',
      label: 'Cần Admin xem xét',
      value: loading ? '–' : counts.adminReview,
      meta: counts.overdueSla > 0 ? `${counts.overdueSla} quá hạn SLA 48g` : 'Ưu tiên xử lý trực tiếp',
      iconName: 'alert',
      tone: 'is-coral',
    },
    {
      key: 'AWAITING_EXPLANATION',
      label: 'Chờ giải trình (24g)',
      value: loading ? '–' : counts.awaitingExplanation,
      meta: 'Đang chờ hai bên phản hồi',
      iconName: 'clock',
      tone: 'is-amber',
    },
    {
      key: 'RESOLVED',
      label: 'Đã giải quyết',
      value: loading ? '–' : counts.resolved,
      meta: 'Đã lưu kết luận & kiểm toán',
      iconName: 'check',
      tone: 'is-green',
    },
  ];

  return `<div class="si-kpi-grid" role="group" aria-label="Tổng hợp hồ sơ phản ánh buổi tập">
    ${cards.map((c) => {
      const isActive = c.key === 'ALL' ? (!activeStatus || activeStatus === 'ALL') : activeStatus === c.key;
      return `<button type="button" class="si-kpi-card ${c.tone}${isActive ? ' is-active' : ''}" data-si-kpi-filter="${c.key}" aria-pressed="${isActive}">
        <div class="si-kpi-top">
          <span class="si-kpi-label">${esc(c.label)}</span>
          <span class="si-kpi-icon">${icon(c.iconName, 16)}</span>
        </div>
        <div class="si-kpi-val tabular">${esc(c.value)}</div>
        <div class="si-kpi-meta">${esc(c.meta)}</div>
      </button>`;
    }).join('')}
  </div>`;
}

function renderImpactRowsHtml(proj) {
  const afterSessionText = proj.afterCancelReasonLabel
    ? `${proj.afterSessionLabel} · ${proj.afterCancelReasonLabel}`
    : proj.afterSessionLabel;
  const creditChanged = proj.beforeCreditLabel !== proj.afterCreditLabel;
  const balChanged = proj.currentAvailable !== null && proj.nextAvailable !== proj.currentAvailable;
  return `<div class="si-impact-box">
    <div class="si-impact-row"><span class="si-ik">Buổi tập</span><span class="si-iv-prev">${esc(proj.beforeSessionLabel)}</span><span class="si-arrow">→</span><strong class="si-iv-next">${esc(afterSessionText)}</strong></div>
    <div class="si-impact-row"><span class="si-ik">Phản ánh</span><span class="si-iv-prev">${esc(proj.beforeIncidentLabel)}</span><span class="si-arrow">→</span><strong class="si-iv-next is-green">${esc(proj.afterIncidentLabel)}</strong></div>
    <div class="si-impact-row"><span class="si-ik">Lượt</span><span class="si-iv-prev">${esc(proj.beforeCreditLabel)}</span><span class="si-arrow">→</span><strong class="si-iv-next${creditChanged ? ' is-coral' : ''}">${esc(proj.afterCreditLabel)}</strong></div>
    ${proj.currentAvailable !== null
      ? `<div class="si-impact-row"><span class="si-ik">Số dư gói</span><span class="si-iv-prev tabular">${proj.currentAvailable} lượt</span><span class="si-arrow">→</span><strong class="si-iv-next tabular${balChanged ? (proj.nextAvailable < proj.currentAvailable ? ' is-danger' : ' is-green') : ''}">${proj.nextAvailable} lượt</strong></div>`
      : ''}
  </div>`;
}

async function renderDetailView({ root, shell, incidentId, backToList }) {
  shell({
    section: 'session-incidents',
    title: 'Chi tiết & Xử lý phản ánh',
    subtitle: 'Quyết định quyền lợi hiển thị xem trước tác động trước khi lưu và ghi nhật ký kiểm toán.',
    contentHtml: renderSkeletonPage({ cards: 2, rows: 4 }),
  });

  try {
    const res = await getAdminSessionIncidentDetail(incidentId);
    const rawDetail = res?.data || res || {};
    const inc = normalizeIncidentItem(rawDetail);
    const win = formatSessionWindow(inc);
    const isResolved = inc.incidentStatus === 'RESOLVED';

    const currentResolution = inc.currentResolution || null;
    const previousResolutions = inc.previousResolutions || [];

    const draft = {
      decisionCode: inc.creditStatus === 'CHARGED'
        ? 'KEEP_CHARGED'
        : inc.creditStatus === 'HELD'
          ? 'RELEASE_HOLD_CANCEL'
          : 'NO_CREDIT_CHANGE',
      followUpAction: 'NONE',
      violationNoted: false,
      violationNote: '',
      reason: '',
    };

    const getProjection = () => projectResolutionImpact({
      bookingStatus: inc.sessionStatus,
      sessionCancelReason: inc.cancelReasonCode,
      incidentStatus: inc.incidentStatus,
      creditStatus: inc.creditStatus,
      currentAvailable: inc.availableCredits,
      decisionCode: draft.decisionCode,
    });

    const renderEntryCard = (en, { isOriginal = false } = {}) => {
      const typeKey = String(en.entryType || en.entry_type || 'EXPLANATION').toUpperCase();
      const authorRole = en.authorRole || en.author_role || 'MEMBER';
      const authorName = en.authorName || en.author_name || roleLabel(authorRole);
      const offline = isOfflineEntry(en);
      const recordedBy = en.recordedByAdminName || en.recorded_by_admin_name || '';
      const isLate = Boolean(en.isLate || en.is_late);
      const selfReport = en.attendanceSelfReport || en.attendance_self_report || null;
      const entryIssues = Array.isArray(en.issueTypes || en.issue_types) ? (en.issueTypes || en.issue_types) : [];
      const outcome = en.sessionOutcome || en.session_outcome || null;
      const desired = Array.isArray(en.desiredOutcomes || en.desired_outcomes) ? (en.desiredOutcomes || en.desired_outcomes) : [];
      const occurredAtNote = en.occurredAtNote || en.occurred_at_note || '';
      const roleHeader = isOriginal
        ? `${esc(roleLabel(authorRole))} ${esc(authorName)} đã báo cáo`
        : `${esc(entryTypeLabel(typeKey))} — ${esc(authorName)} (${esc(roleLabel(authorRole))})`;

      return `<div class="si-entry-card${isOriginal ? ' is-original' : ''}">
        <div class="si-entry-head">
          <strong>${roleHeader}</strong>
          <div class="si-pill-group is-compact">
            ${offline ? statusPill('meta-badge-info', `Ngoại tuyến · ${sourceChannelLabel(en.sourceChannel || en.source_channel)}${recordedBy ? ` · ${recordedBy}` : ''}`) : ''}
            ${isLate ? statusPill('meta-badge-warning', 'Gửi muộn') : ''}
            <span class="meta-badge meta-badge-neutral tabular">${esc(formatDateTimeVN(en.createdAt || en.created_at))}</span>
          </div>
        </div>
        ${(entryIssues.length || outcome) ? `<div class="si-pill-group is-compact" style="margin:6px 0">
          ${entryIssues.map((it) => statusPill('meta-badge-coral', issueTypeLabel(it))).join('')}
          ${outcome ? statusPill('meta-badge-info', `Diễn biến: ${sessionOutcomeLabel(outcome)}`) : ''}
        </div>` : ''}
        ${occurredAtNote ? `<div class="si-sub tabular" style="margin:0 0 6px">Thời điểm xảy ra: <strong>${esc(occurredAtNote)}</strong></div>` : ''}
        <p class="si-entry-body">${esc(en.content || en.description || '')}</p>
        ${selfReport ? `<div class="si-self-report tabular">Thông tin tự khai: Có mặt <strong>${esc(selfReport.reporterPresentAt || selfReport.myArrival || '—')}</strong> · Bên kia <strong>${esc(selfReport.otherPartyPresentAt || selfReport.otherArrival || (selfReport.otherPartyStatus === 'NOT_PRESENT' ? 'Chưa có mặt' : selfReport.otherPartyStatus === 'ARRIVED' ? 'Đã có mặt' : '—'))}</strong>${(selfReport.waitedMinutes >= 15 || selfReport.waitedOver15) ? ` · Đã chờ ${esc(selfReport.waitedMinutes ?? 15)} phút` : ''}</div>` : ''}
        ${desired.length ? `<div class="si-desired-row"><span class="si-sub">Mong muốn xử lý:</span> ${desired.map((d) => statusPill('meta-badge-neutral', desiredOutcomeLabel(d))).join(' ')}</div>` : ''}
      </div>`;
    };

    const originalEntries = inc.entries.filter((en) => {
      const k = String(en.entryType || en.entry_type || '').toUpperCase();
      return k === 'INITIAL_REPORT' || k === 'ORIGINAL_REPORT';
    });
    const followUpEntries = inc.entries.filter((en) => {
      const k = String(en.entryType || en.entry_type || '').toUpperCase();
      return k !== 'INITIAL_REPORT' && k !== 'ORIGINAL_REPORT';
    });

    const originalReportHtml = originalEntries.length === 0
      ? '<p class="si-sub" style="margin:0">Hồ sơ được mở trực tiếp từ quy trình vận hành.</p>'
      : originalEntries.map((en) => renderEntryCard(en, { isOriginal: true })).join('');

    const followUpEntriesHtml = followUpEntries.length === 0
      ? '<p class="si-sub" style="margin:0">Chưa có giải trình hoặc bổ sung. Quá hạn 24 giờ không tự kết luận có lỗi.</p>'
      : followUpEntries.map((en) => renderEntryCard(en)).join('');

    const evidenceHtml = inc.evidence.length === 0
      ? '<p class="si-sub" style="margin:0">Không có ảnh minh chứng đính kèm.</p>'
      : `<div class="si-ev-grid">
        ${inc.evidence.map((ev) => {
          const isPurged = ev.status === 'PURGED' || Boolean(ev.purgedAt || ev.purged_at || inc.evidencePurgedAt);
          const owner = roleLabel(ev.uploaderRole || ev.uploader_role);
          const fname = ev.originalFilename || ev.fileName || ev.originalName || 'Ảnh minh chứng';
          if (isPurged) {
            return `<div class="si-ev-tile is-purged">
              ${icon('clock', 18)}
              <strong>${esc(ev.expiredLabel || 'Bằng chứng đã hết thời hạn lưu')}</strong>
              <span>${esc(owner)}</span>
            </div>`;
          }
          return `<button type="button" class="si-ev-tile" data-ev-id="${esc(ev.id)}" title="Mở liên kết bảo mật 15 phút">
            ${icon('image', 20)}
            <strong class="si-ev-name">${esc(fname)}</strong>
            <span>${esc(owner)} · ${esc(formatBytes(ev.fileSizeBytes ?? ev.file_size_bytes ?? 0))}</span>
          </button>`;
        }).join('')}
      </div>`;

    const proposalsHtml = inc.proposals.length === 0
      ? ''
      : `<section class="meta-card stack-12 si-accent-card is-amber">
        <div class="si-panel-head">
          <h3 class="si-section-h3">${icon('swap', 16)} Đề xuất thỏa thuận 2 bên</h3>
          <span class="meta-badge meta-badge-neutral tabular">${inc.proposals.length} phiên bản</span>
        </div>
        <div class="stack-8">
          ${inc.proposals.map((p) => {
            const st = String(p.status || '').toUpperCase();
            const pCls = st.includes('ACCEPTED') || st.includes('EXECUTED')
              ? 'meta-badge-success'
              : st === 'DECLINED' ? 'meta-badge-danger' : 'meta-badge-warning';
            return `<div class="si-entry-card">
              <div class="si-entry-head">
                <strong>Phiên bản ${Number(p.version ?? 1)} · ${esc(proposalTypeLabel(p.proposalType || p.proposal_type))}</strong>
                ${statusPill(pCls, proposalStatusLabel(st))}
              </div>
              ${(p.extraMinutes || p.makeupEndsAt) ? `<div class="si-sub tabular" style="margin:4px 0">Bù thêm ${esc(p.extraMinutes ?? '—')} phút${p.makeupEndsAt ? ` · Kết thúc mới ${esc(formatDateTimeVN(p.makeupEndsAt))}` : ''}</div>` : ''}
              <p class="si-entry-body">${esc(p.summary || p.note || '')}</p>
              <div class="si-sub tabular" style="margin-top:4px">${esc(p.proposedByName || roleLabel(p.proposedByRole || p.proposed_by_role))} · ${esc(formatDateTimeVN(p.createdAt || p.created_at))}</div>
            </div>`;
          }).join('')}
        </div>
      </section>`;

    const auditTimelineInner = inc.auditLogs.length === 0
      ? '<p class="si-sub" style="margin:0">Chưa có nhật ký kiểm toán.</p>'
      : `<div class="si-timeline">
        ${inc.auditLogs.map((log) => `<div class="si-tl-item">
          <div class="si-tl-time tabular">${esc(formatDateTimeVN(log.createdAt || log.created_at, { withSeconds: true }))}</div>
          <div class="si-tl-text"><strong>${esc(log.actorName || log.actor_name || roleLabel(log.actorRole || log.actor_role))}</strong> · ${esc(log.summary || log.description || '')}</div>
        </div>`).join('')}
      </div>`;

    const auditSectionHtml = inc.auditLogs.length > 4
      ? `<details class="si-audit-details">
          <summary>
            <span class="si-section-h3">${icon('audit', 16)} Lịch sử kiểm toán</span>
            <span class="meta-badge meta-badge-neutral tabular">${inc.auditLogs.length} sự kiện</span>
          </summary>
          <div class="si-audit-body">${auditTimelineInner}</div>
        </details>`
      : `<section class="meta-card stack-12">
          <div class="si-panel-head">
            <h3 class="si-section-h3">${icon('audit', 16)} Lịch sử kiểm toán</h3>
            <span class="meta-badge meta-badge-neutral tabular">${inc.auditLogs.length} sự kiện</span>
          </div>
          ${auditTimelineInner}
        </section>`;

    const currentExcLabel = reconciliationFlagLabel(currentResolution?.reconciliationException || currentResolution?.reconciliation_exception || 'NONE');
    const rightPanelHtml = isResolved
      ? `${renderPreviousResolutionsBlock(previousResolutions)}
        <div class="si-resolved-box">
          <div class="si-resolved-title">${esc(creditActionLabel(currentResolution?.decisionCode || currentResolution?.decision_code || 'NO_CREDIT_CHANGE'))}</div>
          ${currentExcLabel ? `<div style="margin:6px 0">${statusPill('meta-badge-warning', currentExcLabel)}</div>` : ''}
          ${currentResolution?.violationNoted ? `<div style="margin:6px 0">${statusPill('meta-badge-danger', 'Ghi nhận vi phạm tác phong')}</div>` : ''}
          ${currentResolution?.followUpAction && currentResolution.followUpAction !== 'NONE'
            ? `<div style="margin:6px 0">${statusPill('meta-badge-info', followUpActionLabel(currentResolution.followUpAction))}</div>`
            : ''}
          <p class="si-resolved-reason">${esc(currentResolution?.reason || 'Hồ sơ đã được chốt theo quy định.')}</p>
          <div class="si-sub tabular">${esc(currentResolution?.decidedByName || currentResolution?.resolvedByName || currentResolution?.adminName || 'Quản trị viên')} · ${esc(formatDateTimeVN(currentResolution?.resolvedAt || currentResolution?.createdAt || inc.updatedAt))}</div>
        </div>
        <button type="button" class="btn btn-graphite w-100" id="si-reopen-btn">${icon('refresh', 16)} Mở lại hồ sơ (bắt buộc lý do)</button>
        <p class="field-hint" style="margin-top:8px">Mở lại không tự đảo lượt, không hủy lịch đã đặt lại bằng lượt đã trả.</p>`
      : `${renderPreviousResolutionsBlock(previousResolutions)}
        <div class="si-step-head"><span class="si-step-badge">1</span><span class="si-step-lbl">BƯỚC 1 · Chọn quyết định lượt</span></div>
        <div class="field" style="margin-bottom:10px">
          <label class="field-label" for="si-credit-action">Hướng xử lý lượt</label>
          <select id="si-credit-action" class="form-select">
            ${CREDIT_ACTION_OPTIONS.map((opt) => `<option value="${esc(opt.value)}" ${draft.decisionCode === opt.value ? 'selected' : ''}>${esc(opt.label)}</option>`).join('')}
          </select>
        </div>
        <div class="field" style="margin-bottom:12px">
          <label class="field-label" for="si-follow-up">Biện pháp tiếp theo (nếu có)</label>
          <select id="si-follow-up" class="form-select">
            ${FOLLOW_UP_ACTION_OPTIONS.map((opt) => `<option value="${esc(opt.value)}" ${draft.followUpAction === opt.value ? 'selected' : ''}>${esc(opt.label)}</option>`).join('')}
          </select>
        </div>

        <div class="si-step-head"><span class="si-step-badge">2</span><span class="si-step-lbl">BƯỚC 2 · Biện pháp &amp; Lý do (bắt buộc)</span></div>
        <div class="si-checks" style="margin-bottom:10px">
          <label class="si-check-row">
            <input type="checkbox" id="si-violation-noted" />
            <span>Ghi nhận vi phạm tác phong vào hồ sơ nội bộ</span>
          </label>
        </div>
        <div class="field" style="margin-bottom:12px">
          <label class="field-label" for="si-resolve-reason">
            <span>Lý do kết luận (tối thiểu 5 ký tự)</span>
            <span id="si-resolve-count" class="tabular">0/1500</span>
          </label>
          <textarea id="si-resolve-reason" class="form-control" rows="3" maxlength="1500" placeholder="VD: Xác nhận Hội viên vắng không báo trước sau 15 phút chờ..."></textarea>
        </div>

        <div class="si-step-head"><span class="si-step-badge">3</span><span class="si-step-lbl">BƯỚC 3 · Xem tác động (Trước → Sau) &amp; Xác nhận</span></div>
        <div id="si-impact-slot">${renderImpactRowsHtml(getProjection())}</div>
        <button type="button" class="btn btn-primary w-100" id="si-resolve-btn" disabled>${icon('check', 16)} Xác nhận kết luận &amp; Lưu kiểm toán</button>`;

    const contentHtml = `<div class="stack-16">
      <section class="si-a3-hero">
        <div class="si-a3-hero-left">
          <button type="button" class="btn btn-graphite btn-sm" id="si-back-btn">${icon('chevronLeft', 16)} Quay lại danh sách</button>
          <div class="si-a3-parties">
            ${renderAvatarBadge(inc.memberName, 'MEMBER', 36)}
            <div class="si-a3-party-text">
              <div class="si-a3-party-title">
                <span class="si-case-code">${esc(inc.caseCode)}</span>
                <strong>${esc(inc.memberName)}</strong>
                <span class="si-sub">↔</span>
                <strong>Coach ${esc(inc.coachName)}</strong>
              </div>
              <div class="si-sub tabular">${esc(win.dateText)}${win.timeText ? ` · ${esc(win.timeText)}` : ''} · ${esc(inc.sessionTitle)}</div>
            </div>
            ${renderAvatarBadge(inc.coachName, 'COACH', 36)}
          </div>
        </div>
        ${renderStatusTrioPills({
          sessionStatus: inc.sessionStatus,
          cancelReasonCode: inc.cancelReasonCode,
          incidentStatus: inc.incidentStatus,
          settlementType: inc.settlementType,
          creditStatus: inc.creditStatus,
          monitoringFlags: inc.monitoringFlags,
        })}
      </section>

      <div class="si-a3-grid">
        <div class="stack-16">
          <section class="meta-card stack-12">
            <div class="si-panel-head">
              <h3 class="si-section-h3">${icon('calendar', 16)} Bản chụp buổi tập · ${esc(inc.caseCode)}</h3>
              <span class="meta-badge meta-badge-neutral">Một buổi · Một hồ sơ chung</span>
            </div>
            <div class="si-kv-grid tabular">
              <div>
                <span class="si-kv-k">Hội viên</span>
                <span class="si-kv-v">${esc(inc.memberName)} ${inc.memberLocked ? statusPill('meta-badge-danger', 'Tài khoản khóa') : ''}</span>
              </div>
              <div>
                <span class="si-kv-k">Coach gốc</span>
                <span class="si-kv-v">${esc(inc.coachName)} ${inc.coachLocked ? statusPill('meta-badge-warning', 'Coach khóa') : ''}</span>
              </div>
              <div>
                <span class="si-kv-k">Lịch đặt</span>
                <span class="si-kv-v">${esc(win.dateText)}${win.timeText ? ` · ${esc(win.timeText)}` : ''}</span>
              </div>
              <div>
                <span class="si-kv-k">Hạn giải trình / SLA 48 giờ</span>
                <span class="si-kv-v">${inc.explainDeadlineAt ? esc(formatDateTimeVN(inc.explainDeadlineAt)) : '—'} · ${inc.slaOverdue ? '<span class="si-text-danger">Quá hạn 48g</span>' : (inc.slaDeadlineAt ? esc(formatDateTimeVN(inc.slaDeadlineAt)) : '—')}</span>
              </div>
              ${inc.bookingId ? `<div class="si-kv-full">
                <span class="si-kv-k">Mã tham chiếu buổi tập (chỉ hiện trong chi tiết)</span>
                <span class="si-kv-v si-sub">${esc(inc.bookingId)}</span>
              </div>` : ''}
            </div>
            <div class="si-micro-strip is-info">
              ${icon('shield', 15)}
              <span>Riêng tư: Không hiển thị nhật ký tập luyện, số đo hay ảnh cá nhân của Hội viên.</span>
            </div>
          </section>

          <section class="meta-card stack-12 si-accent-card is-coral">
            <div class="si-panel-head">
              <h3 class="si-section-h3">${icon('flag', 16)} Báo cáo gốc</h3>
              <span class="meta-badge meta-badge-neutral">Không chỉnh sửa</span>
            </div>
            ${originalReportHtml}
          </section>

          <section class="meta-card stack-12 si-accent-card is-info">
            <div class="si-panel-head">
              <h3 class="si-section-h3">${icon('edit', 16)} Giải trình &amp; Bổ sung</h3>
              <button type="button" class="btn btn-graphite btn-sm" id="si-offline-btn">${icon('plus', 15)} Nhập giải trình ngoại tuyến</button>
            </div>
            <div class="stack-8">${followUpEntriesHtml}</div>
          </section>

          ${proposalsHtml}

          <section class="meta-card stack-12">
            <div class="si-panel-head">
              <h3 class="si-section-h3">${icon('image', 16)} Ảnh minh chứng</h3>
              <span class="si-sub">Liên kết bảo mật 15 phút · Lưu 180 ngày sau khi đóng</span>
            </div>
            ${evidenceHtml}
          </section>

          ${auditSectionHtml}
        </div>

        <aside class="si-a3-aside">
          <section class="meta-card stack-12">
            <div class="si-panel-head">
              <h3>${isResolved ? 'Kết luận đã lưu' : 'Quyết định xử lý của Admin'}</h3>
              ${isResolved ? statusPill('meta-badge-success', 'Đã giải quyết') : statusPill('meta-badge-coral', 'Cần xác nhận')}
            </div>
            ${rightPanelHtml}
          </section>
        </aside>
      </div>
    </div>`;

    shell({
      section: 'session-incidents',
      title: `Hồ sơ ${inc.caseCode}`,
      subtitle: `${inc.memberName} ↔ Coach ${inc.coachName} · ${inc.sessionTitle}`,
      contentHtml,
    });

    const backBtn = root.querySelector('#si-back-btn');
    if (backBtn) backBtn.onclick = backToList;

    const offlineBtn = root.querySelector('#si-offline-btn');
    if (offlineBtn) {
      offlineBtn.onclick = () => openOfflineStatementModal(inc, () => renderDetailView({ root, shell, incidentId, backToList }));
    }

    root.querySelectorAll('[data-ev-id]').forEach((btn) => {
      btn.onclick = () => {
        const ev = inc.evidence.find((item) => String(item.id) === String(btn.dataset.evId));
        if (ev) openEvidencePreviewModal(inc.id, ev);
      };
    });

    if (isResolved) {
      const reopenBtn = root.querySelector('#si-reopen-btn');
      if (reopenBtn) {
        reopenBtn.onclick = () => openReopenIncidentModal(inc, () => renderDetailView({ root, shell, incidentId, backToList }));
      }
      return;
    }

    const actionEl = root.querySelector('#si-credit-action');
    const followUpEl = root.querySelector('#si-follow-up');
    const violationEl = root.querySelector('#si-violation-noted');
    const reasonEl = root.querySelector('#si-resolve-reason');
    const countEl = root.querySelector('#si-resolve-count');
    const impactSlot = root.querySelector('#si-impact-slot');
    const resolveBtn = root.querySelector('#si-resolve-btn');

    const syncDecision = () => {
      draft.decisionCode = actionEl?.value || 'NO_CREDIT_CHANGE';
      draft.followUpAction = followUpEl?.value || 'NONE';
      draft.violationNoted = Boolean(violationEl?.checked);
      draft.reason = reasonEl?.value || '';
      if (countEl) countEl.textContent = `${draft.reason.length}/1500`;
      if (impactSlot) impactSlot.innerHTML = renderImpactRowsHtml(getProjection());
      if (resolveBtn) resolveBtn.disabled = draft.reason.trim().length < 5;
    };

    if (actionEl) actionEl.onchange = syncDecision;
    if (followUpEl) followUpEl.onchange = syncDecision;
    if (violationEl) violationEl.onchange = syncDecision;
    if (reasonEl) {
      reasonEl.oninput = syncDecision;
      reasonEl.addEventListener?.('input', syncDecision);
    }

    if (resolveBtn) {
      resolveBtn.onclick = () => {
        syncDecision();
        const reason = draft.reason.trim();
        if (reason.length < 5) return;
        const proj = getProjection();
        const followUpText = draft.followUpAction !== 'NONE' ? followUpActionLabel(draft.followUpAction) : '';
        openConfirmModal({
          title: `Xác nhận kết luận hồ sơ ${inc.caseCode}`,
          subtitle: 'Quyết định sẽ được ghi vào nhật ký kiểm toán và thông báo cho hai bên.',
          impactHtml: `${renderImpactRowsHtml(proj)}
            <div class="impact-box" style="margin-top:10px">
              <div class="impact-row"><span class="impact-key">Quyết định lượt</span><span class="impact-val"><strong>${esc(creditActionLabel(draft.decisionCode))}</strong></span></div>
              ${followUpText ? `<div class="impact-row"><span class="impact-key">Biện pháp tiếp theo</span><span class="impact-val">${esc(followUpText)}</span></div>` : ''}
              ${draft.violationNoted ? '<div class="impact-row"><span class="impact-key">Tác phong</span><span class="impact-val">Ghi nhận vi phạm tác phong</span></div>' : ''}
              <div class="impact-row"><span class="impact-key">Lý do</span><span class="impact-val">${esc(reason)}</span></div>
            </div>`,
          confirmLabel: 'Xác nhận lưu kết luận',
          confirmVariant: 'primary',
          confirmIcon: 'check',
          onConfirm: (() => {
            let inFlight = false;
            return async () => {
              if (inFlight) return false;
              inFlight = true;
              try {
                const payload = {
                  decisionCode: draft.decisionCode,
                  reason,
                  followUpAction: draft.followUpAction,
                  ...(draft.violationNoted ? { violationNoted: true } : {}),
                  ...(proj.nextCancelReason ? { sessionCancelReason: proj.nextCancelReason } : {}),
                };
                await resolveAdminSessionIncident(inc.id, payload);
                toast(`Đã chốt hồ sơ ${inc.caseCode} và lưu kiểm toán.`, 'success');
                await renderDetailView({ root, shell, incidentId, backToList });
              } catch (err) {
                inFlight = false;
                throw err;
              }
            };
          })(),
        });
      };
    }
  } catch (err) {
    shell({
      section: 'session-incidents',
      title: 'Chi tiết & Xử lý phản ánh',
      contentHtml: `${renderErrorState({
        title: 'Không tải được hồ sơ phản ánh',
        message: err?.message || 'Lỗi máy chủ.',
      })}
      <div style="margin-top:12px"><button type="button" class="btn btn-graphite btn-sm" id="si-err-back">${icon('chevronLeft', 16)} Quay lại danh sách</button></div>`,
    });
    const retry = root.querySelector('#retry-load-btn');
    if (retry) retry.onclick = () => renderDetailView({ root, shell, incidentId, backToList });
    const backBtn = root.querySelector('#si-err-back');
    if (backBtn) backBtn.onclick = backToList;
  }
}

/* ---------- List View (A2) ---------- */

export async function renderSessionIncidentsPage({ root, params, shell }) {
  if (!isStrictAdmin(getCurrentUser())) {
    renderAccessDenied(shell);
    return;
  }

  const activeId = params?.get('id') || '';
  const goToList = () => {
    if (globalThis.history?.replaceState) {
      globalThis.history.replaceState(null, '', '#/admin/session-incidents');
    } else if (globalThis.location) {
      globalThis.location.hash = '#/admin/session-incidents';
    }
    const nextParams = new URLSearchParams(params);
    nextParams.delete('id');
    return renderSessionIncidentsPage({ root, params: nextParams, shell });
  };

  if (activeId) {
    return renderDetailView({ root, shell, incidentId: activeId, backToList: goToList });
  }

  const filters = {
    search: params?.get('search') || '',
    settlementType: params?.get('settlementType') || 'ALL',
    status: params?.get('status') || 'ALL',
    issueType: params?.get('issueType') || 'ALL',
    dateFrom: params?.get('dateFrom') || '',
    dateTo: params?.get('dateTo') || '',
    slaOverdue: params?.get('slaOverdue') === 'true' || params?.get('slaOverdue') === '1',
    page: Math.max(1, Number(params?.get('page')) || 1),
    pageSize: Math.max(1, Number(params?.get('pageSize')) || 20),
  };

  const hasFilters = Boolean(
    filters.search
    || filters.settlementType !== 'ALL'
    || filters.status !== 'ALL'
    || filters.issueType !== 'ALL'
    || filters.dateFrom
    || filters.dateTo
    || filters.slaOverdue,
  );

  const applyFilters = (patch = {}) => {
    const next = { ...filters, page: 1, ...patch };
    updateQuery({
      search: next.search || null,
      settlementType: next.settlementType !== 'ALL' ? next.settlementType : null,
      status: next.status !== 'ALL' ? next.status : null,
      issueType: next.issueType !== 'ALL' ? next.issueType : null,
      dateFrom: next.dateFrom || null,
      dateTo: next.dateTo || null,
      slaOverdue: next.slaOverdue ? 'true' : null,
      page: next.page > 1 ? String(next.page) : null,
      pageSize: next.pageSize !== 20 ? String(next.pageSize) : null,
    }, { replace: false });
    const nextParams = new URLSearchParams();
    if (next.search) nextParams.set('search', next.search);
    if (next.settlementType !== 'ALL') nextParams.set('settlementType', next.settlementType);
    if (next.status !== 'ALL') nextParams.set('status', next.status);
    if (next.issueType !== 'ALL') nextParams.set('issueType', next.issueType);
    if (next.dateFrom) nextParams.set('dateFrom', next.dateFrom);
    if (next.dateTo) nextParams.set('dateTo', next.dateTo);
    if (next.slaOverdue) nextParams.set('slaOverdue', 'true');
    if (next.page > 1) nextParams.set('page', String(next.page));
    if (next.pageSize !== 20) nextParams.set('pageSize', String(next.pageSize));
    return renderSessionIncidentsPage({ root, params: nextParams, shell });
  };

  const filterBarHtml = `<form class="si-filter-card" id="si-filter-form">
    <div class="si-filter-row">
      <div class="si-search-wrap">
        <span class="si-search-icon" aria-hidden="true">${icon('search', 16)}</span>
        <input type="search" id="si-search" class="form-control si-search-input" placeholder="Tìm Hội viên, Coach hoặc mã hồ sơ..." value="${esc(filters.search)}" aria-label="Tìm phản ánh buổi tập" />
      </div>
      <select id="si-settlement" class="form-select si-filter-select" aria-label="Lọc nguồn chốt">
        ${SETTLEMENT_FILTER_OPTIONS.map((o) => `<option value="${esc(o.value)}" ${filters.settlementType === o.value ? 'selected' : ''}>${esc(o.label)}</option>`).join('')}
      </select>
      <select id="si-status" class="form-select si-filter-select" aria-label="Lọc trạng thái">
        ${INCIDENT_STATUS_FILTER_OPTIONS.map((o) => `<option value="${esc(o.value)}" ${filters.status === o.value ? 'selected' : ''}>${esc(o.label)}</option>`).join('')}
      </select>
      <select id="si-issue-type" class="form-select si-filter-select" aria-label="Lọc loại vấn đề">
        <option value="ALL">Mọi loại vấn đề</option>
        ${ISSUE_TYPE_OPTIONS.map((o) => `<option value="${esc(o.value)}" ${filters.issueType === o.value ? 'selected' : ''}>${esc(o.label)}</option>`).join('')}
      </select>
      <button type="button" class="pill-toggle si-sla-toggle${filters.slaOverdue ? ' active' : ''}" id="si-sla-toggle" aria-pressed="${filters.slaOverdue ? 'true' : 'false'}">
        ${icon('alert', 14)} Quá hạn 48 giờ
      </button>
    </div>
    <div class="si-filter-row si-filter-row-sub">
      <div class="si-date-range">
        <label class="si-date-lbl" for="si-date-from">Từ ngày</label>
        <input id="si-date-from" class="form-control tabular si-filter-date" type="date" value="${esc(filters.dateFrom)}" aria-label="Từ ngày" />
        <label class="si-date-lbl" for="si-date-to">Đến ngày</label>
        <input id="si-date-to" class="form-control tabular si-filter-date" type="date" value="${esc(filters.dateTo)}" aria-label="Đến ngày" />
      </div>
      <div class="si-filter-meta">
        <span class="si-sub tabular" id="si-result-summary"></span>
        ${hasFilters ? `<button type="button" class="btn btn-ghost btn-sm" id="si-clear-filters">${icon('close', 14)} Xóa bộ lọc</button>` : ''}
      </div>
    </div>
  </form>`;

  const emptyCounts = { total: 0, adminReview: 0, awaitingExplanation: 0, resolved: 0, overdueSla: 0 };
  shell({
    section: 'session-incidents',
    contentHtml: `<div class="stack-16">
      <div id="si-kpi-slot">${renderKpiStrip({ counts: emptyCounts, activeStatus: filters.status, loading: true })}</div>
      ${filterBarHtml}
      <div id="si-table-slot">${renderTableSkeleton({ rows: 6, columns: 8 })}</div>
    </div>`,
  });

  const bindKpiHandlers = () => {
    root.querySelectorAll('[data-si-kpi-filter]').forEach((btn) => {
      btn.onclick = () => {
        const nextStatus = btn.dataset.siKpiFilter || 'ALL';
        applyFilters({ status: nextStatus });
      };
    });
  };

  const bindFilterHandlers = () => {
    const form = root.querySelector('#si-filter-form');
    if (form) form.onsubmit = (e) => { e.preventDefault(); applyFilters({ search: root.querySelector('#si-search')?.value || '' }); };
    const searchEl = root.querySelector('#si-search');
    if (searchEl) {
      const debouncedSearch = debounce((val) => applyFilters({ search: val }), 320);
      searchEl.oninput = (e) => debouncedSearch(e.target.value);
    }
    const settlementEl = root.querySelector('#si-settlement');
    if (settlementEl) settlementEl.onchange = (e) => applyFilters({ settlementType: e.target.value });
    const statusEl = root.querySelector('#si-status');
    if (statusEl) statusEl.onchange = (e) => applyFilters({ status: e.target.value });
    const issueEl = root.querySelector('#si-issue-type');
    if (issueEl) issueEl.onchange = (e) => applyFilters({ issueType: e.target.value });
    const fromEl = root.querySelector('#si-date-from');
    if (fromEl) fromEl.onchange = (e) => applyFilters({ dateFrom: e.target.value });
    const toEl = root.querySelector('#si-date-to');
    if (toEl) toEl.onchange = (e) => applyFilters({ dateTo: e.target.value });
    const slaBtn = root.querySelector('#si-sla-toggle');
    if (slaBtn) slaBtn.onclick = () => applyFilters({ slaOverdue: !filters.slaOverdue });
    const clearBtn = root.querySelector('#si-clear-filters');
    if (clearBtn) {
      clearBtn.onclick = () => applyFilters({
        search: '',
        settlementType: 'ALL',
        status: 'ALL',
        issueType: 'ALL',
        dateFrom: '',
        dateTo: '',
        slaOverdue: false,
      });
    }
  };
  bindFilterHandlers();

  try {
    const res = await listAdminSessionIncidents(filters);
    const items = Array.isArray(res?.data) ? res.data.map(normalizeIncidentItem) : [];
    const kpiSourceItems = hasFilters
      ? (await listAdminSessionIncidents({}).then((r) => (Array.isArray(r?.data) ? r.data.map(normalizeIncidentItem) : items)).catch(() => items))
      : items;
    const kpiCounts = {
      total: kpiSourceItems.length,
      adminReview: kpiSourceItems.filter((i) => i.incidentStatus === 'ADMIN_REVIEW').length,
      awaitingExplanation: kpiSourceItems.filter((i) => i.incidentStatus === 'AWAITING_EXPLANATION' || i.incidentStatus === 'SUBMITTED').length,
      resolved: kpiSourceItems.filter((i) => i.incidentStatus === 'RESOLVED').length,
      overdueSla: kpiSourceItems.filter((i) => i.slaOverdue).length,
    };
    const kpiHtml = renderKpiStrip({ counts: kpiCounts, activeStatus: filters.status });
    const kpiSlot = root.querySelector('#si-kpi-slot');
    if (kpiSlot) kpiSlot.innerHTML = kpiHtml;
    const summaryEl = root.querySelector('#si-result-summary');
    if (summaryEl) {
      summaryEl.textContent = hasFilters
        ? `Khớp ${items.length} / ${kpiCounts.total} hồ sơ`
        : `${kpiCounts.total} hồ sơ`;
    }

    const pagination = res?.pagination || {
      page: filters.page,
      pageSize: filters.pageSize,
      totalItems: items.length,
      totalPages: 1,
    };
    const pendingBadge = Number(res?.meta?.pendingCount ?? kpiSourceItems.filter((i) => i.incidentStatus !== 'RESOLVED').length);

    const slot = root.querySelector('#si-table-slot');
    const bodyHtml = !items.length
      ? (hasFilters
        ? renderFilterEmptyState({
          title: 'Không có hồ sơ phù hợp bộ lọc',
          description: 'Thử điều chỉnh từ khóa hoặc bấm Xóa bộ lọc để xem toàn bộ hồ sơ.',
        })
        : renderEmptyState({
          iconName: 'flag',
          title: 'Chưa có phản ánh buổi tập nào',
          description: 'Các phản ánh từ Hội viên hoặc Coach sẽ xuất hiện tại đây (tách riêng khỏi Sự cố Coach và Tranh chấp 72h).',
        }))
      : `<div class="table-card si-table-card">
        <div class="table-wrap">
          <table class="meta-data-table si-table" aria-label="Danh sách phản ánh buổi tập">
            <thead>
              <tr>
                <th>Mã hồ sơ</th>
                <th>Buổi tập</th>
                <th>Hội viên / Coach</th>
                <th>Loại vấn đề</th>
                <th>Trạng thái</th>
                <th>Hạn giải trình</th>
                <th>SLA 48 giờ</th>
                <th class="text-right">Thao tác</th>
              </tr>
            </thead>
            <tbody>
              ${items.map((inc) => {
                const win = formatSessionWindow(inc);
                return `<tr class="si-row-clickable" data-row-open-inc="${esc(inc.id)}">
                  <td data-label="Mã hồ sơ" class="col-primary si-nowrap"><span class="si-case-code tabular">${esc(inc.caseCode)}</span></td>
                  <td data-label="Buổi tập" class="si-nowrap">
                    <strong class="tabular">${esc(win.dateText)}</strong>
                    ${win.timeText ? `<br><span class="si-sub tabular">${esc(win.timeText)}</span>` : ''}
                  </td>
                  <td data-label="Hội viên / Coach">
                    <div class="si-person-cell">
                      ${renderAvatarBadge(inc.memberName, 'MEMBER', 30)}
                      <div class="si-person-meta">
                        <strong>${esc(inc.memberName)}</strong>
                        <span class="si-sub">Coach ${esc(inc.coachName)}</span>
                      </div>
                    </div>
                  </td>
                  <td data-label="Loại vấn đề" class="si-issues-cell">
                    ${inc.issueTypes.map((t) => `<span class="meta-badge meta-badge-neutral si-pill">${esc(issueTypeLabel(t))}</span>`).join(' ')}
                  </td>
                  <td data-label="Trạng thái" class="si-nowrap">
                    ${statusPill(incidentBadgeClass(inc.incidentStatus), incidentStatusLabel(inc.incidentStatus))}
                  </td>
                  <td data-label="Hạn giải trình" class="si-nowrap">${renderDeadlineCell(inc.explainDeadlineAt)}</td>
                  <td data-label="SLA 48 giờ" class="si-nowrap">
                    ${inc.slaOverdue
                      ? statusPill('meta-badge-danger', 'Quá hạn 48g')
                      : (inc.incidentStatus === 'RESOLVED'
                        ? statusPill('meta-badge-success', 'Đã chốt')
                        : (inc.slaDeadlineAt ? statusPill('meta-badge-info', formatDateTimeVN(inc.slaDeadlineAt)) : '<span class="si-muted">—</span>'))}
                  </td>
                  <td data-label="Thao tác" class="col-last text-right si-nowrap">
                    <button type="button" class="btn btn-graphite btn-sm si-action-btn" data-open-inc="${esc(inc.id)}">Xử lý ${icon('chevronRight', 14)}</button>
                  </td>
                </tr>`;
              }).join('')}
            </tbody>
          </table>
        </div>
        ${renderPagination({
          page: pagination.page,
          pageSize: pagination.pageSize,
          totalItems: pagination.totalItems,
          totalPages: pagination.totalPages,
          prefix: 'si-pg',
        })}
      </div>`;

    if (slot) {
      slot.innerHTML = bodyHtml;
    } else {
      shell({
        section: 'session-incidents',
        badges: { sessionIncidents: pendingBadge },
        contentHtml: `<div class="stack-16"><div id="si-kpi-slot">${kpiHtml}</div>${filterBarHtml}<div id="si-table-slot">${bodyHtml}</div></div>`,
      });
      bindFilterHandlers();
    }

    bindKpiHandlers();

    const openIncidentById = (targetId) => {
      if (!targetId) return;
      updateQuery({ id: targetId }, { replace: false });
      const nextParams = new URLSearchParams(params);
      nextParams.set('id', targetId);
      renderDetailView({ root, shell, incidentId: targetId, backToList: goToList });
    };

    root.querySelectorAll('[data-open-inc]').forEach((btn) => {
      btn.onclick = (e) => {
        e?.stopPropagation?.();
        openIncidentById(btn.dataset.openInc);
      };
    });

    root.querySelectorAll('[data-row-open-inc]').forEach((rowEl) => {
      rowEl.onclick = (e) => {
        if (e?.target?.closest?.('button, a, input, select')) return;
        openIncidentById(rowEl.dataset.rowOpenInc);
      };
    });

    const resetBtn = root.querySelector('#clear-filters-btn');
    if (resetBtn) {
      resetBtn.onclick = () => applyFilters({
        search: '',
        settlementType: 'ALL',
        status: 'ALL',
        issueType: 'ALL',
        dateFrom: '',
        dateTo: '',
        slaOverdue: false,
      });
    }

    bindPagination(root, {
      page: pagination.page,
      totalPages: pagination.totalPages,
      prefix: 'si-pg',
      onChange: (nextPage) => applyFilters({ page: nextPage }),
      onPageSizeChange: (nextSize) => applyFilters({ pageSize: nextSize, page: 1 }),
    });
  } catch (err) {
    const slot = root.querySelector('#si-table-slot');
    const errHtml = renderErrorState({
      title: 'Không tải được danh sách phản ánh buổi tập',
      message: err?.message || 'Lỗi máy chủ.',
    });
    if (slot) slot.innerHTML = errHtml;
    const retry = root.querySelector('#retry-load-btn');
    if (retry) retry.onclick = () => renderSessionIncidentsPage({ root, params, shell });
  }
}
