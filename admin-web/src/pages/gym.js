import { api, getToken } from '../services/api.js';
import { esc } from '../components/format.js';
import { icon } from '../components/icons.js';
import { renderErrorState } from '../components/states.js';
import { toast } from '../components/toast.js';

const ALLOWED_IMAGE_TYPES = new Set(['image/jpeg', 'image/png']);
const MAX_IMAGE_BYTES = 5 * 1024 * 1024;

function getApiBase() {
  try {
    return (import.meta.env?.VITE_API_BASE_URL || '/api/v1').replace(/\/$/, '');
  } catch {
    return '/api/v1';
  }
}

function publicMediaUrl(mediaId) {
  if (!mediaId) return '';
  return `${getApiBase()}/media/public/${encodeURIComponent(mediaId)}`;
}

function formatOpeningHours(openingHours) {
  if (!openingHours) return '';
  if (typeof openingHours === 'string') return openingHours.trim();
  if (typeof openingHours === 'object') {
    if (typeof openingHours.summary === 'string' && openingHours.summary.trim()) {
      return openingHours.summary.trim();
    }
    const entries = Object.entries(openingHours).filter(([, value]) => value !== null && value !== undefined && String(value).trim() !== '');
    if (entries.length === 0) return '';
    return entries.map(([key, value]) => `${key}: ${value}`).join(' · ');
  }
  return '';
}

async function uploadGymCoverImage(file) {
  if (!file) throw new Error('Vui lòng chọn tệp ảnh bìa phòng gym.');
  const mimeType = String(file.type || '').toLowerCase();
  if (!ALLOWED_IMAGE_TYPES.has(mimeType)) {
    throw new Error('Chỉ hỗ trợ ảnh định dạng JPEG (.jpg, .jpeg) hoặc PNG (.png).');
  }
  if (Number(file.size || 0) > MAX_IMAGE_BYTES) {
    throw new Error('Ảnh bìa vượt quá giới hạn tối đa 5 MB.');
  }

  const token = getToken();
  const binaryBody = typeof file.arrayBuffer === 'function' ? await file.arrayBuffer() : file;
  const response = await globalThis.fetch(`${getApiBase()}/media/images`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': mimeType,
      'x-image-purpose': 'GYM',
      'x-file-name': encodeURIComponent(file.name || 'gym-cover').slice(0, 200),
    },
    body: binaryBody,
  });

  const payload = await response.json().catch(() => ({}));
  if (!response.ok) {
    throw new Error(payload?.error?.message || `Tải ảnh bìa thất bại (HTTP ${response.status})`);
  }
  const mediaId = payload?.data?.id;
  if (!mediaId) {
    throw new Error('Máy chủ không trả về mã ảnh bìa hợp lệ.');
  }
  return {
    id: mediaId,
    publicUrl: payload?.data?.publicUrl || publicMediaUrl(mediaId),
  };
}

