import { openModal } from '../components/modal.js';
import { toast } from '../components/toast.js';
import { api } from '../services/api.js';

export function openMemberFaceTemplate(member) {
  const request = new AbortController();
  let stream;
  const cleanup = () => {
    request.abort();
    stream?.getTracks().forEach((track) => track.stop());
    window.removeEventListener('pagehide', cleanup);
  };
  window.addEventListener('pagehide', cleanup, { once: true });
  const modal = openModal({
    title: 'Cập nhật mẫu khuôn mặt',
    subtitle: [member.fullName, member.email].filter(Boolean).join(' · '),
    bodyHtml: `<form id="member-face-template-form" class="meta-modal-body stack-12">
      <p class="field-hint mb-0">Xác minh hội viên đang có mặt. Ảnh mới sẽ thay thế mẫu hiện tại của tài khoản này.</p>
      <div class="face-camera-frame" id="member-face-preview" hidden>
        <div class="face-camera-preview">
          <video id="member-face-camera" aria-label="Camera cập nhật mẫu khuôn mặt" autoplay muted playsinline></video>
          <div class="face-camera-guide" aria-hidden="true"></div>
        </div>
      </div>
      <div><button type="button" class="btn btn-ghost" id="member-face-open-camera">Mở camera</button></div>
      <div class="field">
        <label class="field-label" for="member-face-admin-password">Mật khẩu quản trị viên</label>
        <input id="member-face-admin-password" class="form-control" type="password" autocomplete="current-password" required maxlength="72">
      </div>
    </form>`,
    footerHtml: `<button type="button" class="btn btn-ghost" data-close-modal>Đóng</button>
      <button type="submit" form="member-face-template-form" class="btn btn-primary">Quét và thay mẫu</button>`,
    onClose: cleanup,
    onMount: (dialog) => {
      const form = dialog.dialog.querySelector('#member-face-template-form');
      const video = form.querySelector('#member-face-camera');
      const open = form.querySelector('#member-face-open-camera');
      const password = form.querySelector('#member-face-admin-password');
      let saving = false;
      open.onclick = async () => {
        dialog.showError('');
        open.disabled = true;
        try {
          const opened = await navigator.mediaDevices.getUserMedia({
            audio: false, video: { width: { ideal: 640 }, height: { ideal: 480 } },
          });
          if (request.signal.aborted) {
            opened.getTracks().forEach((track) => track.stop());
            return;
          }
          stream = opened;
          video.srcObject = stream;
          await video.play();
          if (request.signal.aborted) return;
          form.querySelector('#member-face-preview').hidden = false;
          open.hidden = true;
        } catch {
          stream?.getTracks().forEach((track) => track.stop());
          stream = undefined;
          video.srcObject = null;
          if (!request.signal.aborted) {
            open.disabled = false;
            dialog.showError('Không mở được camera. Hãy kiểm tra quyền truy cập và dùng HTTPS hoặc localhost.');
          }
        }
      };
      form.onsubmit = async (event) => {
        event.preventDefault();
        if (request.signal.aborted || saving) return;
        dialog.showError('');
        if (!stream || !video.videoWidth || !video.videoHeight) {
          dialog.showError('Mở camera và đưa khuôn mặt hội viên vào giữa khung.');
          return;
        }
        dialog.setBusy(true);
        saving = true;
        open.disabled = true;
        try {
          const frame = document.createElement('canvas');
          const scale = Math.min(1, 640 / Math.max(video.videoWidth, video.videoHeight));
          frame.width = Math.round(video.videoWidth * scale);
          frame.height = Math.round(video.videoHeight * scale);
          frame.getContext('2d').drawImage(video, 0, 0, frame.width, frame.height);
          const image = frame.toDataURL('image/jpeg', 0.85).split(',')[1];
          await api(`/face-id/admin/members/${encodeURIComponent(member.id)}/template`, 'PUT',
            { image, password: password.value }, { signal: request.signal });
          if (request.signal.aborted) return;
          dialog.close();
          toast('Đã cập nhật mẫu khuôn mặt.');
        } catch (error) {
          if (!request.signal.aborted) dialog.showError(error.message);
        } finally {
          saving = false;
          if (!request.signal.aborted) {
            password.value = '';
            dialog.setBusy(false);
          }
        }
      };
    },
  });
  if (!modal) cleanup();
}
