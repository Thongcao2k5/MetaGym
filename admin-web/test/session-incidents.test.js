import assert from 'node:assert/strict';
import test from 'node:test';

import { createDomEnvironment, flush, jsonResponse } from './helpers/dom-harness.js';
import { icon } from '../src/components/icons.js';
import { NAV_GROUPS, renderShell } from '../src/components/layout.js';
import { renderCoachSchedulePage } from '../src/pages/coach-schedule.js';
import { destroyDashboardChart, renderDashboardPage } from '../src/pages/dashboard.js';
import { renderSessionIncidentsPage } from '../src/pages/session-incidents.js';
import { setCurrentUser, setToken } from '../src/services/api.js';
import { hasPermission, isStrictAdmin } from '../src/services/permissions.js';
import {
  buildSessionIncidentQuery,
  cancelReasonLabel,
  CREDIT_ACTION_OPTIONS,
  creditActionLabel,
  creditStatusLabel,
  desiredOutcomeLabel,
  entryTypeLabel,
  FOLLOW_UP_ACTION_OPTIONS,
  followUpActionLabel,
  getMonitoringFlags,
  incidentStatusLabel,
  isOfflineEntry,
  ISSUE_TYPE_OPTIONS,
  issueTypeLabel,
  projectResolutionImpact,
  proposalStatusLabel,
  proposalTypeLabel,
  reconciliationFlagLabel,
  roleLabel,
  sessionOutcomeLabel,
  sessionStatusLabel,
  SETTLEMENT_FILTER_OPTIONS,
  settlementTypeLabel,
  SOURCE_CHANNEL_OPTIONS,
  sourceChannelLabel,
} from '../src/services/session-incidents.js';
import { parseHash } from '../src/state/router.js';

const RAW_ENUM_LEAK_RE = /\b(?:BOOKED|AWAITING_CONFIRMATION|OVERDUE_ADMIN_REVIEW|COMPLETED|CANCELLED|MEMBER_NO_SHOW|COACH_FAULT|SUBMITTED|AWAITING_EXPLANATION|ADMIN_REVIEW|RESOLVED|UNCHARGED|HELD|CHARGED|REFUNDED|SELF_AGREED|ADMIN_DECIDED|NO_SHOW|STOPPED_EARLY|DISTRACTED|INAPPROPRIATE_BEHAVIOR|OVERDUE_REVIEW|NEEDS_RECONCILIATION|UNRECOVERABLE_USED_CREDIT|REFUND_CREDIT|RELEASE_HOLD_CANCEL|MEMBER_NO_SHOW_CHARGE|CONFIRM_COMPLETED|CHARGE_HELD|KEEP_CHARGED|ALLOW_REBOOK|NO_CREDIT_CHANGE|SAME_DAY_MAKEUP|ACCEPTED_AWAITING_EXECUTION|OFFLINE_STATEMENT|CONDUCT_MONITORING|TRANSFER_COACH|END_RELATIONSHIP)\b/;

