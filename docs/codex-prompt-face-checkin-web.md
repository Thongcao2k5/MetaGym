# Prompt cho Codex: nối webcam Admin với ghi lượt vào gym_visits

Sao chép nguyên văn phần dưới đây cho Codex. Làm việc trên nhánh `fix/mobile/coach-online-followups`.

---

## Bối cảnh repo

Meta Gym, nhánh `fix/mobile/coach-online-followups`. Backend Express + PostgreSQL (thư mục `backend/`), web admin vanilla JS (thư mục `admin-web/`). Không dùng framework mới, không thêm dependency mới vào backend hay admin-web (dependency `@vladmandic/human` trong admin-web đã có sẵn).

## Mục tiêu

Hiện trang Gym của web admin (`admin-web/src/pages/face-checkin.js`) quét khuôn mặt hội viên bằng webcam và chỉ hiển thị lượt đến trong bộ nhớ của phiên trang (mất khi rời trang). Cần: khi quét khớp một hội viên thật, web gọi API backend để backend kiểm tra gói tập, ghi một lượt vào bảng `gym_visits` (kèm cộng điểm loyalty như luồng QR cũ), từ đó **Lịch sử đến gym** trên app Android (đã gọi sẵn `GET /api/v1/gym-visits/me`) hiển thị lượt vừa ghi. Cách chọn hội viên: 1:N trên nhóm mẫu đã đăng ký trong phiên — giữ nguyên logic so khớp hiện có của trang (ngưỡng 0.60, từ chối khi hai kết quả chênh nhau dưới 0.05, tối đa 2 mặt trong khung); quét chỉ được gửi ảnh lên backend sau khi web đã xác định được hội viên mẫu khớp duy nhất.

Phạm vi demo: KHÔNG đụng module `backend/src/modules/face-id/` (mẫu khuôn mặt của app Android vẫn lưu trong module đó nhưng bản demo này KHÔNG dùng mẫu từ đó; mẫu quét của web vẫn đăng ký trong phiên trang như hiện tại). Không thay đổi luồng QR cũ trong `gym-visits.routes.js` (`POST /gym-visits/check-in` giữ nguyên hành vi).

## Việc 1 — Backend: endpoint điểm danh bằng khuôn mặt cho Admin

Thêm route mới vào `backend/src/modules/memberships/gym-visits.routes.js` (file này đã mount tại `/api/v1` qua `app.js` dòng 208, đã có middleware xác thực `createAuthentication` áp cho cả router):

`POST /gym-visits/face-check-in`

Yêu cầu đầu vào (validate bằng zod, dùng `z.strictObject` như các route cùng file):

- `memberId` — uuid, bắt buộc.
- `image` — ảnh JPEG/PNG camera quét, dạng base64 hoặc data URL, giới hạn dung lượng giải mã tối đa ~1.5 MB (tham chiếu cách module face-id giới hạn JSON 1500kb trong `app.js`); chỉ dùng để lưu vết đối soát ở mức log, KHÔNG lưu ảnh vào database.

Hành vi, chạy trong một transaction (mẫu `BEGIN`/`COMMIT`/`ROLLBACK` + `database.connect()` như route `POST /gym-visits/check-in` cùng file):

