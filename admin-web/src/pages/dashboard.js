import { api, buildQuery, getCurrentUser } from '../services/api.js';
import { isStrictAdmin } from '../services/permissions.js';
import {
  daysAgoVN,
  esc,
  formatDateTimeVN,
  formatDateVN,
  initials,
  isoDateVN,
  methodLabel,
  seatMeterHtml,
  statusBadge,
  vnd,
} from '../components/format.js';
import {
  bindDatePickers,
  bindDateRangePicker,
  renderDateInput,
  renderDateRangePicker,
  setDatePickerValue,
} from '../components/date-picker.js';
import { icon } from '../components/icons.js';
import { renderDashboardSkeleton, renderEmptyState } from '../components/states.js';
import { toast } from '../components/toast.js';
import { updateQuery } from '../state/router.js';

const activeCharts = new Map();
let chartGranularity = 'day'; // day | week | month
let chartType = 'line'; // line | bar
let mixTab = 'source'; // source | methods | packages
let checkinTab = 'days'; // days | hours

function formatShortDay(isoDay) {
  const s = String(isoDay || '');
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) {
    return `${s.slice(8, 10)}/${s.slice(5, 7)}`;
  }
  return formatDateVN(s);
}

function getBucketKey(isoDay, granularity) {
  if (granularity === 'month') return String(isoDay || '').slice(0, 7);
  if (granularity === 'week') {
    const d = new Date(`${isoDay}T00:00:00Z`);
    if (Number.isNaN(d.getTime())) return isoDay;
    const dayOfWeek = (d.getUTCDay() + 6) % 7; // Monday = 0
    d.setUTCDate(d.getUTCDate() - dayOfWeek);
    return d.toISOString().slice(0, 10);
  }
  return isoDay;
}

function formatBucketLabel(key, granularity) {
  if (granularity === 'month' && /^\d{4}-\d{2}$/.test(key)) {
    return `${key.slice(5, 7)}/${key.slice(0, 4)}`;
  }
  if (granularity === 'week') {
    return `Tuần ${formatShortDay(key)}`;
  }
  return formatShortDay(key);
}

function groupRevenueSeries(byDay, granularity) {
  if (granularity === 'day') {
    return byDay.map((row) => ({
      label: formatShortDay(row.day),
      gross: Number(row.grossRevenue ?? row.amount ?? 0),
      net: Number(row.netRevenue ?? row.amount ?? 0),
      refund: Number(row.simulatedRefunds ?? 0),
    }));
  }
  const map = new Map();
  for (const row of byDay) {
    const key = getBucketKey(row.day, granularity);
    const cur = map.get(key) || { label: formatBucketLabel(key, granularity), gross: 0, net: 0, refund: 0 };
    cur.gross += Number(row.grossRevenue ?? row.amount ?? 0);
    cur.net += Number(row.netRevenue ?? row.amount ?? 0);
    cur.refund += Number(row.simulatedRefunds ?? 0);
    map.set(key, cur);
  }
  return Array.from(map.values());
}

function formatCompactVnd(value) {
  const num = Number(value || 0);
  const abs = Math.abs(num);
  const sign = num < 0 ? '-' : '';
  if (abs >= 1_000_000_000) return `${sign}${(abs / 1_000_000_000).toFixed(1).replace(/\.0$/, '')} Tỷ`;
  if (abs >= 1_000_000) return `${sign}${(abs / 1_000_000).toFixed(1).replace(/\.0$/, '')} Tr`;
  if (abs >= 1_000) return `${sign}${Math.round(abs / 1_000)}K`;
  return `${sign}${abs} ₫`;
}

function shiftIsoDate(isoDate, deltaDays) {
  const [year, month, day] = String(isoDate).split('-').map(Number);
  const utc = Date.UTC(year, month - 1, day + deltaDays);
  return new Date(utc).toISOString().slice(0, 10);
}

function diffIsoDaysInclusive(from, to) {
  const start = Date.parse(`${from}T00:00:00Z`);
  const end = Date.parse(`${to}T00:00:00Z`);
  if (Number.isNaN(start) || Number.isNaN(end) || end < start) return 1;
  return Math.round((end - start) / 86400000) + 1;
}

function computePreviousPeriod(from, to, overrideSpanDays = null) {
  const spanDays = overrideSpanDays || diffIsoDaysInclusive(from, to);
  const compareTo = shiftIsoDate(from, -1);
  const compareFrom = shiftIsoDate(compareTo, -(spanDays - 1));
  return { compareFrom, compareTo, spanDays };
}

function renderTrendLine(metricComparison, { invertTrend = false, formatPrev } = {}) {
  if (!metricComparison) return '';
  const delta = Number(metricComparison.delta ?? 0);
  const pct = Math.abs(Number(metricComparison.percentChange ?? 0));
  const pctText = pct.toFixed(1).replace(/\.0$/, '');
  const prevFormatted = formatPrev
    ? formatPrev(metricComparison.previous ?? 0)
    : String(metricComparison.previous ?? 0);

  let cls = 'is-flat';
  let trendIcon = '';
  let label = 'Không đổi 0%';

  if (delta > 0) {
    cls = invertTrend ? 'is-negative' : 'is-positive';
    trendIcon = icon('trendUp', 13);
    label = `Tăng ${pctText}%`;
  } else if (delta < 0) {
    cls = invertTrend ? 'is-positive' : 'is-negative';
    trendIcon = icon('trendDown', 13);
    label = `Giảm ${pctText}%`;
  }

  return `<div class="kpi-trend ${cls}">
    <span class="kpi-trend-pill">${trendIcon}${esc(label)}</span>
    <span class="kpi-trend-note">so với kỳ trước (${esc(prevFormatted)})</span>
  </div>`;
}

function destroyChartSlot(slotKey) {
  const chart = activeCharts.get(slotKey);
  if (chart?.destroy) {
    chart.destroy();
  }
  activeCharts.delete(slotKey);
}

export function destroyDashboardChart() {
  for (const key of Array.from(activeCharts.keys())) {
    destroyChartSlot(key);
  }
}

function getMethodColor(method) {
  return ({
    VNPAY: '#70AEE8',
    FRONT_DESK: '#2ECC71',
    MOMO: '#F15B64',
    ZALOPAY: '#A9C7E8',
    MOCK_QR: '#F5B041',
  })[method] || '#FF5E36';
}

