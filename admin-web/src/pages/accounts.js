import { api, buildQuery, getCurrentUser, resolveApiAssetUrl, uploadRaw } from '../services/api.js';
import {
  debounce,
  esc,
  formatDateTimeVN,
  formatDateVN,
  initials,
  relationshipStatusBadge,
  seatMeterHtml,
  statusBadge,
  vnd,
} from '../components/format.js';
import { icon } from '../components/icons.js';
import { renderActionButton } from '../components/action-button.js';
import { bindDataTableSelection, renderDataTable } from '../components/data-table.js';
import { bindDatePickers, bindDateRangePicker, renderDateInput, renderDateRangePicker, setDatePickerValue } from '../components/date-picker.js';
import { computeDatePreset, DATE_PRESETS } from '../components/date-range.js';
import { exportToExcel } from '../components/export.js';
import { hasPermission, NO_PERMISSION_REASON } from '../services/permissions.js';
import { openDrawer } from '../components/drawer.js';
import { openConfirmModal, openModal } from '../components/modal.js';
import { openImageCropper } from '../components/image-cropper.js';
import { openImageViewer } from '../components/image-viewer.js';
import { bindPagination, renderPagination } from '../components/pagination.js';
import {
  renderBanner,
  renderEmptyState,
  renderErrorState,
  renderFilterEmptyState,
  renderSkeletonPage,
  renderTableSkeleton,
} from '../components/states.js';
import { notice, toast } from '../components/toast.js';
import { buildHash, updateQuery } from '../state/router.js';
import { openMemberFaceTemplate } from './member-face-template.js';
import { renderPlansPage } from './plans.js';

const DEFAULT_TEMP_PW_REMINDER = 'Hãy gửi mật khẩu tạm cho Coach qua kênh nội bộ và nhắc Coach đổi mật khẩu sau khi đăng nhập.';
const GENDERS = { MALE: 'Nam', FEMALE: 'Nữ', OTHER: 'Khác', PREFER_NOT_TO_SAY: 'Không muốn tiết lộ' };
const genderLabel = (value) => GENDERS[value] || 'Chưa cập nhật';
const ACCOUNT_EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const ACCOUNT_PHONE_PATTERN = /^[+]?[0-9][0-9\s.-]{7,19}$/;

function validateAccountFullName(raw) {
  const value = String(raw || '').trim();
  if (value.length < 2 || value.length > 120) {
    return { valid: false, value, error: 'Họ và tên phải có từ 2 đến 120 ký tự.' };
  }
  return { valid: true, value, error: '' };
}

function validateAccountEmail(raw) {
  const value = String(raw || '').trim().toLowerCase();
  if (!value) {
    return { valid: false, value, error: 'Email đăng nhập không được để trống.' };
  }
  if (value.length > 255 || !ACCOUNT_EMAIL_PATTERN.test(value)) {
    return { valid: false, value, error: 'Email đăng nhập không hợp lệ.' };
  }
  return { valid: true, value, error: '' };
}

function validateAccountPhone(raw) {
  const trimmed = String(raw || '').trim();
  if (!trimmed) {
    return { valid: true, value: null, error: '' };
  }
  const digits = trimmed.replace(/\D/g, '');
  if (trimmed.length > 20 || !ACCOUNT_PHONE_PATTERN.test(trimmed) || digits.length < 8 || digits.length > 15) {
    return {
      valid: false,
      value: trimmed,
      error: 'Số điện thoại không hợp lệ (8–15 chữ số, ví dụ: 0901234567 hoặc +84901234567).',
    };
  }
  return { valid: true, value: trimmed, error: '' };
}

function resolveAvatarUrl(url, mediaId, { size = null } = {}) {
  const resolved = resolveApiAssetUrl(url);
  if (!resolved) return '';
  const [base, query] = resolved.split('?');
  const params = new URLSearchParams(query || '');
  if (size) params.set('size', size);
  if (mediaId && !params.has('v')) params.set('v', mediaId);
  const qs = params.toString();
  return qs ? `${base}?${qs}` : base;
}

function formatPaymentMethodVN(method) {
  switch (String(method || '').toUpperCase()) {
    case 'VIETQR': return 'VietQR';
    case 'FRONT_DESK': return 'Tại quầy';
    case 'VNPAY': return 'VNPay';
    case 'MOMO': return 'MoMo';
    case 'ZALOPAY': return 'ZaloPay';
    case 'MOCK_QR': return 'QR';
    default: return method || 'Khác';
  }
}

function formatDaysRemainingPill(days) {
  if (days === null || days === undefined || !Number.isFinite(Number(days))) return '';
  const n = Number(days);
  if (n < 0) return `<span class="meta-badge meta-badge-danger tabular">Quá hạn ${Math.abs(n)} ngày</span>`;
  if (n === 0) return '<span class="meta-badge meta-badge-danger tabular">Hết hạn hôm nay</span>';
  if (n <= 3) return `<span class="meta-badge meta-badge-danger tabular">Còn ${n} ngày</span>`;
  if (n <= 7) return `<span class="meta-badge meta-badge-warning tabular">Còn ${n} ngày</span>`;
  return `<span class="meta-badge meta-badge-success tabular">Còn ${n} ngày</span>`;
}

function formatLoyaltyTierBadge(tierCode, tierName) {
  const code = String(tierCode || 'BRONZE').toUpperCase();
  const label = tierName ? `Hạng ${tierName}` : (
    code === 'DIAMOND' ? 'Hạng Kim Cương'
      : code === 'GOLD' ? 'Hạng Vàng'
        : code === 'SILVER' ? 'Hạng Bạc'
          : 'Hạng Đồng'
  );
  return `<span class="member-tier-pill is-${code.toLowerCase()}">${esc(label)}</span>`;
}

function extractMemberGymBadge(row) {
  const planName = row.activeMembershipPlanName || row.activeMembership?.planName || row.currentMembership?.planName || '';
  const endDate = row.activeMembershipEndDate || row.activeMembership?.endDate || row.currentMembership?.endDate || null;
  const days = row.activeMembershipDaysRemaining ?? row.currentMembership?.daysRemaining ?? null;

  if (endDate) {
    const daysPill = formatDaysRemainingPill(days);
    return `<div class="member-cell-stack">
      <div class="member-cell-inline">
        ${planName ? `<span class="person-name">${esc(planName)}</span>` : statusBadge('ACTIVE', 'Gym hiệu lực')}
      </div>
      <div class="member-cell-inline">
        ${daysPill || statusBadge('ACTIVE', 'Gym hiệu lực')}
        <span class="person-sub tabular">Đến ${formatDateVN(endDate)}</span>
      </div>
      ${row.hasScheduledMembership ? '<span class="member-mini-tag is-info">+ Đã xếp lịch nối tiếp</span>' : ''}
    </div>`;
  }
  if (row.membershipStatus) {
    return statusBadge(row.membershipStatus);
  }
  return statusBadge('EXPIRED', 'Chưa có / Hết hạn');
}

function extractMemberFaceAndCheckinCell(row) {
  const faceBadge = row.faceIdEnrolled
    ? '<span class="meta-badge meta-badge-success">Face ID ✓</span>'
    : '<span class="meta-badge meta-badge-muted">Chưa có Face ID</span>';
  const count = Number(row.checkinCount ?? 0);
  const checkinText = count > 0
    ? `${count} lượt${row.lastCheckinAt ? ` · ${formatDateTimeVN(row.lastCheckinAt)}` : ''}`
    : 'Chưa check-in';
  return `<div class="member-cell-stack">
    <div>${faceBadge}</div>
    <span class="person-sub tabular">${esc(checkinText)}</span>
  </div>`;
}

function extractMemberPointsAndCoachCell(row) {
  const points = Number(row.loyaltyPoints ?? 0);
  const formattedPts = new Intl.NumberFormat('vi-VN').format(points);
  const relObj = row.currentCoachRelationship || row.coachRelationship || row.activeRelationship || null;
  const relStatus = row.coachRelationshipStatus || relObj?.status;
  const coachName = row.coachName || relObj?.coachName;
  const hasCoach = Boolean(relStatus && relStatus !== 'NONE');
  return `<div class="member-cell-stack">
    <div class="member-cell-inline">
      <strong class="tabular member-points-val">${formattedPts} điểm</strong>
      ${formatLoyaltyTierBadge(row.loyaltyTierCode, row.loyaltyTierName)}
    </div>
    ${hasCoach ? `<div class="member-cell-inline">${extractMemberCoachBadge({ ...row, coachName })}</div>` : '<span class="person-sub">Chưa thuê Coach</span>'}
  </div>`;
}

function extractMemberCoachBadge(row) {
  const relObj = row.currentCoachRelationship || row.coachRelationship || row.activeRelationship || null;
  const relStatus = row.coachRelationshipStatus || relObj?.status;
  const pauseReason = row.coachPauseReason ?? relObj?.pauseReason ?? null;
  const coachName = row.coachName || relObj?.coachName;
  if (!relStatus || relStatus === 'NONE') {
    return statusBadge('NONE');
  }
  const badge = relationshipStatusBadge({ status: relStatus, pauseReason });
  return coachName
    ? `<div><span class="person-name">${esc(coachName)}</span><div style="margin-top:4px">${badge}</div></div>`
    : badge;
}

function formatEffectsSummary(role, isLock, effects) {
  if (!effects || typeof effects !== 'object') {
    return isLock
      ? `Đã khóa tài khoản ${role === 'COACH' ? 'Coach' : 'Member'}.`
      : `Đã mở khóa tài khoản ${role === 'COACH' ? 'Coach' : 'Member'}.`;
  }

  if (isLock) {
    const parts = [];
    if (effects.sessionsRevoked) parts.push('đã thu hồi phiên');
    if (Number(effects.affectedRelationshipsCount ?? 0) > 0) {
      parts.push(`${effects.affectedRelationshipsCount} quan hệ bị ảnh hưởng`);
    }
    if (Number(effects.cancelledFutureBookingsCount ?? 0) > 0) {
      parts.push(`hủy ${effects.cancelledFutureBookingsCount} lịch tương lai (không trừ buổi)`);
    }
    if (Number(effects.cancelledHoldsCount ?? 0) > 0) {
      parts.push(`hủy ${effects.cancelledHoldsCount} suất giữ 15p`);
    }
    if (Array.isArray(effects.incidentsCreated) && effects.incidentsCreated.length > 0) {
      parts.push(`tạo ${effects.incidentsCreated.length} sự cố COACH_LOCKED`);
    }
    return parts.length
      ? `Đã khóa tài khoản (${parts.join(' · ')}).`
      : 'Đã khóa tài khoản và cập nhật trạng thái vận hành.';
  }

  // Unlock summary (D1 Coach / D4 Member)
  if (role === 'COACH') {
    const restoredList = Array.isArray(effects.restored) ? effects.restored : [];
    const count = Number(effects.restoredRelationshipsCount ?? restoredList.length ?? 0);
    if (count > 0) {
      const details = restoredList.slice(0, 3).map((item) => {
        const name = item.memberName || 'Hội viên';
        const days = Number(item.frozenDaysAdded ?? 0);
        const ends = item.newEndsOn ? ` → hạn ${formatDateVN(item.newEndsOn)}` : '';
        return `${name} (+${days} ngày${ends})`;
      }).join(', ');
      return `Đã mở khóa Coach (D1): tự động khôi phục ${count} hội viên${details ? ` — ${details}` : ''}.`;
    }
    return 'Đã mở khóa Coach (D1). Không có hội viên chờ nào cần khôi phục.';
  }

  const newStatus = effects.relationshipStatus ?? effects.newRelationshipStatus ?? effects.restoredRelationshipStatus;
  if (newStatus) {
    const pauseReason = effects.pauseReason ?? effects.newPauseReason;
    const pauseNote = pauseReason ? ` (${pauseReason})` : '';
    return `Đã mở khóa Member (D4): quan hệ Coach chuyển sang ${newStatus}${pauseNote}.`;
  }
  return 'Đã mở khóa tài khoản Member (D4).';
}

function buildLockPreviewImpactHtml(role, target, preview) {
  const affectedList = Array.isArray(preview?.affectedMembers)
    ? preview.affectedMembers
    : Array.isArray(preview?.affectedRelationships)
      ? preview.affectedRelationships
      : Array.isArray(preview?.members)
        ? preview.members
        : [];

  const affectedNames = affectedList.map((item) => (
    typeof item === 'string' ? item : (item.memberName || item.fullName || 'Hội viên')
  )).filter(Boolean);

  const affectedCount = Number(
    preview?.affectedRelationshipsCount
    ?? preview?.affectedMembersCount
    ?? affectedNames.length
    ?? 0,
  );
  const cancelledBookings = Number(
    preview?.futureBookingsToCancelCount
    ?? preview?.cancelledFutureBookingsCount
    ?? preview?.futureBookingsCount
    ?? preview?.futureBookings
    ?? 0,
  );
  const cancelledHolds = Number(
    preview?.openHoldsToCancelCount
    ?? preview?.cancelledHoldsCount
    ?? preview?.openHoldCount
    ?? preview?.openHoldsCount
    ?? 0,
  );

  if (role === 'COACH') {
    return {
      bannerHtml: renderBanner({
        kind: 'danger',
        iconName: 'alert',
        title: affectedCount > 0
          ? `Khóa ngay dù còn ${affectedCount} hội viên đang thuê Coach`
          : 'Khóa tài khoản Huấn luyện viên (COACH_LOCKED)',
        textHtml: 'Phiên đăng nhập Coach bị thu hồi ngay lập tức. Toàn bộ quan hệ đang hoạt động chuyển sang <code>PAUSED (COACH_LOCKED)</code>.',
      }),
      impactHtml: `<div class="impact-box">
        <div class="impact-row">
          <span class="impact-key">Hội viên bị ảnh hưởng</span>
          <span class="impact-val tabular">${affectedCount} hội viên${affectedNames.length ? ` (${esc(affectedNames.join(', '))})` : ''}</span>
        </div>
        <div class="impact-row">
          <span class="impact-key">Lịch tập tương lai bị hủy</span>
          <span class="impact-val tabular">${cancelledBookings} buổi (KHÔNG trừ buổi)</span>
        </div>
        <div class="impact-row">
          <span class="impact-key">Suất giữ chỗ 15 phút bị hủy</span>
          <span class="impact-val tabular">${cancelledHolds} suất giữ chỗ</span>
        </div>
        <div class="impact-divider"></div>
        <ul class="rule-list">
          <li><strong>Đóng băng gói Coach (D1):</strong> thời hạn gói Coach dừng từ thời điểm khóa, giữ nguyên số buổi còn lại.</li>
          <li><strong>Gói Gym vẫn chạy bình thường:</strong> không đóng băng hay tự gia hạn gói Gym.</li>
          <li>Hội viên được đưa vào hàng chờ <strong>Sự cố Coach</strong> để Chờ mở khóa, Chuyển Coach (D2) hoặc Hoàn mô phỏng (D3).</li>
        </ul>
      </div>`,
    };
  }

  const activeCoachName = preview?.currentCoachRelationship?.coachName
    || preview?.coachName
    || preview?.activeRelationship?.coachName
    || target?.coachName
    || null;
  const hasCoachRel = Boolean(
    activeCoachName
    || preview?.currentCoachRelationship
    || affectedCount > 0
    || preview?.hasActiveRelationship,
  );

  return {
    bannerHtml: renderBanner({
      kind: 'danger',
      iconName: 'lock',
      title: hasCoachRel
        ? `Tác động khóa Hội viên đang thuê Coach${activeCoachName ? ` (${activeCoachName})` : ''} — D4`
        : 'Khóa tài khoản Hội viên — Quy tắc D4 (MEMBER_LOCKED)',
      text: 'Khác với COACH_LOCKED: thời hạn gói Gym & gói Coach vẫn tiếp tục chạy và suất của Coach được giữ nguyên.',
    }),
    impactHtml: `<div class="impact-box">
      ${activeCoachName ? `<div class="impact-row"><span class="impact-key">Coach đang phụ trách</span><span class="impact-val">${esc(activeCoachName)}</span></div>` : ''}
      <div class="impact-row">
        <span class="impact-key">Lịch tập tương lai bị hủy</span>
        <span class="impact-val tabular">${cancelledBookings} buổi (KHÔNG trừ buổi)</span>
      </div>
      <div class="impact-row">
        <span class="impact-key">Suất giữ chỗ thanh toán 15p bị hủy</span>
        <span class="impact-val tabular">${cancelledHolds} suất giữ chỗ</span>
      </div>
      <div class="impact-divider"></div>
      <ul class="rule-list">
        <li><strong>Thu hồi phiên ngay</strong> và chặn nhắn tin mới tới tài khoản bị khóa (S5).</li>
        <li><strong>Ẩn hồ sơ sức khỏe khỏi Coach</strong> ngay lập tức; quan hệ chuyển <code>PAUSED (MEMBER_LOCKED)</code>.</li>
        <li><strong>Giữ nguyên suất Coach</strong> trong trần cứng 8 hội viên.</li>
        <li><strong>Đồng hồ gói Gym & gói Coach TIẾP TỤC CHẠY</strong> (không đóng băng).</li>
      </ul>
    </div>`,
  };
}