export async function renderGymPage({ root, params, shell }) {
  shell({
    section: 'gym',
    contentHtml: `<div class="grid-split" aria-busy="true" aria-label="Đang tải thông tin phòng gym">
      <div class="meta-card stack-16">
        <div>
          <h2 class="card-title-text">Thông tin phòng gym công khai</h2>
          <p class="card-sub">Đồng bộ trực tiếp lên ứng dụng Member và Coach sau khi lưu.</p>
        </div>
        ${Array.from({ length: 5 }).map(() => '<div class="skel" style="height:44px;width:100%"></div>').join('')}
      </div>
      <div class="stack-20">
        <section class="meta-card stack-12">
          <h2 class="card-title-text">Xem trước trên ứng dụng</h2>
          <div class="skel" style="height:180px;width:100%;border-radius:var(--meta-radius-md)"></div>
        </section>
      </div>
    </div>`,
  });

  try {
    const { data } = await api('/gym-profile');
    const hoursText = formatOpeningHours(data.openingHours);

    let currentCoverMediaId = data.coverMediaId || null;

    const renderCoverPreviewHtml = (mediaId) => (mediaId
      ? `<div style="display:flex;align-items:center;gap:12px;margin-top:8px;flex-wrap:wrap">
        <img id="gym-cover-preview" src="${esc(publicMediaUrl(mediaId))}" alt="Ảnh bìa phòng gym" width="144" height="84" loading="lazy" decoding="async" style="width:144px;height:84px;object-fit:cover;border-radius:12px;border:1px solid var(--meta-border)" />
        <div style="display:flex;flex-direction:column;gap:6px">
          <span class="meta-badge meta-badge-success">Đã gắn ảnh bìa công khai</span>
          <button type="button" class="btn btn-ghost btn-sm" id="gym-cover-remove">Gỡ ảnh bìa</button>
        </div>
      </div>`
      : '<span class="field-hint">Chưa có ảnh bìa phòng gym. Hỗ trợ JPEG/PNG tối đa 5 MB.</span>');

    const renderAppPreviewCoverHtml = (mediaId) => (mediaId
      ? `<img src="${esc(publicMediaUrl(mediaId))}" alt="Ảnh bìa Meta Gym" loading="lazy" decoding="async" style="width:100%;max-height:180px;object-fit:cover;border-radius:12px;border:1px solid var(--meta-border);margin-bottom:10px" />`
      : '');

    const contentHtml = `<div class="grid-split">
      <form id="gym-form" class="meta-card stack-16 no-print" novalidate>
        <div>
          <h2 class="card-title-text">Thông tin phòng gym công khai</h2>
          <p class="card-sub">Đồng bộ trực tiếp lên ứng dụng Member và Coach sau khi lưu.</p>
        </div>
        <div class="field"><label class="field-label" for="gym-name">Tên phòng gym</label><input id="gym-name" class="form-control" name="name" value="${esc(data.name || '')}" required /></div>
        <div class="field"><label class="field-label" for="gym-address">Địa chỉ</label><input id="gym-address" class="form-control" name="address" value="${esc(data.address || '')}" required /></div>
        <div class="grid-2">
          <div class="field"><label class="field-label" for="gym-phone">Số điện thoại</label><input id="gym-phone" class="form-control tabular" name="phone" value="${esc(data.phone || '')}" /></div>
          <div class="field"><label class="field-label" for="gym-email">Email liên hệ</label><input id="gym-email" class="form-control" name="email" type="email" value="${esc(data.email || '')}" /></div>
        </div>
        <div class="field">
          <label class="field-label" for="gym-cover-file">Ảnh bìa phòng gym công khai (JPEG / PNG, tối đa 5 MB)</label>
          <input id="gym-cover-file" class="form-control" type="file" accept="image/jpeg,image/png" />
          <span class="field-hint" id="gym-cover-status"></span>
          <div id="gym-cover-preview-wrap">${renderCoverPreviewHtml(currentCoverMediaId)}</div>
        </div>
        <div class="field"><label class="field-label" for="gym-desc">Mô tả phòng gym</label><textarea id="gym-desc" class="form-control" name="description">${esc(data.description || '')}</textarea></div>
        <div class="field"><label class="field-label" for="gym-rules">Nội quy phòng tập</label><textarea id="gym-rules" class="form-control" name="rules">${esc(data.rules || '')}</textarea></div>
        <div style="display:flex;justify-content:flex-end">
          <button type="submit" class="btn btn-primary" id="gym-save-btn">${icon('check', 16)} Lưu hồ sơ phòng gym</button>
        </div>
      </form>

      <div class="stack-20">
        <section class="meta-card no-print stack-12" aria-label="Xem trước công khai">
          <div>
            <h2 class="card-title-text">Xem trước trên ứng dụng</h2>
            <p class="card-sub mb-0">Thông tin hiển thị với Hội viên và Huấn luyện viên trên ứng dụng di động.</p>
          </div>
          <div class="impact-box stack-8">
            <div id="gym-app-preview-cover">${renderAppPreviewCoverHtml(currentCoverMediaId)}</div>
            <div style="font-size:16px;font-weight:700;color:var(--meta-text-strong)">${esc(data.name || 'Meta Gym')}</div>
            <div style="font-size:13px;color:var(--meta-text-secondary)">${esc(data.address || 'Chưa cập nhật địa chỉ')}</div>
            ${hoursText ? `<div class="field-hint">Giờ mở cửa: ${esc(hoursText)}</div>` : ''}
            ${data.phone ? `<div class="field-hint tabular">Hotline: ${esc(data.phone)}</div>` : ''}
            ${data.email ? `<div class="field-hint">Email: ${esc(data.email)}</div>` : ''}
            ${data.description ? `<p class="field-hint mb-0" style="white-space:pre-line">${esc(data.description)}</p>` : ''}
          </div>
        </section>

        <section class="meta-card no-print stack-12" aria-label="Lối tắt điểm danh Face ID">
          <div>
            <h2 class="card-title-text">Điểm danh tại quầy</h2>
            <p class="card-sub mb-0">Màn hình quét Face ID liên tục đã được tách thành trang chuyên dụng dành cho máy tính/tablet tại quầy lễ tân.</p>
          </div>
          <div>
            <a href="#/admin/face-checkin" class="btn btn-graphite" id="gym-open-face-checkin">${icon('camera', 16)} Mở trang Điểm danh Face ID</a>
          </div>
        </section>
      </div>
    </div>`;

    shell({ section: 'gym', contentHtml });

    const coverFileInput = root.querySelector('#gym-cover-file');
    const coverStatusEl = root.querySelector('#gym-cover-status');
    const coverPreviewWrap = root.querySelector('#gym-cover-preview-wrap');
    const appPreviewCover = root.querySelector('#gym-app-preview-cover');
    let coverUploading = false;

    const syncCoverPreviews = () => {
      if (coverPreviewWrap) {
        coverPreviewWrap.innerHTML = renderCoverPreviewHtml(currentCoverMediaId);
        const removeBtn = coverPreviewWrap.querySelector('#gym-cover-remove');
        if (removeBtn) {
          removeBtn.onclick = () => {
            currentCoverMediaId = null;
            if (coverFileInput) coverFileInput.value = '';
            if (coverStatusEl) coverStatusEl.textContent = 'Đã gỡ ảnh bìa. Bấm Lưu hồ sơ phòng gym để áp dụng.';
            syncCoverPreviews();
          };
        }
      }
      if (appPreviewCover) {
        appPreviewCover.innerHTML = renderAppPreviewCoverHtml(currentCoverMediaId);
      }
    };

    syncCoverPreviews();

    if (coverFileInput) {
      coverFileInput.onchange = async () => {
        const file = coverFileInput.files?.[0];
        if (!file) return;
        coverUploading = true;
        if (coverStatusEl) coverStatusEl.textContent = 'Đang tải ảnh bìa lên máy chủ…';
        try {
          const uploaded = await uploadGymCoverImage(file);
          currentCoverMediaId = uploaded.id;
          if (coverStatusEl) coverStatusEl.textContent = 'Đã tải ảnh bìa thành công. Bấm Lưu hồ sơ phòng gym để lưu.';
          syncCoverPreviews();
        } catch (error) {
          if (coverStatusEl) coverStatusEl.textContent = '';
          toast(error.message, 'danger');
        } finally {
          coverUploading = false;
        }
      };
    }

    const form = root.querySelector('#gym-form');
    if (form) {
      form.onsubmit = async (event) => {
        event.preventDefault();
        if (coverUploading) {
          toast('Ảnh bìa đang được tải lên, vui lòng đợi hoàn tất.', 'warn');
          return;
        }
        const saveBtn = root.querySelector('#gym-save-btn');
        if (saveBtn) saveBtn.disabled = true;
        try {
          const payload = {
            name: (form.querySelector('[name="name"]')?.value || '').trim(),
            address: (form.querySelector('[name="address"]')?.value || '').trim(),
            phone: (form.querySelector('[name="phone"]')?.value || '').trim() || null,
            email: (form.querySelector('[name="email"]')?.value || '').trim() || null,
            description: (form.querySelector('[name="description"]')?.value || '').trim() || null,
            rules: (form.querySelector('[name="rules"]')?.value || '').trim() || null,
            coverMediaId: currentCoverMediaId || null,
          };
          await api('/admin/gym-profile', 'PATCH', payload);
          toast('Đã cập nhật thông tin phòng gym.');
          await renderGymPage({ root, params, shell });
        } catch (error) {
          toast(error.message, 'danger');
          if (saveBtn) saveBtn.disabled = false;
        }
      };
    }
  } catch (error) {
    shell({ section: 'gym', contentHtml: renderErrorState({ title: 'Không tải được thông tin phòng gym', message: error.message }) });
    const retry = root.querySelector('#retry-load-btn');
    if (retry) retry.onclick = () => renderGymPage({ root, params, shell });
  }
}
