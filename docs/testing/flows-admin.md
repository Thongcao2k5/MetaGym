# Danh mục toàn bộ luồng nghiệp vụ Admin Web (`ADM-001` – `ADM-025`)

- **Repository:** `MetaGym-cleanup` (nhánh `codex/develop-cleanup`, nền `5d0e8bbf6d2588a69b71610cbb85bf46dd298304`)
- **Phạm vi vai trò:** Chỉ **Admin** trong phạm vi chính thức 3 vai trò (**Admin, Coach, Member**).
- **Tài liệu liên quan:** `docs/testing/flows-member.md` (`MEM-001`–`MEM-027`), `docs/testing/flows-coach.md` (`COA-001`–`COA-020`).
- **Tài liệu nguồn đối chiếu:** `admin-web/src/main.js`, `admin-web/src/state/router.js`, `admin-web/src/components/layout.js`, `admin-web/src/pages/**`, `mobile-app/lib/features/admin/presentation/admin_home_page.dart`, các tệp route `backend/src/modules/**`, `backend/src/routes/**` và bằng chứng kiểm thử tới vòng **8E2**.

## 1. Phạm vi loại trừ & nguyên tắc không suy rộng `AG-08`

### 1.1. Mục menu/route loại khỏi danh sách luồng kiểm thử (`ADM-xxx`)
Để giữ đúng phạm vi 3 vai trò chính thức (**Admin, Coach, Member**) và tách bạch luồng nghiệp vụ khỏi trang tham chiếu nội bộ, **2 route sau được ghi nhận loại trừ rõ ràng** (không cấp ID `ADM-xxx` và không đưa vào tổng số luồng kiểm thử):
1. **`#/admin/staff`** (`admin-web/src/pages/staff.js`, `backend/src/modules/users/staff.routes.js`): **Loại khỏi danh sách kiểm thử** vì vai trò `Staff` chưa triển khai trong phạm vi chính thức.
2. **`#/admin/design`** (`admin-web/src/pages/design-system.js`): Trang tra cứu thư viện giao diện (UI Kit) nội bộ, không phải luồng nghiệp vụ vận hành.

### 1.2. Nguyên tắc không suy rộng kết quả `AG-08`
> **Quan trọng:** Bằng chứng QA trình duyệt thật ở Vòng 3 (báo cáo QA ngoài Git: vòng 3 Antigravity, kiểm tra web AG-08) và kiểm thử/build vòng `6B` (báo cáo QA ngoài Git: `round6/6B`: `78/78` bài unit/UI tự động + Vite build) **CHỈ xác nhận** đăng nhập Admin Web (`ADM-001`), tải KPI/biểu đồ Dashboard (`ADM-003`) và bộ kiểm thử tự động cục bộ. **KHÔNG suy rộng** kết quả `AG-08` sang toàn bộ các luồng CRUD, đối soát, chuyển Coach, sự cố hay hoàn tiền còn lại (`ADM-002`, `ADM-004`–`ADM-025`).

### 1.3. Phân tầng bằng chứng & tách số luồng khỏi số test case
- Quản lý **`25` luồng nghiệp vụ Admin độc lập (`ADM-001` → `ADM-025`)**; không cộng số test case tự động vào tổng số luồng và không đếm trùng khi 1 luồng có nhiều tab/alias route.
- Phân tầng bằng chứng:
  - **`Test tự động cục bộ`:** `admin-web/test/*.test.js`, `mobile-app/test/features/admin/admin_home_page_test.dart`, unit test backend và **`PG QA`** (`backend/test/*.postgres.test.js` trên DB sạch `gym_tests` — `423/424`, báo cáo QA ngoài Git: `round7/7A`).
  - **`QA cục bộ`:** Kiểm thử trực tiếp trên trình duyệt Admin Web QA (`localhost:5173`, Vòng 2/3) — hiện chỉ xác nhận `ADM-001` và `ADM-003`.
  - **`Tích hợp thật`:** Staging HTTPS, camera/quầy Face ID thật, Supabase Storage thật (`#364`), FCM/SMTP thật (báo cáo QA ngoài Git: `round8/8B`).

### 1.4. Quy ước trạng thái luồng
- `Đạt (QA cục bộ)` — đã xác nhận trên trình duyệt/API QA cục bộ (`ADM-001`, `ADM-003`).
- `Đạt một phần (Chặn tích hợp thật)` — có test tự động cục bộ, nhưng phụ thuộc dịch vụ ngoài chưa cấu hình (`FCM`, `Supabase Storage`, `SMTP`).
- `Chỉ có Mock/PG cục bộ` — có test tự động cục bộ (`admin-web/test/` và/hoặc `PG QA`), **chưa** kiểm chứng thủ công đầy đủ trên trình duyệt QA/staging thật.
- `Chặn (Thiếu hạ tầng)` — chưa thể kiểm chứng vận hành thực tế do thiếu thiết bị/khóa hạ tầng thật (`Face ID` Kiosk).

## 2. Bảng tổng hợp 25 luồng nghiệp vụ Admin (`ADM-001` – `ADM-025`)

