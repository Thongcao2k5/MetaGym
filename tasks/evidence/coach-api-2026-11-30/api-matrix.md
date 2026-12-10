# Meta Gym — Coach & Loyalty API Contract Matrix (CAPI-00)

- **Ngày khóa baseline:** 2026-11-30 (UTC+7)
- **Repository:** `F:/MetaGym`
- **Nhánh công việc:** `feature/mobile/coach-experience`
- **Baseline HEAD SHA:** `b7a63fe22d0c1cea3166646d610f673dcbea9c75`
- **Các file bẩn được giữ nguyên (KHÔNG reset/stash/stage):**
  - `M mobile-app/assets/videos/catalog/.gitkeep`
  - `M tasks/plan.md`
  - `M tasks/todo.md`
  - `?? mobile-app/android/app/google-services.json`
  - `?? tasks/coach-api-integration-2026-11-30.md`
- **Phạm vi Checkpoint A:** CAPI-00, CAPI-01, CAPI-02, CAPI-03 (chưa kiểm tra E2E các thao tác ghi Coach CAPI-04..12 và chưa deploy Render CAPI-14).

---

## Phần A — Khoảng trống đã xác nhận giữa Render (`https://metagym-api.onrender.com/api/v1`), Code Local & OpenAPI

| Endpoint / Hạng mục | Hiện trạng trên Render (theo kế hoạch §2.1) | Hiện trạng trong code local (`b7a63fe`) | Khoảng trống cần xử lý ở Checkpoint A (CAPI-02) |
|---|---|---|---|
| `GET /coach-payment-holds/quote` | `422` (route cũ trên Render chưa có contract `/quote` trước `/:id`) | Đã có tại `backend/src/modules/coaching/coach-payment-holds.routes.js:189-274` (đặt trước `/:id`) và đã có trong `openapi.yaml:1200-1213`. | Bổ sung response `401/403/404/422` vào OpenAPI, kiểm thử HTTP thật trên local PG 17 với Member Kim Cương / Đồng / Coach, giữ regression R2/RR2. (Deploy Render thuộc CAPI-14). |
| `GET /loyalty/me` | `404` (Render chưa đồng bộ router + migration `0047`) | Đã có tại `backend/src/routes/loyalty.routes.js:27-38` + migration `0047_loyalty_meta_points.up.sql`. | **Thiếu khỏi `backend/docs/openapi.yaml` và `backend/test/docs.routes.test.js`**. Cần bổ sung OpenAPI, thêm `createLoyaltyRouter` vào `docs.routes.test.js`, kiểm thử thật trên local PG 17. |
| `GET /loyalty/rewards` | `404` | Đã có tại `backend/src/routes/loyalty.routes.js:40-66`. | Như trên + kiểm lọc `ALL \| VOUCHER \| SERVICE` và `422` sai query. |
| `GET /loyalty/redemptions/me` | `404` | Đã có tại `backend/src/routes/loyalty.routes.js:68-98`. | Như trên + kiểm tự hết hạn quá hạn không đang pending payment (RR1). |
| `GET /loyalty/transactions/me` | Chưa kiểm chứng trên Render | Đã có tại `backend/src/routes/loyalty.routes.js:239-266`. | Bổ sung OpenAPI + `docs.routes.test.js` + kiểm HTTP thật (`ALL \| EARN \| SPEND \| ADJUST`, Coach bị `403`). |
| `POST /loyalty/redemptions` | Chưa kiểm chứng trên Render | Đã có tại `backend/src/routes/loyalty.routes.js:100-148`. | Bổ sung OpenAPI + `docs.routes.test.js` + kiểm đổi thưởng, `Idempotency-Key` replay (`200`), trừ `availablePoints` giữ nguyên `tierPoints`. |
| `POST /loyalty/redemptions/:redemptionId/use` | Chưa kiểm chứng trên Render | Đã có tại `backend/src/routes/loyalty.routes.js:150-237`. | Bổ sung OpenAPI + `docs.routes.test.js` + kiểm Member tự dùng voucher (`200`), dịch vụ quầy trả `403 STAFF_CONFIRM_REQUIRED`, Admin xác nhận (`200`), xung đột payment pending `409 VOUCHER_IN_USE` (R1). |

