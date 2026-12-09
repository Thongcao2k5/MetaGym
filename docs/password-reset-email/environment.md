# Môi trường lấy lại mật khẩu — cập nhật ngày 09/12/2026

## Phương án hiện tại: Brevo cho demo không có tên miền riêng

### Đã kiểm chứng online ngày 09/12/2026

- Commit `28baaba` đã deploy thành công trên service `metagym-face-demo-api`, nhánh `codex/face-id-demo-online`; deploy áp dụng API key cuối: `dep-dccljq942hec73drf6pg`.
- Người gửi `Meta Gym <minhthong0610.it@gmail.com>` đã Verified trên Brevo. API key `Meta Gym Demo OTP` Active, Restricted với phạm vi Transactional email; key được người dùng nhập trực tiếp vào Render, không lưu trong tài liệu/Git.
- `GET /api/v1/health` trả 200, API và database `AVAILABLE`. Đường dẫn health đúng có prefix `/api/v1`, `/health` không tồn tại.
- Gửi thử một yêu cầu OTP qua backend đến email tài khoản mobile do người dùng chỉ định. HTTP 202 và metadata 900/60 giây. Brevo Logs ghi **Sent → Delivered → First opening** lúc 20:40, ngày 09/12/2026. Đây là bằng chứng giao thư thật, không chỉ response 202.
- Chưa đổi mật khẩu tài khoản thật hoặc nghiệm thu toàn bộ luồng nhập OTP/đổi mật khẩu trên điện thoại. APK demo hiện tại dùng cùng API, không cần build lại để đổi email provider.
- Các đoạn ghi “chưa cấu hình/chưa gửi thư thật” phía dưới là lịch sử chuẩn bị trước lần triển khai này.

Người dùng đã chọn Brevo. Adapter HTTPS dùng `POST https://api.brevo.com/v3/smtp/email`; không cài SDK, không đổi API/Flutter UI hoặc migration. Resend/webhook vẫn là lựa chọn cấu hình, không tự fallback giữa các nhà cung cấp.

Biến môi trường backend cần đặt:

```dotenv
PASSWORD_RESET_PROVIDER=brevo
BREVO_API_KEY=<nhập trực tiếp vào Render, không đưa vào Git/chat>
PASSWORD_RESET_FROM="Meta Gym <email-nguoi-gui-da-xac-minh@gmail.com>"
```

1. Tạo tài khoản Brevo Free, hoàn thành xác minh/duyệt tài khoản nếu được yêu cầu.
2. Thêm người gửi tên `Meta Gym`, dùng Gmail do chủ dự án quản lý và nhập mã xác minh gửi về Gmail.
3. Tạo **API key**, không dùng SMTP key. Người dùng nhập key trực tiếp vào Render service **metagym-face-demo-api**, cùng hai biến trên; không sửa service chính.
4. Deploy commit hỗ trợ Brevo trên nhánh `codex/face-id-demo-online`; kiểm tra Live/health trước khi yêu cầu OTP.
5. Kiểm thử bằng email của tài khoản **đã tạo trên mobile demo**, kiểm tra log giao thư Brevo và hộp thư/spam. Response 202 không phải bằng chứng đã gửi/nhận thành công.

Brevo Free hiện có 300 email/ngày. Khi dùng Gmail chưa xác thực tên miền, Brevo tạm thay miền địa chỉ gửi bằng miền của họ, gồm miền `t-sender-sib.com` cho thư giao dịch. Đây là giải pháp demo; không cam kết thư luôn vào Inbox. Không phải mua domain hoặc nâng cấp gói để tích hợp adapter này; chưa có bằng chứng tài khoản Brevo thật đã kích hoạt hoặc giao thư thật.

