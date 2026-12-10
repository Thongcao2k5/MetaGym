import { api, ApiError } from '../services/api.js';
import { esc } from '../components/format.js';
import { icon } from '../components/icons.js';

const scanInterval = 250;
const resultDisplayTime = 2500;
const waitingMessage = 'Đưa một khuôn mặt vào giữa khung hình để tự động điểm danh.';
const retryableFrameErrors = new Set(['FACE_DARK', 'FACE_SMALL', 'FACE_POSITION', 'FACE_POSE', 'FACE_COUNT']);
const visitTime = new Intl.DateTimeFormat('vi-VN', {
  timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit', second: '2-digit',
});

async function detectCameraFaces(frame) {
  const { detectFaceBoxes } = await import('./face-presence.js');
  return detectFaceBoxes(frame);
}

function alignmentHint(box, frame) {
  const [x, y, width, height] = box;
  if (Math.min(width, height) < 110 || height / frame.height < 0.32) {
    return 'Đưa khuôn mặt gần camera hơn.';
  }
  if (width / frame.width > 0.50 || height / frame.height > 0.72) {
    return 'Lùi xa camera một chút.';
  }
  if (Math.abs((x + width / 2) / frame.width - 0.5) > 0.16
    || Math.abs((y + height / 2) / frame.height - 0.5) > 0.16) {
    return 'Đưa khuôn mặt vào giữa khung.';
  }
  return '';
}

export const faceCheckinHtml = `
  <div id="face-checkin" class="face-checkin-layout" aria-labelledby="face-checkin-title">
    <section class="meta-card face-kiosk-card stack-16">
      <div class="face-kiosk-header">
        <div>
          <div class="face-live-pill" id="face-live-pill">
            <span class="face-live-dot" aria-hidden="true"></span>
            <span id="face-live-label">Chưa bật camera</span>
          </div>
          <h2 class="card-title-text mt-2 mb-1" id="face-checkin-title">Camera điểm danh trực tiếp</h2>
          <p class="card-sub mb-0">Tự động nhận diện khuôn mặt liên tục — hội viên chỉ cần đứng trước camera tại quầy.</p>
        </div>
        <div class="face-kiosk-actions">
          <button type="button" id="face-fullscreen-btn" class="btn btn-graphite btn-sm" title="Chế độ toàn màn hình tại quầy">
            ${icon('zoomIn', 15)} Toàn màn hình
          </button>
          <button type="button" id="face-camera-toggle" class="btn btn-primary btn-sm">Mở camera</button>
        </div>
      </div>

      <div id="face-camera-stage" class="face-camera-stage">
        <div id="face-camera-placeholder" class="face-camera-placeholder">
          <div class="face-camera-placeholder-icon" aria-hidden="true">${icon('camera', 28)}</div>
          <div class="face-camera-placeholder-title" id="face-placeholder-title">Camera điểm danh đang chờ khởi động</div>
          <div class="face-camera-placeholder-sub">Cho phép quyền camera trên trình duyệt để hệ thống tự động quét liên tục.</div>
        </div>
        <div id="face-camera-frame" class="face-camera-frame" hidden>
          <div class="face-camera-preview">
            <video id="face-camera" aria-label="Camera tại quầy" autoplay muted playsinline hidden></video>
            <div class="face-camera-guide" aria-hidden="true"></div>
            <div class="face-camera-member" id="face-member-name" hidden></div>
          </div>
        </div>
      </div>

      <div id="face-status-banner" class="face-status-banner" role="status" aria-live="polite">
        <span class="face-status-indicator" aria-hidden="true"></span>
        <p id="face-checkin-status" class="face-status-text mb-0">Camera đang tắt.</p>
      </div>
    </section>

    <aside class="meta-card face-visits-card stack-16" aria-labelledby="face-visits-title">
      <div class="d-flex align-items-start justify-content-between flex-wrap gap-2">
        <div>
          <h2 id="face-visits-title" class="card-title-text mb-1">Lượt đến hôm nay</h2>
          <p class="card-sub mb-0">Cập nhật tự động ngay sau mỗi lượt nhận diện thành công.</p>
        </div>
        <button type="button" id="face-visits-refresh" class="btn btn-ghost btn-sm">${icon('refresh', 14)} Làm mới</button>
      </div>

      <div class="face-visits-kpis">
        <div class="face-visit-kpi">
          <span class="face-visit-kpi-label">Tổng lượt</span>
          <strong class="face-visit-kpi-value tabular" id="face-kpi-entries">0</strong>
        </div>
        <div class="face-visit-kpi">
          <span class="face-visit-kpi-label">Hội viên</span>
          <strong class="face-visit-kpi-value tabular" id="face-kpi-members">0</strong>
        </div>
      </div>

      <div class="d-flex align-items-center justify-content-between gap-2 flex-wrap">
        <span id="face-visits-summary" class="meta-badge meta-badge-success tabular" hidden></span>
        <p id="face-visits-status" class="field-hint mb-0" role="status"></p>
      </div>

      <ul id="face-visits" class="face-visits-list mb-0 text-break tabular"></ul>
    </aside>
  </div>
`;

