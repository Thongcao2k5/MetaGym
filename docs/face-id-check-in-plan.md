# Kế hoạch hoàn thiện điểm danh khuôn mặt Meta Gym

Ngày cập nhật 07/12/2026 · Nhánh `fix/mobile/coach-online-followups` · Mốc rà soát `3261836`

Tài liệu này ghi nhận phạm vi, kết quả kiểm thử và thứ tự thực hiện. Chưa có quyết định triển khai production trong lượt lập kế hoạch này.

## Mục tiêu demo đã chốt

1. Hội viên mua gói Gym trên app Android. Sau khi thanh toán được xác nhận, app mời đăng ký khuôn mặt nếu tài khoản chưa có mẫu. Hội viên có mẫu chỉ mua hoặc gia hạn như bình thường. Hội viên cũ chưa có mẫu được đăng ký một lần trong app mà không cần mua lại gói.
2. Tại quầy demo, Admin mở **Gym → Mở camera** trên laptop và dùng chính webcam của laptop để quét. Người quét đứng trước máy, trang báo rõ được vào, gói hết hạn, hoặc chưa nhận diện được. Phạm vi không bao gồm máy quét riêng, cổng vật lý hay truyền video qua LiveKit.
3. Sau lượt vào hợp lệ, hội viên mở **Lịch sử đến gym** để xem ngày và giờ vừa ghi nhận. Khuôn mặt là phương thức điểm danh của luồng mới. Các lượt cũ vẫn được giữ trong lịch sử.
4. Chạy đủ luồng trên local trước, sau đó mới đưa bản demo online. Các thay đổi tiếp theo đi trên nhánh của người dùng, không merge vào `develop`.

Cụm từ **Face ID** trong đồ án chỉ tính năng nhận diện khuôn mặt bằng camera thường. App có thể ước lượng lưới 3D từ ảnh để căn góc mặt. Webcam và điện thoại hiện chưa đo độ sâu trực tiếp, và chưa có kiểm tra người thật đáng tin cậy. Phần đăng nhập và xác nhận tạo giao dịch bằng khuôn mặt của commit mới là luồng riêng với điểm danh.

## Tình trạng hiện tại

