# Bổ sung thông tin tài khoản Member/Coach — 02/12/2026

## Yêu cầu đã chốt

Chủ dự án chọn: mã hội viên/mã Coach, giới tính, ngày tạo tài khoản, lần đăng nhập gần nhất, lý do khóa và khóa tài khoản. Triển khai tại `F:/MetaGym`, nhánh `fix/mobile/coach-online-followups`, nối tiếp phần quản lý mật khẩu (`d5c2667`, `616a19e`). Các commit mobile được tạo song song được giữ nguyên.

## Kết quả

- Mã do server cấp, unique, chỉ đọc: `HV-000001` / `HLV-000002`. Xuất hiện trong danh sách, chi tiết và form sửa; tìm kiếm được bằng mã. Dùng sequence chung nên có thể có khoảng trống. Không đổi khi sửa liên hệ hoặc khóa/mở; không cắt số khi vượt 6 chữ số.
- Giới tính tùy chọn: Nam, Nữ, Khác, Không muốn tiết lộ, hoặc Chưa cập nhật (null). Admin sửa cho cả Member/Coach; validation server, audit changedFields và form giữ cơ chế lỗi sẵn có. Member dùng trường hiện có, không sao chép sang users.
- Ngày tạo, lần đăng nhập gần nhất: chỉ đọc từ server. Trường hợp chưa có lần đăng nhập hiện “Chưa ghi nhận đăng nhập”.
- Giữ luồng khóa/mở có sẵn: switch trạng thái → xem tác động → nhập lý do 1–500 ký tự → xác nhận. Thu hồi phiên và xử lý lịch/quan hệ theo D1/D4. Lý do xuất hiện trong danh sách khi bị khóa, chi tiết và lịch sử; mở khóa xóa lý do hiện tại nhưng không xóa lịch sử.
- Các trường sức khỏe/y tế/nhật ký Member vẫn bị chặn. Điều chỉnh test privacy đúng ngoại lệ giới tính mới được yêu cầu; không mở profile hoặc bỏ kiểm tra các trường khác. Audit read vẫn che giới tính theo bộ lọc hiện tại.

## Database và triển khai

Migration mới `0048_admin_account_identity` thêm `users.account_number` (GENERATED ALWAYS AS IDENTITY + UNIQUE) và `coach_profiles.gender`. Cấp mã cho user cũ khi migrate. Không sửa `0001`–`0047`, không thêm bảng (vẫn 82 bảng public).

Phải chạy migration rồi triển khai backend và Web Admin đồng bộ. Chưa push/deploy hay migrate Render trong phiên này. Down migration làm mất mã và giới tính Coach mới: sau khi bàn giao mã, ưu tiên migration sửa tiếp hoặc có phương án bảo toàn/khôi phục, không down/up tùy tiện.

## Kiểm chứng

| Kiểm tra | Kết quả |
|---|---|
| RED | 2 UI test và PG test fail đúng trường mã còn thiếu; test lịch sử fail đúng lý do bị che bởi summary |
| Web Admin toàn bộ | 70/70 pass, 0 skip |
| Backend toàn bộ, không TEST_DATABASE_URL | 196 tests: 132 pass, 64 skip, 0 fail |
| Backend syntax check | exit 0 |
| PG17: account test + T9 khóa/mở + T18 privacy | 9/9 pass, 0 skip |
| Migration DB mới / nâng 47→48 / down+up trên DB tạm | pass, schema assertions gồm 0048 đạt |
| Nâng cấp dữ liệu cũ | số tài khoản unique được backfill; giới tính và ghi chú sức khỏe Member được giữ |
| Web Admin production build | pass; cảnh báo chunk lớn có sẵn |
| Impeccable detector | không có finding (`[]`) |
| Browser local | sửa giới tính Member; khóa/mở có lý do; mã không đổi; xem lịch sử và form Coach; Member form 375×812 không tràn ngang |

Một test cũ cấm riêng giới tính đã được thay bằng các kiểm tra allowlist mới theo quyết định chủ dự án, vì vậy tổng backend giảm 1. Các kiểm tra cấm y tế, thể trạng, mục tiêu và nhật ký vẫn giữ. Khi chạy lặp PG, fixture dùng bucket IP riêng với **rate limiter thật** để không lẫn giới hạn từ lần chạy trước. Preview và test PG được chạy tách lượt để không tranh unique Admin. Không nới constraint hoặc tắt rate limiter.

## Ảnh bằng dữ liệu synthetic local

![Chi tiết Member](evidence/admin-account-2026-12-02/member-identity-details.jpg)
![Lý do khóa](evidence/admin-account-2026-12-02/member-locked-details.jpg)
![Form Member 375px](evidence/admin-account-2026-12-02/member-identity-edit-375.jpg)
![Form Coach](evidence/admin-account-2026-12-02/coach-identity-edit.jpg)

Ảnh bổ sung: `member-lock-preview.jpg`, `member-unlocked-history.jpg` cùng thư mục. Không có mật khẩu/token/dữ liệu người thật. Helper/log/DB tạm đặt ngoài Git trong `C:/Users/thong/AppData/Local/MetaGym/admin-account-20261202/`; server và DB fixture được dừng sau kiểm tra. Server Admin người dùng đang dùng ở cổng 5174 được giữ nguyên.