export function bindFaceCheckin(root, { detectFaces = detectCameraFaces, autoStart = false } = {}) {
  const panel = root.querySelector('#face-checkin');
  if (!panel) return;
  const video = panel.querySelector('#face-camera');
  const cameraFrame = panel.querySelector('#face-camera-frame');
  const placeholder = panel.querySelector('#face-camera-placeholder');
  const placeholderTitle = panel.querySelector('#face-placeholder-title');
  const memberName = panel.querySelector('#face-member-name');
  const toggle = panel.querySelector('#face-camera-toggle');
  const fullscreenBtn = panel.querySelector('#face-fullscreen-btn');
  const livePill = panel.querySelector('#face-live-pill');
  const liveLabel = panel.querySelector('#face-live-label');
  const statusBanner = panel.querySelector('#face-status-banner');
  const status = panel.querySelector('#face-checkin-status');
  const visits = panel.querySelector('#face-visits');
  const visitsSummary = panel.querySelector('#face-visits-summary');
  const visitsStatus = panel.querySelector('#face-visits-status');
  const refreshVisits = panel.querySelector('#face-visits-refresh');
  const kpiEntries = panel.querySelector('#face-kpi-entries');
  const kpiMembers = panel.querySelector('#face-kpi-members');
  let cameraSession;
  let visitsRequest;
  let starting = false;
  let disposed = false;

  async function loadToday() {
    visitsRequest?.abort();
    const request = new AbortController();
    visitsRequest = request;
    refreshVisits.disabled = true;
    visitsStatus.textContent = 'Đang tải lượt đến…';
    try {
      const { data } = await api('/gym-visits/admin/today', 'GET', undefined, { signal: request.signal });
      if (disposed || request.signal.aborted) return;
      if (kpiEntries) kpiEntries.textContent = String(data.entryCount ?? 0);
      if (kpiMembers) kpiMembers.textContent = String(data.memberCount ?? 0);
      visitsSummary.textContent = `${data.entryCount} lượt · ${data.memberCount} hội viên`;
      visitsSummary.hidden = false;
      visitsStatus.textContent = data.visits.length === 0
        ? 'Chưa có lượt đến hôm nay.'
        : data.entryCount > data.visits.length ? `Hiển thị ${data.visits.length} lượt gần nhất.` : '';
      visits.textContent = '';
      for (const visit of data.visits) {
        const row = document.createElement('li');
        row.className = 'face-visit-item';
        const formattedTime = visitTime.format(new Date(visit.checkedInAt));
        row.innerHTML = `<span class="face-visit-time tabular">${esc(formattedTime)}</span> <span class="face-visit-meta"><strong class="face-visit-name">${esc(visit.memberName || 'Hội viên')}</strong> <span class="face-visit-email">${esc(visit.memberEmail || '')}</span></span>`;
        visits.appendChild(row);
      }
    } catch (error) {
      if (!disposed && !request.signal.aborted) visitsStatus.textContent = error.message;
    } finally {
      if (!disposed && visitsRequest === request) refreshVisits.disabled = false;
    }
  }

  function updateLiveIndicator(state) {
    if (!livePill || !liveLabel) return;
    livePill.className = state ? `face-live-pill is-${state}` : 'face-live-pill';
    if (state === 'live') liveLabel.textContent = 'Đang quét liên tục';
    else if (state === 'scanning') liveLabel.textContent = 'Đang nhận diện…';
    else if (state === 'success') liveLabel.textContent = 'Điểm danh thành công';
    else if (state === 'failure') liveLabel.textContent = 'Cần kiểm tra lại';
    else if (state === 'starting') liveLabel.textContent = 'Đang mở camera…';
    else liveLabel.textContent = 'Camera đang tạm dừng';
  }

  function setCameraFeedback(state, message) {
    cameraFrame.className = state ? `face-camera-frame face-camera-${state}` : 'face-camera-frame';
    if (statusBanner) {
      statusBanner.className = state ? `face-status-banner is-${state}` : 'face-status-banner';
    }
    if (message && status.textContent !== message) status.textContent = message;
    if (cameraSession) {
      updateLiveIndicator(state === 'waiting' || state === 'ready' ? 'live' : state);
    } else {
      updateLiveIndicator(null);
    }
  }

  function showMember(name = '') {
    memberName.textContent = name;
    memberName.hidden = !name;
  }

  function stopCamera(message = 'Camera đang tắt.') {
    const session = cameraSession;
    cameraSession = undefined;
    clearTimeout(session?.timer);
    session?.request.abort();
    session?.stream.getTracks().forEach((track) => track.stop());
    video.srcObject = null;
    video.hidden = true;
    cameraFrame.hidden = true;
    if (placeholder) placeholder.hidden = false;
    if (placeholderTitle) placeholderTitle.textContent = message;
    showMember();
    setCameraFeedback(null, message);
    toggle.textContent = 'Mở camera';
    toggle.className = 'btn btn-primary btn-sm';
  }

  function dispose() {
    disposed = true;
    stopCamera();
    visitsRequest?.abort();
    observer.disconnect();
    globalThis.window?.removeEventListener?.('pagehide', dispose);
  }

  const observer = typeof MutationObserver === 'function'
    ? new MutationObserver(() => { if (!panel.isConnected) dispose(); })
    : { observe() {}, disconnect() {} };
  observer.observe(root, { childList: true, subtree: true });
  globalThis.window?.addEventListener('pagehide', dispose, { once: true });

  async function startCamera() {
    if (cameraSession || starting || disposed) return;
    if (!globalThis.navigator?.mediaDevices?.getUserMedia) {
      stopCamera('Trình duyệt không hỗ trợ camera ở địa chỉ này. Hãy dùng HTTPS hoặc localhost.');
      return;
    }
    starting = true;
    toggle.disabled = true;
    updateLiveIndicator('starting');
    status.textContent = 'Đang mở camera…';
    if (placeholderTitle) placeholderTitle.textContent = 'Đang khởi động camera quầy điểm danh…';
    try {
      const camera = await navigator.mediaDevices.getUserMedia({
        video: { facingMode: 'user', width: { ideal: 960 }, height: { ideal: 720 } }, audio: false,
      });
      if (disposed) {
        camera.getTracks().forEach((track) => track.stop());
        return;
      }
      const session = {
        stream: camera, request: new AbortController(), presentFrames: 0, emptyFrames: 0, submitted: false,
      };
      cameraSession = session;
      for (const track of camera.getTracks()) {
        track.addEventListener?.('ended', () => {
          if (cameraSession === session) stopCamera('Camera đã ngắt. Bấm Mở camera để tiếp tục.');
        }, { once: true });
      }
      video.srcObject = camera;
      await video.play?.();
      if (cameraSession !== session) return;
      video.hidden = false;
      if (placeholder) placeholder.hidden = true;
      cameraFrame.hidden = false;
      toggle.textContent = 'Tạm dừng camera';
      toggle.className = 'btn btn-ghost btn-sm';
      setCameraFeedback('waiting', waitingMessage);
      session.timer = setTimeout(() => scanFrame(session), scanInterval);
    } catch (error) {
      stopCamera(
        error.name === 'NotAllowedError'
          ? 'Hãy cho phép trang web dùng camera rồi bấm Mở camera để thử lại.'
          : 'Không mở được camera. Kiểm tra thiết bị rồi bấm Mở camera để thử lại.',
      );
    } finally {
      starting = false;
      toggle.disabled = false;
    }
  }

  toggle.onclick = async () => {
    if (cameraSession) {
      stopCamera('Camera đang tạm dừng. Bấm Mở camera để tiếp tục quét liên tục.');
      return;
    }
    await startCamera();
  };

  if (fullscreenBtn) {
    fullscreenBtn.onclick = async () => {
      const kioskCard = panel.querySelector('.face-kiosk-card');
      if (!kioskCard) return;
      try {
        if (document.fullscreenElement) {
          await document.exitFullscreen?.();
        } else if (typeof kioskCard.requestFullscreen === 'function') {
          await kioskCard.requestFullscreen();
        }
      } catch {
        // Ignore fullscreen API rejection on unsupported browsers
      }
    };
  }

  async function scanFrame(session) {
    if (cameraSession !== session) return;
    if (session.submitted) {
      session.submitted = false;
      session.presentFrames = 0;
      session.emptyFrames = 0;
      showMember();
      setCameraFeedback('waiting', waitingMessage);
    }
    let delay = scanInterval;
    try {
      if (document.hidden || !video.videoWidth || !video.videoHeight) return;
      const frame = session.frame ??= document.createElement('canvas');
      const scale = Math.min(1, 640 / Math.max(video.videoWidth, video.videoHeight));
      frame.width = Math.max(1, Math.round(video.videoWidth * scale));
      frame.height = Math.max(1, Math.round(video.videoHeight * scale));
      frame.getContext('2d').drawImage(video, 0, 0, frame.width, frame.height);
      const faces = await detectFaces(frame);
      if (cameraSession !== session || document.hidden) return;

      session.emptyFrames = faces.length === 0 ? session.emptyFrames + 1 : 0;
      if (session.emptyFrames >= 2) {
        session.submitted = false;
        showMember();
        setCameraFeedback('waiting', waitingMessage);
      }
      if (session.submitted) return;

      const hint = faces.length > 1 ? 'Chỉ một hội viên đứng trong khung hình.'
        : faces.length === 1 ? alignmentHint(faces[0], frame) : waitingMessage;
      if (hint) {
        session.presentFrames = 0;
        setCameraFeedback('waiting', hint);
        return;
      }
      session.presentFrames++;
      if (session.presentFrames < 2) {
        setCameraFeedback('ready', 'Đúng khoảng cách. Giữ mặt trong khung.');
        return;
      }

      session.submitted = true;
      setCameraFeedback('scanning', 'Đang xác thực và đối chiếu khuôn mặt…');
      const { data } = await api('/gym-visits/face-check-in', 'POST', {
        image: frame.toDataURL('image/jpeg', 0.85),
      }, { signal: session.request.signal });
      if (cameraSession !== session) return;
      delay = resultDisplayTime;
      showMember(data.memberName);
      const points = data.loyaltyPointsEarned ? ` · +${data.loyaltyPointsEarned} điểm` : '';
      setCameraFeedback('success', data.duplicated
        ? `${data.memberName} đã điểm danh hôm nay.`
        : `Đã điểm danh cho ${data.memberName}.${points}`);
      if (!data.duplicated) void loadToday();
    } catch (error) {
      if (cameraSession !== session) return;
      if (!(error instanceof ApiError)) {
        stopCamera('Không khởi tạo được bộ phát hiện khuôn mặt. Bấm Mở camera để thử lại.');
        return;
      }
      if (error.status === 429 || error.status === 401 || error.code === 'FACE_UNAVAILABLE') {
        stopCamera(error.message);
        return;
      }
      setCameraFeedback('failure', error.message);
      delay = resultDisplayTime;
      if (retryableFrameErrors.has(error.code) || error.status === 0 || error.status >= 500) {
        session.submitted = false;
        session.presentFrames = 0;
        delay = 3000;
      }
    } finally {
      if (cameraSession === session) session.timer = setTimeout(() => scanFrame(session), delay);
    }
  }

  refreshVisits.onclick = loadToday;
  void loadToday();
  if (autoStart) {
    void startCamera();
  }
}

export async function renderFaceCheckinPage({ root, shell, detectFaces = detectCameraFaces } = {}) {
  shell({
    section: 'face-checkin',
    contentHtml: faceCheckinHtml,
  });
  bindFaceCheckin(root, { detectFaces, autoStart: true });
}