test('Session Incidents label helpers emit pure Vietnamese with zero raw English enum leaks', () => {
  const labels = [
    sessionStatusLabel('BOOKED'),
    sessionStatusLabel('AWAITING_CONFIRMATION'),
    sessionStatusLabel('OVERDUE_ADMIN_REVIEW'),
    sessionStatusLabel('COMPLETED'),
    sessionStatusLabel('CANCELLED'),
    sessionStatusLabel('AWAITING_CONFIRMATION', { overdue24h: true }),
    cancelReasonLabel('MEMBER_NO_SHOW'),
    cancelReasonLabel('COACH_FAULT'),
    cancelReasonLabel('MUTUAL_AGREEMENT'),
    incidentStatusLabel('SUBMITTED'),
    incidentStatusLabel('AWAITING_EXPLANATION'),
    incidentStatusLabel('ADMIN_REVIEW'),
    incidentStatusLabel('RESOLVED'),
    creditStatusLabel('UNCHARGED'),
    creditStatusLabel('HELD'),
    creditStatusLabel('CHARGED'),
    creditStatusLabel('REFUNDED'),
    settlementTypeLabel('SELF_AGREED'),
    settlementTypeLabel('ADMIN_DECIDED'),
    ...ISSUE_TYPE_OPTIONS.map((o) => issueTypeLabel(o.value)),
    ...CREDIT_ACTION_OPTIONS.map((o) => creditActionLabel(o.value)),
    ...FOLLOW_UP_ACTION_OPTIONS.map((o) => followUpActionLabel(o.value)),
    reconciliationFlagLabel('NEEDS_RECONCILIATION'),
    reconciliationFlagLabel('UNRECOVERABLE_USED_CREDIT'),
    proposalTypeLabel('REFUND_AND_CANCEL'),
    proposalTypeLabel('SAME_DAY_MAKEUP'),
    proposalTypeLabel('CONFIRM_COMPLETED'),
    proposalTypeLabel('CHARGE_MEMBER_NO_SHOW'),
    proposalStatusLabel('PENDING'),
    proposalStatusLabel('ACCEPTED_AWAITING_EXECUTION'),
    proposalStatusLabel('CONFIRMED_EXECUTED'),
    proposalStatusLabel('ACCEPTED_SETTLED'),
    proposalStatusLabel('DECLINED'),
    proposalStatusLabel('SUPERSEDED'),
    entryTypeLabel('ORIGINAL_REPORT'),
    entryTypeLabel('EXPLANATION'),
    entryTypeLabel('SUPPLEMENT'),
    entryTypeLabel('OFFLINE_STATEMENT'),
    entryTypeLabel('RECONSIDERATION'),
    sessionOutcomeLabel('CONTINUED'),
    sessionOutcomeLabel('STOPPED'),
    sessionOutcomeLabel('NOT_HAPPENED'),
    desiredOutcomeLabel('EXPLANATION'),
    desiredOutcomeLabel('RESCHEDULE_MAKEUP'),
    desiredOutcomeLabel('REFUND_CREDIT'),
    desiredOutcomeLabel('CHANGE_COACH'),
    roleLabel('MEMBER'),
    roleLabel('COACH'),
    roleLabel('ADMIN'),
    ...SOURCE_CHANNEL_OPTIONS.map((o) => sourceChannelLabel(o.value)),
    ...SETTLEMENT_FILTER_OPTIONS.map((o) => o.label),
    ...getMonitoringFlags({ conductMonitoringFlag: true, selfRefundMonitoringFlag: true, reconciliationFlag: true }),
  ];

  for (const label of labels) {
    assert.ok(label && label.trim().length > 0, 'Label must not be empty');
    assert.equal(RAW_ENUM_LEAK_RE.test(label), false, `Found raw English enum leak in "${label}"`);
    assert.equal(/\([A-Z_]{3,}\)/.test(label), false, `Found parenthesized enum code in "${label}"`);
  }

  assert.deepEqual(
    getMonitoringFlags({ conduct_monitoring_flag: true, self_refund_monitoring_flag: true }),
    ['Theo dõi tác phong Coach', 'Giám sát hoàn lượt tự thỏa thuận'],
  );

  assert.equal(isOfflineEntry({ entryType: 'INITIAL_REPORT', sourceChannel: 'APP' }), false);
  assert.equal(isOfflineEntry({ entryType: 'EXPLANATION', sourceChannel: 'APP' }), false);
  assert.equal(isOfflineEntry({ entryType: 'OFFLINE_STATEMENT', sourceChannel: 'APP' }), true);
  assert.equal(isOfflineEntry({ entryType: 'EXPLANATION', sourceChannel: 'HOTLINE' }), true);
});

