# Bàn giao Anti — giao diện lấy lại mật khẩu

Đọc [kế hoạch](../../tasks/password-reset-email/plan.md) và `docs/requirements/ui-design-spec.md`, `DESIGN.md` trước khi thiết kế. Người dùng giao Anti phần giao diện, Codex phần luồng xử lý.

## Ranh giới file

Repo đã xác minh ngày 09/12/2026: `F:\MetaGym`, nhánh shared hiện tại `fix/mobile/coach-online-followups`. Đây là repo ứng dụng thật, remote `https://github.com/Thongcao2k5/MetaGym.git`. `F:\AndroidProjects\MetaGym-test` là tham chiếu cũ không còn tồn tại. Không sửa UI trong workspace preview hoặc worktree deploy `codex/face-id-demo-online`; không checkout nhánh khác khi hai bên đang làm chung.

Spec UI dùng bản ở workspace thiết kế nếu repo chưa có `docs/requirements/ui-design-spec.md`. Brief auth trong repo nằm tại `design-system/meta-gym/pages/startup-auth.md`; giữ theme và luồng app hiện có.

Anti sở hữu `mobile-app/lib/features/profile/presentation/forgot_password_page.dart` và widget/test UI liên quan. Thông báo Codex nếu cần thay tên method/state. Codex sở hữu `password_reset_controller.dart`, `profile_api.dart`, backend/provider/env/OpenAPI. Không đồng thời sửa cùng file.

Entry hiện có: nút Quên mật khẩu trên Login → `AppRoutes.forgotPassword`. Ưu tiên giữ route và controller đang có, không tạo luồng trùng.

## Hợp đồng HTTP hiện đang chạy

Base prefix `/api/v1`. Cả ba endpoint là public, không yêu cầu JWT.

| Bước | Endpoint | JSON request | JSON response |
|---|---|---|---|
| Yêu cầu | `POST /password-reset-requests` | `{ "email": "member@example.com" }` | HTTP 202, `{ "data": { "accepted": true, "requestId": "uuid" } }` |
| Xác minh | `POST /password-reset-verifications` | `{ "requestId": "uuid", "code": "012345" }` | HTTP 200, `{ "data": { "valid": true } }` |
| Đổi mật khẩu | `POST /password-resets` | `{ "requestId": "uuid", "code": "012345", "newPassword": "NewPassword1" }` | HTTP 200, `{ "data": { "changed": true } }` |

Chú ý: OpenAPI cũ đang sai ở trường `email` của hai bước cuối; dùng `requestId` như bảng này. OTP là chuỗi để giữ số 0 đầu. Không đưa requestId/OTP/mật khẩu lên URL, analytics hoặc log. `accepted` không bảo đảm thư đã được giao.

## Controller hiện có

- `PasswordResetStep`: `requestCode`, `verifyCode`, `setPassword`, `completed`.
- `isBusy`, `errorMessage`.
- `requestCode(email)`, `verifyCode(code)`, `resetPassword(newPassword)` trả `Future<bool>`.
- `ProfileApi` đã ánh xạ ba request ở trên.

### Controller đã bổ sung, dùng trực tiếp

- `String? email`: email chuẩn hóa của luồng hiện tại.
- `int secondsUntilResend`: thời gian chờ còn lại; tính từ thời điểm trả lời API, nhận lại thời gian chờ do server trả qua lỗi 429.
- `bool canResend`, `Future<bool> resendCode()`.
- `void changeEmail()`: hủy state và request cũ trong UI, quay lại bước nhập email.
- `void clear({bool notify = true})`: xóa luồng khi mở/rời màn; response cũ không được đổi state sau clear.

Controller không tạo timer nền. Anti dùng timer của widget để vẽ lại countdown theo `secondsUntilResend`, hủy timer khi dispose. Không tạo mốc 60 giây độc lập có thể bỏ qua thời gian 429 từ server. Chỉ đọc email vào controller, không giữ requestId/OTP trong URL hoặc storage.

Vì controller hiện nằm ở provider toàn app, UI cần giữ reference controller khi khởi tạo; gọi `clear(notify: false)` lúc mở mới và khi dispose màn. Không lookup ancestor bằng context sau khi widget đã deactivated. Không gọi `dispose()` controller do provider sở hữu. Nút đổi email gọi `changeEmail()`. Nút gửi lại gọi `resendCode()`.

Anti không tự tạo kết quả thành công hay OTP giả; dùng state preview tách biệt nếu cần duyệt thiết kế, không để vào luồng app thật.

## Trạng thái UI cần có

1. **Email:** nhập email, CTA nhận mã; copy thành công: “Nếu email thuộc một tài khoản đang hoạt động, mã xác minh sẽ được gửi đến hộp thư.” Không báo “email không tồn tại”.
2. **OTP:** mã 6 số, hỗ trợ dán/autofill, email đã nhập, đổi email, gửi lại sau 60 giây. Hạn mã 15 phút; server là nguồn quyết định. Có trạng thái đang xác minh, sai/hết hạn và bị giới hạn.
3. **Mật khẩu mới:** tối thiểu 8 ký tự, chữ hoa/thường/số, tối đa 72 byte UTF-8; nhập lại phải khớp. Xác nhận mật khẩu chỉ ở client, không thêm vào payload API.
4. **Hoàn tất:** thông báo đã đổi, CTA về đăng nhập, không tự authenticate. Chỉ hiện thành công sau response thật.

## Ánh xạ lỗi

| HTTP / code | Cách hiển thị |
|---|---|
| 422 `VALIDATION_ERROR` | Lỗi dữ liệu trường nhập |
| 401 `INVALID_RESET_CODE` | Mã sai/hết hạn/đã dùng; cho gửi lại theo điều kiện |
| 429 `TOO_MANY_REQUESTS` | Tạm khóa gửi, giữ dữ liệu cần thiết và hiện hướng dẫn chờ |
| 503 `SERVICE_UNAVAILABLE` | Chưa có dịch vụ email; không giả thành công |
| Mạng / 500 | Giữ màn hiện tại, cho thử lại, không gửi liên tục |

`INVALID_RESET_CODE` đã được ApiException ánh xạ thành validation; không làm app tự chuyển sang màn phiên đăng nhập hết hạn. Khi rời màn không để một request cũ thay đổi UI của phiên khôi phục mới.

## Nghiệm thu UI

Kiểm tra 375px, cỡ chữ 130%, bàn phím mở, dark/light hiện có, nút bị khóa khi đang gửi, back/đổi email/gửi lại, email dài và OTP có số 0 đầu. Không cần đổi toàn bộ màn Login hoặc Security.
