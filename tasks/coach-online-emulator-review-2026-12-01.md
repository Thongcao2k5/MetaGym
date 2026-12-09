# Coach online — emulator / Member / Admin, 01/12/2026

**Kết luận: chưa nghiệm thu toàn bộ luồng.** Các tương tác online đã chạy bên
dưới đạt, nhưng có hai lỗi hồ sơ được tái hiện và các luồng PT sau thanh toán
chưa có dữ liệu/tài khoản phù hợp để thực hiện.

## Môi trường và phạm vi

- Backend Render và Cloudflare develop: commit `43548b3` (PR #45 đã merge).
- APK debug build từ tree tương đương commit deploy; `APP_ENV=production`,
  `API_BASE_URL=https://metagym-api.onrender.com/api/v1`, `ENABLE_LOCAL_DEMO=false`.
  Build/install exit 0. Build có cảnh báo KGP của flutter_webrtc/livekit_client.
- Emulator Pixel_6_Pro `emulator-5554`, thao tác bằng ADB theo yêu cầu trước đó.
- Admin: dùng phiên Web Admin đã được chủ dự án đăng nhập, thao tác qua UI.
- Đã tạo Coach Test `coach@gmail.com` qua Web Admin theo yêu cầu tài khoản trước
  đó; đăng nhập API và emulator đúng role COACH. Không ghi mật khẩu vào báo cáo.
- Member: tài khoản của chủ dự án được cung cấp, hiện không có Gym/PT/quan hệ
  Coach. Không tự gán thông tin sức khỏe hoặc ghi nhận thanh toán giả.
- Ảnh test là logo có sẵn trong source, không dùng ảnh cá nhân của người dùng.

## Kết quả thực tế

| Luồng | Kết quả / bằng chứng |
| --- | --- |
| Admin tạo Coach → đăng nhập app | Đạt: UI tạo thành công, API login 200 COACH, Home đúng Coach Test |
| Home / roster / giáo án / dinh dưỡng chưa có học viên | Hiển thị trạng thái trống đúng; không coi đây là nghiệm thu tạo/xuất bản giáo án hoặc thực đơn |
| Phiên sau cold restart | Đạt: khôi phục vai trò Coach và lịch server; không về Member |
| Coach lưu lịch tuần | Đạt: emulator lưu T2–T7, 06:00/07:30/09:00/10:30; API xác nhận 6 ngày × 4 ca |
| Coach → Admin lịch tuần | Đạt: Admin lọc Coach Test thấy 24 ca, rảnh 24/24 |
| Coach → Member lịch tuần | Đạt: API dùng token Member đọc lịch được; emulator Member thấy Coach Test và lịch cố định |
| Chặn/mở lại một ca | Đạt: chặn 02/12 06:00–07:30 trên emulator; Admin thấy 23/24 ca rảnh và 1 ca chặn; đã mở lại, app xác nhận 0 ca chặn |
| Admin khóa Coach | Đạt: preview 0 học viên bị ảnh hưởng; token cũ 401 UNAUTHORIZED, login 403 ACCOUNT_DISABLED; emulator về login |
| Admin mở Coach | Đạt: mở lại qua UI, đăng nhập API/app 200; tài khoản cuối cùng ACTIVE |
| Thông báo khóa/mở và đánh dấu đọc | Đạt: hai thông báo hiện trên emulator, Đọc tất cả chuyển 2 → 0 |
| Member khám phá Coach / xem gói | Đạt: thấy Coach Test, 3 gói server; hồ sơ công khai không hiển thị bằng cấp/bio khi API rỗng |
| Điều kiện mua PT khi chưa có Gym | Đạt: cảnh báo thiếu thể trạng/Gym; CTA Cần gói Gym hiệu lực không cho thanh toán, server quote eligible=false |
| Member → Coach chat tư vấn | Đạt trên emulator: gửi TEST_20261201_Member_to_Coach, phía Coach thấy unread=1 và đúng nội dung |
| Coach → Member chat trả lời | Đạt trên emulator: gửi TEST_20261201_Coach_reply_OK; token Member đọc được, unread=1 |
| Gửi ảnh qua Storage online | Đạt: chọn logo trong Android picker, gửi từ Coach; ảnh render trong chat, Member đọc 3 messages gồm 1 IMAGE; access-url 200, tải ảnh ký hạn 200 image/jpeg 4683 bytes |
| Bảo vệ ảnh chat | URL ảnh thiếu access token trả 404; người tham gia lấy signed URL và tải được |
| Coach mở hồ sơ Member chưa phụ trách | Đạt: app báo Không tìm thấy Member đang phụ trách, không lộ dữ liệu riêng tư |
| Quyền API | 8/8 ca trong rbac-results.json đạt: Member không đọc roster/Coach sessions; Coach không đọc admin/users hoặc Loyalty Member; Member chưa phụ trách trả 404 |
| Admin xem Member | Đạt qua drawer thực tế: chỉ thông tin vận hành, Gym, quan hệ, lịch sử quản trị; không có các trường sức khỏe đã thống nhất ẩn |
| Hồ sơ chuyên môn mới | **Lỗi ONL-01** |
| Đổi avatar qua UI | **Lỗi ONL-02**; API upload và public image download riêng hoạt động |

## ONL-01 — [P1] Hồ sơ Coach mới tự điền bằng cấp/bio mẫu và huy hiệu xác thực

Tái hiện: tạo Coach mới qua Admin → login app → Hồ sơ → Cá nhân & chuyên môn →
Chuyên môn, Bằng cấp & Liên hệ. API `/users/me` và `/coaches/:id` trả
`biography=null`, `qualifications=null`, `specialties=[]`, `experienceYears=0`.
Màn sửa lại hiện bio Hypertrophy, 3 chuyên môn, CPT NASM và huy hiệu Đã xác thực.

- `mobile-app/lib/features/profile/presentation/profile_page.dart:104`–110
  khởi tạo dữ liệu ví dụ. `_applyUser` từ dòng 398 chỉ thay thế bio/bằng cấp
  không rỗng và specialties không rỗng, nên không xóa giá trị mẫu.
- `mobile-app/lib/features/profile/presentation/widgets/profile_secondary_pages.dart:281`
  hiển thị huy hiệu Đã xác thực cố định.
- Callback lưu trong profile_page.dart từ dòng 1360 gửi các trường này về
  server: có nguy cơ biến dữ liệu ví dụ thành hồ sơ công khai khi người dùng
  chỉ muốn sửa/lưu thông tin khác. **Không bấm lưu các giá trị mẫu trong test.**
- Cần khởi tạo rỗng, áp dụng cả null/empty của server và chỉ hiển thị xác thực
  khi có contract server tương ứng; thêm regression cho Coach mới và clear field.

## ONL-02 — [P2] Đổi avatar báo thành công khi server chưa lưu

Tái hiện: Hồ sơ Coach → ảnh đại diện → thư viện → quyền chỉ một ảnh → chọn logo.
App hiện ảnh local và toast Đã cập nhật ảnh đại diện. GET `/users/me` độc lập
sau đó, lặp lại kiểm tra, vẫn có avatarMediaId/avatarUrl=null.

- Upload trực tiếp cùng ảnh tới `/users/me/avatar` đạt 200 và lưu avatar.
  Sau đó gỡ ảnh bằng UI đạt, API xác nhận null. Replay đúng bytes lấy từ
  cache `scaled_302.png` (thực tế magic JPEG) cũng đạt 200. Vì vậy chưa có
  bằng chứng lỗi MIME hoặc lỗi Storage; không quy kết các nguyên nhân đó.
- profile_page.dart `_saveAvatarToStorage` từ dòng 236 gộp file cache và upload,
  nuốt exception; bỏ qua bool từ `ProfileController.uploadAvatar` (dòng 259).
  `_handleQuickAvatarAction` vẫn báo thành công tại dòng 338. Controller có thể
  trả false khi busy/ApiException; nhánh này không được phản ánh ra UI.
- Đã xác minh lỗi quan sát được; nguyên nhân cụ thể của lần upload UI cần thêm
  instrumentation cho cache/network/controller. Hướng sửa: chỉ báo thành công
  sau backend xác nhận; cache best effort không chặn upload; báo lỗi/rollback UI
  khi lưu thất bại. Regression cần bao phủ lỗi IO, busy, lỗi API và reload.
- Trạng thái cuối: avatar logo đã lưu bằng API để kiểm chứng, public URL 200
  image/webp; API chuyên môn vẫn rỗng, không lưu nội dung mẫu ONL-01.

## Chưa chạy được / không gắn nhãn pass

Cần cặp Coach–Member test có Gym + entitlement PT + quan hệ phù hợp để chạy
**đặt/hủy/đổi lịch, check-in/hoàn tất buổi và trừ buổi, giáo án V2, thực đơn
7 ngày, kết quả/consent, kết thúc sớm/tranh chấp/chuyển Coach/hoàn mô phỏng**.
Các ca khóa/mở đã chạy không có học viên, nên chưa nghiệm thu đóng băng/khôi
phục entitlement hoặc bù ngày trong tương tác online lần này.

Đã hỏi thông tin cặp tài khoản test này; chưa nhận được khi lập biên bản.
Không thay thế bằng test cũ/local và không bật mock payment trên production.
LiveKit hai thiết bị, AI thật và FCM trên thiết bị thật tiếp tục hoãn theo
yêu cầu trước đó. In-app notifications đã được kiểm tra, không đồng nghĩa
đã kiểm chứng FCM đến thiết bị.

## Dữ liệu còn lại sau test

- Coach Test ACTIVE, lịch 6 ngày/tuần và avatar logo test để chủ dự án dùng tiếp.
- Ca chặn test đã mở lại. Không còn để Coach ở trạng thái khóa.
- Cuộc trò chuyện Member–Coach có 2 tin nhắn TEST và 1 ảnh logo test.
- Không sửa tài khoản/quan hệ của các học viên hoặc Coach khác, không thay
  password/reset credential, không tạo thanh toán và không deploy thay đổi code.
- Source app/backend không chỉnh sửa trong lượt kiểm thử này.

## Bằng chứng riêng ngoài Git

`C:/Users/thong/AppData/Local/MetaGym/online-coach-test-20261201/`
chứa UI XML/PNG, JSON xác minh và session test riêng; không commit thư mục này.
Các file tiêu biểu: 20-professional-edit.png; 12-schedule-save-result.png;
13-admin-lock-session.png; 35-notifications.png; 47-member-sees-weekly-schedule.png;
50-offers-eligibility-guard.png; 69-coach-reply-sent.png; 80-photo-final.png;
91-avatar-uploading.png; coach-after-avatar.json; avatar-picked-bytes-replay.json;
rbac-results.json; final-account-state.json. APK/build log cũng giữ ngoài Git.
