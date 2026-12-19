# Antigravity · Vòng 2 kiểm thử Meta Gym sau khi dọn mã nguồn

**Ưu tiên đầu tiên là AG-08.** Lễ tân đăng nhập thành công nhưng trang đầu gọi API ngoài quyền. Xác minh khả năng dùng các chức năng được cấp phép. Sau đó kiểm tra các luồng Member và Coach với dữ liệu trên ổ F.

Làm việc tại `F:\MetaGym-cleanup`, nhánh `codex/develop-cleanup`. Ghi SHA thực tế bằng `git rev-parse HEAD`. Giữ nguyên báo cáo vòng trước và các thay đổi đang có. Không tự merge, mở rộng quyền hay sử dụng production.

## Môi trường đã chuẩn bị

Mở PowerShell 7. Chạy khối sau để kiểm tra dịch vụ. Nếu lệnh start giữ terminal, mở terminal thứ hai. Chạy lại dòng nạp env trong mỗi terminal QA.

```powershell
Set-Location F:\MetaGym-cleanup
. F:\MetaGym-QA\env.ps1
pwsh -NoProfile -File F:\MetaGym-QA\start.ps1
```

- API tại http://127.0.0.1:3000/api/v1/health, Swagger tại http://127.0.0.1:3000/api-docs và DB UI tại http://127.0.0.1:3000/database. Chỉ kiểm tra đọc dữ liệu trong DB UI.
- Admin tại http://127.0.0.1:5173 và Landing tại http://127.0.0.1:5174. Chạy `F:\MetaGym-QA\verify.ps1` để kiểm tra đăng nhập. Chạy `Set-Location F:\MetaGym-QA` rồi `node web-check.mjs` để chụp lại bằng Chrome và Playwright. Không cần bật remote debugging cho Chrome cá nhân. Script ghi đè ảnh ở reports, nên lưu bản trước khi chạy lại. Script chặn tải ngoài localhost, bao gồm Google Fonts.
- PostgreSQL 17 chỉ lắng nghe 127.0.0.1 trên cổng 56390. `gym_qa` chứa 21 tài khoản mẫu. `gym_tests` dành cho test tự động qua TEST_DATABASE_URL. Không đụng cổng 5432, không seed lại, không chạy cleanup. Không dùng tài khoản đặc quyền của PostgreSQL để thao tác nghiệp vụ.
- Đọc thông tin đăng nhập trong `F:\MetaGym-QA\private\qa-users.json`. DB UI dùng tên qa và mật khẩu ở `F:\MetaGym-QA\private\ui`. Không sao chép bí mật, token, nội dung private hoặc log thô vào Git, tin nhắn hoặc ảnh. Dùng Admin, Staff lễ tân, Coach và Member gain hoặc lose cho luồng đã có PT. Member purchase dùng cho mua mới.
- Dữ liệu, APK, thư mục tạm, cache Pub, npm, hồ sơ Android, log, báo cáo đều ở ổ F. Chỉ dùng terminal đã nạp env. Dùng thư mục `F:\MetaGym-QA\reports\round2` cho bằng chứng mới.

## Android

Hai AVD Android 35 có sẵn, đã cài APK QA nối tới `http://10.0.2.2:3000/api/v1`. Khởi động từng máy trước, chỉ chạy đồng thời nếu RAM cho phép. Dùng một terminal riêng cho mỗi AVD. Nếu ADB đã liệt kê thiết bị, kiểm tra tên AVD trước khi khởi động thêm.

```powershell
. F:\MetaGym-QA\env.ps1
adb devices
pwsh -NoProfile -File F:\MetaGym-QA\android.ps1 Member
# Terminal khác cho máy Coach
pwsh -NoProfile -File F:\MetaGym-QA\android.ps1 Coach
```

Sau khi hệ điều hành sẵn sàng, mở ứng dụng hoặc dùng các lệnh bên dưới để cài lại APK QA và khởi chạy. Member là emulator-5580 và Coach là emulator-5582.

```powershell
. F:\MetaGym-QA\env.ps1
F:\MetaGym-QA\install.ps1 Member
F:\MetaGym-QA\install.ps1 Coach
```

