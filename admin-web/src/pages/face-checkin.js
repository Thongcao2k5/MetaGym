const modelBasePath = 'https://cdn.jsdelivr.net/npm/@vladmandic/human@3.3.6/models/';
const matchThreshold = 0.60;
let enginePromise;

function getEngine() {
  enginePromise ??= import('@vladmandic/human').then(async ({ Human }) => {
    const engine = new Human({
      modelBasePath,
      cacheSensitivity: 0,
      face: {
        detector: { maxDetected: 2, minConfidence: 0.6 },
        iris: { enabled: false },
        emotion: { enabled: false },
        description: { enabled: true },
      },
      body: { enabled: false },
      hand: { enabled: false },
      object: { enabled: false },
      gesture: { enabled: false },
    });
    await engine.load();
    return engine;
  }).catch(() => {
    enginePromise = undefined;
    throw new Error('Không tải được bộ nhận diện. Kiểm tra mạng và thử lại.');
  });
  return enginePromise;
}

export const faceCheckinHtml = `
  <section id="face-checkin" class="meta-card stack-16" aria-labelledby="face-checkin-title">
    <div>
      <h2 class="card-title-text" id="face-checkin-title">Điểm danh Face ID</h2>
      <p class="card-sub">Mở camera rồi bấm Quét khuôn mặt khi hội viên đứng trước máy.</p>
    </div>
    <video id="face-camera" aria-label="Camera tại quầy" autoplay muted playsinline hidden
      style="width:100%;max-height:280px;object-fit:contain;border-radius:var(--meta-radius-md);background:#0f1115"></video>
    <div class="d-flex flex-wrap gap-2">
      <button type="button" id="face-camera-toggle" class="btn btn-primary">Mở camera</button>
      <button type="button" id="face-scan" class="btn btn-secondary" disabled>Quét khuôn mặt</button>
    </div>
    <p id="face-checkin-status" class="field-hint mb-0" role="status" aria-live="polite">Camera đang tắt.</p>
    <details>
      <summary>Đăng ký khuôn mặt mẫu</summary>
      <p class="field-hint mt-2">Dùng người đã đồng ý tham gia demo. Mẫu khuôn mặt và lịch sử bên dưới sẽ được xoá khi rời trang.</p>
      <div class="field mb-2">
        <label class="field-label" for="face-member-name">Tên hội viên mẫu</label>
        <input id="face-member-name" class="form-control" maxlength="80" autocomplete="off" />
      </div>
      <button type="button" id="face-register" class="btn btn-secondary" disabled>Lưu khuôn mặt mẫu</button>
      <button type="button" id="face-reset" class="btn btn-ghost" disabled>Xoá dữ liệu demo</button>
    </details>
    <section aria-labelledby="face-visits-title">
      <h3 id="face-visits-title" class="field-label">Lượt đến trong phiên demo</h3>
      <ul id="face-visits" class="mb-0 ps-4"><li>Chưa có lượt đến.</li></ul>
    </section>
  </section>
`;

