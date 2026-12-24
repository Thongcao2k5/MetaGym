import { esc, emailInitial } from './format.js';
import { icon } from './icons.js';
import { openModal } from './modal.js';
import { bindNotificationBell } from './notifications.js';
import { getTheme, toggleTheme } from '../services/theme.js';
import { getUserPositionLabel, hasPermission } from '../services/permissions.js';

export const NAV_GROUPS = [
  {
    label: 'Vận hành',
    items: [
      { id: 'dashboard', href: '#/admin/dashboard', label: 'Tổng quan', icon: 'dashboard', permission: 'dashboard:read', desc: 'KPI doanh thu, hội viên, cảnh báo vận hành và so sánh kỳ.' },
      { id: 'coach-incidents', href: '#/admin/incidents', label: 'Sự cố Coach', icon: 'alert', badgeKey: 'incidents', permission: 'incidents:read', desc: 'Xử lý ca đóng băng COACH_LOCKED, chuyển Coach hoặc hoàn tiền.' },
      { id: 'terminations', href: '#/admin/relationships?tab=terminations', label: 'Tranh chấp 72h', icon: 'shield', badgeKey: 'disputes', permission: 'disputes:read', desc: 'Phân xử yêu cầu kết thúc sớm quá hạn 72 giờ (D5).' },
      { id: 'session-incidents', href: '#/admin/session-incidents', label: 'Phản ánh buổi tập', icon: 'flag', badgeKey: 'sessionIncidents', permission: 'session-incidents:manage', desc: 'Xử lý phản ánh buổi tập PT, theo dõi SLA 48 giờ và điều chỉnh lượt tập.' },
      { id: 'simulated-refunds', href: '#/admin/incidents?tab=refunds', label: 'Hoàn tiền Coach', icon: 'refund', permission: 'refunds:read', hiddenInSidebar: true, desc: 'Tra cứu và đối soát bút toán hoàn tiền mô phỏng gói Coach (D3).' },
    ],
  },
  {
    label: 'Quầy & Khách hàng',
    items: [
      { id: 'payments', href: '#/admin/payments', label: 'Thu tại quầy', icon: 'receipt', permission: 'payments:read', desc: 'Thu tiền gói Gym tại quầy, áp voucher và đảo giao dịch D6.' },
      { id: 'face-checkin', href: '#/admin/face-checkin', label: 'Điểm danh Face ID', icon: 'camera', permission: 'gym:read', desc: 'Màn hình quầy lễ tân luôn mở camera quét Face ID điểm danh liên tục.' },
      { id: 'members', href: '#/admin/members', label: 'Hội viên', icon: 'users', permission: 'members:read', desc: 'Quản lý tài khoản hội viên, Face ID, check-in, Meta Points và gia hạn gói Gym.' },
    ],
  },
  {
    label: 'Nhân sự & Coach',
    items: [
      { id: 'staff', href: '#/admin/staff', label: 'Nhân sự', icon: 'user', permission: 'staff:read', desc: 'Phân cấp 5 vị trí nhân viên, tài khoản vận hành và phân quyền.' },
      { id: 'coaches', href: '#/admin/coaches', label: 'Huấn luyện viên', icon: 'award', permission: 'coaches:read', desc: 'Quản lý hồ sơ Coach, ảnh WebP, trần cứng 8 suất và khóa D1.' },
      { id: 'coach-schedule', href: '#/admin/coach-schedule', label: 'Lịch trực Coach', icon: 'calendar', permission: 'coaches:read', desc: 'Xem tổng hợp số Coach trong ca, đang rảnh hoặc bận theo Ngày/Tuần/Tháng.' },
      { id: 'relationships', href: '#/admin/relationships', label: 'Hội viên – Coach', icon: 'link', permission: 'relationships:read', desc: 'Theo dõi quan hệ Hội viên–Coach ACTIVE/PAUSED/ENDED và điều chuyển.' },
      { id: 'coach-transfers', href: '#/admin/relationships?tab=transfers', label: 'Chuyển Coach', icon: 'swap', permission: 'transfers:read', hiddenInSidebar: true, desc: 'Truy vết lịch sử chuyển đổi Coach và ngày cộng bù đóng băng.' },
      { id: 'coach-entitlements', href: '#/admin/coach-packages?tab=entitlements', label: 'Hội viên gói Coach', icon: 'clock', permission: 'coach-packages:read', desc: 'Khách hàng đang sử dụng gói Coach ACTIVE, QUEUED và đóng băng.' },
    ],
  },
  {
    label: 'Gói & Ưu đãi',
    items: [
      { id: 'plans', href: '#/admin/plans', label: 'Gói Gym', icon: 'card', permission: 'plans:manage', desc: 'Thiết lập giá, thời hạn, đợt mở bán và ảnh thẻ 2 mặt.' },
      { id: 'coach-packages', href: '#/admin/coach-packages', label: 'Gói Coach', icon: 'dumbbell', permission: 'coach-packages:manage', desc: 'Tạo/sửa danh mục gói huấn luyện kèm số buổi và giá niêm yết.' },
      { id: 'vouchers', href: '#/admin/vouchers', label: 'Voucher', icon: 'tag', permission: 'plans:read', desc: 'Phát hành mã giảm giá khuyến mãi VND/%, thời hạn và banner WebP.' },
    ],
  },
  {
    label: 'Cơ sở & Nội dung',
    items: [
      { id: 'equipment', href: '#/admin/equipment', label: 'Thiết bị', icon: 'dumbbell', permission: 'equipment:manage', desc: 'Quản lý danh mục thiết bị phòng tập, hình ảnh và trạng thái.' },
      { id: 'exercises', href: '#/admin/equipment?tab=exercises', label: 'Bài tập', icon: 'layers', permission: 'equipment:manage', desc: 'Quản lý thư viện bài tập, nhóm cơ mục tiêu và thiết bị liên kết.' },
      { id: 'nutrition-foods', href: '#/admin/foods', label: 'Thực phẩm & kcal', icon: 'food', permission: 'foods:manage', desc: 'Quản lý dữ liệu thực phẩm dinh dưỡng kcal/100g cho thực đơn Coach.' },
      { id: 'news', href: '#/admin/news', label: 'Tin tức & Bài viết', icon: 'newspaper', permission: 'news:read', desc: 'Quản lý danh mục, bài viết, tác giả Coach, tin nổi bật và lượt xem.' },
    ],
  },
  {
    label: 'Kho Media',
    items: [
      { id: 'media-library', href: '#/admin/media-library', label: 'Thư viện ảnh', icon: 'image', permission: 'media:read', desc: 'Đồng bộ kho lưu trữ Supabase, tải lên và cắt ảnh theo thư mục.' },
      { id: 'media-sharing', href: '#/admin/media-sharing', label: 'Chia sẻ & Khóa API', icon: 'share', permission: 'media:manage', hiddenInSidebar: true, desc: 'Tạo liên kết chia sẻ ảnh bảo mật và cấp khóa API tích hợp.' },
      { id: 'media-analytics', href: '#/admin/media-analytics', label: 'Thống kê lưu trữ', icon: 'hardDrive', permission: 'media:manage', hiddenInSidebar: true, desc: 'Theo dõi băng thông, dung lượng lưu trữ và dọn tệp dư thừa.' },
      { id: 'media-settings', href: '#/admin/media-settings', label: 'Cấu hình Media', icon: 'settings', permission: 'system:manage', hiddenInSidebar: true, desc: 'Thiết lập tối ưu ảnh WebP, giới hạn tải lên và giới hạn tần suất.' },
    ],
  },
  {
    label: 'Hệ thống',
    items: [
      { id: 'gym', href: '#/admin/gym', label: 'Thông tin phòng gym', icon: 'building', permission: 'gym:read', desc: 'Cập nhật hồ sơ phòng tập, ảnh bìa công khai, mô tả và nội quy.' },
      { id: 'system-info', href: '#/admin/system-info', label: 'Thông tin chung', icon: 'info', permission: 'system:read', desc: 'Chính sách bảo mật, điều khoản, biểu tượng, thanh toán và thiết bị.' },
      { id: 'audit-logs', href: '#/admin/audit-logs', label: 'Nhật ký hệ thống', icon: 'audit', permission: 'audit:read', desc: 'Truy vết thao tác quản trị, tự động lọc dữ liệu riêng tư.' },
      { id: 'design-system', href: '#/admin/design', label: 'Giao diện mẫu', icon: 'layers', permission: 'system:manage', hiddenInSidebar: true, desc: 'Tra cứu bảng màu, nút bấm, thẻ và thư viện giao diện.' },
    ],
  },
];

