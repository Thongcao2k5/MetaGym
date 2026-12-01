# Bàn giao sửa lỗi Coach sau merge — 01/12/2026

## 1. Trạng thái Git và triển khai

- Repository đang làm: `F:/MetaGym`.
- Nhánh hiện tại: `fix/mobile/coach-online-followups`, tách từ `origin/develop` mới nhất đã kiểm tra.
- Baseline `develop`: `43548b370fb92a361c5bf30a80d18bc58ecf8202` — PR #45, tích hợp Coach V2, loyalty và quyền riêng tư Member.
- Commit sửa mobile trên nhánh mới: `c835327` — `fix(mobile): use server Coach profiles and persist avatar changes reliably`.
- Commit này được cherry-pick từ `6cf45d2`; đã đối chiếu cây source sau chuyển nhánh giống hệt bản đã test. Hash đổi vì parent đổi sang squash commit trên develop.
- **Nhánh fix chưa push, chưa mở PR, chưa merge lại develop và chưa deploy.** Kiểm tra `git ls-remote --heads origin fix/mobile/coach-online-followups` không trả về nhánh.
- APK đang cài trên emulator dùng source tương đương commit sửa này; không suy ra rằng GitHub hoặc bản build của người khác đã có hai bản sửa.
- API test: `https://metagym-api.onrender.com/api/v1`.
- Web Admin test: `https://metagym-admin.pages.dev`.
- Giữ hướng triển khai test qua develop; không chuyển sang main.

## 2. Hai lỗi đã sửa

### ONL-01: Hồ sơ Coach có nội dung mẫu không đúng server

Đã bỏ các giá trị tiểu sử/chuyên môn/chứng chỉ/kinh nghiệm mẫu ở trạng thái online, đồng bộ cả null/chuỗi rỗng từ server và bỏ nhãn xác thực vô điều kiện. Coach mới không còn tự xuất hiện thông tin nghề nghiệp chưa khai báo.

### ONL-02: Avatar báo thành công dù chưa lưu được

Đã xử lý xung đột giữa refresh hồ sơ khi quay về từ native picker và thao tác upload. UI chỉ đổi ảnh/báo thành công sau khi server thành công; lỗi upload/xóa giữ ảnh cũ. Ghi cache thực hiện sau lưu server và không làm hỏng kết quả remote.

File chính:

- `mobile-app/lib/features/profile/presentation/profile_controller.dart`
- `mobile-app/lib/features/profile/presentation/profile_page.dart`
- `mobile-app/lib/features/profile/presentation/widgets/profile_secondary_pages.dart`
- Regression: `mobile-app/test/features/profile/profile_online_regression_test.dart`

Kiểm chứng trước khi chuyển nhánh: Flutter 496/496 pass; analyze 0 error, 0 warning, 12 info tồn tại; APK debug online/demo=false build và cài thành công. Upload bằng picker Android thật trên emulator được API độc lập xác nhận và giữ sau khởi động lại. Không chạy lại toàn bộ suite chỉ vì chuyển nhánh/cập nhật tài liệu.

## 3. Công việc còn lại — ba lỗi chưa sửa

### ONL-03 / P2: Thực đơn Member hiển thị cả nội dung serialize

- File: `mobile-app/lib/features/training/presentation/member_coach_nutrition_page.dart:361`.
- Hiện tại hero lấy `plan['content']` làm ghi chú, chứa cả marker `[NGUYÊN TẮC ĂN UỐNG]`, `[CHI TIẾT THỰC ĐƠN]` và danh sách 7 ngày.
- Tái hiện: Member chính → thực đơn Coach → mở `TEST_0112_UI_Coach_Nutrition` (28 món / 7 ngày). Thẻ đầu quá dài trước lịch và danh sách có cấu trúc.
- API đã trả `notes` và `items`; đây là lỗi trình bày, không phải mất đồng bộ.
- Hướng sửa: dùng ghi chú có cấu trúc cho hero, xử lý fallback legacy rõ ràng; không lặp toàn bộ danh sách món vào phần ghi chú.
- Nghiệm thu: structured plan không lộ marker/nội dung lặp, vẫn xem đủ 7 ngày/28 món, notes rỗng không tạo thẻ rỗng; legacy plan vẫn đọc được.
- Test liên quan: `test/features/training/member_coach_nutrition_page_test.dart`, `member_nutrition_page_test.dart`, `coach_nutrition_page_test.dart`.
- Evidence: `183-member-nutrition-loaded.png` trong thư mục private ở mục 7.

### ONL-04 / P2: Validation form không khớp contract giáo trình