test('projectResolutionImpact computes exact credit deltas and preserves COMPLETED on refund', () => {
  // Member no-show from HELD -> CHARGED (-1 available, +1 used, CANCELLED · MEMBER_NO_SHOW)
  const noShow = projectResolutionImpact({
    bookingStatus: 'AWAITING_CONFIRMATION',
    incidentStatus: 'ADMIN_REVIEW',
    creditStatus: 'HELD',
    currentAvailable: 4,
    decisionCode: 'MEMBER_NO_SHOW_CHARGE',
  });
  assert.equal(noShow.nextSessionStatus, 'CANCELLED');
  assert.equal(noShow.nextCancelReason, 'MEMBER_NO_SHOW');
  assert.equal(noShow.afterCancelReasonLabel, 'Hội viên vắng mặt');
  assert.equal(noShow.nextCreditStatus, 'CHARGED');
  assert.equal(noShow.availableDelta, -1);
  assert.equal(noShow.usedDelta, 1);
  assert.equal(noShow.nextAvailable, 3);

  // Refunding already-CHARGED completed session restores 1 available & keeps COMPLETED (§9)
  const refundCompleted = projectResolutionImpact({
    bookingStatus: 'COMPLETED',
    incidentStatus: 'ADMIN_REVIEW',
    creditStatus: 'CHARGED',
    currentAvailable: 4,
    decisionCode: 'REFUND_CREDIT',
  });
  assert.equal(refundCompleted.nextSessionStatus, 'COMPLETED');
  assert.equal(refundCompleted.nextCreditStatus, 'REFUNDED');
  assert.equal(refundCompleted.availableDelta, 1);
  assert.equal(refundCompleted.usedDelta, -1);
  assert.equal(refundCompleted.nextAvailable, 5);

  // Releasing HELD credit does NOT over-credit available
  const releaseHeld = projectResolutionImpact({
    bookingStatus: 'AWAITING_CONFIRMATION',
    incidentStatus: 'ADMIN_REVIEW',
    creditStatus: 'HELD',
    currentAvailable: 4,
    decisionCode: 'RELEASE_HOLD_CANCEL',
  });
  assert.equal(releaseHeld.nextSessionStatus, 'CANCELLED');
  assert.equal(releaseHeld.nextCreditStatus, 'REFUNDED');
  assert.equal(releaseHeld.availableDelta, 0);
  assert.equal(releaseHeld.nextAvailable, 4);

  // Confirming completed deducts 1 credit from HELD
  const confirmDone = projectResolutionImpact({
    bookingStatus: 'AWAITING_CONFIRMATION',
    incidentStatus: 'ADMIN_REVIEW',
    creditStatus: 'HELD',
    currentAvailable: 4,
    decisionCode: 'CONFIRM_COMPLETED',
  });
  assert.equal(confirmDone.nextSessionStatus, 'COMPLETED');
  assert.equal(confirmDone.nextCreditStatus, 'CHARGED');
  assert.equal(confirmDone.availableDelta, -1);
  assert.equal(confirmDone.nextAvailable, 3);

  // Keeping CHARGED stays CHARGED with 0 delta
  const keepCharged = projectResolutionImpact({
    bookingStatus: 'COMPLETED',
    incidentStatus: 'ADMIN_REVIEW',
    creditStatus: 'CHARGED',
    currentAvailable: 3,
    decisionCode: 'KEEP_CHARGED',
  });
  assert.equal(keepCharged.nextCreditStatus, 'CHARGED');
  assert.equal(keepCharged.availableDelta, 0);
  assert.equal(keepCharged.nextAvailable, 3);
});

test('buildSessionIncidentQuery emits exact backend query param names (#34)', () => {
  assert.equal(buildSessionIncidentQuery({
    search: '   ',
    settlementType: 'ALL',
    status: 'ALL',
    issueType: 'ALL',
    slaOverdue: false,
  }), '');

  const qs = buildSessionIncidentQuery({
    search: 'Minh Anh',
    settlementType: 'MONITORING',
    status: 'ADMIN_REVIEW',
    issueType: 'INAPPROPRIATE_BEHAVIOR',
    dateFrom: '2026-12-01',
    dateTo: '2026-12-24',
    slaOverdue: true,
  });
  const parsed = new URLSearchParams(qs);
  assert.equal(parsed.get('q'), 'Minh Anh');
  assert.equal(parsed.get('monitoringOnly'), 'true');
  assert.equal(parsed.get('settlementType'), null);
  assert.equal(parsed.get('status'), 'ADMIN_REVIEW');
  assert.equal(parsed.get('issueType'), 'INAPPROPRIATE_BEHAVIOR');
  assert.equal(parsed.get('from'), '2026-12-01');
  assert.equal(parsed.get('to'), '2026-12-24');
  assert.equal(parsed.get('overdueSlaOnly'), 'true');

  const qsSelf = new URLSearchParams(buildSessionIncidentQuery({ settlementType: 'SELF_AGREED' }));
  assert.equal(qsSelf.get('settlementType'), 'SELF_AGREED');
});