export const PAGE_META = {
  dashboard: {
    title: 'Tổng quan',
    subtitle: '',
  },
  'coach-incidents': {
    title: 'Sự cố khóa Coach',
    subtitle: 'Theo dõi hội viên bị đóng băng gói Coach: chờ mở khóa (D1), chuyển Coach (D2) hoặc hoàn tiền mô phỏng (D3).',
  },
  'session-incidents': {
    title: 'Phản ánh buổi tập',
    subtitle: 'Mỗi buổi tập chỉ có một hồ sơ chung. Cảnh báo quá hạn 48 giờ chỉ đánh dấu, không tự đóng hồ sơ.',
  },
  'simulated-refunds': {
    title: 'Lịch sử hoàn tiền mô phỏng',
    subtitle: 'Theo dõi các bút toán hoàn tiền mô phỏng phát sinh từ sự cố khóa Coach (D3).',
  },
  members: {
    title: 'Quản lý Hội viên',
    subtitle: 'Quản lý tài khoản hội viên, Face ID, lượt check-in, Meta Points, gói Gym và gia hạn tại quầy.',
  },
  coaches: {
    title: 'Quản lý Huấn luyện viên (Coach)',
    subtitle: 'Trần suất cứng 8 hội viên/Coach, cấp mật khẩu tạm 1 lần và khóa/mở theo quy tắc D1.',
  },
  'coach-schedule': {
    title: 'Lịch làm việc & Ca trực Coach',
    subtitle: 'Theo dõi nhanh số Coach đang trong ca, đang rảnh hoặc đang bận theo từng khung giờ Ngày / Tuần / Tháng.',
  },
  accounts: {
    title: 'Quản lý Tài khoản',
    subtitle: 'Hội viên & Huấn luyện viên — trần cứng 8 suất và khóa/mở có xem trước tác động.',
  },
  staff: {
    title: 'Nhân sự & Vị trí nhân viên',
    subtitle: 'Quản lý đầy đủ 5 vị trí nhân viên (Quản trị viên, Quản lý, Lễ tân/Thu ngân, Coach, Kỹ thuật viên) và phân quyền menu.',
  },
  relationships: {
    title: 'Quan hệ Hội viên – Coach',
    subtitle: 'Theo dõi trạng thái đang hoạt động, tạm ngưng, đã kết thúc và chuyển Coach trực tiếp.',
  },
  terminations: {
    title: 'Kết thúc sớm & Tranh chấp (D5)',
    subtitle: 'Hàng chờ yêu cầu kết thúc sớm và tranh chấp quá 72 giờ cần quản trị viên phân xử.',
  },
  'coach-transfers': {
    title: 'Lịch sử chuyển Coach',
    subtitle: 'Truy vết các lượt chuyển Coach cùng số ngày đóng băng đã cộng bù và lý do xử lý.',
  },
  plans: {
    title: 'Danh mục gói Gym',
    subtitle: 'Chỉnh sửa giá và thời hạn trực tiếp cho giao dịch mới; gói đã mua giữ nguyên thông tin tại thời điểm mua.',
  },
  vouchers: {
    title: 'Quản lý Voucher khuyến mãi',
    subtitle: 'Phát hành mã giảm giá (số tiền VND hoặc %), thời gian áp dụng, điều kiện đơn hàng và ảnh minh họa.',
  },
  'plan-entitlements': {
    title: 'Hội viên gói Gym',
    subtitle: 'Khách hàng đã sử dụng gói Gym: đang hiệu lực, sắp hết hạn, đã xếp lịch hoặc hết hạn.',
  },
  'coach-packages': {
    title: 'Danh mục gói Coach',
    subtitle: 'Quản lý đầy đủ danh mục gói Coach; giá và số buổi áp dụng cho giao dịch mới.',
  },
  'coach-entitlements': {
    title: 'Hội viên gói Coach',
    subtitle: 'Khách hàng đang dùng gói Coach hoạt động, chờ kích hoạt, đã kết thúc hoặc tạm đóng băng.',
  },
  payments: {
    title: 'Giao dịch tại quầy & Lịch sử',
    subtitle: 'Thu tiền gói Gym tại quầy chống trùng giao dịch và hỗ trợ đảo giao dịch (D6).',
  },
  'nutrition-foods': {
    title: 'Danh mục Thực phẩm & kcal',
    subtitle: 'Quản lý chỉ số kcal/100g phục vụ thực đơn 7 ngày của Coach.',
  },
  news: {
    title: 'Tin tức & Bài viết',
    subtitle: 'Quản lý danh mục bài viết, tác giả Coach hoặc nhân sự, ngày đăng, tin nổi bật, lượt xem và ảnh đại diện.',
  },
  'face-checkin': {
    title: 'Điểm danh Face ID',
    subtitle: 'Camera luôn bật và quét nhận diện khuôn mặt liên tục cho hội viên đến tập tại quầy.',
  },
  gym: {
    title: 'Thông tin phòng gym',
    subtitle: 'Cập nhật thông tin công khai, ảnh bìa, mô tả và nội quy hiển thị trên ứng dụng.',
  },
  equipment: {
    title: 'Thiết bị phòng tập',
    subtitle: 'Quản lý thiết bị phòng tập, ảnh công khai và hướng dẫn sử dụng an toàn.',
  },
  exercises: {
    title: 'Thư viện bài tập',
    subtitle: 'Quản lý danh mục bài tập, độ khó, nhóm cơ mục tiêu và liên kết thiết bị.',
  },
  'audit-logs': {
    title: 'Nhật ký hệ thống',
    subtitle: 'Truy vết thao tác quản trị với dữ liệu đã qua bộ lọc bảo vệ quyền riêng tư.',
  },
  'system-info': {
    title: 'Quản lý Thông tin Hệ thống',
    subtitle: 'Chính sách bảo mật, Điều khoản sử dụng, Bộ biểu tượng màn hình chính, Phương thức thanh toán và Thiết bị.',
  },
  profile: {
    title: 'Hồ sơ Quản trị viên',
    subtitle: 'Thông tin tài khoản quản trị hiện hành và đổi mật khẩu (tự động thu hồi phiên cũ).',
  },
  notification: {
    title: 'Thông báo vận hành',
    subtitle: 'Theo dõi sự cố Coach và tranh chấp 72h cần quản trị viên xử lý.',
  },
  'design-system': {
    title: 'Thư viện Thiết kế',
    subtitle: 'Tổng hợp các thành phần giao diện dùng chung trên máy tính và di động.',
  },
  'media-library': {
    title: 'Thư viện ảnh & Bộ sưu tập',
    subtitle: 'Tải lên nhiều tệp, dán từ khay nhớ tạm, nhập từ liên kết, quản lý thư mục/bộ sưu tập/nhãn và chỉnh sửa ảnh.',
  },
  'media-sharing': {
    title: 'Chia sẻ & Khóa tích hợp',
    subtitle: 'Tạo liên kết chia sẻ có mật khẩu/hết hạn và cấp phát khóa API tích hợp ngoài.',
  },
  'media-analytics': {
    title: 'Thống kê & Quản lý lưu trữ',
    subtitle: 'Thống kê lượt xem thật và tự động, băng thông, hạn mức từng tài khoản, dọn tệp dư và sao lưu dữ liệu.',
  },
  'media-settings': {
    title: 'Cấu hình hệ thống lưu trữ ảnh',
    subtitle: 'Thiết lập thương hiệu, giới hạn tải lên, tối ưu ảnh (WebP/AVIF), máy chủ thư (SMTP), giới hạn tần suất và bảo trì.',
  },
};