1. Chỉ Admin: `request.authUser.role !== 'ADMIN'` → 403 `FORBIDDEN`.
2. Xác thực lại phiên admin trong transaction như route rotate đã làm (`SELECT ... FOR SHARE` trên `users` với `session_version`), sai → 401 `UNAUTHORIZED`.
3. Load hội viên: phải tồn tại, `role = 'MEMBER'`, `status = 'ACTIVE'` → không thỏa thì 404 `MEMBER_NOT_FOUND`.
4. Kiểm gói: phải có dòng `member_memberships` với `status = 'ACTIVE'` và ngày hôm nay (theo múi giờ `Asia/Ho_Chi_Minh`) nằm trong `start_date`–`end_date`, copy điều kiện SQL từ route check-in QR. Không có → 403 `GYM_PACKAGE_REQUIRED` với thông báo "Cần gói tập còn hiệu lực để điểm danh".
5. Chặn ghi trùng: nếu hội viên đã có lượt trong `gym_visits` với `visit_day` = hôm nay (múi giờ `Asia/Ho_Chi_Minh`) → KHÔNG ghi thêm, trả 200 với payload `{ data: { duplicated: true, visit: <lượt hôm nay đã có, cùng shape bên dưới> } }`. Điều này khác QR (QR cho ghi nhiều lượt/ngày) — ghi chú một dòng comment giải thích vì sao face khác QR: quét mặt dễ bị lặp vô ý khi đứng trước camera.
6. Ghi lượt: `INSERT INTO gym_visits (id, member_id, visit_day, gym_name, gym_address) SELECT $1, $2, (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date, name, address FROM gym_profile WHERE id = 1 RETURNING ...` — nếu không có dòng vì chưa cấu hình phòng gym → ROLLBACK, 503 `GYM_NOT_CONFIGURED`.
7. Cộng điểm: gọi `awardGymCheckinPoints(client, { memberId, visitId })` từ `../../services/loyalty.js` — hàm này đã tự chặn cộng trùng trong ngày, dùng nguyên văn, không sửa file loyalty. Ghi `admin_audit_logs` một dòng action `FACE_CHECKIN_RECORDED` (mẫu INSERT như route rotate).
8. Trả 201: `{ data: { id, day, checkedInAt, gymName, gymAddress, duplicated: false, ...(loyalty?.pointsEarned ? { loyaltyPointsEarned } : {}) } }` — shape khớp `GET /gym-visits/me` đang trả (camelCase: `day`, `checkedInAt`, `gymName`, `gymAddress`).

Lưu ý kỹ thuật: request body có ảnh base64 nên route này cần `express.json({ limit: '2mb' })` riêng cho đúng đường dẫn — xem cách `app.js` dòng 141 mount riêng limit cho face-id, làm tương tự mà không ảnh hưởng các route khác. Nếu dòng 141 chỉ áp khi face-id bật thì tách limit riêng cho route mới này độc lập với cờ `ENABLE_FACE_ID` (route này không thuộc module face-id). Không ném lỗi khi `ENABLE_FACE_ID=false` — route này phải chạy được ở mọi môi trường có backend.

## Việc 2 — Web admin: đổi đăng ký mẫu từ tên tự do sang hội viên thật

Sửa `admin-web/src/pages/face-checkin.js`:

1. Thay input tên tự do (`#face-member-name`) bằng bộ chọn hội viên: một ô tìm kiếm + danh sách gợi ý, gọi `GET /api/v1/admin/users?role=MEMBER&status=ACTIVE&search=<từ>&pageSize=10` qua helper `api()` có sẵn trong `admin-web/src/services/api.js` (file này đã export `api(path, method, body)` và `buildQuery`). Khi chưa gõ gì, gọi không có `search` để lấy 10 hội viên đầu. Chọn một dòng → ô hiển thị tên + email hội viên đã chọn, lưu `memberId`.
2. Nút "Lưu khuôn mặt mẫu" lưu descriptor vào `samples` với khoá là `memberId` (giữ `Map` như hiện tại), kèm tên để hiển thị. Một hội viên một mẫu; đăng ký lại cùng hội viên thì ghi đè mẫu cũ.
3. Khi quét khớp (logic ngưỡng/margin/maxDetected giữ nguyên), trước khi ghi vào danh sách phiên: gọi `POST /api/v1/gym-visits/face-check-in` với `{ memberId: <id khớp>, image: <frame base64> }`. Nếu API trả 201 hoặc 200 duplicated → mới thêm dòng vào `#face-visits` (giữ hiển thị giờ `Asia/Ho_Chi_Minh` như hiện tại), thêm chữ "(đã điểm danh hôm nay)" khi `duplicated: true`, và hiển thị `loyaltyPointsEarned` nếu có ("+10 điểm"). Nếu API lỗi → KHÔNG thêm dòng, hiện thông báo lỗi từ `error.error.message` của response (helper `api()` đã ném `ApiError` có message tiếng Việt).
4. Vẫn giữ hành vi chặn quét lặp 30 giây phía web (đỡ gọi API), nhưng nguồn chân lý chống trùng là backend theo việc 1 mục 5.
5. Danh sách "Lượt đến trong phiên demo" đổi nhãn thành "Lượt đến đã ghi vào hệ thống" — vì giờ mỗi dòng tương ứng một dòng DB thật.

Chú ý kiến trúc trang: file xuất `faceCheckinHtml` + `bindFaceCheckin(root)`; MutationObserver + `pagehide` đã dọn dẹp khi rời trang — giữ nguyên cơ chế đó. Không giữ token tự chế; dùng `api()` để có Authorization tự động.

