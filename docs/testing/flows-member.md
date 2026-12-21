# Danh mục toàn bộ luồng nghiệp vụ Member (`MEM-001` – `MEM-027`)

- **Repository:** `MetaGym-cleanup` (nhánh `codex/develop-cleanup`, nền `5d0e8bbf6d2588a69b71610cbb85bf46dd298304`)
- **Phạm vi vai trò:** Chỉ gồm **Admin, Coach, Member** (tài liệu này đặc tả toàn bộ luồng **Member** và đánh dấu rõ phần dùng chung cho `8E2 Coach` và `8E3 Admin`).
- **Tài liệu nguồn đối chiếu:** `mobile-app/lib/app/app_router.dart`, `mobile-app/lib/app/feature_navigation.dart`, `mobile-app/lib/features/**`, `backend/src/app.js`, các tệp route `backend/src/modules/**`, `backend/src/routes/**`, cùng bằng chứng kiểm thử vòng **8D2** và cập nhật MEM-010 vòng **11**.

## 1. Quy ước đọc tài liệu & tách bạch số liệu

### 1.1. Tách số luồng khỏi số test case
- Tài liệu quản lý **27 luồng nghiệp vụ độc lập (`MEM-001` → `MEM-027`)**.
- Mỗi `MEM-xxx` đại diện cho **một năng lực nghiệp vụ duy nhất** của Member; không đếm trùng khi một luồng mở qua nhiều entry point (ví dụ tab bottom nav, shortcut trang chủ, deep-link thông báo).
- **Số test case tự động (Flutter/Backend)** không được cộng vào tổng số luồng. Mỗi luồng ghi riêng bằng chứng kiểm thử tương ứng.

### 1.2. Phân biệt mức bằng chứng (Mock/Fake vs Kiểm thử thật)

| Ký hiệu mức bằng chứng | Ý nghĩa | Có thay thế kiểm thử thật? |
|---|---|---|
| `Mock/Fake` | Unit/widget test Flutter (`mobile-app/test/...`) hoặc unit test backend dùng dữ liệu giả cục bộ. | **Không** |
| `PG QA` | Integration test backend chạy trên PostgreSQL `gym_tests` cô lập sạch (`423/424`, 7A). | **Một phần** (chỉ DB + API cục bộ, không qua dịch vụ ngoài) |
| `QA cục bộ` | Đã chạy thực tế trên môi trường QA ổ `F:` (`gym_qa`, API cục bộ, APK emulator — Vòng 2, 3, 5). | **Một phần** (chưa có staging HTTPS / dịch vụ ngoài / thiết bị vật lý) |
| `Tích hợp thật` | Staging HTTPS, AI provider thật, Supabase Realtime/Storage thật, Payment Sandbox thật, LiveKit/FCM/Face ID thật trên thiết bị vật lý. | **Có** (tiêu chí đóng chính thức các mục `AG-*` bị chặn) |

### 1.3. Quy ước trạng thái luồng

| Trạng thái | Ý nghĩa |
|---|---|
| `Đạt (QA cục bộ)` | Đã kiểm chứng trên API/QA cục bộ và/hoặc PG QA, không còn phụ thuộc dịch vụ ngoài bắt buộc. |
| `Đạt một phần (Chặn tích hợp thật)` | Đã có bằng chứng `Mock/Fake` và/hoặc `PG QA` / `QA cục bộ`, nhưng vẫn bị chặn ở dịch vụ ngoài, sandbox, staging hoặc thiết bị vật lý. |
| `Chỉ có Mock/PG cục bộ` | Đã có kiểm thử tự động cục bộ (`Mock/Fake` hoặc `PG QA`), chưa kiểm chứng runtime đầy đủ trên thiết bị/môi trường QA thật. |
| `Chặn (Thiếu hạ tầng)` | Chưa thể kiểm chứng luồng đầu–cuối do thiếu khóa/dịch vụ ngoài hoặc thiết bị vật lý (theo báo cáo QA ngoài Git: `round8/8B`). |

## 2. Ghi nhận từ vòng 8D2 và kết quả kiểm tra lại vòng 11

1. **Lỗi đã thấy ở 8D2 — Mất thông báo lỗi xác minh thanh toán khi quay lại ứng dụng (`MEM-010`):**
   - Vị trí: `mobile-app/lib/features/membership/presentation/membership_page.dart` (`initState()`).
   - Hành vi trước vòng 11: Khi app mở `MembershipPage(paymentReturnId: ..., paymentReturnMethod: ...)` và `controller.resumeOnlinePayment(...)` thất bại (`ApiException`), nhánh fallback gọi tiếp `controller.load()`. Nếu `load()` thành công, `controller.errorMessage` bị đặt lại thành `null`, làm mất thông báo lỗi xác minh giao dịch trước đó và không mở màn kết quả.
   - Bằng chứng: `mobile-app/test/features/membership/payment_status_return_regression_test.dart`, báo cáo QA ngoài Git: `round8/8D2`.
   - Trạng thái: **Đã sửa và kiểm thử cục bộ ở vòng 11.** Thẻ lỗi xác minh vẫn hiện sau khi tải lại danh sách. Nút thử lại dùng đúng giao dịch và phương thức. Lỗi tải danh sách được hiển thị riêng. Khi đổi tài khoản, ứng dụng xóa lỗi của phiên cũ.
2. **Ghi nhận hành vi ở 8D2 — Nhãn `'EXPIRED'` trong `Payment.statusLabel` (`MEM-010` / `MEM-011`):**
   - Vị trí: `mobile-app/lib/features/membership/domain/membership_models.dart`.
   - Hành vi thực tế: `switch` chỉ ánh xạ `PENDING`, `SUCCESS`, `FAILED`, `CANCELLED` (khớp với enum bảng `payments` backend hiện tại). Nếu máy chủ trả `EXPIRED`, UI sẽ hiển thị chuỗi thô `'EXPIRED'`.
   - Bằng chứng: `mobile-app/test/features/membership/payment_status_return_regression_test.dart`, báo cáo QA ngoài Git: `round8/8D2`.
   - Trạng thái: **Ghi nhận, chưa sửa sản phẩm**.

## 3. Bảng tổng hợp 27 luồng nghiệp vụ Member (`MEM-001` – `MEM-027`)

| ID | Nhóm | Tên luồng | Ưu tiên | Route Flutter | Mã dùng chung | Trạng thái |
|---|---|---|---|---|---|---|
| **MEM-001** | Auth | Đăng ký tài khoản Member & điều khoản | P0 | `/register`, `/terms`, `/privacy-policy` | `SHARED-AUTH` | Chỉ có Mock/PG cục bộ |
| **MEM-002** | Auth | Đăng nhập, khôi phục phiên, đăng xuất & chặn vai trò/Workbench | P0 | `/login`, `/loading`, `/member/test-flows` | `SHARED-AUTH` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-003** | Auth | Quên mật khẩu & đặt lại mật khẩu | P1 | `/forgot-password` | `SHARED-AUTH` | Chỉ có Mock/PG cục bộ |
| **MEM-004** | Tài khoản | Hồ sơ cá nhân, đổi mật khẩu, ảnh đại diện & giao diện | P1 | `/profile` | `SHARED-PROFILE` | Chỉ có Mock/PG cục bộ |
| **MEM-005** | Tài khoản | Cài đặt & đăng ký Face ID | P1 | *(sub-page từ `/profile`, `/member`, checkout)* | `SHARED-ADMIN-REF` | Chặn (Thiếu hạ tầng) |
| **MEM-006** | Tổng quan | Trang chủ Member (Dashboard & Tin tức) | P1 | `/member` | `Riêng Member` | Chỉ có Mock/PG cục bộ |
| **MEM-007** | Khám phá | Phòng gym, thiết bị & thư viện bài tập | P1 | `/member/features/gym` | `SHARED-CATALOG` | Chỉ có Mock/PG cục bộ |
| **MEM-008** | Thông báo | Trung tâm thông báo, tùy chọn & điều hướng deep-link | P1 | *(drawer/modal + sub-page + FCM)* | `SHARED-NOTIF` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-009** | Gói tập | Xem gói tập Gym, thẻ NFC & trạng thái hội viên | P0 | `/member/features/membership` | `SHARED-ADMIN-REF` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-010** | Thanh toán | Mua/gia hạn gói tập, VietQR/online, app-return & đối soát | P0 | `/member/features/membership` | `SHARED-ADMIN-REF` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-011** | Thanh toán | Lịch sử thanh toán & chi tiết giao dịch | P1 | `/member/features/payments` | `SHARED-ADMIN-REF` | Chỉ có Mock/PG cục bộ |
| **MEM-012** | Gói tập | Điểm thưởng Meta Points, đổi quà & áp dụng voucher | P1 | `/member/features/loyalty/rewards`, `/member/features/loyalty/my-rewards`, `/member/features/loyalty/history` | `SHARED-ADMIN-REF` | Chỉ có Mock/PG cục bộ |
| **MEM-013** | Coach | Khám phá Coach, xem hồ sơ, gói PT & giữ chỗ/mua gói Coach | P0 | `/member/features/coaching` | `SHARED-COACHING` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-014** | Coach | Khai báo sức khỏe & theo dõi Coach của tôi / yêu cầu ghép Coach | P1 | `/member/features/my-coach` | `SHARED-COACHING` | Chỉ có Mock/PG cục bộ |
| **MEM-015** | Coach | Kết thúc sớm, khóa Coach & đồng ý chia sẻ thành tựu (Outcome) | P1 | `/member/features/my-coach` *(sub-page)* | `SHARED-COACHING` | Chỉ có Mock/PG cục bộ |
| **MEM-016** | Lịch tập | Đặt lịch tập 1:1 với Coach, dời lịch, hủy & lịch sử buổi | P0 | `/member/features/sessions` | `SHARED-BOOKINGS` | Đạt (QA cục bộ) |
| **MEM-017** | Tập luyện | Xem giáo án tập luyện tuần do Coach xuất bản | P0 | `/member/features/training` | `SHARED-WEEKLY-PLANS` | Đạt (QA cục bộ) |
| **MEM-018** | Tập luyện | Tự lập lịch tập cá nhân (Self-training) | P2 | `/member/features/training` *(hub sub-page)* | `Riêng Member` | Chỉ có Mock/PG cục bộ |
| **MEM-019** | Tập luyện | Điểm danh phòng gym (check-in thường & Face check-in) | P1 | `/member/features/training` *(hub sub-page)* | `SHARED-ADMIN-REF` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-020** | Dinh dưỡng | Xem thực đơn dinh dưỡng tuần & ghi nhật ký ăn uống | P0 | `/member/features/nutrition` | `SHARED-WEEKLY-PLANS` | Đạt (QA cục bộ) |
| **MEM-021** | Tiến độ | Tổng quan tiến độ & bình luận phản hồi | P1 | `/member/features/progress` | `SHARED-PROGRESS` | Chỉ có Mock/PG cục bộ |
| **MEM-022** | Tiến độ | Nhật ký cá nhân riêng tư (Private Journal) | P1 | `/member/features/workouts` | `SHARED-ADMIN-REF` | Chỉ có Mock/PG cục bộ |
| **MEM-023** | Tiến độ | Số đo cơ thể & biểu đồ theo dõi | P1 | `/member/features/measurements` | `SHARED-PROGRESS` | Chỉ có Mock/PG cục bộ |
| **MEM-024** | Tiến độ | Ảnh tiến trình (tải lên / xem / xóa) | P1 | `/member/features/photos` | `SHARED-PROGRESS` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-025** | Liên lạc | Nhắn tin 1:1 với Coach (Realtime, đính kèm ảnh, đã đọc) | P0 | `/member/features/messages` | `SHARED-MESSAGING` | Đạt một phần (Chặn tích hợp thật) |
| **MEM-026** | Liên lạc | Cuộc gọi thoại/video với Coach (LiveKit) | P2 | `/member/features/calls` | `SHARED-CALLS` | Chặn (Thiếu hạ tầng) |
| **MEM-027** | AI | Trợ lý AI cá nhân cho Member (hỏi đáp, nguồn web, nhập giáo án) | P1 | `/member/features/ai` | `SHARED-AI-CHAT` | Chặn (Thiếu hạ tầng) |