const SIDEBAR_COLLAPSE_KEY = 'meta-admin-sidebar-collapsed';

function isSidebarCollapsed() {
  try {
    return typeof window !== 'undefined' && window.localStorage?.getItem?.(SIDEBAR_COLLAPSE_KEY) === '1';
  } catch {
    return false;
  }
}

function setSidebarCollapsedStorage(collapsed) {
  try {
    if (typeof window !== 'undefined') {
      if (collapsed) window.localStorage?.setItem?.(SIDEBAR_COLLAPSE_KEY, '1');
      else window.localStorage?.removeItem?.(SIDEBAR_COLLAPSE_KEY);
    }
  } catch {
    // Ignore storage errors
  }
}

function openCommandGridModal({ visibleGroups, activeKey, badges = {}, positionLabel }) {
  const totalItems = visibleGroups.reduce((acc, g) => acc + g.items.length, 0);
  const renderGroupsHtml = (queryText = '') => {
    const q = queryText.trim().toLowerCase();
    const filtered = visibleGroups.map((group) => ({
      ...group,
      items: group.items.filter((item) => {
        if (!q) return true;
        return item.label.toLowerCase().includes(q)
          || (item.desc || '').toLowerCase().includes(q)
          || group.label.toLowerCase().includes(q);
      }),
    })).filter((g) => g.items.length > 0);

    if (!filtered.length) {
      return `<div class="cmd-grid-empty">Không tìm thấy chức năng khớp "${esc(queryText)}".</div>`;
    }

    return filtered.map((group, idx) => `
      <section class="cmd-grid-section">
        <div class="cmd-grid-group-head">
          <span class="cmd-grid-group-num tabular">${String(idx + 1).padStart(2, '0')}</span>
          <h3 class="cmd-grid-group-title">${esc(group.label)}</h3>
          <span class="cmd-grid-group-count tabular">${group.items.length}</span>
        </div>
        <div class="cmd-grid-cards">
          ${group.items.map((item) => {
            const isCurrent = item.id === activeKey;
            const badgeVal = item.badgeKey ? Number(badges[item.badgeKey] || 0) : 0;
            const badgeCls = item.badgeKey === 'disputes'
              ? 'danger'
              : item.badgeKey === 'sessionIncidents'
                ? 'coral'
                : 'warn';
            return `<a class="cmd-grid-card ${isCurrent ? 'is-current' : ''}" href="${item.href}">
              <div class="cmd-grid-card-top">
                <span class="cmd-grid-icon">${icon(item.icon, 20)}</span>
                <div class="cmd-grid-badges">
                  ${badgeVal > 0 ? `<span class="nav-count ${badgeCls}">${badgeVal}</span>` : ''}
                  ${isCurrent ? '<span class="meta-badge meta-badge-coral">Đang mở</span>' : ''}
                </div>
              </div>
              <div class="cmd-grid-card-title">${esc(item.label)}</div>
              <p class="cmd-grid-card-desc">${esc(item.desc || '')}</p>
            </a>`;
          }).join('')}
        </div>
      </section>
    `).join('');
  };

  openModal({
    maxWidth: '1080px',
    title: 'Bảng điều khiển hệ thống',
    subtitle: `Toàn bộ ${totalItems} chức năng được sắp theo thứ tự ưu tiên cho vị trí ${positionLabel}`,
    bodyHtml: `<div class="meta-modal-body cmd-grid-modal-body">
      <div class="cmd-grid-search-bar">
        <span class="cmd-grid-search-icon">${icon('search', 16)}</span>
        <input id="cmd-grid-search" class="form-control cmd-grid-search-input" type="search" placeholder="Tìm nhanh chức năng (VD: voucher, sự cố, hội viên, coach, ảnh...)" autocomplete="off" />
      </div>
      <div class="cmd-grid-container" id="cmd-grid-container">
        ${renderGroupsHtml('')}
      </div>
    </div>`,
    onMount(ctrl) {
      const searchEl = ctrl.dialog.querySelector('#cmd-grid-search');
      const containerEl = ctrl.dialog.querySelector('#cmd-grid-container');
      const bindLinks = () => {
        containerEl?.querySelectorAll('.cmd-grid-card').forEach((card) => {
          card.addEventListener('click', () => ctrl.close());
        });
      };
      bindLinks();
      if (searchEl && containerEl) {
        searchEl.oninput = () => {
          containerEl.innerHTML = renderGroupsHtml(searchEl.value);
          bindLinks();
        };
        setTimeout?.(() => searchEl.focus?.(), 20);
      }
    },
  });
}

