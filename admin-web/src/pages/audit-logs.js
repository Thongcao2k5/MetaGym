import { api, buildQuery } from '../services/api.js';
import { debounce, esc, formatDateTimeVN } from '../components/format.js';
import { icon } from '../components/icons.js';
import { renderActionButton } from '../components/action-button.js';
import { bindDataTableSelection, renderDataTable } from '../components/data-table.js';
import { openDrawer } from '../components/drawer.js';
import { exportToExcel } from '../components/export.js';
import { bindPagination, renderPagination } from '../components/pagination.js';
import {
  renderEmptyState,
  renderErrorState,
  renderFilterEmptyState,
  renderTableSkeleton,
} from '../components/states.js';
import { toast } from '../components/toast.js';
import { updateQuery } from '../state/router.js';

const ACTION_BADGE_MAP = {
  USER_DISABLED: 'meta-badge-danger',
  USER_ENABLED: 'meta-badge-success',
  COACH_CREATED: 'meta-badge-info',
  USER_UPDATED: 'meta-badge-info',
  COACH_PASSWORD_RESET: 'meta-badge-warning',
  STAFF_CREATED: 'meta-badge-info',
  STAFF_UPDATED: 'meta-badge-info',
  STAFF_TEMP_PASSWORD_ISSUED: 'meta-badge-warning',
  COACH_TRANSFERRED: 'meta-badge-info',
  SIMULATED_REFUND_CREATED: 'meta-badge-danger',
  PAYMENT_VOID_REVERSED: 'meta-badge-danger',
  PAYMENT_DECIDED: 'meta-badge-warning',
  FRONT_DESK_PAYMENT_CONFIRMED: 'meta-badge-success',
  TERMINATION_DISPUTE_DECIDED: 'meta-badge-coral',
  MEMBERSHIP_PLAN_CREATED: 'meta-badge-info',
  MEMBERSHIP_PLAN_UPDATED: 'meta-badge-info',
  COACH_PACKAGE_CREATED: 'meta-badge-info',
  COACH_PACKAGE_UPDATED: 'meta-badge-info',
  NUTRITION_FOOD_CREATED: 'meta-badge-info',
  NUTRITION_FOOD_UPDATED: 'meta-badge-info',
  EQUIPMENT_CREATED: 'meta-badge-info',
  EQUIPMENT_UPDATED: 'meta-badge-info',
  EXERCISES_CREATED: 'meta-badge-info',
  EXERCISES_UPDATED: 'meta-badge-info',
  GYM_PROFILE_UPDATED: 'meta-badge-info',
  GYM_CHECKIN_CODE_ROTATED: 'meta-badge-warning',
  VOUCHER_CREATED: 'meta-badge-info',
  VOUCHER_UPDATED: 'meta-badge-info',
  VOUCHER_DELETED: 'meta-badge-danger',
  NEWS_CATEGORY_CREATED: 'meta-badge-info',
  NEWS_CATEGORY_UPDATED: 'meta-badge-info',
  NEWS_CATEGORY_DELETED: 'meta-badge-danger',
  NEWS_ARTICLE_CREATED: 'meta-badge-info',
  NEWS_ARTICLE_UPDATED: 'meta-badge-info',
  NEWS_ARTICLE_DELETED: 'meta-badge-danger',
  SYSTEM_INFO_UPDATED: 'meta-badge-info',
  NOTIFICATION_BROADCAST_SENT: 'meta-badge-info',
  API_KEY_CREATED: 'meta-badge-info',
  API_KEY_REVOKED: 'meta-badge-danger',
  IMAGE_DELETED_PERMANENT: 'meta-badge-danger',
  ORPHAN_FILES_CLEANED: 'meta-badge-warning',
  SUPABASE_STORAGE_SYNCED: 'meta-badge-info',
  METADATA_RESTORED: 'meta-badge-warning',
  SYSTEM_SETTINGS_UPDATED: 'meta-badge-info',
  USER_QUOTA_UPDATED: 'meta-badge-info',
};