- File: `mobile-app/lib/features/training/presentation/coach_plan_form_page.dart:121`, `:125`, `:151`.
- Backend: `backend/src/modules/training/training.routes.js:33`.
- API chấp nhận ngày không có scheduledDate, exercises rỗng, meals tùy chọn; editor lại buộc đủ cả ba.
- Tái hiện: tạo giáo trình hợp lệ qua API có ngày nghỉ/thiếu ngày cụ thể/không có bữa ăn, rồi Coach mở sửa tiêu đề và lưu. Form chặn lưu.
- Fixture hiện giữ cho Member chính đã được hoàn thiện để test luồng bình thường; cần tạo lại fixture thưa riêng khi tái hiện lỗi này.
- Hướng sửa: đối chiếu yêu cầu nghiệp vụ và thống nhất form với API; không tự siết backend làm hỏng dữ liệu cũ. Phần kiểm tra trùng ngày hiện dùng `scheduledDate!`, phải điều chỉnh cùng khi cho phép ngày null.
- Nghiệm thu: sửa được bản ghi API-valid; ngày nghỉ không bị buộc thêm bài/bữa giả; vẫn chặn số hiệp/thời lượng không hợp lệ và ngày trùng theo quy tắc sản phẩm.
- Test liên quan: `test/features/training/coach_plan_publication_test.dart`; bổ sung regression đúng ca API-valid trước khi sửa.
- Evidence: captures 156–160.

### ONL-05 / P2: Home Member hiển thị số liệu cố định ở chế độ online

- File: `mobile-app/lib/features/member/presentation/member_dashboard_view.dart`.
- Các vị trí hiện tại: `1848` đạm 140/160g, `1869` 85%, `1883` progress 0.85, `1947` 3/7, `1985` chuỗi 5 ngày.
- Tái hiện: Member mới không có journal tương ứng vẫn thấy các giá trị trên.
- Hướng sửa: truy nguồn dữ liệu/thống kê hiện có và liên kết theo đúng ngữ nghĩa từng chỉ số. Nếu chưa có dữ liệu/API phù hợp, hiển thị empty state trung thực; không dựng tỷ lệ hoặc chuỗi ngày giả. Chỉ thêm endpoint nếu đã xác định thực sự thiếu dữ liệu.
- Nghiệm thu: tài khoản chưa có nhật ký không xuất hiện thành tích giả; dữ liệu mới cập nhật đúng; trạng thái loading/error không giữ số mẫu; không hồi quy ở Member có lịch sử.

## 4. Thứ tự thực hiện đề nghị

1. Nhận nhánh fix và đọc `CONTRIBUTING.md`, design spec, `DESIGN.md` cùng brief trang liên quan. Giữ phong cách đã duyệt, không redesign ngoài phạm vi.
2. Xác nhận hai sửa hồ sơ/avatar đã có trong source; không viết lại hoặc làm mất regression.
3. Sửa ONL-03 riêng một commit, test structured/legacy/empty; kiểm tra emulator.
4. Sửa ONL-04 riêng một commit, thêm regression contract trước; kiểm tra các ca null/rest/no-meal và form đầy đủ.
5. Sửa ONL-05 riêng một commit sau khi truy nguồn dữ liệu; thêm test empty/data/error và kiểm tra Member mới.
6. Chạy focused tests, `flutter analyze --no-fatal-infos`, toàn bộ `flutter test`; build APK online/demo=false và kiểm tra lại Coach–Member.
7. Bàn giao diff, kết quả thực chạy và giới hạn cho review. Push nhánh fix, mở PR vào develop; không push thẳng develop/main. Không bật mock payment toàn cục để vượt test.

Lệnh nhận source trên máy khác **chỉ chạy được sau khi chủ repository push nhánh fix**:

