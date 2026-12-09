import { api, ApiError } from '../services/api.js';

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
  <section id="face-checkin" class="meta-card stack-16" aria-labelledby="face-checkin-title">
    <div>
      <h2 class="card-title-text" id="face-checkin-title">Điểm danh Face ID</h2>
      <p class="card-sub">Mở camera để tự động điểm danh hội viên đã đăng ký khuôn mặt trên app.</p>
    </div>
    <div id="face-camera-frame" class="face-camera-frame" hidden>
      <div class="face-camera-preview">
        <video id="face-camera" aria-label="Camera tại quầy" autoplay muted playsinline hidden></video>
        <div class="face-camera-guide" aria-hidden="true"></div>
        <div class="face-camera-member" id="face-member-name" hidden></div>
      </div>
    </div>
    <div><button type="button" id="face-camera-toggle" class="btn btn-primary">Mở camera</button></div>
    <p id="face-checkin-status" class="field-hint mb-0" role="status" aria-live="polite">Camera đang tắt.</p>
    <section aria-labelledby="face-visits-title">
      <div class="d-flex align-items-center justify-content-between flex-wrap gap-2 mb-2">
        <div>
          <h3 id="face-visits-title" class="field-label mb-1">Lượt đến hôm nay</h3>
          <span id="face-visits-summary" class="meta-badge meta-badge-success tabular" hidden></span>
        </div>
        <button type="button" id="face-visits-refresh" class="btn btn-ghost btn-sm">Làm mới</button>
      </div>
      <p id="face-visits-status" class="field-hint mb-1" role="status"></p>
      <ul id="face-visits" class="mb-0 ps-4 text-break tabular"></ul>
    </section>
  </section>
`;

export function bindFaceCheckin(root, { detectFaces = detectCameraFaces } = {}) {
  const panel = root.querySelector('#face-checkin');
  const video = panel.querySelector('#face-camera');
  const cameraFrame = panel.querySelector('#face-camera-frame');
  const memberName = panel.querySelector('#face-member-name');
  const toggle = panel.querySelector('#face-camera-toggle');
  const status = panel.querySelector('#face-checkin-status');
  const visits = panel.querySelector('#face-visits');
  const visitsSummary = panel.querySelector('#face-visits-summary');
  const visitsStatus = panel.querySelector('#face-visits-status');
  const refreshVisits = panel.querySelector('#face-visits-refresh');
  let cameraSession;
  let visitsRequest;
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
      visitsSummary.textContent = `${data.entryCount} lượt · ${data.memberCount} hội viên`;
      visitsSummary.hidden = false;
      visitsStatus.textContent = data.visits.length === 0
        ? 'Chưa có lượt đến hôm nay.'
        : data.entryCount > data.visits.length ? `Hiển thị ${data.visits.length} lượt gần nhất.` : '';
      visits.textContent = '';
      for (const visit of data.visits) {
        const row = document.createElement('li');
        row.textContent = `${visitTime.format(new Date(visit.checkedInAt))} · ${visit.memberName} · ${visit.memberEmail}`;
        visits.appendChild(row);
      }
    } catch (error) {
      if (!disposed && !request.signal.aborted) visitsStatus.textContent = error.message;
    } finally {
      if (!disposed && visitsRequest === request) refreshVisits.disabled = false;
    }
  }

  function setCameraFeedback(state, message) {
    cameraFrame.className = state ? `face-camera-frame face-camera-${state}` : 'face-camera-frame';
    if (message && status.textContent !== message) status.textContent = message;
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
    showMember();
    setCameraFeedback(null, message);
    toggle.textContent = 'Mở camera';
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

  toggle.onclick = async () => {
    if (cameraSession) {
      stopCamera();
      return;
    }
    if (!globalThis.navigator?.mediaDevices?.getUserMedia) {
      status.textContent = 'Trình duyệt không hỗ trợ camera ở địa chỉ này. Hãy dùng HTTPS hoặc localhost.';
      return;
    }
    toggle.disabled = true;
    status.textContent = 'Đang mở camera…';
    try {
      const camera = await navigator.mediaDevices.getUserMedia({
        video: { width: { ideal: 640 }, height: { ideal: 480 } }, audio: false,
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
          if (cameraSession === session) stopCamera('Camera đã ngắt. Hãy mở lại để tiếp tục.');
        }, { once: true });
      }
      video.srcObject = camera;
      await video.play();
      if (cameraSession !== session) return;
      video.hidden = false;
      if (video.videoWidth && video.videoHeight) {
        cameraFrame.style.maxWidth = `${Math.round(340 * video.videoWidth / video.videoHeight) + 12}px`;
      }
      cameraFrame.hidden = false;
      toggle.textContent = 'Tắt camera';
      setCameraFeedback('waiting', waitingMessage);
      session.timer = setTimeout(() => scanFrame(session), scanInterval);
    } catch (error) {
      stopCamera();
      status.textContent = error.name === 'NotAllowedError'
        ? 'Hãy cho phép trang web dùng camera rồi thử lại.'
        : 'Không mở được camera. Kiểm tra thiết bị rồi thử lại.';
    } finally {
      toggle.disabled = false;
    }
  };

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
        stopCamera('Không khởi tạo được bộ phát hiện khuôn mặt. Hãy mở lại camera.');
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
}