function renderRevenueMixBody({
  tab,
  grossRevenue,
  gymNetGross,
  coachGross,
  totalRefunds,
  paymentMethods,
  topPackages,
}) {
  if (tab === 'methods') {
    if (!paymentMethods.length) {
      return renderEmptyState({
        iconName: 'card',
        title: 'Chưa có giao dịch theo kênh trong kỳ',
        description: 'Thử mở rộng khoảng ngày để xem phân bổ cổng thanh toán.',
      });
    }
    const totalAmt = paymentMethods.reduce((sum, item) => sum + Number(item.amount || 0), 0);
    const maxAmt = Math.max(...paymentMethods.map((item) => Number(item.amount || 0)), 1);
    return `<div class="dash-rank-list">
      ${paymentMethods.map((item) => {
        const amt = Number(item.amount || 0);
        const sharePct = totalAmt > 0 ? Math.round((amt / totalAmt) * 100) : 0;
        const barPct = Math.max(4, Math.round((amt / maxAmt) * 100));
        const color = getMethodColor(item.method);
        return `<div class="dash-rank-item">
          <div class="dash-rank-top">
            <span class="dash-rank-title">
              <span class="chart-legend-dot" style="background:${color}"></span>
              <span>${esc(methodLabel(item.method))}</span>
            </span>
            <span class="dash-rank-meta tabular">${esc(vnd(amt))}</span>
          </div>
          <div class="dash-rank-track"><div class="dash-rank-fill" style="width:${barPct}%;background:${color}"></div></div>
          <div class="dash-rank-top">
            <span class="dash-rank-sub tabular">${Number(item.count || 0)} giao dịch</span>
            <span class="dash-rank-sub tabular">${sharePct}% tổng tiền Gym</span>
          </div>
        </div>`;
      }).join('')}
    </div>`;
  }

  if (tab === 'packages') {
    if (!topPackages.length) {
      return renderEmptyState({
        iconName: 'award',
        title: 'Chưa phát sinh lượt bán gói trong kỳ',
        description: 'Gói Gym & gói Coach bán chạy nhất sẽ hiển thị tại đây.',
      });
    }
    const maxRev = Math.max(...topPackages.map((item) => Number(item.revenue || 0)), 1);
    return `<div class="dash-rank-list">
      ${topPackages.map((pkg) => {
        const rev = Number(pkg.revenue || 0);
        const barPct = Math.max(4, Math.round((rev / maxRev) * 100));
        const isCoach = pkg.kind === 'COACH';
        const barColor = isCoach ? '#F5B041' : '#FF5E36';
        return `<div class="dash-rank-item">
          <div class="dash-rank-top">
            <span class="dash-rank-title">
              <span>${esc(pkg.name)}</span>
              <span class="meta-badge ${isCoach ? 'meta-badge-warning' : 'meta-badge-coral'}" style="padding:2px 7px;font-size:10.5px">${isCoach ? 'Coach' : 'Gym'}</span>
            </span>
            <span class="dash-rank-meta tabular">${esc(vnd(rev))}</span>
          </div>
          <div class="dash-rank-track"><div class="dash-rank-fill" style="width:${barPct}%;background:${barColor}"></div></div>
          <div class="dash-rank-top">
            <span class="dash-rank-sub tabular">${Number(pkg.salesCount || 0)} lượt đăng ký</span>
          </div>
        </div>`;
      }).join('')}
    </div>`;
  }

  // Default tab: 'source' (Doughnut Chart)
  const items = [
    { label: 'Gói tập Gym', amount: gymNetGross, color: '#FF5E36' },
    { label: 'Thuê Coach (PT)', amount: coachGross, color: '#F5B041' },
    ...(totalRefunds > 0 ? [{ label: 'Hoàn mô phỏng', amount: totalRefunds, color: '#F15B64' }] : []),
  ];
  const baseTotal = items.reduce((sum, item) => sum + Math.max(0, Number(item.amount || 0)), 0);
  if (baseTotal <= 0) {
    return renderEmptyState({
      iconName: 'chartBar',
      title: 'Chưa có cơ cấu nguồn thu trong kỳ',
      description: 'Dữ liệu tỷ trọng Gói Gym và Thuê Coach sẽ tự động cập nhật khi có giao dịch.',
    });
  }

  return `<div class="dash-mix-body">
    <div class="dash-donut-wrap">
      <canvas id="revenue-mix-chart" aria-label="Biểu đồ cơ cấu doanh thu"></canvas>
      <div class="dash-donut-center">
        <span class="dash-donut-sub">Tổng thu</span>
        <span class="dash-donut-val tabular">${esc(formatCompactVnd(grossRevenue))}</span>
      </div>
    </div>
    <div class="dash-mix-list">
      ${items.map((item) => {
        const val = Math.max(0, Number(item.amount || 0));
        const pct = baseTotal > 0 ? Math.round((val / baseTotal) * 100) : 0;
        return `<div class="dash-mix-row">
          <span class="dash-mix-label"><span class="chart-legend-dot" style="background:${item.color}"></span>${esc(item.label)}</span>
          <span class="dash-mix-right">
            <span class="dash-mix-pct tabular">${pct}%</span>
            <span class="tabular">${esc(vnd(val))}</span>
          </span>
        </div>`;
      }).join('')}
    </div>
  </div>`;
}

function renderCheckinStatPills({ tab, todayCheckins, checkinsByDay, checkinsByHour }) {
  const sum14 = checkinsByDay.reduce((sum, row) => sum + Number(row.count || 0), 0);
  const peakHour = checkinsByHour.reduce(
    (best, row) => (Number(row.count || 0) > Number(best.count || 0) ? row : best),
    checkinsByHour[0] || { label: '—', count: 0 },
  );
  return `<div class="dash-stat-pills">
    <span class="dash-stat-pill">Hôm nay: <strong class="tabular">${todayCheckins} lượt</strong></span>
    ${tab === 'hours'
      ? `<span class="dash-stat-pill">Giờ cao điểm: <strong class="tabular">${esc(peakHour.label)} (${Number(peakHour.count || 0)} lượt)</strong></span>`
      : `<span class="dash-stat-pill">14 ngày gần nhất: <strong class="tabular">${sum14} lượt</strong></span>`}
  </div>`;
}

function renderCoachCapacityTable(coaches) {
  if (!coaches.length) {
    return renderEmptyState({
      iconName: 'award',
      title: 'Chưa có Huấn luyện viên đang hoạt động',
      description: 'Tạo hồ sơ Coach để theo dõi suất học viên (tối đa 8) và doanh thu PT.',
    });
  }
  return `<div class="table-wrap dash-table-wrap">
    <table class="meta-table meta-data-table dash-table">
      <thead>
        <tr>
          <th>Huấn luyện viên</th>
          <th>Tải học viên</th>
          <th class="text-end">Buổi PT</th>
          <th class="text-end">Doanh thu PT</th>
        </tr>
      </thead>
      <tbody>
        ${coaches.map((coach) => {
          const specText = Array.isArray(coach.specialties) && coach.specialties.length
            ? coach.specialties.join(' · ')
            : 'Huấn luyện cá nhân';
          return `<tr>
            <td data-label="Huấn luyện viên">
              <div class="person-cell">
                <span class="meta-avatar meta-avatar-coach">${esc(initials(coach.fullName))}</span>
                <div style="min-width:0">
                  <span class="person-name">${esc(coach.fullName)}</span>
                  <span class="person-sub">${esc(specText)}</span>
                </div>
              </div>
            </td>
            <td data-label="Tải học viên">${seatMeterHtml(coach.usedSlots, 8, coach.openHoldCount)}</td>
            <td data-label="Buổi PT" class="text-end tabular">${Number(coach.completedSessions || 0)} buổi</td>
            <td data-label="Doanh thu PT" class="text-end tabular" style="font-weight:700;color:var(--meta-text-strong)">${esc(vnd(coach.periodRevenue || 0))}</td>
          </tr>`;
        }).join('')}
      </tbody>
    </table>
  </div>`;
}