## Việc 3 — Test

Backend (`backend/test/`), thêm `test/face-checkin-web.test.js`, chạy bằng `node --test`, theo phong cách mock của `test/face-id.test.js` (database giả, không cần PostgreSQL thật):

- Admin quét, hội viên đủ điều kiện → 201, có dòng gym_visits được ghi (verify qua mock), có cộng điểm, có audit log.
- Không phải Admin → 403. Phiên hết hạn (session_version lệch) → 401.
- Không có gói ACTIVE → 403 `GYM_PACKAGE_REQUIRED`, không ghi lượt, không cộng điểm.
- Đã có lượt hôm nay → 200 `duplicated: true`, không INSERT thêm, không cộng điểm lần hai.
- Chưa cấu hình gym_profile → 503 `GYM_NOT_CONFIGURED`.

Web (`admin-web/test/`), thêm case vào `test/web-admin-t16-t17-ui.test.js` hoặc file mới theo pattern `createDomEnvironment` sẵn có: mock fetch trả danh sách hội viên, đăng ký mẫu, mock fetch cho face-check-in trả 201 → kiểm tra có dòng lượt mới hiển thị; mock trả 403 `GYM_PACKAGE_REQUIRED` → kiểm thông báo lỗi hiện đúng và không có dòng mới.

## Việc 4 — Tài liệu

Cập nhật `docs/face-id-check-in-plan.md`: chuyển mục 3 (Nối webcam Admin với lượt vào và lịch sử trên app) từ khoảng trống sang đã làm ở mức code, ghi rõ phạm vi: mẫu web vẫn trong phiên trang (chưa nối với `face_id_profiles` của app), trùng lặp chặn theo ngày, ảnh quét không lưu DB. Không sửa các mục khác.

## Ràng buộc chung

- Không sửa `POST /gym-visits/check-in`, `GET /gym-visits/me`, module `face-id/`, `services/loyalty.js`.
- Không thêm cột mới, không migration mới — bảng `gym_visits` hiện có đủ dùng.
- Thông báo UI tiếng Việt, style class dùng sẵn (`btn`, `field-hint`, `form-control`...).
- Chạy được: `cd backend && npm ci && npm test` và `cd admin-web && npm ci && npm test` phải xanh.

## Định nghĩa hoàn thành

1. Quét mặt khớp hội viên có gói → có dòng trong `gym_visits`, app mở **Lịch sử đến gym** thấy lượt mới đúng ngày giờ.
2. Quét lại cùng ngày → không tạo lượt thứ hai, web hiển thị trạng thái đã điểm danh.
3. Hội viên hết gói / chưa có trong danh sách mẫu / hai người cùng trong khung → mỗi ca một thông báo riêng, không ghi DB.
4. Tất cả test cũ và mới đều pass.

---

## Checklist review của tôi (sau khi Codex làm xong)

Khi bạn quay lại với code Codex đã viết, tôi sẽ review theo đúng các điểm này:

1. **Transaction & race**: route mới dùng `BEGIN/COMMIT/ROLLBACK` đúng chỗ, chặn trùng theo ngày chạy trong cùng transaction (không có khoảng hở check-then-insert), khoá `FOR SHARE` phiên admin.
2. **Không vi phạm ràng buộc**: không đụng QR cũ, `loyalty.js`, module `face-id`; không migration; không lưu ảnh.
3. **Limit JSON**: chỉ nới limit cho route mới, không nới toàn cục.
4. **Web**: dùng `api()` (có Authorization + xử lý 401), không tự chế fetch; không đăng ký hai mẫu cho cùng một hội viên; lỗi API không thêm dòng lượt.
5. **Test**: đủ 5 ca backend + 2 ca web; chạy lại toàn bộ test cũ không sập.
6. **Docs**: mục 3 cập nhật đúng phạm vi, không "tự khen" quá mức thực tế.

Một lưu ý khi bạn tạo PR #46: PR này trên `main` sẽ kéo cả thay đổi mới này vào production Cloudflare/Render ngay khi merge — kiểm tra lại `ENABLE_FACE_ID=false` vẫn giữ trên Render (route mới không phụ thuộc cờ này nên an toàn), và chạy lại smoke test sau merge theo docs deployment mục 8.