## 4. Chỉ mục phần dùng chung để `8E2 Coach` và `8E3 Admin` tham chiếu

| Mã dùng chung | Luồng Member liên quan | Tham chiếu phía `8E2 Coach` | Tham chiếu phía `8E3 Admin` |
|---|---|---|---|
| `SHARED-AUTH` | `MEM-001`, `MEM-002`, `MEM-003` | Đăng nhập, khôi phục phiên, đăng xuất, quên mật khẩu, chặn `/coach/test-flows` & cách ly khỏi `/member/*`. | Đăng nhập Admin Web, quản lý phiên, phân quyền chỉ Admin và audit đăng nhập. |
| `SHARED-PROFILE` | `MEM-004` | Dùng chung `ProfilePage` (`/profile`), đổi mật khẩu, ảnh đại diện, cài đặt theme và màn thông tin Coach riêng. | Quản trị cập nhật hồ sơ/khóa tài khoản phía Admin (`admin-users.routes.js`). |
| `SHARED-CATALOG` | `MEM-007` | Dùng chung `GymEquipmentPage` (`/coach/features/gym`). | CRUD thiết bị, bài tập, thông tin phòng gym, tin tức & ảnh media. |
| `SHARED-NOTIF` | `MEM-008` | Dùng chung `NotificationsController`, `NotificationRouter`, `FcmPushService` và `CoachNotificationsPage`. | Phát thông báo/chính sách hệ thống và theo dõi trạng thái vận hành. |
| `SHARED-COACHING` | `MEM-013`, `MEM-014`, `MEM-015` | Đối ứng: duyệt yêu cầu ghép Coach, xem hồ sơ sức khỏe, quản lý gói PT, kết thúc sớm, tạo outcome. | Đối ứng: quản trị quan hệ Coach–Member, chuyển Coach, sự cố và kiểm duyệt outcome công khai. |
| `SHARED-BOOKINGS` | `MEM-016` | Đối ứng: lịch làm việc (`work-slots`), chặn giờ (`blocks`), duyệt/hoàn thành/hủy buổi (`CoachSessionsPage`). | Đối ứng: giám sát lịch Coach (`coach-calendar.routes.js`) và xử lý sự cố buổi tập. |
| `SHARED-WEEKLY-PLANS` | `MEM-017`, `MEM-020` | Đối ứng: tạo/sửa/lưu nháp/xuất bản giáo án tập luyện & dinh dưỡng tuần (bao gồm Coach AI nháp). | Đối ứng: quản trị danh mục thực phẩm dinh dưỡng (`structured-nutrition.routes.js`) và kiểm tra RLS. |
| `SHARED-PROGRESS` | `MEM-021`, `MEM-023`, `MEM-024` | Đối ứng: xem tiến độ, số đo, ảnh tiến trình học viên được phân công và bình luận (`progress-comments`). | Không mở truy cập mặc định dữ liệu nhạy cảm nếu không thuộc nghiệp vụ hỗ trợ được phép. |
| `SHARED-MESSAGING` | `MEM-025` | Dùng chung `ConversationsPage`/`ChatDetailPage` (`/coach/features/messages`) và Supabase Realtime. | Kiểm chứng cô lập quyền riêng tư hội thoại (Admin không đọc nội dung chat riêng nếu trái chính sách). |
| `SHARED-CALLS` | `MEM-026` | Dùng chung `CallsPage`/`LiveCallPage` (`/coach/features/calls`) và token LiveKit. | Cấu hình dịch vụ/bảo mật LiveKit ở tầng vận hành (ngoài phạm vi CRUD thông thường). |
| `SHARED-AI-CHAT` | `MEM-027` | Dùng chung khung `AiConversationsPage`/`AiMessagesPage` (`/coach/features/ai`); tách riêng luồng nháp giáo án AI của Coach. | Quản trị hạn mức/cấu hình nhà cung cấp AI và giám sát lỗi. |
| `SHARED-ADMIN-REF` | `MEM-005`, `MEM-009`, `MEM-010`, `MEM-011`, `MEM-012`, `MEM-019`, `MEM-022` | Không áp dụng trực tiếp cho Coach (riêng `MEM-022` Coach bị chặn đọc). | Đối ứng chính: Face ID/Kiosk, CRUD gói tập & voucher/loyalty, đối soát/hoàn tiền thanh toán, lượt check-in, bất biến quyền riêng tư nhật ký cá nhân (`T18`). |

## 5. Đặc tả chi tiết 27 luồng nghiệp vụ Member

### MEM-001 · Đăng ký tài khoản Member & điều khoản
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-AUTH`
- **Route Flutter & màn hình:** `/register`, `/terms`, `/privacy-policy` · `mobile-app/lib/features/auth/presentation/register_page.dart`, `mobile-app/lib/features/legal/presentation/terms_of_service_page.dart`, `mobile-app/lib/features/legal/presentation/privacy_policy_page.dart`
- **API Backend:** `POST /api/v1/auth/registrations` (`backend/src/modules/auth/auth.routes.js`)
- **Điều kiện tiên quyết:** Người dùng chưa đăng nhập (`SessionStatus.unauthenticated`), có kết nối API.
- **Các bước thực hiện chính:**
  1. Từ `/login`, chuyển sang `/register`.
  2. Mở đọc `/terms` hoặc `/privacy-policy` (nếu cần), quay lại form.
  3. Nhập họ tên, email, mật khẩu hợp lệ và gửi đăng ký.
- **Kỳ vọng đạt:** Tạo tài khoản vai trò `MEMBER` thành công, lưu phiên và chuyển vào `/member`.
- **Biến thể lỗi / biên:** Email trùng (`409`), dữ liệu không hợp lệ (`422`), lỗi mạng/timeout, bấm gửi lặp, quay lại `/login` khi đang submit.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/auth/auth_ui_test.dart`, `mobile-app/test/features/auth/auth_controller_test.dart`
  - `PG QA`: `backend/test/registration.test.js`, `backend/test/api-journey.postgres.test.js`
  - `Tích hợp thật`: Chưa kiểm thử trên staging HTTPS + thiết bị vật lý.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần chạy đăng ký mới trên staging HTTPS/thiết bị thật (phụ thuộc `AG-01`).