Script hiện dùng GPU host và tắt Vulkan. Member đã mở được màn hình đăng nhập với cấu hình này. Nếu máy Member đang chạy headless và cần giao diện, kiểm tra tên bằng `adb -s emulator-5580 emu avd name`. Chỉ khi đúng MetaGym_QA_35 và không có phiên kiểm thử khác, dùng `adb -s emulator-5580 emu kill` rồi chạy lại android.ps1 Member. Máy ảo headless từng tự thoát khi dùng GPU phần mềm với mã -1073741819. Nếu lặp lại, lưu tên AVD, thời điểm, mã thoát, log giả lập và logcat đã lọc. Phân biệt tiến trình emulator thoát với lỗi ứng dụng. Không xóa dữ liệu hoặc dùng AVD cá nhân. Nếu cần build lại, chạy `F:\MetaGym-QA\build-emulator.ps1`. Chỉ cài metagym-emulator.apk, tránh bản cũ trỏ production.

## Thứ tự thực hiện

| Mục | Thao tác | Điều kiện kết luận |
|---|---|---|
| AG-08 · P0 | Đăng nhập Admin và lễ tân trong hai phiên riêng. So sánh dashboard, menu, điều hướng trực tiếp, tải lại và đăng xuất. Kiểm tra Landing desktop và mobile. | Admin tải được dashboard. Với Staff, kiểm tra 403 ở dashboard, coach-incidents và termination-requests. Xác minh màn hình đầu có dùng được, menu đúng quyền và API hạn chế vẫn bị chặn. Ghi lỗi điều hướng nếu có. Không cấp thêm quyền để làm test đạt. |
| AG-03 · P0 | Đăng nhập Member rồi Coach. Mở Workbench theo vai trò và thử đường dẫn chéo. | Chỉ mở đúng vai trò, không phát sinh request về Render. |
| AG-04 · P0 | Coach soạn, chỉnh sửa và phát hành tuần tập cùng thực đơn cho gain. Member tải lại và mở từng ngày. | Dữ liệu đúng học viên và đúng tuần. Bản nháp chưa công bố không hiển thị cho Member. |
| AG-06 · P0 | Đặt, đổi và hủy lịch. Nhắn tin, đánh dấu đã đọc, đổi tài khoản. | Đối chiếu hai phía sau tải lại, kiểm tra không lộ dữ liệu. Ghi riêng kết quả realtime khi chưa cấu hình Supabase. |
| AG-07 · P0 | Dùng purchase kiểm tra mua Gym, giữ chỗ PT, hủy và xác nhận mô phỏng nếu UI hỗ trợ. | Kiểm tra quyền tập, lượt còn lại và lịch sử. Không đánh đồng mock với cổng sandbox. |
| AG-09, AG-10 | Kiểm tra DB UI và xác nhận 59 migration, 89 bảng, đường dẫn tài liệu. | Ghi riêng các lịch chạy bên ngoài repo chưa có quyền kiểm tra. |
| AG-01, AG-02, AG-05, AG-12 | Kiểm tra phần khả thi trên QA. | Chưa có staging HTTPS hoặc nhà cung cấp thử thì ghi Blocked cho từng phần tương ứng. Không thay bằng dịch vụ thật. |

AG-11 đã hoàn thành ở vòng một. Dùng lại bảng ánh xạ 6 file legacy để đối chiếu AG-04 và AG-05.

## Bằng chứng và kết quả

Mốc Codex đã chạy gồm 423 test backend đạt, 0 lỗi, 1 bỏ qua Supabase Storage. Kiểm tra Coach đạt 44 bước. Flutter đạt 17 ca ở cấu hình mặc định và 5 ca mỗi cấu hình local, emulator, production. Analyzer có 6 info, không có lỗi hoặc cảnh báo. Không ghi nhận đây là kết quả chạy lại toàn bộ Flutter vòng hai.

Đọc `F:\MetaGym-QA\logs\browser-check.log`, `reports\STAFF.png`, `reports\ADMIN.png` và `reports\smoke.txt` trong thư mục QA. Ghi báo cáo mới tại `docs/testing/antigravity-cleanup-round2-results.md`. Với từng ID, nêu môi trường, bước tái hiện, mong đợi, thực tế, Pass/Fail/Blocked, bằng chứng đã che dữ liệu và mức ưu tiên. Không sửa báo cáo cũ. Kết luận còn điều gì chặn merge.