Nguồn: [API Brevo](https://developers.brevo.com/reference/send-transac-email), [xác minh người gửi](https://help.brevo.com/hc/en-us/articles/208836149-Create-a-new-sender-From-name-and-From-email), [giới hạn Free](https://help.brevo.com/hc/en-us/articles/208580669-FAQs-What-are-the-limits-of-the-Free-plan), [thay địa chỉ gửi](https://help.brevo.com/hc/en-us/articles/14925263522578-Comply-with-Gmail-Yahoo-and-Microsoft-s-requirements-for-email-senders).

Các mục phía dưới ghi lại giai đoạn chuẩn bị Resend trước đó. Backend Resend đã được đưa lên demo ở commit `9f769d4`; người dùng chuyển sang Brevo trước khi thử gửi thư tới tài khoản mobile. Chưa thay provider online khi thiếu Brevo key/người gửi xác minh. Giao diện Anti đã tích hợp và đã nạp APK demo; không cần build lại APK chỉ để đổi nhà cung cấp email.

## Trạng thái thực tế

- Repo: `F:\MetaGym`.
- PostgreSQL 17 riêng cho kiểm thử tại `127.0.0.1:15462`, database `metagym_password_reset_test`.
- Dữ liệu cluster: `F:\MetaGym\.tmp\password-reset\pg`; log: `.tmp/password-reset/postgres.log`.
- Đã áp dụng đủ **50 migration** hiện có, không thêm migration cho tính năng trong lượt chuẩn bị này.
- Cluster chỉ bind `127.0.0.1`, dùng trust cho kiểm thử trên máy này. Không dùng cấu hình này cho máy chủ online.
- Đã tạo `tools/password-reset/.env.example` và bản local `.env.local`; `.env.local` được gitignore xác nhận bỏ qua.
- Đã triển khai adapter Resend, API và controller. Chưa nhập API key, chưa gửi thư thật, chưa đổi môi trường Render. Codex không sửa file giao diện thuộc Anti.

## Kết quả kiểm tra nền

| Lệnh | Kết quả |
|---|---|
| Backend `node --test --test-concurrency=1 test/password-resets.postgres.test.js test/providers.test.js` | 6/6 qua, không skip; gồm integration reset trên PostgreSQL và provider giả lập |
| Flutter `flutter test --no-pub test/features/profile/profile_controller_test.dart test/core/network/api_exception_test.dart` | 12/12 qua |
| `git check-ignore tools/password-reset/.env.local` | File local được bỏ qua |

Các test không chứng minh thư đã vào hộp thư thật. Integration dùng sender giả được inject trong test, không phải nhà cung cấp đang hoạt động. Bộ regression mới `password-reset-email.postgres.test.js` đã thêm ca hết hạn theo thời gian, cooldown/gửi lại, cạnh tranh request và bảo toàn Face ID.

## Chạy lại trên máy này

Mở PowerShell tại `F:\MetaGym`. Nếu cluster đang dừng:

```powershell
& F:/Postgresql/17/bin/pg_ctl.exe -D F:/MetaGym/.tmp/password-reset/pg -l F:/MetaGym/.tmp/password-reset/postgres.log -o '-p 15462 -h 127.0.0.1' -w start
```

Chạy test backend từ thư mục `F:\MetaGym\backend`:

```powershell
node --env-file=../tools/password-reset/.env.local --test --test-concurrency=1 test/password-resets.postgres.test.js test/providers.test.js
```

Chạy test Flutter từ `F:\MetaGym\mobile-app`:

```powershell
& F:/flutter/bin/flutter.bat test --no-pub test/features/profile/profile_controller_test.dart test/core/network/api_exception_test.dart
```

Khi không cần database kiểm thử:

```powershell
& F:/Postgresql/17/bin/pg_ctl.exe -D F:/MetaGym/.tmp/password-reset/pg -w stop
```

Không đặt `TEST_DATABASE_URL` trỏ vào database online: test có dọn bảng rate-limit và dữ liệu fixture.

## Để bật demo nhận thư thật sau giai đoạn chuẩn bị

1. Người dùng đăng nhập/tạo Resend, lấy API key dành cho gửi thư và nhập trực tiếp vào biến môi trường backend.
2. Khi chưa có domain riêng: dùng `Meta Gym <onboarding@resend.dev>`, tài khoản Meta Gym test có email trùng email đăng ký Resend. Không dùng `@metagym-admin.pages.dev` làm địa chỉ gửi.
3. Adapter HTTPS đã sẵn sàng. Cấu hình `PASSWORD_RESET_PROVIDER=resend`, `RESEND_API_KEY` và `PASSWORD_RESET_FROM` trên backend; chọn resend mà thiếu key/from sẽ bị chặn ngay khi khởi động.
4. Anti nối UI với controller/contract tại [anti-handoff.md](anti-handoff.md).
5. Sau khi chạy local thật thành công, cấu hình Render service test được chọn và kiểm thử nhận thư thật. Không công bố hoàn tất email chỉ dựa trên response 202.

Địa chỉ `metagym-admin.pages.dev` vẫn giữ vai trò website và liên kết trong nội dung thư. Không cần mua domain để thử một hộp thư; muốn gửi tới các email khác bằng Resend thì cần xác minh domain do người dùng quản lý.

Nguồn kiểm tra: [Resend giới hạn domain thử nghiệm](https://resend.com/docs/knowledge-base/403-error-resend-dev-domain), [Render Free](https://render.com/docs/free).


## Kết quả triển khai Codex

- Provider có timeout 15 giây, idempotency theo requestId, template tiếng Việt text/HTML; giữ đúng người nhận, không chuyển thư của mọi tài khoản sang email test chung.
- API trả metadata 900/60 giây; 429 có `Retry-After` và `error.details.retryAfterSeconds`. Nếu provider lỗi, mã bị vô hiệu và log chỉ ghi requestId.
- Có regression gửi lại vô hiệu mã trước, mã hết hạn, chỉ một lần reset thành công khi cạnh tranh, provider lỗi, tài khoản bị khóa, mẫu Face ID stale không bị khôi phục.
- 28 kiểm thử Flutter controller/network/auth đã qua; phân tích controller/test không báo lỗi. Anti tiếp tục chỉnh UI nên cần chạy kiểm thử UI của Anti sau khi ghép xong.
- Bộ kiểm thử backend/provider/password-reset/Face ID sau triển khai: **32/32 qua, 0 fail, 0 skip**; log local `.tmp/password-reset/verified.log`.
- Cấu hình và feature chưa được deploy lên Render; chưa có bằng chứng nhận thư thật. Không cần migration mới.

## Kiểm tra sau khi Anti hoàn tất UI

- Đã nối đủ 4 bước với controller thật; không thay thiết kế đã làm của Anti.
- Bổ sung `clear(notify: false)` khi mở/rời màn để controller provider toàn app không giữ requestId/OTP hoặc nhận response cũ sau khi rời trang.
- Chạy `flutter test --no-pub test/features/profile/forgot_password_page_test.dart test/features/profile/password_reset_controller_test.dart test/features/auth/auth_ui_test.dart test/widget_test.dart`: **27/27 qua**.
- Phân tích page/controller/test: không báo lỗi. Có kiểm tra 375px, text scale 130%, dark/light và bàn phím mở trong kiểm thử widget.
- Chưa kiểm tra email thực nhận; chưa cấu hình hoặc deploy Resend.
