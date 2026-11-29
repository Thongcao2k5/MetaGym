import { api } from '../services/api.js';
import { esc, formatBytes, statusBadge } from '../components/format.js';
import { icon } from '../components/icons.js';
import { openConfirmModal, openModal } from '../components/modal.js';
import { renderEmptyState, renderErrorState, renderTableSkeleton } from '../components/states.js';
import { toast } from '../components/toast.js';
import { updateQuery } from '../state/router.js';

let activeCharts = [];

export function destroyAnalyticsCharts() {
  for (const chart of activeCharts) {
    try { chart?.destroy?.(); } catch { /* ignore */ }
  }
  activeCharts = [];
}

function downloadJsonFile(filename, dataObj) {
  if (!globalThis.document?.createElement || !globalThis.URL?.createObjectURL) return;
  const blob = new globalThis.Blob([JSON.stringify(dataObj, null, 2)], { type: 'application/json' });
  const url = globalThis.URL.createObjectURL(blob);
  const a = globalThis.document.createElement('a');
  a.href = url;
  a.download = filename;
  globalThis.document.body?.appendChild(a);
  a.click();
  a.remove();
  globalThis.URL.revokeObjectURL(url);
}

export async function renderMediaAnalyticsPage({ root, params, shell, ChartCtor }) {
  destroyAnalyticsCharts();
  const tab = params?.get('tab') === 'storage' ? 'storage' : 'analytics';

  const tabsHtml = `<div class="media-subnav" role="tablist" aria-label="Thống kê và Lưu trữ">
    <button type="button" class="media-subnav-btn" role="tab" aria-selected="${tab === 'analytics'}" data-an-tab="analytics">${icon('chartLine', 15)} Thống kê truy cập</button>
    <button type="button" class="media-subnav-btn" role="tab" aria-selected="${tab === 'storage'}" data-an-tab="storage">${icon('hardDrive', 15)} Lưu trữ &amp; Hạn mức</button>
  </div>`;

  const buildAnalyticsSkeleton = () => (tab === 'storage'
    ? `<section class="media-kpi-strip mb-3" aria-busy="true">
        ${['Nhà cung cấp lưu trữ', 'Tổng dung lượng (Gốc + Biến thể)', 'Ảnh gốc / Biến thể', 'Thao tác bảo trì'].map((label) => `
          <article class="kpi-card">
            <div class="kpi-label">${label}</div>
            <div class="kpi-value tabular"><span class="skel skel-kpi-val"></span></div>
          </article>`).join('')}
      </section>
      <section class="media-collections-grid mb-3" aria-busy="true">
        <div class="meta-card p-3 stack-12"><div class="skel" style="height:20px;width:50%"></div>${Array.from({ length: 4 }).map(() => '<div class="skel" style="height:32px;width:100%"></div>').join('')}</div>
        <div class="meta-card p-3 stack-12"><div class="skel" style="height:20px;width:55%"></div>${Array.from({ length: 4 }).map(() => '<div class="skel" style="height:32px;width:100%"></div>').join('')}</div>
      </section>
      ${renderTableSkeleton(4)}`
    : `<section class="media-kpi-strip mb-3" aria-busy="true">
        ${['Lượt xem thực tế', 'Lượt truy cập tự động', 'Băng thông phục vụ', 'Lượt gọi API'].map((label) => `
          <article class="kpi-card">
            <div class="kpi-label">${label}</div>
            <div class="kpi-value tabular"><span class="skel skel-kpi-val"></span></div>
          </article>`).join('')}
      </section>
      <section class="media-charts-grid mb-3" aria-busy="true">
        ${['Tải lên 14 ngày gần nhất', 'Lượt xem thật và tự động', 'Phân bổ mã phản hồi API'].map((title) => `
          <div class="meta-card p-3">
            <h3 class="card-title mb-2">${title}</h3>
            <div class="chart-box"><div class="skel" style="height:100%;width:100%;border-radius:var(--meta-radius-sm)"></div></div>
          </div>`).join('')}
      </section>
      ${renderTableSkeleton(4)}`);

  shell({
    section: 'media-analytics',
    contentHtml: `${tabsHtml}<div id="analytics-tab-body">${buildAnalyticsSkeleton()}</div>`,
  });

  const bodyEl = root.querySelector('#analytics-tab-body');
  root.querySelectorAll('[data-an-tab]').forEach((btn) => {
    btn.addEventListener('click', () => updateQuery({ tab: btn.getAttribute('data-an-tab') }, { replace: false }));
  });

  async function renderAnalyticsTab() {
    try {
      const [statsRes, anRes] = await Promise.all([api('/stats'), api('/analytics/overview')]);
      const stats = statsRes.data || {};
      const an = anRes.data || {};
      const apiReq = an.apiRequests || {};

      bodyEl.innerHTML = `
        <section class="media-kpi-strip mb-3">
          <article class="kpi-card">
            <div class="kpi-label">Lượt xem thực tế</div>
            <div class="kpi-value tabular" style="color:var(--meta-success)">${Number(an.realViews || 0)}</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-label">Lượt truy cập tự động</div>
            <div class="kpi-value tabular" style="color:var(--meta-warning)">${Number(an.botViews || 0)}</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-label">Băng thông phục vụ</div>
            <div class="kpi-value tabular">${formatBytes(an.totalBandwidthBytes || 0)}</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-label">Lượt gọi API (${Number(apiReq.avgResponseMs || 0)} ms TB)</div>
            <div class="kpi-value tabular">${Number(apiReq.totalRequests || 0)}</div>
          </article>
        </section>

        <section class="media-charts-grid mb-3">
          <div class="meta-card p-3">
            <h3 class="card-title mb-2">Tải lên 14 ngày gần nhất</h3>
            <div class="chart-box"><canvas id="chart-uploads-daily"></canvas></div>
          </div>
          <div class="meta-card p-3">
            <h3 class="card-title mb-2">Lượt xem thật và tự động</h3>
            <div class="chart-box"><canvas id="chart-views-bot"></canvas></div>
          </div>
          <div class="meta-card p-3">
            <h3 class="card-title mb-2">Phân bổ mã phản hồi API</h3>
            <div class="chart-box"><canvas id="chart-api-status"></canvas></div>
          </div>
        </section>

        <section class="media-collections-grid">
          <div class="meta-card p-3">
            <h3 class="card-title mb-2">Ảnh được xem nhiều nhất</h3>
            ${!an.topViewed?.length
              ? renderEmptyState({ title: 'Chưa có lượt xem nào', message: 'Lượt xem công khai hoặc qua liên kết chia sẻ sẽ thống kê tại đây.' })
              : `<div class="table-responsive"><table class="table table-sm align-middle mb-0 tabular">
                  <thead><tr><th>Tên ảnh</th><th>Kích thước</th><th>Lượt xem</th><th>Lượt tải</th></tr></thead>
                  <tbody>${an.topViewed.map((r) => `<tr>
                    <td><strong>${esc(r.filename)}</strong></td>
                    <td>${formatBytes(r.sizeBytes)}</td>
                    <td>${Number(r.viewCount || 0)}</td>
                    <td>${Number(r.downloadCount || 0)}</td>
                  </tr>`).join('')}</tbody>
                </table></div>`}
          </div>

          <div class="meta-card p-3">
            <h3 class="card-title mb-2">Ảnh được tải nhiều nhất</h3>
            ${!an.topDownloaded?.length
              ? renderEmptyState({ title: 'Chưa có lượt tải nào', message: 'Số lượt tải xuống tệp gốc sẽ hiển thị tại đây.' })
              : `<div class="table-responsive"><table class="table table-sm align-middle mb-0 tabular">
                  <thead><tr><th>Tên ảnh</th><th>Kích thước</th><th>Lượt tải</th><th>Lượt xem</th></tr></thead>
                  <tbody>${an.topDownloaded.map((r) => `<tr>
                    <td><strong>${esc(r.filename)}</strong></td>
                    <td>${formatBytes(r.sizeBytes)}</td>
                    <td>${Number(r.downloadCount || 0)}</td>
                    <td>${Number(r.viewCount || 0)}</td>
                  </tr>`).join('')}</tbody>
                </table></div>`}
          </div>
        </section>
      `;

      if (typeof ChartCtor === 'function') {
        const gridColor = 'rgba(255, 255, 255, 0.08)';
        const textColor = '#8E95A5';

        const uploadCanvas = bodyEl.querySelector('#chart-uploads-daily');
        if (uploadCanvas) {
          const uploadDays = stats.uploadsByDay || [];
          activeCharts.push(new ChartCtor(uploadCanvas, {
            type: 'bar',
            data: {
              labels: uploadDays.map((d) => d.day.slice(5)),
              datasets: [{
                label: 'Số ảnh tải lên',
                data: uploadDays.map((d) => d.uploads),
                backgroundColor: '#FF5E36',
                borderRadius: 6,
              }],
            },
            options: {
              responsive: true,
              maintainAspectRatio: false,
              scales: {
                x: { grid: { color: gridColor }, ticks: { color: textColor } },
                y: { beginAtZero: true, grid: { color: gridColor }, ticks: { color: textColor, precision: 0 } },
              },
            },
          }));
        }

        const viewsCanvas = bodyEl.querySelector('#chart-views-bot');
        if (viewsCanvas) {
          const viewDays = an.viewsByDay || [];
          activeCharts.push(new ChartCtor(viewsCanvas, {
            type: 'line',
            data: {
              labels: viewDays.map((d) => d.day.slice(5)),
              datasets: [
                { label: 'Người dùng thật', data: viewDays.map((d) => d.realViews), borderColor: '#2ECC71', backgroundColor: 'rgba(46,204,113,0.18)', tension: 0.3 },
                { label: 'Tự động / Bot', data: viewDays.map((d) => d.botViews), borderColor: '#F39C12', backgroundColor: 'rgba(243,156,18,0.18)', tension: 0.3 },
              ],
            },
            options: {
              responsive: true,
              maintainAspectRatio: false,
              scales: {
                x: { grid: { color: gridColor }, ticks: { color: textColor } },
                y: { beginAtZero: true, grid: { color: gridColor }, ticks: { color: textColor, precision: 0 } },
              },
            },
          }));
        }

        const statusCanvas = bodyEl.querySelector('#chart-api-status');
        if (statusCanvas) {
          activeCharts.push(new ChartCtor(statusCanvas, {
            type: 'doughnut',
            data: {
              labels: ['2xx Thành công', '3xx Chuyển hướng', '4xx Lỗi máy khách', '5xx Lỗi máy chủ'],
              datasets: [{
                data: [
                  Number(apiReq.status2xx || 0),
                  Number(apiReq.status3xx || 0),
                  Number(apiReq.status4xx || 0),
                  Number(apiReq.status5xx || 0),
                ],
                backgroundColor: ['#2ECC71', '#70AEE8', '#F39C12', '#F15B64'],
                borderWidth: 0,
              }],
            },
            options: { responsive: true, maintainAspectRatio: false },
          }));
        }
      }
    } catch (err) {
      bodyEl.innerHTML = renderErrorState({ title: 'Không tải được dữ liệu thống kê', message: err.message });
    }
  }

  async function renderStorageTab() {
    try {
      const [sumRes, usersRes] = await Promise.all([
        api('/admin/storage/summary'),
        api('/admin/image-users'),
      ]);
      const sum = sumRes.data || {};
      const users = usersRes.data || [];
      const health = sum.providerHealth || {};

      bodyEl.innerHTML = `
        <section class="media-kpi-strip mb-3">
          <article class="kpi-card">
            <div class="kpi-label">Nhà cung cấp lưu trữ</div>
            <div class="kpi-value" style="font-size:20px">${esc((health.provider || 'local').toUpperCase())} ${statusBadge(health.status === 'healthy' ? 'ACTIVE' : 'FAILED', health.status === 'healthy' ? 'Ổn định' : 'Lỗi kết nối')}</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-label">Tổng dung lượng (Gốc + Biến thể)</div>
            <div class="kpi-value tabular">${formatBytes(sum.totalBytes || 0)}</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-label">Ảnh gốc / Biến thể</div>
            <div class="kpi-value tabular">${Number(sum.imageCount || 0)} / ${Number(sum.variantCount || 0)}</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-label">Thao tác bảo trì</div>
            <div class="d-flex flex-wrap gap-2 mt-2">
              <button type="button" class="btn btn-graphite btn-sm" id="btn-scan-orphans">${icon('search', 14)} Quét tệp dư thừa</button>
              <button type="button" class="btn btn-graphite btn-sm" id="btn-backup-meta">${icon('download', 14)} Sao lưu JSON</button>
              <button type="button" class="btn btn-graphite btn-sm" id="btn-restore-meta">${icon('upload', 14)} Khôi phục</button>
            </div>
          </article>
        </section>

        <div id="orphan-scan-box" hidden class="meta-card p-3 mb-3"></div>

        <section class="media-collections-grid mb-3">
          <div class="meta-card p-3">
            <h3 class="card-title mb-2">Phân bổ theo định dạng</h3>
            ${!sum.byFormat?.length
              ? renderEmptyState({ title: 'Chưa có tệp ảnh nào', message: 'Thống kê dung lượng theo định dạng sẽ xuất hiện sau khi tải ảnh lên.' })
              : `<div class="table-responsive"><table class="table table-sm align-middle mb-0 tabular">
                  <thead><tr><th>Định dạng</th><th>Loại tệp (MIME)</th><th>Số lượng</th><th>Dung lượng</th></tr></thead>
                  <tbody>${sum.byFormat.map((f) => `<tr>
                    <td><strong>${esc(f.extension.toUpperCase())}</strong></td>
                    <td><code>${esc(f.mimeType)}</code></td>
                    <td>${Number(f.count || 0)}</td>
                    <td>${formatBytes(f.totalBytes)}</td>
                  </tr>`).join('')}</tbody>
                </table></div>`}
          </div>

          <div class="meta-card p-3">
            <h3 class="card-title mb-2">Danh sách kho lưu trữ</h3>
            <div class="table-responsive"><table class="table table-sm align-middle mb-0">
              <thead><tr><th>Tên</th><th>Loại</th><th>Mặc định</th><th>Trạng thái</th></tr></thead>
              <tbody>${(sum.providers || []).map((p) => `<tr>
                <td><strong>${esc(p.name)}</strong></td>
                <td><code>${esc(p.type)}</code></td>
                <td>${p.is_default ? 'Mặc định' : '—'}</td>
                <td>${statusBadge(p.is_active ? 'ACTIVE' : 'INACTIVE', p.is_active ? 'Bật' : 'Tắt')}</td>
              </tr>`).join('')}</tbody>
            </table></div>
          </div>
        </section>

        <section class="meta-card p-3">
          <h3 class="card-title mb-2">Quản lý hạn mức người dùng</h3>
          <div class="table-responsive"><table class="table table-hover align-middle mb-0">
            <thead><tr>
              <th>Người dùng</th>
              <th>Vai trò</th>
              <th>Số ảnh</th>
              <th>Mức sử dụng hạn mức</th>
              <th>Thao tác</th>
            </tr></thead>
            <tbody>${users.map((u) => {
              const pct = u.storageQuotaBytes > 0 ? Math.min(100, Math.round((u.storageUsedBytes / u.storageQuotaBytes) * 100)) : 0;
              const cls = pct >= 90 ? 'full' : pct >= 70 ? 'near' : '';
              return `<tr>
                <td>
                  <div class="fw-semibold">${esc(u.fullName)}</div>
                  <div class="text-secondary" style="font-size:12px">${esc(u.email)}</div>
                </td>
                <td><code>${esc(u.roleCode)}</code></td>
                <td class="tabular">${Number(u.imageCount || 0)}</td>
                <td style="min-width:220px">
                  <div class="d-flex justify-content-between tabular" style="font-size:12px">
                    <span>${formatBytes(u.storageUsedBytes)} / ${formatBytes(u.storageQuotaBytes)}</span>
                    <span>${pct}%</span>
                  </div>
                  <div class="seat-track mt-1"><div class="seat-fill ${cls}" style="width:${pct}%"></div></div>
                </td>
                <td>
                  <button type="button" class="btn btn-graphite btn-sm edit-quota-btn" data-id="${esc(u.id)}" data-name="${esc(u.fullName)}" data-quota="${u.storageQuotaBytes}" data-role="${esc(u.roleCode)}">
                    ${icon('edit', 14)} Sửa hạn mức
                  </button>
                </td>
              </tr>`;
            }).join('')}</tbody>
          </table></div>
        </section>
      `;

      bodyEl.querySelectorAll('.edit-quota-btn').forEach((btn) => {
        btn.addEventListener('click', () => {
          const id = btn.getAttribute('data-id');
          const name = btn.getAttribute('data-name');
          const curMb = Math.round(Number(btn.getAttribute('data-quota') || 1073741824) / (1024 * 1024));
          const curRole = btn.getAttribute('data-role') || 'user';
          openModal({
            title: `Cập nhật hạn mức — ${name}`,
            maxWidth: '440px',
            bodyHtml: `<form id="quota-form">
              <div class="mb-3">
                <label class="form-label" for="qt-mb">Giới hạn dung lượng (MB)</label>
                <input type="number" id="qt-mb" class="form-control tabular" min="1" max="1048576" value="${curMb}" required />
              </div>
              <div class="mb-2">
                <label class="form-label" for="qt-role">Vai trò lưu trữ ảnh</label>
                <select id="qt-role" class="form-select">
                  <option value="user" ${curRole === 'user' ? 'selected' : ''}>Người dùng</option>
                  <option value="admin" ${curRole === 'admin' ? 'selected' : ''}>Quản trị</option>
                  <option value="super_admin" ${curRole === 'super_admin' ? 'selected' : ''}>Quản trị cấp cao</option>
                </select>
              </div>
            </form>`,
            footerHtml: `<button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
              <button type="submit" form="quota-form" class="btn btn-primary">Lưu hạn mức</button>`,
            onMount: (modal) => {
              modal.dialog.querySelector('#quota-form')?.addEventListener('submit', async (e) => {
                e.preventDefault();
                const mb = Number(modal.dialog.querySelector('#qt-mb')?.value || 1024);
                try {
                  await api(`/admin/image-users/${id}/quota`, 'PATCH', {
                    storageQuotaBytes: mb * 1024 * 1024,
                    roleCode: modal.dialog.querySelector('#qt-role')?.value,
                  });
                  toast('Đã cập nhật hạn mức lưu trữ.', 'success');
                  modal.close();
                  await renderStorageTab();
                } catch (err) {
                  toast(err.message || 'Không thể cập nhật hạn mức.', 'danger');
                }
              });
            },
          });
        });
      });

      const scanBox = bodyEl.querySelector('#orphan-scan-box');
      bodyEl.querySelector('#btn-scan-orphans')?.addEventListener('click', async () => {
        try {
          const res = await api('/admin/storage/scan-orphans', 'POST');
          const d = res.data;
          if (scanBox) {
            scanBox.hidden = false;
            scanBox.innerHTML = `<div class="d-flex justify-content-between align-items-center mb-2">
              <strong>Kết quả quét tệp dư thừa</strong>
              ${d.orphanFiles?.length ? `<button type="button" class="btn btn-danger btn-sm" id="btn-clean-orphans">${icon('trash', 14)} Dọn ${d.orphanFiles.length} tệp dư thừa</button>` : ''}
            </div>
            <p class="mb-1 tabular" style="font-size:13px">Đã quét <strong>${d.scannedStorageCount}</strong> tệp trên kho lưu trữ · <strong>${d.scannedDbCount}</strong> bản ghi trong cơ sở dữ liệu.</p>
            <p class="mb-0 text-secondary" style="font-size:12px">Tệp dư trên kho lưu trữ: ${d.orphanFiles?.length || 0} · Bản ghi thiếu tệp gốc: ${d.missingInStorage?.length || 0}</p>`;

            scanBox.querySelector('#btn-clean-orphans')?.addEventListener('click', () => {
              openConfirmModal({
                title: 'Xác nhận dọn tệp dư thừa',
                message: `Sẽ xóa ${d.orphanFiles.length} tệp trên kho lưu trữ không còn liên kết trong cơ sở dữ liệu.`,
                confirmLabel: 'Xóa tệp dư thừa',
                confirmClass: 'btn-danger',
                onConfirm: async () => {
                  await api('/admin/storage/cleanup-orphans', 'POST', { keys: d.orphanFiles });
                  toast('Đã dọn sạch tệp dư thừa.', 'success');
                  scanBox.hidden = true;
                },
              });
            });
          }
        } catch (err) {
          toast(err.message || 'Không thể quét tệp dư thừa.', 'danger');
        }
      });

      bodyEl.querySelector('#btn-backup-meta')?.addEventListener('click', async () => {
        try {
          const res = await api('/admin/storage/backup-metadata', 'POST');
          downloadJsonFile(`metagym-image-metadata-${new Date().toISOString().slice(0, 10)}.json`, res.data);
          toast('Đã xuất tệp sao lưu dữ liệu JSON.', 'success');
        } catch (err) {
          toast(err.message || 'Không thể sao lưu dữ liệu.', 'danger');
        }
      });

      bodyEl.querySelector('#btn-restore-meta')?.addEventListener('click', () => {
        openModal({
          title: 'Khôi phục dữ liệu từ JSON',
          maxWidth: '520px',
          bodyHtml: `<form id="restore-meta-form">
            <label class="form-label" for="rm-json">Dán nội dung JSON sao lưu dữ liệu</label>
            <textarea id="rm-json" class="form-control" rows="8" required placeholder='{"systemSettings":{},"tags":[],"folders":[],"albums":[]}'></textarea>
          </form>`,
          footerHtml: `<button type="button" class="btn btn-ghost" data-close-modal>Hủy</button>
            <button type="submit" form="restore-meta-form" class="btn btn-primary">Khôi phục</button>`,
          onMount: (modal) => {
            modal.dialog.querySelector('#restore-meta-form')?.addEventListener('submit', async (e) => {
              e.preventDefault();
              let parsed;
              try {
                parsed = JSON.parse(modal.dialog.querySelector('#rm-json')?.value || '{}');
              } catch {
                toast('Dữ liệu JSON không hợp lệ.', 'danger');
                return;
              }
              try {
                await api('/admin/storage/restore-metadata', 'POST', {
                  systemSettings: parsed.systemSettings,
                  tags: parsed.tags,
                  folders: parsed.folders,
                  albums: parsed.albums,
                });
                toast('Đã khôi phục dữ liệu thành công.', 'success');
                modal.close();
                await renderStorageTab();
              } catch (err) {
                toast(err.message || 'Không thể khôi phục dữ liệu.', 'danger');
              }
            });
          },
        });
      });
    } catch (err) {
      bodyEl.innerHTML = renderErrorState({ title: 'Không tải được thông tin lưu trữ', message: err.message });
    }
  }

  if (tab === 'storage') await renderStorageTab();
  else await renderAnalyticsTab();
}