const ACTION_LABELS = {
  USER_DISABLED: 'Khóa tài khoản',
  USER_ENABLED: 'Mở khóa tài khoản',
  COACH_CREATED: 'Tạo huấn luyện viên',
  USER_UPDATED: 'Cập nhật tài khoản',
  COACH_PASSWORD_RESET: 'Cấp mật khẩu tạm huấn luyện viên',
  STAFF_CREATED: 'Thêm nhân sự',
  STAFF_UPDATED: 'Cập nhật nhân sự',
  STAFF_TEMP_PASSWORD_ISSUED: 'Cấp mật khẩu tạm nhân sự',
  MEMBERSHIP_PLAN_CREATED: 'Tạo gói tập Gym',
  MEMBERSHIP_PLAN_UPDATED: 'Cập nhật gói tập Gym',
  COACH_PACKAGE_CREATED: 'Tạo gói huấn luyện viên',
  COACH_PACKAGE_UPDATED: 'Cập nhật gói huấn luyện viên',
  FRONT_DESK_PAYMENT_CONFIRMED: 'Thu tiền tại quầy',
  PAYMENT_DECIDED: 'Cập nhật trạng thái giao dịch',
  PAYMENT_VOID_REVERSED: 'Đảo giao dịch tại quầy',
  COACH_TRANSFERRED: 'Chuyển đổi huấn luyện viên',
  SIMULATED_REFUND_CREATED: 'Hoàn tiền mô phỏng',
  TERMINATION_DISPUTE_DECIDED: 'Phân xử tranh chấp kết thúc sớm',
  NUTRITION_FOOD_CREATED: 'Thêm thực phẩm dinh dưỡng',
  NUTRITION_FOOD_UPDATED: 'Cập nhật thực phẩm dinh dưỡng',
  EQUIPMENT_CREATED: 'Thêm thiết bị phòng tập',
  EQUIPMENT_UPDATED: 'Cập nhật thiết bị phòng tập',
  EXERCISES_CREATED: 'Thêm bài tập',
  EXERCISES_UPDATED: 'Cập nhật bài tập',
  GYM_PROFILE_UPDATED: 'Cập nhật hồ sơ phòng gym',
  GYM_CHECKIN_CODE_ROTATED: 'Đổi mã QR điểm danh',
  VOUCHER_CREATED: 'Tạo mã giảm giá',
  VOUCHER_UPDATED: 'Cập nhật mã giảm giá',
  VOUCHER_DELETED: 'Xóa mã giảm giá',
  NEWS_CATEGORY_CREATED: 'Tạo danh mục bài viết',
  NEWS_CATEGORY_UPDATED: 'Cập nhật danh mục bài viết',
  NEWS_CATEGORY_DELETED: 'Xóa danh mục bài viết',
  NEWS_ARTICLE_CREATED: 'Tạo bài viết mới',
  NEWS_ARTICLE_UPDATED: 'Cập nhật bài viết',
  NEWS_ARTICLE_DELETED: 'Xóa bài viết',
  SYSTEM_INFO_UPDATED: 'Cập nhật thông tin hệ thống',
  NOTIFICATION_BROADCAST_SENT: 'Gửi thông báo hàng loạt',
  API_KEY_CREATED: 'Tạo khóa API',
  API_KEY_REVOKED: 'Thu hồi khóa API',
  IMAGE_DELETED_PERMANENT: 'Xóa vĩnh viễn hình ảnh',
  ORPHAN_FILES_CLEANED: 'Dọn tệp dư thừa lưu trữ',
  SUPABASE_STORAGE_SYNCED: 'Đồng bộ kho lưu trữ Supabase',
  METADATA_RESTORED: 'Khôi phục dữ liệu thư viện ảnh',
  SYSTEM_SETTINGS_UPDATED: 'Cập nhật cấu hình lưu trữ ảnh',
  USER_QUOTA_UPDATED: 'Cập nhật hạn mức lưu trữ',
};