---

## Phần B — Ghi chú kiến trúc Legacy V1 (`410`) vs V2 trong Backend Local

Trong `backend/src/app.js:160`:
- Mặc định `enableLegacyWrites = false`, do đó `retireLegacyWrites()` (`backend/src/modules/system/legacy-v1.routes.js`) chặn **tất cả** endpoint ghi V1 bằng HTTP `410 LEGACY_WORKFLOW_RETIRED`:
  - `POST /coach-requests`, `DELETE /coach-requests/:requestId`, `PATCH /coach/requests/:requestId`
  - `POST /relationships/:relationshipId/terminations`, `POST /coach/termination-requests`
  - `POST /coach/members/:memberId/training-plans`, `PATCH /coach/training-plans/:planId`, `POST /coach/training-plans/:planId/publications`
  - `POST /coach/members/:memberId/nutrition-guides`, `PATCH /coach/nutrition-guides/:guideId`
  - `POST /coach/training-sessions`, `PATCH /coach/training-sessions/:sessionId`
  - `POST/PATCH/DELETE /{workout-logs,meal-logs,body-measurements,progress-photos}`
- Các luồng V2 đang hoạt động trực tiếp trên App & Backend:
  - Mua gói PT trực tiếp: `POST /coach-payment-holds`, `GET /coach-payment-holds/quote`, thanh toán/xác nhận -> `coach_entitlements`
  - Lịch Coach 90 phút: `GET/PUT /coach/work-slots`, `GET /coaches/:id/work-slots`, `GET/POST/PATCH /coach-bookings`, `GET/PUT /coach-bookings/blocks`, `GET/PATCH /coach-notifications`
  - Giáo án & thực đơn V2: `PUT /coach/members/:memberId/training-plans/current`, `GET/PUT /coach/meal-plans/:memberId`, `GET /meal-plans/me`, `GET /nutrition-foods`
  - Kết thúc sớm & Thành quả: `POST /relationships/:relationshipId/early-termination-requests`, `PATCH /early-termination-requests/:requestId/respond`, `/coach/members/:memberId/outcomes`, `/member/coach-outcomes`
  - Chat, Gọi thoại/video, Thông báo, Hồ sơ: `/conversations*`, `/calls*`, `/notifications*`, `/users/me*`, `/auth/sessions*`

---

## Phần C — Bảng ánh xạ Màn hình / Nút bấm ↔ API ↔ Handler ↔ Quyền

**Quy ước trạng thái:**
- `confirmed_gap`: Đã xác nhận thiếu trên Render hoặc thiếu trong OpenAPI/`docs.routes.test.js` trước khi sửa ở CAPI-02.
- `code_present`: Có cả UI/service Flutter lẫn handler Backend, nhưng **chưa** kiểm chứng runtime E2E trên DB/Emulator ở bước hiện tại (không được ghi là đã pass).
- `runtime_verified`: Đã gọi thật qua HTTP/App trên PostgreSQL 17 local và kiểm tra DB/UI tương ứng (chỉ cập nhật sau khi chạy ở CAPI-02 / CAPI-03).

### 1. Xác thực & Phiên Coach / Member

| Màn hình / Nút bấm | Method & Path | Flutter Service / UI | Backend Handler | Quyền & Ràng buộc | Trạng thái |
|---|---|---|---|---|---|
| Đăng nhập email/mật khẩu | `POST /auth/sessions` | `AuthApi` (`auth_api.dart`) | `auth.routes.js` | Công khai; kiểm `users.status = ACTIVE`, rate limit, tăng token `sessionVersion` | `runtime_verified (local PG17 + Emulator)` |
| Đọc hồ sơ bản thân (khôi phục phiên, role) | `GET /users/me` | `ProfileApi.getProfile()` | `users.routes.js:377` | Authenticated (`MEMBER`/`COACH`/`ADMIN`) | `runtime_verified (local PG17 + Emulator)` |
| Cập nhật hồ sơ cá nhân | `PATCH /users/me` | `ProfileApi.updateProfile()` | `users.routes.js:408` | Authenticated; Coach cập nhật thông tin cá nhân / hồ sơ Coach | `code_present` |
| Đổi avatar / Xóa avatar / Lấy avatar | `POST /users/me/avatar`, `DELETE /users/me/avatar`, `GET /users/:id/avatar` | `ProfileApi` | `users.routes.js:201,277,350` | Authenticated | `code_present` |
| Đổi mật khẩu | `PATCH /users/me/password` | `ProfileApi.changePassword()` | `users.routes.js:474` | Authenticated | `code_present` |
| Quên mật khẩu (3 bước) | `POST /password-reset-requests`, `POST /password-reset-verifications`, `POST /password-resets` | `ProfileApi` | `password-resets.routes.js:69,128,145` | Công khai; gửi OTP qua `PASSWORD_RESET_DELIVERY_URL` nếu cấu hình | `code_present` |

