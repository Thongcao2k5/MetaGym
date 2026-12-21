# Danh mục toàn bộ luồng nghiệp vụ Coach (`COA-001` – `COA-020`)

- **Repository:** `MetaGym-cleanup` (nhánh `codex/develop-cleanup`, nền `5d0e8bbf6d2588a69b71610cbb85bf46dd298304`)
- **Phạm vi vai trò:** Chỉ gồm **Admin, Coach, Member** (tài liệu này đặc tả toàn bộ luồng **Coach**, tham chiếu chéo `docs/testing/flows-member.md` cho phần dùng chung và đánh dấu điểm nối cho `8E3 Admin`).
- **Tài liệu nguồn đối chiếu:** `mobile-app/lib/app/app_router.dart`, `mobile-app/lib/app/feature_navigation.dart`, `mobile-app/lib/features/**`, `backend/src/app.js`, các tệp route `backend/src/modules/**`, `backend/src/routes/**`, cùng bằng chứng kiểm thử tới vòng **8E1**.

## 1. Quy ước đọc tài liệu, tách bạch số liệu & phân tầng bằng chứng

### 1.1. Tách số luồng khỏi số test case & chống đếm trùng với `flows-member.md`
- Tài liệu quản lý **20 luồng nghiệp vụ Coach độc lập (`COA-001` → `COA-020`)**.
- **Không đếm trùng với Member:** mọi luồng dùng chung hạ tầng hoặc đối ứng hai chiều đều ghi mã `SHARED-*` và tham chiếu `MEM-xxx` tương ứng từ `docs/testing/flows-member.md`, đồng thời tách rõ **hành động riêng của Coach** để khi tổng hợp 3 vai trò có thể đếm đúng theo từng vai trò hoặc theo năng lực hệ thống duy nhất.
- **Số test case tự động** không cộng vào tổng số luồng nghiệp vụ.

### 1.2. Phân biệt mức bằng chứng (Mock/Fake vs PG QA vs QA cục bộ vs Tích hợp thật)

| Ký hiệu | Ý nghĩa | Có thay thế tích hợp thật? |
|---|---|---|
| `Mock/Fake` | Unit/widget test Flutter (`mobile-app/test/...`) hoặc unit test backend dùng dữ liệu giả cục bộ (bao gồm `8C1`, `8C2`, `8D1`). | **Không** |
| `PG QA` | Integration test backend trên PostgreSQL `gym_tests` cô lập sạch (`423/424`, 7A). | **Một phần** (không thay AI/Realtime/Storage/FCM/LiveKit thật) |
| `QA cục bộ` | Đã kiểm chứng trên môi trường QA ổ `F:` (`gym_qa`, API `localhost:3000`, APK emulator — Vòng 2, 3, 5). | **Một phần** (chưa có staging HTTPS / dịch vụ ngoài / thiết bị vật lý) |
| `Tích hợp thật` | Staging HTTPS, AI provider thật, Supabase Realtime/Storage thật, LiveKit/FCM thật trên thiết bị vật lý. | **Có** (điều kiện đóng chính thức các mục `AG-*` bị chặn) |

### 1.3. Quy ước trạng thái luồng
- `Đạt (QA cục bộ)` — đã kiểm chứng trên API/DB QA cục bộ (và/hoặc PG QA), không còn phụ thuộc tích hợp ngoài bắt buộc để vận hành cục bộ.
- `Đạt một phần (Chặn tích hợp thật)` — có bằng chứng `Mock/Fake`, `PG QA` và/hoặc `QA cục bộ`, nhưng bị chặn ở dịch vụ ngoài/staging/thiết bị vật lý.
- `Chỉ có Mock/PG cục bộ` — có kiểm thử tự động cục bộ (`Mock/Fake` hoặc `PG QA`), chưa kiểm chứng runtime đầy đủ trên thiết bị/staging thật.
- `Chặn (Thiếu hạ tầng)` — chưa thể kiểm chứng đầu–cuối do thiếu khóa dịch vụ ngoài hoặc thiết bị vật lý (báo cáo QA ngoài Git: `round8/8B`).

## 2. Đối chiếu nhanh `AG-04`, `AG-05`, `AG-06`, `AG-12` phía Coach (tách Mock vs Tích hợp thật)

| Hạng mục | Luồng `COA-xxx` liên quan | Mức bằng chứng hiện có | Tích hợp thật / Điều kiện đóng |
|---|---|---|---|
| **AG-04** (P0) | `COA-013`, `COA-014` | **Đạt (QA cục bộ):** 9 policy QA cho `gym_local_api` (Vòng 5 — báo cáo QA ngoài Git: vòng 5 Codex AG-04/AG-09), tạo/mở/sửa/xuất bản nháp tuần `TRAINING` & `NUTRITION`, chặn chéo Member (`403`) & Coach khác (`404`/`403`/`404`). | Không phụ thuộc dịch vụ AI ngoài cho luồng thủ công; vẫn cần rà lại trên staging nếu áp dụng RLS tương tự. |
| **AG-05** (P0) | `COA-015`, `COA-016`, `COA-020` | **Mock/Fake (`8C1`, `8C2`) + pre-check API (`GET /coach/ai-plans` `200`, Vòng 3) + PG QA.** Test widget `8C1`/`8C2` dùng fake cục bộ, **KHÔNG đánh dấu `AG-05` đã đạt.** | **Chặn (Thiếu AI provider thật):** `GEMINI_API_KEY`, `OPENAI_API_KEY`, `GROQ_API_KEY` đều `UNSET` (báo cáo QA ngoài Git: `round8/8B`). Cần ít nhất 1 AI provider thử để kiểm chứng tạo/sửa/lưu/gửi nháp thật. |
| **AG-06** (P0) | `COA-018`, `COA-012` | **Đạt một phần:** API 2 phiên, cách ly `404`, đổi tài khoản APK QA (Vòng 3) + hồi quy widget/cache cục bộ `8D1`. **Giả lập ở `8D1` KHÔNG thay thế Supabase Realtime thật.** | **Chặn (Thiếu Realtime thật):** `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_REALTIME_JWT_SECRET` đều `UNSET` và `0` thiết bị vật lý (báo cáo QA ngoài Git: `round8/8B`). |
| **AG-12** (P1) | `COA-005` (FCM), `COA-019` (LiveKit), `COA-010` (Storage) | **Mock/Fake + PG QA (`capi10-live-calls`, `notifications`, `capi08b-outcomes-media`).** | **Chặn (Thiếu hạ tầng thật):** thiếu `mobile-app/android/app/google-services.json`, biến `FCM_*`, `LIVEKIT_*`, `CALL_TOKEN_SERVICE_*`, `SUPABASE_STORAGE_*` và thiết bị thật (báo cáo QA ngoài Git: `round8/8B`). |

## 3. Bảng tổng hợp 20 luồng nghiệp vụ Coach (`COA-001` – `COA-020`)

