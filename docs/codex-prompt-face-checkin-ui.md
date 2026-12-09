# Kế hoạch & Prompt cho Codex: cải tiến giao diện điểm danh Face ID

## Kế hoạch ngắn (dành cho bạn)

Trước ngày bảo vệ, giao diện điểm danh cần ba cải tiến theo thứ tự ưu tiên:

1. **Khung viền video đổi màu theo kết quả quét** — quan trọng nhất, vì admin đang đứng trước camera nhìn màn hình chứ không đọc chữ; viền xanh/đỏ nhận biết tức thì từ xa.
2. **Panel lịch sử admin** — xem lại các lượt đã ghi trong ngày trực tiếp trên web, không cần mở app hội viên hay query DB. Cần thêm một endpoint GET nhỏ ở backend.
3. **Trạng thái "đang chờ khuôn mặt"** — camera mở nhưng chưa ai trong khung thì báo rõ, tránh admin bấm quét thất bại liên tục.

Điểm ràng buộc với kế hoạch tổng: mọi thay đổi chỉ nằm ở trang Gym + một route GET mới; vẫn KHÔNG đụng module face-id, luồng QR cũ, loyalty. Làm xong mục 1 + 3 không cần deploy lại backend (chỉ web); mục 2 cần cả hai. Thứ tự làm: 1 → 3 → 2 (mục 2 tách commit riêng để nếu endpoint có vấn đề thì phần web vẫn an toàn).

Sau khi Codex làm xong: tôi review lại (cùng checklist như lần trước), bạn test điện thoại + webcam thật, rồi mới merge PR #46 và deploy.

---

## Prompt cho Codex

Sao chép nguyên văn phần dưới đây. Làm việc trên nhánh `fix/mobile/coach-online-followups`, tiếp nối thay đổi face-check-in đã có sẵn (route `POST /gym-visits/face-check-in` và trang `admin-web/src/pages/face-checkin.js` đã nối API thật).

---

### Bối cảnh repo

Meta Gym, nhánh `fix/mobile/coach-online-followups`. Backend Express + PostgreSQL (`backend/`), web admin vanilla JS (`admin-web/`). Trang Gym (`admin-web/src/pages/gym.js`) chứa panel điểm danh từ `admin-web/src/pages/face-checkin.js` (export `faceCheckinHtml` + `bindFaceCheckin(root, { loadEngine })`). CSS variables sẵn có: `--meta-success: #2ECC71`, `--meta-danger: #F15B64`, `--meta-border`, `--meta-radius-md`. Badge classes: `meta-badge meta-badge-success`, `meta-badge-danger`. Không thêm dependency mới.

### Mục tiêu

Ba cải tiến giao diện điểm danh tại quầy cho demo bảo vệ. Giữ nguyên toàn bộ logic nhận diện, ghi lượt, chống trùng đã làm ở phần trước — chỉ bổ sung phản hồi trực quan và panel lịch sử.

### Việc 1 — Khung viền video phản ánh kết quả quét

Trong `face-checkin.js`:

1. Bọc `<video id="face-camera">` trong một `div` wrapper có `border: 2px solid var(--meta-border)`, `border-radius: var(--meta-radius-md)`, `padding: 4px`, chuyển màu viền bằng class:
   - `.face-camera-waiting` → viền `var(--meta-border)` (mặc định khi camera mở, chưa quét).
   - `.face-camera-scanning` → viền màu vàng nhạt hoặc `var(--meta-primary)` nếu có, kèm nhãn "Đang phân tích…" — đang xử lý.
   - `.face-camera-success` → viền `var(--meta-success)` — quét khớp và ghi lượt thành công.
   - `.face-camera-failure` → viền `var(--meta-danger)` — không thấy mặt, hai mặt, không khớp, hoặc API lỗi.
   Định nghĩa 4 class này trong `admin-web/src/style.css` (kiểm tên biến màu thật trong file trước khi dùng; nếu không có `--meta-primary` thì dùng `var(--meta-border)` cho scanning).