### 2. Mua gói Coach (Quote) & Meta Points Loyalty (Member mua PT / đổi thưởng)

| Màn hình / Nút bấm | Method & Path | Flutter Service / UI | Backend Handler | Quyền & Ràng buộc | Trạng thái |
|---|---|---|---|---|---|
| Xem báo giá ưu đãi gói PT theo hạng Loyalty | `GET /coach-payment-holds/quote` | `coach_offers_page.dart:203` | `coach-payment-holds.routes.js:189` | `MEMBER` only (`403` cho Coach); tính từ `loyalty_accounts.tier_points` | `runtime_verified (local PG17)` · Render còn `422` chờ CAPI-14 |
| Danh sách gói PT & giữ chỗ 15p | `GET /coach-packages`, `GET/POST /coach-payment-holds`, `GET /coach-payment-holds/:id` | `coach_offers_page.dart:259-296`, `member_coaching_page.dart` | `coach-packages.routes.js:103`, `coach-payment-holds.routes.js` | `MEMBER` (đã có Gym `ACTIVE` + khai báo sức khỏe) | `runtime_verified (read PG17)` / giữ chỗ thuộc CAPI-05.. |
| Tóm tắt điểm & hạng Meta Points | `GET /loyalty/me` | `LoyaltyApi.getSummary()` | `loyalty.routes.js:27` | `MEMBER` only (`403` cho Coach) | `runtime_verified (local PG17 + OpenAPI)` · Render `404` chờ CAPI-14 |
| Danh sách ưu đãi đổi điểm | `GET /loyalty/rewards` | `LoyaltyApi.getRewards()` | `loyalty.routes.js:40` | Authenticated (`ALL\|VOUCHER\|SERVICE`) | `runtime_verified (local PG17 + OpenAPI)` · Render `404` chờ CAPI-14 |
| Ưu đãi đã đổi của tôi | `GET /loyalty/redemptions/me` | `LoyaltyApi.getMyRedemptions()` | `loyalty.routes.js:68` | `MEMBER` only (`403` cho Coach) | `runtime_verified (local PG17 + OpenAPI)` · Render `404` chờ CAPI-14 |
| Đổi điểm lấy voucher/dịch vụ | `POST /loyalty/redemptions` | `LoyaltyApi.redeemReward()` | `loyalty.routes.js:100` | `MEMBER` only, `Idempotency-Key` optional/unique, trừ `availablePoints` | `runtime_verified (local PG17 + OpenAPI)` |
| Dùng voucher / Admin xác nhận dịch vụ quầy | `POST /loyalty/redemptions/:redemptionId/use` | `LoyaltyApi.markRedemptionUsed()` | `loyalty.routes.js:150` | `MEMBER` / `ADMIN`; `403 STAFF_CONFIRM_REQUIRED` nếu `requires_staff_confirm=true` với Member; `409 VOUCHER_IN_USE` nếu đang giữ bởi payment `PENDING` | `runtime_verified (local PG17 + OpenAPI)` |
| Lịch sử giao dịch điểm | `GET /loyalty/transactions/me` | `LoyaltyApi.getTransactions()` | `loyalty.routes.js:239` | `MEMBER` only (`403` cho Coach) | `runtime_verified (local PG17 + OpenAPI)` |

### 3. Trang chủ Coach, Hồ sơ Coach & Học viên (`CAPI-04`)