const ENTITY_TYPE_LABELS = {
  USER: 'Tài khoản',
  PAYMENT: 'Thanh toán',
  MEMBERSHIP_PLAN: 'Gói tập Gym',
  COACH_PACKAGE: 'Gói huấn luyện viên',
  COACH_RELATIONSHIP: 'Quan hệ hội viên & huấn luyện viên',
  COACH_LOCK_INCIDENT: 'Sự cố khóa huấn luyện viên',
  NUTRITION_FOOD: 'Thực phẩm dinh dưỡng',
  EQUIPMENT: 'Thiết bị phòng tập',
  EXERCISES: 'Bài tập',
  GYM_PROFILE: 'Hồ sơ phòng gym',
  GYM_CHECKIN_CODE: 'Mã QR điểm danh',
  VOUCHER: 'Mã giảm giá',
  NEWS_CATEGORY: 'Danh mục bài viết',
  NEWS_ARTICLE: 'Bài viết & Tin tức',
  SYSTEM_SETTINGS: 'Thông tin hệ thống',
  SETTINGS: 'Cấu hình hệ thống',
  STORAGE: 'Kho lưu trữ',
  API_KEY: 'Khóa API',
  IMAGE: 'Hình ảnh',
  NOTIFICATION_BROADCAST: 'Thông báo hàng loạt',
};

const SUMMARY_TRANSLATIONS = {
  'Front desk payment confirmed': 'Xác nhận thanh toán gói Gym tại quầy',
  'Payment marked failed or cancelled': 'Đánh dấu giao dịch thất bại hoặc đã hủy',
};

const KNOWN_ACTIONS = Object.keys(ACTION_LABELS);

function getActionLabel(actionCode) {
  return ACTION_LABELS[actionCode] || actionCode || '—';
}

function getEntityTypeLabel(entityType) {
  return ENTITY_TYPE_LABELS[entityType] || entityType || '';
}

function getLocalizedSummary(row) {
  const raw = String(row?.summary || '').trim();
  if (raw && SUMMARY_TRANSLATIONS[raw]) return SUMMARY_TRANSLATIONS[raw];
  if (raw) return raw;
  return getEntityTypeLabel(row?.entityType) || '—';
}

