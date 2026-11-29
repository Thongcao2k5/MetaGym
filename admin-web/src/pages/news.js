import { api, buildQuery, resolveApiAssetUrl, uploadRaw } from '../services/api.js';
import { debounce, esc, formatDateTimeVN, fromDateTimeLocalVN, toDateTimeLocalVN } from '../components/format.js';
import { icon } from '../components/icons.js';
import { renderActionButton } from '../components/action-button.js';
import { renderDataTable } from '../components/data-table.js';
import { openDrawer } from '../components/drawer.js';
import { openImageCropper } from '../components/image-cropper.js';
import { openImageViewer } from '../components/image-viewer.js';
import { openConfirmModal, openModal } from '../components/modal.js';
import { bindPagination, renderPagination } from '../components/pagination.js';
import { renderEmptyState, renderErrorState, renderFilterEmptyState, renderTableSkeleton } from '../components/states.js';
import { toast } from '../components/toast.js';
import { renderToggle } from '../components/toggle.js';
import { hasPermission } from '../services/permissions.js';
import { updateQuery } from '../state/router.js';

const STATUS_BADGE_MAP = Object.freeze({
  PUBLISHED: ['meta-badge-success', 'Đã đăng'],
  DRAFT: ['meta-badge-warning', 'Bản nháp'],
  HIDDEN: ['meta-badge-neutral', 'Đang ẩn'],
});

const AUTHOR_ROLE_LABELS = Object.freeze({
  COACH: 'Huấn luyện viên',
  ADMIN: 'Quản trị viên',
  MANAGER: 'Quản lý vận hành',
  RECEPTIONIST: 'Lễ tân & Thu ngân',
  TECHNICIAN: 'Kỹ thuật viên',
  STAFF: 'Nhân sự',
  GUEST: 'Tác giả ngoài',
});

function newsStatusBadge(status) {
  const [cls, label] = STATUS_BADGE_MAP[status] || ['meta-badge-neutral', status || '—'];
  return `<span class="meta-badge ${cls}"><span class="badge-dot"></span>${esc(label)}</span>`;
}

function formatNumberVN(val) {
  return new Intl.NumberFormat('vi-VN').format(Math.max(0, Number(val ?? 0)));
}

function getAuthorRoleLabel(roleCode) {
  return AUTHOR_ROLE_LABELS[String(roleCode || '').toUpperCase()] || 'Ban biên tập';
}

function buildNewsSubnav(tab) {
  return `<nav class="media-subnav news-subnav" role="tablist" aria-label="Phân mục Tin tức & Bài viết">
    <button type="button" class="media-subnav-btn" role="tab" aria-selected="${tab === 'articles'}" data-news-tab="articles">${icon('newspaper', 15)} Bài viết</button>
    <button type="button" class="media-subnav-btn" role="tab" aria-selected="${tab === 'categories'}" data-news-tab="categories">${icon('folder', 15)} Danh mục bài viết</button>
  </nav>`;
}