| Màn hình / Nút bấm | Method & Path | Flutter Service / UI | Backend Handler | Quyền & Ràng buộc | Trạng thái |
|---|---|---|---|---|---|
| Trang chủ Coach — thông tin Coach | `GET /coaches/:id` | `CoachRequestsApi.getCoach()` | `coaching.routes.js` (`coach-selection`) | Authenticated; trả `memberLimit=8`, `usedSlots`, `availableSlots` | `runtime_verified (PG17 + Emulator Coach A 5/8 & Coach B 0/8)` |
| Danh sách học viên đang phụ trách | `GET /coach/members` | `CoachMembersApi.getMembers()` | `coaching.routes.js:708` | `COACH` only (`403` cho Member); trả `ACTIVE` + `PAUSED` của Coach hiện tại (loại `ENDED`/`DISABLED`) | `runtime_verified (PG17 + Emulator Coach A 5 / Coach B [] / Member 403)` |
| Chi tiết học viên (thông số, gói PT, khai báo sức khỏe) | `GET /coach/members/:memberId` | `CoachMembersApi.getMember()` | `coaching.routes.js:723` | `COACH` only (`403` cho Member); `404` nếu Coach khác / `ENDED` / `DISABLED`; `PAUSED` trả `pauseReason` và ẩn toàn bộ chỉ số sức khỏe (`null`) | `runtime_verified (PG17 + Emulator ACTIVE/PAUSED/ENDED/DISABLED/Coach B 404/Member 403)` |
| Danh sách gói PT & lịch trình tổng quan | `GET /coach-packages`, `GET /coach/training-sessions` | `coach_home_page.dart`, `CoachSessionsApi.getAll()` | `coach-packages.routes.js`, `training.routes.js` | Authenticated / `COACH` (`403` cho Member) | `runtime_verified (PG17 + Emulator)` |
| Yêu cầu nhận Coach (danh sách/chi tiết) | `GET /coach/requests`, `GET /coach/requests/:id`, `PATCH /coach/requests/:id` | `CoachRequestsApi` | `coaching.routes.js` / `legacy-v1.routes.js` | Ghi `PATCH` bị chặn `410` khi `enableLegacyWrites=false` | `runtime_verified (read + 410 PG17)` |
| Nhật ký riêng tư của Member (kiểm ranh giới quyền) | `GET /coach/members/:memberId/progress/summary` | `flow_catalog.dart` | `progress.routes.js` | Luôn trả **`403`** bảo vệ quyền riêng tư Member (cả Coach A lẫn Coach B) | `runtime_verified (403 privacy guard PG17)` |

### 4. Lịch làm việc tuần, Khung bận & Lịch hẹn PT 90 phút (`CAPI-05`)

| Màn hình / Nút bấm | Method & Path | Flutter Service / UI | Backend Handler | Quyền & Ràng buộc | Trạng thái |
|---|---|---|---|---|---|
| Xem lịch làm việc tuần Coach | `GET /coaches/:id/work-slots` | `coach_home_page.dart`, `coach_schedule_management_pages.dart`, `coach_sessions_page.dart` | `coach-schedule.routes.js` | Authenticated | `runtime_verified (PG17 + Emulator)` |
| Lưu lịch làm việc tuần (>= 6 ngày/tuần, >= 4 ca 90p liên tiếp) | `PUT /coach/work-slots` | `coach_home_page.dart:607`, `coach_schedule_management_pages.dart`, `coach_booking_page.dart:546` | `coach-schedule.routes.js` | `COACH` only; `422` nếu không liên tiếp/thiếu ngày; `409 SCHEDULE_HAS_COMMITMENTS` nếu đang có cam kết | `runtime_verified (PG17 + Emulator Coach B)` |
| Danh sách lịch hẹn PT 90p | `GET /coach-bookings` | `coach_home_page.dart:180`, `coach_sessions_page.dart`, `coach_booking_history_page.dart` | `coach-bookings.routes.js:251` | `COACH` / `MEMBER` đúng chủ thể | `runtime_verified (PG17 + Emulator Coach & Member)` |
| Khung giờ còn trống | `GET /coach-bookings/available-slots` | `coach_booking_page.dart` / Member booking | `coach-bookings.routes.js:264` | `MEMBER` / `COACH`; loại bỏ slot đã đặt hoặc bị `coach_slot_blocks` chặn theo `Asia/Ho_Chi_Minh` | `runtime_verified (PG17 + API live block/unblock)` |
| Hoàn tất / Vắng / Hủy buổi PT (Coach) & đồng bộ Member | `POST /coach-bookings`, `PATCH /coach-bookings/:id` | `coach_home_page.dart:496,542`, `coach_sessions_page.dart`, `coach_schedule_picker_page.dart:382` | `coach-bookings.routes.js:514,546` | `COACH` dùng `COMPLETE` / `NO_SHOW` / `CANCEL` (bắt buộc reason), bị `403` với `RESCHEDULE`; `409 BOOKING_TIME` nếu trước giờ kết thúc; trừ `remaining_sessions` & ghi `charged_at` idempotent; V1 `training_sessions.id` trả `404` | `runtime_verified (PG17 + Emulator Coach A -> Member gain)` |
| Xem & bật/tắt khung giờ bận | `GET /coach-bookings/blocks`, `PUT /coach-bookings/blocks` | `coach_home_page.dart:210,651`, `coach_schedule_management_pages.dart` | `coach-bookings.routes.js:319,331` | `COACH` only (`403` cho Member); `409` nếu trùng booking đã đặt; timezone `+07:00` | `runtime_verified (PG17 + Emulator Coach A)` |
| Thông báo lịch Coach & đánh dấu đã đọc | `GET /coach-notifications`, `PATCH /coach-notifications/:id/read` | `coach_notifications_page.dart:237,294,328`, `coach_home_page.dart:196` | `coach-bookings.routes.js:202,221` | `COACH` / `MEMBER` nhận thông báo sau lifecycle booking | `runtime_verified (GET + trigger PG17 + Emulator)` / `code_present (PATCH)` |