| ID | Nhóm | Tên luồng | Ưu tiên | Route Flutter | Mã dùng chung & Tham chiếu `MEM-xxx` | Trạng thái |
|---|---|---|---|---|---|---|
| **COA-001** | Auth | Đăng nhập, khôi phục phiên, quên mật khẩu, đăng xuất & chặn vai trò/Workbench | P0 | `/login`, `/loading`, `/forgot-password`, `/coach/test-flows` | `SHARED-AUTH` (`MEM-002`, `MEM-003`) | Đạt một phần (Chặn tích hợp thật) |
| **COA-002** | Tài khoản | Hồ sơ tài khoản & hồ sơ chuyên môn Coach | P1 | `/profile` | `SHARED-PROFILE` (`MEM-004`) | Chỉ có Mock/PG cục bộ |
| **COA-003** | Tổng quan | Trang chủ Coach (Dashboard, ca dạy hôm nay & công suất học viên) | P1 | `/coach` | `Riêng Coach` | Chỉ có Mock/PG cục bộ |
| **COA-004** | Khám phá | Phòng gym, thiết bị & thư viện bài tập (chế độ Coach) | P2 | `/coach/features/gym` | `SHARED-CATALOG` (`MEM-007`) | Chỉ có Mock/PG cục bộ |
| **COA-005** | Thông báo | Trung tâm thông báo Coach & điều hướng deep-link | P1 | *(sub-page từ `/coach`, `/profile` + FCM)* | `SHARED-NOTIF` (`MEM-008`) | Đạt một phần (Chặn tích hợp thật) |
| **COA-006** | Coach | Xem, duyệt hoặc từ chối yêu cầu ghép Coach | P0 | `/coach/features/members` *(mục yêu cầu)* | `SHARED-COACHING` (`MEM-013`, `MEM-014`) | Chỉ có Mock/PG cục bộ |
| **COA-007** | Coach | Quản lý danh sách học viên & hồ sơ chi tiết học viên | P0 | `/coach/features/members` | `SHARED-COACHING` (`MEM-014`) | Đạt (QA cục bộ) |
| **COA-008** | Coach | Xem danh sách gói PT của chính Coach | P1 | *(sub-page từ `/coach`, `/profile`)* | `SHARED-COACHING` (`MEM-013`) | Chỉ có Mock/PG cục bộ |
| **COA-009** | Coach | Yêu cầu kết thúc sớm quan hệ huấn luyện | P1 | `/coach/features/members` *(sub-page)* | `SHARED-COACHING` (`MEM-015`) | Chỉ có Mock/PG cục bộ |
| **COA-010** | Coach | Tạo, quản lý ảnh trước/sau & xóa hồ sơ thành tựu (Outcome) | P1 | `/coach/features/members` *(sub-page)* | `SHARED-COACHING` (`MEM-015`) | Chỉ có Mock/PG cục bộ |
| **COA-011** | Lịch tập | Thiết lập lịch làm việc tuần & chặn khung giờ nghỉ | P0 | *(sub-page từ `/coach`, `/profile`, `/coach/features/sessions`)* | `SHARED-BOOKINGS` (`MEM-016`) | Đạt (QA cục bộ) |
| **COA-012** | Lịch tập | Quản lý buổi tập 1:1, hoàn thành/hủy & lịch sử buổi | P0 | `/coach/features/sessions` | `SHARED-BOOKINGS` (`MEM-016`) | Đạt một phần (Chặn tích hợp thật) |
| **COA-013** | Giáo án | Tạo, sửa, lưu nháp, xem trước & xuất bản giáo án tập luyện tuần (`AG-04`) | P0 | `/coach/features/training` | `SHARED-WEEKLY-PLANS` (`MEM-017`) | Đạt (QA cục bộ) |
| **COA-014** | Dinh dưỡng | Tạo, sửa khẩu phần, lưu nháp, xem trước & xuất bản thực đơn tuần (`AG-04`) | P0 | `/coach/features/nutrition` | `SHARED-WEEKLY-PLANS` (`MEM-020`) | Đạt (QA cục bộ) |
| **COA-015** | AI Coach | Coach AI giáo án tập luyện — tạo/sửa/lưu nháp không gửi/gửi (`AG-05`) | P0 | `/coach/features/ai` *(push `CoachAiPlanResultPage`)* | `Riêng Coach` *(nối `MEM-017`)* | Đạt một phần (Chặn tích hợp thật) |
| **COA-016** | AI Coach | Coach AI thực đơn dinh dưỡng — tạo/sửa khẩu phần/lưu nháp/gửi (`AG-05`) | P0 | `/coach/features/ai` *(push `CoachAiPlanResultPage` / `MealPlansPage`)* | `Riêng Coach` *(nối `MEM-020`)* | Đạt một phần (Chặn tích hợp thật) |
| **COA-017** | Tiến độ | Xem tiến độ, số đo, ảnh tiến trình học viên & bình luận | P1 | `/coach/features/members` *(chi tiết học viên)* | `SHARED-PROGRESS` (`MEM-021`, `MEM-023`, `MEM-024`; chặn `MEM-022`) | Chỉ có Mock/PG cục bộ |
| **COA-018** | Liên lạc | Nhắn tin 1:1 với học viên (Realtime, ảnh, đã đọc, đổi phiên — `AG-06`) | P0 | `/coach/features/messages` | `SHARED-MESSAGING` (`MEM-025`) | Đạt một phần (Chặn tích hợp thật) |
| **COA-019** | Liên lạc | Cuộc gọi thoại/video với học viên (LiveKit — `AG-12`) | P2 | `/coach/features/calls` | `SHARED-CALLS` (`MEM-026`) | Chặn (Thiếu hạ tầng) |
| **COA-020** | AI Coach | Trợ lý AI hỏi đáp & làm rõ yêu cầu cho Coach (`AG-05`) | P1 | `/coach/features/ai` | `SHARED-AI-CHAT` (`MEM-027`) | Chặn (Thiếu hạ tầng) |

## 4. Bảng tham chiếu chéo `COA-xxx` ↔ `MEM-xxx` ↔ `8E3 Admin`

| Mã nhóm | Luồng Coach (`COA-xxx`) | Luồng Member tham chiếu (`MEM-xxx`) | Phần riêng Coach (không đếm trùng) | Liên kết `8E3 Admin` |
|---|---|---|---|---|
| `SHARED-AUTH` | `COA-001` | `MEM-002`, `MEM-003` | Chặn `/coach/test-flows` (production), chặn truy cập `/member/*` & `/admin`. | Quản trị khóa tài khoản Coach, audit đăng nhập. |
| `SHARED-PROFILE` | `COA-002` | `MEM-004` | Chỉnh sửa hồ sơ chuyên môn Coach (`CoachAccountInfoPage`, `CoachProfileDetailPage`). | Duyệt/cập nhật tài khoản Coach (`admin-users.routes.js`). |
| `SHARED-CATALOG` | `COA-004` | `MEM-007` | Dùng chung giao diện tra cứu ở ngữ cảnh Coach. | CRUD phòng gym, thiết bị, bài tập & media. |
| `SHARED-NOTIF` | `COA-005` | `MEM-008` | Deep-link chỉ cho phép `_coachAllowedRoutes` (`coach-notifications`). | Phát thông báo/chính sách hệ thống. |
| `SHARED-COACHING` | `COA-006`–`COA-010` | `MEM-013`–`MEM-015` | Duyệt yêu cầu, giới hạn 8 học viên, gói PT phía Coach, kết thúc sớm, tạo outcome. | Quản lý quan hệ, chuyển Coach, sự cố, duyệt/khóa Coach. |
| `SHARED-BOOKINGS` | `COA-011`, `COA-012` | `MEM-016` | Khai báo `work-slots`, `blocks`, duyệt/hoàn thành/hủy buổi phía Coach. | Giám sát lịch Coach (`coach-calendar.routes.js`), xử lý sự cố. |
| `SHARED-WEEKLY-PLANS` | `COA-013`, `COA-014` | `MEM-017`, `MEM-020` | Toàn bộ thao tác tạo/sửa/lưu nháp/xem trước/xuất bản tuần (AG-04). | Quản trị danh mục thực phẩm, kiểm tra RLS. |
| `SHARED-PROGRESS` | `COA-017` | `MEM-021`, `MEM-023`, `MEM-024` | Chỉ đọc học viên được phân công & gửi bình luận; **chặn `MEM-022`**. | Kiểm chứng bất biến riêng tư (T18). |
| `SHARED-MESSAGING` | `COA-018` | `MEM-025` | `ConversationsPage(coachMode: true)`, cách ly hội thoại giữa các Coach. | Không đọc nội dung chat riêng nếu trái chính sách. |
| `SHARED-CALLS` | `COA-019` | `MEM-026` | `CallsPage(coachMode: true)`, khởi tạo/nhận cuộc gọi với học viên. | Vận hành hạ tầng LiveKit. |
| `SHARED-AI-CHAT` | `COA-020` | `MEM-027` | `AiConversationsPage(coachMode: true)` — tách biệt khỏi nháp giáo án `COA-015`/`COA-016`. | Quản trị khóa/hạn mức AI provider. |
| `Riêng Coach` | `COA-003`, `COA-015`, `COA-016` | *(nối đầu ra tới `MEM-017`, `MEM-020`)* | Trang chủ Coach và quy trình tạo/sửa/lưu nháp AI giáo án tập luyện & dinh dưỡng. | Giám sát lỗi AI & quota. |

## 5. Đặc tả chi tiết 20 luồng nghiệp vụ Coach