test('Router supports #/admin/session-incidents/:id deep link & strict ADMIN gating blocks non-ADMIN staff (§10.6)', async () => {
  assert.equal(NAV_GROUPS.length, 7);
  const opsItems = NAV_GROUPS[0].items.map((i) => i.id);
  assert.deepEqual(opsItems, ['dashboard', 'coach-incidents', 'terminations', 'session-incidents', 'simulated-refunds']);
  assert.equal(parseHash('#/admin/session-incidents').section, 'session-incidents');
  assert.equal(parseHash('#/admin/phan-anh').section, 'session-incidents');
  const deep = parseHash('#/admin/session-incidents/inc-abc-123');
  assert.equal(deep.section, 'session-incidents');
  assert.equal(deep.params.get('id'), 'inc-abc-123');

  const adminUser = { role: 'ADMIN', staffPosition: 'ADMIN', permissions: ['*'] };
  const managerUser = { role: 'STAFF', staffPosition: 'MANAGER', permissions: ['dashboard:read', 'incidents:read', 'disputes:read'] };
  const receptionistUser = { role: 'STAFF', staffPosition: 'RECEPTIONIST' };

  assert.equal(isStrictAdmin(adminUser), true);
  assert.equal(isStrictAdmin(managerUser), false);
  assert.equal(isStrictAdmin(receptionistUser), false);
  assert.equal(isStrictAdmin(null), false);

  assert.equal(hasPermission('session-incidents:manage', adminUser), true);
  assert.equal(hasPermission('session-incidents:manage', managerUser), false);
  assert.equal(hasPermission('session-incidents:manage', receptionistUser), false);
  assert.equal(hasPermission('coach-bookings:review', managerUser), false);
  assert.equal(hasPermission('session-incidents:manage', null), false);

  const env = createDomEnvironment({ hash: '#/admin/session-incidents', token: 'tok-mgr' });
  setToken('tok-mgr');
  setCurrentUser(managerUser);
  let apiCalled = false;
  globalThis.fetch = async () => {
    apiCalled = true;
    throw new Error('Non-ADMIN must not call admin session-incidents API');
  };

  const shell = (opts) => renderShell({ root: env.root, user: managerUser, ...opts });
  await renderSessionIncidentsPage({ root: env.root, params: new URLSearchParams(), shell });
  assert.equal(apiCalled, false);
  assert.equal(env.root.querySelector('a.meta-nav-item[href="#/admin/session-incidents"]'), null);
  assert.equal(env.root.innerHTML.includes('403'), true);

  await renderCoachSchedulePage({ root: env.root, params: new URLSearchParams({ tab: 'review' }), shell });
  assert.equal(apiCalled, false);
  assert.equal(env.root.innerHTML.includes('403'), true);
});