| ID | Nhóm menu | Tên luồng | Ưu tiên | Route Admin Web / Mobile | Mã dùng chung & Tham chiếu `MEM`/`COA` | Trạng thái |
|---|---|---|---|---|---|---|
| **ADM-001** | Auth | Đăng nhập, khôi phục phiên, xử lý `401`, đăng xuất Admin Web & chặn trên Mobile | P0 | `#/admin/login`, Flutter `/admin` | `SHARED-AUTH` (`MEM-002`, `COA-001`) | Đạt (QA cục bộ) |
| **ADM-002** | Tài khoản | Hồ sơ Quản trị viên & đổi mật khẩu thu hồi phiên cũ | P1 | `#/admin/profile` | `SHARED-PROFILE` (`MEM-004`, `COA-002`) | Chỉ có Mock/PG cục bộ |
| **ADM-003** | Vận hành | Tổng quan vận hành — Dashboard KPI, cảnh báo & so sánh kỳ (`AG-08`) | P0 | `#/admin/dashboard` | `Riêng Admin` | Đạt (QA cục bộ) |
| **ADM-004** | Hệ thống | Thông báo vận hành & phát thông báo Broadcast | P1 | `#/admin/notification` | `SHARED-NOTIF` (`MEM-008`, `COA-005`) | Đạt một phần (Chặn tích hợp thật) |
| **ADM-005** | Quầy & KH | Quản lý tài khoản Hội viên, gói Gym, mật khẩu tạm, khóa/mở & mẫu Face ID | P0 | `#/admin/members`, `#/admin/accounts?role=MEMBER`, `#/admin/plan-entitlements` | `SHARED-ADMIN-REF` (`MEM-001`, `MEM-004`, `MEM-009`) | Chỉ có Mock/PG cục bộ |
| **ADM-006** | Nhân sự & Coach | Quản lý tài khoản Huấn luyện viên, trần 8 suất, mật khẩu tạm & khóa D1 | P0 | `#/admin/coaches`, `#/admin/accounts?role=COACH` | `SHARED-COACHING` (`COA-001`, `COA-002`, `COA-007`) | Chỉ có Mock/PG cục bộ |
| **ADM-007** | Nhân sự & Coach | Lịch làm việc & ca trực Coach tổng hợp (Ngày/Tuần/Tháng) | P1 | `#/admin/coach-schedule` | `SHARED-BOOKINGS` (`COA-011`, `COA-012`, `MEM-016`) | Chỉ có Mock/PG cục bộ |
| **ADM-008** | Nhân sự & Coach | Quản lý quan hệ Hội viên–Coach & lịch sử chuyển Coach | P0 | `#/admin/relationships`, `#/admin/coach-transfers` | `SHARED-COACHING` (`MEM-014`, `MEM-015`, `COA-007`) | Chỉ có Mock/PG cục bộ |
| **ADM-009** | Vận hành | Xử lý kết thúc sớm & phân xử tranh chấp quá 72h (D5) | P0 | `#/admin/terminations`, `#/admin/relationships?tab=terminations` | `SHARED-COACHING` (`MEM-015`, `COA-009`) | Chỉ có Mock/PG cục bộ |
| **ADM-010** | Vận hành | Xử lý sự cố khóa Coach (`COACH_LOCKED` — D1/D2) & chuyển Coach cộng bù | P0 | `#/admin/coach-incidents` (`#/admin/incidents`) | `SHARED-COACHING` (`MEM-015`, `COA-006`, `COA-007`) | Chỉ có Mock/PG cục bộ |
| **ADM-011** | Vận hành | Tạo & đối soát hoàn tiền mô phỏng gói Coach (D3) | P0 | `#/admin/simulated-refunds`, `#/admin/incidents?tab=refunds` | `SHARED-ADMIN-REF` (`MEM-010`, `MEM-015`) | Chỉ có Mock/PG cục bộ |
| **ADM-012** | Quầy & KH | Thu tiền gói Gym tại quầy, lịch sử giao dịch & đảo giao dịch (D6) | P0 | `#/admin/payments` | `SHARED-ADMIN-REF` (`MEM-010`, `MEM-011`) | Chỉ có Mock/PG cục bộ |
| **ADM-013** | Quầy & KH | Điểm danh Face ID liên tục tại quầy & xoay mã check-in (`AG-12`) | P1 | `#/admin/face-checkin` | `SHARED-ADMIN-REF` (`MEM-005`, `MEM-019`) | Chặn (Thiếu hạ tầng) |
| **ADM-014** | Gói & Ưu đãi | Quản trị danh mục Gói Gym (giá, thời hạn, đợt bán, ảnh thẻ 2 mặt) | P0 | `#/admin/plans` | `SHARED-ADMIN-REF` (`MEM-009`, `MEM-010`) | Chỉ có Mock/PG cục bộ |
| **ADM-015** | Gói & Ưu đãi | Quản trị danh mục Gói Coach & hội viên đang dùng gói Coach | P0 | `#/admin/coach-packages`, `#/admin/coach-entitlements` | `SHARED-COACHING` (`MEM-013`, `COA-008`) | Chỉ có Mock/PG cục bộ |
| **ADM-016** | Gói & Ưu đãi | Quản trị Voucher khuyến mãi VND/%, điều kiện & banner WebP | P1 | `#/admin/vouchers` | `SHARED-ADMIN-REF` (`MEM-010`, `MEM-012`) | Chỉ có Mock/PG cục bộ |
| **ADM-017** | Cơ sở & ND | Quản trị Thiết bị phòng tập & Thư viện bài tập/video | P1 | `#/admin/equipment`, `#/admin/exercises` | `SHARED-CATALOG` (`MEM-007`, `COA-004`) | Chỉ có Mock/PG cục bộ |
| **ADM-018** | Cơ sở & ND | Quản trị danh mục Thực phẩm & kcal/100g | P1 | `#/admin/nutrition-foods` (`#/admin/foods`) | `SHARED-WEEKLY-PLANS` (`MEM-020`, `COA-014`) | Chỉ có Mock/PG cục bộ |
| **ADM-019** | Cơ sở & ND | Quản trị Tin tức, danh mục bài viết, tác giả & tin nổi bật | P2 | `#/admin/news` | `SHARED-CATALOG` (`MEM-006`) | Chỉ có Mock/PG cục bộ |
| **ADM-020** | Kho Media | Thư viện ảnh, bộ sưu tập, chỉnh sửa ảnh, xóa sạch & đồng bộ Supabase | P1 | `#/admin/media-library` | `SHARED-CATALOG` (`MEM-024`, `COA-010`) | Đạt một phần (Chặn tích hợp thật) |
| **ADM-021** | Kho Media | Chia sẻ liên kết ảnh bảo mật & cấp khóa API tích hợp Media | P2 | `#/admin/media-sharing` | `Riêng Admin` | Chỉ có Mock/PG cục bộ |
| **ADM-022** | Kho Media | Thống kê lưu trữ, hạn mức, dọn tệp mồ côi & cấu hình Media/WebP/SMTP | P2 | `#/admin/media-analytics`, `#/admin/media-settings` | `Riêng Admin` | Đạt một phần (Chặn tích hợp thật) |
| **ADM-023** | Hệ thống | Cập nhật Thông tin phòng gym công khai (ảnh bìa, mô tả, nội quy) | P2 | `#/admin/gym` | `SHARED-CATALOG` (`MEM-007`, `COA-004`) | Chỉ có Mock/PG cục bộ |
| **ADM-024** | Hệ thống | Quản trị Thông tin hệ thống (chính sách, điều khoản, icon, thanh toán) | P1 | `#/admin/system-info` | `SHARED-AUTH` (`MEM-001`, `MEM-010`) | Chỉ có Mock/PG cục bộ |
| **ADM-025** | Hệ thống | Nhật ký hệ thống (Audit Logs) & bất biến quyền riêng tư (T18) | P0 | `#/admin/audit-logs` | `SHARED-ADMIN-REF` (`MEM-022`, `MEM-025`, `COA-018`) | Chỉ có Mock/PG cục bộ |

## 3. Bảng tham chiếu chéo `ADM-xxx` ↔ `COA-xxx` / `MEM-xxx`