export async function renderAuditLogsPage({ root, params, shell }) {
  const search = params?.get('search') || '';
  const action = params?.get('action') || '';
  const from = params?.get('from') || '';
  const to = params?.get('to') || '';
  const page = Math.max(1, Number(params?.get('page')) || 1);
  const pageSize = Math.max(1, Number(params?.get('pageSize')) || 10);
  const hasFilter = Boolean(search || action || from || to);

  const buildFilterHtml = (canExport = false) => `<form class="filter-bar" id="audit-filter-form">
    <input type="search" id="audit-search" class="form-control filter-grow" placeholder="Tìm theo mô tả, hành động hoặc đối tượng…" value="${esc(search)}" aria-label="Tìm nhật ký" />
    <select id="audit-action" class="form-select filter-fixed" aria-label="Lọc loại hành động">
      <option value="">Tất cả hành động</option>
      ${KNOWN_ACTIONS.map((code) => `<option value="${code}" ${action === code ? 'selected' : ''}>${esc(getActionLabel(code))}</option>`).join('')}
    </select>
    <input type="date" id="audit-from" class="form-control tabular" style="max-width:160px" value="${esc(from)}" aria-label="Từ ngày" />
    <input type="date" id="audit-to" class="form-control tabular" style="max-width:160px" value="${esc(to)}" aria-label="Đến ngày" />
    ${hasFilter ? '<button type="button" class="btn btn-ghost btn-sm" id="audit-reset">Xóa lọc</button>' : ''}
    <button type="button" class="btn btn-graphite btn-sm" id="audit-export-excel" ${canExport ? '' : 'disabled'}>
      ${icon('download', 16)} <span id="audit-export-label">Xuất Excel</span>
    </button>
  </form>`;

  shell({
    section: 'audit-logs',
    contentHtml: `<div class="stack-20">${buildFilterHtml(false)}${renderTableSkeleton(6)}</div>`,
  });

  try {
    const query = buildQuery({ search, action, from, to, page, pageSize });
    const result = await api(`/admin/audit-logs${query}`);
    const rows = result?.data || [];
    const pagination = result?.pagination || {
      page,
      pageSize,
      totalItems: rows.length,
      totalPages: Math.max(1, Math.ceil(rows.length / pageSize)),
    };

    const contentHtml = `<div class="stack-20">
      ${buildFilterHtml(rows.length > 0)}

      ${renderDataTable({
        columns: [
          {
            label: 'Thời gian (VN)',
            render: (row) => `<span class="tabular">${formatDateTimeVN(row.createdAt, { withSeconds: true })}</span>`,
          },
          {
            label: 'Người thao tác',
            render: (row) => `<span class="person-name">${esc(row.adminName || 'Quản trị viên')}</span>`,
          },
          {
            label: 'Hành động',
            render: (row) => `<span class="meta-badge ${ACTION_BADGE_MAP[row.action] || 'meta-badge-neutral'}" data-action="${esc(row.action)}">${esc(getActionLabel(row.action))}</span>`,
          },
          {
            label: 'Đối tượng & Tóm tắt',
            render: (row) => `<span class="person-name">${esc(getLocalizedSummary(row))}</span><span class="person-sub">${esc(getEntityTypeLabel(row.entityType))}</span>`,
          },
          {
            label: 'Chi tiết',
            align: 'right',
            render: (row) => `<div class="cell-actions">
              ${renderActionButton({
                iconName: 'eye',
                label: 'Xem chi tiết nhật ký',
                className: 'view-audit',
                permission: 'audit_logs:read',
                attrs: `data-id="${esc(row.id)}"`,
              })}
            </div>`,
          },
        ],
        rows,
        selectable: true,
        rowId: (_row, idx) => String(idx),
        emptyHtml: hasFilter
          ? renderFilterEmptyState({ resetId: 'audit-empty-reset' })
          : renderEmptyState({ iconName: 'audit', title: 'Chưa có bản ghi nhật ký hệ thống', description: 'Mọi thao tác quản trị sẽ tự động được ghi nhận tại đây.' }),
        paginationHtml: renderPagination({ ...pagination, prefix: 'aud' }),
        ariaLabel: 'Nhật ký hệ thống',
      })}
    </div>`;

    shell({ section: 'audit-logs', contentHtml });

    const applyFilters = (patch = {}) => {
      const next = {
        search: root.querySelector('#audit-search')?.value?.trim() || '',
        action: root.querySelector('#audit-action')?.value || '',
        from: root.querySelector('#audit-from')?.value || '',
        to: root.querySelector('#audit-to')?.value || '',
        page: 1,
        pageSize,
        ...patch,
      };
      const nextParams = new URLSearchParams();
      for (const [k, v] of Object.entries(next)) {
        if (k === 'page' && Number(v) <= 1) continue;
        if (k === 'pageSize' && Number(v) === 10) continue;
        if (v) nextParams.set(k, String(v));
      }
      updateQuery({
        search: next.search || null,
        action: next.action || null,
        from: next.from || null,
        to: next.to || null,
        page: next.page > 1 ? next.page : null,
        pageSize: next.pageSize !== 10 ? next.pageSize : null,
      }, { replace: true });
      return renderAuditLogsPage({ root, params: nextParams, shell });
    };

    const debouncedSearch = debounce(() => applyFilters({ page: 1 }), 280);
    const searchInput = root.querySelector('#audit-search');
    if (searchInput) searchInput.oninput = debouncedSearch;
    const filterForm = root.querySelector('#audit-filter-form');
    if (filterForm) {
      filterForm.onsubmit = (ev) => {
        ev.preventDefault();
        debouncedSearch.cancel();
        applyFilters({ page: 1 });
      };
    }
    const actionSelect = root.querySelector('#audit-action');
    if (actionSelect) actionSelect.onchange = () => applyFilters({ page: 1 });
    const fromInput = root.querySelector('#audit-from');
    if (fromInput) fromInput.onchange = () => applyFilters({ page: 1 });
    const toInput = root.querySelector('#audit-to');
    if (toInput) toInput.onchange = () => applyFilters({ page: 1 });

    [root.querySelector('#audit-reset'), root.querySelector('#audit-empty-reset')].filter(Boolean).forEach((btn) => {
      btn.onclick = () => applyFilters({ search: '', action: '', from: '', to: '', page: 1 });
    });

    bindPagination(root, {
      page: pagination.page,
      totalPages: pagination.totalPages,
      prefix: 'aud',
      onChange: (nextPage) => applyFilters({ page: nextPage }),
      onPageSizeChange: (nextSize) => applyFilters({ pageSize: nextSize, page: 1 }),
    });

    const exportLabel = root.querySelector('#audit-export-label');
    const getSelectedIndices = bindDataTableSelection(root, {
      onSelectionChange: (ids) => {
        if (exportLabel) {
          exportLabel.textContent = ids.length > 0 ? `Xuất Excel (${ids.length})` : 'Xuất Excel';
        }
      },
    });

    const exportBtn = root.querySelector('#audit-export-excel');
    if (exportBtn) {
      exportBtn.onclick = () => {
        const selected = getSelectedIndices();
        const targetRows = selected.length > 0
          ? selected.map((idx) => rows[Number(idx)]).filter(Boolean)
          : rows;
        if (!targetRows.length) {
          toast('Chưa có bản ghi nhật ký để xuất Excel.', 'warn');
          return;
        }
        const ok = exportToExcel({
          filename: 'metagym-audit-logs.csv',
          columns: [
            { label: 'Thời gian (VN)', value: (r) => formatDateTimeVN(r.createdAt, { withSeconds: true }) },
            { label: 'Người thao tác', value: (r) => r.adminName || 'Quản trị viên' },
            { label: 'Hành động', value: (r) => getActionLabel(r.action) },
            { label: 'Loại đối tượng', value: (r) => getEntityTypeLabel(r.entityType) },
            { label: 'Tóm tắt', value: (r) => getLocalizedSummary(r) },
          ],
          rows: targetRows,
        });
        if (ok) toast(`Đã xuất ${targetRows.length} bản ghi nhật ký ra tệp bảng tính (.csv).`);
      };
    }

    root.querySelectorAll('.view-audit').forEach((btn) => {
      btn.onclick = () => {
        const entry = rows.find((r) => r.id === btn.dataset.id);
        if (!entry) return;
        openDrawer({
          title: getActionLabel(entry.action),
          subtitle: `Mã nhật ký: ${entry.id}`,
          bodyHtml: `<div class="impact-box">
            <div class="impact-row"><span class="impact-key">Thời gian (VN)</span><span class="impact-val tabular">${formatDateTimeVN(entry.createdAt, { withSeconds: true })}</span></div>
            <div class="impact-row"><span class="impact-key">Người thao tác</span><span class="impact-val">${esc(entry.adminName || 'Quản trị viên')}</span></div>
            <div class="impact-row"><span class="impact-key">Loại đối tượng</span><span class="impact-val">${esc(getEntityTypeLabel(entry.entityType) || '—')}</span></div>
            <div class="impact-row"><span class="impact-key">Mã đối tượng</span><span class="impact-val tabular" style="font-size:12px">${esc(entry.entityId || '—')}</span></div>
            <div class="impact-row"><span class="impact-key">Tóm tắt</span><span class="impact-val">${esc(getLocalizedSummary(entry))}</span></div>
          </div>
          <span class="meta-badge meta-badge-success">${icon('shield', 14)} Dữ liệu đính kèm đã lọc thông tin nhạy cảm</span>
          <div class="field">
            <span class="field-label">Dữ liệu kỹ thuật chi tiết</span>
            <pre class="code-block">${esc(JSON.stringify(entry.metadata ?? {}, null, 2))}</pre>
          </div>`,
        });
      };
    });
  } catch (error) {
    shell({ section: 'audit-logs', contentHtml: renderErrorState({ title: 'Không tải được nhật ký hệ thống', message: error.message }) });
    const retry = root.querySelector('#retry-load-btn');
    if (retry) retry.onclick = () => renderAuditLogsPage({ root, params, shell });
  }
}