2. Áp dụng: mở camera → `waiting`; bắt đầu `capture()` → `scanning`; kết quả từng nhánh (khớp + 201/200 duplicated → `success`; mọi nhánh return sớm với thông báo lỗi, hoặc catch → `failure`). Sau 3 giây từ `success`/`failure` tự quay về `waiting` bằng `setTimeout` (phải clearTimeout khi dispose và khi bắt đầu lần quét mới). Khi camera tắt → bỏ hẳn class, về viền mặc định.
3. Không đổi text trạng thái hiện có — viền bổ sung, không thay thế.

### Việc 2 — Trạng thái "đang chờ khuôn mặt"

Trong `face-checkin.js`:

1. Khi camera đã mở nhưng chưa bấm quét: nếu `engine` đã tải, chạy một vòng detect nhẹ mỗi 1,5 giây (dùng chính `loadEngine()`, `engine.detect(video)` với `maxDetected: 2` cấu hình sẵn — KHÔNG tạo engine thứ hai). Có mặt trong khung → status hiện "Đã thấy khuôn mặt. Bấm Quét khuôn mặt để điểm danh."; không có → "Đưa khuôn mặt vào giữa khung hình để quét." Lưu ý vòng detect này phải: bỏ qua hoàn toàn khi `busy === true` hoặc camera tắt hoặc `disposed`; hủy interval trong `dispose()`; KHÔNG chạy trước lần đầu người dùng bấm "Mở camera" (tránh tải mô hình nặng khi chưa cần — chỉ bắt đầu interval sau khi engine đã được load lần đầu, kiểm tra `enginePromise` đã resolve).
2. Nếu engine chưa tải lần nào thì status giữ nguyên thông báo "Camera đã sẵn sàng…" hiện tại, không tự tải mô hình.

### Việc 3 — Panel lịch sử lượt đã ghi trong ngày (backend + web)

**Backend — `backend/src/modules/memberships/gym-visits.routes.js`:**

Thêm `GET /gym-visits/admin/today`:

- Chỉ Admin (403 `FORBIDDEN` như các route khác). Không cần transaction — chỉ đọc.
- Query: `SELECT id, member_id, visit_day::text AS day, checked_in_at, gym_name, gym_address FROM gym_visits WHERE visit_day = (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date ORDER BY checked_in_at DESC, id DESC`.
- JOIN thêm `full_name`, `email` của hội viên từ `users` (không kèm dữ liệu nhạy cảm khác), và đếm tổng số hội viên duy nhất trong ngày.
- Trả: `{ data: { day: <visit_day>, entryCount: <số lượt>, memberCount: <số hội viên duy nhất>, visits: [{ id, checkedInAt, memberName, memberEmail }] } }`. Không trả `memberId` trong từng visit (không cần cho UI, giảm lộ dữ liệu).
- Limit 200 dòng mới nhất trong ngày (demo không quá, nhưng chặn tràn).

**Web — `face-checkin.js`:**

1. Thay khối `<section aria-labelledby="face-visits-title">` hiện tại bằng panel lịch sử: tiêu đề "Lượt đến hôm nay", dòng tóm tắt "X lượt · Y hội viên" (badge `meta-badge-success`), nút "Làm mới" (`btn btn-ghost btn-sm`), và danh sách `<ul>` mỗi dòng `<li>`: giờ (`Intl.DateTimeFormat` `Asia/Ho_Chi_Minh` như hiện tại) · tên hội viên · email.
2. Khi `bindFaceCheckin` chạy: fetch ngay `GET /gym-visits/admin/today` để đổ dữ liệu (nếu lỗi — ví dụ 401 hết phiên — hiện thông báo lỗi tại chỗ, không crash). Sau mỗi lần `POST face-check-in` thành công (kể cả `duplicated`), gọi lại endpoint này thay cho việc tự thêm dòng vào danh sách phía client — **nguồn chân lý là server**, xóa bỏ Map `visitRows` và logic prepend dòng thủ công hiện có. Nút "Làm mới" gọi lại fetch.
3. Xóa Map `visitRows` và các nhánh dùng nó (logic duplicated-tiêu-đề-dòng không còn cần thiết — server trả danh sách chuẩn, mỗi lượt một dòng riêng; quét trùng chỉ làm status hiện "đã điểm danh hôm nay").
4. Giữ nguyên `recentVisits` 30 giây phía client (chống bấm lỡ), không đụng phần đăng ký mẫu, tìm kiếm hội viên.