function buildDetailDrawerHtml(role, detail) {
  // EXPLICIT PRIVACY ALLOWLIST: NEVER read or display healthNotes, injuryNotes, weightKg,
  // bodyFatPercent, journal, messages, aiMessages, etc.
  const prof = detail.profile || detail;

  const directAvatarUrl = resolveAvatarUrl(detail.avatarUrl, detail.avatarMediaId);
  const thumbAvatarUrl = resolveAvatarUrl(detail.avatarThumbnailUrl || detail.avatarUrl, detail.avatarMediaId, { size: '120' });
  const avatarContent = thumbAvatarUrl
    ? `<img src="${esc(thumbAvatarUrl)}" alt="${esc(detail.fullName)}" class="meta-avatar-img" />`
    : `<span class="meta-avatar-text">${esc(initials(detail.fullName))}</span>`;

  const audits = Array.isArray(detail.recentLockHistory)
    ? detail.recentLockHistory
    : Array.isArray(detail.auditHistory)
      ? detail.auditHistory
      : Array.isArray(detail.lockHistory)
        ? detail.lockHistory
        : Array.isArray(detail.recentAudits)
          ? detail.recentAudits
          : [];

  const auditBlock = `<div class="member-drawer-section">
    <div class="member-drawer-section-head">
      <span class="member-drawer-section-title">
        <span class="member-sec-icon is-slate">${icon('shield', 14)}</span>
        <span>Lịch sử khóa / mở khóa gần đây</span>
      </span>
      <span class="field-hint tabular">${audits.length} bản ghi</span>
    </div>
    ${audits.length === 0
      ? '<div class="member-empty-inline"><span>Chưa có lịch sử khóa/mở khóa hoặc thay đổi quản trị.</span></div>'
      : `<div class="stack-12">${audits.slice(0, 8).map((entry) => `<div class="impact-box">
        <div class="impact-row">
          <span class="meta-badge ${entry.action === 'USER_DISABLED' ? 'meta-badge-danger' : 'meta-badge-success'}">${esc(entry.action)}</span>
          <span class="field-hint tabular">${formatDateTimeVN(entry.createdAt)}</span>
        </div>
        <div class="field-hint">${esc(entry.summary || entry.reason || entry.metadata?.reason || '—')}</div>
        ${entry.reason || entry.metadata?.reason ? `<div class="field-hint">Lý do: ${esc(entry.reason || entry.metadata.reason)}</div>` : ''}
      </div>`).join('')}</div>`}
  </div>`;

  if (role === 'COACH') {
    const identityRows = `
      <div class="impact-row" style="align-items:center;">
        <span class="impact-key">Ảnh đại diện</span>
        <span class="impact-val">
          <span class="meta-avatar meta-avatar-coach ${directAvatarUrl ? 'clickable-avatar' : ''}" style="width:40px; height:40px;" ${directAvatarUrl ? `data-view-avatar="${esc(directAvatarUrl)}" data-avatar-title="${esc(detail.fullName)}" title="Nhấp để xem ảnh phóng to"` : ''}>${avatarContent}</span>
        </span>
      </div>
      <div class="impact-row"><span class="impact-key">Mã Coach</span><span class="impact-val tabular">${esc(detail.accountCode || 'Chưa cấp mã')}</span></div>
      <div class="impact-row"><span class="impact-key">Họ và tên</span><span class="impact-val">${esc(detail.fullName)}</span></div>
      <div class="impact-row"><span class="impact-key">Email</span><span class="impact-val">${esc(detail.email)}</span></div>
      <div class="impact-row"><span class="impact-key">Số điện thoại</span><span class="impact-val tabular">${esc(detail.phone || 'Chưa cập nhật')}</span></div>
      <div class="impact-row"><span class="impact-key">Giới tính</span><span class="impact-val">${esc(genderLabel(detail.gender))}</span></div>
      <div class="impact-row"><span class="impact-key">Trạng thái</span><span class="impact-val">${statusBadge(detail.status)}</span></div>
      <div class="impact-row"><span class="impact-key">Ngày tạo</span><span class="impact-val tabular">${formatDateTimeVN(detail.createdAt)}</span></div>
      <div class="impact-row"><span class="impact-key">Đăng nhập gần nhất</span><span class="impact-val tabular">${detail.lastLoginAt ? formatDateTimeVN(detail.lastLoginAt) : 'Chưa ghi nhận đăng nhập'}</span></div>
      ${detail.disabledAt ? `<div class="impact-row"><span class="impact-key">Thời điểm khóa</span><span class="impact-val tabular">${formatDateTimeVN(detail.disabledAt)}</span></div>` : ''}
      ${detail.disabledReason ? `<div class="impact-row"><span class="impact-key">Lý do khóa</span><span class="impact-val">${esc(detail.disabledReason)}</span></div>` : ''}
    `;
    const usedSlots = Number(detail.usedSlots ?? detail.operationalSummary?.usedSlots ?? 0);
    const activeRels = Number(detail.activeRelationshipsCount ?? detail.operationalSummary?.activeRelationshipsCount ?? 0);
    const openHolds = Number(detail.openHoldCount ?? detail.operationalSummary?.openHoldCount ?? 0);
    const scheduleConfigured = detail.scheduleConfigured ?? detail.operationalSummary?.scheduleConfigured;
    const specialties = Array.isArray(prof.specialties) ? prof.specialties : [];
    const expYears = Number(prof.experienceYears ?? 0);
    const opsBlock = `<div class="impact-box">
      <div class="impact-row"><span class="impact-key">Trần suất học viên</span><span class="impact-val"><span class="meta-badge meta-badge-info tabular">Trần cứng 8 hội viên / Coach</span></span></div>
      <div class="impact-row"><span class="impact-key">Suất đang chiếm</span><span class="impact-val tabular">${usedSlots} / 8 suất</span></div>
      <div class="impact-row"><span class="impact-key">Quan hệ đang hoạt động</span><span class="impact-val tabular">${activeRels}</span></div>
      <div class="impact-row"><span class="impact-key">Suất giữ chỗ 15 phút</span><span class="impact-val tabular">${openHolds}</span></div>
      <div class="impact-row"><span class="impact-key">Lịch tuần cố định</span><span class="impact-val">${scheduleConfigured === true ? statusBadge('ACTIVE', 'Đã cấu hình') : scheduleConfigured === false ? statusBadge('HIDDEN', 'Chưa cấu hình') : '—'}</span></div>
      <div class="impact-divider"></div>
      <div style="font-size:11px; font-weight:700; text-transform:uppercase; letter-spacing:0.5px; color:var(--meta-accent,#FF5E36); margin-bottom:8px;">Hồ sơ chuyên môn Coach (CSDL)</div>
      <div class="impact-row"><span class="impact-key">Kinh nghiệm</span><span class="impact-val tabular">${expYears} năm</span></div>
      <div class="impact-row"><span class="impact-key">Chuyên môn</span><span class="impact-val">${specialties.length ? esc(specialties.join(', ')) : 'Chưa cập nhật'}</span></div>
      <div class="impact-row"><span class="impact-key">Bằng cấp / Chứng chỉ</span><span class="impact-val">${prof.qualifications ? esc(prof.qualifications) : 'Chưa cập nhật'}</span></div>
      <div class="impact-row"><span class="impact-key">Lịch trực / Khả dụng</span><span class="impact-val">${prof.availabilityNote ? esc(prof.availabilityNote) : 'Chưa cập nhật'}</span></div>
      <div class="impact-row"><span class="impact-key">Giới thiệu</span><span class="impact-val">${prof.biography ? esc(prof.biography) : 'Chưa cập nhật'}</span></div>
    </div>`;
    return `<div class="stack-16"><div class="impact-box">${identityRows}</div>${opsBlock}${auditBlock}</div>`;
  }

  // Redesigned 6-block Member Detail Drawer
  const membership = detail.currentMembership || detail.activeMembership || detail.gymMembership || null;
  const scheduled = detail.scheduledMembership || null;
  const rel = detail.currentCoachRelationship || detail.coachRelationship || detail.activeRelationship || null;
  const coachEnt = detail.currentCoachEntitlement || null;
  const face = detail.faceId || { enrolled: Boolean(detail.faceIdEnrolled), updatedAt: detail.faceIdUpdatedAt || null };
  const checkins = detail.checkins || { totalCount: Number(detail.checkinCount ?? 0), last30DaysCount: 0, lastCheckinAt: detail.lastCheckinAt || null, recent: [] };
  const payments = detail.paymentsSummary || { totalSpent: 0, successfulCount: 0, recent: [] };
  const loyalty = detail.loyalty || {
    availablePoints: Number(detail.loyaltyPoints ?? 0),
    tierPoints: Number(detail.loyaltyTierPoints ?? 0),
    tierCode: detail.loyaltyTierCode || 'BRONZE',
    tierName: detail.loyaltyTierName || 'Đồng',
    activeVoucherCount: 0,
  };
  const canUpdateFace = detail.status === 'ACTIVE' && getCurrentUser()?.role === 'ADMIN';
  const canRenewAtDesk = hasPermission('payments:frontdesk');
  const canEditUser = hasPermission('users:update');
  const formattedPoints = new Intl.NumberFormat('vi-VN').format(Number(loyalty.availablePoints ?? 0));

  const heroHtml = `<div class="member-drawer-hero">
    <div class="member-drawer-hero-top">
      <div class="member-drawer-avatar-wrap">
        <span class="meta-avatar member-drawer-avatar ${directAvatarUrl ? 'clickable-avatar' : ''}" ${directAvatarUrl ? `data-view-avatar="${esc(directAvatarUrl)}" data-avatar-title="${esc(detail.fullName)}" title="Nhấp để xem ảnh phóng to"` : ''}>${avatarContent}</span>
        <span class="member-avatar-dot ${detail.status === 'ACTIVE' ? 'is-online' : 'is-locked'}" aria-hidden="true"></span>
      </div>
      <div class="member-drawer-hero-info">
        <div class="member-drawer-hero-name-row">
          <h3 class="member-drawer-name">${esc(detail.fullName)}</h3>
          ${statusBadge(detail.status)}
        </div>
        <div class="member-drawer-hero-sub">${esc(detail.email)}${detail.phone ? ` · <span class="tabular">${esc(detail.phone)}</span>` : ''}</div>
        <div class="member-drawer-hero-meta">
          <span class="member-code-chip tabular">${esc(detail.accountCode || 'Chưa cấp mã')}</span>
          ${detail.accountCode ? `<button type="button" class="btn btn-ghost btn-xs" data-copy-code="${esc(detail.accountCode)}" title="Sao chép mã hội viên">${icon('copy', 13)} Sao chép</button>` : ''}
          ${formatLoyaltyTierBadge(loyalty.tierCode, loyalty.tierName)}
        </div>
      </div>
    </div>
    <div class="member-drawer-quick-actions">
      ${canRenewAtDesk ? `<a href="#/admin/payments?renewMemberId=${encodeURIComponent(detail.id)}" class="btn btn-primary btn-sm" data-drawer-renew>${icon('receipt', 15)} Mua / Gia hạn tại quầy</a>` : ''}
      ${canEditUser ? `<button type="button" class="btn btn-graphite btn-sm" data-drawer-edit>${icon('edit', 15)} Sửa thông tin</button>` : ''}
      ${canUpdateFace ? `<button type="button" class="btn btn-ghost btn-sm" data-update-face-template>${icon('camera', 15)} Cập nhật Face ID</button>` : ''}
    </div>
  </div>`;

  const metricsHtml = `<div class="member-drawer-metrics">
    <div class="member-metric-box is-coral">
      <div class="member-metric-head">
        <span class="member-metric-label">Meta Points</span>
        <span class="member-metric-icon is-coral">${icon('star', 14)}</span>
      </div>
      <strong class="member-metric-value tabular">${formattedPoints}</strong>
      <span class="member-metric-sub tabular">${Number(loyalty.activeVoucherCount ?? 0)} voucher khả dụng</span>
    </div>
    <div class="member-metric-box is-emerald">
      <div class="member-metric-head">
        <span class="member-metric-label">Lượt check-in</span>
        <span class="member-metric-icon is-emerald">${icon('checkDouble', 14)}</span>
      </div>
      <strong class="member-metric-value tabular">${Number(checkins.totalCount ?? 0)}</strong>
      <span class="member-metric-sub tabular">${Number(checkins.last30DaysCount ?? 0)} lượt / 30 ngày</span>
    </div>
    <div class="member-metric-box is-sky">
      <div class="member-metric-head">
        <span class="member-metric-label">Tổng chi tiêu</span>
        <span class="member-metric-icon is-sky">${icon('receipt', 14)}</span>
      </div>
      <strong class="member-metric-value tabular">${vnd(payments.totalSpent ?? 0)}</strong>
      <span class="member-metric-sub tabular">${Number(payments.successfulCount ?? 0)} đơn thành công</span>
    </div>
  </div>`;

  const gymBlock = `<div class="member-drawer-section">
    <div class="member-drawer-section-head">
      <span class="member-drawer-section-title">
        <span class="member-sec-icon is-coral">${icon('card', 14)}</span>
        <span>Gói Gym &amp; Gói nối tiếp</span>
      </span>
      ${membership ? formatDaysRemainingPill(membership.daysRemaining) : '<span class="meta-badge meta-badge-muted">Chưa có gói</span>'}
    </div>
    ${membership || detail.activeMembershipEndDate ? `<div class="member-card-box stack-8">
      <div class="impact-row">
        <span class="impact-key">Gói Gym hiện hành</span>
        <span class="impact-val">${membership
          ? `<strong>${esc(membership.planName || 'Gói Gym')}</strong> · ${statusBadge(membership.status || 'ACTIVE')}`
          : `Hiệu lực đến ${formatDateVN(detail.activeMembershipEndDate)}`}</span>
      </div>
      ${membership?.endDate ? `<div class="impact-row"><span class="impact-key">Hiệu lực (VN)</span><span class="impact-val tabular">${formatDateVN(membership.startDate)} → ${formatDateVN(membership.endDate)}</span></div>` : ''}
      ${scheduled ? `<div class="impact-divider"></div>
        <div class="impact-row">
          <span class="impact-key">Gói xếp lịch nối tiếp</span>
          <span class="impact-val"><strong>${esc(scheduled.planName || 'Gói Gym')}</strong> · ${statusBadge('SCHEDULED')}</span>
        </div>
        <div class="impact-row"><span class="impact-key">Thời hạn nối tiếp</span><span class="impact-val tabular">${formatDateVN(scheduled.startDate)} → ${formatDateVN(scheduled.endDate)}</span></div>` : ''}
    </div>` : `<div class="member-empty-inline">
      <span>Hội viên chưa có gói Gym đang hiệu lực.</span>
      ${canRenewAtDesk ? `<a href="#/admin/payments?renewMemberId=${encodeURIComponent(detail.id)}" class="member-inline-cta" data-drawer-renew>Thu tiền gói ngay →</a>` : ''}
    </div>`}
  </div>`;

  const recentVisits = Array.isArray(checkins.recent) ? checkins.recent : [];
  const faceAndVisitsBlock = `<div class="member-drawer-section">
    <div class="member-drawer-section-head">
      <span class="member-drawer-section-title">
        <span class="member-sec-icon is-emerald">${icon('camera', 14)}</span>
        <span>Face ID &amp; Lịch sử check-in</span>
      </span>
      ${face.enrolled ? '<span class="meta-badge meta-badge-success">Đã đăng ký Face ID</span>' : '<span class="meta-badge meta-badge-muted">Chưa có mẫu Face ID</span>'}
    </div>
    <div class="member-card-box stack-8">
      <div class="member-kv-grid">
        <div class="member-kv-item">
          <span class="member-kv-label">Cập nhật mẫu gần nhất</span>
          <strong class="member-kv-val tabular">${face.updatedAt ? formatDateTimeVN(face.updatedAt) : 'Chưa đăng ký'}</strong>
        </div>
        <div class="member-kv-item">
          <span class="member-kv-label">Lần check-in gần nhất</span>
          <strong class="member-kv-val tabular">${checkins.lastCheckinAt ? formatDateTimeVN(checkins.lastCheckinAt) : 'Chưa ghi nhận'}</strong>
        </div>
      </div>
      ${recentVisits.length > 0 ? `<div class="impact-divider"></div>
        <div class="member-drawer-subhead">5 lượt đến gần nhất</div>
        <ul class="member-mini-list">
          ${recentVisits.map((v) => `<li class="member-mini-list-item">
            <span class="tabular"><strong>${formatDateTimeVN(v.checkedInAt)}</strong></span>
            <span class="field-hint">${esc(v.gymName || 'Meta Gym')}</span>
          </li>`).join('')}
        </ul>` : ''}
    </div>
  </div>`;

  const recentPayments = Array.isArray(payments.recent) ? payments.recent : [];
  const paymentsBlock = `<div class="member-drawer-section">
    <div class="member-drawer-section-head">
      <span class="member-drawer-section-title">
        <span class="member-sec-icon is-sky">${icon('receipt', 14)}</span>
        <span>Giao dịch gần nhất</span>
      </span>
      <span class="field-hint tabular">${recentPayments.length} giao dịch</span>
    </div>
    ${recentPayments.length === 0
      ? '<div class="member-empty-inline"><span>Chưa có lịch sử giao dịch nào.</span></div>'
      : `<div class="member-card-box">
        <ul class="member-mini-list">
          ${recentPayments.map((p) => `<li class="member-mini-list-item is-payment">
            <div class="member-mini-list-main">
              <strong>${esc(p.planName || 'Gói tập')}</strong>
              <span class="field-hint tabular">${esc(p.transactionCode || '—')} · ${esc(formatPaymentMethodVN(p.method))} · ${formatDateTimeVN(p.confirmedAt || p.createdAt)}</span>
            </div>
            <div class="member-mini-list-right">
              <strong class="tabular">${vnd(p.amount)}</strong>
              ${statusBadge(p.status)}
            </div>
          </li>`).join('')}
        </ul>
      </div>`}
  </div>`;

  const coachBlock = `<div class="member-drawer-section">
    <div class="member-drawer-section-head">
      <span class="member-drawer-section-title">
        <span class="member-sec-icon is-gold">${icon('award', 14)}</span>
        <span>Gói Coach &amp; Quan hệ Coach</span>
      </span>
    </div>
    <div class="member-card-box stack-8">
      <div class="impact-row">
        <span class="impact-key">Coach phụ trách</span>
        <span class="impact-val">${rel ? `<strong>${esc(rel.coachName || 'Coach')}</strong> · ${relationshipStatusBadge(rel)}` : extractMemberCoachBadge(detail)}</span>
      </div>
      ${coachEnt ? `<div class="impact-divider"></div>
        <div class="impact-row">
          <span class="impact-key">Gói Coach hiện hành</span>
          <span class="impact-val"><strong>${esc(coachEnt.planName || 'Gói Coach')}</strong> · ${statusBadge(coachEnt.status)}</span>
        </div>
        <div class="impact-row">
          <span class="impact-key">Số buổi còn lại</span>
          <span class="impact-val tabular"><strong>${Number(coachEnt.remainingSessions ?? 0)} / ${Number(coachEnt.totalSessions ?? 0)} buổi</strong></span>
        </div>
        ${coachEnt.endsOn ? `<div class="impact-row"><span class="impact-key">Hạn gói Coach</span><span class="impact-val tabular">${formatDateVN(coachEnt.startsOn)} → ${formatDateVN(coachEnt.endsOn)}</span></div>` : ''}` : ''}
    </div>
  </div>`;

  const contactBlock = `<div class="member-drawer-section">
    <div class="member-drawer-section-head">
      <span class="member-drawer-section-title">
        <span class="member-sec-icon is-slate">${icon('user', 14)}</span>
        <span>Thông tin liên hệ &amp; Tài khoản</span>
      </span>
    </div>
    <div class="member-card-box">
      <div class="member-kv-grid">
        <div class="member-kv-item">
          <span class="member-kv-label">Email đăng nhập</span>
          <strong class="member-kv-val">${esc(detail.email)}</strong>
        </div>
        <div class="member-kv-item">
          <span class="member-kv-label">Số điện thoại</span>
          <strong class="member-kv-val tabular">${esc(detail.phone || 'Chưa cập nhật')}</strong>
        </div>
        <div class="member-kv-item">
          <span class="member-kv-label">Giới tính</span>
          <strong class="member-kv-val">${esc(genderLabel(detail.gender))}</strong>
        </div>
        <div class="member-kv-item">
          <span class="member-kv-label">Ngày tạo tài khoản</span>
          <strong class="member-kv-val tabular">${formatDateTimeVN(detail.createdAt)}</strong>
        </div>
        <div class="member-kv-item">
          <span class="member-kv-label">Đăng nhập gần nhất</span>
          <strong class="member-kv-val tabular">${detail.lastLoginAt ? formatDateTimeVN(detail.lastLoginAt) : 'Chưa ghi nhận đăng nhập'}</strong>
        </div>
        <div class="member-kv-item">
          <span class="member-kv-label">Trạng thái tài khoản</span>
          <div class="mt-1">${statusBadge(detail.status)}</div>
        </div>
      </div>
      ${detail.disabledAt ? `<div class="impact-divider"></div><div class="impact-row"><span class="impact-key">Thời điểm khóa</span><span class="impact-val tabular">${formatDateTimeVN(detail.disabledAt)}</span></div>` : ''}
      ${detail.disabledReason ? `<div class="impact-row"><span class="impact-key">Lý do khóa</span><span class="impact-val">${esc(detail.disabledReason)}</span></div>` : ''}
    </div>
  </div>`;

  return `<div class="stack-16">
    ${heroHtml}
    ${metricsHtml}
    ${gymBlock}
    ${faceAndVisitsBlock}
    ${paymentsBlock}
    ${coachBlock}
    ${contactBlock}
    ${auditBlock}
  </div>`;
}