| Mã nhóm | Luồng Admin (`ADM-xxx`) | Luồng Coach (`COA-xxx`) | Luồng Member (`MEM-xxx`) | Vai trò riêng Admin (không đếm trùng) |
|---|---|---|---|---|
| `SHARED-AUTH` | `ADM-001`, `ADM-024` | `COA-001` | `MEM-001`, `MEM-002`, `MEM-010` | Phiên Admin Web, màn chặn `/admin` trên Flutter, xuất bản chính sách/điều khoản/phương thức thanh toán. |
| `SHARED-PROFILE` | `ADM-002` | `COA-002` | `MEM-004` | Đổi mật khẩu Admin tự thu hồi phiên cũ. |
| `SHARED-NOTIF` | `ADM-004` | `COA-005` | `MEM-008` | Theo dõi cảnh báo sự cố/tranh chấp và phát Broadcast. |
| `SHARED-COACHING` | `ADM-006`, `ADM-008`, `ADM-009`, `ADM-010`, `ADM-015` | `COA-001`, `COA-002`, `COA-006`, `COA-007`, `COA-008`, `COA-009` | `MEM-013`, `MEM-014`, `MEM-015` | Quản trị khóa Coach D1, trần 8 suất, chuyển Coach D2, tranh chấp 72h D5, danh mục gói Coach. |
| `SHARED-BOOKINGS` | `ADM-007` | `COA-011`, `COA-012` | `MEM-016` | Xem tổng hợp ca trực/lịch rảnh–bận toàn bộ Coach. |
| `SHARED-WEEKLY-PLANS` | `ADM-018` | `COA-014` | `MEM-020` | CRUD danh mục thực phẩm kcal/100g đầu vào cho thực đơn tuần. |
| `SHARED-CATALOG` | `ADM-017`, `ADM-019`, `ADM-020`, `ADM-023` | `COA-004`, `COA-010` | `MEM-006`, `MEM-007`, `MEM-024` | CRUD thiết bị, bài tập, tin tức, phòng gym & quản trị kho ảnh/Supabase. |
| `SHARED-ADMIN-REF` | `ADM-005`, `ADM-011`, `ADM-012`, `ADM-013`, `ADM-014`, `ADM-016`, `ADM-025` | `COA-018` | `MEM-001`, `MEM-004`, `MEM-005`, `MEM-009`, `MEM-010`, `MEM-011`, `MEM-012`, `MEM-019`, `MEM-022`, `MEM-025` | Quản lý hội viên, hoàn tiền mô phỏng D3, thu tại quầy/đảo D6, Face check-in, gói Gym, voucher, audit & bất biến T18. |
| `Riêng Admin` | `ADM-003`, `ADM-021`, `ADM-022` | — | — | Dashboard KPI, chia sẻ/khóa API Media, thống kê/cấu hình lưu trữ & SMTP. |

## 4. Đặc tả chi tiết 25 luồng nghiệp vụ Admin Web

### ADM-001 · Đăng nhập, khôi phục phiên, xử lý `401`, đăng xuất Admin Web & chặn trên Mobile
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-AUTH` · **Tham chiếu:** `MEM-002`, `COA-001`
- **Menu & Route:** `#/admin/login` (Admin Web), `/admin` (Flutter) · `admin-web/src/pages/login.js`, `admin-web/src/main.js`, `mobile-app/lib/features/admin/presentation/admin_home_page.dart`
- **API Backend:** `POST /api/v1/auth/sessions`, `DELETE /api/v1/auth/sessions/current`, `GET /api/v1/users/me` (`backend/src/modules/auth/auth.routes.js`, `backend/src/modules/users/users.routes.js`)
- **Điều kiện tiên quyết:** Có tài khoản vai trò `ADMIN`.
- **Các bước chính:**
  1. Truy cập Admin Web chưa đăng nhập → bị chuyển về `#/admin/login` (lưu `returnUrl`).
  2. Đăng nhập bằng tài khoản `ADMIN` → gọi `/users/me`, vào đúng `returnUrl` hoặc `#/admin/dashboard`.
  3. Khi token hết hạn (`401`), tự xóa phiên và quay lại `#/admin/login?expired=1`.
  4. Trên ứng dụng di động Flutter, đăng nhập `ADMIN` → hiện màn hướng dẫn chỉ dùng Web Admin và nút đăng xuất.