export async function renderNewsPage({ root, params, shell }) {
  const tab = params?.get('tab') === 'categories' ? 'categories' : 'articles';
  const canManage = hasPermission('news:manage');

  const statusFilter = (params?.get('status') || 'ALL').toUpperCase();
  const categoryFilter = params?.get('categoryId') || '';
  const authorFilter = params?.get('authorId') || '';
  const coachOnlyFilter = params?.get('coachOnly') === 'true';
  const featuredFilter = (params?.get('featured') || 'ALL').toUpperCase();
  const sortFilter = (params?.get('sort') || 'newest').toLowerCase();
  const searchQuery = params?.get('search') || '';
  const page = Math.max(1, Number(params?.get('page') || 1));

  const topbarActionsHtml = canManage
    ? (tab === 'categories'
      ? `<button type="button" class="btn btn-primary btn-sm" id="add-news-category-btn">${icon('plus', 15)} Thêm danh mục</button>`
      : `<button type="button" class="btn btn-primary btn-sm" id="add-news-btn">${icon('plus', 15)} Đăng bài viết</button>`)
    : '';

  const buildKpiHtml = (summary = {}, loading = false) => {
    const isAllActive = statusFilter === 'ALL' && featuredFilter === 'ALL' && sortFilter !== 'views';
    const isPubActive = statusFilter === 'PUBLISHED';
    const isFeatActive = featuredFilter === 'TRUE';
    const isViewsActive = sortFilter === 'views';
    return `<div class="kpi-grid staff-kpi-grid news-kpi-grid"${loading ? ' aria-busy="true"' : ''}>
    <button type="button" class="kpi-card is-coral staff-pos-kpi${isAllActive ? ' is-selected' : ''}" data-news-kpi="ALL" aria-pressed="${isAllActive}">
      <div class="staff-kpi-info"><span class="staff-kpi-dot"></span><span class="staff-kpi-name">Tổng bài viết</span></div>
      <span class="staff-kpi-count tabular">${loading ? '<span class="skel skel-staff-count"></span>' : formatNumberVN(summary.totalArticles)}</span>
    </button>
    <button type="button" class="kpi-card is-success staff-pos-kpi${isPubActive ? ' is-selected' : ''}" data-news-kpi="PUBLISHED" aria-pressed="${isPubActive}">
      <div class="staff-kpi-info"><span class="staff-kpi-dot"></span><span class="staff-kpi-name">Đã đăng</span></div>
      <span class="staff-kpi-count tabular">${loading ? '<span class="skel skel-staff-count"></span>' : formatNumberVN(summary.publishedCount)}</span>
    </button>
    <button type="button" class="kpi-card is-warning staff-pos-kpi${isFeatActive ? ' is-selected' : ''}" data-news-kpi="FEATURED" aria-pressed="${isFeatActive}">
      <div class="staff-kpi-info"><span class="staff-kpi-dot"></span><span class="staff-kpi-name">Bài viết nổi bật</span></div>
      <span class="staff-kpi-count tabular">${loading ? '<span class="skel skel-staff-count"></span>' : formatNumberVN(summary.featuredCount)}</span>
    </button>
    <button type="button" class="kpi-card is-info staff-pos-kpi${isViewsActive ? ' is-selected' : ''}" data-news-kpi="VIEWS" aria-pressed="${isViewsActive}">
      <div class="staff-kpi-info"><span class="staff-kpi-dot"></span><span class="staff-kpi-name">Tổng lượt xem</span></div>
      <span class="staff-kpi-count tabular">${loading ? '<span class="skel skel-staff-count"></span>' : formatNumberVN(summary.totalViews)}</span>
    </button>
  </div>`;
  };

  const buildFilterHtml = (categories = [], authors = []) => {
    const authorValue = coachOnlyFilter ? '__COACH_ONLY__' : authorFilter;
    return `<section class="meta-card stack-12">
      <div class="filter-bar">
        <div class="field" style="flex:1 1 220px">
          <label class="field-label" for="news-search">Tìm tiêu đề hoặc tác giả</label>
          <input id="news-search" type="search" class="form-control" placeholder="Tìm tiêu đề, mô tả ngắn, tên Coach…" value="${esc(searchQuery)}" />
        </div>
        <div class="field" style="min-width:170px">
          <label class="field-label" for="news-category-filter">Danh mục bài viết</label>
          <select id="news-category-filter" class="form-select">
            <option value="">Tất cả danh mục</option>
            ${categories.map((c) => `<option value="${esc(c.id)}" ${categoryFilter === c.id ? 'selected' : ''}>${esc(c.name)}</option>`).join('')}
          </select>
        </div>
        <div class="field" style="min-width:185px">
          <label class="field-label" for="news-author-filter">Tác giả</label>
          <select id="news-author-filter" class="form-select">
            <option value="">Tất cả tác giả</option>
            <option value="__COACH_ONLY__" ${coachOnlyFilter ? 'selected' : ''}>Chỉ bài viết của Coach</option>
            ${authors.map((a) => `<option value="${esc(a.id)}" ${authorValue === a.id ? 'selected' : ''}>${esc(a.fullName)} (${esc(a.isCoach ? 'Huấn luyện viên' : getAuthorRoleLabel(a.staffPosition || a.role))})</option>`).join('')}
          </select>
        </div>
        <div class="field" style="min-width:140px">
          <label class="field-label" for="news-featured-filter">Nổi bật</label>
          <select id="news-featured-filter" class="form-select">
            <option value="ALL" ${featuredFilter === 'ALL' ? 'selected' : ''}>Tất cả</option>
            <option value="TRUE" ${featuredFilter === 'TRUE' ? 'selected' : ''}>Nổi bật</option>
            <option value="FALSE" ${featuredFilter === 'FALSE' ? 'selected' : ''}>Bài thường</option>
          </select>
        </div>
        <div class="field" style="min-width:140px">
          <label class="field-label" for="news-status-filter">Trạng thái</label>
          <select id="news-status-filter" class="form-select">
            <option value="ALL" ${statusFilter === 'ALL' ? 'selected' : ''}>Tất cả</option>
            <option value="PUBLISHED" ${statusFilter === 'PUBLISHED' ? 'selected' : ''}>Đã đăng</option>
            <option value="DRAFT" ${statusFilter === 'DRAFT' ? 'selected' : ''}>Bản nháp</option>
            <option value="HIDDEN" ${statusFilter === 'HIDDEN' ? 'selected' : ''}>Đang ẩn</option>
          </select>
        </div>
        <div class="field" style="min-width:165px">
          <label class="field-label" for="news-sort-filter">Sắp xếp</label>
          <select id="news-sort-filter" class="form-select">
            <option value="newest" ${sortFilter === 'newest' ? 'selected' : ''}>Mới đăng nhất</option>
            <option value="views" ${sortFilter === 'views' ? 'selected' : ''}>Nhiều lượt xem nhất</option>
            <option value="featured" ${sortFilter === 'featured' ? 'selected' : ''}>Ưu tiên nổi bật</option>
          </select>
        </div>
      </div>
    </section>`;
  };

  shell({
    section: 'news',
    topbarActionsHtml,
    contentHtml: `<div class="stack-20">
      ${buildNewsSubnav(tab)}
      ${tab === 'articles' ? `${buildKpiHtml({}, true)}${buildFilterHtml([], [])}${renderTableSkeleton(6)}` : renderTableSkeleton(5)}
    </div>`,
  });

  const bindSubnav = () => {
    root.querySelectorAll('[data-news-tab]').forEach((btn) => {
      btn.onclick = () => {
        const nextTab = btn.getAttribute('data-news-tab');
        if (nextTab === tab) return;
        updateQuery({
          tab: nextTab === 'categories' ? 'categories' : null,
          page: null,
        }, { replace: false });
      };
    });
  };
  bindSubnav();

  const refresh = () => renderNewsPage({ root, params, shell });

  try {
    if (tab === 'categories') {
      const catRes = await api('/admin/news/categories');
      const categories = catRes?.data || [];

      const openCategoryModal = (existing = null) => {
        const isEdit = Boolean(existing);
        const item = existing || { name: '', description: '', sortOrder: categories.length + 1, isActive: true };
        openModal({
          title: isEdit ? `Cập nhật danh mục · ${item.name}` : 'Thêm danh mục bài viết',
          subtitle: 'Phân loại bài viết tin tức, kiến thức tập luyện và dinh dưỡng trên hệ thống',
          maxWidth: '560px',
          bodyHtml: `<form id="news-category-form" novalidate>
            <div class="meta-modal-body">
              <div class="modal-section-card">
                <div class="meta-form-section-header">
                  <span class="meta-form-section-title">Thông tin danh mục</span>
                  <span class="meta-form-section-desc">Đường dẫn tĩnh sẽ tự động tạo từ tên danh mục</span>
                </div>
                <div class="field">
                  <label class="field-label" for="nc-name">Tên danh mục <span class="text-danger">*</span></label>
                  <input id="nc-name" name="name" class="form-control" required maxlength="80" value="${esc(item.name || '')}" placeholder="Ví dụ: Kiến thức tập luyện" />
                </div>
                <div class="field">
                  <label class="field-label" for="nc-desc">Mô tả ngắn</label>
                  <textarea id="nc-desc" name="description" class="form-control" rows="3" maxlength="400" placeholder="Mô tả nội dung chính của danh mục...">${esc(item.description || '')}</textarea>
                </div>
                <div class="meta-form-grid-2 news-cat-bottom-row">
                  <div class="field">
                    <label class="field-label" for="nc-order">Thứ tự hiển thị</label>
                    <input id="nc-order" name="sortOrder" type="number" class="form-control tabular" min="0" max="9999" value="${Number(item.sortOrder ?? 0)}" />
                  </div>
                  <div class="field news-switch-field">
                    <span class="field-label">Hiển thị</span>
                    <div class="news-switch-box">
                      ${renderToggle({ id: 'nc-active', label: 'Đang hiển thị danh mục', checked: item.isActive !== false })}
                    </div>
                  </div>
                </div>
              </div>
            </div>
            <div class="meta-modal-footer">
              <button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
              <button type="submit" class="btn btn-primary" data-modal-submit>${icon('check', 16)} ${isEdit ? 'Lưu danh mục' : 'Tạo danh mục'}</button>
            </div>
          </form>`,
          onMount(ctrl) {
            const form = ctrl.dialog.querySelector('#news-category-form');
            form.onsubmit = async (e) => {
              e.preventDefault();
              ctrl.showError('');
              const name = form.querySelector('#nc-name').value.trim();
              if (name.length < 2) {
                ctrl.showError('Tên danh mục tối thiểu 2 ký tự.');
                return;
              }
              const payload = {
                name,
                description: form.querySelector('#nc-desc').value.trim() || null,
                sortOrder: Number(form.querySelector('#nc-order').value || 0),
                isActive: Boolean(form.querySelector('#nc-active')?.checked),
              };
              ctrl.setBusy(true);
              try {
                if (isEdit) {
                  await api(`/admin/news/categories/${encodeURIComponent(item.id)}`, 'PATCH', payload);
                  toast(`Đã cập nhật danh mục ${name}.`, 'success');
                } else {
                  await api('/admin/news/categories', 'POST', payload);
                  toast(`Đã tạo danh mục ${name}.`, 'success');
                }
                ctrl.close();
                await refresh();
              } catch (err) {
                ctrl.setBusy(false);
                ctrl.showError(err.message);
              }
            };
          },
        });
      };

      const tableHtml = renderDataTable({
        columns: [
          {
            label: 'Danh mục',
            render: (row) => `<div><span class="person-name">${esc(row.name)}</span><span class="person-sub">${esc(row.description || '—')}</span></div>`,
          },
          {
            label: 'Đường dẫn tĩnh',
            render: (row) => `<code>${esc(row.slug)}</code>`,
          },
          {
            label: 'Thứ tự',
            render: (row) => `<span class="tabular">${Number(row.sortOrder ?? 0)}</span>`,
          },
          {
            label: 'Số bài viết',
            render: (row) => `<span class="tabular">${formatNumberVN(row.articleCount)} bài</span>`,
          },
          {
            label: 'Trạng thái',
            render: (row) => row.isActive
              ? '<span class="meta-badge meta-badge-success"><span class="badge-dot"></span>Đang dùng</span>'
              : '<span class="meta-badge meta-badge-neutral"><span class="badge-dot"></span>Đang ẩn</span>',
          },
          {
            label: 'Thao tác',
            align: 'right',
            render: (row) => `<div class="cell-actions catalog-cell-actions">
              ${renderActionButton({
              iconName: 'edit',
              label: 'Sửa danh mục',
              className: 'edit-news-cat-btn',
              variant: 'ghost',
              permission: 'news:manage',
              attrs: `data-id="${esc(row.id)}"`,
            })}
              ${renderActionButton({
              iconName: 'trash',
              label: 'Xóa danh mục',
              className: 'delete-news-cat-btn',
              variant: 'danger',
              permission: 'news:manage',
              disabled: Number(row.articleCount ?? 0) > 0,
              disabledReason: 'Danh mục đang có bài viết sử dụng',
              attrs: `data-id="${esc(row.id)}"`,
            })}
            </div>`,
          },
        ],
        rows: categories,
        emptyHtml: renderEmptyState({
          iconName: 'folder',
          title: 'Chưa có danh mục bài viết nào',
          description: 'Tạo danh mục để phân loại tin tức phòng tập, kiến thức tập luyện và dinh dưỡng.',
          ctaLabel: canManage ? 'Thêm danh mục' : '',
          ctaId: 'empty-add-news-cat',
        }),
        ariaLabel: 'Danh sách danh mục bài viết',
      });

      shell({
        section: 'news',
        topbarActionsHtml,
        contentHtml: `<div class="stack-20">${buildNewsSubnav('categories')}${tableHtml}</div>`,
      });
      bindSubnav();

      const catById = new Map(categories.map((c) => [c.id, c]));
      root.querySelector('#add-news-category-btn')?.addEventListener('click', () => openCategoryModal(null));
      root.querySelector('#empty-add-news-cat')?.addEventListener('click', () => openCategoryModal(null));
      root.querySelectorAll('.edit-news-cat-btn').forEach((btn) => {
        btn.onclick = () => {
          const item = catById.get(btn.dataset.id);
          if (item) openCategoryModal(item);
        };
      });
      root.querySelectorAll('.delete-news-cat-btn').forEach((btn) => {
        btn.onclick = () => {
          if (btn.disabled) return;
          const item = catById.get(btn.dataset.id);
          if (!item) return;
          openConfirmModal({
            title: `Xóa danh mục "${item.name}"`,
            message: 'Danh mục chưa có bài viết sẽ bị xóa vĩnh viễn khỏi hệ thống.',
            confirmLabel: 'Xóa danh mục',
            confirmVariant: 'danger-solid',
            onConfirm: async () => {
              await api(`/admin/news/categories/${encodeURIComponent(item.id)}`, 'DELETE');
              toast(`Đã xóa danh mục ${item.name}.`, 'success');
              await refresh();
            },
          });
        };
      });
      return;
    }

    const [newsRes, catRes, authorsRes] = await Promise.all([
      api(`/admin/news${buildQuery({
        status: statusFilter,
        categoryId: categoryFilter || undefined,
        authorId: !coachOnlyFilter && authorFilter ? authorFilter : undefined,
        coachOnly: coachOnlyFilter ? 'true' : undefined,
        featured: featuredFilter,
        sort: sortFilter,
        search: searchQuery,
        page,
        pageSize: 20,
      })}`),
      api('/admin/news/categories').catch(() => ({ data: [] })),
      api('/admin/news/authors').catch(() => ({ data: [] })),
    ]);

    const rows = newsRes?.data || [];
    const summary = newsRes?.summary || {};
    const pagination = newsRes?.pagination || { page: 1, pageSize: 20, totalItems: rows.length, totalPages: 1 };
    const categories = catRes?.data || [];
    const authors = authorsRes?.data || [];

    const openArticlePreviewDrawer = (article) => {
      const coverFull = article.coverUrl ? resolveApiAssetUrl(article.coverUrl) : '';
      const drawerCtrl = openDrawer({
        title: article.title,
        subtitle: `${article.categoryName || 'Tin tức'} · ${article.publishedAt ? formatDateTimeVN(article.publishedAt) : 'Chưa đặt ngày đăng'}`,
        bodyHtml: `<div class="stack-16">
          ${coverFull ? `<img src="${esc(coverFull)}" alt="${esc(article.title)}" loading="lazy" decoding="async" style="width:100%;max-height:240px;object-fit:cover;border-radius:14px;border:1px solid var(--meta-border)" />` : ''}
          <div class="impact-box">
            <div class="impact-row"><span class="impact-key">Danh mục</span><span class="impact-val">${esc(article.categoryName || '—')}</span></div>
            <div class="impact-row"><span class="impact-key">Tác giả</span><span class="impact-val">${esc(article.authorName)} · <span class="meta-badge ${article.authorRole === 'COACH' ? 'meta-badge-coral' : 'meta-badge-info'}">${esc(getAuthorRoleLabel(article.authorRole))}</span></span></div>
            <div class="impact-row"><span class="impact-key">Ngày đăng</span><span class="impact-val tabular">${article.publishedAt ? formatDateTimeVN(article.publishedAt) : 'Chưa đăng'}</span></div>
            <div class="impact-row"><span class="impact-key">Nổi bật</span><span class="impact-val">${article.isFeatured ? '<span class="meta-badge meta-badge-warning">Bài viết nổi bật</span>' : 'Bài viết thường'}</span></div>
            <div class="impact-row"><span class="impact-key">Lượt xem</span><span class="impact-val tabular">${formatNumberVN(article.viewCount)} lượt xem</span></div>
            <div class="impact-row"><span class="impact-key">Trạng thái</span><span class="impact-val">${newsStatusBadge(article.status)}</span></div>
          </div>
          ${article.summary ? `<div class="meta-card meta-card-compact"><strong>Tóm tắt</strong><p class="card-sub" style="margin-top:6px;color:var(--meta-text-primary)">${esc(article.summary)}</p></div>` : ''}
          <div class="meta-card meta-card-compact">
            <strong>Nội dung bài viết</strong>
            <div style="margin-top:8px;white-space:pre-line;line-height:1.65;color:var(--meta-text-primary)">${esc(article.content || 'Chưa có nội dung chi tiết.')}</div>
          </div>
        </div>`,
        footerHtml: `<button type="button" class="btn btn-ghost" data-close-drawer>Đóng</button>
          ${canManage ? `<button type="button" class="btn btn-primary" id="news-drawer-edit-btn">${icon('edit', 15)} Chỉnh sửa</button>` : ''}`,
      });
      const editBtn = drawerCtrl?.panel?.querySelector?.('#news-drawer-edit-btn');
      if (editBtn) {
        editBtn.onclick = () => {
          drawerCtrl.close();
          openArticleModal(article);
        };
      }
    };

    const openArticleModal = (existingRow = null) => {
      const isEdit = Boolean(existingRow);
      const activeCats = categories.filter((c) => c.isActive || c.id === existingRow?.categoryId);
      const item = existingRow || {
        categoryId: activeCats[0]?.id || '',
        title: '',
        summary: '',
        content: '',
        authorUserId: authors.find((a) => a.isCoach)?.id || authors[0]?.id || '',
        authorName: '',
        coverMediaId: null,
        coverUrl: null,
        publishedAt: new Date().toISOString(),
        isFeatured: false,
        viewCount: 0,
        status: 'PUBLISHED',
      };

      const isCustomAuthor = isEdit && !item.authorUserId;
      const previewCoverSrc = item.coverUrl ? resolveApiAssetUrl(item.coverUrl) : '';

      openModal({
        title: isEdit ? 'Chỉnh sửa bài viết' : 'Đăng Tin tức & Bài viết mới',
        subtitle: 'Cấu hình danh mục, tác giả (Coach hoặc nhân sự), lịch đăng, trạng thái nổi bật và ảnh đại diện tùy chọn',
        maxWidth: '960px',
        bodyHtml: `<form id="news-article-form" novalidate>
          <div class="meta-modal-body">
            <div class="meta-modal-horizontal-layout">
              <div class="modal-col-left">
                <div class="voucher-banner-preview-box">
                  <div class="meta-form-section-header news-cover-header">
                    <span class="meta-form-section-title">Hình ảnh đại diện</span>
                    <span class="meta-badge meta-badge-neutral">Tùy chọn</span>
                  </div>
                  <div id="news-cover-preview" class="voucher-banner-frame">
                    ${previewCoverSrc
                      ? `<img src="${esc(previewCoverSrc)}" alt="Ảnh đại diện bài viết" class="voucher-banner-img" />`
                      : `<div class="voucher-banner-empty">${icon('newspaper', 26)}<span>Không dùng ảnh đại diện</span></div>`}
                  </div>
                  <input type="file" id="news-file-input" accept="image/png,image/jpeg,image/webp" hidden />
                  <div class="news-cover-actions">
                    <button type="button" class="btn btn-graphite btn-sm" id="btn-news-pick-img">${icon('upload', 14)} Chọn / Đổi ảnh</button>
                    <button type="button" class="btn btn-ghost btn-sm text-danger" id="btn-news-remove-img" style="${previewCoverSrc ? '' : 'display:none'}">${icon('trash', 14)} Gỡ ảnh</button>
                  </div>
                  <div id="news-image-error" class="field-error" aria-live="polite"></div>
                </div>

                <div class="field">
                  <label class="field-label" for="nf-category">Danh mục bài viết <span class="text-danger">*</span></label>
                  <select id="nf-category" name="categoryId" class="form-select" required>
                    ${activeCats.length
                      ? activeCats.map((c) => `<option value="${esc(c.id)}" ${item.categoryId === c.id ? 'selected' : ''}>${esc(c.name)}</option>`).join('')
                      : '<option value="">Chưa có danh mục</option>'}
                  </select>
                </div>

                <div class="field">
                  <label class="field-label" for="nf-author-select">Tác giả bài viết <span class="text-danger">*</span></label>
                  <select id="nf-author-select" name="authorUserId" class="form-select">
                    ${authors.map((a) => `<option value="${esc(a.id)}" ${!isCustomAuthor && item.authorUserId === a.id ? 'selected' : ''}>${esc(a.fullName)} · ${esc(a.isCoach ? 'Huấn luyện viên' : getAuthorRoleLabel(a.staffPosition || a.role))}</option>`).join('')}
                    <option value="__CUSTOM__" ${isCustomAuthor || !authors.length ? 'selected' : ''}>Tác giả tự nhập (bên ngoài)</option>
                  </select>
                </div>

                <div class="field" id="nf-custom-author-wrap" ${isCustomAuthor || !authors.length ? '' : 'hidden'}>
                  <label class="field-label" for="nf-author-name">Tên tác giả hiển thị <span class="text-danger">*</span></label>
                  <input id="nf-author-name" name="authorName" class="form-control" maxlength="120" value="${esc(isCustomAuthor ? (item.authorName || '') : '')}" placeholder="Ví dụ: Đội ngũ biên tập MetaGym" />
                </div>

                <div class="news-switch-box news-featured-box">
                  ${renderToggle({ id: 'nf-featured', label: 'Đánh dấu bài viết nổi bật', checked: Boolean(item.isFeatured) })}
                </div>
              </div>

              <div class="modal-col-right">
                <div class="modal-section-card">
                  <div class="meta-form-section-header">
                    <span class="meta-form-section-title">Nội dung bài viết</span>
                    <span class="meta-form-section-desc">Tiêu đề, đoạn tóm tắt hiển thị ở danh sách và nội dung chi tiết</span>
                  </div>
                  <div class="field">
                    <label class="field-label" for="nf-title">Tiêu đề bài viết <span class="text-danger">*</span></label>
                    <input id="nf-title" name="title" class="form-control" required maxlength="180" value="${esc(item.title || '')}" placeholder="Ví dụ: 5 nguyên tắc hít thở khi tập Squat nặng cùng Coach" />
                  </div>
                  <div class="field">
                    <label class="field-label" for="nf-summary">Tóm tắt ngắn</label>
                    <textarea id="nf-summary" name="summary" class="form-control" rows="3" maxlength="600" placeholder="Đoạn mở đầu ngắn gọn hiển thị ở danh sách tin tức...">${esc(item.summary || '')}</textarea>
                  </div>
                  <div class="field">
                    <label class="field-label" for="nf-content">Nội dung chi tiết</label>
                    <textarea id="nf-content" name="content" class="form-control" rows="8" maxlength="50000" placeholder="Nhập nội dung đầy đủ của bài viết...">${esc(item.content || '')}</textarea>
                  </div>
                </div>

                <div class="modal-section-card">
                  <div class="meta-form-section-header">
                    <span class="meta-form-section-title">Lịch đăng &amp; Hiển thị</span>
                    <span class="meta-form-section-desc">Thiết lập thời điểm xuất bản (GMT+7), trạng thái và số lượt xem</span>
                  </div>
                  <div class="news-publish-grid">
                    <div class="field">
                      <label class="field-label" for="nf-published-at">Ngày đăng bài (GMT+7)</label>
                      <input id="nf-published-at" name="publishedAt" type="datetime-local" class="form-control tabular" value="${esc(toDateTimeLocalVN(item.publishedAt))}" />
                    </div>
                    <div class="field">
                      <label class="field-label" for="nf-status">Trạng thái</label>
                      <select id="nf-status" name="status" class="form-select">
                        <option value="PUBLISHED" ${item.status === 'PUBLISHED' ? 'selected' : ''}>Đã đăng</option>
                        <option value="DRAFT" ${item.status === 'DRAFT' ? 'selected' : ''}>Bản nháp</option>
                        <option value="HIDDEN" ${item.status === 'HIDDEN' ? 'selected' : ''}>Đang ẩn</option>
                      </select>
                    </div>
                    <div class="field">
                      <label class="field-label" for="nf-views">Lượt xem</label>
                      <input id="nf-views" name="viewCount" type="number" min="0" class="form-control tabular" value="${Number(item.viewCount ?? 0)}" />
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>

          <div class="meta-modal-footer">
            <button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
            <button type="submit" class="btn btn-primary" data-modal-submit>${icon('check', 16)} ${isEdit ? 'Lưu bài viết' : 'Đăng bài viết'}</button>
          </div>
        </form>`,
        onMount(ctrl) {
          const form = ctrl.dialog.querySelector('#news-article-form');
          const fileInput = form.querySelector('#news-file-input');
          const pickImgBtn = form.querySelector('#btn-news-pick-img');
          const removeImgBtn = form.querySelector('#btn-news-remove-img');
          const previewBox = form.querySelector('#news-cover-preview');
          const imgError = form.querySelector('#news-image-error');
          const authorSelect = form.querySelector('#nf-author-select');
          const customAuthorWrap = form.querySelector('#nf-custom-author-wrap');
          const customAuthorInput = form.querySelector('#nf-author-name');

          let pendingImageBlob = null;
          let removeImageFlag = false;

          const syncAuthorVisibility = () => {
            const custom = authorSelect.value === '__CUSTOM__';
            if (customAuthorWrap) customAuthorWrap.hidden = !custom;
          };
          authorSelect.onchange = syncAuthorVisibility;
          syncAuthorVisibility();

          pickImgBtn.onclick = () => {
            fileInput.value = '';
            fileInput.click();
          };
          fileInput.onchange = (e) => {
            const file = e.target?.files?.[0];
            if (!file) return;
            imgError.textContent = '';
            if (file.size > 5 * 1024 * 1024) {
              imgError.textContent = 'Ảnh đại diện tối đa 5MB.';
              return;
            }
            openImageCropper({
              file,
              aspectRatio: 16 / 9,
              outputSize: 800,
              circular: false,
              onApply: ({ blob, dataUrl, file: cropped }) => {
                pendingImageBlob = cropped || blob;
                removeImageFlag = false;
                const src = dataUrl || (blob && typeof URL?.createObjectURL === 'function' ? URL.createObjectURL(blob) : '');
                if (src) previewBox.innerHTML = `<img src="${src}" alt="Ảnh đại diện bài viết" class="voucher-banner-img" />`;
                if (removeImgBtn) removeImgBtn.style.display = 'inline-flex';
              },
            });
          };

            if (removeImgBtn) {
              removeImgBtn.onclick = () => {
                pendingImageBlob = null;
                removeImageFlag = Boolean(item.coverMediaId);
                previewBox.innerHTML = `<div class="voucher-banner-empty">${icon('newspaper', 26)}<span>Không dùng ảnh đại diện</span></div>`;
                removeImgBtn.style.display = 'none';
              };
            }

          form.onsubmit = async (e) => {
            e.preventDefault();
            ctrl.showError('');

            const categoryId = form.querySelector('#nf-category').value;
            const title = form.querySelector('#nf-title').value.trim();
            const summary = form.querySelector('#nf-summary').value.trim() || null;
            const content = form.querySelector('#nf-content').value.trim();
            const authorVal = authorSelect.value;
            const isCustom = authorVal === '__CUSTOM__';
            const customName = customAuthorInput?.value?.trim() || '';
            const publishedIso = fromDateTimeLocalVN(form.querySelector('#nf-published-at').value);
            const viewCount = Math.max(0, Number(form.querySelector('#nf-views').value || 0));
            const status = form.querySelector('#nf-status').value;
            const isFeatured = Boolean(form.querySelector('#nf-featured')?.checked);

            if (!categoryId) {
              ctrl.showError('Vui lòng chọn danh mục bài viết.');
              return;
            }
            if (!title || title.length < 3) {
              ctrl.showError('Tiêu đề bài viết tối thiểu 3 ký tự.');
              return;
            }
            if (isCustom && !customName) {
              ctrl.showError('Vui lòng nhập tên tác giả hiển thị.');
              return;
            }

            ctrl.setBusy(true);
            try {
              let nextCoverMediaId = removeImageFlag ? null : (item.coverMediaId || null);
              if (pendingImageBlob) {
                const uploaded = await uploadRaw(
                  '/media/images',
                  pendingImageBlob,
                  pendingImageBlob.type || 'image/webp',
                  {
                    headers: {
                      'x-image-purpose': 'NEWS',
                      'x-file-name': 'news-cover.webp',
                    },
                  },
                );
                nextCoverMediaId = uploaded?.data?.id || null;
              }

              const payload = {
                categoryId,
                title,
                summary,
                content,
                authorUserId: isCustom ? null : authorVal,
                authorName: isCustom ? customName : null,
                coverMediaId: nextCoverMediaId,
                publishedAt: publishedIso,
                isFeatured,
                viewCount,
                status,
              };

              if (isEdit) {
                await api(`/admin/news/${encodeURIComponent(item.id)}`, 'PATCH', payload);
                toast(`Đã cập nhật bài viết "${title}".`, 'success');
              } else {
                await api('/admin/news', 'POST', payload);
                toast(`Đã đăng bài viết "${title}".`, 'success');
              }
              ctrl.close();
              await refresh();
            } catch (err) {
              ctrl.setBusy(false);
              ctrl.showError(err.message);
            }
          };
        },
      });
    };

    const hasAnyFilter = Boolean(searchQuery || categoryFilter || authorFilter || coachOnlyFilter || statusFilter !== 'ALL' || featuredFilter !== 'ALL');

    const tableHtml = renderDataTable({
      columns: [
        {
          label: 'Bài viết',
          render: (row) => {
            const thumb = row.coverThumbnailUrl ? resolveApiAssetUrl(row.coverThumbnailUrl) : '';
            const full = row.coverUrl ? resolveApiAssetUrl(row.coverUrl) : '';
            return `<div class="person-cell">
              ${thumb
                ? `<img class="voucher-thumb-img" src="${esc(thumb)}" data-view-img="${esc(full)}" data-view-title="${esc(row.title)}" alt="${esc(row.title)}" loading="lazy" decoding="async" style="cursor:zoom-in" />`
                : `<div class="voucher-thumb-placeholder" title="Bài viết không có ảnh đại diện">${icon('newspaper', 16)}</div>`}
              <div>
                <span class="person-name">${esc(row.title)}</span>
                <span class="person-sub">${esc(row.summary ? row.summary.slice(0, 76) : 'Không có ảnh đại diện · Chưa nhập tóm tắt')}</span>
              </div>
            </div>`;
          },
        },
        {
          label: 'Danh mục',
          render: (row) => `<span class="meta-badge meta-badge-info">${esc(row.categoryName || '—')}</span>`,
        },
        {
          label: 'Tác giả',
          render: (row) => {
            const isCoach = String(row.authorRole || '').toUpperCase() === 'COACH';
            return `<div>
              <span class="person-name">${esc(row.authorName || '—')}</span>
              <span class="person-sub">${isCoach ? '<span class="meta-badge meta-badge-coral">Huấn luyện viên</span>' : esc(getAuthorRoleLabel(row.authorRole))}</span>
            </div>`;
          },
        },
        {
          label: 'Ngày đăng',
          render: (row) => `<span class="tabular">${row.publishedAt ? formatDateTimeVN(row.publishedAt) : 'Chưa đặt ngày'}</span>`,
        },
        {
          label: 'Nổi bật',
          render: (row) => (row.isFeatured
            ? `<span class="meta-badge meta-badge-warning">${icon('star', 12)} Nổi bật</span>`
            : '<span class="meta-badge meta-badge-neutral">Bài thường</span>'),
        },
        {
          label: 'Lượt xem',
          render: (row) => `<span class="tabular" style="display:inline-flex;align-items:center;gap:5px;font-weight:600">${icon('eye', 14)} ${formatNumberVN(row.viewCount)}</span>`,
        },
        {
          label: 'Trạng thái',
          render: (row) => newsStatusBadge(row.status),
        },
        {
          label: 'Thao tác',
          align: 'right',
          render: (row) => {
            const isPublished = row.status === 'PUBLISHED';
            return `<div class="cell-actions catalog-cell-actions">
              ${renderActionButton({
              iconName: 'eye',
              label: 'Xem trước bài viết',
              className: 'preview-news-btn',
              variant: 'ghost',
              attrs: `data-id="${esc(row.id)}"`,
            })}
              ${renderActionButton({
              iconName: 'star',
              label: row.isFeatured ? 'Bỏ nổi bật' : 'Đánh dấu nổi bật',
              className: `toggle-featured-news-btn ${row.isFeatured ? 'is-featured-active' : ''}`,
              variant: 'ghost',
              permission: 'news:manage',
              attrs: `data-id="${esc(row.id)}"`,
            })}
              ${renderActionButton({
              iconName: 'edit',
              label: 'Sửa bài viết',
              className: 'edit-news-btn',
              variant: 'ghost',
              permission: 'news:manage',
              attrs: `data-id="${esc(row.id)}"`,
            })}
              ${renderActionButton({
              iconName: isPublished ? 'pause' : 'play',
              label: isPublished ? 'Ẩn bài viết' : 'Đăng bài viết',
              className: `toggle-news-status-btn ${isPublished ? 'is-pause' : 'is-activate'}`,
              variant: 'ghost',
              permission: 'news:manage',
              attrs: `data-id="${esc(row.id)}"`,
            })}
              ${renderActionButton({
              iconName: 'trash',
              label: 'Xóa bài viết',
              className: 'delete-news-btn',
              variant: 'danger',
              permission: 'news:manage',
              attrs: `data-id="${esc(row.id)}"`,
            })}
            </div>`;
          },
        },
      ],
      rows,
      emptyHtml: hasAnyFilter
        ? renderFilterEmptyState({ resetId: 'news-filter-reset' })
        : renderEmptyState({
          iconName: 'newspaper',
          title: 'Chưa có tin tức hoặc bài viết nào',
          description: 'Tạo bài viết mới gắn danh mục, chọn tác giả Coach, thiết lập ngày đăng, tin nổi bật và ảnh đại diện (nếu cần).',
          ctaLabel: canManage ? 'Đăng bài viết' : '',
          ctaId: 'empty-add-news',
        }),
      paginationHtml: renderPagination({ ...pagination, prefix: 'news' }),
      ariaLabel: 'Danh sách tin tức và bài viết',
    });

    shell({
      section: 'news',
      topbarActionsHtml,
      contentHtml: `<div class="stack-20">
        ${buildNewsSubnav('articles')}
        ${buildKpiHtml(summary, false)}
        ${buildFilterHtml(categories, authors)}
        ${tableHtml}
      </div>`,
    });
    bindSubnav();

    const byId = new Map(rows.map((r) => [r.id, r]));

    root.querySelectorAll('[data-view-img]').forEach((img) => {
      img.onclick = () => openImageViewer({ src: img.dataset.viewImg, title: img.dataset.viewTitle || 'Ảnh đại diện bài viết' });
    });

    root.querySelector('#add-news-btn')?.addEventListener('click', () => openArticleModal(null));
    root.querySelector('#empty-add-news')?.addEventListener('click', () => openArticleModal(null));

    root.querySelectorAll('.preview-news-btn').forEach((btn) => {
      btn.onclick = () => {
        const item = byId.get(btn.dataset.id);
        if (item) openArticlePreviewDrawer(item);
      };
    });

    root.querySelectorAll('.edit-news-btn').forEach((btn) => {
      btn.onclick = () => {
        if (btn.disabled) return;
        const item = byId.get(btn.dataset.id);
        if (item) openArticleModal(item);
      };
    });

    root.querySelectorAll('.toggle-featured-news-btn').forEach((btn) => {
      btn.onclick = async () => {
        if (btn.disabled) return;
        const item = byId.get(btn.dataset.id);
        if (!item) return;
        const nextFeatured = !item.isFeatured;
        btn.disabled = true;
        try {
          await api(`/admin/news/${encodeURIComponent(item.id)}`, 'PATCH', { isFeatured: nextFeatured });
          toast(nextFeatured ? `Đã đánh dấu nổi bật "${item.title}".` : `Đã bỏ nổi bật "${item.title}".`, 'success');
          await refresh();
        } catch (err) {
          btn.disabled = false;
          toast(err.message, 'danger');
        }
      };
    });

    root.querySelectorAll('.toggle-news-status-btn').forEach((btn) => {
      btn.onclick = async () => {
        if (btn.disabled) return;
        const item = byId.get(btn.dataset.id);
        if (!item) return;
        const nextStatus = item.status === 'PUBLISHED' ? 'HIDDEN' : 'PUBLISHED';
        btn.disabled = true;
        try {
          await api(`/admin/news/${encodeURIComponent(item.id)}`, 'PATCH', { status: nextStatus });
          toast(nextStatus === 'PUBLISHED' ? `Đã đăng bài viết "${item.title}".` : `Đã ẩn bài viết "${item.title}".`, 'success');
          await refresh();
        } catch (err) {
          btn.disabled = false;
          toast(err.message, 'danger');
        }
      };
    });

    root.querySelectorAll('.delete-news-btn').forEach((btn) => {
      btn.onclick = () => {
        if (btn.disabled) return;
        const item = byId.get(btn.dataset.id);
        if (!item) return;
        openConfirmModal({
          title: `Xóa bài viết "${item.title}"`,
          message: 'Bài viết và hình ảnh đại diện đính kèm trên kho lưu trữ (nếu có) sẽ bị xóa vĩnh viễn.',
          confirmLabel: 'Xóa bài viết',
          confirmVariant: 'danger-solid',
          onConfirm: async () => {
            await api(`/admin/news/${encodeURIComponent(item.id)}`, 'DELETE');
            toast(`Đã xóa bài viết "${item.title}".`, 'success');
            await refresh();
          },
        });
      };
    });

    const applyFilter = () => {
      const rawAuthor = root.querySelector('#news-author-filter')?.value || '';
      updateQuery({
        search: root.querySelector('#news-search')?.value?.trim() || '',
        categoryId: root.querySelector('#news-category-filter')?.value || '',
        authorId: rawAuthor && rawAuthor !== '__COACH_ONLY__' ? rawAuthor : '',
        coachOnly: rawAuthor === '__COACH_ONLY__' ? 'true' : '',
        featured: root.querySelector('#news-featured-filter')?.value || 'ALL',
        status: root.querySelector('#news-status-filter')?.value || 'ALL',
        sort: root.querySelector('#news-sort-filter')?.value || 'newest',
        page: 1,
      }, { replace: false });
    };

    const debouncedSearch = debounce(applyFilter, 320);
    root.querySelector('#news-search')?.addEventListener('input', debouncedSearch);
    root.querySelector('#news-category-filter')?.addEventListener('change', applyFilter);
    root.querySelector('#news-author-filter')?.addEventListener('change', applyFilter);
    root.querySelector('#news-featured-filter')?.addEventListener('change', applyFilter);
    root.querySelector('#news-status-filter')?.addEventListener('change', applyFilter);
    root.querySelector('#news-sort-filter')?.addEventListener('change', applyFilter);

    root.querySelector('#news-filter-reset')?.addEventListener('click', () => {
      updateQuery({
        search: '',
        categoryId: '',
        authorId: '',
        coachOnly: '',
        featured: 'ALL',
        status: 'ALL',
        sort: 'newest',
        page: 1,
      }, { replace: false });
    });

    root.querySelectorAll('[data-news-kpi]').forEach((card) => {
      card.onclick = () => {
        const mode = card.getAttribute('data-news-kpi');
        if (mode === 'PUBLISHED') {
          updateQuery({ status: 'PUBLISHED', featured: 'ALL', sort: 'newest', page: 1 }, { replace: false });
        } else if (mode === 'FEATURED') {
          updateQuery({ featured: 'TRUE', status: 'ALL', sort: 'featured', page: 1 }, { replace: false });
        } else if (mode === 'VIEWS') {
          updateQuery({ sort: 'views', status: 'ALL', featured: 'ALL', page: 1 }, { replace: false });
        } else {
          updateQuery({ status: 'ALL', featured: 'ALL', sort: 'newest', page: 1 }, { replace: false });
        }
      };
    });

    bindPagination(root, {
      page: pagination.page,
      totalPages: pagination.totalPages,
      prefix: 'news',
      onChange: (nextPage) => updateQuery({ page: nextPage }, { replace: false }),
    });
  } catch (err) {
    shell({
      section: 'news',
      topbarActionsHtml,
      contentHtml: `<div class="stack-20">${buildNewsSubnav(tab)}${renderErrorState({ title: 'Không tải được Tin tức & Bài viết', message: err.message })}</div>`,
    });
    bindSubnav();
    root.querySelector('#retry-load-btn')?.addEventListener('click', refresh);
  }
}