function renderStatusSwitch(row) {
  const isActive = row.status === 'ACTIVE';
  const canLock = hasPermission('users:lock');
  const label = isActive ? 'Đang hoạt động' : 'Bị khóa';
  const title = !canLock
    ? NO_PERMISSION_REASON
    : (isActive ? 'Đang hoạt động · Bấm để khóa tài khoản' : 'Bị khóa · Bấm để mở khóa tài khoản');

  return `<button type="button" role="switch" aria-checked="${isActive}" class="meta-switch-btn toggle${isActive ? ' is-on' : ''}" data-id="${esc(row.id)}" data-status="${esc(row.status)}" aria-label="${label}" title="${esc(title)}"${!canLock ? ' disabled aria-disabled="true" data-perm-disabled="1"' : ''}>
    <span class="meta-switch-track" aria-hidden="true"><span class="meta-switch-thumb"></span></span>
    <span>${label}</span>
  </button>`;
}

export async function renderAccountsPage({ root, role = 'MEMBER', params, shell }) {
  const activeRole = role === 'COACH' ? 'COACH' : 'MEMBER';
  const section = activeRole === 'COACH' ? 'coaches' : 'members';
  const rawTab = String(params?.get('tab') || '').toLowerCase();
  const memberTab = activeRole === 'MEMBER' && (rawTab === 'memberships' || rawTab === 'entitlements')
    ? 'memberships'
    : 'list';

  const memberTabsHtml = activeRole === 'MEMBER'
    ? `<div class="member-page-tabs" role="tablist" aria-label="Phân mục quản lý Hội viên">
      <a href="#/admin/members" class="member-tab-link${memberTab === 'list' ? ' is-active' : ''}" role="tab" aria-selected="${memberTab === 'list'}">
        ${icon('users', 16)} <span>Danh sách hội viên</span>
      </a>
      <a href="#/admin/members?tab=memberships" class="member-tab-link${memberTab === 'memberships' ? ' is-active' : ''}" role="tab" aria-selected="${memberTab === 'memberships'}">
        ${icon('card', 16)} <span>Gói Gym &amp; Gia hạn</span>
      </a>
    </div>`
    : '';

  const openCreateMemberModalShared = (onCreated) => {
    openModal({
      title: 'Thêm hội viên mới tại quầy',
      subtitle: 'Tạo tài khoản Hội viên trực tiếp vào hệ thống — sẵn sàng thu tiền gói Gym ngay',
      bodyHtml: `<form id="create-member-form" novalidate>
        <div class="meta-modal-body">
          <div class="field">
            <label class="field-label" for="cm-fullName">Họ và tên <span class="text-danger">*</span></label>
            <input id="cm-fullName" class="form-control" name="fullName" required minlength="2" maxlength="120" placeholder="Ví dụ: Nguyễn Minh Anh" />
          </div>
          <div class="field">
            <label class="field-label" for="cm-email">Email đăng nhập <span class="text-danger">*</span></label>
            <input id="cm-email" class="form-control" name="email" type="email" required placeholder="member@metagym.vn" />
          </div>
          <div class="grid-2">
            <div class="field">
              <label class="field-label" for="cm-phone">Số điện thoại</label>
              <input id="cm-phone" class="form-control tabular" name="phone" type="tel" maxlength="20" placeholder="0901234567" />
            </div>
            <div class="field">
              <label class="field-label" for="cm-gender">Giới tính</label>
              <select id="cm-gender" class="form-select" name="gender">
                <option value="">Chưa cập nhật</option>
                <option value="MALE">Nam</option>
                <option value="FEMALE">Nữ</option>
                <option value="OTHER">Khác</option>
                <option value="PREFER_NOT_TO_SAY">Không muốn tiết lộ</option>
              </select>
            </div>
          </div>
          <div class="field">
            <label class="field-label" for="cm-password">Mật khẩu ban đầu <span class="field-hint">(để trống để hệ thống tự sinh)</span></label>
            <input id="cm-password" class="form-control" name="password" type="password" minlength="8" placeholder="Tối thiểu 8 ký tự gồm chữ hoa, thường và số" />
            <span class="field-hint">Hội viên có thể dùng email &amp; mật khẩu này đăng nhập ngay trên ứng dụng Meta Gym.</span>
          </div>
        </div>
        <div class="meta-modal-footer">
          <button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
          <button type="submit" class="btn btn-primary" data-modal-submit>${icon('plus', 16)} Tạo hội viên</button>
        </div>
      </form>`,
      onMount(ctrl) {
        const form = ctrl.dialog.querySelector('#create-member-form');
        form.onsubmit = async (event) => {
          event.preventDefault();
          ctrl.showError('');
          const nameCheck = validateAccountFullName(form.querySelector('[name="fullName"]')?.value);
          const emailCheck = validateAccountEmail(form.querySelector('[name="email"]')?.value);
          const phoneCheck = validateAccountPhone(form.querySelector('[name="phone"]')?.value);
          const genderRaw = form.querySelector('[name="gender"]')?.value || '';
          const password = form.querySelector('[name="password"]')?.value || '';

          if (!nameCheck.valid) { ctrl.showError(nameCheck.error); return; }
          if (!emailCheck.valid) { ctrl.showError(emailCheck.error); return; }
          if (!phoneCheck.valid) { ctrl.showError(phoneCheck.error); return; }
          if (password && (password.length < 8 || !/[a-z]/.test(password) || !/[A-Z]/.test(password) || !/[0-9]/.test(password))) {
            ctrl.showError('Mật khẩu cần ít nhất 8 ký tự gồm chữ hoa, chữ thường và chữ số.');
            return;
          }

          const payload = {
            fullName: nameCheck.value,
            email: emailCheck.value,
            ...(phoneCheck.value ? { phone: phoneCheck.value } : {}),
            ...(genderRaw ? { gender: genderRaw } : {}),
            ...(password ? { password } : {}),
          };

          ctrl.setBusy(true);
          try {
            const res = await api('/admin/members', 'POST', payload);
            ctrl.close();
            if (typeof onCreated === 'function') await onCreated(res?.data);
            const created = res?.data;
            const tempPw = res?.temporaryPassword;
            toast(`Đã tạo tài khoản hội viên ${created?.fullName || nameCheck.value}.`, 'success');
            if (tempPw && created?.id) {
              openModal({
                title: 'Tạo hội viên thành công',
                subtitle: 'Gửi mật khẩu tạm cho hội viên hoặc chuyển ngay sang Thu tại quầy để kích hoạt gói tập',
                bodyHtml: `<div class="meta-modal-body stack-12">
                  <div class="impact-box">
                    <div class="impact-row"><span class="impact-key">Hội viên</span><span class="impact-val"><strong>${esc(created.fullName)}</strong></span></div>
                    <div class="impact-row"><span class="impact-key">Mã hội viên</span><span class="impact-val tabular">${esc(created.accountCode || '—')}</span></div>
                    <div class="impact-row"><span class="impact-key">Email đăng nhập</span><span class="impact-val">${esc(created.email)}</span></div>
                    <div class="impact-row"><span class="impact-key">Mật khẩu tạm</span><span class="impact-val"><code class="tabular">${esc(tempPw)}</code></span></div>
                  </div>
                </div>`,
                footerHtml: `<button type="button" class="btn btn-ghost" data-close-modal>Đóng</button>
                  <button type="button" class="btn btn-graphite" id="cm-copy-pw">${icon('copy', 15)} Sao chép mật khẩu</button>
                  <a href="#/admin/payments?renewMemberId=${encodeURIComponent(created.id)}" class="btn btn-primary" data-close-modal>${icon('receipt', 15)} Thu tiền gói ngay</a>`,
                onMount(doneCtrl) {
                  const copyBtn = doneCtrl.dialog.querySelector('#cm-copy-pw');
                  if (copyBtn) {
                    copyBtn.onclick = async () => {
                      await globalThis.navigator?.clipboard?.writeText?.(tempPw).catch(() => {});
                      toast('Đã sao chép mật khẩu tạm.', 'success');
                    };
                  }
                },
              });
            }
          } catch (error) {
            ctrl.setBusy(false);
            ctrl.showError(error.message);
          }
        };
      },
    });
  };

  if (activeRole === 'MEMBER' && memberTab === 'memberships') {
    const entParams = new URLSearchParams(params || undefined);
    entParams.set('tab', 'entitlements');
    const createBtnHtml = `<button type="button" class="btn btn-primary" id="create-member">${icon('plus', 16)} Thêm hội viên</button>`;
    return renderPlansPage({
      root,
      params: entParams,
      shell,
      hostSection: 'members',
      topTabsHtml: memberTabsHtml,
      topbarActionsOverride: createBtnHtml,
      urlTabValue: 'memberships',
      onTopbarMount: (mountedRoot) => {
        const btn = mountedRoot.querySelector('#create-member');
        if (btn) btn.onclick = () => openCreateMemberModalShared();
      },
    });
  }

  const state = {
    page: Math.max(1, Number(params?.get('page')) || 1),
    pageSize: Math.max(1, Number(params?.get('pageSize')) || 10),
    statusFilter: params?.get('status') || '',
    search: params?.get('search') || '',
    hasGym: params?.get('hasGym') === '1',
    hasCoach: params?.get('hasCoach') === '1',
    hasFaceId: params?.get('hasFaceId') || '',
    hasAvailableSlots: params?.get('hasAvailableSlots') === '1',
    fromDate: params?.get('from') || '',
    toDate: params?.get('to') || '',
  };

  const computeHasFilter = () => Boolean(
    state.search
    || state.statusFilter
    || state.hasGym
    || state.hasCoach
    || state.hasFaceId
    || state.hasAvailableSlots
    || state.fromDate
    || state.toDate,
  );

  const activeFilterCount = [state.hasGym, state.hasCoach, state.hasFaceId, state.hasAvailableSlots, state.fromDate || state.toDate].filter(Boolean).length;
  const mobileExtraCount = [state.statusFilter, state.hasGym, state.hasCoach, state.hasFaceId, state.hasAvailableSlots, state.fromDate || state.toDate].filter(Boolean).length;

  const filterHtml = `<form class="filter-bar" id="acc-filter-form">
    <input type="search" id="acc-search" class="form-control filter-grow" placeholder="Tìm theo mã, họ tên, email hoặc số điện thoại…" value="${esc(state.search)}" aria-label="Tìm kiếm tài khoản" />
    <div class="desktop-filters" style="display:contents">
      <select id="acc-status" class="form-select filter-fixed" aria-label="Lọc trạng thái tài khoản">
        <option value="" ${!state.statusFilter ? 'selected' : ''}>Tất cả trạng thái</option>
        <option value="ACTIVE" ${state.statusFilter === 'ACTIVE' ? 'selected' : ''}>Đang hoạt động (ACTIVE)</option>
        <option value="DISABLED" ${state.statusFilter === 'DISABLED' ? 'selected' : ''}>Bị khóa (DISABLED)</option>
      </select>
    </div>
    <button type="button" class="btn btn-graphite btn-sm filter-trigger-btn" id="acc-filter-btn" aria-label="Mở bộ lọc nâng cao" title="Bộ lọc">
      ${icon('filter', 16)} <span>Bộ lọc</span><span class="mobile-filter-count tabular" id="acc-filter-badge"${activeFilterCount > 0 || mobileExtraCount > 0 ? '' : ' hidden'}>${activeFilterCount > 0 ? activeFilterCount : mobileExtraCount}</span>
    </button>
    <button type="button" class="btn btn-ghost btn-sm desktop-filters" id="acc-clear-filters"${computeHasFilter() ? '' : ' hidden'}>Xóa bộ lọc</button>
    <button type="button" class="btn btn-graphite btn-sm" id="acc-export-excel" disabled>
      ${icon('download', 16)} <span id="acc-export-label">Xuất Excel</span>
    </button>
  </form>`;

  shell({
    section,
    topbarActionsHtml: activeRole === 'COACH'
      ? `<button type="button" class="btn btn-primary" id="create">${icon('plus', 16)} Tạo Coach</button>`
      : `<button type="button" class="btn btn-primary" id="create-member">${icon('plus', 16)} Thêm hội viên</button>`,
    contentHtml: `<div class="stack-20">${memberTabsHtml}${filterHtml}<div id="acc-table-region">${renderTableSkeleton(6)}</div></div>`,
  });

  let currentRows = [];
  let requestSeq = 0;
  let activeController = null;

  const getSelectedIdsRef = { fn: () => [] };

  const syncFilterControls = () => {
    const clearBtn = root.querySelector('#acc-clear-filters');
    if (clearBtn) clearBtn.hidden = !computeHasFilter();
    const statusEl = root.querySelector('#acc-status');
    if (statusEl && statusEl.value !== state.statusFilter) statusEl.value = state.statusFilter;
    const badgeEl = root.querySelector('#acc-filter-badge');
    if (badgeEl) {
      const desktopCount = [state.hasGym, state.hasCoach, state.hasFaceId, state.hasAvailableSlots, state.fromDate || state.toDate].filter(Boolean).length;
      const allCount = [state.statusFilter, state.hasGym, state.hasCoach, state.hasFaceId, state.hasAvailableSlots, state.fromDate || state.toDate].filter(Boolean).length;
      const count = desktopCount || allCount;
      badgeEl.hidden = count === 0;
      badgeEl.textContent = count > 0 ? String(count) : '';
    }
  };

  const renderPersonCell = (row, isCoach = false) => {
    const directAvatarUrl = resolveAvatarUrl(row.avatarUrl, row.avatarMediaId);
    const thumbAvatarUrl = resolveAvatarUrl(row.avatarThumbnailUrl || row.avatarUrl, row.avatarMediaId, { size: '120' });
    const avatarContent = thumbAvatarUrl
      ? `<img src="${esc(thumbAvatarUrl)}" alt="${esc(row.fullName)}" class="meta-avatar-img" onerror="this.remove();" />`
      : esc(initials(row.fullName));
    return `<div class="person-cell">
      <span class="meta-avatar ${isCoach ? 'meta-avatar-coach' : ''} ${directAvatarUrl ? 'clickable-avatar' : ''}" ${directAvatarUrl ? `data-view-avatar="${esc(directAvatarUrl)}" data-avatar-title="${esc(row.fullName)}" title="Nhấp để xem ảnh phóng to"` : ''}>${avatarContent}</span>
      <div>
        <span class="person-name">${esc(row.fullName)}</span>
        <span class="person-sub tabular">${esc(row.accountCode || 'Chưa cấp mã')}</span>
        <span class="person-sub">${esc(row.email)}</span>
      </div>
    </div>`;
  };

  const columns = activeRole === 'COACH' ? [
      {
        label: 'Huấn luyện viên',
        render: (row) => renderPersonCell(row, true),
      },
      {
        label: 'Liên hệ',
        render: (row) => `<span class="tabular">${esc(row.phone || 'Chưa cập nhật')}</span>`,
      },
      {
        label: 'Suất học viên (Trần 8)',
        render: (row) => seatMeterHtml(row.usedSlots ?? 0, 8, row.openHoldCount ?? 0),
      },
      {
        label: 'Trạng thái',
        render: (row) => `${renderStatusSwitch(row)}${row.status === 'DISABLED' && row.disabledReason ? `<div class="field-hint">Lý do: ${esc(row.disabledReason)}</div>` : ''}`,
      },
      {
        label: 'Thao tác',
        align: 'right',
        render: (row) => `<div class="cell-actions">
          ${renderActionButton({ iconName: 'eye', label: 'Chi tiết', className: 'detail', permission: 'users:read', attrs: `data-id="${esc(row.id)}"` })}
          ${renderActionButton({ iconName: 'edit', label: 'Sửa', className: 'edit', permission: 'users:update', attrs: `data-id="${esc(row.id)}"` })}
          ${renderActionButton({ iconName: 'key', label: 'Đặt lại mật khẩu', className: 'reset', permission: 'users:reset_password', attrs: `data-id="${esc(row.id)}"` })}
        </div>`,
      },
    ] : [
      {
        label: 'Hội viên',
        render: (row) => `${renderPersonCell(row, false)}${row.phone ? `<div class="member-phone-sub tabular">${esc(row.phone)}</div>` : ''}`,
      },
      {
        label: 'Gói Gym & Hạn',
        render: (row) => extractMemberGymBadge(row),
      },
      {
        label: 'Face ID & Check-in',
        render: (row) => extractMemberFaceAndCheckinCell(row),
      },
      {
        label: 'Meta Points & Coach',
        render: (row) => extractMemberPointsAndCoachCell(row),
      },
      {
        label: 'Trạng thái',
        render: (row) => `${renderStatusSwitch(row)}${row.status === 'DISABLED' && row.disabledReason ? `<div class="field-hint">Lý do: ${esc(row.disabledReason)}</div>` : ''}`,
      },
      {
        label: 'Thao tác',
        align: 'right',
        render: (row) => `<div class="cell-actions">
          ${renderActionButton({ iconName: 'eye', label: 'Chi tiết', className: 'detail', permission: 'users:read', attrs: `data-id="${esc(row.id)}"` })}
          ${hasPermission('payments:frontdesk') ? renderActionButton({ iconName: 'receipt', label: 'Mua / Gia hạn tại quầy', className: 'renew-member', permission: 'payments:frontdesk', attrs: `data-id="${esc(row.id)}"` }) : ''}
          ${renderActionButton({ iconName: 'edit', label: 'Sửa', className: 'edit', permission: 'users:update', attrs: `data-id="${esc(row.id)}"` })}
          ${renderActionButton({ iconName: 'key', label: 'Đặt lại mật khẩu', className: 'reset', permission: 'users:reset_password', attrs: `data-id="${esc(row.id)}"` })}
        </div>`,
      },
    ];

    const buildTableHtml = (rows, pagination) => {
      const emptyHtml = computeHasFilter()
        ? renderFilterEmptyState({ resetId: 'acc-filter-reset' })
        : renderEmptyState({
          iconName: 'users',
          title: activeRole === 'COACH' ? 'Chưa có Huấn luyện viên nào' : 'Chưa có Hội viên nào',
          description: activeRole === 'COACH'
            ? 'Tạo tài khoản Coach mới với giới hạn trần cứng 8 hội viên / Coach.'
            : 'Hội viên đăng ký mới trên ứng dụng sẽ hiển thị tại đây.',
          ctaLabel: activeRole === 'COACH' ? 'Tạo Coach' : '',
          ctaId: 'create-empty',
        });

      return renderDataTable({
        columns,
        rows,
        selectable: true,
        emptyHtml,
        paginationHtml: renderPagination({
          ...pagination,
          prefix: 'acc',
          summaryNote: activeRole === 'COACH' ? 'Trần cứng 8 hội viên / Coach' : '',
        }),
        ariaLabel: activeRole === 'COACH' ? 'Danh sách Huấn luyện viên' : 'Danh sách Hội viên',
      });
    };

    const reloadWith = async (patch = {}) => {
      const nextSearch = patch.search !== undefined
        ? patch.search
        : (root.querySelector('#acc-search')?.value?.trim() || '');
      const nextStatus = patch.status !== undefined
        ? patch.status
        : (root.querySelector('#acc-status')?.value ?? state.statusFilter);
      const nextGym = patch.hasGym !== undefined ? patch.hasGym : state.hasGym;
      const nextCoach = patch.hasCoach !== undefined ? patch.hasCoach : state.hasCoach;
      const nextFaceId = patch.hasFaceId !== undefined ? patch.hasFaceId : state.hasFaceId;
      const nextSlots = patch.hasAvailableSlots !== undefined ? patch.hasAvailableSlots : state.hasAvailableSlots;
      const nextFrom = patch.from !== undefined ? patch.from : state.fromDate;
      const nextTo = patch.to !== undefined ? patch.to : state.toDate;
      const nextPage = patch.page !== undefined ? patch.page : state.page;
      const nextPageSize = patch.pageSize !== undefined ? patch.pageSize : state.pageSize;

      state.search = nextSearch;
      state.statusFilter = nextStatus;
      state.hasGym = nextGym;
      state.hasCoach = nextCoach;
      state.hasFaceId = nextFaceId;
      state.hasAvailableSlots = nextSlots;
      state.fromDate = nextFrom;
      state.toDate = nextTo;
      state.page = nextPage;
      state.pageSize = nextPageSize;

      if (patch.search !== undefined) {
        const searchEl = root.querySelector('#acc-search');
        if (searchEl && searchEl.value !== nextSearch) searchEl.value = nextSearch;
      }

      syncFilterControls();

      updateQuery({
        search: nextSearch || null,
        status: nextStatus || null,
        from: nextFrom || null,
        to: nextTo || null,
        hasGym: activeRole === 'MEMBER' && nextGym ? 1 : null,
        hasCoach: activeRole === 'MEMBER' && nextCoach ? 1 : null,
        hasFaceId: activeRole === 'MEMBER' && nextFaceId ? nextFaceId : null,
        hasAvailableSlots: activeRole === 'COACH' && nextSlots ? 1 : null,
        page: nextPage > 1 ? nextPage : null,
        pageSize: nextPageSize !== 10 ? nextPageSize : null,
      }, { replace: true });

      return loadTable();
    };

    const debouncedSearch = debounce(() => {
      const nextSearch = root.querySelector('#acc-search')?.value?.trim() || '';
      if (nextSearch === state.search) return;
      reloadWith({ search: nextSearch, page: 1 });
    }, 350);

    const searchInput = root.querySelector('#acc-search');
    if (searchInput) {
      searchInput.oninput = () => debouncedSearch();
    }
    const filterForm = root.querySelector('#acc-filter-form');
    if (filterForm) {
      filterForm.onsubmit = (ev) => {
        ev.preventDefault();
        debouncedSearch.cancel();
        reloadWith({ page: 1 });
      };
    }
    const statusSelect = root.querySelector('#acc-status');
    if (statusSelect) {
      statusSelect.onchange = () => reloadWith({ page: 1 });
    }
    ['#acc-filter-gym', '#acc-filter-coach', '#acc-filter-slots'].forEach((sel) => {
      const el = root.querySelector(sel);
      if (el) el.onchange = () => reloadWith({ page: 1 });
    });
    const clearBtn = root.querySelector('#acc-clear-filters');
    if (clearBtn) {
      clearBtn.onclick = () => reloadWith({ search: '', status: '', from: '', to: '', hasGym: false, hasCoach: false, hasFaceId: '', hasAvailableSlots: false, page: 1 });
    }

    const filterBtn = root.querySelector('#acc-filter-btn');
    if (filterBtn) {
      filterBtn.onclick = () => {
        const currentStatus = root.querySelector('#acc-status')?.value ?? state.statusFilter;
        const currentFrom = state.fromDate;
        const currentTo = state.toDate;
        const currentGym = state.hasGym;
        const currentCoach = state.hasCoach;
        const currentFaceId = state.hasFaceId;
        const currentSlots = state.hasAvailableSlots;

        openModal({
          title: 'Bộ lọc',
          maxWidth: '480px',
          bodyHtml: `<div class="meta-modal-body">
            <div class="field">
              <label class="field-label" for="mf-status">Trạng thái</label>
              <select id="mf-status" class="form-select">
                <option value="" ${!currentStatus ? 'selected' : ''}>Tất cả trạng thái</option>
                <option value="ACTIVE" ${currentStatus === 'ACTIVE' ? 'selected' : ''}>Đang hoạt động (ACTIVE)</option>
                <option value="DISABLED" ${currentStatus === 'DISABLED' ? 'selected' : ''}>Bị khóa (DISABLED)</option>
              </select>
            </div>

            <div class="field">
              <span class="field-label">Thời gian</span>
              <div class="desktop-filters">
                <div class="date-preset-grid" style="grid-template-columns:repeat(3,minmax(0,1fr));margin-bottom:10px">
                  ${DATE_PRESETS.map((p) => `<button type="button" class="date-preset-btn" data-preset="${p.id}">${esc(p.label)}</button>`).join('')}
                </div>
                <div class="grid-2">
                  <div class="date-range-field" style="min-width:0">
                    <label class="date-range-label" for="mf-from-trigger">Từ ngày</label>
                    ${renderDateInput({ id: 'mf-from', value: currentFrom, ariaLabel: 'Từ ngày' })}
                  </div>
                  <div class="date-range-field" style="min-width:0">
                    <label class="date-range-label" for="mf-to-trigger">Đến ngày</label>
                    ${renderDateInput({ id: 'mf-to', value: currentTo, ariaLabel: 'Đến ngày' })}
                  </div>
                </div>
              </div>
              <div class="mobile-filters">
                ${renderDateRangePicker({ id: 'mf-range', from: currentFrom, to: currentTo })}
              </div>
            </div>

            <div class="field">
              <span class="field-label">Tùy chọn nhanh</span>
              ${activeRole === 'COACH'
                ? `<label class="filter-check" for="mf-slots"><input type="checkbox" id="mf-slots" ${currentSlots ? 'checked' : ''} /><span>Còn suất nhận (&lt; 8)</span></label>`
                : `<div class="filter-check-group">
                    <label class="filter-check" for="mf-gym"><input type="checkbox" id="mf-gym" ${currentGym ? 'checked' : ''} /><span>Có gói Gym</span></label>
                    <label class="filter-check" for="mf-coach"><input type="checkbox" id="mf-coach" ${currentCoach ? 'checked' : ''} /><span>Đang thuê Coach</span></label>
                  </div>`}
            </div>
            ${activeRole === 'MEMBER' ? `<div class="field">
              <label class="field-label" for="mf-face">Trạng thái Face ID</label>
              <select id="mf-face" class="form-select">
                <option value="" ${!currentFaceId ? 'selected' : ''}>Tất cả hội viên</option>
                <option value="1" ${currentFaceId === '1' ? 'selected' : ''}>Đã đăng ký Face ID</option>
                <option value="0" ${currentFaceId === '0' ? 'selected' : ''}>Chưa có mẫu Face ID</option>
              </select>
            </div>` : ''}
          </div>`,
          footerHtml: `<button type="button" class="btn btn-ghost" data-close-modal>Đóng</button>
            <button type="button" class="btn btn-graphite" id="mf-reset">Đặt lại</button>
            <button type="button" class="btn btn-primary" id="mf-apply">Áp dụng</button>`,
          onMount: (modal) => {
            const dlg = modal.dialog;
            let activeFrom = currentFrom;
            let activeTo = currentTo;

            bindDatePickers(dlg, {
              onChange: (id, val) => {
                if (id === 'mf-from') activeFrom = val;
                if (id === 'mf-to') activeTo = val;
              },
            });
            bindDateRangePicker(dlg, {
              id: 'mf-range',
              onChange: ({ from, to }) => {
                activeFrom = from;
                activeTo = to;
                setDatePickerValue(dlg, 'mf-from', from);
                setDatePickerValue(dlg, 'mf-to', to);
              },
            });

            dlg.querySelectorAll('[data-preset]').forEach((pBtn) => {
              pBtn.onclick = () => {
                dlg.querySelectorAll('[data-preset]').forEach((b) => b.classList?.remove('active'));
                pBtn.classList?.add('active');
                const range = computeDatePreset(pBtn.dataset.preset);
                activeFrom = range.from;
                activeTo = range.to;
                setDatePickerValue(dlg, 'mf-from', range.from);
                setDatePickerValue(dlg, 'mf-to', range.to);
              };
            });

            const resetBtn = dlg.querySelector('#mf-reset');
            if (resetBtn) {
              resetBtn.onclick = () => {
                modal.close();
                reloadWith({ search: '', status: '', from: '', to: '', hasGym: false, hasCoach: false, hasFaceId: '', hasAvailableSlots: false, page: 1 });
              };
            }
            const applyBtn = dlg.querySelector('#mf-apply');
            if (applyBtn) {
              applyBtn.onclick = () => {
                const nextFrom = activeFrom || '';
                const nextTo = activeTo || '';
                if (nextFrom && nextTo && nextFrom > nextTo) {
                  toast('Ngày bắt đầu không được lớn hơn ngày kết thúc.', 'warn');
                  return;
                }
                const nextStatus = dlg.querySelector('#mf-status')?.value || '';
                const nextGym = Boolean(dlg.querySelector('#mf-gym')?.checked);
                const nextCoach = Boolean(dlg.querySelector('#mf-coach')?.checked);
                const nextFaceId = dlg.querySelector('#mf-face')?.value || '';
                const nextSlots = Boolean(dlg.querySelector('#mf-slots')?.checked);
                modal.close();
                reloadWith({
                  status: nextStatus,
                  from: nextFrom,
                  to: nextTo,
                  hasGym: nextGym,
                  hasCoach: nextCoach,
                  hasFaceId: nextFaceId,
                  hasAvailableSlots: nextSlots,
                  page: 1,
                });
              };
            }
          },
        });
      };
    }

    const exportLabel = root.querySelector('#acc-export-label');
    const exportBtn = root.querySelector('#acc-export-excel');
    if (exportBtn) {
      exportBtn.onclick = () => {
        const selectedIds = getSelectedIdsRef.fn();
        const targetRows = selectedIds.length > 0
          ? currentRows.filter((r) => selectedIds.includes(String(r.id)))
          : currentRows;
        if (!targetRows.length) {
          toast('Chưa có dữ liệu để xuất Excel.', 'warn');
          return;
        }
        const exportCols = activeRole === 'COACH'
          ? [
            { label: 'Họ và tên', value: (r) => r.fullName || '' },
            { label: 'Email', value: (r) => r.email || '' },
            { label: 'Số điện thoại', value: (r) => r.phone || '' },
            { label: 'Suất học viên', value: (r) => `${Number(r.usedSlots ?? r.activeRelationshipsCount ?? 0)}/8` },
            { label: 'Trạng thái', value: (r) => r.status || '' },
          ]
          : [
            { label: 'Mã hội viên', value: (r) => r.accountCode || '' },
            { label: 'Họ và tên', value: (r) => r.fullName || '' },
            { label: 'Email', value: (r) => r.email || '' },
            { label: 'Số điện thoại', value: (r) => r.phone || '' },
            { label: 'Gói Gym', value: (r) => r.activeMembershipEndDate ? `${r.activeMembershipPlanName || 'Gói Gym'} (đến ${r.activeMembershipEndDate})` : (r.membershipStatus || 'Chưa có / Hết hạn') },
            { label: 'Face ID', value: (r) => (r.faceIdEnrolled ? 'Đã đăng ký' : 'Chưa có') },
            { label: 'Lượt check-in', value: (r) => Number(r.checkinCount ?? 0) },
            { label: 'Meta Points', value: (r) => Number(r.loyaltyPoints ?? 0) },
            { label: 'Coach phụ trách', value: (r) => r.coachName || 'Chưa có' },
            { label: 'Trạng thái', value: (r) => r.status || '' },
          ];
        const ok = exportToExcel({
          filename: activeRole === 'COACH' ? 'metagym-coaches.csv' : 'metagym-members.csv',
          columns: exportCols,
          rows: targetRows,
        });
        if (ok) {
          toast(`Đã xuất ${targetRows.length} dòng ra file Excel (.csv).`);
        }
      };
    }

    const bindTableEvents = (rows, pagination) => {
      bindPagination(root, {
        page: pagination.page,
        totalPages: pagination.totalPages,
        prefix: 'acc',
        onChange: (nextPage) => reloadWith({ page: nextPage }),
        onPageSizeChange: (nextSize) => reloadWith({ pageSize: nextSize, page: 1 }),
      });

      if (exportLabel) exportLabel.textContent = 'Xuất Excel';
      getSelectedIdsRef.fn = bindDataTableSelection(root, {
        onSelectionChange: (ids) => {
          if (exportLabel) {
            exportLabel.textContent = ids.length > 0 ? `Xuất Excel (${ids.length})` : 'Xuất Excel';
          }
        },
      });

      const emptyResetBtn = root.querySelector('#acc-filter-reset');
      if (emptyResetBtn) {
        emptyResetBtn.onclick = () => reloadWith({ search: '', status: '', from: '', to: '', hasGym: false, hasCoach: false, hasAvailableSlots: false, page: 1 });
      }

      const createEmptyBtn = root.querySelector('#create-empty');
      if (createEmptyBtn) createEmptyBtn.onclick = openCreateCoachModal;

    // 1. Operational Detail Drawer (GET /admin/users/:id)
    root.querySelectorAll('.detail').forEach((btn) => {
      btn.onclick = async () => {
        const row = rows.find((r) => r.id === btn.dataset.id);
        const drawer = openDrawer({
          title: row?.fullName || 'Chi tiết tài khoản',
          subtitle: activeRole === 'COACH' ? 'Hồ sơ vận hành Huấn luyện viên' : 'Hồ sơ vận hành Hội viên',
          maxWidth: activeRole === 'MEMBER' ? '580px' : '',
          bodyHtml: renderSkeletonPage({ cards: 0, rows: 4 }),
        });
        try {
          const res = await api(`/admin/users/${encodeURIComponent(btn.dataset.id)}`);
          const detail = res?.data || row;
          drawer?.setBody(buildDetailDrawerHtml(activeRole, detail));
          const copyCodeBtn = drawer?.panel?.querySelector('[data-copy-code]');
          if (copyCodeBtn) {
            copyCodeBtn.onclick = async () => {
              await globalThis.navigator?.clipboard?.writeText?.(copyCodeBtn.dataset.copyCode).catch(() => {});
              toast(`Đã sao chép mã ${copyCodeBtn.dataset.copyCode}.`, 'success');
            };
          }
          const drawerEditBtn = drawer?.panel?.querySelector('[data-drawer-edit]');
          if (drawerEditBtn) {
            drawerEditBtn.onclick = () => {
              drawer.close();
              openEditModal(detail);
            };
          }
          drawer?.panel?.querySelectorAll?.('[data-drawer-renew]')?.forEach((el) => {
            el.onclick = () => drawer.close();
          });
          const replaceFace = drawer?.panel.querySelector('[data-update-face-template]');
          if (replaceFace) replaceFace.onclick = () => {
            drawer.close();
            openMemberFaceTemplate(detail);
          };
          drawer?.dialog?.querySelectorAll?.('[data-view-avatar]')?.forEach((el) => {
            el.onclick = (e) => {
              e.stopPropagation();
              openImageViewer({ src: el.dataset.viewAvatar, title: `Ảnh đại diện: ${el.dataset.avatarTitle || ''}` });
            };
          });
        } catch (error) {
          drawer?.setBody(renderErrorState({ title: 'Không tải được hồ sơ chi tiết', message: error.message }));
        }
      };
    });

    root.querySelectorAll('[data-view-avatar]').forEach((el) => {
      el.onclick = (e) => {
        e.stopPropagation();
        openImageViewer({
          src: el.dataset.viewAvatar,
          title: `Ảnh đại diện: ${el.dataset.avatarTitle || ''}`,
        });
      };
    });

    // 2. Create Coach Modal (NO memberLimit field; preserves input on 409/422)
    const openCreateCoachModal = () => {
      openModal({
        title: 'Tạo tài khoản Huấn luyện viên mới',
        subtitle: 'Trần suất cứng 8 hội viên / Coach được áp dụng tự động (không thể chỉnh sửa)',
        bodyHtml: `<form id="create-coach-form" novalidate>
          <div class="meta-modal-body">
            <div class="field">
              <label class="field-label" for="cc-fullName">Họ và tên</label>
              <input id="cc-fullName" class="form-control" name="fullName" required minlength="2" maxlength="120" placeholder="Ví dụ: Lê Hoàng Nam" />
            </div>
            <div class="field">
              <label class="field-label" for="cc-email">Email đăng nhập</label>
              <input id="cc-email" class="form-control" name="email" type="email" required placeholder="coach@metagym.vn" />
            </div>
            <div class="field">
              <label class="field-label" for="cc-password">Mật khẩu ban đầu</label>
              <input id="cc-password" class="form-control" name="password" type="password" required minlength="8" placeholder="Tối thiểu 8 ký tự (hoa, thường, số)" />
              <span class="field-hint">Yêu cầu: tối thiểu 8 ký tự, chứa ít nhất 1 chữ hoa (A–Z), 1 chữ thường (a–z) và 1 chữ số (0–9).</span>
            </div>
            <div class="impact-box">
              <div class="impact-row">
                <span class="impact-key">Giới hạn học viên</span>
                <span class="impact-val"><span class="meta-badge meta-badge-info tabular">Trần cứng 8 hội viên / Coach</span></span>
              </div>
            </div>
          </div>
          <div class="meta-modal-footer">
            <button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
            <button type="submit" class="btn btn-primary" data-modal-submit>${icon('plus', 16)} Tạo tài khoản Coach</button>
          </div>
        </form>`,
        onMount(ctrl) {
          const form = ctrl.dialog.querySelector('#create-coach-form');
          form.onsubmit = async (event) => {
            event.preventDefault();
            ctrl.showError('');
            const fullName = (form.querySelector('[name="fullName"]')?.value || '').trim();
            const email = (form.querySelector('[name="email"]')?.value || '').trim();
            const password = form.querySelector('[name="password"]')?.value || '';

            if (fullName.length < 2) {
              ctrl.showError('Họ và tên phải có ít nhất 2 ký tự.');
              return;
            }
            if (!email || !email.includes('@')) {
              ctrl.showError('Email đăng nhập không hợp lệ.');
              return;
            }
            if (password.length < 8 || !/[a-z]/.test(password) || !/[A-Z]/.test(password) || !/[0-9]/.test(password)) {
              ctrl.showError('Mật khẩu cần ít nhất 8 ký tự gồm chữ hoa, chữ thường và chữ số.');
              return;
            }

            ctrl.setBusy(true);
            try {
              // Strictly sends ONLY { email, fullName, password } — NEVER memberLimit!
              await api('/admin/coaches', 'POST', { email, fullName, password });
              ctrl.close();
              await reloadWith({ page: 1 });
              toast(`Đã tạo tài khoản Coach ${fullName} với trần cứng 8 hội viên.`, 'success');
            } catch (error) {
              ctrl.setBusy(false);
              ctrl.showError(error.message);
            }
          };
        },
      });
    };

    // 3. Edit Account Modal (Shared 2-col executive workspace: Avatar + Identity/Contact on left; Operational overview & quick actions for Member or Coach profile on right — NEVER memberLimit edit or private health fields)
    const openEditModal = (row) => {
      if (!row) return;
      const isMember = activeRole === 'MEMBER';
      const prof = row.profile || row;
      const currentAvatarUrl = resolveAvatarUrl(row.avatarUrl, row.avatarMediaId);
      const initialSpecialtiesArr = Array.isArray(prof.specialties) ? prof.specialties : [];
      const memberGymEnd = row.activeMembershipEndDate || row.currentMembership?.endDate || null;
      const memberGymPlan = row.activeMembershipPlanName || row.currentMembership?.planName || '';
      const memberGymDays = row.activeMembershipDaysRemaining ?? row.currentMembership?.daysRemaining ?? null;
      const memberFaceEnrolled = Boolean(row.faceIdEnrolled ?? row.faceId?.enrolled);
      const memberCheckins = Number(row.checkinCount ?? row.checkins?.totalCount ?? 0);
      const memberPoints = new Intl.NumberFormat('vi-VN').format(Number(row.loyaltyPoints ?? row.loyalty?.availablePoints ?? 0));
      const memberTierCode = row.loyaltyTierCode || row.loyalty?.tierCode || 'BRONZE';
      const memberTierName = row.loyaltyTierName || row.loyalty?.tierName || 'Đồng';
      const canUpdateFaceInModal = isMember && row.status === 'ACTIVE' && getCurrentUser()?.role === 'ADMIN';
      const canRenewInModal = isMember && hasPermission('payments:frontdesk');
      const canResetPwInModal = isMember && hasPermission('users:reset_password');

      openModal({
        maxWidth: isMember ? '880px' : '960px',
        title: isMember ? `Cập nhật hội viên: ${row.fullName}` : `Cập nhật Huấn luyện viên: ${row.fullName}`,
        subtitle: isMember
          ? 'Chỉnh sửa ảnh đại diện, thông tin liên hệ và thao tác nhanh tài khoản hội viên'
          : 'Cập nhật ảnh đại diện, thông tin tài khoản và hồ sơ chuyên môn Coach · Trần cứng 8 suất giữ nguyên',
        bodyHtml: `<form id="account-form" novalidate>
          <div class="meta-modal-body">
            <div class="meta-modal-horizontal-layout ${isMember ? 'is-member-edit' : ''}">
              <!-- Cột trái: Ảnh đại diện & Thông tin liên hệ -->
              <div class="modal-col-left">
                ${isMember ? `<div class="member-edit-avatar-card">
                  <div class="edit-avatar-preview-wrap" id="avatar-preview-wrap" role="button" tabindex="0" title="${currentAvatarUrl ? 'Nhấp để xem ảnh phóng to' : ''}">
                    <div class="meta-avatar member-edit-avatar" id="edit-avatar-preview">
                      ${currentAvatarUrl
                        ? `<img src="${esc(currentAvatarUrl)}" alt="${esc(row.fullName)}" class="meta-avatar-img" />`
                        : `<span class="meta-avatar-text">${esc(initials(row.fullName))}</span>`}
                    </div>
                    <div class="avatar-zoom-badge" id="avatar-zoom-badge" title="Xem ảnh" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                      ${icon('zoomIn', 14)}
                    </div>
                  </div>
                  <input type="file" id="edit-avatar-file" accept="image/png,image/jpeg,image/webp" style="display:none;" />
                  <div class="member-edit-avatar-meta">
                    <div class="member-edit-avatar-badges">
                      <span class="member-code-chip tabular">${esc(row.accountCode || 'Chưa cấp mã')}</span>
                      ${statusBadge(row.status)}
                      ${formatLoyaltyTierBadge(memberTierCode, memberTierName)}
                    </div>
                    <div class="meta-avatar-dropdown-wrap">
                      <button type="button" class="btn btn-graphite btn-sm meta-avatar-trigger-btn" id="btn-avatar-dropdown" aria-haspopup="true" aria-expanded="false">
                        ${icon('camera', 15)} <span>Tùy chọn ảnh</span> ${icon('chevronDown', 13)}
                      </button>
                      <div class="meta-avatar-dropdown-menu" id="avatar-dropdown-menu" hidden>
                        <button type="button" class="meta-dropdown-item" id="btn-view-avatar" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                          ${icon('eye', 15)} <span>Xem ảnh phóng to</span>
                        </button>
                        <button type="button" class="meta-dropdown-item" id="btn-pick-avatar">
                          ${icon('upload', 15)} <span>Tải ảnh mới...</span>
                        </button>
                        <button type="button" class="meta-dropdown-item" id="btn-crop-avatar" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                          ${icon('crop', 15)} <span>Cắt lại ảnh</span>
                        </button>
                        <div class="meta-dropdown-divider" id="avatar-menu-divider" ${!currentAvatarUrl ? 'style="display:none;"' : ''}></div>
                        <button type="button" class="meta-dropdown-item text-danger" id="btn-remove-avatar" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                          ${icon('trash', 15)} <span>Gỡ ảnh</span>
                        </button>
                      </div>
                    </div>
                    <div class="field-hint" style="font-size:11px;">JPG, PNG, WebP tối đa 5MB.</div>
                    <div class="field-error" id="edit-avatar-error" aria-live="polite"></div>
                  </div>
                </div>
                <div class="member-edit-form-card stack-12">
                  <div class="meta-form-section-header">
                    <span class="meta-form-section-title">Thông tin định danh &amp; liên hệ</span>
                    <span class="meta-form-section-desc">Đồng bộ ngay lên ứng dụng di động của Hội viên sau khi lưu</span>
                  </div>
                  <div class="field">
                    <label class="field-label" for="edit-fullName">Họ và tên <span class="text-danger">*</span></label>
                    <input id="edit-fullName" class="form-control" name="fullName" value="${esc(row.fullName || '')}" required minlength="2" maxlength="120" />
                    <span class="field-error" id="edit-fullName-error" aria-live="polite"></span>
                  </div>
                  <div class="meta-form-grid-2">
                    <div class="field">
                      <label class="field-label" for="edit-phone">Số điện thoại</label>
                      <input id="edit-phone" class="form-control tabular" name="phone" type="tel" value="${esc(row.phone || '')}" maxlength="20" placeholder="0901234567" />
                      <span class="field-error" id="edit-phone-error" aria-live="polite"></span>
                    </div>
                    <div class="field">
                      <label class="field-label" for="edit-gender">Giới tính</label>
                      <select id="edit-gender" class="form-select" name="gender">
                        <option value="" ${!row.gender ? 'selected' : ''}>Chưa cập nhật</option>
                        ${Object.entries(GENDERS).map(([value, label]) => `<option value="${value}" ${row.gender === value ? 'selected' : ''}>${label}</option>`).join('')}
                      </select>
                      <span class="field-error" id="edit-gender-error" aria-live="polite"></span>
                    </div>
                  </div>
                  <div class="field">
                    <label class="field-label" for="edit-email">Email đăng nhập <span class="text-danger">*</span></label>
                    <input id="edit-email" class="form-control" name="email" type="email" value="${esc(row.email || '')}" required maxlength="255" placeholder="member@metagym.vn" />
                    <span class="field-hint">Dùng để đăng nhập và nhận mã khôi phục mật khẩu trên app Meta Gym.</span>
                    <span class="field-error" id="edit-email-error" aria-live="polite"></span>
                  </div>
                </div>` : `<div class="edit-avatar-horizontal">
                  <div class="edit-avatar-preview-wrap" id="avatar-preview-wrap" role="button" tabindex="0" title="${currentAvatarUrl ? 'Nhấp để xem ảnh phóng to' : ''}">
                    <div class="meta-avatar meta-avatar-xl meta-avatar-coach" id="edit-avatar-preview">
                      ${currentAvatarUrl
                        ? `<img src="${esc(currentAvatarUrl)}" alt="${esc(row.fullName)}" class="meta-avatar-img" />`
                        : `<span class="meta-avatar-text">${esc(initials(row.fullName))}</span>`}
                    </div>
                    <div class="avatar-zoom-badge" id="avatar-zoom-badge" title="Xem ảnh" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                      ${icon('zoomIn', 14)}
                    </div>
                  </div>
                  <input type="file" id="edit-avatar-file" accept="image/png,image/jpeg,image/webp" style="display:none;" />
                  <div class="meta-avatar-dropdown-wrap">
                    <button type="button" class="btn btn-graphite btn-sm meta-avatar-trigger-btn" id="btn-avatar-dropdown" aria-haspopup="true" aria-expanded="false">
                      ${icon('camera', 15)} <span>Tùy chọn ảnh</span> ${icon('chevronDown', 13)}
                    </button>
                    <div class="meta-avatar-dropdown-menu" id="avatar-dropdown-menu" hidden>
                      <button type="button" class="meta-dropdown-item" id="btn-view-avatar" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                        ${icon('eye', 15)} <span>Xem ảnh phóng to</span>
                      </button>
                      <button type="button" class="meta-dropdown-item" id="btn-pick-avatar">
                        ${icon('upload', 15)} <span>Tải ảnh mới...</span>
                      </button>
                      <button type="button" class="meta-dropdown-item" id="btn-crop-avatar" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                        ${icon('crop', 15)} <span>Cắt lại ảnh</span>
                      </button>
                      <div class="meta-dropdown-divider" id="avatar-menu-divider" ${!currentAvatarUrl ? 'style="display:none;"' : ''}></div>
                      <button type="button" class="meta-dropdown-item text-danger" id="btn-remove-avatar" ${!currentAvatarUrl ? 'style="display:none;"' : ''}>
                        ${icon('trash', 15)} <span>Gỡ ảnh</span>
                      </button>
                    </div>
                  </div>
                  <div class="field-hint" style="font-size:11px; margin-top:4px;">JPG, PNG, WebP tối đa 5MB.</div>
                  <div class="field-error" id="edit-avatar-error" aria-live="polite"></div>
                </div>

                <div class="impact-box">
                  <div class="impact-row"><span class="impact-key">Mã Coach</span><span class="impact-val tabular">${esc(row.accountCode || 'Chưa cấp mã')}</span></div>
                  <span class="field-hint">Mã do hệ thống cấp và không thể chỉnh sửa.</span>
                </div>
                <div class="field">
                  <label class="field-label" for="edit-gender">Giới tính</label>
                  <select id="edit-gender" class="form-select" name="gender">
                    <option value="" ${!row.gender ? 'selected' : ''}>Chưa cập nhật</option>
                    ${Object.entries(GENDERS).map(([value, label]) => `<option value="${value}" ${row.gender === value ? 'selected' : ''}>${label}</option>`).join('')}
                  </select>
                  <span class="field-error" id="edit-gender-error" aria-live="polite"></span>
                </div>
                <div class="field">
                  <label class="field-label" for="edit-fullName">Họ và tên <span class="text-danger">*</span></label>
                  <input id="edit-fullName" class="form-control" name="fullName" value="${esc(row.fullName || '')}" required minlength="2" maxlength="120" />
                  <span class="field-error" id="edit-fullName-error" aria-live="polite"></span>
                </div>

                <div class="field">
                  <label class="field-label" for="edit-email">Email đăng nhập <span class="text-danger">*</span></label>
                  <input id="edit-email" class="form-control" name="email" type="email" value="${esc(row.email || '')}" required maxlength="255" placeholder="coach@metagym.vn" />
                  <span class="field-hint">Dùng để đăng nhập ứng dụng Meta Gym.</span>
                  <span class="field-error" id="edit-email-error" aria-live="polite"></span>
                </div>

                <div class="field">
                  <label class="field-label" for="edit-phone">Số điện thoại</label>
                  <input id="edit-phone" class="form-control tabular" name="phone" type="tel" value="${esc(row.phone || '')}" maxlength="20" placeholder="Ví dụ: 0901234567" />
                  <span class="field-hint">Để trống hoặc nhập 8–15 chữ số hợp lệ.</span>
                  <span class="field-error" id="edit-phone-error" aria-live="polite"></span>
                </div>`}
              </div>

              ${isMember ? `<div class="modal-col-right stack-12">
                <div class="member-edit-ops-card stack-12">
                  <div class="member-drawer-section-head">
                    <span class="member-drawer-section-title">
                      <span class="member-sec-icon is-coral">${icon('card', 14)}</span>
                      <span>Gói tập &amp; Quyền lợi</span>
                    </span>
                    ${memberGymEnd ? formatDaysRemainingPill(memberGymDays) : '<span class="meta-badge meta-badge-muted">Chưa có gói</span>'}
                  </div>
                  <div class="member-kv-grid">
                    <div class="member-kv-item">
                      <span class="member-kv-label">Gói Gym hiện hành</span>
                      <strong class="member-kv-val">${memberGymEnd ? esc(memberGymPlan || 'Đang hiệu lực') : 'Chưa kích hoạt'}</strong>
                    </div>
                    <div class="member-kv-item">
                      <span class="member-kv-label">Ngày hết hạn</span>
                      <strong class="member-kv-val tabular">${memberGymEnd ? formatDateVN(memberGymEnd) : '—'}</strong>
                    </div>
                    <div class="member-kv-item">
                      <span class="member-kv-label">Meta Points</span>
                      <strong class="member-kv-val tabular">${memberPoints} điểm</strong>
                    </div>
                    <div class="member-kv-item">
                      <span class="member-kv-label">Lượt check-in</span>
                      <strong class="member-kv-val tabular">${memberCheckins} lượt</strong>
                    </div>
                  </div>
                  ${canRenewInModal ? `<a href="#/admin/payments?renewMemberId=${encodeURIComponent(row.id)}" class="btn btn-graphite btn-sm" id="edit-open-renew">${icon('receipt', 15)} Mua / Gia hạn gói tại quầy</a>` : ''}
                </div>

                <div class="member-edit-ops-card stack-12">
                  <div class="member-drawer-section-head">
                    <span class="member-drawer-section-title">
                      <span class="member-sec-icon is-emerald">${icon('shield', 14)}</span>
                      <span>Bảo mật &amp; Hoạt động</span>
                    </span>
                    ${memberFaceEnrolled ? '<span class="meta-badge meta-badge-success">Face ID ✓</span>' : '<span class="meta-badge meta-badge-muted">Chưa có Face ID</span>'}
                  </div>
                  <div class="member-kv-grid">
                    <div class="member-kv-item">
                      <span class="member-kv-label">Ngày tạo tài khoản</span>
                      <strong class="member-kv-val tabular">${row.createdAt ? formatDateTimeVN(row.createdAt) : '—'}</strong>
                    </div>
                    <div class="member-kv-item">
                      <span class="member-kv-label">Đăng nhập gần nhất</span>
                      <strong class="member-kv-val tabular">${row.lastLoginAt ? formatDateTimeVN(row.lastLoginAt) : 'Chưa ghi nhận'}</strong>
                    </div>
                  </div>
                  <div class="member-edit-quick-btns">
                    ${canUpdateFaceInModal ? `<button type="button" class="btn btn-ghost btn-sm" id="edit-open-face-id">${icon('camera', 15)} Cập nhật Face ID</button>` : ''}
                    ${canResetPwInModal ? `<button type="button" class="btn btn-ghost btn-sm" id="edit-open-reset-pw">${icon('key', 15)} Đặt lại mật khẩu</button>` : ''}
                  </div>
                </div>

                <div class="member-privacy-note">
                  ${icon('lock', 14)}
                  <span>Hồ sơ sức khỏe và dữ liệu tập luyện cá nhân được bảo vệ riêng tư trên ứng dụng Hội viên.</span>
                </div>
              </div>` : `<div class="modal-col-right">
                <div class="modal-section-card">
                  <div class="meta-form-section-header">
                    <span class="meta-form-section-title">Hồ sơ Huấn luyện viên (CSDL)</span>
                    <span class="meta-form-section-desc">Thông tin chuyên môn và giới thiệu từ bảng coach_profiles</span>
                  </div>

                  <div class="impact-box" style="margin-bottom:12px;">
                    <div class="impact-row">
                      <span class="impact-key">Trần suất học viên</span>
                      <span class="impact-val"><span class="meta-badge meta-badge-info tabular">Cố định 8 hội viên / Coach</span></span>
                    </div>
                  </div>

                  <div class="meta-form-grid-2">
                    <div class="field">
                      <label class="field-label" for="edit-experienceYears">Số năm kinh nghiệm</label>
                      <input id="edit-experienceYears" class="form-control tabular" name="experienceYears" type="number" step="1" min="0" max="80" value="${prof.experienceYears ?? 0}" placeholder="Ví dụ: 5" />
                      <span class="field-error" id="edit-experienceYears-error" aria-live="polite"></span>
                    </div>

                    <div class="field">
                      <label class="field-label" for="edit-qualifications">Bằng cấp / Chứng chỉ</label>
                      <input id="edit-qualifications" class="form-control" name="qualifications" value="${esc(prof.qualifications || '')}" maxlength="500" placeholder="Ví dụ: NASM-CPT, HLV Thể hình Quốc gia" />
                      <span class="field-error" id="edit-qualifications-error" aria-live="polite"></span>
                    </div>
                  </div>

                  <div class="field">
                    <label class="field-label" for="edit-specialties">Chuyên môn (ngăn cách bằng dấu phẩy)</label>
                    <input id="edit-specialties" class="form-control" name="specialties" value="${esc(initialSpecialtiesArr.join(', '))}" maxlength="600" placeholder="Ví dụ: Tăng cơ, Giảm mỡ, Calisthenics, Phục hồi chức năng" />
                    <span class="field-error" id="edit-specialties-error" aria-live="polite"></span>
                  </div>

                  <div class="field">
                    <label class="field-label" for="edit-availabilityNote">Ghi chú lịch trực / Khả dụng</label>
                    <input id="edit-availabilityNote" class="form-control" name="availabilityNote" value="${esc(prof.availabilityNote || '')}" maxlength="500" placeholder="Ví dụ: Thứ 2 – Thứ 7 · 06:00 – 20:00" />
                    <span class="field-error" id="edit-availabilityNote-error" aria-live="polite"></span>
                  </div>

                  <div class="field">
                    <label class="field-label" for="edit-biography">Giới thiệu bản thân</label>
                    <textarea id="edit-biography" class="form-control" name="biography" rows="4" maxlength="2000" placeholder="Kinh nghiệm huấn luyện, thành tích thi đấu, phong cách hướng dẫn hội viên...">${esc(prof.biography || '')}</textarea>
                    <span class="field-error" id="edit-biography-error" aria-live="polite"></span>
                  </div>
                </div>
              </div>`}
            </div>
          </div>
          <div class="meta-modal-footer">
            <button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
            <button type="submit" class="btn btn-primary" data-modal-submit style="min-width:140px;">
              ${icon('check')} <span>Lưu thay đổi</span>
            </button>
          </div>
        </form>`,
        onMount(ctrl) {
          const form = ctrl.dialog.querySelector('#account-form');
          const fullNameInput = form.querySelector('[name="fullName"]');
          const emailInput = form.querySelector('[name="email"]');
          const phoneInput = form.querySelector('[name="phone"]');

          const avatarDropdownBtn = form.querySelector('#btn-avatar-dropdown');
          const avatarDropdownMenu = form.querySelector('#avatar-dropdown-menu');
          const viewAvatarBtn = form.querySelector('#btn-view-avatar');
          const pickAvatarBtn = form.querySelector('#btn-pick-avatar');
          const cropAvatarBtn = form.querySelector('#btn-crop-avatar');
          const fileInput = form.querySelector('#edit-avatar-file');
          const removeAvatarBtn = form.querySelector('#btn-remove-avatar');
          const previewWrap = form.querySelector('#avatar-preview-wrap');
          const openFaceBtn = form.querySelector('#edit-open-face-id');
          if (openFaceBtn) {
            openFaceBtn.onclick = () => {
              ctrl.close();
              openMemberFaceTemplate(row);
            };
          }
          const openRenewLink = form.querySelector('#edit-open-renew');
          if (openRenewLink) {
            openRenewLink.onclick = () => ctrl.close();
          }
          const openResetPwBtn = form.querySelector('#edit-open-reset-pw');
          if (openResetPwBtn) {
            openResetPwBtn.onclick = () => {
              ctrl.close();
              const rowResetBtn = root.querySelector(`.reset[data-id="${row.id}"]`);
              rowResetBtn?.click();
            };
          }
          const previewEl = form.querySelector('#edit-avatar-preview');
          const avatarErrorEl = form.querySelector('#edit-avatar-error');
          const zoomBadge = form.querySelector('#avatar-zoom-badge');
          const menuDivider = form.querySelector('#avatar-menu-divider');

          const expYearsInput = !isMember ? form.querySelector('[name="experienceYears"]') : null;
          const qualificationsInput = !isMember ? form.querySelector('[name="qualifications"]') : null;
          const specialtiesInput = !isMember ? form.querySelector('[name="specialties"]') : null;
          const availabilityNoteInput = !isMember ? form.querySelector('[name="availabilityNote"]') : null;
          const biographyInput = !isMember ? form.querySelector('[name="biography"]') : null;

          let pendingAvatarFile = null;
          let removeAvatarFlag = false;
          let currentRawFile = null;
          let activeAvatarUrl = currentAvatarUrl || null;

          const closeDropdown = () => {
            if (avatarDropdownMenu) {
              avatarDropdownMenu.hidden = true;
              if (avatarDropdownBtn) avatarDropdownBtn.setAttribute('aria-expanded', 'false');
            }
          };

          const openDropdown = () => {
            if (avatarDropdownMenu) {
              avatarDropdownMenu.hidden = false;
              if (avatarDropdownBtn) avatarDropdownBtn.setAttribute('aria-expanded', 'true');
            }
          };

          const toggleDropdown = () => {
            if (!avatarDropdownMenu) return;
            if (avatarDropdownMenu.hidden) openDropdown();
            else closeDropdown();
          };

          if (avatarDropdownBtn) {
            avatarDropdownBtn.onclick = (e) => {
              e.preventDefault();
              e.stopPropagation();
              toggleDropdown();
            };
          }

          const onDocClick = (e) => {
            if (!document.body.contains(form)) {
              document.removeEventListener('click', onDocClick);
              return;
            }
            if (!avatarDropdownMenu || avatarDropdownMenu.hidden) return;
            if (!avatarDropdownBtn?.contains?.(e.target) && !avatarDropdownMenu?.contains?.(e.target)) {
              closeDropdown();
            }
          };
          document.addEventListener('click', onDocClick);

          const updateAvatarUi = (hasImage, displayUrl) => {
            activeAvatarUrl = hasImage ? displayUrl : null;
            if (viewAvatarBtn) viewAvatarBtn.style.display = hasImage ? 'flex' : 'none';
            if (cropAvatarBtn) cropAvatarBtn.style.display = hasImage ? 'flex' : 'none';
            if (removeAvatarBtn) removeAvatarBtn.style.display = hasImage ? 'flex' : 'none';
            if (menuDivider) menuDivider.style.display = hasImage ? 'block' : 'none';
            if (zoomBadge) zoomBadge.style.display = hasImage ? 'flex' : 'none';
            if (previewWrap) {
              previewWrap.title = hasImage ? 'Nhấp để xem ảnh phóng to' : '';
              previewWrap.style.cursor = hasImage ? 'pointer' : 'default';
            }
          };

          const viewCurrentAvatar = () => {
            if (!activeAvatarUrl) return;
            openImageViewer({
              src: activeAvatarUrl,
              title: `Ảnh đại diện: ${fullNameInput?.value?.trim() || row.fullName}`,
            });
          };

          if (previewWrap) {
            previewWrap.onclick = () => {
              if (activeAvatarUrl) viewCurrentAvatar();
            };
            previewWrap.onkeydown = (e) => {
              if ((e.key === 'Enter' || e.key === ' ') && activeAvatarUrl) {
                e.preventDefault();
                viewCurrentAvatar();
              }
            };
          }

          if (viewAvatarBtn) {
            viewAvatarBtn.onclick = () => {
              closeDropdown();
              viewCurrentAvatar();
            };
          }

          const triggerCrop = (fileToCrop) => {
            if (!fileToCrop) return;
            openImageCropper({
              file: fileToCrop,
              outputSize: 512,
              circular: true,
              onApply: ({ blob, dataUrl, file: croppedFile }) => {
                pendingAvatarFile = croppedFile || blob;
                removeAvatarFlag = false;
                const src = dataUrl || (blob ? (typeof URL?.createObjectURL === 'function' ? URL.createObjectURL(blob) : '') : '');
                if (previewEl && src) {
                  previewEl.innerHTML = `<img src="${src}" alt="Preview" class="meta-avatar-img" />`;
                }
                updateAvatarUi(true, src);
                if (avatarErrorEl) avatarErrorEl.textContent = '';
              },
            });
          };

          if (pickAvatarBtn && fileInput) {
            pickAvatarBtn.onclick = () => {
              closeDropdown();
              fileInput.value = '';
              fileInput.click();
            };
            fileInput.onchange = (e) => {
              const file = e.target?.files?.[0];
              if (!file) return;
              if (avatarErrorEl) avatarErrorEl.textContent = '';
              if (file.size > 5 * 1024 * 1024) {
                if (avatarErrorEl) avatarErrorEl.textContent = 'Dung lượng ảnh tối đa 5MB.';
                fileInput.value = '';
                return;
              }
              const isAllowed = file.type?.startsWith('image/')
                || ['image/png', 'image/jpeg', 'image/webp', 'image/jpg', 'image/pjpeg', 'image/x-png'].includes((file.type || '').toLowerCase())
                || /\.(jpe?g|png|webp)$/i.test(file.name || '');
              if (!isAllowed) {
                if (avatarErrorEl) avatarErrorEl.textContent = 'Chỉ chấp nhận ảnh PNG, JPG hoặc WebP.';
                fileInput.value = '';
                return;
              }
              currentRawFile = file;
              triggerCrop(file);
            };
          }

          if (cropAvatarBtn) {
            cropAvatarBtn.onclick = () => {
              closeDropdown();
              const fileToCrop = currentRawFile || pendingAvatarFile || currentAvatarUrl;
              if (fileToCrop) triggerCrop(fileToCrop);
            };
          }

          if (removeAvatarBtn) {
            removeAvatarBtn.onclick = () => {
              closeDropdown();
              pendingAvatarFile = null;
              currentRawFile = null;
              removeAvatarFlag = Boolean(row.avatarMediaId || currentAvatarUrl);
              if (fileInput) fileInput.value = '';
              if (previewEl) {
                previewEl.innerHTML = `<span class="meta-avatar-text">${esc(initials(fullNameInput?.value || row.fullName))}</span>`;
              }
              updateAvatarUi(false, null);
              if (avatarErrorEl) avatarErrorEl.textContent = '';
            };
          }

          const setFieldError = (fieldName, message) => {
            const input = form.querySelector(`[name="${fieldName}"]`);
            const errEl = form.querySelector(`#edit-${fieldName}-error`);
            if (errEl) errEl.textContent = message || '';
            if (input) {
              if (message) input.setAttribute?.('aria-invalid', 'true');
              else input.removeAttribute?.('aria-invalid');
            }
          };

          const validators = {
            fullName: () => validateAccountFullName(fullNameInput?.value),
            email: () => validateAccountEmail(emailInput?.value),
            phone: () => validateAccountPhone(phoneInput?.value),
            ...(!isMember ? {
              experienceYears: () => {
                const val = expYearsInput?.value?.trim();
                if (!val) return { valid: true, value: 0, error: '' };
                const num = Number(val);
                if (!Number.isInteger(num) || num < 0 || num > 80) {
                  return { valid: false, value: num, error: 'Số năm kinh nghiệm phải là số nguyên từ 0 đến 80.' };
                }
                return { valid: true, value: num, error: '' };
              },
            } : {}),
          };

          [
            ['fullName', fullNameInput],
            ['email', emailInput],
            ...(!isMember ? [['experienceYears', expYearsInput]] : []),
            ['phone', phoneInput],
          ].forEach(([fieldName, input]) => {
            if (!input) return;
            input.oninput = () => {
              setFieldError(fieldName, '');
              ctrl.showError('');
            };
            input.onblur = () => {
              const check = validators[fieldName]();
              setFieldError(fieldName, check.valid ? '' : check.error);
            };
          });

          form.onsubmit = async (event) => {
            event.preventDefault();
            ctrl.showError('');

            const nameCheck = validators.fullName();
            const emailCheck = validators.email();
            const phoneCheck = validators.phone();
            const expYearsCheck = !isMember ? validators.experienceYears() : { valid: true, value: 0, error: '' };

            setFieldError('fullName', nameCheck.valid ? '' : nameCheck.error);
            setFieldError('email', emailCheck.valid ? '' : emailCheck.error);
            if (!isMember) {
              setFieldError('experienceYears', expYearsCheck.valid ? '' : expYearsCheck.error);
            }
            setFieldError('phone', phoneCheck.valid ? '' : phoneCheck.error);

            const invalidEntry = [
              ['fullName', nameCheck, fullNameInput],
              ['email', emailCheck, emailInput],
              ...(!isMember ? [['experienceYears', expYearsCheck, expYearsInput]] : []),
              ['phone', phoneCheck, phoneInput],
            ].find(([, check]) => !check.valid);

            if (invalidEntry) {
              invalidEntry[2]?.focus?.();
              return;
            }

            const initialFullName = String(row.fullName || '').trim();
            const initialEmail = String(row.email || '').trim().toLowerCase();
            const initialPhone = String(row.phone || '').trim() || null;

            const initialExpYears = Number(prof.experienceYears ?? 0);
            const currentExpYears = Number(expYearsCheck.value ?? 0);

            const initialQual = (prof.qualifications || '').trim() || null;
            const currentQual = qualificationsInput?.value ? qualificationsInput.value.trim() : null;

            const initialAvail = (prof.availabilityNote || '').trim() || null;
            const currentAvail = availabilityNoteInput?.value ? availabilityNoteInput.value.trim() : null;

            const initialBio = (prof.biography || '').trim() || null;
            const currentBio = biographyInput?.value ? biographyInput.value.trim() : null;

            const currentSpecsArr = String(specialtiesInput?.value || '')
              .split(',')
              .map((s) => s.trim())
              .filter(Boolean);

            const avatarChanged = Boolean(pendingAvatarFile) || removeAvatarFlag;
            const currentGender = form.querySelector('[name="gender"]')?.value || null;
            const genderChanged = currentGender !== (row.gender || null);
            const basicUnchanged = nameCheck.value === initialFullName
              && phoneCheck.value === initialPhone
              && emailCheck.value === initialEmail && !genderChanged;

            const profileUnchanged = isMember || (
              currentExpYears === initialExpYears
              && currentQual === initialQual
              && currentAvail === initialAvail
              && currentBio === initialBio
              && JSON.stringify(currentSpecsArr) === JSON.stringify(initialSpecialtiesArr)
            );

            if (basicUnchanged && profileUnchanged && !avatarChanged) {
              ctrl.showError('Chưa có thay đổi nào để lưu.');
              return;
            }

            const payload = { fullName: nameCheck.value, phone: phoneCheck.value };
            if (genderChanged) payload.gender = currentGender;
            if (emailCheck.value !== initialEmail) payload.email = emailCheck.value;
            if (removeAvatarFlag) payload.avatarMediaId = null;

            if (!isMember) {
              if (currentExpYears !== initialExpYears) payload.experienceYears = currentExpYears;
              if (currentQual !== initialQual) payload.qualifications = currentQual;
              if (currentAvail !== initialAvail) payload.availabilityNote = currentAvail;
              if (currentBio !== initialBio) payload.biography = currentBio;
              if (JSON.stringify(currentSpecsArr) !== JSON.stringify(initialSpecialtiesArr)) payload.specialties = currentSpecsArr;
            }

            ctrl.setBusy(true);
            try {
              if (pendingAvatarFile) {
                const uploadRes = await uploadRaw(
                  `/admin/users/${encodeURIComponent(row.id)}/avatar`,
                  pendingAvatarFile,
                  pendingAvatarFile.type || 'image/jpeg',
                );
                if (uploadRes?.data?.avatarUrl) {
                  row.avatarUrl = uploadRes.data.avatarUrl;
                  row.avatarMediaId = uploadRes.data.avatarMediaId;
                }
                pendingAvatarFile = null;
              }

              if (!basicUnchanged || !profileUnchanged || removeAvatarFlag) {
                await api(`/admin/users/${encodeURIComponent(row.id)}`, 'PATCH', payload);
              }

              ctrl.close();
              await reloadWith({ page: state.page });
              const emailChanged = emailCheck.value !== initialEmail;
              const roleTitle = isMember ? 'hội viên' : 'Huấn luyện viên';
              toast(emailChanged
                ? `Đã cập nhật thông tin ${roleTitle} ${nameCheck.value} (bao gồm email đăng nhập).`
                : `Đã cập nhật thông tin ${roleTitle} ${nameCheck.value}.`, 'success');
            } catch (error) {
              ctrl.setBusy(false);
              ctrl.showError(error.message);
              const fieldErrors = error?.details?.fields;
              if (fieldErrors && typeof fieldErrors === 'object') {
                for (const fieldName of [
                  'fullName', 'email', 'phone',
                  'experienceYears', 'qualifications', 'specialties', 'availabilityNote', 'biography',
                ]) {
                  const msgs = fieldErrors[fieldName];
                  if (Array.isArray(msgs) && msgs.length) {
                    setFieldError(fieldName, msgs[0]);
                  }
                }
              }
              if (error?.code === 'EMAIL_ALREADY_EXISTS' && !fieldErrors?.email?.length) {
                setFieldError('email', error.message || 'Email đã được sử dụng.');
              }
            }
          };
        },
      });
    };

    const openCreateMemberModal = () => openCreateMemberModalShared(() => reloadWith({ page: 1 }));

    const createBtn = root.querySelector('#create');
    if (createBtn) createBtn.onclick = openCreateCoachModal;

    const createMemberBtn = root.querySelector('#create-member');
    if (createMemberBtn) createMemberBtn.onclick = openCreateMemberModal;

    root.querySelectorAll('.renew-member').forEach((btn) => {
      btn.onclick = () => {
        if (globalThis.location && btn.dataset.id) {
          globalThis.location.hash = `#/admin/payments?renewMemberId=${encodeURIComponent(btn.dataset.id)}`;
        }
      };
    });

    root.querySelectorAll('.edit').forEach((btn) => {
      btn.onclick = () => openEditModal(rows.find((r) => r.id === btn.dataset.id));
    });

    // 4. Admin account password reset for Members and Coaches.
    root.querySelectorAll('.reset').forEach((btn) => {
      btn.onclick = () => {
        const target = rows.find((r) => r.id === btn.dataset.id);
        openConfirmModal({
          title: `Đặt lại mật khẩu ${activeRole === 'COACH' ? 'Coach' : 'Hội viên'}: ${target?.fullName || ''}`,
          subtitle: 'Thu hồi toàn bộ phiên cũ và hiển thị mật khẩu cấp lại một lần',
          impactHtml: `<div class="field">
            <label class="field-label" for="reset-account-password">Mật khẩu mới (tùy chọn)</label>
            <input id="reset-account-password" class="form-control" type="password" autocomplete="new-password" minlength="8" aria-describedby="reset-account-password-hint" />
            <p id="reset-account-password-hint" class="field-hint">Ít nhất 8 ký tự, gồm chữ hoa, chữ thường và số; tối đa 72 byte. Để trống để hệ thống sinh mật khẩu tạm.</p>
          </div>`,
          bannerHtml: renderBanner({
            kind: 'warn',
            iconName: 'key',
            title: 'Thu hồi phiên ngay lập tức (S5)',
            text: 'Tài khoản dùng mật khẩu cấp lại để đăng nhập. Hãy nhắc người dùng đổi mật khẩu sau khi nhận bàn giao. Mật khẩu không được ghi vào Audit Log.',
          }),
          confirmLabel: 'Đặt lại mật khẩu',
          confirmVariant: 'primary',
          confirmIcon: 'key',
          onConfirm: async ({ controller }) => {
            const password = controller.dialog.querySelector('#reset-account-password')?.value || '';
            if (password && (password.length < 8 || !/[a-z]/.test(password) || !/[A-Z]/.test(password)
              || !/[0-9]/.test(password) || new TextEncoder().encode(password).length > 72)) {
              throw new Error('Mật khẩu cần ít nhất 8 ký tự gồm chữ hoa, chữ thường và số, tối đa 72 byte.');
            }
            const res = await api(`/admin/users/${encodeURIComponent(btn.dataset.id)}/password-resets`, 'POST', password ? { password } : {});
            const tempPw = res?.data?.temporaryPassword || '';
            const reminder = res?.data?.reminder || DEFAULT_TEMP_PW_REMINDER;

            // Replace modal contents with one-time password reveal modal
            openModal({
              title: `Mật khẩu cấp lại (1 lần) · ${target?.fullName || ''}`,
              subtitle: 'Chỉ hiển thị một lần duy nhất — vui lòng bàn giao qua kênh nội bộ',
              bodyHtml: `<div class="meta-modal-body">
                ${renderBanner({
                  kind: 'warn',
                  iconName: 'key',
                  title: 'Lưu ý bảo mật',
                  text: reminder,
                })}
                <div class="impact-box" style="flex-direction:row;align-items:center;justify-content:space-between;gap:12px">
                  <div>
                    <div class="field-hint">Mật khẩu cấp lại (1 lần)</div>
                    <code id="temp-pw-value" class="tabular" style="font-size:20px;font-weight:800;letter-spacing:0.04em;color:var(--meta-text-strong)">${esc(tempPw)}</code>
                  </div>
                  <button type="button" class="btn btn-primary btn-sm" id="copy-temp-pw">${icon('copy', 15)} Sao chép</button>
                </div>
              </div>`,
              footerHtml: '<button type="button" class="btn btn-ghost" data-close-modal>Đã bàn giao · Đóng</button>',
              onMount(revealCtrl) {
                const copyBtn = revealCtrl.dialog.querySelector('#copy-temp-pw');
                if (copyBtn) {
                  copyBtn.onclick = () => {
                    globalThis.navigator?.clipboard?.writeText?.(tempPw).catch?.(() => {});
                    toast('Đã sao chép mật khẩu tạm vào clipboard.');
                  };
                }
              },
            });
            return false; // We already replaced the modal; don't close the new reveal modal!
          },
        });
      };
    });

    // 5. Lock Impact Modal (GET /admin/users/:id/lock-preview + D1/D4) & Unlock Modal (D1/D4)
    root.querySelectorAll('.toggle').forEach((btn) => {
      btn.onclick = async () => {
        const target = rows.find((r) => r.id === btn.dataset.id);
        const isLock = btn.dataset.status === 'ACTIVE';

        if (isLock) {
          let preview = null;
          try {
            const previewRes = await api(`/admin/users/${encodeURIComponent(btn.dataset.id)}/lock-preview`);
            preview = previewRes?.data || null;
          } catch {
            preview = null;
          }

          const { bannerHtml, impactHtml } = buildLockPreviewImpactHtml(activeRole, target, preview);
          openConfirmModal({
            title: activeRole === 'COACH'
              ? `Khóa tài khoản Coach: ${target?.fullName || ''}`
              : `Khóa tài khoản Hội viên: ${target?.fullName || ''}`,
            subtitle: activeRole === 'COACH'
              ? 'Hành động rủi ro cao · Kiểm tra tác động COACH_LOCKED trước khi xác nhận'
              : 'Hành động rủi ro cao · Quy tắc D4 (MEMBER_LOCKED)',
            bannerHtml,
            impactHtml,
            requireReason: true,
            reasonLabel: 'Lý do khóa tài khoản (bắt buộc 1–500 ký tự)',
            reasonPlaceholder: activeRole === 'COACH'
              ? 'Ví dụ: Coach nghỉ phép đột xuất dài ngày / vi phạm quy chuẩn…'
              : 'Ví dụ: Vi phạm nội quy phòng tập…',
            confirmLabel: activeRole === 'COACH' ? 'Xác nhận khóa Coach' : 'Xác nhận khóa Member (D4)',
            confirmVariant: 'danger-solid',
            confirmIcon: 'lock',
            onConfirm: async ({ reason }) => {
              const res = await api(`/admin/users/${encodeURIComponent(btn.dataset.id)}/status`, 'PATCH', {
                status: 'DISABLED',
                reason,
              });
              const summary = formatEffectsSummary(activeRole, true, res?.data?.effects);
              await reloadWith({ page: state.page });
              notice(summary, 'warn');
            },
          });
          return;
        }

        // Unlock Modal (D1 auto-restore for Coach / D4 restore for Member — NO lock reason sent)
        let unlockPreview = null;
        if (activeRole === 'COACH') {
          try {
            const detailRes = await api(`/admin/users/${encodeURIComponent(btn.dataset.id)}`);
            unlockPreview = detailRes?.data || null;
          } catch {
            unlockPreview = null;
          }
        }

        const waitingCount = Number(
          unlockPreview?.openIncidentsCount
          ?? unlockPreview?.coachLockedCount
          ?? unlockPreview?.pausedRelationshipsCount
          ?? 0,
        );
        const bannerHtml = activeRole === 'COACH'
          ? renderBanner({
            kind: 'success',
            iconName: 'unlock',
            title: 'Quy tắc D1: Tự động khôi phục hội viên đang chờ',
            textHtml: 'Mọi hội viên còn ở trạng thái <code>COACH_LOCKED</code> (chưa chuyển Coach, chưa hoàn mô phỏng) sẽ được tự động khôi phục và cộng bù ngày đóng băng <strong>đúng 1 lần</strong>.',
          })
          : renderBanner({
            kind: 'success',
            iconName: 'unlock',
            title: 'Quy tắc D4: Khôi phục tài khoản Hội viên',
            textHtml: 'Hệ thống đối soát hạn gói Gym và gói Coach ngay lập tức: khôi phục <code>ACTIVE</code> nếu còn hạn, hoặc chuyển <code>MEMBERSHIP_EXPIRED</code> / <code>ENDED</code> tương ứng (không cộng bù ngày).',
          });

        const impactHtml = activeRole === 'COACH'
          ? `<div class="impact-box">
            <div class="impact-row"><span class="impact-key">Huấn luyện viên</span><span class="impact-val">${esc(target?.fullName || '')}</span></div>
            ${waitingCount > 0 ? `<div class="impact-row"><span class="impact-key">Hội viên chờ khôi phục</span><span class="impact-val tabular">${waitingCount} hội viên</span></div>` : ''}
            <div class="impact-row"><span class="impact-key">Bù đóng băng</span><span class="impact-val" style="color:var(--meta-success)">Cộng đúng 1 lần theo ngày lịch VN</span></div>
            <div class="impact-row"><span class="impact-key">Không ảnh hưởng</span><span class="impact-val">Hội viên đã chuyển Coach hoặc đã hoàn tiền mô phỏng</span></div>
          </div>`
          : `<div class="impact-box">
            <div class="impact-row"><span class="impact-key">Hội viên</span><span class="impact-val">${esc(target?.fullName || '')}</span></div>
            <div class="impact-row"><span class="impact-key">Trạng thái sau mở khóa</span><span class="impact-val">${statusBadge('ACTIVE')}</span></div>
          </div>`;

        openConfirmModal({
          title: activeRole === 'COACH'
            ? `Mở khóa Coach: ${target?.fullName || ''} (D1 Auto-restore)`
            : `Mở khóa Hội viên: ${target?.fullName || ''} (D4)`,
          subtitle: 'Xác nhận khôi phục quyền hoạt động cho tài khoản này',
          bannerHtml,
          impactHtml,
          requireReason: false,
          confirmLabel: activeRole === 'COACH' ? 'Xác nhận mở khóa (D1)' : 'Xác nhận mở khóa (D4)',
          confirmVariant: 'success',
          confirmIcon: 'unlock',
          onConfirm: async () => {
            const res = await api(`/admin/users/${encodeURIComponent(btn.dataset.id)}/status`, 'PATCH', {
              status: 'ACTIVE',
            });
            const summary = formatEffectsSummary(activeRole, false, res?.data?.effects);
            await reloadWith({ page: state.page });
            notice(summary, 'success');
          },
        });
      };
    });
    };

    const loadTable = async () => {
      const seq = ++requestSeq;
      if (activeController) activeController.abort();
      activeController = typeof globalThis.AbortController === 'function' ? new globalThis.AbortController() : null;

      const tableRegion = root.querySelector('#acc-table-region');
      if (tableRegion?.style) tableRegion.style.opacity = '0.6';

      try {
        const query = buildQuery({
          role: activeRole,
          status: state.statusFilter,
          search: state.search,
          page: state.page,
          pageSize: state.pageSize,
          ...(state.fromDate ? { from: state.fromDate } : {}),
          ...(state.toDate ? { to: state.toDate } : {}),
          ...(activeRole === 'MEMBER' && state.hasGym ? { hasGym: 1 } : {}),
          ...(activeRole === 'MEMBER' && state.hasCoach ? { hasCoach: 1 } : {}),
          ...(activeRole === 'MEMBER' && state.hasFaceId ? { hasFaceId: state.hasFaceId } : {}),
          ...(activeRole === 'COACH' && state.hasAvailableSlots ? { hasAvailableSlots: 1 } : {}),
        });
        const result = await api(`/admin/users${query}`, 'GET', undefined, { signal: activeController?.signal });
        if (seq !== requestSeq) return;

        const rows = result?.data || [];
        const pagination = result?.pagination || {
          page: state.page,
          pageSize: state.pageSize,
          totalItems: rows.length,
          totalPages: 1,
        };
        currentRows = rows;
        if (exportBtn) exportBtn.disabled = rows.length === 0;
        if (tableRegion) {
          tableRegion.innerHTML = buildTableHtml(rows, pagination);
          if (tableRegion.style) tableRegion.style.opacity = '';
        }
        bindTableEvents(rows, pagination);
      } catch (error) {
        if (error?.code === 'ABORTED' || seq !== requestSeq) return;
        if (tableRegion?.style) tableRegion.style.opacity = '';
        if (tableRegion) {
          tableRegion.innerHTML = renderErrorState({ title: 'Không tải được danh sách tài khoản', message: error.message });
          const retry = tableRegion.querySelector('#retry-load-btn');
          if (retry) retry.onclick = () => loadTable();
        }
      }
    };

    await loadTable();
}

export { buildHash };
