# Checklist lấy lại mật khẩu qua email

## Chuẩn bị

- [x] Đọc API, adapter, controller và giao diện hiện có.
- [x] Xác định sai lệch `email` / `requestId` trong OpenAPI.
- [x] Chia phạm vi Anti/Codex và ghi hợp đồng bàn giao.
- [x] Chuẩn bị cấu hình mẫu riêng, không ghi đè `.env` hiện có.
- [x] Chạy kiểm thử nền trên database riêng; ghi bằng chứng trong environment.md.
- [x] Người dùng xác minh người gửi Brevo và nhập API key trực tiếp vào môi trường bảo mật.

## Codex — xử lý

- [x] Đồng bộ OpenAPI; thêm Resend adapter và kiểm thử provider.
- [x] Thêm Brevo HTTPS adapter theo lựa chọn người dùng, dùng lại template OTP và hợp đồng API/UI.
- [x] Hoàn thiện resend/cooldown, lỗi mạng, vòng đời controller và mật khẩu UTF-8.
- [x] Kiểm thử OTP hết hạn/sai/đã dùng, cấp lại, race và thu hồi JWT.
- [x] Kiểm thử giữ mẫu Face ID hợp lệ cho điểm danh, thu hồi Face ID đăng nhập/thanh toán sau reset; không khôi phục mẫu stale.

## Anti — UI

- [x] Đọc anti-handoff.md và design spec của dự án.
- [x] Thiết kế trạng thái Email / OTP / Mật khẩu mới / Hoàn tất.
- [x] Loading, gửi lại, đổi email, autofill, lỗi và khả năng tiếp cận.
- [x] Nối controller thật; không sửa backend/provider hoặc tạo OTP giả.
- [x] Codex kiểm tra tích hợp, sửa clear controller khi mở/rời màn và thêm regression request trả về muộn; 27 kiểm thử UI/flow qua.

## Tích hợp

- [x] Brevo ghi Sent/Delivered/First opening cho OTP gửi qua backend demo đến email tài khoản mobile người dùng chỉ định, 09/12/2026 20:40.
- [ ] Chạy end-to-end trên điện thoại và kiểm tra mật khẩu mới/cũ, JWT, Face ID.
- [x] Cấu hình/deploy backend demo commit `28baaba`, health API/database 200; còn chờ nghiệm thu đổi mật khẩu trên điện thoại.