### 5. Giáo án V2 & Thực đơn có cấu trúc (`CAPI-06`, `CAPI-07`)

| Màn hình / Nút bấm | Method & Path | Flutter Service / UI | Backend Handler | Quyền & Ràng buộc | Trạng thái |
|---|---|---|---|---|---|
| Danh mục bài tập chuẩn | `GET /catalog/exercises` (qua `CatalogApi.getExercises()`) | `CoachTrainingApi` | `catalog.routes.js` | Authenticated | `runtime_verified (PG17 + Emulator)` |
| Xem danh sách & chi tiết giáo án của học viên | `GET /coach/members/:memberId/training-plans`, `GET /training-plans/:planId`, `GET /training-plans/me/active`, `GET /training-plans/me/history` | `CoachTrainingApi.getPlans()`, `getPlan()`, `MemberTrainingApi` | `training.routes.js:205,225` | `COACH` đúng quan hệ (`404` nếu Coach khác, `403` cho Member) / `MEMBER` sở hữu | `runtime_verified (PG17 + Emulator Coach A -> Member gain)` |
| Lưu & phát hành Giáo án V2 hiện tại | `PUT /coach/members/:memberId/training-plans/current` | `CoachTrainingApi.saveCurrent()` | `training.routes.js:243` | `COACH` đúng quan hệ `ACTIVE` (`403` nếu `PAUSED`/`ENDED`/Coach B/Member); cập nhật `ACTIVE` giữ nguyên `ARCHIVED` history | `runtime_verified (PG17 + Emulator Coach A -> Member gain)` |
| Ghi giáo án V1 (đã ngừng ghi) | `POST /coach/members/:memberId/training-plans`, `PATCH /coach/training-plans/:planId`, `POST .../publications` | `CoachTrainingApi.create/update/publish` | `legacy-v1.routes.js` | Trả **`410 LEGACY_WORKFLOW_RETIRED`** khi `enableLegacyWrites=false` | `runtime_verified (410 PG17)` |
| Danh mục thực phẩm chuẩn (kcal/100g) | `GET /nutrition-foods` | `meal_plans_page.dart:240` | `structured-nutrition.routes.js:97` | `COACH` only (`403` nếu sai role) | `runtime_verified (PG17 + Emulator)` |
| Xem & lưu Thực đơn 7 ngày V2 cho học viên | `GET /coach/meal-plans/:memberId`, `PUT /coach/meal-plans/:memberId` | `coach_nutrition_page.dart:259`, `meal_plans_page.dart:512` | `structured-nutrition.routes.js` | `COACH` đúng quan hệ (`403` cho Member); Member chỉ đọc `GET /meal-plans/me` | `runtime_verified (PG17 + Emulator + Member sync)` |
| Hướng dẫn dinh dưỡng V1 (lịch sử/đã ngừng ghi) | `GET /coach/members/:memberId/nutrition-guides`, `POST/PATCH` | `CoachNutritionApi` | `training.routes.js` / `legacy-v1.routes.js` | Ghi trả `410` khi `enableLegacyWrites=false` | `runtime_verified (410 PG17)` |