export function bindFaceCheckin(root) {
  const panel = root.querySelector('#face-checkin');
  const video = panel.querySelector('#face-camera');
  const toggle = panel.querySelector('#face-camera-toggle');
  const scan = panel.querySelector('#face-scan');
  const register = panel.querySelector('#face-register');
  const reset = panel.querySelector('#face-reset');
  const nameInput = panel.querySelector('#face-member-name');
  const status = panel.querySelector('#face-checkin-status');
  const visits = panel.querySelector('#face-visits');
  const samples = new Map();
  const recentVisits = new Map();
  let stream;
  let busy = false;
  let disposed = false;

  function syncButtons() {
    scan.disabled = busy || !stream;
    register.disabled = scan.disabled;
    reset.disabled = busy || !samples.size;
  }

  function stopCamera() {
    stream?.getTracks().forEach((track) => track.stop());
    stream = undefined;
    video.srcObject = null;
    video.hidden = true;
    toggle.textContent = 'Mở camera';
    syncButtons();
  }

  function dispose() {
    disposed = true;
    stopCamera();
    samples.clear();
    recentVisits.clear();
    observer.disconnect();
    globalThis.window?.removeEventListener('pagehide', dispose);
  }

  const observer = typeof MutationObserver === 'function'
    ? new MutationObserver(() => { if (!panel.isConnected) dispose(); })
    : { observe() {}, disconnect() {} };
  observer.observe(root, { childList: true, subtree: true });
  globalThis.window?.addEventListener('pagehide', dispose, { once: true });

  toggle.onclick = async () => {
    if (stream) {
      stopCamera();
      status.textContent = 'Camera đang tắt.';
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
      stream = camera;
      video.srcObject = stream;
      await video.play();
      if (disposed) return;
      video.hidden = false;
      toggle.textContent = 'Tắt camera';
      status.textContent = 'Camera đã sẵn sàng. Đưa một khuôn mặt vào giữa khung hình.';
    } catch (error) {
      stopCamera();
      status.textContent = error.name === 'NotAllowedError'
        ? 'Hãy cho phép trang web dùng camera rồi thử lại.'
        : 'Không mở được camera. Kiểm tra thiết bị rồi thử lại.';
    } finally {
      toggle.disabled = false;
      syncButtons();
    }
  };

  async function capture(enrollName = '') {
    if (busy || !stream) return;
    if (!enrollName && !samples.size) {
      status.textContent = 'Hãy đăng ký một khuôn mặt mẫu trước khi quét.';
      return;
    }
    busy = true;
    toggle.disabled = true;
    syncButtons();
    status.textContent = 'Đang phân tích khuôn mặt…';
    try {
      const engine = await getEngine();
      if (disposed) return;
      const { face } = await engine.detect(video);
      if (disposed) return;
      const descriptor = face[0]?.embedding;
      if (face.length !== 1 || !descriptor?.length) {
        status.textContent = face.length > 1
          ? 'Chỉ một người được đứng trong khung hình.'
          : 'Chưa thấy rõ khuôn mặt. Nhìn thẳng vào camera và thử lại.';
        return;
      }

      if (enrollName) {
        samples.set(enrollName, Array.from(descriptor));
        nameInput.value = '';
        status.textContent = `Đã lưu khuôn mặt mẫu của ${enrollName}.`;
        return;
      }
      const matches = [...samples].map(([name, sample]) => ({
        name, similarity: engine.match.similarity(descriptor, sample),
      })).sort((a, b) => b.similarity - a.similarity);
      const [best, second] = matches;
      if (!(best.similarity >= matchThreshold) || (second && best.similarity - second.similarity < 0.05)) {
        status.textContent = 'Chưa nhận diện được hội viên mẫu. Hãy thử lại.';
        return;
      }
      const now = Date.now();
      if (now - (recentVisits.get(best.name) ?? 0) < 30_000) {
        status.textContent = `${best.name} vừa được điểm danh.`;
        return;
      }
      if (!recentVisits.size) visits.replaceChildren();
      recentVisits.set(best.name, now);
      const row = document.createElement('li');
      const time = new Intl.DateTimeFormat('vi-VN', {
        timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit', second: '2-digit',
      }).format(now);
      row.textContent = `${time} · ${best.name}`;
      visits.prepend(row);
      status.textContent = `Đã điểm danh demo cho ${best.name}.`;
    } catch (error) {
      if (!disposed) status.textContent = error.message.startsWith('Không tải')
        ? error.message
        : 'Không xử lý được ảnh camera. Hãy thử lại.';
    } finally {
      busy = false;
      toggle.disabled = false;
      syncButtons();
    }
  }

  scan.onclick = () => capture();
  register.onclick = () => {
    const name = nameInput.value.trim();
    if (!name) {
      status.textContent = 'Nhập tên hội viên mẫu trước khi lưu.';
      nameInput.focus();
      return;
    }
    return capture(name);
  };
  reset.onclick = () => {
    samples.clear();
    recentVisits.clear();
    const empty = document.createElement('li');
    empty.textContent = 'Chưa có lượt đến.';
    visits.replaceChildren(empty);
    status.textContent = 'Đã xoá khuôn mặt mẫu và lịch sử demo.';
    syncButtons();
  };
}
