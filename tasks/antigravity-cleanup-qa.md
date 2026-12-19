# Antigravity — Kiểm thử hồi quy sau khi dọn Meta Gym

## Phạm vi và nơi làm việc

- Mở **F:\MetaGym-cleanup** trên nhánh **codex/develop-cleanup**. Mốc so sánh là `a2ce5b4e2fa70e30f987b34aaf1e0d7687222bed` của develop.
- Xác nhận bằng `git rev-parse --show-toplevel`, `git branch --show-current` và `git status -sb`. Thư mục F:\MetaGym đang được dùng cho công việc khác. Không chuyển nhánh ở đó.
- Công việc chính là kiểm thử và ghi nhận lỗi. Không lặp lại thao tác xóa file. Không sửa giao diện, đổi nghiệp vụ, bỏ test hoặc tự merge. Ghi nhận lỗi có thể tái hiện trước khi đề xuất sửa.
- Dùng dữ liệu giả trên môi trường thử cô lập. Không dùng tài khoản khách hàng, không gửi email, push hoặc giao dịch thật. Không đưa bí mật, mã OTP, ảnh khuôn mặt hay thông tin định danh vào báo cáo.

## Việc Codex đã làm

Đã bỏ 70 file, chuyển 90 file theo danh sách và đưa 6 màn hình hoặc widget chỉ còn được kiểm thử sử dụng vào `mobile-app/test/support/legacy`. Đã cập nhật import, script, cấu hình Workbench, Demo Offline và liên kết tài liệu. Giữ `backend/src/routes/users.routes.js` cho realtime, migration và các lớp xử lý API V1. Ưu tiên xác minh hành vi thật trên thiết bị.

## P0 — Các luồng phải kiểm tra trước khi gộp

| ID | Việc cần thực hiện | Kết quả cần thấy |
|---|---|---|
| AG-01 | Trên Android, mở bản có APP_ENV=production với API_BASE_URL HTTPS của staging. Đăng nhập Member rồi Coach, khởi động lại và đăng xuất từng tài khoản. | Khôi phục đúng vai trò. Không có thẻ tài khoản demo hay bảng điều khiển mô phỏng. |
| AG-02 | Kiểm tra điều hướng trực tiếp tới `/member/test-flows` và `/coach/test-flows` khi đăng nhập từng vai trò. Lặp lại với ENABLE_LOCAL_DEMO=true trên bản production trỏ staging. | Không mở Workbench, không gọi API thử, không văng ứng dụng. Ghi nhận nếu gặp trang lỗi hoặc kẹt điều hướng. |
| AG-03 | Bản QA có APP_ENV=emulator với API thử cục bộ. Kiểm tra hai đường dẫn trên cho đúng vai trò và khác vai trò. | Đúng vai trò vào được công cụ. Sai vai trò bị chặn. Không dùng debug thiếu APP_ENV để gọi API vì API có thể mặc định trỏ production. |
| AG-04 | Coach mở học viên, tạo nháp tuần tập và bữa ăn, chỉnh sửa, phát hành. Member tải lại và xem đúng ngày. | Giao diện đang dùng thực hiện đầy đủ luồng. Không phụ thuộc những trang trong test/support/legacy. |
| AG-05 | Coach mở trợ lý AI với dữ liệu thử, tạo và sửa nháp tập luyện, dinh dưỡng, lưu, mở lại, gửi cho Member. | Không mất chỉnh sửa, không tạo bản trùng, không gửi khi chỉ lưu nháp. Ghi Blocked nếu thiếu nhà cung cấp thử. |
| AG-06 | Hai thiết bị đăng nhập Member và Coach, đặt rồi đổi lịch, nhắn tin và đánh dấu đã đọc. Ngắt mạng, mở lại dữ liệu đã tải, nối mạng, đổi tài khoản. | Đồng bộ lịch và số chưa đọc. Dữ liệu ngoại tuyến không lộ giữa hai tài khoản. Không lỗi import hoặc lỗi kết nối realtime. |
| AG-07 | Kiểm tra giao dịch Gym và PT trên sandbox, lịch sử, giữ chỗ, hết hạn, hủy và số buổi còn lại. | Quyền lợi và số buổi khớp giữa hai vai trò. Callback lặp không cấp quyền trùng. |

## P1 — Web, dữ liệu thử và công cụ

- [ ] **AG-08** Mở Admin Web với Admin và Staff. Kiểm tra đăng nhập, danh sách tài khoản, dashboard, phân quyền, biểu tượng và ảnh. Kiểm tra Landing trên desktop và mobile. Lưu lỗi 404 hoặc lỗi console liên quan tài nguyên vừa bỏ.
- [ ] **AG-09** Dùng DB thử mới có đủ 59 migration. Kiểm tra `backend/scripts/fixtures/README.md`, `database/README.md` và đường dẫn SQL trong `database/fixtures`. Kiểm tra DB UI trong môi trường local được bật. Không chạy script thay đổi dữ liệu trên DB chung.
- [ ] **AG-10** Xác minh các tác vụ ngoài repo như lịch chạy, tài liệu cài đặt riêng và lệnh deploy không tham chiếu đường dẫn cũ. Ghi rõ nguồn nào chưa có quyền kiểm tra. Tuyệt đối không khôi phục hoặc chạy script reset mật khẩu hàng loạt.
- [ ] **AG-11** Lập bảng đối chiếu 6 file trong `mobile-app/test/support/legacy` với màn hình thật, test hiện có và điểm chưa bao phủ. Đề xuất chuyển từng ca sang màn hình đang chạy trước khi bỏ bản cũ.
- [ ] **AG-12** Nếu có thiết bị và cấu hình thử, kiểm tra đăng ký Face ID, nhận diện tại quầy, cuộc gọi và thông báo đẩy. Không sao chép cấu hình riêng từ checkout khác. Nếu thiếu thiết bị hoặc dịch vụ, ghi rõ phần bị chặn.

## Lệnh kiểm tra lại

Đặt thư mục tạm ở ổ F trong từng phiên PowerShell trước khi gọi Flutter hoặc Gradle. Các lệnh này không đổi cài đặt toàn máy.

```powershell
Set-Location F:\MetaGym-cleanup
$tempRoot = New-Item -ItemType Directory -Force -Path F:\MetaGym-cleanup-temp
$env:TEMP = $tempRoot.FullName
$env:TMP = $tempRoot.FullName
```

Chạy từ thư mục tương ứng. Cấu hình TEST_DATABASE_URL cho database thử riêng đã migrate trước khi chạy kiểm thử PostgreSQL.

| Thư mục | Lệnh |
|---|---|
| backend | `npm run check`, `npm test` |
| admin-web | `npm test`, `npm run build` |
| landing-web | `npm run build` |
| mobile-app | `flutter analyze`, `flutter test --concurrency=1` |
| mobile-app | `flutter test --dart-define=APP_ENV=production --dart-define=ENABLE_LOCAL_DEMO=true test/core/config/dev_tools_test.dart` |

## Bàn giao kết quả

Tạo `docs/testing/antigravity-cleanup-results.md` và lưu bằng chứng đã ẩn dữ liệu riêng trong `docs/testing/evidence/cleanup/`. Ghi SHA, thiết bị, phiên bản, môi trường và từng ID AG-01 đến AG-12. Mỗi dòng có Pass, Fail hoặc Blocked, bước tái hiện, kết quả mong đợi, thực tế và đường dẫn bằng chứng. So sánh với mốc gốc cho lỗi phát sinh. Kết luận rõ có thể gộp hay còn lỗi chặn. Không đánh dấu đạt nếu chưa chạy.
