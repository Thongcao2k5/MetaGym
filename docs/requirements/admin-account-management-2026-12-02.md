# Quyền Admin quản lý tài khoản — quyết định 02/12/2026

Nguồn: chủ dự án yêu cầu sửa trong `F:/MetaGym`, nhánh `fix/mobile/coach-online-followups` từ mốc `f8b4de7`: “admin sẽ là người thay đổi các thông tin về tài khoản của học viên và coach … như tk mk sdt thông tin về tài khoản”.

## Phạm vi

- Admin quản lý thông tin tài khoản của **Member và Coach**: họ tên, email đăng nhập, số điện thoại, ảnh đại diện và trạng thái tài khoản theo luồng khóa/mở hiện có.
- Admin được **đặt lại mật khẩu** cho cả hai role: nhập mật khẩu mới hoặc để hệ thống sinh mật khẩu tạm.
- Mật khẩu hiện tại không thể xem/đọc lại. Mật khẩu cấp lại được hiển thị trong kết quả thao tác để bàn giao, không lưu plaintext trong database hoặc audit.
- Đặt lại mật khẩu tăng `session_version`, thu hồi mọi phiên cũ của tài khoản đích; không tự mở khóa tài khoản đang bị khóa, không đổi role.
- Các API quản trị tài khoản này chỉ dành cho `ADMIN`; Member, Coach và Staff không được gọi. Các API tự phục vụ có xác thực của chủ tài khoản vẫn giữ; quyết định này không yêu cầu bỏ khả năng tự đổi mật khẩu trên mobile.

## Ranh giới với hồ sơ riêng tư

Đây là quyền **quản lý tài khoản**, không phải mở quyền xem/sửa toàn bộ hồ sơ Member. Tiếp tục giữ quyết định trước: Admin không đọc/sửa các trường thể trạng, y tế, mục tiêu/dinh dưỡng cá nhân, nhật ký, ảnh tiến trình hoặc tin nhắn riêng tư qua chức năng tài khoản. Hồ sơ chuyên môn công khai Coach và luồng khóa/mở đã có không được mở rộng trong thay đổi này.

## Contract

- Thông tin tài khoản: `PATCH /api/v1/admin/users/:userId` hiện có, giữ validation email/SĐT và unique email.
- Mật khẩu: `POST /api/v1/admin/users/:userId/password-resets`, body `{}` hoặc `{ password }`.
- Policy mật khẩu: tối thiểu 8 ký tự, hoa/thường/số; tối đa 72 byte UTF-8 để tránh bcrypt cắt chuỗi.
- Response: `201 { data: { temporaryPassword, reminder } }`, `Cache-Control: no-store`.
- Audit: `MEMBER_PASSWORD_RESET` hoặc `COACH_PASSWORD_RESET`, metadata `{ sessionRevoked: true }`; không ghi password/hash.
- Route Coach cũ `POST /api/v1/admin/coaches/:coachId/password-resets` vẫn nhận body rỗng và giữ hành vi sinh mật khẩu tạm để tương thích client cũ.
- Không cần migration mới.

## Giới hạn triển khai

Tạo Member trên Web Admin còn là form placeholder riêng; yêu cầu lần này là sửa/quản lý tài khoản và mật khẩu, không tự mở rộng sang đăng ký Member. Backend và Web Admin phải được triển khai đồng bộ để nút đặt lại mật khẩu mới hoạt động với server deploy.
