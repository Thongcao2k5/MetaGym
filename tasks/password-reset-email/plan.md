# Lấy lại mật khẩu qua email — kế hoạch và bàn giao

Ngày rà soát: 09/12/2026. Repo ứng dụng: `F:\MetaGym`.

## Cập nhật triển khai Codex

Đã triển khai adapter Resend/webhook, metadata OTP, cooldown 60 giây ở server, kiểm soát request đồng thời, controller gửi lại/đổi email/hủy luồng, và thu hồi phiên đăng nhập + quyền Face ID đăng nhập/thanh toán khi reset. Mẫu Face ID hợp lệ cho điểm danh được giữ nguyên; mẫu đã stale không được tự phục hồi. OpenAPI hai bản đã đồng bộ theo `requestId`.

Chưa gửi email thật, chưa deploy phần password reset vì người dùng chưa tạo Resend và chưa cấu hình key. Giao diện thuộc Anti, cần nối các method mới trong anti-handoff.md trước khi coi là hoàn tất end-to-end. Các bảng hiện trạng bên dưới là mốc khảo sát ban đầu.

## Phạm vi và phân công

Người dùng yêu cầu lập kế hoạch, chuẩn bị môi trường; Anti làm giao diện, Codex làm luồng xử lý. Tài liệu này chưa phải xác nhận đã tích hợp gửi thư thật. Không đổi giao diện hoặc deploy chức năng trong giai đoạn chuẩn bị. Không ghi đè kế hoạch chung tại `tasks/plan.md` và `tasks/todo.md`.

- **Codex:** adapter gửi thư, API, bảo mật OTP, controller/state, cấu hình môi trường, kiểm thử và tích hợp.
- **Anti:** giao diện các bước trong màn quên mật khẩu hiện có, trạng thái loading/lỗi/gửi lại/thành công, hỗ trợ bàn phím và cỡ chữ.
- **Người dùng:** đăng nhập/tạo tài khoản dịch vụ email, cung cấp cấu hình qua môi trường máy chủ, mở hộp thư để xác nhận thư thực nhận. Không gửi API key vào chat hoặc đặt key trong Flutter.

## Hiện trạng đã đọc từ mã nguồn

| Thành phần | Hiện có | Việc còn lại |
|---|---|---|
| Backend | 3 API yêu cầu mã, xác minh, đổi mật khẩu | Gắn dịch vụ email thật, bổ sung trạng thái vận hành |
| OTP | 6 số ngẫu nhiên, bcrypt, hạn 15 phút, tối đa 5 lần sai | Kiểm thử hết hạn theo thời gian, gửi lại, đồng thời và lỗi nhà cung cấp |
| Giới hạn gửi | 3 yêu cầu/15 phút theo email và IP | Giữ giới hạn; bổ sung cooldown gửi lại 60 giây do server kiểm soát |
| Đổi mật khẩu | Cập nhật hash, tăng `session_version`, mã dùng một lần | Kiểm thử mật khẩu cũ, phiên cũ và tương tác Face ID |
| Email adapter | Gọi webhook cấu hình bằng `PASSWORD_RESET_DELIVERY_URL/TOKEN` | Chưa có adapter Resend trực tiếp |
| Flutter | `ProfileApi`, `PasswordResetController`, `ForgotPasswordPage` đã có | Sửa state gửi lại/đổi email/hủy, nối UI Anti |
| OpenAPI | Đã có 3 endpoint | Đang ghi `email` sai ở bước xác minh/đổi mật khẩu: code thật dùng `requestId` |

Nguồn: `backend/src/modules/auth/password-resets.routes.js`, `backend/src/config/providers.js`, `mobile-app/lib/features/profile/data/profile_api.dart`, `mobile-app/lib/features/profile/presentation/password_reset_controller.dart`.

## Phương án môi trường

Đề xuất **Resend HTTPS API** cho Render Free. Không dùng Gmail SMTP cổng 465/587 trên Render Free vì bị chặn. Website `metagym-admin.pages.dev` giữ nguyên; địa chỉ website không phải quyền sở hữu tên miền gửi mail.

1. **Local tự động:** database riêng, sender giả được inject trong kiểm thử; không gửi thư và không cần key.
2. **Demo nhận thư thật, chưa có domain:** dùng `Meta Gym <onboarding@resend.dev>`, người nhận là email chủ tài khoản Resend. Tài khoản Meta Gym dùng test phải có đúng email đó. Không thay người nhận của mọi tài khoản thành một email chung.
3. **Nhiều người nhận:** người dùng có tên miền riêng, xác minh DNS theo Resend, dùng địa chỉ gửi thuộc domain đã xác minh. Không dùng `pages.dev` làm domain gửi.

Các biến **dự kiến** bổ sung khi Codex triển khai adapter:

```dotenv
PASSWORD_RESET_PROVIDER=resend
RESEND_API_KEY=
PASSWORD_RESET_FROM="Meta Gym <onboarding@resend.dev>"
```

Các biến trên đã được adapter đọc sau triển khai. Hai biến webhook hiện có vẫn giữ để tương thích. Không đặt `PASSWORD_RESET_DELIVERY_URL=https://api.resend.com/emails`: payload webhook hiện tại `{email, code, requestId}` không khớp API Resend; cần adapter chuyển thành `{from, to, subject, text, html}`. Dùng `requestId` cho khóa idempotency khi gửi lại cùng một delivery; không ghi OTP, mật khẩu hoặc Authorization vào log.

