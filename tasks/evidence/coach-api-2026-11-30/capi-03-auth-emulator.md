# Meta Gym — Bộ dữ liệu TEST, Xác thực & Emulator Android (CAPI-03)

- **Ngày kiểm chứng:** 2026-11-30 (UTC+7)
- **Backend local:** `http://127.0.0.1:3055/api/v1` (Emulator qua `http://10.0.2.2:3055/api/v1`)
- **Database:** `metagym_capi_live` (PostgreSQL 17.11 cô lập)
- **Emulator Android:** `emulator-5554`, package `com.metagym.meta_gym_app`
- **Manifest fixture:** [fixtures-manifest.json](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/fixtures-manifest.json) (chỉ UUID, email, vai trò, kịch bản — không chứa mật khẩu/token/hash)

---

## 1. Fixture Lifecycle & Sửa tương thích schema `0032`

- Chạy nối tiếp `0001_baseline.sql` → `0002_demo.sql` → `0003_gym_plans_demo.sql` → `seed_coach_fullflow.js --apply` → `seed_capi_supplemental.js --apply`.
- Phát hiện & sửa lỗi schema trên [seed_coach_fullflow.js](file:///f:/MetaGym/backend/scripts/seed_coach_fullflow.js): dòng 366–367 từng insert `coach_termination_requests` theo schema cũ (`status: 'PENDING'`, thiếu `requested_by_user_id`, `requested_by_role`, `counterparty_user_id`, `response_deadline_at`), gây lỗi `NOT NULL` (`23502`) sau migration `0032`. Đã cập nhật sang bản ghi V2 `PENDING_COUNTERPARTY` hợp lệ trong khi vẫn giữ nguyên localhost guard.
- Bổ sung 2 script chỉ chạy với DB `localhost`/`127.0.0.1`/`[::1]`:
  - [seed_capi_supplemental.js](file:///f:/MetaGym/backend/scripts/seed_capi_supplemental.js): thêm tài khoản bị khóa `locked@coachtest.metagym.local` (`status = 'DISABLED'`), nạp hạng `DIAMOND` (`availablePoints >= 1200`, `tierPoints = 6200`) cho `purchase@coachtest.metagym.local`, và kích hoạt `BASIC` (`1.500.000 đ`) / `STANDARD` (`2.800.000 đ`) / `ADVANCED` (`4.200.000 đ`) khi còn `INACTIVE` để test `quote` & `coach-packages`.
  - [cleanup_capi_fixtures.js](file:///f:/MetaGym/backend/scripts/cleanup_capi_fixtures.js): hỗ trợ dry-run mặc định & `--apply` để xóa đúng các bản ghi fixture tiền tố `c0ac2026-` / `ca102026-` / `[COACH_TEST]%`.

### Kết quả `verify_coach_fullflow.js`
- Chạy `node scripts/verify_coach_fullflow.js` trỏ vào `http://127.0.0.1:3055/api/v1`: **PASS 44 / 44** checks (bao gồm roster 5 học viên hiện tại của `coach@metagym.local`, empty setup Coach `schedule@coachtest.metagym.local`, 28 booking states, 7-day work slots, 3 gói PT, 410 V1 write retirement, `PAUSED` ẩn `heightCm`, `403` nhật ký riêng tư, `404` Cross-Coach, nhất quán số dư buổi).

---

## 2. Kiểm tra Auth / Phiên đồng thời / Tài khoản khóa / Phân quyền

Thực hiện qua HTTP trực tiếp tới `http://127.0.0.1:3055/api/v1`:
1. **Phiên đồng thời (Coach A + Coach B + Member ACTIVE + Admin):**
   - `POST /auth/sessions` trả `200` cho cả 4 vai trò; `GET /users/me` trả đúng `role: COACH` / `MEMBER` tương ứng đồng thời mà không ghi đè lẫn nhau.
2. **Chặn tài khoản khóa & token không hợp lệ:**
   - `POST /auth/sessions` với `locked@coachtest.metagym.local` (`status = 'DISABLED'`) trả **`403 ACCOUNT_DISABLED`**.
   - `GET /users/me` với JWT giả mạo/không hợp lệ trả **`401`**.
3. **Ranh giới vai trò & quan hệ:**
   - Coach A gọi `GET /loyalty/me` hoặc `GET /coach-payment-holds/quote`: **`403`**.
   - Coach A đọc `/coach/members/:memberId/progress/summary`: **`403`**.
   - Coach B đọc `/coach/members/:memberId` học viên của Coach A: **`404`**.

---

## 3. Kiểm chứng Emulator Android Thật (`emulator-5554`)

- **Build command:**
  `flutter build apk --debug --dart-define=APP_ENV=emulator --dart-define=API_BASE_URL=http://10.0.2.2:3055/api/v1 --dart-define=ENABLE_LOCAL_DEMO=false` (`exit 0`).
- **Cài đặt & dữ liệu sạch:** `adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk` → `pm clear com.metagym.meta_gym_app` → khởi chạy.
- **Kết quả quan sát trực tiếp trên ảnh chụp native emulator:**
  1. [01-login-coach.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots/01-login-coach.png): Màn hình đăng nhập render sắc nét, không tràn bố cục (`ENABLE_LOCAL_DEMO=false`). *Ghi chú tồn đọng từ UI*: phần accordion `Tài khoản demo` vẫn xuất hiện thu gọn trong cây UI của màn login dù đã tắt demo (sẽ xử lý ở bước dọn UI riêng ngoài phạm vi Checkpoint A).
  2. [02-coach-home-real-data.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots/02-coach-home-real-data.png): Sau khi nhập `coach@metagym.local` và bấm `Đăng nhập`, ứng dụng đi thẳng vào **`META GYM · COACH — Xin chào, Coach Demo`** và tải dữ liệu thật từ DB local:
     - `5/8 suất học viên` · `7 buổi sắp tới`
     - `Thông báo Coach · 28 thông báo chưa đọc`
     - `Ca dạy tiếp theo: 08:30 – 10:00 · TEST Coach · Lê Minh Dũng`
     - `Lịch tuần: 7/7 ngày · Khóa: 1 giờ · Đủ chuẩn`
     - `Gói PT: 3 gói · Cơ bản · 1.500.000 đ · 10 buổi · Suất: 5/8`
     - `Hội viên của tôi · Đang phụ trách 4 học viên`
  3. [03-coach-home-cold-restart.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots/03-coach-home-cold-restart.png): Sau khi `adb shell am force-stop com.metagym.meta_gym_app` và mở lại lạnh (`monkey -p ...`), app gọi `GET /api/v1/users/me` khôi phục đúng vai trò `COACH`, vào thẳng Trang chủ Coach với đầy đủ dữ liệu thật, không bị đá về màn Member hoặc mất phiên.

### Trích đoạn Access Log Backend từ phiên Emulator (đã lược bỏ token/header)
```text
POST /api/v1/auth/sessions 200 447.421 ms
GET /api/v1/realtime/subscription 200 70.502 ms
GET /api/v1/coaches/10000000-0000-4000-8000-000000000002 200 186.060 ms
GET /api/v1/coach/members 200 17.621 ms
GET /api/v1/coach/training-sessions 200 8.885 ms
GET /api/v1/coach-bookings 200 9.943 ms
GET /api/v1/coach-notifications 200 18.558 ms
GET /api/v1/coach-packages 200 2.603 ms
GET /api/v1/coaches/10000000-0000-4000-8000-000000000002/work-slots 200 8.292 ms
GET /api/v1/coach-bookings/blocks 200 5.420 ms
--- (Cold restart after am force-stop) ---
GET /api/v1/users/me 200 2.340 ms
GET /api/v1/coaches/10000000-0000-4000-8000-000000000002 200 44.849 ms
GET /api/v1/coach/members 200 31.129 ms
GET /api/v1/coach/training-sessions 200 8.524 ms
GET /api/v1/coach-bookings 200 12.203 ms
GET /api/v1/coach-notifications 200 9.513 ms
GET /api/v1/coach-packages 200 3.135 ms
GET /api/v1/coaches/10000000-0000-4000-8000-000000000002/work-slots 200 12.552 ms
GET /api/v1/coach-bookings/blocks 200 5.422 ms
```

---

## 4. Kiểm chứng Dọn dữ liệu Fixture & Bản sửa A1–A3

### Khắc phục A1–A3 theo review Checkpoint A
1. **A1 (`seed_capi_supplemental.js` — Additive Idempotent Loyalty Grant):**
   - Hợp đồng seed là **cộng dồn idempotent (không reset ngầm)**: chèn giao dịch `EARN` cố định vào `loyalty_point_transactions` (`ON CONFLICT (id) DO NOTHING RETURNING id`) **trước**, và **chỉ cộng `available_points + 1200` / `tier_points + 6200`** khi bản ghi ledger lần đầu được chèn (`grantApplied === true`).
   - Kiểm chứng chạy lại sau khi tiêu `300` điểm (`redeemLoyaltyReward`): `grantApplied = false`, `available_points = 900`, `tier_points = 6200`, `ledger_balance = 900` (khớp 100%, không bù điểm sai).
2. **A2 (`cleanup_capi_fixtures.js` — Duyệt cây sở hữu FK từ con lên cha):**
   - Suy dẫn toàn bộ ID thuộc sở hữu fixture qua FK (`coach_relationships` → `training_plans` → `training_plan_days`, `nutrition_guides` → `nutrition_guide_revisions`, `workout_logs`, `conversations`, `coach_entitlements`, `coach_bookings`, `training_sessions`, `coach_payment_holds`, `coach_termination_requests`, `coach_outcome_cases`) để xóa cả bản ghi con tạo qua API bằng `UUID` ngẫu nhiên (`gen_random_uuid()`).
   - Kiểm chứng trên PostgreSQL 17 thật sau khi gọi `PUT /coach/members/:memberId/training-plans/current`, `PUT /coach/meal-plans/:memberId` và chèn `training_plan_day_meals` UUID ngẫu nhiên:
     - Dry-run (`node scripts/cleanup_capi_fixtures.js`): exit `0`, không sửa DB (`15` user fixture vẫn còn).
     - Apply (`node scripts/cleanup_capi_fixtures.js --apply`): exit `0`, xóa sạch `0` fixture user & `0` plan/day/meal/exercise/guide/revision thuộc fixture; giữ nguyên 100% dữ liệu đối chứng của `member@metagym.local`.
3. **A3 (`seed_capi_supplemental.js` + `cleanup_capi_fixtures.js` — Phục hồi catalog nền & bảo vệ thay đổi operator khi seed lại lẫn cleanup):**
   - Trước khi kích hoạt `BASIC`/`STANDARD`/`ADVANCED` từ `INACTIVE` (`0 đ`), ghi snapshot before/after vào `metagym_ops.capi_fixture_catalog_snapshots`.
   - Khi **seed lại (`seed_capi_supplemental.js --apply`)**: luôn kiểm tra snapshot đang có (`WHERE code = $1 FOR UPDATE`) trước mọi cập nhật; nếu đã có snapshot thì **không** cập nhật `coach_package_plans` và **không** ghi đè snapshot — báo `SKIPPED_ALREADY_OVERRIDDEN` (nếu còn đúng giá trị `after`) hoặc `SKIPPED_OPERATOR_MODIFIED` (nếu operator đã tắt `INACTIVE` với giá giữ nguyên `2.800.000 đ` hoặc đổi giá `3.100.000 đ`).
   - Khi **cleanup (`cleanup_capi_fixtures.js --apply`)**:
     - Nếu `status` & `price` hiện tại khớp `after` đã ghi → phục hồi đúng trạng thái nền ban đầu (`RESTORED`) và xóa bảng snapshot.
     - Nếu người vận hành đã sửa gói sau lúc seed (sửa giá sang `3.100.000 đ`, hoặc tắt `INACTIVE` ở cả hai ca giữ giá `2.800.000 đ` / đổi giá `3.100.000 đ`) → bỏ qua không ghi đè (`SKIPPED_OPERATOR_MODIFIED`), trong khi `BASIC` và `ADVANCED` vẫn được phục hồi (`RESTORED`).

### Lệnh kiểm chứng chạy lại sau sửa A3 rerun guard
| Lệnh kiểm thử | Exit code | Pass / Fail / Skip |
|---|---|---|
| `node --check scripts/seed_coach_fullflow.js scripts/seed_capi_supplemental.js scripts/cleanup_capi_fixtures.js test/capi-fixtures-lifecycle.postgres.test.js` | `0` | OK |
| `npm run check` | `0` | OK |
| `node --test test/docs.routes.test.js` | `0` | `1 / 0 / 0` |
| `TEST_DATABASE_URL=...metagym_capi_a3_pg node --test --test-concurrency=1 test/capi-fixtures-lifecycle.postgres.test.js` | `0` | `1 / 0 / 0` |
| `TEST_DATABASE_URL=...metagym_capi_a3_pg node --test --test-concurrency=1 test/loyalty-voucher-coach-pricing.postgres.test.js` | `0` | `3 / 0 / 0` |
| `psql ... -v ON_ERROR_STOP=1 -f database/tests/schema_assertions.sql` (sau test) | `0` | `schema assertions passed` |
| `npm test` (không đặt `TEST_DATABASE_URL`) | `0` | `120 / 0 / 54` |