### MEM-002 · Đăng nhập, khôi phục phiên, đăng xuất & chặn vai trò/Workbench
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-AUTH`
- **Route Flutter & màn hình:** `/login`, `/loading`, `/member/test-flows` · `mobile-app/lib/features/auth/presentation/login_page.dart`, `mobile-app/lib/features/public/presentation/app_loading_page.dart`, `mobile-app/lib/app/app_router.dart`
- **API Backend:** `POST /api/v1/auth/sessions`, `DELETE /api/v1/auth/sessions/current`, `GET /api/v1/users/me` (`backend/src/modules/auth/auth.routes.js`, `backend/src/modules/users/users.routes.js`)
- **Điều kiện tiên quyết:** Có tài khoản Member hợp lệ (không bị khóa).
- **Các bước thực hiện chính:**
  1. Nhập email/mật khẩu (tùy chọn Remember Me) và đăng nhập.
  2. Khởi động lại app để `/loading` khôi phục phiên từ token lưu trữ.
  3. Kiểm tra điều hướng bảo vệ: Member không vào được `/coach/*` hay `/admin`; ở bản `APP_ENV=production` kể cả khi bật `ENABLE_LOCAL_DEMO=true` thì `/member/test-flows` và `/coach/test-flows` đều chuyển hướng về `/member`.
  4. Đăng xuất và xác nhận xóa token/cache phiên.
- **Kỳ vọng đạt:** Member vào đúng `/member`, khôi phục phiên đúng tài khoản, đăng xuất sạch, không hiện demo/Workbench trong production.
- **Biến thể lỗi / biên:** Sai mật khẩu (`401` khác `sessionExpired`), quá giới hạn đăng nhập (`429`), timeout mạng, token hết hạn giữa chừng, truy cập chéo vai trò Coach/Admin, tài khoản bị khóa.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/core/config/workbench_router_guard_test.dart`, `mobile-app/test/core/config/dev_tools_test.dart`, `mobile-app/test/features/auth/session_controller_test.dart`, `mobile-app/test/features/auth/login_timeout_test.dart`
  - `PG QA`: `backend/test/session.postgres.test.js`, `backend/test/login-rate-limiter.test.js`
  - `QA cục bộ`: Đăng nhập APK QA sạch (Vòng 2/3), báo cáo QA ngoài Git: `round8/8A`
  - `Tích hợp thật`: Chưa chạy bản `APP_ENV=production` trỏ staging HTTPS trên thiết bị Android vật lý (`AG-01`, `AG-02`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Thiếu URL staging HTTPS, tài khoản staging và thiết bị Android thật (`AG-01`, `AG-02`).

### MEM-003 · Quên mật khẩu & đặt lại mật khẩu
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-AUTH`
- **Route Flutter & màn hình:** `/forgot-password` · `mobile-app/lib/features/profile/presentation/forgot_password_page.dart`
- **API Backend:** `POST /api/v1/password-reset-requests`, `POST /api/v1/password-reset-verifications`, `POST /api/v1/password-resets` (`backend/src/modules/auth/password-resets.routes.js`)
- **Điều kiện tiên quyết:** Người dùng chưa đăng nhập, truy cập từ `/login`.
- **Các bước thực hiện chính:**
  1. Nhập email yêu cầu mã đặt lại mật khẩu.
  2. Nhập mã xác minh nhận được.
  3. Đặt mật khẩu mới và quay lại `/login` đăng nhập.
- **Kỳ vọng đạt:** Mã xác minh hợp lệ cho phép đổi mật khẩu mới; đăng nhập bằng mật khẩu cũ thất bại, mật khẩu mới thành công.
- **Biến thể lỗi / biên:** Email không tồn tại (không rò rỉ thông tin nhạy cảm), mã sai/hết hạn/đã dùng, mật khẩu mới yếu, gửi lại liên tục.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/profile/forgot_password_page_test.dart`, `mobile-app/test/features/profile/password_reset_controller_test.dart`
  - `PG QA`: `backend/test/password-resets.postgres.test.js`, `backend/test/password-reset-email.postgres.test.js`
  - `Tích hợp thật`: Chưa kiểm thử gửi/nhận email thật qua SMTP/provider bên ngoài.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần xác minh gửi email đặt lại mật khẩu thật trên môi trường staging.

### MEM-004 · Hồ sơ cá nhân, đổi mật khẩu, ảnh đại diện & giao diện
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-PROFILE`
- **Route Flutter & màn hình:** `/profile` · `mobile-app/lib/features/profile/presentation/profile_page.dart`, `mobile-app/lib/features/profile/presentation/widgets/personal_info_page.dart`, `mobile-app/lib/features/profile/presentation/widgets/training_profile_page.dart`, `mobile-app/lib/features/profile/presentation/widgets/profile_secondary_pages.dart`
- **API Backend:** `GET/PATCH /api/v1/users/me`, `POST/DELETE /api/v1/users/me/avatar`, `POST /api/v1/users/me/password` (`backend/src/modules/users/users.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở tab Hồ sơ (`/profile`).
  2. Cập nhật thông tin cá nhân / hồ sơ tập luyện và lưu.
  3. Đổi ảnh đại diện hoặc đổi mật khẩu tài khoản.
  4. Chuyển chế độ sáng/tối (Dark/Light) và mở các mục bảo mật/cài đặt.
- **Kỳ vọng đạt:** Dữ liệu lưu bền vững qua reload; đổi theme giữ nguyên trạng thái cục bộ; avatar mới hiển thị đúng.
- **Biến thể lỗi / biên:** Mật khẩu cũ sai, định dạng/dung lượng ảnh không hợp lệ, lỗi mạng khi lưu không làm mất dữ liệu form, dữ liệu offline dùng cache.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/profile/profile_controller_test.dart`, `mobile-app/test/features/profile/profile_online_regression_test.dart`, `mobile-app/test/features/profile/profile_preview_sync_test.dart`, `mobile-app/test/features/profile/profile_secondary_preview_sync_test.dart`, `mobile-app/test/core/theme/theme_mode_controller_test.dart`
  - `PG QA`: `backend/test/users.postgres.test.js`
  - `Tích hợp thật`: Chưa kiểm thử upload avatar thật lên Supabase Storage.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử upload ảnh avatar thật và lưu hồ sơ trên thiết bị thật.

### MEM-005 · Cài đặt & đăng ký Face ID
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-ADMIN-REF`
- **Route Flutter & màn hình:** *(sub-page từ `/profile`, dialog nhắc bắt buộc tại `/member` & checkout)* · `mobile-app/lib/features/face_id/presentation/face_id_settings_page.dart`, `mobile-app/lib/features/face_id/presentation/face_id_scan_page.dart`
- **API Backend:** `/api/v1/face-id/*` (`backend/src/modules/face-id/face-id.routes.js`)
- **Điều kiện tiên quyết:** Thiết bị Android hỗ trợ camera, server bật `ENABLE_FACE_ID` và cấu hình `FACE_ID_ENCRYPTION_KEY`; với đăng ký lần đầu sau mua gói, Member có thanh toán gói hợp lệ.
- **Các bước thực hiện chính:**
  1. Mở cài đặt Face ID hoặc đi từ màn nhắc đăng ký bắt buộc sau khi mua gói lần đầu.
  2. Chụp ảnh khuôn mặt gửi challenge/enrollment lên backend.
  3. Bật/tắt tùy chọn dùng Face ID khi xác nhận thanh toán hoặc đăng nhập.
- **Kỳ vọng đạt:** Trạng thái `enrolled` cập nhật từ server; khóa thao tác bắt buộc mở ra sau khi đăng ký thành công; cờ `enableFaceId: false` ở QA không gây lỗi màn hình chính.
- **Biến thể lỗi / biên:** Môi trường tắt Face ID (`enableFaceId: false`), thiếu quyền camera, khuôn mặt không đạt chất lượng/không khớp, mạng lỗi khi kiểm tra `status()`.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/face_id/face_id_api_test.dart`, `mobile-app/test/features/face_id/face_id_mandatory_flow_test.dart`, `mobile-app/test/features/face_id/face_id_scan_page_test.dart`
  - `PG QA`: `backend/test/face-id.test.js`, `backend/test/face-id.postgres.test.js`
  - `QA cục bộ`: Xác nhận `enableFaceId: false` (báo cáo QA ngoài Git: `round8/8B`).
  - `Tích hợp thật`: Chưa có thiết bị Android vật lý có camera và `FACE_ID_ENCRYPTION_KEY` thử (`AG-12`).
- **Trạng thái & khoảng trống:** **Chặn (Thiếu hạ tầng)** · Chờ thiết bị thật + key Face ID thử để kiểm thử (`AG-12`).

### MEM-006 · Trang chủ Member (Dashboard & Tin tức)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `Riêng Member`
- **Route Flutter & màn hình:** `/member` · `mobile-app/lib/features/member/presentation/member_home_page.dart`
- **API Backend:** `GET /api/v1/news`, `GET /api/v1/news/categories` (`backend/src/modules/communication/news.routes.js`), `GET /api/v1/membership-plans`, `GET /api/v1/memberships/me`
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Vào tab Trang chủ (`/member`).
  2. Xem tóm tắt gói tập, lịch/nhắc việc, lối tắt tính năng và danh sách tin tức/sự kiện phòng gym.
  3. Chuyển đổi qua lại 5 tab bottom nav (`Trang chủ · Tập luyện · AI · Tin nhắn · Hồ sơ`).
- **Kỳ vọng đạt:** Hiển thị đúng dữ liệu theo vai trò Member, không tràn layout màn hình nhỏ, quay lại tab Trang chủ tự làm mới danh sách gói âm thầm.
- **Biến thể lỗi / biên:** Mất mạng khi tải tin tức/gói (giữ cache cũ không văng app), không có gói đang hiệu lực (hiển thị trạng thái rỗng/CTA mua gói).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/member/member_home_widgets_test.dart`, `mobile-app/test/features/news/news_feature_test.dart`, `mobile-app/test/core/widgets/meta_gym_bottom_nav_test.dart`
  - `PG QA`: `backend/test/news.test.js`
  - `Tích hợp thật`: Chưa kiểm thử end-to-end với server staging trên thiết bị thật.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử render và điều hướng thật trên APK staging/thiết bị vật lý.

### MEM-007 · Phòng gym, thiết bị & thư viện bài tập
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-CATALOG`
- **Route Flutter & màn hình:** `/member/features/gym` · `mobile-app/lib/features/catalog/presentation/gym_equipment_page.dart`, `mobile-app/lib/features/catalog/presentation/equipment_detail_page.dart`, `mobile-app/lib/features/catalog/presentation/exercise_library_page.dart`
- **API Backend:** `GET /api/v1/gym-profile`, `GET /api/v1/equipment`, `GET /api/v1/exercises` (`backend/src/modules/training/catalog.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/gym`.
  2. Xem thông tin phòng tập, danh sách thiết bị và chi tiết từng thiết bị.
  3. Mở thư viện bài tập, tìm kiếm/lọc theo nhóm cơ và xem video hướng dẫn (nếu có).
- **Kỳ vọng đạt:** Dữ liệu tải đúng từ API, video/ảnh hiển thị hoặc fallback an toàn khi thiếu media.
- **Biến thể lỗi / biên:** Không có thiết bị/bài tập khớp tìm kiếm, lỗi mạng, URL video lỗi hoặc media chưa sẵn sàng.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/catalog/gym_equipment_page_test.dart`, `mobile-app/test/features/catalog/gym_equipment_model_test.dart`, `mobile-app/test/features/catalog/exercise_video_player_test.dart`
  - `PG QA`: `backend/test/catalog.postgres.test.js`, `backend/test/equipment-icons.test.js`, `backend/test/exercise-videos.test.js`
  - `Tích hợp thật`: Chưa kiểm thử phát video & ảnh thật từ Supabase Storage trên thiết bị thật.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử media/video thực tế qua mạng thật.

### MEM-008 · Trung tâm thông báo, tùy chọn & điều hướng deep-link
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-NOTIF`
- **Route Flutter & màn hình:** *(in-app listener + sheet/page thông báo + `notification_router.dart`)* · `mobile-app/lib/features/notifications/presentation/notification_router.dart`, `mobile-app/lib/features/notifications/presentation/in_app_notification_listener.dart`, `mobile-app/lib/features/coaching/presentation/coach_notifications_page.dart`
- **API Backend:** `GET /api/v1/notifications`, `GET /api/v1/notifications/unread-count`, `POST /api/v1/notifications/:id/read`, `POST /api/v1/notifications/read-all`, `GET/PATCH /api/v1/notifications/preferences`, `POST/DELETE /api/v1/notifications/device-tokens` (`backend/src/routes/notifications.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập; với push ngoài app cần `google-services.json` và biến `FCM_*` ở backend.
- **Các bước thực hiện chính:**
  1. Nhận thông báo in-app hoặc mở danh sách thông báo.
  2. Đánh dấu đã đọc 1 thông báo hoặc đọc tất cả; cập nhật số chưa đọc.
  3. Chạm vào thông báo để điều hướng deep-link đúng màn Member (`training`, `nutrition`, `payments`, `sessions`, `messages`, ...).
  4. Bật/tắt tùy chọn nhận thông báo.
- **Kỳ vọng đạt:** Deep-link chỉ mở các route thuộc `_memberAllowedRoutes` (chặn route của Coach), số chưa đọc đồng bộ sau khi đọc.
- **Biến thể lỗi / biên:** Thông báo trỏ route sai vai trò/không hợp lệ, `subjectId`/`metadata` thiếu tham số, thiết bị không cấu hình Firebase/FCM.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/notifications/notifications_system_test.dart`, `mobile-app/test/features/notifications/phase_e_notifications_test.dart`
  - `PG QA`: `backend/test/notifications.test.js`, `backend/test/notification-automation.test.js`, `backend/test/phase-e-notifications.postgres.test.js`
  - `Tích hợp thật`: Thiếu `mobile-app/android/app/google-services.json` và biến `FCM_*` (`AG-12`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chưa kiểm thử push FCM thật trên thiết bị Android (`AG-12`).

### MEM-009 · Xem gói tập Gym, thẻ NFC & trạng thái hội viên
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-ADMIN-REF`
- **Route Flutter & màn hình:** `/member/features/membership` · `mobile-app/lib/features/membership/presentation/membership_page.dart`
- **API Backend:** `GET /api/v1/membership-plans`, `GET /api/v1/memberships/me`, `GET /api/v1/memberships/me/history`, `GET /api/v1/membership-plans/:id/quote` (`backend/src/modules/memberships/membership-plans.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/membership`.
  2. Trường hợp chưa có gói: xem bộ thẻ theo hạng đang mở bán, lật thẻ NFC, mở dải ưu đãi và chọn gói muốn mua.
  3. Trường hợp có gói `ACTIVE`: xem ngày hiệu lực/còn lại, lật thẻ, xem gói sắp tới (`SCHEDULED`) và lịch sử gói.
- **Kỳ vọng đạt:** Chỉ hiển thị gói `ACTIVE` & `isOnSale`; gói `INACTIVE` bị ẩn; khi danh sách gói đổi phía server, `refreshPlansSilently()` cập nhật không bật spinner chặn màn.
- **Biến thể lỗi / biên:** Mất mạng khi tải gói, tất cả gói bị ngừng bán, không có gói hiện tại nhưng vẫn có đơn `PENDING` (hiện banner tiếp tục thanh toán).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/membership/membership_page_test.dart`, `mobile-app/test/features/membership/membership_controller_test.dart`
  - `PG QA`: `backend/test/membership-lifecycle.postgres.test.js`, `backend/test/membership-plan-cards.test.js`
  - `QA cục bộ`: Kiểm tra quote gói tập cục bộ (Vòng 2).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Cần kiểm chứng đồng bộ realtime khi Admin bật/tắt gói trên staging (`AG-06`/`AG-07`).

### MEM-010 · Mua/gia hạn gói tập, VietQR/online, app-return & đối soát
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-ADMIN-REF`
- **Route Flutter & màn hình:** `/member/features/membership` *(push `MembershipCheckoutPage`)* · `mobile-app/lib/features/membership/presentation/membership_checkout_page.dart`, `mobile-app/lib/features/membership/presentation/membership_controller.dart`, `mobile-app/lib/features/membership/presentation/membership_page.dart`
- **API Backend:** `POST /api/v1/payments`, `GET /api/v1/payments/me`, `GET /api/v1/payments/:id`, `POST /api/v1/payments/:id/:method-status`, `POST /api/v1/payments/:id/cancellations`, callback `/api/v1/payments/{vnpay,momo,zalopay,sepay}` (`backend/src/modules/payments/payments.routes.js`, `backend/src/modules/payments/vietqr-callbacks.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập, có gói đang mở bán và không có đơn `PENDING` chưa đóng.
- **Các bước thực hiện chính:**
  1. Từ `/member/features/membership`, chọn gói và kiểm tra báo giá (có thể áp mã ưu đãi).
  2. Gửi tạo thanh toán kèm `idempotency-key`.
  3. Hiển thị mã VietQR (kèm nút mở app ngân hàng / sao chép nội dung) hoặc cổng online (`VNPAY`/`MOMO`/`ZALOPAY`).
  4. Đối soát tự động khi quay lại ứng dụng (`AppLifecycleState.resumed` / polling 3s) hoặc qua deep-link `?vnpayPaymentId=` / `?momoPaymentId=`.
  5. Chỉ xác nhận thành công và cập nhật `memberships`/`history` khi backend trả `SUCCESS` kèm bản ghi membership thật.
- **Kỳ vọng đạt:** `PENDING` không tự kích hoạt cục bộ; `CANCELLED`/`FAILED` xóa pending và cho phép mua lại với khóa idempotency mới; lỗi mạng khi tạo đơn giữ lại khóa cũ để retry; callback trùng chỉ gọi reconcile 1 lần đồng thời và không nhân đôi membership; Coach bị chặn khỏi deep-link payment return của Member; UUID sai bị bỏ qua.
- **Biến thể lỗi / biên:** Lỗi mạng/503 khi `createPayment` (tái sử dụng `idempotency-key`), lỗi mạng khi `reconcileOnlinePayment` (giữ `PENDING`), đơn đóng `CANCELLED`/`EXPIRED` từ server, callback `FAILED` từ cổng, backend trả `SUCCESS` nhưng chưa có membership, callback lặp đồng thời/tuần tự, giữ lỗi xác minh sau khi tải lại và thử lại đúng giao dịch (xem mục 2).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/membership/payment_status_return_regression_test.dart`, `mobile-app/test/features/membership/membership_page_test.dart`, `mobile-app/test/features/membership/vietqr_checkout_test.dart`, `mobile-app/test/features/membership/membership_checkout_voucher_quote_test.dart`, `mobile-app/test/features/membership/membership_controller_test.dart`
  - `PG QA`: `backend/test/vnpay-sandbox.postgres.test.js`, `backend/test/momo-sandbox.postgres.test.js`, `backend/test/zalopay-sandbox.postgres.test.js`, `backend/test/vietqr-sepay-webhook.postgres.test.js`, `backend/test/payment-coaching.postgres.test.js`
  - `QA cục bộ`: Quote/đơn mô phỏng cục bộ (Vòng 2); báo cáo QA ngoài Git: `round8/8D2`.
  - `Tích hợp thật`: **Chưa chạy trên cổng thanh toán sandbox thật** (`AG-07`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · **Mock/fake KHÔNG thay thế sandbox thật.** Cần chạy mua, hủy, hết hạn và callback lặp trên ít nhất một sandbox thật (AG-07).

### MEM-011 · Lịch sử thanh toán & chi tiết giao dịch
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-ADMIN-REF`
- **Route Flutter & màn hình:** `/member/features/payments` · `mobile-app/lib/features/membership/presentation/payment_history_page.dart`, `mobile-app/lib/features/membership/presentation/payment_detail_page.dart`
- **API Backend:** `GET /api/v1/payments/me`, `GET /api/v1/payments/:id`, `GET /api/v1/memberships/me`, `GET /api/v1/coach-entitlements` (`backend/src/modules/payments/payments.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/payments` (hoặc qua deep-link `?paymentId=...`).
  2. Xem bento `Dịch vụ đang hoạt động` (Thẻ Hội viên & Gói Coach 1:1).
  3. Lọc giao dịch theo 3 tab (`Tất cả`, `Thẻ Hội viên`, `Gói Coach`).
  4. Chạm 1 hóa đơn để mở `PaymentDetailPage` và sao chép mã giao dịch.
- **Kỳ vọng đạt:** Hiển thị đúng huy hiệu `Đang chờ` / `Thất bại` / `Đã hủy` / `Thành công`; không suy luận Coach `Đang hiệu lực` chỉ từ hóa đơn mà phải từ entitlement thật; chỉ tính điểm thưởng cho hóa đơn `SUCCESS`.
- **Biến thể lỗi / biên:** Danh sách rỗng, lỗi tải danh sách + retry, chi tiết giao dịch `404`/`403` của Member khác, trạng thái `'EXPIRED'` hiển thị chuỗi thô (ghi nhận 8D2).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/membership/payment_history_page_test.dart`, `mobile-app/test/features/membership/payment_history_model_test.dart`, `mobile-app/test/features/membership/payment_status_return_regression_test.dart`
  - `PG QA`: `backend/test/web-admin-t11-payments-d6.postgres.test.js`
  - `QA cục bộ`: Kiểm tra lịch sử cục bộ (Vòng 2).
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần đối chiếu hóa đơn thật sau khi chạy giao dịch sandbox (`AG-07`).

### MEM-012 · Điểm thưởng Meta Points, đổi quà & áp dụng voucher
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-ADMIN-REF`
- **Route Flutter & màn hình:** `/member/features/loyalty/rewards`, `/member/features/loyalty/my-rewards`, `/member/features/loyalty/history` · `mobile-app/lib/features/membership/presentation/loyalty_rewards_page.dart`, `mobile-app/lib/features/membership/presentation/loyalty_reward_detail_page.dart`, `mobile-app/lib/features/membership/presentation/loyalty_my_rewards_page.dart`, `mobile-app/lib/features/membership/presentation/loyalty_history_page.dart`
- **API Backend:** `GET /api/v1/loyalty/me`, `GET /api/v1/loyalty/rewards`, `POST /api/v1/loyalty/redemptions`, `GET /api/v1/loyalty/redemptions/me`, `GET /api/v1/loyalty/transactions/me` (`backend/src/routes/loyalty.routes.js`, `backend/src/modules/payments/vouchers.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Từ `/member/features/membership`, mở danh mục quà đổi điểm.
  2. Chọn quà và đổi điểm (kèm `idempotency-key`); xác nhận `tierPoints` không bị giảm.
  3. Xem `Kho ưu đãi của tôi` và `Lịch sử điểm`.
  4. Áp dụng voucher đã đổi khi thanh toán gói (chọn sẵn, chạm chip, hoặc nhập mã tay).
- **Kỳ vọng đạt:** Giá sau giảm luôn lấy từ báo giá server (tối thiểu `1.000₫` khi voucher >= giá gói), trừ điểm đúng 1 lần khi gửi lặp.
- **Biến thể lỗi / biên:** Không đủ điểm, voucher hết hạn (`422`), voucher đang bị giữ bởi đơn `PENDING` (`409 VOUCHER_IN_USE`).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/membership/loyalty_flow_test.dart`, `mobile-app/test/features/membership/membership_checkout_voucher_quote_test.dart`
  - `PG QA`: `backend/test/loyalty.routes.test.js`, `backend/test/loyalty-voucher-coach-pricing.postgres.test.js`, `backend/test/payments-voucher-loyalty.test.js`, `backend/test/vouchers.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng trừ/giữ/nhả voucher thật với cổng thanh toán sandbox (`AG-07`).

### MEM-013 · Khám phá Coach, xem hồ sơ, gói PT & giữ chỗ/mua gói Coach
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING`
- **Route Flutter & màn hình:** `/member/features/coaching` · `mobile-app/lib/features/coaching/presentation/coach_selection_page.dart`, `mobile-app/lib/features/coaching/presentation/coach_detail_page.dart`, `mobile-app/lib/features/coaching/presentation/coach_offers_page.dart`
- **API Backend:** `GET /api/v1/coaches`, `GET /api/v1/coaches/:id`, `GET /api/v1/coach-packages`, `POST /api/v1/coach-payment-holds/quote`, `POST /api/v1/coach-payment-holds`, `POST /api/v1/coach-requests` (`backend/src/modules/coaching/coaching.routes.js`, `backend/src/modules/coaching/coach-packages.routes.js`, `backend/src/modules/coaching/coach-payment-holds.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập; mua/giữ chỗ gói PT yêu cầu gói Gym `ACTIVE` và khai báo sức khỏe theo điều kiện backend.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/coaching`, lọc/xem danh sách Coach.
  2. Mở chi tiết Coach, xem chuyên môn và danh sách gói PT (`CoachOffersPage`).
  3. Lấy báo giá gói PT theo hạng hội viên, tạo giữ chỗ thanh toán (`coach-payment-holds`) hoặc gửi yêu cầu ghép Coach.
  4. Xác nhận/hủy giữ chỗ theo kết quả thanh toán.
- **Kỳ vọng đạt:** Báo giá khớp hạng hội viên, không tạo giữ chỗ trùng khi gửi lặp cùng khóa, hiển thị rõ khi thiếu gói Gym hoặc chưa khai báo sức khỏe.
- **Biến thể lỗi / biên:** Chưa có gói Gym `ACTIVE`, chưa khai báo sức khỏe, Coach hết suất/bị khóa, giữ chỗ hết hạn hoặc bị hủy, lỗi mạng khi gửi yêu cầu.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/coach_selection_page_test.dart`, `mobile-app/test/features/coaching/coach_offers_page_test.dart`, `mobile-app/test/features/coaching/coach_offers_pricing_sync_test.dart`, `mobile-app/test/features/coaching/coach_offers_preview_sync_test.dart`
  - `PG QA`: `backend/test/coach-packages.postgres.test.js`, `backend/test/coach-payment-holds.postgres.test.js`, `backend/test/coach-capacity.test.js`
  - `QA cục bộ`: Kiểm tra PT hold cục bộ (Vòng 2).
  - `Tích hợp thật`: Chưa kiểm thử thanh toán gói PT trên cổng sandbox thật (`AG-07`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chờ kiểm thử sandbox thật cho luồng giữ chỗ → thanh toán → kích hoạt số buổi (`AG-07`).

### MEM-014 · Khai báo sức khỏe & theo dõi Coach của tôi / yêu cầu ghép Coach
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-COACHING`
- **Route Flutter & màn hình:** `/member/features/my-coach` · `mobile-app/lib/features/coaching/presentation/member_coaching_page.dart`, `mobile-app/lib/features/coaching/presentation/member_health_declaration_page.dart`
- **API Backend:** `GET /api/v1/relationships/me`, `GET /api/v1/relationships/me/history`, `GET /api/v1/coach-requests/me`, `GET /api/v1/coach-entitlements`, `GET /api/v1/coach-payment-holds`, `GET/PUT /api/v1/users/me/health-declaration` (`backend/src/modules/coaching/coaching.routes.js`, `backend/src/modules/users/users.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/my-coach`.
  2. Xem trạng thái yêu cầu ghép Coach đang chờ, Coach hiện tại, số buổi còn lại và lịch sử quan hệ.
  3. Điền/cập nhật biểu mẫu khai báo sức khỏe (`MemberHealthDeclarationPage`).
- **Kỳ vọng đạt:** Hiển thị đúng các trạng thái quan hệ (`ACTIVE`, `PAUSED` kèm lý do `COACH_LOCKED`/`MEMBER_LOCKED`/`MEMBERSHIP_EXPIRED`, đã kết thúc) và lưu khai báo sức khỏe thành công.
- **Biến thể lỗi / biên:** Chưa có Coach (empty state dẫn về chọn Coach), lỗi validate biểu mẫu sức khỏe, lỗi mạng khi tải entitlement.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/member_coaching_page_test.dart`, `mobile-app/test/features/coaching/member_coaching_models_test.dart`, `mobile-app/test/features/coaching/member_health_declaration_page_test.dart`
  - `PG QA`: `backend/test/coaching-lifecycle.postgres.test.js`, `backend/test/coach-workflows.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử end-to-end với Coach trên thiết bị/staging thật.

### MEM-015 · Kết thúc sớm, khóa Coach & đồng ý chia sẻ thành tựu (Outcome)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-COACHING`
- **Route Flutter & màn hình:** `/member/features/my-coach` *(sub-page)* · `mobile-app/lib/features/coaching/presentation/member_coaching_page.dart`, `mobile-app/lib/features/coaching/presentation/member_outcome_consent_page.dart`
- **API Backend:** `GET/POST /api/v1/early-termination-requests/me`, `POST /api/v1/relationships/me/coach-lock-choice`, `GET/PATCH /api/v1/member/coach-outcomes` (`backend/src/modules/coaching/coaching.routes.js`, `backend/src/modules/coaching/coach-outcomes.routes.js`)
- **Điều kiện tiên quyết:** Member có/từng có quan hệ huấn luyện với Coach.
- **Các bước thực hiện chính:**
  1. Gửi hoặc rút yêu cầu kết thúc sớm quan hệ Coach (nếu đang hoạt động hoặc tạm ngưng do Gym hết hạn).
  2. Chọn phương án xử lý khi Coach bị khóa (`coach-lock-choice`).
  3. Xem, đồng ý hoặc từ chối công khai hồ sơ thành tựu (outcome) do Coach đề xuất.
- **Kỳ vọng đạt:** Trạng thái yêu cầu cập nhật đúng phía Member–Coach–Admin; chỉ ảnh/outcome được Member đồng ý mới được phép công khai.
- **Biến thể lỗi / biên:** Gửi yêu cầu kết thúc sớm khi trạng thái không hợp lệ, lỗi `503` phải giữ nguyên dữ liệu hiển thị hiện có, thu hồi đồng ý outcome.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/capi08a_early_termination_test.dart`, `mobile-app/test/features/coaching/capi08b_outcomes_consent_test.dart`, `mobile-app/test/features/coaching/coach_outcomes_test.dart`, `mobile-app/test/features/coaching/t12_t13_coaching_sync_test.dart`
  - `PG QA`: `backend/test/capi08a-early-termination.postgres.test.js`, `backend/test/capi08b-outcomes-media.postgres.test.js`, `backend/test/coach-outcomes.postgres.test.js`, `backend/test/web-admin-t12-relationships-d5.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng chéo Member–Coach–Admin trên môi trường staging thật.

### MEM-016 · Đặt lịch tập 1:1 với Coach, dời lịch, hủy & lịch sử buổi
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-BOOKINGS`
- **Route Flutter & màn hình:** `/member/features/sessions` · `mobile-app/lib/features/sessions/presentation/coach_booking_page.dart`, `mobile-app/lib/features/sessions/presentation/coach_schedule_picker_page.dart`, `mobile-app/lib/features/sessions/presentation/coach_booking_history_page.dart`
- **API Backend:** `GET /api/v1/coaches/:id/work-slots`, `GET /api/v1/coach-bookings/available-slots`, `GET/POST /api/v1/coach-bookings`, `GET /api/v1/coach-bookings/blocks`, `GET /api/v1/training-sessions/me` (`backend/src/modules/coaching/coach-bookings.routes.js`, `backend/src/modules/coaching/coach-schedule.routes.js`, `backend/src/modules/communication/sessions.routes.js`)
- **Điều kiện tiên quyết:** Member có gói PT (`coach-entitlement`) còn buổi và quan hệ Coach `ACTIVE`.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/sessions` (hoặc từ deep-link `?bookingId=...`).
  2. Chọn khung giờ trống của Coach trên `CoachSchedulePickerPage` và gửi đặt lịch.
  3. Theo dõi trạng thái xác nhận, dời lịch hoặc hủy buổi đúng quy định.
  4. Xem lịch sử các buổi đã hoàn thành/hủy.
- **Kỳ vọng đạt:** Trùng khung giờ bị chặn; hủy/hoàn thành cập nhật số buổi còn lại khớp giữa Member và Coach.
- **Biến thể lỗi / biên:** Hết lượt buổi PT, khung giờ đã bị Coach chặn (`blocks`), đặt trùng giờ (`409`), hủy sát giờ/quá hạn, quan hệ đang `PAUSED`.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/sessions/coach_booking_page_test.dart`, `mobile-app/test/features/sessions/coach_schedule_picker_page_test.dart`, `mobile-app/test/features/sessions/capi05b_booking_lifecycle_test.dart`, `mobile-app/test/features/sessions/member_sessions_page_test.dart`
  - `PG QA`: `backend/test/capi05a-schedule-blocks.postgres.test.js`, `backend/test/capi05b-bookings-lifecycle.postgres.test.js`, `backend/test/coach-schedule.postgres.test.js`
  - `QA cục bộ`: Kiểm tra nghiệp vụ Coach–Member 44 bước trên QA ổ `F:` (Vòng 2).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Còn cần kiểm chứng đồng bộ realtime tức thời qua Supabase Realtime khi không tải lại trang (`AG-06`).

### MEM-017 · Xem giáo án tập luyện tuần do Coach xuất bản
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-WEEKLY-PLANS`
- **Route Flutter & màn hình:** `/member/features/training` · `mobile-app/lib/features/training/presentation/member_training_page.dart`, `mobile-app/lib/features/training/presentation/member_training_hub_page.dart`, `mobile-app/lib/features/training/presentation/member_curriculum_detail_page.dart`, `mobile-app/lib/features/training/presentation/member_day_plan_page.dart`, `mobile-app/lib/features/training/presentation/plan_exercise_detail_page.dart`
- **API Backend:** `GET /api/v1/training-plans/me/active`, `GET /api/v1/training-plans/me/history` (`backend/src/modules/training/weekly-plans.routes.js`, `backend/src/modules/training/training.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập (có hoặc chưa có giáo án xuất bản).
- **Các bước thực hiện chính:**
  1. Mở tab Tập luyện (`/member/features/training` hoặc tab 2 bottom nav).
  2. Xem giáo án tuần hiện tại do Coach xuất bản, mở chi tiết ngày tập và bài tập (hiệp/rep/nghỉ/video).
  3. Chuyển tuần hoặc xem lịch sử giáo án đã nhận; nhận deep-link `?weekStart=&planId=`.
- **Kỳ vọng đạt:** Member chỉ thấy giáo án **đã xuất bản** của chính mình (tuyệt đối không đọc được bản nháp của Coach hay giáo án Member khác).
- **Biến thể lỗi / biên:** Chưa có giáo án (empty state), thử đọc API nháp (`403`), cache offline khi mất mạng, cập nhật phiên bản mới từ Coach không trùng ID.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/training/member_training_page_test.dart`, `mobile-app/test/features/training/member_training_hub_page_test.dart`, `mobile-app/test/features/training/member_weekly_plans_test.dart`, `mobile-app/test/features/training/weekly_plan_cache_test.dart`, `mobile-app/test/features/training/phase_d_current_update_test.dart`
  - `PG QA`: `backend/test/weekly-training-routes.postgres.test.js`, `backend/test/weekly-plan-publish.postgres.test.js`, `backend/test/capi06-training-v2.postgres.test.js`
  - `QA cục bộ`: Đạt kiểm tra AG-04 sau phân quyền RLS QA (báo cáo QA ngoài Git: vòng 5 Codex AG-04/AG-09).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Riêng luồng tạo nháp bằng AI thật phía Coach thuộc `AG-05` (đang chặn).

### MEM-018 · Tự lập lịch tập cá nhân (Self-training)
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `Riêng Member`
- **Route Flutter & màn hình:** `/member/features/training` *(mở `MemberSelfTrainingPage` từ hub)* · `mobile-app/lib/features/training/presentation/member_self_training_page.dart`
- **API Backend:** `GET /api/v1/member/self-training-days`, `GET/PUT/DELETE /api/v1/member/self-training-days/:day`, `DELETE /api/v1/member/self-training-days/sessions/:id` (`backend/src/modules/training/member-self-training.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Từ hub Tập luyện, mở khu vực tự tập cá nhân.
  2. Chọn ngày, thêm/sửa buổi tập và bài tập tự chọn.
  3. Xóa buổi tập hoặc ngày tự tập khi không cần.
- **Kỳ vọng đạt:** Dữ liệu tự tập tách biệt khỏi giáo án Coach xuất bản và lưu bền vững qua reload.
- **Biến thể lỗi / biên:** Ngày không hợp lệ, lỗi mạng khi lưu, xóa buổi đã xóa trước đó.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/training/member_self_training_page_test.dart`
  - `PG QA`: `backend/test/member-self-training.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Chưa kiểm chứng runtime trên APK/staging thật.

### MEM-019 · Điểm danh phòng gym (check-in thường & Face check-in)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-ADMIN-REF`
- **Route Flutter & màn hình:** `/member/features/training` *(mở `GymVisitsPage` từ hub)* · `mobile-app/lib/features/training/presentation/gym_visits_page.dart`
- **API Backend:** `GET /api/v1/gym-visits/me`, `POST /api/v1/gym-visits/check-in`, `POST /api/v1/gym-visits/face-check-in` (`backend/src/modules/memberships/gym-visits.routes.js`)
- **Điều kiện tiên quyết:** Member có gói Gym `ACTIVE` (cho check-in hợp lệ); với Face check-in cần quầy/camera và Face ID bật.
- **Các bước thực hiện chính:**
  1. Mở lịch sử ra vào phòng gym (`GymVisitsPage`).
  2. Thực hiện check-in thường (nếu được phép) hoặc nhận diện khuôn mặt tại quầy.
  3. Xem lịch sử lượt tập cập nhật mới nhất.
- **Kỳ vọng đạt:** Ghi nhận lượt đến phòng tập đúng thời điểm, chặn check-in khi gói hết hạn.
- **Biến thể lỗi / biên:** Gói Gym hết hạn/chưa kích hoạt, check-in trùng trong khoảng thời gian ngắn, Face check-in khi hệ thống tắt Face ID.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/training/gym_visits_page_test.dart`
  - `PG QA`: `backend/test/gym-visits.test.js`, `backend/test/face-checkin-web.test.js`
  - `Tích hợp thật`: Chưa kiểm thử quầy/camera Face check-in thực tế (`AG-12`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Phần Face check-in phụ thuộc thiết bị quầy/camera thật (`AG-12`).

### MEM-020 · Xem thực đơn dinh dưỡng tuần & ghi nhật ký ăn uống
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-WEEKLY-PLANS`
- **Route Flutter & màn hình:** `/member/features/nutrition` · `mobile-app/lib/features/training/presentation/member_nutrition_page.dart`, `mobile-app/lib/features/training/presentation/member_coach_nutrition_page.dart`, `mobile-app/lib/features/training/presentation/nutrition_tracking_page.dart`
- **API Backend:** `GET /api/v1/meal-plans/me`, `GET /api/v1/nutrition-guides/me/active`, `GET /api/v1/nutrition-guides/me/history`, `GET /api/v1/member/nutrition/day`, `GET/POST/PATCH/DELETE /api/v1/member/nutrition/entries`, `GET /api/v1/member/nutrition/foods` (`backend/src/modules/nutrition/structured-nutrition.routes.js`, `backend/src/modules/nutrition/member-nutrition.routes.js`, `backend/src/modules/training/weekly-plans.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/nutrition` (hoặc từ deep-link `?weekStart=&planId=`).
  2. Xem thực đơn dinh dưỡng tuần do Coach xuất bản (định lượng gram, calo/macro).
  3. Tìm món ăn trong danh mục và ghi nhận bữa ăn theo ngày (`NutritionTrackingPage`), đính kèm ảnh bữa ăn nếu cần.
- **Kỳ vọng đạt:** Member chỉ xem bản dinh dưỡng đã xuất bản của mình; dữ liệu ghi ăn uống tính đúng tổng calo/macro và đồng bộ theo ngày.
- **Biến thể lỗi / biên:** Chưa có thực đơn Coach xuất bản, thử đọc bản nháp Coach (`403`), món ăn không tìm thấy, ảnh tải lỗi khi thiếu Supabase Storage, lỗi mạng.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/training/member_nutrition_page_test.dart`, `mobile-app/test/features/training/member_coach_nutrition_page_test.dart`, `mobile-app/test/features/training/nutrition_tracking_page_test.dart`, `mobile-app/test/features/training/capi07_meal_plans_test.dart`
  - `PG QA`: `backend/test/weekly-nutrition-routes.postgres.test.js`, `backend/test/member-nutrition.postgres.test.js`, `backend/test/structured-nutrition.routes.test.js`, `backend/test/capi07-meal-plans.postgres.test.js`
  - `QA cục bộ`: Đạt kiểm tra AG-04 sau phân quyền RLS QA (báo cáo QA ngoài Git: vòng 5 Codex AG-04/AG-09).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Phần upload ảnh bữa ăn thật cần Supabase Storage; phần AI soạn dinh dưỡng phía Coach thuộc `AG-05` (đang chặn).

### MEM-021 · Tổng quan tiến độ & bình luận phản hồi
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-PROGRESS`
- **Route Flutter & màn hình:** `/member/features/progress` · `mobile-app/lib/features/progress/presentation/member_progress_page.dart`
- **API Backend:** `GET /api/v1/progress/me/summary`, `GET /api/v1/progress/me/charts`, `GET/POST /api/v1/progress-comments` (`backend/src/modules/tracking/progress.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/progress`.
  2. Xem tóm tắt tiến độ, biểu đồ theo khoảng thời gian và lối tắt sang nhật ký/số đo/ảnh.
  3. Đọc hoặc gửi bình luận trao đổi tiến độ với Coach.
- **Kỳ vọng đạt:** Biểu đồ hiển thị đúng dữ liệu backend, không lỗi khi chưa có dữ liệu đo/tập, bình luận chỉ hiện trong phạm vi Member–Coach hợp lệ.
- **Biến thể lỗi / biên:** Chưa có dữ liệu (empty state), lỗi tải biểu đồ, không thể xem bình luận của Member khác.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/progress/member_progress_page_test.dart`
  - `PG QA`: `backend/test/progress.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng runtime trên APK/staging thật.

### MEM-022 · Nhật ký cá nhân riêng tư (Private Journal)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-ADMIN-REF`
- **Route Flutter & màn hình:** `/member/features/workouts` · `mobile-app/lib/features/progress/presentation/member_journal_page.dart`
- **API Backend:** `GET/POST/PATCH/DELETE /api/v1/journal`, `GET /api/v1/journal/charts`, `GET/POST/PATCH/DELETE /api/v1/workout-logs` (`backend/src/modules/tracking/journal.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/workouts`.
  2. Tạo/sửa/xóa mục nhật ký cá nhân hoặc nhật ký buổi tập (workout log).
  3. Xem biểu đồ xu hướng cảm nhận/khối lượng tập.
- **Kỳ vọng đạt:** **Bất biến quyền riêng tư:** chỉ chính chủ Member đọc/sửa/xóa được nhật ký riêng tư; Coach và Admin đều bị chặn truy cập trái phép.
- **Biến thể lỗi / biên:** Coach/Member khác/Admin cố tình đọc (`403`/`404`), dữ liệu trống, lỗi validate.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/progress/member_journal_page_test.dart`, `mobile-app/test/features/progress/member_workout_page_test.dart`
  - `PG QA`: `backend/test/journal.postgres.test.js`, `backend/test/private-journal.test.js`, `backend/test/web-admin-t18-privacy-invariants.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Đã kiểm chứng bất biến T18 trên PG QA; chưa kiểm chứng runtime trên thiết bị thật.

### MEM-023 · Số đo cơ thể & biểu đồ theo dõi
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-PROGRESS`
- **Route Flutter & màn hình:** `/member/features/measurements` · `mobile-app/lib/features/progress/presentation/member_measurement_page.dart`
- **API Backend:** `GET/POST/PATCH/DELETE /api/v1/body-measurements` (`backend/src/modules/tracking/progress.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/measurements`.
  2. Thêm mới bản ghi số đo cơ thể (cân nặng, mỡ, vòng đo...).
  3. Sửa hoặc xóa bản ghi, theo dõi cập nhật danh sách/biểu đồ.
- **Kỳ vọng đạt:** Lưu và sắp xếp đúng theo ngày đo; Coach được phân công có thể xem đúng số đo của học viên.
- **Biến thể lỗi / biên:** Giá trị số âm/sai định dạng (`422`), lỗi mạng khi lưu, xóa bản ghi không tồn tại.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/progress/member_measurement_page_test.dart`
  - `PG QA`: `backend/test/progress.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng runtime trên APK/staging thật.

### MEM-024 · Ảnh tiến trình (tải lên / xem / xóa)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-PROGRESS`
- **Route Flutter & màn hình:** `/member/features/photos` · `mobile-app/lib/features/progress/presentation/member_photo_page.dart`
- **API Backend:** `POST /api/v1/media/images`, `GET/POST/DELETE /api/v1/progress-photos` (`backend/src/modules/tracking/progress.routes.js`, `backend/src/modules/media/images.routes.js`, `backend/src/modules/media/media.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập; upload thật cần cấu hình Supabase Storage.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/photos`.
  2. Chọn ảnh từ thiết bị/camera và tải lên kèm ngày/ghi chú.
  3. Xem ảnh theo dòng thời gian và xóa ảnh khi không cần.
- **Kỳ vọng đạt:** Ảnh lưu đúng quyền riêng tư (chỉ chủ sở hữu & Coach hợp lệ truy cập), xóa sạch bản ghi DB và đối tượng lưu trữ.
- **Biến thể lỗi / biên:** Thiếu quyền thư viện ảnh/camera, tệp quá lớn/sai định dạng, thiếu cấu hình Supabase Storage (`#364` đang bỏ qua trong backend test).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/progress/member_photo_page_test.dart`, `mobile-app/test/features/progress/member_photo_api_test.dart`, `mobile-app/test/features/progress/device_photo_picker_test.dart`
  - `PG QA`: `backend/test/media.postgres.test.js`, `backend/test/image-storage.test.js`, `backend/test/supabase-media.postgres.test.js` *(bài `#364` bỏ qua do thiếu Supabase Storage thật)*
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Cần cấu hình Supabase Storage thử để chạy đạt bài `#364` và upload trên thiết bị thật (`AG-12`).

### MEM-025 · Nhắn tin 1:1 với Coach (Realtime, đính kèm ảnh, đã đọc)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-MESSAGING`
- **Route Flutter & màn hình:** `/member/features/messages` · `mobile-app/lib/features/messaging/presentation/conversations_page.dart`, `mobile-app/lib/features/messaging/presentation/chat_detail_page.dart`
- **API Backend:** `GET/POST /api/v1/conversations`, `GET/POST /api/v1/conversations/:id/messages`, `POST /api/v1/media/images`, token Supabase Realtime (`backend/src/modules/communication/messaging.routes.js`)
- **Điều kiện tiên quyết:** Member có hội thoại với Coach; đồng bộ tức thời cần `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_REALTIME_JWT_SECRET`.
- **Các bước thực hiện chính:**
  1. Mở tab Tin nhắn hoặc `/member/features/messages?conversationId=...`.
  2. Gửi tin nhắn văn bản hoặc đính kèm ảnh.
  3. Nhận tin từ Coach, kiểm tra chống trùng tin, bỏ qua sự kiện sai hội thoại, cập nhật trạng thái đã đọc.
  4. Chuyển/đăng xuất tài khoản và xác nhận xóa sạch cache hội thoại (`MessagingSessionCache`).
- **Kỳ vọng đạt:** Không hiển thị tin trùng, không rò rỉ dữ liệu hội thoại khi đổi tài khoản, cách ly tuyệt đối khỏi hội thoại người khác (`404`).
- **Biến thể lỗi / biên:** Tin trùng từ realtime, sự kiện đến sai hội thoại, lỗi mạng khi gửi, đổi tài khoản khi còn màn chat mở, thiếu Supabase Realtime.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/messaging/messaging_realtime_session_regression_test.dart`, `mobile-app/test/features/messaging/conversations_page_test.dart`, `mobile-app/test/features/messaging/messaging_api_test.dart`, `mobile-app/test/features/messaging/messaging_image_api_test.dart`
  - `PG QA`: `backend/test/messaging.postgres.test.js`, `backend/test/direct-messaging.postgres.test.js`, `backend/test/messaging-lifecycle.test.js`
  - `QA cục bộ`: 2-session API, cách ly `404`, đổi tài khoản APK QA (Vòng 3); báo cáo QA ngoài Git: `round8/8D1`.
  - `Tích hợp thật`: **Chưa kiểm thử Supabase Realtime thật trên 2 thiết bị vật lý** (`AG-06`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · **Giả lập cục bộ KHÔNG được coi là đạt Supabase Realtime.** Chờ dự án Supabase Realtime thử và 2 thiết bị vật lý (`AG-06`).

### MEM-026 · Cuộc gọi thoại/video với Coach (LiveKit)
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `SHARED-CALLS`
- **Route Flutter & màn hình:** `/member/features/calls` · `mobile-app/lib/features/calls/presentation/calls_page.dart`, `mobile-app/lib/features/calls/presentation/live_call_page.dart`
- **API Backend:** `GET/POST /api/v1/calls`, `GET /api/v1/calls/incoming` (`backend/src/modules/communication/calls.routes.js`)
- **Điều kiện tiên quyết:** Có quan hệ Coach hợp lệ; máy chủ có `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` (hoặc `CALL_TOKEN_SERVICE_URL`), thiết bị thật có micro/camera.
- **Các bước thực hiện chính:**
  1. Mở `/member/features/calls` xem lịch sử cuộc gọi hoặc nhận cuộc gọi đến.
  2. Chấp nhận/từ chối hoặc bắt đầu cuộc gọi với Coach.
  3. Bật/tắt mic/camera và kết thúc cuộc gọi.
- **Kỳ vọng đạt:** Tạo/kết thúc phiên gọi đồng bộ giữa 2 bên, ghi nhận lịch sử gọi đúng trạng thái (`COMPLETED`/`MISSED`/`REJECTED`/`FAILED`).
- **Biến thể lỗi / biên:** Mất mạng, từ chối quyền mic/camera, Coach bận/không nghe máy, thiếu cấu hình LiveKit.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/calls/calls_api_test.dart`, `mobile-app/test/features/calls/calls_page_test.dart`, `mobile-app/test/features/calls/live_call_page_test.dart`
  - `PG QA`: `backend/test/capi10-live-calls.postgres.test.js`
  - `Tích hợp thật`: Thiếu toàn bộ biến `LIVEKIT_*` / `CALL_TOKEN_SERVICE_*` và thiết bị thật (`AG-12`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Chặn (Thiếu hạ tầng)** · Chờ server LiveKit thử và 2 thiết bị vật lý (`AG-12`).

### MEM-027 · Trợ lý AI cá nhân cho Member (hỏi đáp, nguồn web, nhập giáo án)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-AI-CHAT`
- **Route Flutter & màn hình:** `/member/features/ai` · `mobile-app/lib/features/ai/presentation/ai_conversations_page.dart`, `mobile-app/lib/features/ai/presentation/ai_messages_page.dart`, `mobile-app/lib/features/ai/presentation/member_ai_suggestion_detail_page.dart`
- **API Backend:** `GET/POST /api/v1/ai-conversations`, các endpoint tin nhắn/turn/import (`backend/src/modules/communication/ai-conversations.routes.js`)
- **Điều kiện tiên quyết:** Member đã đăng nhập; tích hợp thật yêu cầu khóa AI provider (`GEMINI_API_KEY` / `OPENAI_API_KEY` / `GROQ_API_KEY`) và tùy chọn `BRAVE_SEARCH_API_KEY`.
- **Các bước thực hiện chính:**
  1. Mở AI từ tab giữa bottom nav hoặc `/member/features/ai`.
  2. Tạo hội thoại mới và gửi câu hỏi về tập luyện/dinh dưỡng.
  3. Theo dõi trạng thái xử lý (`PROCESSING` → hoàn tất/lỗi), xem trích dẫn nguồn web nếu có.
  4. Mở đề xuất thực đơn/buổi tập cá nhân từ AI và nhập vào lịch cá nhân (nếu được hỗ trợ).
- **Kỳ vọng đạt:** Phản hồi gắn đúng hội thoại, không rò rỉ dữ liệu chéo tài khoản, xử lý gọn `202 PROCESSING` → `FAILED` cho phép retry.
- **Biến thể lỗi / biên:** Hết ngân sách/rate limit AI, timeout hoặc lỗi `FAILED` từ provider, đổi tài khoản khi đang chờ turn cũ, thiếu khóa API AI ở môi trường QA.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/ai/ai_conversations_page_test.dart`, `mobile-app/test/features/ai/ai_messages_api_test.dart`, `mobile-app/test/features/ai/ai_personal_plan_flow_test.dart`, `mobile-app/test/features/ai/ai_turn_recovery_test.dart`, `mobile-app/test/features/ai/ai_web_citations_test.dart`, `mobile-app/test/features/ai/ai_design_states_test.dart`
  - `PG QA`: `backend/test/ai-context.postgres.test.js`, `backend/test/ai-processing-recovery.postgres.test.js`, `backend/test/ai-safety-routes.test.js`, `backend/test/member-ai-budget.test.js`, `backend/test/member-ai-import.postgres.test.js`, `backend/test/phase-c-web-citations.postgres.test.js`
  - `Tích hợp thật`: Toàn bộ biến AI (`GEMINI_*`/`OPENAI_*`/`GROQ_*`/`BRAVE_SEARCH_*`) đều `UNSET` trong QA cục bộ (báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Chặn (Thiếu hạ tầng)** · Chờ ít nhất 1 khóa AI provider thử để kiểm thử phản hồi thật và nhập dữ liệu đầu–cuối.

## 6. Thống kê tổng hợp & đối chiếu bao phủ route (không đếm trùng)

### 6.1. Thống kê 27 luồng `MEM-xxx`
- **Theo mức ưu tiên:** `P0`: **9** (`MEM-001`, `MEM-002`, `MEM-009`, `MEM-010`, `MEM-013`, `MEM-016`, `MEM-017`, `MEM-020`, `MEM-025`) · `P1`: **16** (`MEM-003`, `MEM-004`, `MEM-005`, `MEM-006`, `MEM-007`, `MEM-008`, `MEM-011`, `MEM-012`, `MEM-014`, `MEM-015`, `MEM-019`, `MEM-021`, `MEM-022`, `MEM-023`, `MEM-024`, `MEM-027`) · `P2`: **2** (`MEM-018`, `MEM-026`) → **Tổng: 27 luồng**.
- **Theo phạm vi dùng chung:** Dùng chung/đối ứng Coach hoặc Admin: **25** luồng · Riêng Member: **2** luồng (`MEM-006`, `MEM-018`) → **Tổng: 27 luồng**.
- **Theo trạng thái kiểm chứng:**
  - `Đạt (QA cục bộ)`: **3** (`MEM-016`, `MEM-017`, `MEM-020`)
  - `Đạt một phần (Chặn tích hợp thật)`: **8** (`MEM-002`, `MEM-008`, `MEM-009`, `MEM-010`, `MEM-013`, `MEM-019`, `MEM-024`, `MEM-025`)
  - `Chỉ có Mock/PG cục bộ`: **13** (`MEM-001`, `MEM-003`, `MEM-004`, `MEM-006`, `MEM-007`, `MEM-011`, `MEM-012`, `MEM-014`, `MEM-015`, `MEM-018`, `MEM-021`, `MEM-022`, `MEM-023`)
  - `Chặn (Thiếu hạ tầng)`: **3** (`MEM-005`, `MEM-026`, `MEM-027`)
  - **Tổng: 3 + 8 + 13 + 3 = 27 luồng.**

### 6.2. Đối chiếu bao phủ 100% route Member từ router Flutter
- **15 `memberDestinations`** (`mobile-app/lib/app/feature_navigation.dart`):
  - `/member/features/membership` → `MEM-009`, `MEM-010`
  - `/member/features/payments` → `MEM-011`
  - `/member/features/gym` → `MEM-007`
  - `/member/features/coaching` → `MEM-013`
  - `/member/features/my-coach` → `MEM-014`, `MEM-015`
  - `/member/features/training` → `MEM-017`, `MEM-018`, `MEM-019`
  - `/member/features/nutrition` → `MEM-020`
  - `/member/features/sessions` → `MEM-016`
  - `/member/features/progress` → `MEM-021`
  - `/member/features/workouts` → `MEM-022`
  - `/member/features/measurements` → `MEM-023`
  - `/member/features/photos` → `MEM-024`
  - `/member/features/messages` → `MEM-025`
  - `/member/features/calls` → `MEM-026`
  - `/member/features/ai` → `MEM-027`
- **3 `memberLoyaltyRoutes`** (`mobile-app/lib/app/app_router.dart`):
  - `/member/features/loyalty/rewards`, `/member/features/loyalty/my-rewards`, `/member/features/loyalty/history` → `MEM-012`
- **Route lõi, public & guard** (`mobile-app/lib/app/app_router.dart`):
  - `/register`, `/terms`, `/privacy-policy` → `MEM-001`
  - `/login`, `/loading`, `/member/test-flows` → `MEM-002`
  - `/forgot-password` → `MEM-003`
  - `/profile` → `MEM-004`
  - `/member` → `MEM-006`
- **Luồng sub-page mở bằng Navigator (không có route riêng):**
  - Face ID (`FaceIdSettingsPage`, `FaceIdScanPage`) → `MEM-005`
  - Thông báo (`CoachNotificationsPage`, `NotificationRouter`) → `MEM-008`