## Luồng thống nhất cho Anti

`Đăng nhập → Quên mật khẩu → Email → OTP → Mật khẩu mới + nhập lại → Thành công → Về đăng nhập`.

Không tự đăng nhập sau reset. Không yêu cầu Face ID hoặc mật khẩu cũ trong luồng khôi phục. Xác minh OTP không tự thay đổi mật khẩu; API đổi mật khẩu vẫn phải kiểm tra OTP lại. Phạm vi mặc định là app hội viên/Coach; không tự mở rộng sang trang khôi phục Admin web.

Xem [hợp đồng API và UI](../../../docs/password-reset-email/anti-handoff.md) trước khi Anti sửa giao diện.

## Các lát cắt triển khai

### 1. Chốt hợp đồng — Codex

- Sửa OpenAPI để dùng `requestId`, đồng bộ hai bản tài liệu API.
- Giữ 3 endpoint hiện có; bổ sung metadata thời hạn/cooldown nếu cần, không phá client cũ.
- Xác nhận Anti dùng controller/service thật, không tự hardcode OTP hoặc kết quả thành công.

### 2. Gửi mã thật — Codex

- Thêm adapter Resend vào factory hiện có, validation môi trường, timeout và lỗi được chuẩn hóa; giữ adapter webhook.
- Template tiếng Việt: mã, hạn 15 phút, hướng dẫn bỏ qua nếu không yêu cầu; có bản text và HTML.
- Không tiết lộ email có tồn tại hay không. API trả 202 là đã tiếp nhận, không khẳng định thư đã đến hộp thư. Theo dõi delivery bằng metadata không chứa mã.

### 3. OTP và controller — Codex

- Cooldown gửi lại 60 giây ở server; giữ giới hạn hiện tại và 5 lần sai. Gửi lại cấp `requestId` mới, vô hiệu mã trước.
- Controller giữ email/requestId/OTP chỉ trong bộ nhớ; xóa state khi đổi email, gửi lại, hoàn tất, rời màn. Không lưu OTP offline.
- Chặn double submit, xử lý mạng mất, 429, 503, mã sai/hết hạn/đã dùng; API và Flutter thống nhất giới hạn mật khẩu UTF-8 tối đa 72 byte.
- Rà soát deadlock do request reset khóa code trước user trong khi gửi lại khóa user/code; có kiểm thử request đồng thời trước khi đổi thứ tự khóa.

### 4. Giao diện — Anti

- Một route quên mật khẩu hiện có, 4 trạng thái; được tách widget nếu cần.
- Gửi lại có đếm lùi, đổi email, hiển thị email đã nhập, OTP autofill/paste, xác nhận mật khẩu mới.
- Giao diện chỉ gọi controller, không tự tính quyền/giới hạn bảo mật hoặc gọi Resend.

### 5. Tương tác Face ID — Codex

Hiện reset tăng `users.session_version`; Face ID kiểm tra `enrolled_session_version`, vì vậy có thể làm mẫu hiện có bị xem là hết hiệu lực cả ở cổng gym.

**Đề xuất cần thực hiện và kiểm thử:** giữ mẫu khuôn mặt cho điểm danh; trong cùng transaction đổi mật khẩu, tắt đăng nhập/thanh toán Face ID, xóa device binding và challenge cũ, đồng bộ phiên của profile để vẫn điểm danh được. Người dùng đăng nhập bằng mật khẩu mới rồi chủ động bật lại tính năng đăng nhập Face ID. Không xóa mẫu và không cho app tự đăng ký chồng mẫu. Chỉ đánh dấu hoàn tất khi kiểm thử xuyên cả hai tính năng đạt.

### 6. Nghiệm thu và deploy — Codex + Anti + người dùng

- Mật khẩu mới đăng nhập được, mật khẩu cũ và JWT cũ bị từ chối; mã đã dùng không tái sử dụng.
- Mã sai, hết hạn, gửi lại, email lạ, tài khoản khóa, provider lỗi, nhiều request đồng thời đều được kiểm thử.
- Face ID điểm danh còn hoạt động theo quy tắc đã chốt, đăng nhập sinh trắc học cũ bị thu hồi.
- Chạy một vòng nhận thư thật trên email test trước khi deploy demo; chưa có key/provider thì chỉ được kết luận kiểm thử giả lập đạt.

## Tài liệu dịch vụ đã kiểm tra

- [Render Free — cổng SMTP bị chặn](https://render.com/docs/free)
- [Resend — giới hạn domain thử nghiệm](https://resend.com/docs/knowledge-base/403-error-resend-dev-domain)
- [Resend — API gửi email](https://resend.com/docs/api-reference/emails/send-email)

## Còn cần từ người dùng

- Email dùng đăng ký Resend và xác nhận dùng demo một hộp thư hay gửi nhiều hộp thư.
- API key được người dùng nhập trực tiếp vào biến môi trường khi tích hợp, không đưa vào tài liệu này.
- Nếu gửi nhiều người nhận: domain thuộc quyền quản lý DNS của người dùng.