test('Admin Session Incidents A2/A3 aligns with locked backend payloads (decisionCode, subjectPartyRole, HOTLINE, reopen)', async () => {
  const adminUser = { id: 'adm-1', role: 'ADMIN', staffPosition: 'ADMIN', permissions: ['*'], fullName: 'Quản trị viên A', email: 'admin@metagym.vn' };
  const env = createDomEnvironment({ hash: '#/admin/session-incidents', token: 'tok-adm' });
  setToken('tok-adm');
  setCurrentUser(adminUser);

  const sampleUuid = '6f2e91c4-48a1-4b8d-93d0-2c417b9081a1';
  const calls = [];
  let detailMode = 'open';

  const buildDetail = () => ({
    id: 'inc-201',
    caseCode: 'PA-2026-014',
    bookingId: sampleUuid,
    memberName: 'Nguyễn Minh Anh',
    coachName: 'Lê Nam',
    sessionStartsAt: '2026-12-23T10:00:00Z',
    sessionEndsAt: '2026-12-23T11:30:00Z',
    bookingStatus: 'AWAITING_CONFIRMATION',
    incidentStatus: detailMode === 'resolved' ? 'RESOLVED' : 'ADMIN_REVIEW',
    creditStatus: detailMode === 'open' ? 'HELD' : 'CHARGED',
    primaryIssueType: 'NO_SHOW',
    issueTypes: ['NO_SHOW'],
    conductMonitoringFlag: true,
    selfRefundMonitoringFlag: false,
    explanationDeadlineAt: '2026-12-24T12:10:00Z',
    adminSlaDeadlineAt: '2026-12-25T12:10:00Z',
    isOverdueSla: detailMode === 'open',
    packageSummary: { planName: 'Gói Coach 12 buổi', remainingSessions: detailMode === 'open' ? 4 : 3, totalSessions: 12 },
    entries: [
      {
        id: 'e-1',
        entryType: 'INITIAL_REPORT',
        authorRole: 'COACH',
        authorName: 'Lê Nam',
        issueTypes: ['NO_SHOW'],
        sourceChannel: 'APP',
        sessionOutcome: 'NOT_HAPPENED',
        desiredOutcomes: ['EXPLANATION'],
        content: 'Đã chờ đủ 15 phút nhưng không thấy hội viên.',
        createdAt: '2026-12-23T12:10:00Z',
      },
    ],
    evidence: [
      { id: 'ev-active', originalFilename: 'anh-cho.webp', uploaderRole: 'COACH', fileSizeBytes: 120000, status: 'ATTACHED' },
      { id: 'ev-purged', originalFilename: 'anh-cu.webp', uploaderRole: 'MEMBER', fileSizeBytes: 90000, status: 'PURGED', purgedAt: '2026-12-24T01:00:00Z', expiredLabel: 'Bằng chứng đã hết thời hạn lưu' },
    ],
    proposals: [],
    previousResolutions: detailMode === 'reopened'
      ? [{ cycleNumber: 1, decisionCode: 'MEMBER_NO_SHOW_CHARGE', reason: 'Kết luận lần 1', resolvedByName: 'Admin A', createdAt: '2026-12-23T14:00:00Z' }]
      : [],
    currentResolution: detailMode === 'resolved'
      ? { decisionCode: 'MEMBER_NO_SHOW_CHARGE', followUpAction: 'CONDUCT_MONITORING', reason: 'Xác nhận hội viên vắng mặt sau 15 phút chờ', decidedByName: 'Quản trị viên B', createdAt: '2026-12-24T04:00:00Z' }
      : null,
    auditLogs: [{ actorName: 'Coach Lê Nam', summary: 'Mở hồ sơ phản ánh', createdAt: '2026-12-23T12:10:00Z' }],
  });

  globalThis.fetch = async (url, opts = {}) => {
    const u = new URL(url, 'http://localhost');
    const method = opts.method || 'GET';
    calls.push({ method, path: u.pathname, search: u.search, body: opts.body ? JSON.parse(opts.body) : null });

    if (u.pathname === '/api/v1/admin/session-incidents' && method === 'GET') {
      return jsonResponse({ data: [buildDetail()] });
    }
    if (u.pathname === '/api/v1/admin/session-incidents/inc-201' && method === 'GET') {
      return jsonResponse({ data: buildDetail() });
    }
    if (u.pathname === '/api/v1/admin/session-incidents/inc-201/offline-statements' && method === 'POST') {
      return jsonResponse({ data: { id: 'exp-off-1' } }, 201);
    }
    if (u.pathname === '/api/v1/admin/session-incidents/inc-201/resolve' && method === 'POST') {
      detailMode = 'resolved';
      return jsonResponse({ data: buildDetail() });
    }
    if (u.pathname === '/api/v1/admin/session-incidents/inc-201/reopen' && method === 'POST') {
      detailMode = 'reopened';
      return jsonResponse({ data: buildDetail() });
    }
    throw new Error(`Unexpected ${method} ${u.pathname}`);
  };

  const shell = (opts) => renderShell({ root: env.root, user: adminUser, ...opts });

  assert.equal(icon('flag', 17).includes('<path'), true, 'flag icon SVG must be defined in icons.js');

  // 1. A2 List View (clean single-status column; full 3-status & monitoring stay inside A3)
  await renderSessionIncidentsPage({ root: env.root, params: new URLSearchParams(), shell });
  assert.ok(env.root.querySelector('a.meta-nav-item[href="#/admin/session-incidents"]'));
  const a2TableHtml = env.root.querySelector('.si-table').innerHTML;
  assert.equal(a2TableHtml.includes('<th>Trạng thái</th>'), true);
  assert.equal(a2TableHtml.includes('tách biệt'), false);
  assert.equal(a2TableHtml.includes('PA-2026-014'), true);
  assert.equal(a2TableHtml.includes('Admin xem xét'), true);
  assert.equal(a2TableHtml.includes('Theo dõi tác phong Coach'), false, 'Monitoring badge belongs in A3 detail, not A2 status cell');
  assert.equal(a2TableHtml.includes('Quá hạn 48g'), true);
  assert.equal(a2TableHtml.includes('23/12/2026'), true);
  assert.equal(a2TableHtml.includes('17:00 – 18:30'), true);
  assert.equal(a2TableHtml.includes('17:00 · 23/12/2026'), false);
  assert.equal(a2TableHtml.includes(sampleUuid), false);
  assert.equal(RAW_ENUM_LEAK_RE.test(a2TableHtml), false);

  // 2. Open A3 Detail View (full 3-status pills & monitoring badge preserved)
  env.root.querySelector('[data-open-inc="inc-201"]').click();
  await flush();
  assert.equal(env.root.innerHTML.includes('Theo dõi tác phong Coach'), true);
  assert.equal(env.root.innerHTML.includes('BƯỚC 1 · Chọn quyết định lượt'), true);
  assert.equal(env.root.innerHTML.includes('BƯỚC 2 · Biện pháp'), true);
  assert.equal(env.root.innerHTML.includes('BƯỚC 3 · Xem tác động'), true);
  assert.equal(env.root.innerHTML.includes('Bằng chứng đã hết thời hạn lưu'), true);
  assert.equal(env.root.innerHTML.includes('Không hiển thị nhật ký tập luyện'), true);
  assert.equal(env.root.innerHTML.includes('Báo cáo gốc'), true);
  assert.equal(env.root.innerHTML.includes('Giải trình &amp; Bổ sung'), true);
  assert.equal(env.root.innerHTML.includes('Diễn biến: Không diễn ra'), true);
  assert.equal(env.root.innerHTML.includes('Được giải thích'), true);
  assert.equal(env.root.innerHTML.includes('Ngoại tuyến ·'), false, 'sourceChannel=APP must never display offline badge');
  assert.equal(env.root.innerHTML.includes('23/12/2026 · 17:00 – 18:30'), true);
  assert.ok(env.root.querySelector('.si-entry-card.is-original'), 'INITIAL_REPORT must render with is-original class');

  // 3. Offline statement modal (exact backend strictObject payload)
  env.root.querySelector('#si-offline-btn').click();
  const offForm = env.modalDialog.querySelector('#si-offline-form');
  offForm.querySelector('#si-off-content').value = 'Hội viên gọi điện báo lý do bất khả kháng.';
  offForm.querySelector('#si-off-content').dispatchEvent({ type: 'input' });
  offForm.dispatchEvent({ type: 'submit' });
  await flush();
  const offCall = calls.find((c) => c.method === 'POST' && c.path.endsWith('/offline-statements'));
  assert.ok(offCall);
  assert.equal(offCall.body.subjectPartyRole, 'MEMBER');
  assert.equal(offCall.body.sourceChannel, 'HOTLINE');

  // 4. Resolve with MEMBER_NO_SHOW_CHARGE & verify live projection + strict payload
  const actionSelect = env.root.querySelector('#si-credit-action');
  actionSelect.value = 'MEMBER_NO_SHOW_CHARGE';
  actionSelect.dispatchEvent({ type: 'change' });
  const followUpSelect = env.root.querySelector('#si-follow-up');
  followUpSelect.value = 'CONDUCT_MONITORING';
  followUpSelect.dispatchEvent({ type: 'change' });
  const reasonEl = env.root.querySelector('#si-resolve-reason');
  reasonEl.value = 'Xác nhận hội viên vắng mặt sau 15 phút chờ.';
  reasonEl.dispatchEvent({ type: 'input' });
  assert.equal(env.root.querySelector('#si-impact-slot').innerHTML.includes('3 lượt'), true);
  assert.equal(env.root.querySelector('#si-impact-slot').innerHTML.includes('Hội viên vắng mặt'), true);

  env.root.querySelector('#si-resolve-btn').click();
  env.modalDialog.querySelector('#meta-confirm-form').dispatchEvent({ type: 'submit' });
  await flush();
  const resolveCall = calls.find((c) => c.method === 'POST' && c.path.endsWith('/resolve'));
  assert.ok(resolveCall);
  assert.equal(resolveCall.body.decisionCode, 'MEMBER_NO_SHOW_CHARGE');
  assert.equal(resolveCall.body.followUpAction, 'CONDUCT_MONITORING');
  assert.equal(resolveCall.body.sessionCancelReason, 'MEMBER_NO_SHOW');
  assert.equal(env.root.innerHTML.includes('Kết luận đã lưu'), true);
  assert.equal(env.root.innerHTML.includes('Quản trị viên B'), true);

  // 5. Reopen modal (§10.7) preserves old conclusion
  env.root.querySelector('#si-reopen-btn').click();
  const reopenTextarea = env.modalDialog.querySelector('#meta-confirm-reason');
  reopenTextarea.value = 'Có chứng cứ mới từ hội viên.';
  reopenTextarea.dispatchEvent({ type: 'input' });
  env.modalDialog.querySelector('#meta-confirm-form').dispatchEvent({ type: 'submit' });
  await flush();
  const reopenCall = calls.find((c) => c.method === 'POST' && c.path.endsWith('/reopen'));
  assert.ok(reopenCall);
  assert.equal(reopenCall.body.placeHoldIfAvailable, true);
  assert.equal(reopenCall.body.requestExplanationFrom, 'BOTH');
  assert.equal(env.root.innerHTML.includes('Kết luận trước đó (được giữ nguyên)'), true);
});