function renderTxKindBadge(kind) {
  if (kind === 'COACH') return '<span class="meta-badge meta-badge-warning"><span class="badge-dot"></span>Thuê Coach</span>';
  if (kind === 'REFUND') return statusBadge('SIMULATED_REFUND');
  if (kind === 'VOID') return statusBadge('VOID_REVERSAL', 'Đảo giao dịch');
  return '<span class="meta-badge meta-badge-coral"><span class="badge-dot"></span>Gói Gym</span>';
}

function renderRecentTransactionsTable(transactions) {
  if (!transactions.length) {
    return renderEmptyState({
      iconName: 'receipt',
      title: 'Chưa có giao dịch gần đây',
      description: 'Các giao dịch gói Gym, thuê Coach và hoàn tiền sẽ tự động hiển thị tại đây.',
    });
  }
  return `<div class="table-wrap dash-table-wrap">
    <table class="meta-table meta-data-table dash-table">
      <thead>
        <tr>
          <th>Hội viên &amp; Nội dung</th>
          <th>Phân loại</th>
          <th>Kênh / Thời gian</th>
          <th class="text-end">Số tiền</th>
        </tr>
      </thead>
      <tbody>
        ${transactions.map((tx) => {
          const amt = Number(tx.amount || 0);
          const isNeg = amt < 0;
          const amountText = `${isNeg ? '' : '+'}${vnd(amt)}`;
          return `<tr>
            <td data-label="Hội viên & Nội dung">
              <div style="min-width:0">
                <span class="person-name">${esc(tx.memberName)}</span>
                <span class="person-sub">${esc(tx.label)}${tx.transactionCode ? ` · ${esc(tx.transactionCode)}` : ''}</span>
              </div>
            </td>
            <td data-label="Phân loại">${renderTxKindBadge(tx.kind)}</td>
            <td data-label="Kênh / Thời gian">
              <div style="min-width:0">
                <span class="person-name" style="font-size:12.5px">${esc(methodLabel(tx.method))}</span>
                <span class="person-sub tabular">${esc(formatDateTimeVN(tx.occurredAt))}</span>
              </div>
            </td>
            <td data-label="Số tiền" class="text-end tabular ${isNeg ? 'dash-amount-neg' : 'dash-amount-pos'}">${esc(amountText)}</td>
          </tr>`;
        }).join('')}
      </tbody>
    </table>
  </div>`;
}

function renderExpiringAndQueuePanel({
  expiringMemberships,
  coachLockedWaiting,
  disputedCount,
  showSessionIncidents = false,
  sessionIncPending = 0,
  sessionIncOverdueSla = 0,
  sessionIncMonitoring = 0,
  overdueUnconfirmedCount = 0,
}) {
  const hasSessionAlerts = showSessionIncidents && (sessionIncOverdueSla > 0 || sessionIncMonitoring > 0 || overdueUnconfirmedCount > 0 || sessionIncPending > 0);
  const queueHtml = (coachLockedWaiting > 0 || disputedCount > 0 || hasSessionAlerts) ? `<div class="dash-queue-alerts">
    ${coachLockedWaiting > 0 ? `<a class="dash-queue-alert is-warn" href="#/admin/incidents">
      <span>${icon('alert', 16)} <strong>${coachLockedWaiting} hội viên</strong> đang chờ xử lý Coach bị khóa</span>
      <span class="kpi-link-hint">Xử lý →</span>
    </a>` : ''}
    ${disputedCount > 0 ? `<a class="dash-queue-alert is-danger" href="#/admin/relationships?tab=terminations&status=DISPUTED">
      <span>${icon('shield', 16)} <strong>${disputedCount} yêu cầu</strong> tranh chấp kết thúc sớm</span>
      <span class="kpi-link-hint">Phân xử →</span>
    </a>` : ''}
    ${showSessionIncidents && sessionIncPending > 0 ? `<a class="dash-queue-alert ${sessionIncOverdueSla > 0 ? 'is-danger' : 'is-warn'}" href="#/admin/session-incidents${sessionIncOverdueSla > 0 ? '?slaOverdue=true' : ''}">
      <span>${icon('flag', 16)} <strong>${sessionIncPending} phản ánh buổi tập</strong> cần xử lý${sessionIncOverdueSla > 0 ? ` (${sessionIncOverdueSla} quá hạn 48g)` : ''}${sessionIncMonitoring > 0 ? ` · ${sessionIncMonitoring} giám sát` : ''}</span>
      <span class="kpi-link-hint">Xử lý →</span>
    </a>` : ''}
    ${showSessionIncidents && overdueUnconfirmedCount > 0 ? `<a class="dash-queue-alert is-warn" href="#/admin/coach-schedule?tab=review">
      <span>${icon('clock', 16)} <strong>${overdueUnconfirmedCount} buổi tập</strong> quá hạn &gt;24g chưa xác nhận</span>
      <span class="kpi-link-hint">Kiểm tra →</span>
    </a>` : ''}
  </div>` : '';

  if (!expiringMemberships.length) {
    return `${queueHtml}${renderEmptyState({
      iconName: 'check',
      title: 'Không có gói Gym sắp hết hạn trong 7 ngày tới',
      description: 'Tất cả hội viên đang hoạt động đều còn hạn sử dụng trên 7 ngày.',
    })}`;
  }

  return `${queueHtml}<div class="dash-exp-list">
    ${expiringMemberships.map((item) => {
      const daysLeft = Number(item.daysLeft ?? 0);
      const badgeCls = daysLeft <= 1 ? 'meta-badge-danger' : daysLeft <= 3 ? 'meta-badge-warning' : 'meta-badge-info';
      const daysText = daysLeft <= 0 ? 'Hết hạn hôm nay' : `Còn ${daysLeft} ngày`;
      return `<div class="dash-exp-item">
        <div class="dash-exp-info">
          <span class="person-name">${esc(item.memberName)}</span>
          <span class="person-sub">${esc(item.planName)} · Hạn <span class="tabular">${esc(formatDateVN(item.endDate))}</span></span>
        </div>
        <div class="dash-exp-right">
          <span class="meta-badge ${badgeCls} tabular"><span class="badge-dot"></span>${esc(daysText)}</span>
          <a class="dash-card-link" href="#/admin/plans?tab=entitlements&amp;expiringDays=7">Gia hạn →</a>
        </div>
      </div>`;
    }).join('')}
  </div>`;
}

