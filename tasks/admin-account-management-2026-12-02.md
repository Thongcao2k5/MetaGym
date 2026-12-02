# Bàn giao Admin quản lý tài khoản — 02/12/2026

Repository `F:/MetaGym`, nhánh `fix/mobile/coach-online-followups`; bắt đầu từ `f8b4de7`.

## Đã hoàn thiện

- Giữ chức năng Admin sửa họ tên, email, SĐT, avatar của Member/Coach và khóa/mở theo các quy tắc hiện có.
- Thêm đặt lại mật khẩu cho Member; thống nhất chức năng này với Coach trên API quản lý tài khoản chung.
- Admin nhập mật khẩu hoặc để hệ thống sinh; validate ở cả UI và server; bcrypt cost 12, giới hạn 72 byte, thu hồi phiên cũ, không ghi bí mật vào audit.
- UI hiển thị mật khẩu cấp lại một lần trong modal bàn giao; lỗi validation/API giữ form và không báo thành công giả.
- Giữ route reset Coach cũ; không thêm migration, không mở quyền truy cập hồ sơ Member riêng tư.

Quyết định và contract: [admin-account-management-2026-12-02.md](../docs/requirements/admin-account-management-2026-12-02.md).

## Kiểm chứng

| Kiểm tra | Kết quả |
|---|---|
| RED tests trước sửa | 4 test backend mới và 2 test UI fail đúng phần chức năng thiếu |
| Backend focused | 16/16 pass |
| Web Admin toàn bộ | 68/68 pass, 0 skip, exit 0 |
| Backend `npm run check` | exit 0 |
| Backend `npm test` không TEST_DATABASE_URL | 197 tests: 133 pass, 64 skip, 0 fail, exit 0 |
| PostgreSQL 17 local + 47 migrations | migrate exit 0 |
| PostgreSQL test mới + T9 + T18 | 9/9 pass, 0 skip, exit 0 |
| `npm run build` Web Admin | exit 0; cảnh báo bundle lớn có sẵn, không chặn build |
| Browser local fixture | Đăng nhập Admin, mở Member edit và password dialog của cả hai role; xem render thực tế |
| `git diff --check` | pass |

PG test mới kiểm tra: cập nhật email/tên/SĐT, hash đúng mật khẩu mới, mật khẩu cũ không đăng nhập được, token cũ 401, đăng nhập mới 200, route cũ vẫn chạy, Admin target bị chặn, non-Admin bị chặn, profile Member không bị thay đổi/tiết lộ, audit không có password/hash.

Test PG lần đầu gặp lỗi dọn fixture do FK `member_profiles`, đã sửa cleanup và chạy lại cả ba suite thành công. Không bỏ hoặc nới constraint database để cho test pass.

Browser chỉ mở/đọc form tài khoản và mật khẩu, không đổi thông tin hoặc mật khẩu tài khoản qua browser. Thay đổi credentials thực được xác minh bằng HTTP integration test vào PostgreSQL local, không chạm Render. Các server/DB fixture tạm được dừng sau kiểm tra.

## Ảnh

![Form Admin đặt lại mật khẩu Coach](evidence/admin-account-2026-12-02/coach-password-dialog.jpg)

![Form Admin sửa thông tin tài khoản Member](evidence/admin-account-2026-12-02/member-account-dialog.jpg)

Ảnh chỉ chứa fixture synthetic; không có mật khẩu, token hay dữ liệu người dùng thật. Log kiểm thử và helper tạm nằm ngoài Git tại `C:/Users/thong/AppData/Local/MetaGym/admin-account-20261202/`.

## Trạng thái bàn giao

Đã sửa source và kiểm chứng local. Chưa push/merge/deploy; API Render hiện tại chưa có endpoint reset dùng chung này. Để dùng trên bản deploy, cần triển khai cả backend và Web Admin từ nhánh đã review. Các file local có trước và thay đổi mobile đã commit được giữ nguyên.