### Việc 4 — Test

**Backend** (`backend/test/face-checkin-web.test.js` hoặc file mới): test `GET /gym-visits/admin/today` — Admin thấy đúng shape (day, entryCount, memberCount, visits có memberName/memberEmail, không có memberId); MEMBER bị 403; ngày không có lượt → entryCount 0, visits rỗng. Dùng mock database như file test hiện có, chạy `node --test`.

**Web** (`admin-web/test/face-checkin-web.test.js`): mở trang với mock fetch trả dữ liệu today → panel hiện đúng "1 lượt · 1 hội viên" và dòng hội viên; quét khớp với mock POST 201 → mock GET lần hai trả 2 lượt → panel cập nhật; GET lỗi 500 → hiện thông báo, không crash. Giữ các test cũ vẫn pass (nếu test cũ assert dòng tự prepend thì cập nhật theo hành vi mới — nguồn dữ liệu là GET, đó là thay đổi chủ đích).

### Ràng buộc chung

- Không đụng: `POST /gym-visits/check-in` (QR), `GET /gym-visits/me`, module `face-id/`, `services/loyalty.js`, logic so khớp 1:N, chống trùng theo ngày, đăng ký mẫu.
- Không migration, không dependency mới, không đổi nhãn/tiện ích khác của trang Gym.
- Thông báo tiếng Việt, dùng class CSS sẵn có (`btn`, `meta-badge`, `field-hint`…), aria-live="polite" cho vùng status như hiện tại.
- `cd backend && npm test` và `cd admin-web && npm test` phải xanh (bao gồm 145+9 test hiện có).

### Định nghĩa hoàn thành

1. Mở camera → viền xám; bấm quét → viền vàng trong lúc xử lý; khớp → viền xanh 3 giây; không khớp/lỗi → viền đỏ 3 giây rồi về xám.
2. Camera mở + chưa tải mô hình → status hướng dẫn bấm quét; đã tải mô hình → status tự cập nhật "Đã thấy khuôn mặt…" khi người đứng vào khung.
3. Panel lịch sử hiện đúng các lượt từ server sau mỗi lần quét, số liệu "X lượt · Y hội viên" đúng, nút Làm mới hoạt động, lỗi API hiển thị at chỗ.
4. Toàn bộ test cũ + mới xanh, build web thành công.

---

## Checklist review của tôi cho đợt này

1. **Viền**: 4 trạng thái đúng nhánh (kể cả duplicated → xanh hay vàng? — tôi sẽ xác nhận theo code), clearTimeout trong dispose, không rò interval.
2. **Vòng detect nền**: không tạo engine thứ hai, không chạy khi busy/disposed, hủy đúng trong dispose — điểm rò rỉ bộ nhớ/năng lực CPU hay gặp nhất.
3. **Endpoint GET today**: không trả memberId, có limit, không lộ email người khác ngoài hội viên trong ngày; query có index phù hợp (`ix_gym_visits_member_day` là index theo member — cần xem có dùng được cho filter theo ngày không, nếu không thì chấp nhận seq scan vì bảng nhỏ trong demo, ghi chú lại).
4. **Web đổi nguồn dữ liệu**: loại bỏ sạch `visitRows` không để code chết; test cũ cập nhật đúng chủ ý.
5. **Không đụng vùng cấm** — QR, loyalty, face-id, schema.