function buildDashboardPeriodFormHtml({
  from,
  to,
  today,
  monthStart,
  isComparing,
  activeCompareFrom,
  activeCompareTo,
  autoPrev,
}) {
  return `<form class="filter-bar" id="dashboard-period-form">
    <div class="desktop-filters" style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;flex:1">
      ${renderDateInput({ id: 'dash-from', name: 'from', value: from, ariaLabel: 'Từ ngày' })}
      <span style="color:var(--meta-text-secondary)">đến</span>
      ${renderDateInput({ id: 'dash-to', name: 'to', value: to, ariaLabel: 'Đến ngày' })}
      <button type="submit" class="btn btn-graphite btn-sm">Áp dụng</button>
    </div>
    <div class="mobile-filters" style="flex:1;width:100%">
      ${renderDateRangePicker({ id: 'dash-range', from, to })}
    </div>
    <div style="display:flex;gap:6px;flex-wrap:wrap;align-items:center">
      <button type="button" class="pill-toggle ${to === today && from === daysAgoVN(6) ? 'active' : ''}" data-quick-range="7">7 ngày</button>
      <button type="button" class="pill-toggle ${to === today && from === daysAgoVN(29) ? 'active' : ''}" data-quick-range="30">30 ngày</button>
      <button type="button" class="pill-toggle ${to === today && from === daysAgoVN(59) ? 'active' : ''}" data-quick-range="60">60 ngày</button>
      <button type="button" class="pill-toggle ${to === today && from === daysAgoVN(89) ? 'active' : ''}" data-quick-range="90">90 ngày</button>
      <button type="button" class="pill-toggle ${to === today && from === monthStart ? 'active' : ''}" data-quick-range="month">Tháng này</button>
      <button type="button" class="pill-toggle dash-compare-toggle ${isComparing ? 'active' : ''}" id="dash-compare-btn" aria-pressed="${isComparing ? 'true' : 'false'}" title="So sánh với kỳ trước (${formatDateVN(autoPrev.compareFrom)} – ${formatDateVN(autoPrev.compareTo)})">
        ${icon('swap', 14)} ${isComparing ? `Kỳ trước (${formatShortDay(activeCompareFrom)}–${formatShortDay(activeCompareTo)})` : 'So sánh kỳ trước'}
      </button>
    </div>
  </form>`;
}