export function renderShell({
  root,
  section,
  user,
  contentHtml,
  title,
  subtitle,
  topbarActionsHtml = '',
  badges = {},
  onSignOut,
}) {
  const ACTIVE_KEY_ALIASES = {
    accounts: 'coaches',
    'simulated-refunds': 'coach-incidents',
    'coach-transfers': 'relationships',
  };
  const activeKey = ACTIVE_KEY_ALIASES[section] || section;
  const meta = PAGE_META[section] || { title: section, subtitle: '' };
  const resolvedTitle = title || meta.title;
  const resolvedSub = subtitle !== undefined ? subtitle : meta.subtitle;

  const visibleGroups = NAV_GROUPS.map((group) => ({
    ...group,
    items: group.items.filter((item) => !item.hiddenInSidebar && hasPermission(item.permission, user)),
  })).filter((group) => group.items.length > 0);

  const navHtml = visibleGroups.map((group) => {
    const hasActive = group.items.some((item) => item.id === activeKey);
    return `<section class="nav-group${hasActive ? ' has-active' : ''}" aria-label="${esc(group.label)}">
      <div class="nav-group-label">
        <span>${esc(group.label)}</span>
      </div>
      <div class="nav-list">
        ${group.items.map((item) => {
          const isCurrent = item.id === activeKey;
          const badgeVal = item.badgeKey ? Number(badges[item.badgeKey] || 0) : 0;
          const badgeCls = item.badgeKey === 'disputes'
            ? 'danger'
            : item.badgeKey === 'sessionIncidents'
              ? 'coral'
              : 'warn';
          return `<a class="meta-nav-item ${isCurrent ? 'active' : ''}" href="${item.href}" title="${esc(item.label)}" ${isCurrent ? 'aria-current="page"' : ''}>
            <span class="nav-item-icon">${icon(item.icon, 17)}</span>
            <span class="nav-item-label">${esc(item.label)}</span>
            ${badgeVal > 0 ? `<span class="nav-count ${badgeCls}">${badgeVal}</span>` : ''}
          </a>`;
        }).join('')}
      </div>
    </section>`;
  }).join('');

  const positionLabel = getUserPositionLabel(user);
  const footHtml = `<a class="sidebar-position-pill" href="#/admin/staff?tab=positions" title="${esc(`${user?.fullName || 'Meta Admin'} · ${positionLabel}`)}">
    <span class="meta-avatar">${esc(emailInitial(user?.email, 'A'))}</span>
    <span class="sidebar-pos-text">
      <strong>${esc(user?.fullName || user?.email || 'Meta Admin')}</strong>
      <span>${esc(positionLabel)}</span>
    </span>
  </a>`;

  const currentTheme = getTheme();
  const nextThemeLabel = currentTheme === 'dark' ? 'Chuyển sang giao diện sáng' : 'Chuyển sang giao diện tối';
  const themeBtnHtml = `<button type="button" class="btn btn-ghost btn-icon" id="theme-toggle-btn" aria-label="${nextThemeLabel}" title="${nextThemeLabel}">
    ${icon(currentTheme === 'dark' ? 'sun' : 'moon', 18)}
  </button>`;
  const notifHtml = `<div class="notif-wrap" id="admin-notif-wrap">
    <button type="button" class="btn btn-ghost btn-icon notif-bell-btn" id="admin-bell-btn" aria-label="Thông báo" aria-haspopup="dialog" aria-expanded="false" title="Thông báo">
      ${icon('bell', 18)}
      <span class="notif-badge" id="admin-bell-badge" hidden>0</span>
    </button>
    <div class="notif-popover" id="admin-notif-popover" role="dialog" aria-label="Thông báo vận hành" hidden></div>
  </div>`;
  const commandGridBtnHtml = `<button type="button" class="btn btn-graphite btn-sm command-grid-trigger" id="open-command-grid-btn" aria-label="Mở bảng điều khiển nhanh" title="Bảng điều khiển toàn bộ chức năng">
    ${icon('grid', 16)} <span class="cmd-grid-btn-label">Bảng điều khiển</span>
  </button>`;
  const accountHtml = `<div class="topbar-account">
    ${commandGridBtnHtml}
    ${themeBtnHtml}
    ${notifHtml}
    <a class="admin-user-link topbar-user-link" href="#/admin/profile" ${section === 'profile' ? 'aria-current="page"' : ''} aria-label="Hồ sơ quản trị viên" title="Hồ sơ quản trị viên">
      <span class="meta-avatar">${esc(emailInitial(user?.email, 'A'))}</span>
    </a>
    <button type="button" class="btn btn-ghost btn-sm" id="logout" aria-label="Đăng xuất">
      ${icon('logout', 16)} <span class="logout-label">Đăng xuất</span>
    </button>
  </div>`;

  const existingShell = root.querySelector?.('.admin-shell');
  const existingMain = existingShell ? root.querySelector?.('#main-content') : null;
  const existingNav = existingShell ? root.querySelector?.('.sidebar-nav') : null;

  if (existingShell && existingMain && existingNav) {
    const prevScroll = existingNav.scrollTop || 0;
    existingNav.innerHTML = navHtml;
    existingNav.scrollTop = prevScroll;

    const headingEl = root.querySelector?.('.page-heading');
    if (headingEl) headingEl.textContent = resolvedTitle;

    const titleWrap = headingEl?.parentElement;
    let subEl = root.querySelector?.('.page-subtitle');
    if (resolvedSub) {
      if (!subEl && titleWrap && document.createElement) {
        subEl = document.createElement('p');
        subEl.className = 'page-subtitle';
        titleWrap.appendChild(subEl);
      }
      if (subEl) subEl.textContent = resolvedSub;
    } else if (subEl) {
      subEl.textContent = '';
    }

    const actionsEl = root.querySelector?.('.topbar-actions');
    if (actionsEl) actionsEl.innerHTML = `${topbarActionsHtml}${accountHtml}`;

    existingMain.innerHTML = `<div id="notice" aria-live="polite"></div>${contentHtml}`;
  } else {
    const collapsed = isSidebarCollapsed();
    root.innerHTML = `<div class="admin-shell${collapsed ? ' sidebar-collapsed' : ''}">
    <div class="sidebar-backdrop no-print" id="sidebar-backdrop"></div>
    <aside class="admin-sidebar no-print" id="admin-sidebar" aria-label="Điều hướng quản trị">
      <div class="sidebar-head">
        <a class="brand" href="#/admin/dashboard">
          <span class="brand-mark">MG</span>
          <span>
            <span class="brand-title">META GYM</span>
            <span class="brand-sub">Admin Operate</span>
          </span>
        </a>
        <button type="button" class="btn btn-ghost btn-icon sidebar-collapse-btn" id="sidebar-collapse-btn" aria-label="${collapsed ? 'Mở rộng menu' : 'Thu gọn menu'}" aria-expanded="${!collapsed}" title="${collapsed ? 'Mở rộng menu' : 'Thu gọn menu'}">
          ${icon('menu', 18)}
        </button>
        <button type="button" class="btn btn-ghost btn-icon sidebar-close" id="sidebar-close-btn" aria-label="Đóng menu">
          ${icon('menu', 18)}
        </button>
      </div>
      <nav class="sidebar-nav" aria-label="Quản trị">${navHtml}</nav>
      <div class="sidebar-foot">${footHtml}</div>
    </aside>

    <div class="admin-main">
      <header class="admin-topbar no-print">
        <div class="topbar-left">
          <button type="button" class="menu-toggle" id="menu-open-btn" aria-label="Mở menu điều hướng" aria-controls="admin-sidebar" aria-expanded="false">
            ${icon('menu', 20)}
          </button>
          <div>
            <h1 class="page-heading">${esc(resolvedTitle)}</h1>
            ${resolvedSub ? `<p class="page-subtitle">${esc(resolvedSub)}</p>` : ''}
          </div>
        </div>
        <div class="topbar-actions">${topbarActionsHtml}${accountHtml}</div>
      </header>

      <main class="page-content" id="main-content">
        <div id="notice" aria-live="polite"></div>
        ${contentHtml}
      </main>
    </div>
  </div>`;
  }

  const logoutBtn = root.querySelector?.('#logout');
  if (logoutBtn && typeof onSignOut === 'function') {
    logoutBtn.onclick = onSignOut;
  }

  const sidebar = root.querySelector?.('#admin-sidebar');
  const backdrop = root.querySelector?.('#sidebar-backdrop');
  const openBtn = root.querySelector?.('#menu-open-btn');
  const closeBtn = root.querySelector?.('#sidebar-close-btn');

  const setSidebarOpen = (open) => {
    sidebar?.classList?.toggle('open', open);
    backdrop?.classList?.toggle('open', open);
    openBtn?.setAttribute?.('aria-expanded', String(open));
  };

  if (openBtn) openBtn.onclick = () => setSidebarOpen(true);
  if (closeBtn) closeBtn.onclick = () => setSidebarOpen(false);
  if (backdrop) backdrop.onclick = () => setSidebarOpen(false);
  root.querySelectorAll?.('.meta-nav-item, .admin-user-link').forEach((link) => {
    link.addEventListener?.('click', () => setSidebarOpen(false));
  });

  const collapseBtn = root.querySelector?.('#sidebar-collapse-btn');
  if (collapseBtn) {
    collapseBtn.onclick = () => {
      const shellEl = root.querySelector?.('.admin-shell');
      if (!shellEl) return;
      const next = !shellEl.classList?.contains('sidebar-collapsed');
      shellEl.classList?.toggle('sidebar-collapsed', next);
      setSidebarCollapsedStorage(next);
      const label = next ? 'Mở rộng menu' : 'Thu gọn menu';
      collapseBtn.setAttribute?.('aria-label', label);
      collapseBtn.setAttribute?.('title', label);
      collapseBtn.setAttribute?.('aria-expanded', String(!next));
    };
  }

  const themeBtn = root.querySelector?.('#theme-toggle-btn');
  if (themeBtn) {
    themeBtn.onclick = () => {
      const next = toggleTheme();
      const label = next === 'dark' ? 'Chuyển sang giao diện sáng' : 'Chuyển sang giao diện tối';
      themeBtn.innerHTML = icon(next === 'dark' ? 'sun' : 'moon', 18);
      themeBtn.setAttribute?.('aria-label', label);
      themeBtn.setAttribute?.('title', label);
    };
  }

  const commandGridBtn = root.querySelector?.('#open-command-grid-btn');
  if (commandGridBtn) {
    commandGridBtn.onclick = () => openCommandGridModal({ visibleGroups, activeKey, badges, positionLabel });
  }

  bindNotificationBell(root);

  if (globalThis.document?.addEventListener) {
    if (globalThis.__metaShellEscHandler) {
      globalThis.document.removeEventListener('keydown', globalThis.__metaShellEscHandler);
    }
    globalThis.__metaShellEscHandler = (event) => {
      if (event.key === 'Escape' && sidebar?.classList?.contains('open')) {
        setSidebarOpen(false);
        openBtn?.focus?.();
      }
    };
    globalThis.document.addEventListener('keydown', globalThis.__metaShellEscHandler);
  }
}