### 6. Chấm dứt sớm & Thành quả Before/After (`CAPI-08`)

| Màn hình / Nút bấm | Method & Path | Flutter Service / UI | Backend Handler | Quyền & Ràng buộc | Trạng thái |
|---|---|---|---|---|---|
| Danh sách yêu cầu chấm dứt sớm | `GET /early-termination-requests/me` | `CoachMembersApi.getTerminationRequests()` | `coaching.routes.js` | `COACH` / `MEMBER` liên quan | `runtime_verified (Emulator on Member Detail)` |
| Tạo yêu cầu chấm dứt sớm | `POST /relationships/:relationshipId/early-termination-requests` | `CoachMembersApi.requestTermination()` | `coaching.routes.js` | `COACH` / `MEMBER` trong quan hệ | `runtime_verified (CAPI-08a: PG17 + Coach/Member emulator)` |
| Phản hồi yêu cầu (`ACCEPT` / `REJECT` / `WITHDRAW`) | `PATCH /early-termination-requests/:requestId/respond` | `CoachMembersApi.respondTermination()` | `coaching.routes.js` | Đúng đối tác / người tạo; 72h SLA / Admin escalation | `runtime_verified (CAPI-08a: PG17 + Member acceptance UI)` |
| Coach xem / tải ảnh / gửi thành quả Member | `GET/POST /coach/members/:memberId/outcomes`, `DELETE /coach/outcomes/:outcomeId`, `POST /media/images` (`COACH_OUTCOME`) | `CoachOutcomeApi` | `coach-outcomes.routes.js:181,203,284`, `media.routes.js` | `GET` lọc `o.coach_id = $1 AND o.member_id = $2` (Coach B trả `200 []`, `0` rò rỉ dữ liệu Coach A; Member nhận `403`); `POST/DELETE` thuộc CAPI-08 | `runtime_verified (CAPI-08b: PG17 + LOCAL upload/ACL; Member emulator)` |
| Member xem & duyệt/từ chối công khai thành quả | `GET /member/coach-outcomes`, `PATCH /member/coach-outcomes/:outcomeId` | `CoachOutcomeApi`, `member_outcome_consent_page.dart` | `coach-outcomes.routes.js:311,332` | `MEMBER` chính chủ; sau `APPROVED` mới xuất hiện ở `GET /coaches/:coachId/outcomes` | `runtime_verified (CAPI-08b: PG17 + anonymous/name/withdraw emulator)` |

### 7. Nhắn tin, Gọi thoại/video, Thông báo in-app & Realtime (`CAPI-09`, `CAPI-10`, `CAPI-11`)