export async function renderDashboardPage({ root, params, shell, ChartCtor }) {
  destroyDashboardChart();

  const today = isoDateVN();
  const from = params.get('from') || daysAgoVN(29);
  const to = params.get('to') || today;
  const compareFromParam = params.get('compareFrom') || '';
  const compareToParam = params.get('compareTo') || '';
  const isComparing = Boolean(compareFromParam && compareToParam);
  const monthStart = `${today.slice(0, 8)}01`;
  const initialAutoPrev = computePreviousPeriod(from, to);

  shell({
    section: 'dashboard',
    contentHtml: `<div class="stack-20">
      ${buildDashboardPeriodFormHtml({
        from,
        to,
        today,
        monthStart,
        isComparing,
        activeCompareFrom: compareFromParam,
        activeCompareTo: compareToParam,
        autoPrev: initialAutoPrev,
      })}
      ${renderDashboardSkeleton({ withFilterBar: false })}
    </div>`,
  });

  try {
    let data;
    let comparison = null;
    let activeCompareFrom = compareFromParam;
    let activeCompareTo = compareToParam;

    if (isComparing) {
      const compareQuery = buildQuery({
        from,
        to,
        compareFrom: compareFromParam,
        compareTo: compareToParam,
      });
      const response = await api(`/admin/dashboard/compare${compareQuery}`);
      const payload = response?.data || {};
      data = payload?.current?.dashboard || payload?.dashboard || {};
      comparison = payload?.comparison || null;
      activeCompareFrom = payload?.previous?.from || compareFromParam;
      activeCompareTo = payload?.previous?.to || compareToParam;
    } else {
      const query = buildQuery({ from, to });
      const response = await api(`/admin/dashboard${query}`);
      data = response?.data || {};
    }

    const membersActive = Number(data?.members?.active ?? 0);
    const membersDisabled = Number(data?.members?.disabled ?? 0);
    const coachesActive = Number(data?.coaches?.active ?? 0);
    const coachesDisabled = Number(data?.coaches?.disabled ?? 0);
    const activeMemberships = Number(data?.activeMemberships ?? 0);
    const activeCoachRels = Number(data?.activeCoachRelationships ?? 0);

    const coachLockedWaiting = Number(data?.actionQueue?.coachLockedWaitingCount ?? data?.pausedCoachRelationships?.coachLocked ?? 0);
    const disputedCount = Number(data?.actionQueue?.disputedTerminationCount ?? data?.pendingTerminationRequests ?? 0);
    const siCounters = data?.sessionIncidents || data?.actionQueue?.sessionIncidents || {};
    const sessionIncPending = Number(siCounters.pendingCount ?? 0);
    const sessionIncOverdueSla = Number(siCounters.overdueSlaCount ?? 0);
    const sessionIncMonitoring = Number(siCounters.monitoringCount ?? 0);
    const overdueUnconfirmedCount = Number(siCounters.overdueUnconfirmedBookingsCount ?? 0);
    const showSessionIncidents = isStrictAdmin(getCurrentUser());

    // Support both T3 V2 revenue envelope and baseline revenue.amount safely
    const rev = data?.revenue || {};
    const grossRevenue = Number(rev.grossRevenue ?? rev.amount ?? 0);
    const totalRefunds = Number(rev.totalSimulatedRefunds ?? 0);
    const totalVoidReversals = Number(rev.totalVoidReversals ?? 0);
    const voidReversalCount = Number(rev.voidReversalCount ?? 0);
    const simulatedRefundCount = Number(rev.simulatedRefundCount ?? 0);
    const netRevenue = Number(rev.netRevenue ?? (grossRevenue - totalRefunds));
    const gymGrossRaw = Number(rev.gymGrossPayments ?? 0);
    const coachGross = Number(rev.coachGrossPayments ?? 0);
    const gymNetGross = rev.gymGrossPayments !== undefined
      ? Math.max(0, gymGrossRaw - totalVoidReversals)
      : Math.max(0, grossRevenue - coachGross);

    const revChart = data?.revenueChart || {};
    const chartByDay = Array.isArray(revChart.byDay)
      ? revChart.byDay
      : (Array.isArray(rev.byDay) ? rev.byDay : []);
    const chartFrom = revChart.from || shiftIsoDate(today, -180);
    const chartTo = revChart.to || today;

    const analytics = data?.analytics || {};
    const todayCheckins = Number(data?.todayCheckins ?? 0);
    const paymentMethods = Array.isArray(analytics.paymentMethods) ? analytics.paymentMethods : [];
    const topPackages = Array.isArray(analytics.topPackages) ? analytics.topPackages : [];
    const checkinsByDay = Array.isArray(analytics.checkinsByDay) ? analytics.checkinsByDay : [];
    const checkinsByHour = Array.isArray(analytics.checkinsByHour) ? analytics.checkinsByHour : [];
    const coachCapacity = Array.isArray(analytics.coachCapacity) ? analytics.coachCapacity : [];
    const recentTransactions = Array.isArray(analytics.recentTransactions) ? analytics.recentTransactions : [];
    const expiringMemberships = Array.isArray(analytics.expiringMemberships) ? analytics.expiringMemberships : [];

    const kpis = [
      {
        label: 'Hội viên hoạt động',
        value: String(membersActive),
        meta: `${membersActive + membersDisabled} tổng · ${membersDisabled} đang khóa`,
        iconName: 'users',
        variant: 'is-info',
        href: '#/admin/members?status=ACTIVE',
        trend: comparison?.membersActive,
        invertTrend: false,
      },
      {
        label: 'Huấn luyện viên hoạt động',
        value: String(coachesActive),
        meta: `${coachesDisabled} đang bị khóa · ${activeCoachRels} quan hệ active`,
        iconName: 'award',
        variant: 'is-gold',
        href: '#/admin/coaches?status=ACTIVE',
        trend: comparison?.coachesActive,
        invertTrend: false,
      },
      {
        label: 'Gói Gym đang sử dụng',
        value: String(activeMemberships),
        meta: 'Hội viên có quyền vào phòng tập',
        iconName: 'card',
        variant: 'is-coral',
        href: '#/admin/plans?tab=entitlements&status=ACTIVE',
        trend: comparison?.activeMemberships,
        invertTrend: false,
      },
    ];

    const currentFrom = data.from || from;
    const currentTo = data.to || to;
    const paymentsLink = `#/admin/payments?from=${encodeURIComponent(currentFrom)}&to=${encodeURIComponent(currentTo)}`;
    const autoPrev = computePreviousPeriod(currentFrom, currentTo);

    const chartHasRefunds = chartByDay.some((row) => Number(row.simulatedRefunds ?? 0) > 0);
    const chartLegendHtml = chartByDay.length > 0 ? `<div class="chart-legend" aria-label="Chú thích biểu đồ">
      <span class="chart-legend-item"><span class="chart-legend-dot" style="background:#2ECC71"></span>Doanh thu thực nhận</span>
      <span class="chart-legend-item"><span class="chart-legend-dot" style="background:#FF5E36"></span>Tổng thu</span>
      ${chartHasRefunds ? '<span class="chart-legend-item"><span class="chart-legend-dot" style="background:#F15B64"></span>Tiền đã hoàn</span>' : ''}
    </div>` : '';

    const hasCheckinData = checkinsByDay.some((r) => Number(r.count || 0) > 0)
      || checkinsByHour.some((r) => Number(r.count || 0) > 0);

    const mixBodyHtml = renderRevenueMixBody({
      tab: mixTab,
      grossRevenue,
      gymNetGross,
      coachGross,
      totalRefunds,
      paymentMethods,
      topPackages,
    });

    const contentHtml = `<div class="stack-20">
      ${buildDashboardPeriodFormHtml({
        from: currentFrom,
        to: currentTo,
        today,
        monthStart,
        isComparing,
        activeCompareFrom,
        activeCompareTo,
        autoPrev,
      })}

      <div class="grid-3">
        <a class="kpi-card is-coral" href="${paymentsLink}">
          <span class="kpi-watermark" aria-hidden="true">${icon('receipt', 88)}</span>
          <div class="kpi-top"><span class="kpi-label">Tổng thu</span><span class="kpi-icon">${icon('receipt', 17)}</span></div>
          <div class="kpi-val tabular">${vnd(grossRevenue)}</div>
          ${renderTrendLine(comparison?.grossRevenue, { invertTrend: false, formatPrev: vnd })}
          <div class="kpi-meta"><span>${totalVoidReversals > 0 ? `Đã trừ giao dịch hủy: ${vnd(totalVoidReversals)}${voidReversalCount ? ` (${voidReversalCount} GD)` : ''}` : 'Tổng tiền gói Gym & Coach'}</span><span class="kpi-link-hint">Xem giao dịch →</span></div>
        </a>
        <a class="kpi-card is-danger" href="#/admin/incidents?tab=refunds">
          <span class="kpi-watermark" aria-hidden="true">${icon('refund', 88)}</span>
          <div class="kpi-top"><span class="kpi-label">Tiền đã hoàn</span><span class="kpi-icon">${icon('refund', 17)}</span></div>
          <div class="kpi-val tabular" style="color:var(--meta-danger-text)">${vnd(totalRefunds > 0 ? -totalRefunds : 0)}</div>
          ${renderTrendLine(comparison?.totalSimulatedRefunds, { invertTrend: true, formatPrev: vnd })}
          <div class="kpi-meta"><span>${simulatedRefundCount > 0 ? `${simulatedRefundCount} lượt hoàn do sự cố Coach` : 'Các khoản hoàn tiền sự cố Coach'}</span><span class="kpi-link-hint">Xem chi tiết →</span></div>
        </a>
        <a class="kpi-card is-success" href="${paymentsLink}">
          <span class="kpi-watermark" aria-hidden="true">${icon('check', 88)}</span>
          <div class="kpi-top"><span class="kpi-label">Doanh thu thực nhận</span><span class="kpi-icon">${icon('check', 17)}</span></div>
          <div class="kpi-val tabular" style="color:var(--meta-success)">${vnd(netRevenue)}</div>
          ${renderTrendLine(comparison?.netRevenue, { invertTrend: false, formatPrev: vnd })}
          <div class="kpi-meta"><span>Tổng thu sau khi trừ hoàn tiền & hủy</span><span class="kpi-link-hint">Đối soát →</span></div>
        </a>
      </div>

      <div class="grid-3">
        ${kpis.map((item) => `<a class="kpi-card ${item.variant || ''}" href="${item.href}">
          <span class="kpi-watermark" aria-hidden="true">${icon(item.iconName, 88)}</span>
          <div class="kpi-top">
            <span class="kpi-label">${esc(item.label)}</span>
            <span class="kpi-icon">${icon(item.iconName, 17)}</span>
          </div>
          <div class="kpi-val tabular"${item.tone ? ` style="color:${item.tone}"` : ''}>${esc(item.value)}</div>
          ${renderTrendLine(item.trend, { invertTrend: item.invertTrend })}
          <div class="kpi-meta"><span>${esc(item.meta)}</span><span class="kpi-link-hint">Mở danh sách →</span></div>
        </a>`).join('')}
      </div>

      ${showSessionIncidents ? `<div class="si-dash-queue-row" aria-label="Hàng đợi phản ánh buổi tập">
        <a class="kpi-card ${sessionIncOverdueSla > 0 ? 'is-danger' : 'is-coral'}" href="#/admin/session-incidents">
          <span class="kpi-watermark" aria-hidden="true">${icon('flag', 88)}</span>
          <div class="kpi-top">
            <span class="kpi-label">Phản ánh buổi tập cần xử lý</span>
            <span class="kpi-icon">${icon('flag', 17)}</span>
          </div>
          <div class="kpi-val tabular">${sessionIncPending}</div>
          <div class="kpi-meta"><span>${sessionIncOverdueSla} quá hạn 48 giờ · ${sessionIncMonitoring} cảnh báo giám sát (tách riêng Sự cố Coach)</span><span class="kpi-link-hint">Mở danh sách →</span></div>
        </a>
        <a class="kpi-card is-warning" href="#/admin/coach-schedule?tab=review">
          <span class="kpi-watermark" aria-hidden="true">${icon('clock', 88)}</span>
          <div class="kpi-top">
            <span class="kpi-label">Buổi tập quá hạn &gt;24h chưa xác nhận</span>
            <span class="kpi-icon">${icon('clock', 17)}</span>
          </div>
          <div class="kpi-val tabular">${overdueUnconfirmedCount}</div>
          <div class="kpi-meta"><span>Không tự tính hoàn thành · Không tự trừ lượt</span><span class="kpi-link-hint">Kiểm tra →</span></div>
        </a>
      </div>` : ''}

      <div class="dash-grid-t2">
        <section class="meta-card dash-panel" aria-label="Biểu đồ doanh thu">
          <div class="card-header-row">
            <div>
              <h2 class="card-title-text">Doanh thu theo thời gian (6 tháng gần nhất: ${formatDateVN(chartFrom)} – ${formatDateVN(chartTo)})</h2>
              <p class="card-sub">Tổng thu, tiền đã hoàn và doanh thu thực nhận trong 6 tháng gần nhất.</p>
            </div>
            ${chartByDay.length > 0 ? `<div class="chart-controls">
              <div class="chart-segmented" role="group" aria-label="Nhóm thời gian">
                <button type="button" class="chart-seg-btn ${chartGranularity === 'month' ? 'active' : ''}" data-chart-gran="month">Tháng</button>
                <button type="button" class="chart-seg-btn ${chartGranularity === 'week' ? 'active' : ''}" data-chart-gran="week">Tuần</button>
                <button type="button" class="chart-seg-btn ${chartGranularity === 'day' ? 'active' : ''}" data-chart-gran="day">Ngày</button>
              </div>
              <div class="chart-segmented" role="group" aria-label="Kiểu biểu đồ">
                <button type="button" class="chart-seg-btn chart-seg-icon ${chartType === 'bar' ? 'active' : ''}" data-chart-type="bar" aria-label="Biểu đồ cột" title="Biểu đồ cột">${icon('chartBar', 16)}</button>
                <button type="button" class="chart-seg-btn chart-seg-icon ${chartType === 'line' ? 'active' : ''}" data-chart-type="line" aria-label="Biểu đồ đường" title="Biểu đồ đường">${icon('chartLine', 16)}</button>
              </div>
            </div>` : ''}
          </div>
          ${chartLegendHtml}
          ${chartByDay.length === 0
            ? renderEmptyState({
              iconName: 'receipt',
              title: 'Chưa phát sinh doanh thu trong 6 tháng gần nhất',
              description: 'Ghi nhận giao dịch gói Gym hoặc gói Coach tại quầy để hiển thị biểu đồ.',
            })
            : '<div class="chart-scroll" id="revenue-chart-scroll"><div class="chart-wrap" id="revenue-chart-wrap"><canvas id="revenue-chart"></canvas></div></div>'}
        </section>

        <section class="meta-card dash-panel" aria-label="Cơ cấu và kênh doanh thu">
          <div class="dash-card-head">
            <div>
              <h2 class="card-title-text">Cơ cấu &amp; Kênh thu</h2>
              <p class="card-sub">Phân bổ trong kỳ đang chọn.</p>
            </div>
            <div class="chart-segmented" role="group" aria-label="Chế độ cơ cấu doanh thu">
              <button type="button" class="chart-seg-btn ${mixTab === 'source' ? 'active' : ''}" data-mix-tab="source">Nguồn</button>
              <button type="button" class="chart-seg-btn ${mixTab === 'methods' ? 'active' : ''}" data-mix-tab="methods">Kênh TT</button>
              <button type="button" class="chart-seg-btn ${mixTab === 'packages' ? 'active' : ''}" data-mix-tab="packages">Top gói</button>
            </div>
          </div>
          <div id="dash-mix-content">${mixBodyHtml}</div>
        </section>
      </div>

      <div class="dash-grid-t3">
        <section class="meta-card dash-panel" aria-label="Lưu lượng check-in phòng tập">
          <div class="dash-card-head">
            <div>
              <h2 class="card-title-text">Lưu lượng Check-in &amp; Giờ cao điểm</h2>
              <p class="card-sub">Theo dõi tần suất hội viên quét QR vào phòng tập.</p>
            </div>
            <div class="chart-segmented" role="group" aria-label="Chế độ check-in">
              <button type="button" class="chart-seg-btn ${checkinTab === 'days' ? 'active' : ''}" data-checkin-tab="days">14 ngày</button>
              <button type="button" class="chart-seg-btn ${checkinTab === 'hours' ? 'active' : ''}" data-checkin-tab="hours">Khung giờ</button>
            </div>
          </div>
          <div id="dash-checkin-pills">${renderCheckinStatPills({ tab: checkinTab, todayCheckins, checkinsByDay, checkinsByHour })}</div>
          ${hasCheckinData
            ? '<div class="dash-checkin-chart-wrap"><canvas id="checkins-chart" aria-label="Biểu đồ lưu lượng check-in"></canvas></div>'
            : renderEmptyState({
              iconName: 'clock',
              title: 'Chưa có lượt check-in nào trong kỳ',
              description: 'Hội viên quét mã QR tại quầy lễ tân sẽ xuất hiện trên biểu đồ.',
            })}
        </section>

        <section class="meta-card dash-panel" aria-label="Công suất Huấn luyện viên">
          <div class="dash-card-head">
            <div>
              <h2 class="card-title-text">Công suất Huấn luyện viên</h2>
              <p class="card-sub">Giới hạn cứng 8 học viên/Coach · Buổi PT &amp; doanh thu trong kỳ.</p>
            </div>
            <a class="dash-card-link" href="#/admin/coaches?status=ACTIVE">Xem tất cả →</a>
          </div>
          ${renderCoachCapacityTable(coachCapacity)}
        </section>
      </div>

      <div class="dash-grid-t4">
        <section class="meta-card dash-panel" aria-label="Giao dịch gần nhất">
          <div class="dash-card-head">
            <div>
              <h2 class="card-title-text">Giao dịch gần nhất</h2>
              <p class="card-sub">Gói Gym tại quầy/cổng thanh toán, thuê Coach PT và hoàn tiền.</p>
            </div>
            <a class="dash-card-link" href="${paymentsLink}">Tất cả giao dịch →</a>
          </div>
          ${renderRecentTransactionsTable(recentTransactions)}
        </section>

        <section class="meta-card dash-panel" aria-label="Gói sắp hết hạn và hàng đợi">
          <div class="dash-card-head">
            <div>
              <h2 class="card-title-text">Sắp hết hạn (7 ngày) &amp; Hàng đợi</h2>
              <p class="card-sub">Ưu tiên nhắc gia hạn hội viên và xử lý ngoại lệ Coach.</p>
            </div>
            <a class="dash-card-link" href="#/admin/plans?tab=entitlements&amp;expiringDays=7">Gia hạn →</a>
          </div>
          ${renderExpiringAndQueuePanel({
            expiringMemberships,
            coachLockedWaiting,
            disputedCount,
            showSessionIncidents,
            sessionIncPending,
            sessionIncOverdueSla,
            sessionIncMonitoring,
            overdueUnconfirmedCount,
          })}
        </section>
      </div>
    </div>`;

    shell({
      section: 'dashboard',
      contentHtml,
      badges: {
        incidents: coachLockedWaiting,
        disputes: disputedCount,
        ...(showSessionIncidents ? { sessionIncidents: sessionIncPending } : {}),
      },
    });

    const navigateDashboard = (nextQuery) => {
      updateQuery(nextQuery, { replace: false });
      const searchParams = new URLSearchParams();
      Object.entries(nextQuery).forEach(([k, v]) => {
        if (v) searchParams.set(k, v);
      });
      renderDashboardPage({ root, params: searchParams, shell, ChartCtor });
    };

    const applyPeriod = (nextFrom, nextTo) => {
      if (nextFrom && nextTo && nextFrom <= nextTo) {
        if (isComparing) {
          const nextPrev = computePreviousPeriod(nextFrom, nextTo);
          navigateDashboard({
            from: nextFrom,
            to: nextTo,
            compareFrom: nextPrev.compareFrom,
            compareTo: nextPrev.compareTo,
          });
        } else {
          navigateDashboard({ from: nextFrom, to: nextTo, compareFrom: null, compareTo: null });
        }
      }
    };

    bindDatePickers(root, {
      onChange: ({ id, value }) => {
        if (id === 'dash-from' || id === 'dash-to') {
          const nextFrom = id === 'dash-from' ? value : root.querySelector('#dash-from')?.value;
          const nextTo = id === 'dash-to' ? value : root.querySelector('#dash-to')?.value;
          if (nextFrom && nextTo && nextFrom > nextTo) {
            if (id === 'dash-from') setDatePickerValue(root, 'dash-to', nextFrom);
            else setDatePickerValue(root, 'dash-from', nextTo);
          }
        }
      },
    });

    bindDateRangePicker(root, {
      id: 'dash-range',
      onChange: ({ from: nextFrom, to: nextTo }) => {
        setDatePickerValue(root, 'dash-from', nextFrom);
        setDatePickerValue(root, 'dash-to', nextTo);
        applyPeriod(nextFrom, nextTo);
      },
    });

    const periodForm = root.querySelector('#dashboard-period-form');
    if (periodForm) {
      periodForm.onsubmit = (event) => {
        event.preventDefault();
        const nextFrom = root.querySelector('#dash-from')?.value;
        const nextTo = root.querySelector('#dash-to')?.value;
        applyPeriod(nextFrom, nextTo);
      };
    }

    root.querySelectorAll('[data-quick-range]').forEach((btn) => {
      btn.onclick = () => {
        const range = btn.dataset.quickRange;
        const nextFrom = range === '7'
          ? daysAgoVN(6)
          : range === '60'
            ? daysAgoVN(59)
            : range === '90'
              ? daysAgoVN(89)
              : range === 'month'
                ? monthStart
                : daysAgoVN(29);
        applyPeriod(nextFrom, today);
      };
    });

    const compareBtn = root.querySelector('#dash-compare-btn');
    if (compareBtn) {
      compareBtn.onclick = () => {
        if (isComparing) {
          navigateDashboard({ from: currentFrom, to: currentTo, compareFrom: null, compareTo: null });
        } else {
          navigateDashboard({
            from: currentFrom,
            to: currentTo,
            compareFrom: autoPrev.compareFrom,
            compareTo: autoPrev.compareTo,
          });
        }
      };
    }

    const getChartTheme = () => {
      const isLight = globalThis.document?.documentElement?.getAttribute?.('data-bs-theme') === 'light';
      return {
        isLight,
        surfaceColor: isLight ? '#FFFFFF' : '#181B22',
        tickColor: isLight ? '#4D5968' : '#8E95A5',
        gridColor: isLight ? 'rgba(17, 21, 26, 0.08)' : 'rgba(255, 255, 255, 0.08)',
        tooltipBg: isLight ? '#11151A' : '#1F232C',
      };
    };

    const bindCanvasLeave = (canvas, slotKey) => {
      canvas.onmouseleave = () => {
        const chart = activeCharts.get(slotKey);
        if (!chart) return;
        chart.setActiveElements?.([]);
        chart.tooltip?.setActiveElements?.([], { x: 0, y: 0 });
        chart.update?.('none');
      };
    };

    const drawRevenueChart = () => {
      const canvas = root.querySelector('#revenue-chart');
      if (!canvas || chartByDay.length === 0 || !ChartCtor) return;
      destroyChartSlot('revenue');

      const series = groupRevenueSeries(chartByDay, chartGranularity);
      const pxPerPoint = chartGranularity === 'month' ? 96 : chartGranularity === 'week' ? 84 : 56;
      const chartScroll = root.querySelector('#revenue-chart-scroll');
      const chartWrap = root.querySelector('#revenue-chart-wrap');
      if (chartWrap?.style) {
        const minTrackWidth = Math.max(series.length * pxPerPoint, 0);
        chartWrap.style.width = minTrackWidth > 0 ? `${minTrackWidth}px` : '100%';
      }
      const { surfaceColor, tickColor, gridColor, tooltipBg } = getChartTheme();
      const isLine = chartType === 'line';
      const hasRefunds = series.some((row) => row.refund > 0);
      const netData = series.map((row) => row.net);

      try {
        const chart = new ChartCtor(canvas, {
          type: chartType,
          data: {
            labels: series.map((row) => row.label),
            datasets: [
              {
                label: 'Doanh thu thực nhận',
                data: netData,
                borderColor: '#2ECC71',
                backgroundColor: isLine ? 'rgba(46, 204, 113, 0.08)' : '#2ECC71',
                borderWidth: isLine ? 2.4 : 0,
                borderRadius: isLine ? 0 : 6,
                maxBarThickness: 28,
                tension: 0.12,
                pointRadius: isLine ? 4 : 0,
                pointHoverRadius: isLine ? 6 : 0,
                pointBorderWidth: 2.2,
                pointBackgroundColor: surfaceColor,
                pointBorderColor: '#2ECC71',
              },
              {
                label: 'Tổng thu',
                data: series.map((row) => row.gross),
                borderColor: '#FF5E36',
                backgroundColor: isLine ? 'transparent' : '#FF5E36',
                borderWidth: isLine ? 2 : 0,
                borderRadius: isLine ? 0 : 6,
                maxBarThickness: 28,
                tension: 0.12,
                pointRadius: isLine ? 3.5 : 0,
                pointHoverRadius: isLine ? 5.5 : 0,
                pointBorderWidth: 2,
                pointBackgroundColor: surfaceColor,
                pointBorderColor: '#FF5E36',
              },
              ...(hasRefunds ? [{
                label: 'Tiền đã hoàn',
                data: series.map((row) => row.refund),
                borderColor: '#F15B64',
                backgroundColor: isLine ? 'transparent' : '#F15B64',
                borderWidth: isLine ? 2 : 0,
                borderRadius: isLine ? 0 : 6,
                maxBarThickness: 28,
                tension: 0.12,
                pointRadius: isLine ? 3.5 : 0,
                pointHoverRadius: isLine ? 5.5 : 0,
                pointBorderWidth: 2,
                pointBackgroundColor: surfaceColor,
                pointBorderColor: '#F15B64',
              }] : []),
            ],
          },
          options: {
            responsive: true,
            maintainAspectRatio: false,
            animation: { duration: 180 },
            interaction: { mode: 'index', intersect: false },
            hover: { mode: 'index', intersect: false, animationDuration: 0 },
            plugins: {
              legend: { display: false },
              tooltip: {
                animation: false,
                backgroundColor: tooltipBg,
                titleFont: { family: 'Be Vietnam Pro', size: 12, weight: '700' },
                bodyFont: { family: 'Be Vietnam Pro', size: 12 },
                padding: 10,
                cornerRadius: 10,
                callbacks: {
                  label: (ctx) => `${ctx.dataset.label}: ${vnd(ctx.parsed.y)}`,
                },
              },
            },
            scales: {
              x: {
                ticks: {
                  color: tickColor,
                  font: { family: 'Be Vietnam Pro', size: 11.5 },
                  autoSkip: false,
                  maxRotation: 0,
                },
                grid: { display: false },
                border: { display: false },
              },
              y: {
                ticks: {
                  color: tickColor,
                  font: { family: 'Be Vietnam Pro', size: 11.5 },
                  callback: (val) => formatCompactVnd(val),
                },
                grid: { color: gridColor, tickLength: 0 },
                border: { display: false, dash: [4, 4] },
              },
            },
          },
        });
        activeCharts.set('revenue', chart);
        bindCanvasLeave(canvas, 'revenue');

        if (chartScroll && typeof chartScroll.scrollWidth === 'number') {
          chartScroll.scrollLeft = chartScroll.scrollWidth;
        }
      } catch {
        // Ignore headless canvas context errors in unit test harnesses
      }
    };

    const drawMixChart = () => {
      destroyChartSlot('mix');
      if (mixTab !== 'source' || !ChartCtor) return;
      const canvas = root.querySelector('#revenue-mix-chart');
      if (!canvas) return;
      const { surfaceColor, tooltipBg } = getChartTheme();
      const slices = [
        { label: 'Gói tập Gym', value: gymNetGross, color: '#FF5E36' },
        { label: 'Thuê Coach (PT)', value: coachGross, color: '#F5B041' },
        ...(totalRefunds > 0 ? [{ label: 'Hoàn mô phỏng', value: totalRefunds, color: '#F15B64' }] : []),
      ].filter((s) => s.value >= 0);

      try {
        const chart = new ChartCtor(canvas, {
          type: 'doughnut',
          data: {
            labels: slices.map((s) => s.label),
            datasets: [{
              data: slices.map((s) => s.value),
              backgroundColor: slices.map((s) => s.color),
              borderColor: surfaceColor,
              borderWidth: 2,
              hoverOffset: 4,
            }],
          },
          options: {
            responsive: true,
            maintainAspectRatio: false,
            cutout: '70%',
            animation: { duration: 180 },
            plugins: {
              legend: { display: false },
              tooltip: {
                animation: false,
                backgroundColor: tooltipBg,
                titleFont: { family: 'Be Vietnam Pro', size: 12, weight: '700' },
                bodyFont: { family: 'Be Vietnam Pro', size: 12 },
                padding: 10,
                cornerRadius: 10,
                callbacks: {
                  label: (ctx) => `${ctx.label}: ${vnd(ctx.parsed)}`,
                },
              },
            },
          },
        });
        activeCharts.set('mix', chart);
        bindCanvasLeave(canvas, 'mix');
      } catch {
        // Ignore headless canvas context errors in unit test harnesses
      }
    };

    const drawCheckinsChart = () => {
      destroyChartSlot('checkins');
      if (!hasCheckinData || !ChartCtor) return;
      const canvas = root.querySelector('#checkins-chart');
      if (!canvas) return;
      const { tickColor, gridColor, tooltipBg } = getChartTheme();
      const rows = checkinTab === 'hours' ? checkinsByHour : checkinsByDay;
      const labels = checkinTab === 'hours'
        ? rows.map((r) => r.label)
        : rows.map((r) => formatShortDay(r.day));
      const counts = rows.map((r) => Number(r.count || 0));
      const peakVal = Math.max(...counts, 0);

      try {
        const chart = new ChartCtor(canvas, {
          type: 'bar',
          data: {
            labels,
            datasets: [{
              label: 'Lượt check-in',
              data: counts,
              backgroundColor: counts.map((v) => (v > 0 && v === peakVal ? '#FF5E36' : 'rgba(112, 174, 232, 0.72)')),
              borderRadius: 6,
              maxBarThickness: 28,
            }],
          },
          options: {
            responsive: true,
            maintainAspectRatio: false,
            animation: { duration: 180 },
            plugins: {
              legend: { display: false },
              tooltip: {
                animation: false,
                backgroundColor: tooltipBg,
                titleFont: { family: 'Be Vietnam Pro', size: 12, weight: '700' },
                bodyFont: { family: 'Be Vietnam Pro', size: 12 },
                padding: 10,
                cornerRadius: 10,
                callbacks: {
                  label: (ctx) => `${ctx.parsed.y} lượt check-in`,
                },
              },
            },
            scales: {
              x: {
                ticks: {
                  color: tickColor,
                  font: { family: 'Be Vietnam Pro', size: 11 },
                  maxRotation: 0,
                  autoSkip: false,
                },
                grid: { display: false },
                border: { display: false },
              },
              y: {
                beginAtZero: true,
                ticks: {
                  precision: 0,
                  color: tickColor,
                  font: { family: 'Be Vietnam Pro', size: 11.5 },
                },
                grid: { color: gridColor, tickLength: 0 },
                border: { display: false },
              },
            },
          },
        });
        activeCharts.set('checkins', chart);
        bindCanvasLeave(canvas, 'checkins');
      } catch {
        // Ignore headless canvas context errors in unit test harnesses
      }
    };

    drawRevenueChart();
    drawMixChart();
    drawCheckinsChart();

    root.querySelectorAll('[data-chart-gran]').forEach((btn) => {
      btn.onclick = () => {
        chartGranularity = btn.dataset.chartGran || 'day';
        root.querySelectorAll('[data-chart-gran]').forEach((b) => {
          b.classList.toggle('active', b === btn);
        });
        drawRevenueChart();
      };
    });

    root.querySelectorAll('[data-chart-type]').forEach((btn) => {
      btn.onclick = () => {
        chartType = btn.dataset.chartType || 'line';
        root.querySelectorAll('[data-chart-type]').forEach((b) => {
          b.classList.toggle('active', b === btn);
        });
        drawRevenueChart();
      };
    });

    root.querySelectorAll('[data-mix-tab]').forEach((btn) => {
      btn.onclick = () => {
        mixTab = btn.dataset.mixTab || 'source';
        root.querySelectorAll('[data-mix-tab]').forEach((b) => {
          b.classList.toggle('active', b === btn);
        });
        const container = root.querySelector('#dash-mix-content');
        if (container) {
          container.innerHTML = renderRevenueMixBody({
            tab: mixTab,
            grossRevenue,
            gymNetGross,
            coachGross,
            totalRefunds,
            paymentMethods,
            topPackages,
          });
          drawMixChart();
        }
      };
    });

    root.querySelectorAll('[data-checkin-tab]').forEach((btn) => {
      btn.onclick = () => {
        checkinTab = btn.dataset.checkinTab || 'days';
        root.querySelectorAll('[data-checkin-tab]').forEach((b) => {
          b.classList.toggle('active', b === btn);
        });
        const pillsEl = root.querySelector('#dash-checkin-pills');
        if (pillsEl) {
          pillsEl.innerHTML = renderCheckinStatPills({
            tab: checkinTab,
            todayCheckins,
            checkinsByDay,
            checkinsByHour,
          });
        }
        drawCheckinsChart();
      };
    });
  } catch (error) {
    shell({
      section: 'dashboard',
      topbarActionsHtml: `<button type="button" class="btn btn-graphite btn-sm" id="retry-load-btn">${icon('refresh', 16)} Thử lại</button>`,
      contentHtml: renderDashboardSkeleton(),
    });
    toast(error?.message || 'Không tải được dữ liệu tổng quan.', 'danger');
    const retry = root.querySelector('#retry-load-btn');
    if (retry) retry.onclick = () => renderDashboardPage({ root, params, shell, ChartCtor });
  }
}