test('Dashboard shows distinct clickable session-incident & overdue >24h KPIs for ADMIN', async () => {
  const adminUser = { id: 'adm-1', role: 'ADMIN', staffPosition: 'ADMIN', permissions: ['*'], fullName: 'Admin', email: 'admin@metagym.vn' };
  const env = createDomEnvironment({ hash: '#/admin/dashboard', token: 'tok-adm' });
  setToken('tok-adm');
  setCurrentUser(adminUser);

  globalThis.fetch = async (url) => {
    const pathname = new URL(url, 'http://localhost').pathname;
    if (pathname === '/api/v1/admin/dashboard') {
      return jsonResponse({
        data: {
          from: '2026-12-01',
          to: '2026-12-24',
          members: { active: 10, disabled: 0 },
          coaches: { active: 3, disabled: 0 },
          activeMemberships: 8,
          activeCoachRelationships: 4,
          actionQueue: { coachLockedWaitingCount: 1, disputedTerminationCount: 1 },
          sessionIncidents: {
            pendingCount: 3,
            overdueSlaCount: 1,
            monitoringCount: 2,
            overdueUnconfirmedBookingsCount: 2,
          },
          revenue: { grossRevenue: 0, netRevenue: 0, totalSimulatedRefunds: 0, byDay: [] },
          analytics: {},
        },
      });
    }
    throw new Error(`Unexpected ${pathname}`);
  };

  await renderDashboardPage({
    root: env.root,
    params: new URLSearchParams(),
    shell: (opts) => renderShell({ root: env.root, user: adminUser, ...opts }),
    ChartCtor: null,
  });

  const html = env.root.innerHTML;
  assert.equal(html.includes('Phản ánh buổi tập cần xử lý'), true);
  assert.equal(html.includes('1 quá hạn 48 giờ · 2 cảnh báo giám sát'), true);
  assert.equal(html.includes('Buổi tập quá hạn &gt;24h chưa xác nhận'), true);
  assert.equal(html.includes('#/admin/session-incidents'), true);
  assert.equal(html.includes('#/admin/coach-schedule?tab=review'), true);
  destroyDashboardChart();
});