| Màn hình / Nút bấm | Method & Path | Flutter Service / UI | Backend Handler | Quyền & Ràng buộc | Trạng thái |
|---|---|---|---|---|---|
| Mở / tải danh sách hội thoại 1-1 | `POST /conversations`, `GET /conversations` | `MessagingApi.startConversation/getConversations` | `messaging.routes.js` | `COACH` / `MEMBER` trong quan hệ | `runtime_verified (GET PG17 + POST/GET Emulator)` |
| Tải & gửi tin nhắn văn bản / ảnh (idempotent) | `GET/POST /conversations/:relationshipId/messages`, `POST /media/images` (`MESSAGE`), `GET /media/images/:mediaId/access-url` | `MessagingApi` | `messaging.routes.js`, `media.routes.js` | Đúng 2 bên quan hệ; `clientMessageId` chống trùng | `runtime_verified (GET text PG17)` / `code_present (POST/img)` |
| Đánh dấu đã đọc | `PATCH /conversations/:relationshipId/read-state` | `MessagingApi.markRead()` | `messaging.routes.js` | Thành viên hội thoại | `code_present` |
| Tạo cuộc gọi, lấy incoming, trạng thái & token LiveKit | `GET /calls`, `GET /calls/incoming`, `GET/PATCH /calls/:callId`, `POST /calls`, `POST /calls/:callId/access-tokens` | `CallsApi` | `calls.routes.js` | Cần cấu hình `LIVEKIT_*` / `CALL_TOKEN_SERVICE_URL` để vào phòng thật (nếu thiếu -> `503`) | `runtime_verified (GET PG17 + Emulator)` / `code_present (POST/PATCH/token)` |
| Hộp thư thông báo chung, preferences & FCM token | `GET /notifications`, `GET /notifications/unread-count`, `PATCH /notifications/:id/read`, `PATCH /notifications/read-all`, `GET/PUT /notifications/preferences`, `POST/DELETE /notifications/device-tokens` | `NotificationsApi` | `notifications.routes.js` | Authenticated; push FCM thực cần `FCM_*` | `runtime_verified (GET + device-tokens Emulator)` / `code_present (PATCH/PUT)` |
| Kênh Realtime SSE | `GET /realtime/subscription` | `realtime` client | `realtime.js:60` | Authenticated | `runtime_verified (Emulator)` |

### CAPI-08 verification update (Codex takeover)

- Early termination V2 create/respond: PostgreSQL lifecycle and Coach–Member acceptance on emulator verified; see `capi-08-termination-outcomes.md`.
- Outcomes upload/create/delete and participant/outsider photo ACL: PostgreSQL with LOCAL disk storage verified.
- Member consent: emulator anonymous approval → name opt-in → withdrawal with photo removal; API/DB and old URL checks agree. Proxy private cache 60s; owner-signed URL TTL 300s while READY.
- 08b error/toggle changes: widget regression verified; final source APK smoke remains CAPI-13.

### CAPI-09–13 verification update (Codex takeover)

These later checks supersede the earlier `code_present` status above for the listed operations. They apply to the local test stack, not Render deployment.

| Contract | Actual verification |
|---|---|
| Conversation text, native image upload and read-state | Coach and Member emulator sessions exchanged messages and received images; actual media/message IDs and one-row idempotency/read-state verified. `capi-09-messaging.md` |
| Calls create/incoming/answer/reject/end/history/token | PostgreSQL/HTTP + verified local SDK JWT grants + Flutter tests. Real LiveKit audio/video **deferred by user**. `capi-10-11-provider-contracts.md` |
| AI create/rename/messages/retry/delete/ownership | PostgreSQL/HTTP with local responder; absent provider 503 and duplicate request protection verified. Real model output **deferred by user**. |
| Notifications dispatch/dedupe/preferences/read/read-all/device tokens | PostgreSQL/HTTP plus injected FCM adapter; route payload, ownership, unread counts, token reassignment and unregister verified. Physical FCM delivery **deferred by user**. |
| Coach professional profile and avatar upload/read/delete | Actual local API, new login and emulator professional form/avatar; UI deletion, profile null and old avatar URL 404. Fixed duplicated API prefix. `capi-12-profile-runtime.md` |
| Live login / native UI | Demo and simulated biometric controls hidden with demo false. Final APK, 375dp, text 1.3, Light/Dark/reduced blur, API-down/retry, revoked session returning to login verified. |
| First paid entitlement on existing relationship | Fixed settlement; PostgreSQL regression preserves original relationship and ACTIVE first package, amount mismatch/idempotency/capacity guards. `capi-13-first-package-fix.md` |
| Overall acceptance | Flutter 490/490; backend 189 passed / 0 failed / 1 external Supabase skip; Admin web 65/65 and build passed. User selected Admin operations only; API/UI/audit restrictions and formerly failing privacy tests now agree. **CAPI-13 signed off for agreed local scope**. `capi-13-regression-review.md` |

### Admin privacy decision (2026-11-30)

Admin manages contact/account, memberships, payments and operational status. Member private profile fields are omitted from Admin responses and rejected in PATCH, including null clears. Private media cannot be attached as a public avatar. Member self-service and public Coach professional profiles retain their existing contracts. See `capi-13-regression-review.md`. No deployment performed.