```powershell
git fetch origin --prune
git switch --track origin/fix/mobile/coach-online-followups
cd mobile-app
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Trên máy đang có nhánh này chỉ dùng `git switch fix/mobile/coach-online-followups`; kiểm tra file local trước khi chuyển. Các line number ở trên là mốc hiện tại, có thể đổi sau khi sửa.

## 5. Kết quả test online đã xác nhận

- Coach sửa giáo trình/thực đơn trên emulator, Member nhận đúng dữ liệu; ngày nghỉ chặn booking.
- Đặt, đổi, hủy lịch sớm; duplicate slot, phân quyền, chặn COMPLETE/NO_SHOW trước giờ.
- COMPLETE, NO_SHOW, hủy sát giờ trừ đúng một buổi và không trừ lại khi replay.
- Admin chuyển Coach giữ 28 buổi và ngày hết hạn; hủy lịch tương lai, thu hồi quyền Coach cũ.
- Chấm dứt: tạo, rút, đối phương chấp nhận/từ chối, Admin duyệt/bác; ca 72 giờ chuyển tranh chấp.
- Khóa Coach làm pause/freeze PT, Gym giữ nguyên; mở khóa cùng ngày phục hồi đúng.
- Hoàn mô phỏng 29/30 của gói 6.200.000đ = 5.993.000đ, ledger/thông báo/API khớp; mở khóa sau hoàn không hồi sinh gói.
- Consent outcome không ảnh: ẩn trước đồng ý, ẩn/hiện tên theo quyền, rút consent xóa khỏi gallery.

Chi tiết từng ca, status code, cách dùng fixture và giới hạn: `tasks/coach-online-acceptance-2026-12-01.md`. Không diễn giải kết quả này thành xác nhận 100% production.

## 6. Tài khoản và trạng thái cuối

| Vai trò | Email | Trạng thái |
|---|---|---|
| Coach chính | `coach@gmail.com` | ACTIVE, 1/8 học viên, emulator đang đăng nhập tài khoản này lúc kết thúc test |
| Member chính | `member.coach.test.0112@example.com` | Gym ACTIVE; ADVANCED ACTIVE 30/30, cùng Coach chính; có giáo trình/thực đơn test |
| Coach phụ | `coach.lifecycle.0112@example.com` | ACTIVE, đã mở khóa, 0 học viên |
| Member lifecycle | `member.coach.lifecycle.0112@example.com` | Gym ACTIVE; PT ENDED, không còn quan hệ active |
| Member refund | `member.coach.refund.0112@example.com` | Gym ACTIVE; PT ENDED sau hoàn mô phỏng |

Mật khẩu trao đổi riêng với chủ dự án; không đưa token/mật khẩu vào Git. Không dùng Member chính cho các ca kết thúc/hoàn tiền phá hủy trạng thái; tạo fixture riêng có audit rõ ràng. Gói test được tạo bằng fixture có đánh dấu, không chứng minh checkout/cổng thanh toán hoạt động.

## 7. Giới hạn còn lại

- LiveKit hai thiết bị, AI thật và FCM thiết bị vật lý đang được chủ dự án hoãn.
- Chưa chứng nhận: thanh toán/hoàn tiền thật, cộng bù đóng băng nhiều ngày, ảnh outcome và quyền truy cập ảnh, trừ buổi khi đổi lịch sát giờ.
- Ca 72 giờ dùng timestamp fixture cho duy nhất yêu cầu test; không đợi đủ 72 giờ thực, không đổi clock.
- WAIT đã thao tác UI nhưng chưa assert độc lập việc lưu lựa chọn; REFUND được đối chiếu ledger/thông báo/API.
- Admin Create Member hiện còn thông báo placeholder chưa liên kết API; Create Coach qua UI đã chạy được. Đây là việc riêng, không tự đưa vào ba lỗi mobile.
- Copy đổi lịch còn nhắc chọn nhiều ngày dù chỉ đổi một slot: lỗi nhỏ, chưa sửa.
- Evidence private: `C:/Users/thong/AppData/Local/MetaGym/online-coach-test-20261201/`. Thư mục có session/token; chỉ gửi ảnh/log đã rà soát, **không commit hoặc chia sẻ nguyên thư mục**.

## 8. File local và dọn nhánh

Các file local giữ nguyên khi chuyển nhánh: `.gitkeep` video, `tasks/plan.md`, `tasks/todo.md`, evidence auth, `google-services.json`, các báo cáo chưa commit. Không dùng `git add .`; chỉ stage file của task đang làm. `google-services.json` phải cấp riêng cho máy cần build nếu cấu hình build yêu cầu.

Đã xóa 4 nhánh local có PR của `Thongcao2k5` đã merge: coach-experience, home-news-api-preload, notifications-v2-sync, sync-home-membership-plan-cards. Không xóa remote hoặc nhánh chưa rõ người tạo.

Giữ worktree `F:/MetaGym-coach-integration` trên `feature/mobile/coach-integration` làm tham chiếu; không làm task mới tại đó. Các commit lịch sử integration đã được tích hợp qua chuỗi công việc trước PR #45; không merge nhánh cũ thêm lần nữa chỉ vì Git báo ahead sau squash.

Có safety stash local `safety: preserve local files before Coach follow-up branch cleanup 2026-12-01`. Toàn bộ file đã được khôi phục và kiểm tra hash byte khớp ban đầu, kể cả line ending. Stash chỉ là bản dự phòng, không apply lại lên working tree hiện tại. Không push stash/backup ra remote.