test('Coach Schedule ?tab=review aligns to backend OVERDUE_REVIEW payload and routes to created incident', async () => {
  const adminUser = { id: 'adm-1', role: 'ADMIN', staffPosition: 'ADMIN', permissions: ['*'], fullName: 'Admin', email: 'admin@metagym.vn' };
  const env = createDomEnvironment({ hash: '#/admin/coach-schedule?tab=review', token: 'tok-adm' });
  setToken('tok-adm');
  setCurrentUser(adminUser);

  const created = [];
  globalThis.fetch = async (url, opts = {}) => {
    const u = new URL(url, 'http://localhost');
    if (u.pathname === '/api/v1/admin/coach-bookings/review-queue') {
      return jsonResponse({
        data: [
          {
            id: 'bk-104',
            startsAt: '2026-12-22T00:00:00Z',
            endsAt: '2026-12-22T01:30:00Z',
            memberName: 'Phạm Thảo Vy',
            coachName: 'Lê Nam',
            planName: 'Gói Coach 12 buổi',
            creditStatus: 'UNCHARGED',
            overdueHours: 26,
          },
        ],
      });
    }
    if (u.pathname === '/api/v1/admin/session-incidents' && opts.method === 'POST') {
      created.push(JSON.parse(opts.body));
      return jsonResponse({ data: { id: 'inc-new-1', caseCode: 'PA-2026-099' } }, 201);
    }
    throw new Error(`Unexpected ${opts.method || 'GET'} ${u.pathname}`);
  };

  await renderCoachSchedulePage({
    root: env.root,
    params: new URLSearchParams({ tab: 'review' }),
    shell: (opts) => renderShell({ root: env.root, user: adminUser, ...opts }),
  });

  assert.equal(env.root.innerHTML.includes('Hệ thống không tự tính hoàn thành hoặc tự trừ lượt khi quá hạn.'), true);
  const a4TableHtml = env.root.querySelector('.si-table').innerHTML;
  assert.equal(a4TableHtml.includes('<th>Trạng thái</th>'), true);
  assert.equal(a4TableHtml.includes('tách biệt'), false);
  assert.equal(a4TableHtml.includes('Chờ Admin kiểm tra'), true);
  assert.equal(a4TableHtml.includes('Chưa trừ'), false, 'A4 status column shows single current status only');
  assert.equal(env.root.innerHTML.includes('Phạm Thảo Vy'), true);
  assert.equal(env.root.innerHTML.includes('Quá 26 giờ'), true);
  assert.equal(env.root.innerHTML.includes('22/12/2026 · 07:00 – 08:30'), true);
  assert.equal(env.root.innerHTML.includes('07:00 · 22/12/2026'), false);

  env.root.querySelector('[data-review-open-case="bk-104"]').click();
  const reasonEl = env.modalDialog.querySelector('#meta-confirm-reason');
  reasonEl.value = 'Quá hạn 26 giờ chưa xác nhận, cần hai bên giải trình.';
  reasonEl.dispatchEvent({ type: 'input' });
  env.modalDialog.querySelector('#meta-confirm-form').dispatchEvent({ type: 'submit' });
  await flush();

  assert.equal(created.length, 1);
  assert.equal(created[0].bookingId, 'bk-104');
  assert.equal(created[0].primaryIssueType, 'OVERDUE_REVIEW');
  assert.equal(created[0].sessionOutcome, 'UNKNOWN');
  assert.equal(created[0].requestExplanationFrom, 'BOTH');
  assert.equal(globalThis.location.hash, '#/admin/session-incidents?id=inc-new-1');
});