| Thành phần | Đã có và đã kiểm | Khoảng trống |
|---|---|---|
| **Android** | Có APK demo sau thanh toán và lối vào từ **Gói tập**. APK cũ đã được cài và mở trên PHY110, tài khoản demo mới đã xác nhận hiển thị **Chưa có gói**. Bản mới có quản lý mẫu, đăng nhập và xác nhận tạo giao dịch. 15 test Flutter liên quan đã đạt. | Chưa kiểm lại phiên bản mới nhất trên PHY110 từ mua gói đến quét camera thật. App chưa chuyển mẫu sang luồng điểm danh web. |
| **Web admin** | Trang Gym đã thay thẻ in và đổi QR bằng camera. Trên localhost, đã thử với mô hình thật, webcam giả lập và dữ liệu hồ sơ phòng gym giả lập. Các bước mở camera, đăng ký mẫu, nhận diện, ghi một lượt, chặn quét lặp 30 giây và tắt camera đều đạt. Bốn test web liên quan đã đạt. | Chưa thử cùng người thật bằng webcam laptop. Trang hiện lưu mẫu và lượt vào trong bộ nhớ của phiên web. |
| **Backend và lịch sử** | App đọc lịch sử qua `GET /api/v1/gym-visits/me`. Backend đã có bảng `gym_visits`, kiểm tra gói và cộng điểm trong luồng QR cũ. Commit mới thêm hồ sơ khuôn mặt mã hóa và worker nhận diện CPU cho luồng Android. Bốn test backend Face ID cục bộ đã đạt. | Chưa có API điểm danh bằng khuôn mặt cho Admin. Scan trên web chưa ghi vào `gym_visits`. Chưa kiểm thử xuyên suốt với PostgreSQL thử nghiệm và hai thiết bị. |
| **Bản online** | Cloudflare đã build bản xem thử của [PR #46](https://github.com/Thongcao2k5/MetaGym/pull/46). PR đang chờ duyệt vào `main`. | Preview thiếu cấu hình API/CORS để đăng nhập và URL admin chính chưa có webcam demo. Backend camera mới có khóa chặn bật trong production do thiếu liveness. |

## Việc cần làm theo thứ tự

### 1. Xác nhận hai bản demo local với camera thật

- [ ] Trên PHY110, dùng hội viên demo chưa có gói. Mua gói mô phỏng, kiểm tra nút đăng ký chỉ hiện sau xác nhận thành công, mở camera trước và thử đăng ký/đối chiếu.
- [ ] Trên laptop, mở trang Gym bằng localhost, cấp quyền webcam, đăng ký mẫu và thử quét một lần khớp, một lần không khớp, và một lần quét lặp. Kiểm tra cả tình huống từ chối quyền camera.
- [ ] Ghi kết quả và thời gian từ lúc bấm quét đến lúc hiện kết quả, tách lần đầu tải mô hình với lần đã tải. Dùng số đo để quyết định có cần tối ưu.

**Qua bước này khi** cả hai thiết bị chạy demo độc lập ổn định. Kết quả này chưa được tính là kiểm thử luồng dùng chung mẫu.

### 2. Hoàn thiện đăng ký mẫu trên app với PostgreSQL thử nghiệm

- [ ] Dùng lại hồ sơ khuôn mặt mã hóa của module hiện có. Đọc trạng thái mẫu từ backend sau thanh toán và trong mục bảo mật. Chỉ gợi ý đăng ký khi chưa có mẫu. Cho phép đăng ký lại hoặc xoá có xác thực.
- [ ] Chốt phiên bản mô hình, cách xác minh và ngưỡng qua thử nghiệm. Khớp tài liệu với mã trước khi báo cáo kết quả. Rà chính sách quyền riêng tư theo luồng thực tế, dùng tài khoản thử và có sự đồng ý của người tham gia.
- [ ] Áp dụng migration chưa chạy trên database thử nghiệm riêng. Kiểm tra đóng mở app, gia hạn và đăng ký của hội viên cũ.

**Qua bước này khi** mẫu còn sau khi mở lại app, người đã có mẫu không bị yêu cầu đăng ký lại sau mỗi lần mua và người chưa có mẫu đăng ký được trong phạm vi đã chốt.

### 3. Nối webcam Admin với lượt vào và lịch sử trên app

- [x] Web Admin tìm và chọn hội viên đang hoạt động trước khi đăng ký mẫu. Trình duyệt đối chiếu 1:N trong các mẫu đã đăng ký trong phiên. Web chỉ gửi ảnh và ID hội viên sau khi có một kết quả khớp rõ ràng. Mẫu của web chưa dùng chung với bảng `face_id_profiles` của app.
- [x] API dành cho Admin kiểm tra phiên, hội viên và gói Gym, rồi ghi vào `gym_visits` cùng điểm thưởng và audit. Mỗi hội viên chỉ có thêm một lượt từ web trong ngày theo giờ Việt Nam. Ảnh quét chỉ được kiểm tra định dạng và dung lượng, không lưu vào database hay nhật ký. Backend dựa vào kết quả đối chiếu của trình duyệt trong phiên Admin.
- [x] Web hiển thị lượt sau khi backend xác nhận. Kiểm thử trên PostgreSQL 17 cục bộ đã mua gói mô phỏng, gọi đồng thời năm yêu cầu, xác nhận chỉ có một lượt, một lần cộng điểm, một dòng audit và API lịch sử trả đúng lượt. Chromium với webcam giả lập và mô hình thật cũng đã quét qua API local, nhận 201 lần đầu và 200 khi quét lại. Luồng QR cũ giữ nguyên.
- [ ] Thử bằng webcam thật trên laptop và mở **Lịch sử đến gym** trên app Android trỏ về cùng API để nghiệm thu trên thiết bị.

### 4. Đưa bản demo đã chọn lên online

- [ ] Nếu chỉ cần **demo webcam độc lập**, dùng [PR #46](https://github.com/Thongcao2k5/MetaGym/pull/46) để đưa phần web lên Cloudflare sau khi được duyệt. Giữ cờ Face ID ở API production tắt. Trên URL chính, kiểm lại đăng nhập Admin, quyền camera, tải mô hình và kết quả quét.
- [ ] Nếu cần **demo xuyên suốt**, deploy sau khi đạt bước 3. Dùng backend và PostgreSQL thử nghiệm riêng, giới hạn truy cập, dùng khóa mã hóa và tài khoản demo riêng. Giữ khóa production của module camera. Đo RAM và độ trễ trên máy demo trước khi chọn hạ tầng. Số đo cục bộ với ảnh trống từng lên khoảng 242 MiB và không đại diện cho lượt quét thật trên Render Free.
- [ ] Chỉ cấu hình API và CORS cho những origin demo cần dùng. Sau deploy, chạy lại kịch bản hai thiết bị, chuẩn bị cách quay về bản trước, và xác nhận với người dùng trước khi phát hành.

## Thứ tự ưu tiên

**Kiểm camera thật local → hoàn thiện mẫu chung → ghi lịch sử → triển khai demo online.** Nếu lịch bảo vệ đồ án chỉ đủ cho web, có thể trình diễn bản webcam độc lập sau bước 1 và triển khai theo nhánh web ở bước 4. Khi đó cần giới thiệu đúng phạm vi là nhận diện và ghi lượt trong phiên web.

Tham chiếu trong repo: [mô tả module Face ID hiện tại](face-id-implementation.md), [mã camera web](../admin-web/src/pages/face-checkin.js), [route lịch sử và điểm danh cũ](../backend/src/modules/memberships/gym-visits.routes.js) và [migration 0049](../database/migrations/0049_face_id.up.sql).
