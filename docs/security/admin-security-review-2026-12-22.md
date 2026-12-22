# Rà soát bảo mật Web Admin · 22/12/2026

Mốc nguồn e022829 trên develop. Phạm vi gồm mã nguồn Admin, lockfile thư viện Admin/backend, cấu hình phân phối static, các luồng xác thực/phân quyền phục vụ Admin và kiểm tra Chrome cục bộ. Rà soát này không phải chứng nhận không có lỗ hổng.

## Phát hiện và sửa đổi

| Phát hiện | Phạm vi ảnh hưởng | Xử lý |
|---|---|---|
| Vite 8.3.4 có GHSA-p4f5-76q4-ffq7 mức critical | Máy chủ phát triển khi chủ động mở ra mạng. Chưa có bằng chứng Cloudflare static bị khai thác qua lỗi này | Nâng Vite 8.3.7 và lockfile, audit Admin về 0 |
| Dữ liệu CSV chưa vô hiệu hóa công thức | Họ tên hoặc dữ liệu văn bản do người dùng nhập có thể được Excel diễn giải khi Admin mở file xuất | Thêm tab trong ô CSV được bọc dấu nháy kép cho chuỗi có dấu công thức, khoảng trắng hoặc control mở đầu. Giữ giá trị số thực, gồm tiền âm |
| Chưa có chính sách HTTP riêng trong bản phân phối static Admin | Thiếu lớp hạn chế script và nhúng trang ở cấp ứng dụng. Không xác nhận toàn bộ header Cloudflare mặc định đang phục vụ vì hostname bị chặn | Thêm public/_headers với CSP, nosniff, DENY, referrer policy, HSTS và giới hạn quyền camera/microphone |
| semver 7.8.5 gián tiếp trong backend có GHSA-rfgr-cjwv-66j6 mức moderate | Cảnh báo thư viện phân tích khoảng phiên bản. Chưa chứng minh đầu vào từ API Admin đi tới hàm lỗi | Cập nhật lockfile lên semver 7.8.6, audit backend production về 0 |

CSP không cho phép script inline tùy ý hoặc unsafe-eval. Chỉ script khởi động có hash chính xác được chạy. Style inline còn được phép để giữ giao diện hiện có. Cho phép API Render hiện tại, Supabase, font Google, ảnh/video HTTPS và iframe YouTube/Vimeo phục vụ bài tập. Khi đổi backend hoặc thêm dịch vụ phải đối chiếu connect-src. Nếu sửa script inline trong index.html cần cập nhật hash, kiểm tra tự động sẽ phát hiện lệch hash.

CSV vẫn là file tương thích Excel. Văn bản bắt đầu bằng dấu công thức được thêm tab trong ô được bọc dấu nháy kép để Excel giữ dạng văn bản. Tab còn trong dữ liệu nếu nhập bằng chương trình. Không có biện pháp CSV phổ quát cho mọi ứng dụng bảng tính hoặc thao tác lưu rồi mở lại. Số âm có kiểu number không bị đổi.

## Các điểm đã đối chiếu

- Login chỉ gửi thông tin đăng nhập tới API phiên của MetaGym. PR63 đã xóa lưu mật khẩu trong localStorage. Không tìm thấy dấu hiệu mã độc trong phần mã nguồn Admin được rà soát. Windows Defender quét custom thư mục admin-web hoàn tất, không có phát hiện mới cho thư mục này.
- Nội dung tin tức được escape thành văn bản. Họ tên/email trong các bảng Hội viên và Thanh toán được escape. Ảnh xem trước từ cropper tạo data/blob URL nội bộ. Thông báo điều hướng tạo hash nội bộ và mã hóa ID.
- API Admin dùng middleware xác thực JWT, kiểm tra trạng thái tài khoản, role và session_version với DB. Router quản lý tài khoản yêu cầu ADMIN. Đăng ký công khai gán MEMBER ở backend. Những điểm này được đọc mã, không phải kiểm thử xâm nhập toàn bộ endpoint.
- Mật khẩu backend dùng bcrypt cost 12. Login mặc định dùng limiter lưu DB theo tài khoản và IP, truy vấn tham số. CORS production kiểm tra danh sách origin HTTPS, không mặc định wildcard.
- Đã tìm các mẫu eval, new Function, document.write, script encode/decode và điểm cập nhật HTML trong mã Admin. Không thấy cơ chế đánh cắp thông tin đăng nhập hoặc tải mã thực thi bất thường trong phần đã rà soát. Kết luận này không bao gồm lịch sử toàn bộ Git, máy chủ hoặc tài khoản nhà cung cấp.

## Kiểm chứng

- Admin npm test đạt 84/84, không bỏ qua. Build đạt, vẫn có cảnh báo kích thước chunk.
- Backend npm run check đạt. 7/7 test auth-config và staff-positions đạt. Không chạy lại toàn bộ backend với PostgreSQL trong vòng này.
- Chrome với header thật từ _headers trên máy chủ cục bộ đạt đăng nhập, chặn script inline thử nghiệm, chạy mô hình phát hiện khuôn mặt với canvas trống và chuyển 3 mục Thu tại quầy → Face ID → Hội viên. API và thiết bị camera dùng dữ liệu giả cục bộ.
- npm audit Admin (gồm dev dependencies) và backend production không còn advisory ở thời điểm chạy. Audit không phát hiện mọi mã độc hoặc lỗ hổng chưa công bố.
- Windows Defender có real-time protection và chữ ký ngày 22/12/2026. Quét hoàn tất không có phát hiện mới khớp thư mục Admin.

## Giới hạn và phần còn lại

Token phiên hiện được giữ trong sessionStorage để dùng Bearer API, nên vẫn có rủi ro bị đọc nếu xảy ra XSS. Không đổi kiến trúc sang HttpOnly cookie trong PR này vì cần thiết kế cookie giữa các origin, CSRF và đồng bộ với mobile. CSP làm giảm bề mặt script, không thay thế kiểm tra đầu vào hoặc phân quyền.

Đã kiểm tra GET không có thông tin xác thực trên API production, không thực hiện khai thác. Ba endpoint admin/users, admin/payments và gym-visits/admin/today đều trả 401, /database trả 404. Origin ngoài danh sách không nhận Access-Control-Allow-Origin. Không nhập tài khoản thật, không đổi quyền DB, không đổi CORS hoặc lấy secret. Hostname Admin đang bị Cloudflare/Google chặn nên chưa xác minh nội dung deploy thật hoặc header mới trên hostname chính. Chưa có bằng chứng các phát hiện này là nguyên nhân của báo cáo phishing 59e54404b6ea5bb6.

Sau merge cần kiểm tra Cloudflare đã áp dụng _headers, chạy lại các luồng thật sau khi gỡ chặn và đối chiếu header khi thay dịch vụ. Face ID backend đã có cảnh báo thiếu verified liveness trong cấu hình nguồn, vòng này chỉ xác minh UI phát hiện khuôn mặt không bị CSP làm hỏng.

Bằng chứng thực thi được lưu riêng trên máy tại thư mục reports của môi trường kiểm thử, tiền tố admin-security. Không đưa log thô, secret hoặc dữ liệu thật vào PR.

## Nguồn advisory

- [Vite GHSA-p4f5-76q4-ffq7](https://github.com/advisories/GHSA-p4f5-76q4-ffq7)
- [semver GHSA-rfgr-cjwv-66j6](https://github.com/advisories/GHSA-rfgr-cjwv-66j6)

- [OWASP CSV Injection](https://community.owasp.org/attacks/CSV_Injection)
- [Cloudflare Pages headers](https://developers.cloudflare.com/pages/configuration/headers/)