- **Kỳ vọng đạt:** Không cho vai trò `MEMBER`/`COACH` truy cập Admin Web; đăng xuất dừng polling thông báo, đóng modal/drawer và xóa token.
- **Biến thể lỗi / biên:** Sai mật khẩu (`401`), mất kết nối backend (hiện modal lỗi kết nối + retry), token hết hạn giữa phiên.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/shell-and-auth.test.js`, `mobile-app/test/features/admin/admin_home_page_test.dart`, `backend/test/session.postgres.test.js`
  - `QA cục bộ`: Đăng nhập Admin Web trên trình duyệt QA ổ `F:` (báo cáo QA ngoài Git: vòng 3 Antigravity, kiểm tra web AG-08, báo cáo QA ngoài Git: `round6/6B`).
  - `Tích hợp thật`: Chưa kiểm thử trên staging HTTPS thật.
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Còn cần rà trên URL staging HTTPS.

### ADM-002 · Hồ sơ Quản trị viên & đổi mật khẩu thu hồi phiên cũ
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-PROFILE` · **Tham chiếu:** `MEM-004`, `COA-002`
- **Menu & Route:** `#/admin/profile` · `admin-web/src/pages/profile.js`
- **API Backend:** `GET/PATCH /api/v1/users/me`, `PATCH /api/v1/users/me/password` (`backend/src/modules/users/users.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Mở `#/admin/profile`, xem thông tin tài khoản, đổi mật khẩu mới và xác nhận các phiên cũ bị thu hồi.
- **Kỳ vọng đạt:** Thông tin hiển thị đúng, đổi mật khẩu thành công buộc đăng nhập lại bằng mật khẩu mới.
- **Biến thể lỗi / biên:** Mật khẩu cũ sai, mật khẩu mới không đạt chuẩn, lỗi mạng khi gửi.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `backend/test/users.postgres.test.js`, `backend/test/web-admin-t7-auth-audit-chat.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm chứng thủ công trên trình duyệt QA (không suy rộng từ `AG-08`).
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần chạy kiểm thử thủ công trên trình duyệt QA/staging.

### ADM-003 · Tổng quan vận hành — Dashboard KPI, cảnh báo & so sánh kỳ (`AG-08`)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `Riêng Admin`
- **Menu & Route:** Vận hành → Tổng quan (`#/admin/dashboard`) · `admin-web/src/pages/dashboard.js`
- **API Backend:** `GET /api/v1/admin/dashboard`, `GET /api/v1/admin/dashboard/compare` (`backend/src/modules/system/dashboard.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:**
  1. Mở `#/admin/dashboard`.
  2. Xem KPI doanh thu, hội viên, cảnh báo vận hành, biểu đồ Chart.js.
  3. Đổi khoảng thời gian/so sánh kỳ (`compare`).
- **Kỳ vọng đạt:** Không lỗi console/mạng, biểu đồ render sạch, chuyển kỳ cập nhật đúng dữ liệu; nếu lỗi kết nối hiện skeleton + toast + nút thử lại.
- **Biến thể lỗi / biên:** Khoảng thời gian không có dữ liệu (hiển thị 0/trống sạch), lỗi API dashboard.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/dashboard-analytics.test.js`, `backend/test/dashboard-analytics.test.js`, `backend/test/dashboard-compare.test.js`, `backend/test/web-admin-t15-dashboard.postgres.test.js`
  - `QA cục bộ`: **Đạt `AG-08` riêng cho Dashboard** (báo cáo QA ngoài Git: vòng 3 Antigravity, kiểm tra web AG-08, báo cáo QA ngoài Git: `round6/6B`).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · **Không suy rộng** sang các trang CRUD/đối soát khác (`ADM-002`, `ADM-004`–`ADM-025`).

### ADM-004 · Thông báo vận hành & phát thông báo Broadcast
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-NOTIF` · **Tham chiếu:** `MEM-008`, `COA-005`
- **Menu & Route:** `#/admin/notification` · `admin-web/src/pages/notification.js`
- **API Backend:** `GET /api/v1/admin/notifications/broadcasts`, `POST /api/v1/admin/notifications/broadcast` (`backend/src/routes/notifications.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập; gửi push thật cần cấu hình `FCM_*` ở backend và `google-services.json` ở app.
- **Các bước chính:** Xem hàng đợi sự cố/tranh chấp trên chuông & trang thông báo; soạn thông báo Broadcast chọn nhóm nhận (`MEMBER`/`COACH`/tất cả) và gửi.
- **Kỳ vọng đạt:** Lưu bản ghi broadcast, phát thông báo in-app đúng đối tượng và không lỗi khi thiếu token FCM.
- **Biến thể lỗi / biên:** Tiêu đề/nội dung rỗng, lỗi gửi lặp, thiếu cấu hình FCM (`AG-12`).
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/notifications-broadcast.test.js`, `backend/test/notifications.test.js`, `backend/test/phase-e-notifications.postgres.test.js`
  - `Tích hợp thật`: Thiếu `FCM_*` và `mobile-app/android/app/google-services.json` (`AG-12`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chưa kiểm thử push FCM thật trên thiết bị Android (`AG-12`).

### ADM-005 · Quản lý tài khoản Hội viên, gói Gym, mật khẩu tạm, khóa/mở & mẫu Face ID
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-ADMIN-REF` · **Tham chiếu:** `MEM-001`, `MEM-004`, `MEM-009`
- **Menu & Route:** Quầy & Khách hàng → Hội viên (`#/admin/members`, alias `#/admin/accounts?role=MEMBER`, tab `#/admin/plan-entitlements`) · `admin-web/src/pages/accounts.js`, `admin-web/src/pages/member-face-template.js`
- **API Backend:** `GET/POST /api/v1/admin/members`, `GET/PATCH /api/v1/admin/users/:userId`, `GET /api/v1/admin/users/:userId/lock-preview`, `PATCH /api/v1/admin/users/:userId/status`, `POST /api/v1/admin/users/:userId/password-resets`, `GET /api/v1/admin/members/:memberId/memberships`, `PUT /api/v1/face-id/admin/members/:memberId/template` (`backend/src/modules/users/admin-users.routes.js`, `backend/src/modules/payments/payments.routes.js`, `backend/src/modules/face-id/face-id.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Lọc/tìm hội viên, tạo mới hoặc sửa thông tin, xem tab hội viên gói Gym, cấp mật khẩu tạm 1 lần, xem trước tác động (`lock-preview`) trước khi khóa/mở, hoặc cập nhật mẫu Face ID.
- **Kỳ vọng đạt:** Khóa/mở cập nhật đúng trạng thái quan hệ/phiên; cấp mật khẩu tạm chỉ hiện 1 lần và ghi audit log.
- **Biến thể lỗi / biên:** Email trùng, khóa hội viên đang có gói/quan hệ `ACTIVE`, lỗi tải `lock-preview`, tắt Face ID (`enableFaceId: false`).
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/members-merged.test.js`, `admin-web/test/account-status.test.js`, `backend/test/admin-users.postgres.test.js`, `backend/test/admin-account-passwords.postgres.test.js`, `backend/test/admin-member-update.test.js`, `backend/test/admin-memberships-expiring.test.js`, `backend/test/web-admin-t9-accounts-locks.postgres.test.js`, `backend/test/web-admin-users-filters.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công đầy đủ trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần chạy CRUD/lock-preview thủ công trên trình duyệt QA/staging (và kiểm tra Face ID template khi bật `AG-12`).

### ADM-006 · Quản lý tài khoản Huấn luyện viên, trần 8 suất, mật khẩu tạm & khóa D1
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `COA-001`, `COA-002`, `COA-007`
- **Menu & Route:** Nhân sự & Coach → Huấn luyện viên (`#/admin/coaches`, alias `#/admin/accounts?role=COACH`) · `admin-web/src/pages/accounts.js`
- **API Backend:** `POST /api/v1/admin/coaches`, `POST /api/v1/admin/coaches/:coachId/password-resets`, `GET /api/v1/admin/users/:userId/lock-preview`, `PATCH /api/v1/admin/users/:userId/status`, `POST/DELETE /api/v1/admin/users/:userId/avatar` (`backend/src/modules/users/admin-users.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Tạo/sửa hồ sơ Coach và ảnh WebP, xem công suất học viên (trần cứng 8 suất), cấp mật khẩu tạm, xem trước tác động D1 và khóa/mở Coach.
- **Kỳ vọng đạt:** Khóa Coach có học viên `ACTIVE` chuyển quan hệ sang đóng băng `COACH_LOCKED` và tạo sự cố tương ứng (`ADM-010`).
- **Biến thể lỗi / biên:** Ảnh quá lớn/sai định dạng, khóa Coach đang có lịch/học viên, mở khóa lại.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/account-status.test.js`, `backend/test/web-admin-t9-accounts-locks.postgres.test.js`, `backend/test/admin-account-passwords.postgres.test.js`, `backend/test/coach-capacity.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công đầy đủ trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử thủ công khóa D1 và đồng bộ sang app Coach/Member trên staging.

### ADM-007 · Lịch làm việc & ca trực Coach tổng hợp (Ngày/Tuần/Tháng)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-BOOKINGS` · **Tham chiếu:** `COA-011`, `COA-012`, `MEM-016`
- **Menu & Route:** Nhân sự & Coach → Lịch trực Coach (`#/admin/coach-schedule`) · `admin-web/src/pages/coach-schedule.js`
- **API Backend:** `GET /api/v1/admin/coach-schedule/overview` (`backend/src/modules/coaching/coach-calendar.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Mở `#/admin/coach-schedule`, chuyển chế độ Ngày/Tuần/Tháng, lọc theo khung giờ để xem số Coach trong ca, đang rảnh hoặc đang bận.
- **Kỳ vọng đạt:** Số liệu khớp `work-slots`, `blocks` và lịch đặt của Coach.
- **Biến thể lỗi / biên:** Ngày không có Coach trực, lỗi API calendar.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/coach-schedule.test.js`, `backend/test/coach-calendar.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần đối chiếu trực tiếp dữ liệu lịch Coach trên trình duyệt QA.

### ADM-008 · Quản lý quan hệ Hội viên–Coach & lịch sử chuyển Coach
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-014`, `MEM-015`, `COA-007`
- **Menu & Route:** Nhân sự & Coach → Hội viên – Coach (`#/admin/relationships`), Chuyển Coach (`#/admin/coach-transfers`) · `admin-web/src/pages/relationships.js`
- **API Backend:** `GET /api/v1/admin/relationships`, `GET /api/v1/admin/relationships/:relationshipId`, `GET/POST /api/v1/admin/coach-transfers` (`backend/src/modules/coaching/coaching.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Lọc quan hệ theo trạng thái (`ACTIVE`/`PAUSED`/`ENDED`), xem chi tiết quan hệ, thực hiện chuyển Coach trực tiếp và tra cứu lịch sử chuyển Coach kèm lý do & số ngày cộng bù.
- **Kỳ vọng đạt:** Không vượt trần 8 học viên của Coach nhận; lịch sử chuyển ghi vết đầy đủ vào audit log.
- **Biến thể lỗi / biên:** Coach nhận đầy suất/đang bị khóa, chuyển trùng Coach hiện tại.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/web-admin-t12-t14-ui.test.js`, `backend/test/web-admin-t12-relationships-d5.postgres.test.js`, `backend/test/web-admin-t13-incidents-transfer.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng chuyển Coach trực tiếp trên trình duyệt QA/staging.

### ADM-009 · Xử lý kết thúc sớm & phân xử tranh chấp quá 72h (D5)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-015`, `COA-009`
- **Menu & Route:** Vận hành → Tranh chấp 72h (`#/admin/terminations`, `#/admin/relationships?tab=terminations`) · `admin-web/src/pages/terminations.js`
- **API Backend:** `GET /api/v1/admin/termination-requests`, `PATCH /api/v1/admin/termination-requests/:requestId` (`backend/src/modules/coaching/coaching.routes.js`)
- **Điều kiện tiên quyết:** Có yêu cầu kết thúc sớm hoặc tranh chấp quá hạn 72 giờ.
- **Các bước chính:** Mở hàng chờ tranh chấp, xem lịch sử yêu cầu của Member/Coach, nhập quyết định phân xử và xác nhận.
- **Kỳ vọng đạt:** Trạng thái quan hệ & quyền lợi cập nhật đồng bộ sang `MEM-015` và `COA-009`; ghi audit log.
- **Biến thể lỗi / biên:** Yêu cầu đã được xử lý trước đó (`409`), thiếu lý do phân xử.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/web-admin-t12-t14-ui.test.js`, `backend/test/web-admin-t12-relationships-d5.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng luồng phân xử D5 trên trình duyệt QA/staging.

### ADM-010 · Xử lý sự cố khóa Coach (`COACH_LOCKED` — D1/D2) & chuyển Coach cộng bù
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-015`, `COA-006`, `COA-007`
- **Menu & Route:** Vận hành → Sự cố Coach (`#/admin/coach-incidents`, alias `#/admin/incidents`) · `admin-web/src/pages/incidents.js`
- **API Backend:** `GET /api/v1/admin/coach-incidents`, `GET /api/v1/admin/coach-incidents/:incidentId/eligible-coaches`, `POST /api/v1/admin/coach-incidents/:incidentId/transfer` (`backend/src/modules/coaching/coach-incidents.routes.js`)
- **Điều kiện tiên quyết:** Có sự cố `COACH_LOCKED` phát sinh từ việc khóa Coach (`ADM-006`).
- **Các bước chính:** Mở danh sách sự cố, xem Coach đủ điều kiện nhận (`eligible-coaches`), thực hiện chuyển Coach kèm cộng bù ngày đóng băng.
- **Kỳ vọng đạt:** Chỉ hiển thị Coach còn suất & đang hoạt động; cập nhật đúng ngày hết hạn cộng bù; đóng sự cố và ghi audit log.
- **Biến thể lỗi / biên:** Không còn Coach đủ điều kiện, chuyển trùng sự cố đã xử lý.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/web-admin-t12-t14-ui.test.js`, `backend/test/web-admin-t13-incidents-transfer.postgres.test.js` *(đã sửa teardown khôi phục gói ở vòng 7A)*
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng quy trình D1/D2 trên trình duyệt QA/staging.

### ADM-011 · Tạo & đối soát hoàn tiền mô phỏng gói Coach (D3)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-ADMIN-REF` · **Tham chiếu:** `MEM-010`, `MEM-015`
- **Menu & Route:** Vận hành → Hoàn tiền Coach (`#/admin/simulated-refunds`, `#/admin/incidents?tab=refunds`) · `admin-web/src/pages/incidents.js`
- **API Backend:** `GET /api/v1/admin/simulated-refunds`, `POST /api/v1/admin/coach-incidents/:incidentId/simulated-refunds` (`backend/src/modules/coaching/coach-incidents.routes.js`)
- **Điều kiện tiên quyết:** Có sự cố khóa Coach đủ điều kiện hoàn tiền mô phỏng.
- **Các bước chính:** Từ sự cố Coach, tạo bút toán hoàn tiền mô phỏng; tra cứu và đối soát trên tab `Hoàn tiền Coach`.
- **Kỳ vọng đạt:** Chống tạo trùng hoàn tiền cho cùng sự cố; ghi rõ trạng thái mô phỏng (không chuyển tiền thật qua cổng).
- **Biến thể lỗi / biên:** Hoàn tiền lặp cho sự cố đã đóng, thiếu lý do.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/web-admin-t12-t14-ui.test.js`, `backend/test/web-admin-t14-simulated-refunds.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Lưu ý đây là hoàn tiền mô phỏng nội bộ, không thay thế refund cổng thanh toán thật.

### ADM-012 · Thu tiền gói Gym tại quầy, lịch sử giao dịch & đảo giao dịch (D6)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-ADMIN-REF` · **Tham chiếu:** `MEM-010`, `MEM-011`
- **Menu & Route:** Quầy & Khách hàng → Thu tại quầy (`#/admin/payments`) · `admin-web/src/pages/payments.js`
- **API Backend:** `GET /api/v1/admin/payments`, `GET/PATCH /api/v1/admin/payments/:paymentId`, `POST /api/v1/admin/front-desk-payments`, `POST /api/v1/admin/payments/:paymentId/void-reversal` (`backend/src/modules/payments/payments.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập, có hội viên và gói Gym đang mở bán.
- **Các bước chính:** Tạo giao dịch thu tại quầy (tùy chọn áp voucher), xem lịch sử giao dịch, thực hiện đảo giao dịch (`void-reversal`) trong cửa sổ hợp lệ D6.
- **Kỳ vọng đạt:** Chống thu trùng bằng `idempotency-key`; đảo giao dịch khôi phục đúng trạng thái/hạn gói Gym; ghi audit log.
- **Biến thể lỗi / biên:** Quá hạn cửa sổ điều chỉnh (`PAYMENT_ADJUSTMENT_WINDOW_EXPIRED`), đảo giao dịch không phải `FRONT_DESK`/`SUCCESS`, voucher hết hạn.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/payments.test.js`, `backend/test/web-admin-t11-payments-d6.postgres.test.js`, `backend/test/payments-voucher-loyalty.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công thu tại quầy & đảo D6 trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần chạy đối chiếu thực tế cùng `MEM-010`/`MEM-011` trên staging (`AG-07`).

### ADM-013 · Điểm danh Face ID liên tục tại quầy & xoay mã check-in (`AG-12`)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-ADMIN-REF` · **Tham chiếu:** `MEM-005`, `MEM-019`
- **Menu & Route:** Quầy & Khách hàng → Điểm danh Face ID (`#/admin/face-checkin`) · `admin-web/src/pages/face-checkin.js`, `admin-web/src/pages/face-presence.js`
- **API Backend:** `GET /api/v1/gym-visits/admin/today`, `GET /api/v1/admin/gym-checkin-code`, `POST /api/v1/admin/gym-checkin-code/rotate`, `POST /api/v1/gym-visits/face-check-in` (`backend/src/modules/memberships/gym-visits.routes.js`)
- **Điều kiện tiên quyết:** Thiết bị quầy có webcam/camera và backend bật `ENABLE_FACE_ID` + `FACE_ID_ENCRYPTION_KEY`.
- **Các bước chính:** Mở màn quầy quét khuôn mặt liên tục, xem danh sách hội viên có mặt hôm nay, xoay mã check-in khi cần.
- **Kỳ vọng đạt:** Điểm danh đúng hội viên có gói `ACTIVE`, từ chối người không khớp/gói hết hạn, không treo khi thiếu camera.
- **Biến thể lỗi / biên:** Môi trường tắt Face ID (`enableFaceId: false`), từ chối quyền webcam, hội viên gói hết hạn.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/face-checkin-web.test.js`, `backend/test/face-checkin-web.test.js`, `backend/test/gym-visits.test.js`
  - `QA cục bộ`: Xác nhận `enableFaceId: false` (báo cáo QA ngoài Git: `round8/8B`).
  - `Tích hợp thật`: Thiếu camera quầy và `FACE_ID_ENCRYPTION_KEY` thử (`AG-12`).
- **Trạng thái & khoảng trống:** **Chặn (Thiếu hạ tầng)** · Chờ thiết bị camera quầy & key Face ID thử (`AG-12`).

### ADM-014 · Quản trị danh mục Gói Gym (giá, thời hạn, đợt bán, ảnh thẻ 2 mặt)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-ADMIN-REF` · **Tham chiếu:** `MEM-009`, `MEM-010`
- **Menu & Route:** Gói & Ưu đãi → Gói Gym (`#/admin/plans`) · `admin-web/src/pages/plans.js`
- **API Backend:** `GET/POST /api/v1/admin/membership-plans`, `PATCH /api/v1/admin/membership-plans/:planId` (`backend/src/modules/memberships/membership-plans.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Xem danh sách gói, tạo/sửa giá, thời hạn, trạng thái mở bán, đợt bán và ảnh thẻ 2 mặt WebP.
- **Kỳ vọng đạt:** Gói `INACTIVE` bị ẩn khỏi Member (`MEM-009`); thay đổi giá không ảnh hưởng gói hội viên đã mua trước đó.
- **Biến thể lỗi / biên:** Giá/thời hạn âm, ảnh sai định dạng, lỗi upload Supabase Storage.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/packages.test.js`, `backend/test/web-admin-t10-packages.postgres.test.js`, `backend/test/membership-plan-cards.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công đầy đủ trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng đồng bộ bật/tắt gói sang app Member trên staging.

### ADM-015 · Quản trị danh mục Gói Coach & hội viên đang dùng gói Coach
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-013`, `COA-008`
- **Menu & Route:** Gói & Ưu đãi → Gói Coach (`#/admin/coach-packages`), Hội viên gói Coach (`#/admin/coach-entitlements`) · `admin-web/src/pages/coach-packages.js`
- **API Backend:** `GET/POST /api/v1/admin/coach-packages`, `PATCH /api/v1/admin/coach-packages/:code`, `GET /api/v1/admin/coach-entitlements` (`backend/src/modules/coaching/coach-packages.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Tạo/sửa danh mục gói Coach (số buổi, giá niêm yết, trạng thái); xem danh sách entitlement `ACTIVE`/`QUEUED`/đóng băng.
- **Kỳ vọng đạt:** Chỉ áp dụng giá/số buổi mới cho giao dịch mới; entitlement đang chạy giữ nguyên snapshot cũ.
- **Biến thể lỗi / biên:** Trùng mã gói, số buổi/giá không hợp lệ.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/packages.test.js`, `backend/test/web-admin-t10-packages.postgres.test.js`, `backend/test/coach-packages.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng khớp sang `MEM-013` và `COA-008` trên staging.

### ADM-016 · Quản trị Voucher khuyến mãi VND/%, điều kiện & banner WebP
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-ADMIN-REF` · **Tham chiếu:** `MEM-010`, `MEM-012`
- **Menu & Route:** Gói & Ưu đãi → Voucher (`#/admin/vouchers`) · `admin-web/src/pages/vouchers.js`
- **API Backend:** `GET/POST /api/v1/admin/vouchers`, `PATCH/DELETE /api/v1/admin/vouchers/:voucherId` (`backend/src/modules/payments/vouchers.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Tạo/sửa mã giảm giá theo số tiền hoặc `%`, đặt thời hạn, điều kiện đơn tối thiểu, banner WebP và bật/tắt hoặc xóa mã.
- **Kỳ vọng đạt:** Mã hợp lệ áp dụng được ở báo giá server (`MEM-010`/`MEM-012`); mã hết hạn/ngừng bật bị từ chối.
- **Biến thể lỗi / biên:** Trùng mã voucher, ngày kết thúc trước ngày bắt đầu, `%` vượt 100.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/vouchers.test.js`, `backend/test/vouchers.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng áp mã thật với cổng sandbox (`AG-07`).

### ADM-017 · Quản trị Thiết bị phòng tập & Thư viện bài tập/video
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-CATALOG` · **Tham chiếu:** `MEM-007`, `COA-004`
- **Menu & Route:** Cơ sở & Nội dung → Thiết bị (`#/admin/equipment`), Bài tập (`#/admin/exercises`) · `admin-web/src/pages/equipment.js`
- **API Backend:** `/api/v1/equipment`, `/api/v1/exercises` và các endpoint quản trị catalog (`backend/src/modules/training/catalog.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Thêm/sửa/ẩn thiết bị phòng tập, ảnh/icon; chuyển tab Bài tập để quản lý nhóm cơ, độ khó, liên kết thiết bị và video hướng dẫn.
- **Kỳ vọng đạt:** Thay đổi phản ánh sang danh mục trên app Member (`MEM-007`) và Coach (`COA-004`).
- **Biến thể lỗi / biên:** Thiếu tên/nhóm cơ, URL video không hợp lệ, lỗi xóa ảnh storage.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/web-admin-t16-t17-ui.test.js`, `admin-web/test/equipment-icons-ui.test.js`, `admin-web/test/exercise-videos-ui.test.js`, `backend/test/web-admin-t17-catalog-media.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử upload ảnh/video thật với Supabase Storage.

### ADM-018 · Quản trị danh mục Thực phẩm & kcal/100g
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-WEEKLY-PLANS` · **Tham chiếu:** `MEM-020`, `COA-014`
- **Menu & Route:** Cơ sở & Nội dung → Thực phẩm & kcal (`#/admin/nutrition-foods`, alias `#/admin/foods`) · `admin-web/src/pages/nutrition-foods.js`
- **API Backend:** `GET/POST /api/v1/admin/nutrition-foods`, `PATCH /api/v1/admin/nutrition-foods/:id` (`backend/src/modules/nutrition/structured-nutrition.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Tìm kiếm, thêm món ăn mới với chỉ số kcal/100g & macro, chỉnh sửa hoặc ngừng dùng.
- **Kỳ vọng đạt:** Món đang hoạt động xuất hiện khi Coach soạn thực đơn (`COA-014`) và Member ghi bữa ăn (`MEM-020`).
- **Biến thể lỗi / biên:** Trùng tên món, chỉ số kcal/macro âm.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/web-admin-t16-t17-ui.test.js`, `backend/test/web-admin-t16-nutrition-foods.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử thủ công trên trình duyệt QA.

### ADM-019 · Quản trị Tin tức, danh mục bài viết, tác giả & tin nổi bật
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `SHARED-CATALOG` · **Tham chiếu:** `MEM-006`
- **Menu & Route:** Cơ sở & Nội dung → Tin tức & Bài viết (`#/admin/news`) · `admin-web/src/pages/news.js`
- **API Backend:** `GET/POST /api/v1/admin/news`, `PATCH/DELETE /api/v1/admin/news/:articleId`, `GET/POST/PATCH/DELETE /api/v1/admin/news/categories`, `GET /api/v1/admin/news/authors` (`backend/src/modules/communication/news.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Tạo/sửa danh mục, soạn bài viết mới kèm ảnh đại diện/tác giả/gắn nổi bật, xuất bản hoặc xóa bài.
- **Kỳ vọng đạt:** Bài xuất bản hiển thị đúng ở Trang chủ Member (`MEM-006`); bài nháp/đã xóa không lộ công khai.
- **Biến thể lỗi / biên:** Thiếu tiêu đề/nội dung, xóa danh mục đang có bài, lỗi upload ảnh.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/news.test.js`, `backend/test/news.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử thủ công và ảnh bìa trên Supabase Storage thật.

### ADM-020 · Thư viện ảnh, bộ sưu tập, chỉnh sửa ảnh, xóa sạch & đồng bộ Supabase
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-CATALOG` · **Tham chiếu:** `MEM-024`, `COA-010`
- **Menu & Route:** Kho Media → Thư viện ảnh (`#/admin/media-library`) · `admin-web/src/pages/media-library.js`
- **API Backend:** `/api/v1/images/*`, `/api/v1/albums/:id/images`, `GET /api/v1/admin/storage/supabase-objects`, `POST /api/v1/admin/storage/sync-supabase` (`backend/src/modules/media/images.routes.js`, `backend/src/modules/media/image-collections.routes.js`, `backend/src/modules/media/image-admin.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập; đồng bộ kho thật cần `SUPABASE_URL`, `SUPABASE_SECRET_KEY`, `SUPABASE_STORAGE_BUCKET`.
- **Các bước chính:** Tải/cắt ảnh, quản lý thư mục/nhãn/bộ sưu tập, xóa sạch DB+Storage, mở tab Kho Supabase để đồng bộ đối tượng.
- **Kỳ vọng đạt:** Tệp ảnh được tối ưu và xóa đồng bộ giữa DB và kho lưu trữ; chặn file giả mạo/SVGs nguy hiểm.
- **Biến thể lỗi / biên:** File giả định dạng (magic bytes), SSRF URL, thiếu biến Supabase Storage (`#364` bỏ qua).
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/image-server-ui.test.js`, `backend/test/image-server.test.js`, `backend/test/image-storage.test.js`, `backend/test/supabase-media.postgres.test.js` *(bài `#364` bỏ qua)*
  - `Tích hợp thật`: Thiếu cấu hình Supabase Storage thật (`AG-12`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chờ Supabase Storage thử để chạy đạt `#364` và kiểm tra sync thật.

### ADM-021 · Chia sẻ liên kết ảnh bảo mật & cấp khóa API tích hợp Media
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `Riêng Admin`
- **Menu & Route:** Kho Media → Chia sẻ & Khóa API (`#/admin/media-sharing`) · `admin-web/src/pages/media-sharing.js`
- **API Backend:** Endpoint share link và `/api/v1/api-keys` trong module media (`backend/src/modules/media/images.routes.js`, `backend/src/modules/media/image-admin.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Tạo liên kết chia sẻ có mật khẩu/hạn dùng; cấp phát khóa API (chỉ hiện giá trị đầy đủ 1 lần) và thu hồi khóa.
- **Kỳ vọng đạt:** Liên kết sai mật khẩu/hết hạn bị chặn; khóa API giới hạn đúng scope và rate limit (`429`).
- **Biến thể lỗi / biên:** Scope không hợp lệ (`403`), quá rate limit (`429`), hiển thị URL đúng theo API base URL.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/image-server-ui.test.js`, `backend/test/image-server.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử thủ công trên staging.

### ADM-022 · Thống kê lưu trữ, hạn mức, dọn tệp mồ côi & cấu hình Media/WebP/SMTP
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `Riêng Admin`
- **Menu & Route:** Kho Media → Thống kê lưu trữ (`#/admin/media-analytics`), Cấu hình Media (`#/admin/media-settings`) · `admin-web/src/pages/media-analytics.js`, `admin-web/src/pages/media-settings.js`
- **API Backend:** `GET /api/v1/admin/storage/summary`, `GET /api/v1/admin/image-users`, `PATCH /api/v1/admin/image-users/:id/quota`, `POST /api/v1/admin/storage/{scan-orphans,cleanup-orphans,backup-metadata,restore-metadata}`, `GET/PATCH /api/v1/admin/settings` (`backend/src/modules/media/image-admin.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Xem dung lượng/băng thông, chỉnh quota người dùng, quét/dọn tệp mồ côi, sao lưu metadata, lưu cấu hình tối ưu ảnh WebP/AVIF & SMTP.
- **Kỳ vọng đạt:** Cấu hình lưu bền vững qua `PATCH /admin/settings`; dọn orphan không xóa tệp đang được tham chiếu.
- **Biến thể lỗi / biên:** Quét/dọn khi thiếu kết nối Supabase Storage, thông số SMTP không hợp lệ.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/image-server-ui.test.js`, `backend/test/image-server.test.js`
  - `Tích hợp thật`: Chưa kiểm thử với Supabase Storage và máy chủ SMTP thật (`AG-12`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chờ Supabase Storage & SMTP thử.

### ADM-023 · Cập nhật Thông tin phòng gym công khai (ảnh bìa, mô tả, nội quy)
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `SHARED-CATALOG` · **Tham chiếu:** `MEM-007`, `COA-004`
- **Menu & Route:** Hệ thống → Thông tin phòng gym (`#/admin/gym`, alias `#/admin/gym-profile`) · `admin-web/src/pages/gym.js`
- **API Backend:** `GET/PATCH /api/v1/admin/gym-profile` (`backend/src/modules/training/catalog.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Chỉnh tên, địa chỉ, giờ mở cửa, nội quy và ảnh bìa phòng gym, sau đó lưu.
- **Kỳ vọng đạt:** Thông tin mới phản ánh sang app Member (`MEM-007`) và Coach (`COA-004`).
- **Biến thể lỗi / biên:** Trường bắt buộc rỗng, ảnh bìa sai định dạng.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/web-admin-t16-t17-ui.test.js`, `backend/test/web-admin-t17-catalog-media.postgres.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử thủ công trên trình duyệt QA.

### ADM-024 · Quản trị Thông tin hệ thống (chính sách, điều khoản, icon, thanh toán)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-AUTH` · **Tham chiếu:** `MEM-001`, `MEM-010`
- **Menu & Route:** Hệ thống → Thông tin chung (`#/admin/system-info`) · `admin-web/src/pages/system-info.js`
- **API Backend:** `GET /api/v1/admin/system-info`, `PUT /api/v1/admin/system-info/{home-icons,payment-methods,privacy-policy,terms-of-use}` (`backend/src/modules/system/system-info.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Cập nhật Chính sách bảo mật, Điều khoản sử dụng, bộ biểu tượng màn hình chính và cấu hình phương thức thanh toán hiển thị.
- **Kỳ vọng đạt:** Nội dung cập nhật phản ánh sang `/terms`, `/privacy-policy` và giao diện app.
- **Biến thể lỗi / biên:** JSON/dữ liệu cấu hình sai định dạng, lỗi lưu mạng.
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `admin-web/test/system-info.test.js`, `backend/test/system-info.test.js`
  - `QA cục bộ`: Chưa kiểm thử thủ công trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử thủ công trên trình duyệt QA.

### ADM-025 · Nhật ký hệ thống (Audit Logs) & bất biến quyền riêng tư (T18)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-ADMIN-REF` · **Tham chiếu:** `MEM-022`, `MEM-025`, `COA-018`
- **Menu & Route:** Hệ thống → Nhật ký hệ thống (`#/admin/audit-logs`) · `admin-web/src/pages/audit-logs.js`
- **API Backend:** `GET /api/v1/admin/audit-logs`, `GET /api/v1/admin/audit-logs/:logId` (`backend/src/modules/users/admin-audit.routes.js`)
- **Điều kiện tiên quyết:** Admin đã đăng nhập.
- **Các bước chính:** Lọc nhật ký quản trị theo hành động/đối tượng/thời gian, mở chi tiết log để xác minh dữ liệu nhạy cảm đã được lọc sạch.
- **Kỳ vọng đạt:** Ghi nhận đủ vết thao tác quản trị (khóa/mở, chuyển Coach, đảo giao dịch, đổi cấu hình); **không** rò rỉ nhật ký cá nhân riêng tư (`MEM-022`), nội dung tin nhắn riêng (`MEM-025`/`COA-018`) hay mật khẩu/token.
- **Biến thể lỗi / biên:** Cố tình truy vấn dữ liệu riêng tư qua API Admin (bị chặn/lọc), logId không tồn tại (`404`).
- **Bằng chứng hiện có:**
  - `Test tự động cục bộ`: `backend/test/web-admin-t7-auth-audit-chat.postgres.test.js`, `backend/test/web-admin-t18-privacy-invariants.postgres.test.js` *(đã sửa teardown khôi phục gói ở vòng 7A)*
  - `QA cục bộ`: Chưa kiểm thử thủ công chi tiết trên trình duyệt QA.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm tra mẫu log thực tế trên staging trước phát hành.

## 5. Thống kê tổng hợp & đối chiếu bao phủ 100% menu/route Admin Web

### 5.1. Thống kê 25 luồng `ADM-xxx`
- **Theo mức ưu tiên:** `P0`: **12** (`ADM-001`, `ADM-003`, `ADM-005`, `ADM-006`, `ADM-008`, `ADM-009`, `ADM-010`, `ADM-011`, `ADM-012`, `ADM-014`, `ADM-015`, `ADM-025`) · `P1`: **9** (`ADM-002`, `ADM-004`, `ADM-007`, `ADM-013`, `ADM-016`, `ADM-017`, `ADM-018`, `ADM-020`, `ADM-024`) · `P2`: **4** (`ADM-019`, `ADM-021`, `ADM-022`, `ADM-023`) → **Tổng: 25 luồng**.
- **Theo phạm vi dùng chung:** Dùng chung/đối ứng `MEM`/`COA`: **22** luồng · Riêng Admin (`ADM-003`, `ADM-021`, `ADM-022`): **3** luồng → **Tổng: 25 luồng**.
- **Theo trạng thái kiểm chứng:**
  - `Đạt (QA cục bộ)`: **2** (`ADM-001`, `ADM-003` — chỉ login & Dashboard, **không** suy rộng `AG-08`)
  - `Đạt một phần (Chặn tích hợp thật)`: **3** (`ADM-004`, `ADM-020`, `ADM-022`)
  - `Chỉ có Mock/PG cục bộ`: **19** (`ADM-002`, `ADM-005`, `ADM-006`, `ADM-007`, `ADM-008`, `ADM-009`, `ADM-010`, `ADM-011`, `ADM-012`, `ADM-014`, `ADM-015`, `ADM-016`, `ADM-017`, `ADM-018`, `ADM-019`, `ADM-021`, `ADM-023`, `ADM-024`, `ADM-025`)
  - `Chặn (Thiếu hạ tầng)`: **1** (`ADM-013`)
  - **Tổng: 2 + 3 + 19 + 1 = 25 luồng.**

### 5.2. Đối chiếu bao phủ `32` page key trong `admin-web/src/main.js` + login + mobile
- **30 page key thuộc phạm vi Admin đã ánh xạ vào `ADM-001`–`ADM-025`:**
  - `dashboard` → `ADM-003`; `profile` → `ADM-002`; `notification` → `ADM-004`
  - `members`, `accounts`, `plan-entitlements` → `ADM-005` (`accounts` kiêm `COACH` → `ADM-006`); `coaches` → `ADM-006`; `coach-schedule` → `ADM-007`
  - `relationships`, `coach-transfers` → `ADM-008`; `terminations` → `ADM-009`; `coach-incidents` → `ADM-010`; `simulated-refunds` → `ADM-011`
  - `payments` → `ADM-012`; `face-checkin` → `ADM-013`; `plans` → `ADM-014`; `coach-packages`, `coach-entitlements` → `ADM-015`; `vouchers` → `ADM-016`
  - `equipment`, `exercises` → `ADM-017`; `nutrition-foods` → `ADM-018`; `news` → `ADM-019`
  - `media-library` → `ADM-020`; `media-sharing` → `ADM-021`; `media-analytics`, `media-settings` → `ADM-022`
  - `gym` → `ADM-023`; `system-info` → `ADM-024`; `audit-logs` → `ADM-025`
- **2 page key loại trừ rõ ràng (không nằm trong `ADM-xxx`):**
  - `staff` (`#/admin/staff`) — loại khỏi danh sách kiểm thử do chỉ kiểm thử 3 vai trò (`Admin, Coach, Member`).
  - `design-system` (`#/admin/design`) — trang UI Kit nội bộ, không phải nghiệp vụ vận hành.
- **Route đăng nhập & Flutter:** `#/admin/login` và Flutter `/admin` (`AdminHomePage`) → `ADM-001`.