### COA-001 · Đăng nhập, khôi phục phiên, quên mật khẩu, đăng xuất & chặn vai trò/Workbench
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-AUTH` · **Tham chiếu:** `MEM-002`, `MEM-003`
- **Hành động riêng Coach:** Đăng nhập vai trò `COACH` vào `/coach`; bị chặn khỏi `/member/*`, `/admin` và bị chuyển về `/coach` khi vào `/coach/test-flows` hoặc `/member/test-flows` ở bản `APP_ENV=production` (kể cả khi `ENABLE_LOCAL_DEMO=true`).
- **Route Flutter & màn hình:** `/login`, `/loading`, `/forgot-password`, `/coach/test-flows` · `mobile-app/lib/features/auth/presentation/login_page.dart`, `mobile-app/lib/features/public/presentation/app_loading_page.dart`, `mobile-app/lib/features/profile/presentation/forgot_password_page.dart`, `mobile-app/lib/app/app_router.dart`
- **API Backend:** `POST /api/v1/auth/sessions`, `DELETE /api/v1/auth/sessions/current`, `GET /api/v1/users/me`, `/api/v1/password-reset-*` (`backend/src/modules/auth/auth.routes.js`, `backend/src/modules/auth/password-resets.routes.js`)
- **Điều kiện tiên quyết:** Tài khoản Coach hợp lệ, không bị khóa.
- **Các bước chính:**
  1. Đăng nhập từ `/login` bằng tài khoản Coach.
  2. Khởi động lại app để `/loading` khôi phục phiên.
  3. Kiểm tra truy cập `/member`, `/member/test-flows`, `/coach/test-flows` (bản production).
  4. Kiểm tra quên mật khẩu (khi chưa đăng nhập) và đăng xuất sạch cache.
- **Kỳ vọng đạt:** Vào đúng `/coach`; đăng xuất xóa token & cache phiên; ở production không mở được Workbench hay màn Member.
- **Biến thể lỗi / biên:** Sai mật khẩu (`401`), khóa tài khoản (`COACH_LOCKED`), token hết hạn, timeout mạng, chuyển từ tài khoản Member sang Coach cùng thiết bị không lộ dữ liệu cũ.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/core/config/workbench_router_guard_test.dart`, `mobile-app/test/core/config/dev_tools_test.dart`, `mobile-app/test/features/auth/session_controller_test.dart`, `mobile-app/test/features/profile/forgot_password_page_test.dart`
  - `PG QA`: `backend/test/session.postgres.test.js`, `backend/test/password-resets.postgres.test.js`
  - `QA cục bộ`: Đăng nhập Coach APK QA (Vòng 2/3), báo cáo QA ngoài Git: `round8/8A`
  - `Tích hợp thật`: Chưa chạy bản `APP_ENV=production` trỏ staging HTTPS trên thiết bị Android vật lý (`AG-01`, `AG-02`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Thiếu URL staging HTTPS, tài khoản staging Coach và thiết bị vật lý (`AG-01`, `AG-02`).

### COA-002 · Hồ sơ tài khoản & hồ sơ chuyên môn Coach
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-PROFILE` · **Tham chiếu:** `MEM-004`
- **Hành động riêng Coach:** Quản lý thông tin tài khoản Coach (`CoachAccountInfoPage`) và hồ sơ chuyên môn (`CoachProfileDetailPage`, chứng chỉ/kinh nghiệm/mô tả hiển thị cho Member).
- **Route Flutter & màn hình:** `/profile` · `mobile-app/lib/features/profile/presentation/profile_page.dart`, `mobile-app/lib/features/profile/presentation/widgets/coach_account_info_page.dart`, `mobile-app/lib/features/profile/presentation/widgets/profile_secondary_pages.dart`
- **API Backend:** `GET/PATCH /api/v1/users/me`, `POST/DELETE /api/v1/users/me/avatar`, `PATCH /api/v1/users/me/password` (`backend/src/modules/users/users.routes.js`)
- **Điều kiện tiên quyết:** Coach đã đăng nhập.
- **Các bước chính:**
  1. Mở tab Hồ sơ (`ProfilePage(coachMode: true)`).
  2. Chỉnh sửa thông tin tài khoản, hồ sơ chuyên môn hoặc ảnh đại diện.
  3. Đổi mật khẩu hoặc chuyển chế độ sáng/tối.
- **Kỳ vọng đạt:** Dữ liệu hồ sơ Coach lưu bền vững và đồng bộ sang trang khám phá Coach phía Member (`MEM-013`).
- **Biến thể lỗi / biên:** Mật khẩu cũ sai, lỗi mạng khi lưu, ảnh sai định dạng/dung lượng.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/profile/coach_profile_preview_sync_test.dart`, `mobile-app/test/features/profile/profile_controller_test.dart`, `mobile-app/test/features/profile/profile_online_regression_test.dart`
  - `PG QA`: `backend/test/users.postgres.test.js`
  - `Tích hợp thật`: Chưa kiểm thử upload avatar thật lên Supabase Storage.
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử upload ảnh và lưu hồ sơ trên thiết bị thật.

### COA-003 · Trang chủ Coach (Dashboard, ca dạy hôm nay & công suất học viên)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `Riêng Coach`
- **Hành động riêng Coach:** Xem ca dạy tiếp theo trong ngày, công suất học viên (trần cứng 8 học viên), lối tắt tới quản lý lịch/học viên/thông báo/gói PT/AI và điều hướng 5 tab bottom nav.
- **Route Flutter & màn hình:** `/coach` · `mobile-app/lib/features/coach/presentation/coach_home_page.dart`
- **API Backend:** `GET /api/v1/coach/members`, `GET /api/v1/coach-bookings`, `GET /api/v1/coach-notifications`, `GET /api/v1/coaches/:coachId/work-slots`, `GET /api/v1/coach-bookings/blocks`
- **Điều kiện tiên quyết:** Coach đã đăng nhập.
- **Các bước chính:**
  1. Mở `/coach`, kiểm tra tải trước snapshot hoặc tải dữ liệu trực tiếp.
  2. Xem thẻ ca dạy tiếp theo (chỉ hiện ca sắp tới trong ngày), công suất học viên và các lối tắt nhanh.
  3. Chuyển qua lại giữa các tab chính.
- **Kỳ vọng đạt:** Không hiện ca dạy đã qua/đã hủy ở mục `Ca dạy tiếp theo`; công suất hiển thị khớp số học viên `ACTIVE`.
- **Biến thể lỗi / biên:** Mất mạng khi tải dashboard (hiện lỗi + retry), không có ca dạy trong ngày, không có học viên.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coach/coach_home_page_test.dart`, `mobile-app/test/features/coach/coach_group1_preview_sync_test.dart`, `mobile-app/test/features/coaching/capi04_home_members_navigation_test.dart`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm thử render và điều hướng thật trên APK staging/thiết bị vật lý.

### COA-004 · Phòng gym, thiết bị & thư viện bài tập (chế độ Coach)
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `SHARED-CATALOG` · **Tham chiếu:** `MEM-007`
- **Hành động riêng Coach:** Tra cứu thiết bị & thư viện bài tập trong không gian Coach để phục vụ hướng dẫn học viên.
- **Route Flutter & màn hình:** `/coach/features/gym` · `mobile-app/lib/features/catalog/presentation/gym_equipment_page.dart`, `mobile-app/lib/features/catalog/presentation/equipment_detail_page.dart`, `mobile-app/lib/features/catalog/presentation/exercise_library_page.dart`
- **API Backend:** `GET /api/v1/gym-profile`, `GET /api/v1/equipment`, `GET /api/v1/exercises` (`backend/src/modules/training/catalog.routes.js`)
- **Điều kiện tiên quyết:** Coach đã đăng nhập.
- **Các bước chính:** Mở `/coach/features/gym`, duyệt danh mục thiết bị và bài tập, xem chi tiết/video minh họa.
- **Kỳ vọng đạt:** Tải đúng danh mục từ API, fallback gọn khi thiếu media/video.
- **Biến thể lỗi / biên:** Danh mục rỗng, lỗi mạng, URL video không phát được.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/catalog/gym_equipment_page_test.dart`, `mobile-app/test/features/catalog/exercise_video_player_test.dart`
  - `PG QA`: `backend/test/catalog.postgres.test.js`, `backend/test/exercise-videos.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Dùng chung luồng tra cứu với `MEM-007`, chưa kiểm thử media thật trên thiết bị vật lý.

### COA-005 · Trung tâm thông báo Coach & điều hướng deep-link
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-NOTIF` · **Tham chiếu:** `MEM-008`
- **Hành động riêng Coach:** Đọc danh sách thông báo huấn luyện (`/coach-notifications`), đánh dấu đã đọc và mở deep-link giới hạn trong `_coachAllowedRoutes` (`members`, `sessions`, `training`, `nutrition`, `messages`, `calls`, `ai`).
- **Route Flutter & màn hình:** *(sub-page từ `/coach`, `/profile`)* · `mobile-app/lib/features/coaching/presentation/coach_notifications_page.dart`, `mobile-app/lib/features/notifications/presentation/notification_router.dart`, `mobile-app/lib/features/notifications/presentation/in_app_notification_listener.dart`
- **API Backend:** `GET /api/v1/coach-notifications`, `PATCH /api/v1/coach-notifications/:id/read`, `/api/v1/notifications/*` (`backend/src/modules/coaching/coach-bookings.routes.js`, `backend/src/routes/notifications.routes.js`)
- **Điều kiện tiên quyết:** Coach đã đăng nhập; push nền cần `google-services.json` và biến `FCM_*`.
- **Các bước chính:**
  1. Mở `CoachNotificationsPage(coachMode: true)`.
  2. Chạm thông báo đặt lịch/hủy lịch/giáo án/yêu cầu ghép Coach.
  3. Đánh dấu đã đọc và kiểm tra số chưa đọc.
- **Kỳ vọng đạt:** Deep-link không mở được route của Member; trạng thái đã đọc đồng bộ backend.
- **Biến thể lỗi / biên:** Thông báo trỏ route ngoài phạm vi Coach, thiếu `bookingId`/`memberId`, thiếu cấu hình FCM.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/coach_notifications_page_test.dart`, `mobile-app/test/features/coaching/coach_notifications_preview_sync_test.dart`, `mobile-app/test/features/notifications/notifications_system_test.dart`, `mobile-app/test/features/notifications/phase_e_notifications_test.dart`
  - `PG QA`: `backend/test/notifications.test.js`, `backend/test/phase-e-notifications.postgres.test.js`, `backend/test/capi11-coach-ai-notifications.postgres.test.js`
  - `Tích hợp thật`: Thiếu `mobile-app/android/app/google-services.json` và biến `FCM_*` (`AG-12`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chưa kiểm thử push FCM thật trên thiết bị Android (`AG-12`).

### COA-006 · Xem, duyệt hoặc từ chối yêu cầu ghép Coach
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-013`, `MEM-014`
- **Hành động riêng Coach:** Xem danh sách yêu cầu gửi tới mình (`/coach/requests`), phê duyệt hoặc từ chối kèm lý do; tôn trọng giới hạn công suất tối đa 8 học viên.
- **Route Flutter & màn hình:** `/coach/features/members` · `mobile-app/lib/features/coaching/presentation/coach_members_page.dart`
- **API Backend:** `GET /api/v1/coach/requests`, `GET /api/v1/coach/requests/:requestId`, `PATCH /api/v1/coach/requests/:requestId` (`backend/src/modules/coaching/coaching.routes.js`)
- **Điều kiện tiên quyết:** Có yêu cầu ghép Coach ở trạng thái chờ duyệt.
- **Các bước chính:**
  1. Mở khu vực yêu cầu ghép Coach.
  2. Xem hồ sơ Member/lý do đăng ký.
  3. Duyệt hoặc từ chối yêu cầu.
- **Kỳ vọng đạt:** Duyệt tạo quan hệ `ACTIVE` (nếu còn suất); từ chối cập nhật trạng thái phía Member không tạo quan hệ; Coach khác không xem/duyệt được yêu cầu (`404`/`403`).
- **Biến thể lỗi / biên:** Đã đạt trần 8 học viên, Member đã ghép Coach khác, yêu cầu đã bị Member rút trước đó, lỗi mạng khi gửi thao tác.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/coach_members_page_test.dart`, `mobile-app/test/features/coaching/coaching_screens_sync_test.dart`
  - `PG QA`: `backend/test/coaching-lifecycle.postgres.test.js`, `backend/test/coach-capacity.test.js`, `backend/test/capi04-coach-ownership.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng chéo Member–Coach trên staging thật.

### COA-007 · Quản lý danh sách học viên & hồ sơ chi tiết học viên
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-014`
- **Hành động riêng Coach:** Xem danh sách học viên được phân công, mở chi tiết học viên (`/coach/features/members?memberId=...`) làm hub điều hướng sang giáo án, thực đơn, lịch tập, nhắn tin, yêu cầu kết thúc sớm và outcome.
- **Route Flutter & màn hình:** `/coach/features/members` · `mobile-app/lib/features/coaching/presentation/coach_members_page.dart`, `mobile-app/lib/features/coaching/presentation/coach_member_detail_page.dart`
- **API Backend:** `GET /api/v1/coach/members`, `GET /api/v1/coach/members/:memberId` (`backend/src/modules/coaching/coaching.routes.js`)
- **Điều kiện tiên quyết:** Coach đã đăng nhập và có ít nhất 1 học viên (hoặc empty state).
- **Các bước chính:**
  1. Mở `/coach/features/members`.
  2. Tìm/chọn học viên đang phụ trách để mở `CoachMemberDetailPage`.
  3. Kiểm tra các thẻ lối tắt giáo án, dinh dưỡng, lịch tập, chat, kết thúc sớm.
- **Kỳ vọng đạt:** Chỉ hiển thị học viên thuộc Coach hiện tại; học viên của Coach khác trả `404`/`403` (cô lập ownership).
- **Biến thể lỗi / biên:** Truy cập `memberId` của Coach khác, học viên đang `PAUSED` (`COACH_LOCKED`/`MEMBER_LOCKED`/`MEMBERSHIP_EXPIRED`), danh sách rỗng.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/coach_members_page_test.dart`, `mobile-app/test/features/coaching/capi04_home_members_navigation_test.dart`, `mobile-app/test/features/coaching/coach_member_models_test.dart`
  - `PG QA`: `backend/test/capi04-coach-ownership.postgres.test.js`, `backend/test/coach-workflows.postgres.test.js`
  - `QA cục bộ`: Kiểm tra nghiệp vụ Coach–Member 44 bước trên QA ổ `F:` (Vòng 2) và cách ly `404` (Vòng 3).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Cần kiểm thử runtime trên thiết bị thật với staging HTTPS.

### COA-008 · Xem danh sách gói PT của chính Coach
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-013`
- **Hành động riêng Coach:** Mở `CoachOffersPage(coachId)` ở chế độ Coach để rà soát các gói PT và giá niêm yết hiển thị cho học viên (không tự mua gói của chính mình).
- **Route Flutter & màn hình:** *(sub-page từ `/coach`, `/profile`)* · `mobile-app/lib/features/coaching/presentation/coach_offers_page.dart`
- **API Backend:** `GET /api/v1/coaches/:coachId`, `GET /api/v1/coach-packages` (`backend/src/modules/coaching/coaching.routes.js`, `backend/src/modules/coaching/coach-packages.routes.js`)
- **Điều kiện tiên quyết:** Coach đã đăng nhập.
- **Các bước chính:** Từ `/coach` hoặc `/profile`, mở `CoachOffersPage(coachId)` và xem danh sách gói PT cùng mô tả/quyền lợi.
- **Kỳ vọng đạt:** Hiển thị đúng gói đang mở bán theo cấu hình Admin; không hiện CTA giữ chỗ/mua như phía Member.
- **Biến thể lỗi / biên:** Chưa có gói nào đang bật, lỗi tải mạng.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/coach_offers_coach_view_test.dart`, `mobile-app/test/features/coaching/coach_offers_pricing_sync_test.dart`
  - `PG QA`: `backend/test/coach-packages.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng khớp gói với cấu hình Admin Web trên staging thật.

### COA-009 · Yêu cầu kết thúc sớm quan hệ huấn luyện
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-015`
- **Hành động riêng Coach:** Gửi, theo dõi hoặc rút yêu cầu kết thúc sớm quan hệ huấn luyện với học viên; UI kiểm soát theo lý do `PAUSED` (`COACH_LOCKED`/`MEMBER_LOCKED`/`MEMBERSHIP_EXPIRED`) và giữ dữ liệu cũ khi `503`.
- **Route Flutter & màn hình:** `/coach/features/members` *(sub-page `CoachTerminationRequestsPage`)* · `mobile-app/lib/features/coaching/presentation/coach_termination_requests_page.dart`, `mobile-app/lib/features/coaching/presentation/coach_member_detail_page.dart`
- **API Backend:** `GET/POST /api/v1/coach/termination-requests`, `POST /api/v1/relationships/:relationshipId/early-termination-requests`, `PATCH /api/v1/early-termination-requests/:requestId/respond`, `POST /api/v1/relationships/:relationshipId/terminations` (`backend/src/modules/coaching/coaching.routes.js`)
- **Điều kiện tiên quyết:** Có quan hệ huấn luyện hợp lệ với học viên.
- **Các bước chính:**
  1. Từ `CoachMemberDetailPage` hoặc `CoachTerminationRequestsPage`, mở tạo yêu cầu kết thúc sớm.
  2. Nhập lý do và gửi yêu cầu (hoặc rút yêu cầu đang chờ).
  3. Theo dõi phản hồi từ Member/Admin.
- **Kỳ vọng đạt:** Đúng quy tắc chặn/mở nút CTA theo trạng thái quan hệ; khi `503` không xóa dữ liệu đang hiển thị.
- **Biến thể lỗi / biên:** `PAUSED` do `COACH_LOCKED`/`MEMBER_LOCKED`, gửi trùng yêu cầu đang mở, lỗi `503`.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/capi08a_early_termination_test.dart`, `mobile-app/test/features/coaching/t12_t13_coaching_sync_test.dart`
  - `PG QA`: `backend/test/capi08a-early-termination.postgres.test.js`, `backend/test/web-admin-t12-relationships-d5.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng chéo 3 vai trò Coach–Member–Admin trên staging thật.

### COA-010 · Tạo, quản lý ảnh trước/sau & xóa hồ sơ thành tựu (Outcome)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-COACHING` · **Tham chiếu:** `MEM-015`
- **Hành động riêng Coach:** Tạo hồ sơ thành tựu (outcome) kèm ảnh trước/sau cho học viên được phân công và xóa khi cần; chỉ công khai khi Member đồng ý (`MEM-015`).
- **Route Flutter & màn hình:** `/coach/features/members` *(sub-page trong chi tiết học viên)* · `mobile-app/lib/features/coaching/presentation/coach_member_detail_page.dart`
- **API Backend:** `GET/POST /api/v1/coach/members/:memberId/outcomes`, `DELETE /api/v1/coach/outcomes/:outcomeId`, `GET /api/v1/coach-outcomes/:outcomeId/photos/:side`, `GET /api/v1/coaches/:coachId/outcomes` (`backend/src/modules/coaching/coach-outcomes.routes.js`)
- **Điều kiện tiên quyết:** Coach phụ trách học viên tương ứng; upload ảnh thật cần Supabase Storage.
- **Các bước chính:**
  1. Tạo outcome mới cho học viên kèm ảnh trước/sau và mô tả kết quả.
  2. Chờ Member xác nhận đồng ý (`MEM-015`).
  3. Xem trạng thái hoặc xóa outcome.
- **Kỳ vọng đạt:** Outcome chưa được đồng ý không hiển thị công khai; xóa outcome dọn đúng bản ghi.
- **Biến thể lỗi / biên:** Thiếu quyền truy cập học viên khác, lỗi upload ảnh, thiếu Supabase Storage (`AG-12`).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/capi08b_outcomes_consent_test.dart`, `mobile-app/test/features/coaching/coach_outcomes_test.dart`
  - `PG QA`: `backend/test/capi08b-outcomes-media.postgres.test.js`, `backend/test/coach-outcomes.postgres.test.js`, `backend/test/supabase-media.postgres.test.js` *(bài `#364` bỏ qua)*
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Phần ảnh thật phụ thuộc Supabase Storage thử (`AG-12`).

### COA-011 · Thiết lập lịch làm việc tuần & chặn khung giờ nghỉ
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-BOOKINGS` · **Tham chiếu:** `MEM-016`
- **Hành động riêng Coach:** Khai báo khung giờ làm việc cố định theo tuần (`CoachWorkWeekPage`) và chặn khung giờ bận/nghỉ (`CoachBlockedSlotsPage`) để quyết định slot khả dụng cho Member đặt lịch.
- **Route Flutter & màn hình:** *(sub-page từ `/coach`, `/profile`, `/coach/features/sessions`)* · `mobile-app/lib/features/coach/presentation/coach_schedule_management_pages.dart`
- **API Backend:** `GET /api/v1/coaches/:coachId/work-slots`, `PUT /api/v1/coach/work-slots`, `GET/PUT /api/v1/coach-bookings/blocks` (`backend/src/modules/coaching/coach-schedule.routes.js`, `backend/src/modules/coaching/coach-bookings.routes.js`)
- **Điều kiện tiên quyết:** Coach đã đăng nhập.
- **Các bước chính:**
  1. Mở `CoachWorkWeekPage`, chọn ngày/khung giờ làm việc và lưu.
  2. Mở `CoachBlockedSlotsPage`, chặn hoặc bỏ chặn khung giờ nghỉ.
  3. Đối chiếu slot khả dụng phía Member (`MEM-016`).
- **Kỳ vọng đạt:** Slot bị chặn hoặc ngoài giờ làm việc không thể đặt từ phía Member; không ghi đè buổi đã xác nhận trái quy tắc.
- **Biến thể lỗi / biên:** Trùng khung giờ làm việc, chặn đè lên buổi đã đặt, lỗi mạng khi lưu.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/capi05a_schedule_blocks_test.dart`, `mobile-app/test/features/coach/coach_group2_preview_sync_test.dart`
  - `PG QA`: `backend/test/capi05a-schedule-blocks.postgres.test.js`, `backend/test/coach-schedule.postgres.test.js`
  - `QA cục bộ`: Bao gồm trong chuỗi 44 bước Coach–Member trên QA ổ `F:` (Vòng 2).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Cần kiểm thử đồng bộ tức thời khi bật Supabase Realtime (`AG-06`).

### COA-012 · Quản lý buổi tập 1:1, hoàn thành/hủy & lịch sử buổi
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-BOOKINGS` · **Tham chiếu:** `MEM-016`
- **Hành động riêng Coach:** Theo dõi lịch dạy (`/coach/features/sessions`, deep-link `?bookingId=...`), xác nhận/hoàn thành/hủy buổi tập và xem lịch sử dạy (`CoachBookingHistoryPage(coachMode: true)`).
- **Route Flutter & màn hình:** `/coach/features/sessions` · `mobile-app/lib/features/sessions/presentation/coach_sessions_page.dart`, `mobile-app/lib/features/sessions/presentation/coach_booking_history_page.dart`
- **API Backend:** `GET /api/v1/coach-bookings`, `PATCH /api/v1/coach-bookings/:id`, `GET /api/v1/coach/training-sessions` (`backend/src/modules/coaching/coach-bookings.routes.js`, `backend/src/modules/communication/sessions.routes.js`)
- **Điều kiện tiên quyết:** Coach có lịch đặt từ học viên hoặc empty state.
- **Các bước chính:**
  1. Mở tab Lịch dạy hoặc `/coach/features/sessions?bookingId=...`.
  2. Lọc theo trạng thái (`upcoming`, `completed`, `cancelled`).
  3. Cập nhật hoàn thành hoặc hủy buổi tập.
- **Kỳ vọng đạt:** Trạng thái và số buổi còn lại trong entitlement cập nhật đồng bộ với Member (`MEM-016`); Coach khác không sửa được buổi của mình.
- **Biến thể lỗi / biên:** `bookingId` không tồn tại/của Coach khác, cập nhật lặp buổi đã hoàn thành/hủy, lỗi mạng.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/sessions/coach_sessions_page_test.dart`, `mobile-app/test/features/sessions/coach_sessions_deeplink_test.dart`, `mobile-app/test/features/sessions/capi05b_booking_lifecycle_test.dart`, `mobile-app/test/features/coach/coach_group2_preview_sync_test.dart`
  - `PG QA`: `backend/test/capi05b-bookings-lifecycle.postgres.test.js`
  - `QA cục bộ`: Chuỗi 44 bước Coach–Member trên QA ổ `F:` (Vòng 2).
  - `Tích hợp thật`: Chưa kiểm thử đồng bộ realtime tức thời qua Supabase Realtime (`AG-06`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chờ kiểm chứng đồng bộ không tải lại trang qua Supabase Realtime (`AG-06`).

### COA-013 · Tạo, sửa, lưu nháp, xem trước & xuất bản giáo án tập luyện tuần (`AG-04`)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-WEEKLY-PLANS` · **Tham chiếu:** `MEM-017`
- **Hành động riêng Coach:** Toàn bộ chu trình biên soạn giáo án tập luyện tuần thủ công: tạo nháp mới, sao chép tuần trước, tạo từ bản đã xuất bản, chỉnh sửa, lưu nháp (`version` tăng), xem trước và xuất bản chính thức cho Member.
- **Route Flutter & màn hình:** `/coach/features/training` · `mobile-app/lib/features/training/presentation/coach_plan_detail_page.dart`, `mobile-app/lib/features/training/presentation/coach_plan_form_page.dart`
- **API Backend:** `GET /api/v1/coach/members/:memberId/weekly-plans`, `PUT /api/v1/coach/members/:memberId/weekly-plans/draft`, `POST /api/v1/coach/members/:memberId/weekly-plans/draft/copy-previous`, `POST /api/v1/coach/members/:memberId/weekly-plans/draft/from-published`, `GET /api/v1/coach/weekly-plan-drafts/:draftId`, `GET /api/v1/coach/weekly-plan-drafts/:draftId/preview`, `POST /api/v1/coach/weekly-plan-drafts/:draftId/publish` (`backend/src/modules/training/weekly-plans.routes.js`)
- **Điều kiện tiên quyết:** Coach đang phụ trách học viên tương ứng; DB QA đã áp dụng 9 policy RLS cho `gym_local_api` (Vòng 5).
- **Các bước chính:**
  1. Từ chi tiết học viên, mở giáo án tuần (`TRAINING`).
  2. Tạo/sao chép nháp, chỉnh bài tập/số hiệp, lưu nháp và tải lại kiểm tra phiên bản (`1 → 2`).
  3. Xem trước và xuất bản giáo án kèm khóa idempotency.
  4. Xác nhận Member xem đúng bản đã gửi (`MEM-017`), nháp biến mất sau khi publish và gửi lặp cùng khóa giữ nguyên ID.
- **Kỳ vọng đạt:** Member nhận `403` khi đọc nháp; Coach khác nhận `404`/`403`/`404`; xuất bản lặp giữ đúng 1 biên nhận, không nhân đôi bản xuất bản.
- **Biến thể lỗi / biên:** Thiếu policy RLS trên bảng nháp (lỗi P0 AG-04 cũ đã khắc phục ở Vòng 5), xung đột phiên bản nháp, lỗi mạng khi publish.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/training/coach_training_page_test.dart`, `mobile-app/test/features/training/coach_weekly_training_flow_test.dart`, `mobile-app/test/features/training/coach_plan_publication_test.dart`, `mobile-app/test/features/training/capi06_training_v2_test.dart`
  - `PG QA`: `backend/test/weekly-training-routes.postgres.test.js`, `backend/test/weekly-plan-draft.postgres.test.js`, `backend/test/weekly-plan-publish.postgres.test.js`, `backend/test/weekly-cross-module.postgres.test.js`
  - `QA cục bộ`: **AG-04 Pass trên API QA** (báo cáo QA ngoài Git: vòng 5 Codex AG-04/AG-09, tuần `22/02/2027`).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Đã đóng lỗi P0 AG-04 trên môi trường QA ổ `F:`.

### COA-014 · Tạo, sửa khẩu phần, lưu nháp, xem trước & xuất bản thực đơn tuần (`AG-04`)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-WEEKLY-PLANS` · **Tham chiếu:** `MEM-020`
- **Hành động riêng Coach:** Toàn bộ chu trình biên soạn thực đơn dinh dưỡng tuần: tra cứu thực phẩm (`/nutrition-foods`), thêm/sửa khẩu phần gram theo ngày/bữa, lưu nháp, xem trước và xuất bản sang `MEM-020`.
- **Route Flutter & màn hình:** `/coach/features/nutrition` · `mobile-app/lib/features/training/presentation/meal_plans_page.dart`
- **API Backend:** `GET/PUT /api/v1/coach/meal-plans/:memberId`, `GET /api/v1/nutrition-foods`, các endpoint nháp/publish tuần `NUTRITION` (`backend/src/modules/nutrition/structured-nutrition.routes.js`, `backend/src/modules/training/weekly-plans.routes.js`)
- **Điều kiện tiên quyết:** Coach đang phụ trách học viên; DB QA có 9 policy RLS cho `gym_local_api` (Vòng 5).
- **Các bước chính:**
  1. Từ danh sách học viên hoặc `CoachMemberDetailPage`, mở `MealPlansPage`.
  2. Chọn món ăn, chỉnh khẩu phần gram theo ngày, lưu nháp và tải lại.
  3. Xem trước tổng kcal/macro và xuất bản chính thức cho học viên.
- **Kỳ vọng đạt:** Member chỉ thấy bản đã xuất bản (`MEM-020`); Coach khác bị chặn `404`/`403`; gửi lặp cùng khóa không tạo bản trùng.
- **Biến thể lỗi / biên:** Định lượng không hợp lệ, thiếu thực phẩm trong danh mục, lỗi RLS/mạng khi lưu nháp hoặc publish.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/training/coach_nutrition_page_test.dart`, `mobile-app/test/features/training/coach_weekly_nutrition_flow_test.dart`, `mobile-app/test/features/training/meal_plans_page_test.dart`, `mobile-app/test/features/training/capi07_meal_plans_test.dart`, `mobile-app/test/features/training/weekly_coach_round2_fixes_test.dart`
  - `PG QA`: `backend/test/weekly-nutrition-routes.postgres.test.js`, `backend/test/capi07-meal-plans.postgres.test.js`
  - `QA cục bộ`: **AG-04 Pass trên API QA** (báo cáo QA ngoài Git: vòng 5 Codex AG-04/AG-09, tuần `01/03/2027`).
- **Trạng thái & khoảng trống:** **Đạt (QA cục bộ)** · Đã đóng lỗi P0 AG-04 trên môi trường QA ổ `F:`.

### COA-015 · Coach AI giáo án tập luyện — tạo/sửa/lưu nháp không gửi/gửi (`AG-05`)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `Riêng Coach` *(nối đầu ra tới `MEM-017`)*
- **Hành động riêng Coach:** Dùng AI tạo đề xuất giáo án tập luyện tuần, chỉnh sửa trên `CoachAiPlanResultPage`, **lưu nháp (không tự gửi học viên)**, mở lại đúng chỉnh sửa và xác nhận gửi khi sẵn sàng.
- **Route Flutter & màn hình:** `/coach/features/ai` *(push `CoachAiPlanResultPage`)* · `mobile-app/lib/features/ai/presentation/coach_ai_plan_result_page.dart`, `mobile-app/lib/features/ai/data/coach_ai_workspace_api.dart`
- **API Backend:** `POST /api/v1/coach/members/:memberId/ai-plan-drafts`, `GET /api/v1/coach/ai-plans`, `GET /api/v1/coach/ai-plans/:id`, `POST /api/v1/coach/ai-plans/:id/edits`, `POST /api/v1/coach/ai-plans/:id/save-draft`, `POST /api/v1/coach/ai-plans/:id/applications`, `POST /api/v1/coach/ai-plans/:id/send` (`backend/src/modules/communication/coach-ai-plans.routes.js`, `backend/src/modules/communication/coach-ai-workspaces.routes.js`)
- **Điều kiện tiên quyết:** Coach phụ trách học viên; tích hợp thật yêu cầu khóa AI provider (`GEMINI_API_KEY` / `OPENAI_API_KEY` / `GROQ_API_KEY`).
- **Các bước chính:**
  1. Từ workspace AI Coach, yêu cầu AI sinh bản nháp tập luyện cho học viên.
  2. Mở `CoachAiPlanResultPage`, chỉnh sửa bài tập/hiệp.
  3. Bấm lưu nháp (`save-draft`) — xác nhận **chưa gửi** tới Member.
  4. Mở lại nháp, kiểm tra không mất chỉnh sửa và xác nhận gửi chính thức.
- **Kỳ vọng đạt:** Phân biệt rạch ròi giữa `Lưu nháp` và `Gửi học viên`; lỗi `503` được mask đúng và giữ nguyên nội dung chưa mất; không tạo bản trùng khi gửi lặp.
- **Biến thể lỗi / biên:** AI provider lỗi/rate limit/thiếu khóa, lỗi `503` khi lưu/tải/gửi nháp, Coach khác truy cập nháp (`404`/`403`).
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/ai/coach_ai_training_draft_flow_test.dart` *(vòng 8C1 — fake cục bộ)*, `mobile-app/test/features/ai/coach_ai_weekly_unified_draft_test.dart`, `mobile-app/test/features/ai/coach_ai_plan_draft_test.dart`
  - `PG QA`: `backend/test/coach-ai-plans.postgres.test.js`, `backend/test/coach-ai-plans.routes.test.js`, `backend/test/coach-ai-weekly-sync.postgres.test.js`
  - `QA cục bộ`: `GET /coach/ai-plans` `200` (Vòng 3) và 3 policy QA trên `coach_ai_plan_results` (Vòng 5).
  - `Tích hợp thật`: **Chặn (`AG-05`)** — chưa có khóa AI provider thật (báo cáo QA ngoài Git: `round8/8B`, `round8/8C1`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · **Kiểm thử fake `8C1` KHÔNG đánh dấu `AG-05` đạt.** Chờ khóa AI provider thử để kiểm chứng đầu–cuối.

### COA-016 · Coach AI thực đơn dinh dưỡng — tạo/sửa khẩu phần/lưu nháp/gửi (`AG-05`)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `Riêng Coach` *(nối đầu ra tới `MEM-020`)*
- **Hành động riêng Coach:** Dùng AI tạo nháp thực đơn dinh dưỡng tuần, chỉnh sửa khẩu phần theo ngày trên màn hình thật (`CoachAiPlanResultPage` + `MealPlansPage`), lưu nháp không tự gửi, xem trước kcal/macro và xác nhận gửi.
- **Route Flutter & màn hình:** `/coach/features/ai` *(push `CoachAiPlanResultPage` / `MealPlansPage`)* · `mobile-app/lib/features/ai/presentation/coach_ai_plan_result_page.dart`, `mobile-app/lib/features/training/presentation/meal_plans_page.dart`
- **API Backend:** `POST /api/v1/coach/members/:memberId/ai-plan-drafts`, `GET/POST /api/v1/coach/ai-plans/*`, `GET/PUT /api/v1/coach/meal-plans/:memberId` (`backend/src/modules/communication/coach-ai-plans.routes.js`, `backend/src/modules/communication/coach-ai-workspaces.routes.js`, `backend/src/modules/nutrition/structured-nutrition.routes.js`)
- **Điều kiện tiên quyết:** Coach phụ trách học viên; tích hợp thật yêu cầu khóa AI provider.
- **Các bước chính:**
  1. Yêu cầu AI sinh bản nháp dinh dưỡng tuần.
  2. Chỉnh khẩu phần gram theo ngày và lưu nháp (xác nhận không tự gửi).
  3. Xem trước tổng kcal/ngày và xác nhận gửi chính thức cho học viên.
- **Kỳ vọng đạt:** Dữ liệu chỉnh sửa giữ nguyên khi mở lại nháp; không tự gửi khi chỉ bấm lưu nháp; báo lỗi rõ ràng khi server từ chối.
- **Biến thể lỗi / biên:** Thiếu khóa AI provider, lỗi `503`/timeout khi lưu/gửi, sai định dạng khẩu phần gram.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/ai/coach_ai_nutrition_draft_flow_test.dart` *(vòng 8C2 — fake cục bộ)*, `mobile-app/test/features/ai/coach_ai_nutrition_week_test.dart`, `mobile-app/test/features/ai/coach_ai_weekly_unified_draft_test.dart`
  - `PG QA`: `backend/test/coach-ai-plans.postgres.test.js`, `backend/test/coach-ai-weekly-sync.postgres.test.js`
  - `Tích hợp thật`: **Chặn (`AG-05`)** — chưa có khóa AI provider thật (báo cáo QA ngoài Git: `round8/8B`, `round8/8C2`).
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · **Kiểm thử fake `8C2` KHÔNG đánh dấu `AG-05` đạt.** Còn lưu ý 2 test legacy import `coach_ai_nutrition_edit_page.dart` giữ nguyên để không mất assertion (ghi ở báo cáo QA ngoài Git: `round8/8C2`).

### COA-017 · Xem tiến độ, số đo, ảnh tiến trình học viên & bình luận
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-PROGRESS` · **Tham chiếu:** `MEM-021`, `MEM-023`, `MEM-024` *(bị chặn chéo khỏi `MEM-022`)*
- **Hành động riêng Coach:** Đọc tóm tắt tiến độ/số đo/ảnh tiến trình của **học viên được phân công** và gửi bình luận phản hồi (`/coach/progress-comments`); tuyệt đối không đọc được nhật ký cá nhân riêng tư (`MEM-022`).
- **Route Flutter & màn hình:** `/coach/features/members` *(trong `CoachMemberDetailPage`)* · `mobile-app/lib/features/coaching/presentation/coach_member_detail_page.dart`
- **API Backend:** `GET /api/v1/coach/members/:memberId/progress/summary`, `GET /api/v1/progress-comments`, `POST /api/v1/coach/progress-comments` (`backend/src/modules/tracking/progress.routes.js`)
- **Điều kiện tiên quyết:** Coach có quan hệ hợp lệ với học viên.
- **Các bước chính:**
  1. Mở chi tiết học viên được phân công.
  2. Xem số liệu tổng quan tiến độ, số đo, ảnh tiến trình và bình luận hiện có.
  3. Gửi bình luận phản hồi mới.
- **Kỳ vọng đạt:** Đọc đúng học viên mình phụ trách; bị chặn `403`/`404` với học viên khác và nhật ký riêng tư `MEM-022`.
- **Biến thể lỗi / biên:** Học viên chưa có số đo/ảnh, gửi bình luận rỗng, cố tình đọc dữ liệu của Member không thuộc Coach.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/coaching/coach_members_page_test.dart`, `mobile-app/test/features/progress/member_progress_page_test.dart`
  - `PG QA`: `backend/test/progress.postgres.test.js`, `backend/test/private-journal.test.js`, `backend/test/web-admin-t18-privacy-invariants.postgres.test.js`
- **Trạng thái & khoảng trống:** **Chỉ có Mock/PG cục bộ** · Cần kiểm chứng runtime với ảnh thật từ Supabase Storage (`AG-12`).

### COA-018 · Nhắn tin 1:1 với học viên (Realtime, ảnh, đã đọc, đổi phiên — `AG-06`)
- **Mức ưu tiên:** `P0` · **Mã dùng chung:** `SHARED-MESSAGING` · **Tham chiếu:** `MEM-025`
- **Hành động riêng Coach:** Dùng `ConversationsPage(coachMode: true)` trao đổi 1:1 với học viên được ghép, chống trùng tin, bỏ qua sự kiện sai hội thoại, cập nhật đã đọc và xóa sạch cache khi đổi tài khoản Coach.
- **Route Flutter & màn hình:** `/coach/features/messages` · `mobile-app/lib/features/messaging/presentation/conversations_page.dart`, `mobile-app/lib/features/messaging/presentation/chat_detail_page.dart`
- **API Backend:** `GET/POST /api/v1/conversations`, `GET/POST /api/v1/conversations/:id/messages`, `POST /api/v1/media/images`, token Supabase Realtime (`backend/src/modules/communication/messaging.routes.js`)
- **Điều kiện tiên quyết:** Coach có hội thoại với học viên; realtime thật cần biến `SUPABASE_*`.
- **Các bước chính:**
  1. Mở tab Tin nhắn hoặc `/coach/features/messages?conversationId=...`.
  2. Gửi văn bản/ảnh cho học viên.
  3. Nhận tin realtime, xác nhận không trùng, đúng hội thoại và cập nhật đã đọc.
  4. Đăng xuất / đổi tài khoản và xác nhận xóa cache cục bộ.
- **Kỳ vọng đạt:** Cách ly tuyệt đối hội thoại giữa các Coach (`404`); không nhân đôi tin; không rò rỉ dữ liệu sau khi đổi phiên.
- **Biến thể lỗi / biên:** Tin trùng từ realtime, sự kiện sai hội thoại, mất mạng khi gửi, đổi tài khoản khi còn màn chat mở, thiếu Supabase Realtime.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/messaging/messaging_realtime_session_regression_test.dart` *(vòng 8D1)*, `mobile-app/test/features/coach/coach_group5_messages_calls_test.dart`, `mobile-app/test/features/messaging/conversations_page_test.dart`
  - `PG QA`: `backend/test/messaging.postgres.test.js`, `backend/test/direct-messaging.postgres.test.js`, `backend/test/messaging-lifecycle.test.js`
  - `QA cục bộ`: 2-session API, cách ly `404`, đổi tài khoản APK QA (Vòng 3); báo cáo QA ngoài Git: `round8/8D1`.
  - `Tích hợp thật`: **Chặn (`AG-06`)** — giả lập cục bộ `8D1` **KHÔNG** thay thế Supabase Realtime thật trên 2 thiết bị vật lý.
- **Trạng thái & khoảng trống:** **Đạt một phần (Chặn tích hợp thật)** · Chờ dự án Supabase Realtime thử và 2 thiết bị thật (`AG-06`).

### COA-019 · Cuộc gọi thoại/video với học viên (LiveKit — `AG-12`)
- **Mức ưu tiên:** `P2` · **Mã dùng chung:** `SHARED-CALLS` · **Tham chiếu:** `MEM-026`
- **Hành động riêng Coach:** Dùng `CallsPage(coachMode: true)` xem lịch sử gọi, khởi tạo hoặc nhận cuộc gọi thoại/video với học viên qua LiveKit.
- **Route Flutter & màn hình:** `/coach/features/calls` · `mobile-app/lib/features/calls/presentation/calls_page.dart`, `mobile-app/lib/features/calls/presentation/live_call_page.dart`
- **API Backend:** `GET/POST /api/v1/calls`, `GET /api/v1/calls/incoming` (`backend/src/modules/communication/calls.routes.js`)
- **Điều kiện tiên quyết:** Có quan hệ hợp lệ với học viên; cần `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` (hoặc `CALL_TOKEN_SERVICE_URL`) và 2 thiết bị thật.
- **Các bước chính:** Mở `/coach/features/calls`, gọi hoặc nhận cuộc gọi từ học viên, bật/tắt mic/camera, kết thúc và kiểm tra lịch sử.
- **Kỳ vọng đạt:** Kết nối âm thanh/hình ảnh ổn định, ghi đúng trạng thái lịch sử cuộc gọi.
- **Biến thể lỗi / biên:** Từ chối quyền mic/camera, mất mạng, thiếu cấu hình LiveKit.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/calls/calls_api_test.dart`, `mobile-app/test/features/calls/calls_page_test.dart`, `mobile-app/test/features/calls/live_call_page_test.dart`, `mobile-app/test/features/coach/coach_group5_messages_calls_test.dart`
  - `PG QA`: `backend/test/capi10-live-calls.postgres.test.js`
  - `Tích hợp thật`: Thiếu toàn bộ biến `LIVEKIT_*` / `CALL_TOKEN_SERVICE_*` và thiết bị thật (`AG-12`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Chặn (Thiếu hạ tầng)** · Chờ server LiveKit thử và 2 thiết bị vật lý (`AG-12`).

### COA-020 · Trợ lý AI hỏi đáp & làm rõ yêu cầu cho Coach (`AG-05`)
- **Mức ưu tiên:** `P1` · **Mã dùng chung:** `SHARED-AI-CHAT` · **Tham chiếu:** `MEM-027`
- **Hành động riêng Coach:** Dùng `AiConversationsPage(coachMode: true)` hỏi đáp chuyên môn, làm rõ yêu cầu trước khi sinh nháp giáo án (`COA-015`, `COA-016`).
- **Route Flutter & màn hình:** `/coach/features/ai` · `mobile-app/lib/features/ai/presentation/ai_conversations_page.dart`, `mobile-app/lib/features/ai/presentation/ai_messages_page.dart`
- **API Backend:** `GET/POST /api/v1/ai-conversations`, `GET /api/v1/coach/ai-plans` (`backend/src/modules/communication/ai-conversations.routes.js`, `backend/src/modules/communication/coach-ai-workspaces.routes.js`)
- **Điều kiện tiên quyết:** Coach đã đăng nhập; tích hợp thật yêu cầu khóa AI provider.
- **Các bước chính:**
  1. Mở trợ lý AI từ `/coach` hoặc `/coach/features/ai`.
  2. Tạo hội thoại mới và gửi câu hỏi chuyên môn/yêu cầu huấn luyện.
  3. Theo dõi phản hồi hoặc luồng làm rõ yêu cầu trước khi chuyển sang nháp giáo án.
- **Kỳ vọng đạt:** Phản hồi gắn đúng hội thoại Coach, không rò rỉ dữ liệu học viên ngoài phạm vi phụ trách.
- **Biến thể lỗi / biên:** Thiếu khóa AI provider, rate limit/timeout provider, lỗi `PROCESSING`/`FAILED`.
- **Bằng chứng hiện có:**
  - `Mock/Fake`: `mobile-app/test/features/ai/coach_ai_conversation_flow_test.dart`, `mobile-app/test/features/coach/coach_group4_ai_preview_sync_test.dart`
  - `PG QA`: `backend/test/coach-ai-conversation.postgres.test.js`, `backend/test/coach-ai-conversation.test.js`, `backend/test/coach-ai-clarification-contract.test.js`, `backend/test/coach-ai-weekly-conversation.test.js`
  - `Tích hợp thật`: Toàn bộ biến AI đều `UNSET` trong QA cục bộ (`AG-05`, báo cáo QA ngoài Git: `round8/8B`).
- **Trạng thái & khoảng trống:** **Chặn (Thiếu hạ tầng)** · Chờ khóa AI provider thử để kiểm chứng hội thoại thật (`AG-05`).

## 6. Thống kê tổng hợp & đối chiếu bao phủ route Coach (không đếm trùng)

### 6.1. Thống kê 20 luồng `COA-xxx`
- **Theo mức ưu tiên:** `P0`: **10** (`COA-001`, `COA-006`, `COA-007`, `COA-011`, `COA-012`, `COA-013`, `COA-014`, `COA-015`, `COA-016`, `COA-018`) · `P1`: **8** (`COA-002`, `COA-003`, `COA-005`, `COA-008`, `COA-009`, `COA-010`, `COA-017`, `COA-020`) · `P2`: **2** (`COA-004`, `COA-019`) → **Tổng: 20 luồng**.
- **Theo phạm vi dùng chung:** Dùng chung/đối ứng `MEM-xxx`: **17** luồng · Riêng Coach (`COA-003`, `COA-015`, `COA-016`): **3** luồng → **Tổng: 20 luồng**.
- **Theo trạng thái kiểm chứng:**
  - `Đạt (QA cục bộ)`: **4** (`COA-007`, `COA-011`, `COA-013`, `COA-014`)
  - `Đạt một phần (Chặn tích hợp thật)`: **6** (`COA-001`, `COA-005`, `COA-012`, `COA-015`, `COA-016`, `COA-018`)
  - `Chỉ có Mock/PG cục bộ`: **8** (`COA-002`, `COA-003`, `COA-004`, `COA-006`, `COA-008`, `COA-009`, `COA-010`, `COA-017`)
  - `Chặn (Thiếu hạ tầng)`: **2** (`COA-019`, `COA-020`)
  - **Tổng: 4 + 6 + 8 + 2 = 20 luồng.**

### 6.2. Đối chiếu bao phủ 100% route Coach từ router Flutter
- **8 `coachDestinations`** (`mobile-app/lib/app/feature_navigation.dart`):
  - `/coach/features/members` → `COA-006`, `COA-007`, `COA-009`, `COA-010`, `COA-017`
  - `/coach/features/training` → `COA-013`
  - `/coach/features/nutrition` → `COA-014`
  - `/coach/features/sessions` → `COA-012`
  - `/coach/features/messages` → `COA-018`
  - `/coach/features/calls` → `COA-019`
  - `/coach/features/ai` → `COA-015`, `COA-016`, `COA-020`
  - `/coach/features/gym` → `COA-004`
- **Route lõi, public & guard** (`mobile-app/lib/app/app_router.dart`):
  - `/login`, `/loading`, `/forgot-password`, `/coach/test-flows` → `COA-001`
  - `/profile` → `COA-002`
  - `/coach` → `COA-003`
- **Sub-page mở bằng Navigator (không có route riêng):**
  - Thông báo Coach (`CoachNotificationsPage`) → `COA-005`
  - Gói PT Coach (`CoachOffersPage`) → `COA-008`
  - Lịch làm việc & chặn khung giờ (`CoachWorkWeekPage`, `CoachBlockedSlotsPage`) → `COA-011`
