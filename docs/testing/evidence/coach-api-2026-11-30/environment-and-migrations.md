# Meta Gym — Kiểm chứng Môi trường & Migration (CAPI-01)

- **Ngày thực hiện:** 2026-11-30 (UTC+7)
- **Database engine:** PostgreSQL 17.11 (`F:\Postgresql\17\bin\postgres.exe`) chạy cô lập trên `127.0.0.1:15455` (data dir tạm tại `%TEMP%\metagym-capi-pg17\data`).
- **Backend kiểm thử cục bộ:** Express API (`backend/src/server.js`) chạy cô lập trên `http://127.0.0.1:3055/api/v1` kết nối tới `metagym_capi_live`.

---

## 1. Kết quả kiểm chứng Migration (`0001`–`0047`)

| Database cô lập | Đường kiểm chứng | Kết quả `migrate.js` | Kết quả `schema_assertions.sql` | Ghi chú |
|---|---|---|---|---|
| `metagym_capi_fresh` | Cài mới từ đầu (`0001` → `0047`) | **PASS** — `47 migration(s) applied` (`0001_foundation.up.sql` .. `0047_loyalty_meta_points.up.sql`) | **PASS** — `schema assertions passed` (exit `0`) | Ledger `metagym_ops.schema_migrations` đủ 47 bản ghi |
| `metagym_capi_upgrade` | Nâng cấp nối tiếp (`0001..0046` → `0047`) | **PASS** — Stage 1: `46 applied` (`max=0046_news_articles.up.sql`); Stage 2: `1 applied` (`max=0047_loyalty_meta_points.up.sql`) | **PASS** — `schema assertions passed` (exit `0`) | Bảng mới: `loyalty_accounts`, `loyalty_rewards` (5 dòng mặc định), `loyalty_redemptions`, `loyalty_point_transactions`; cột mới trên `payments` & `coach_payment_holds` khớp schema |
| `metagym_capi_clean` | DB sạch cho `TEST_DATABASE_URL` | **PASS** — `47 migration(s) applied` | N/A | Không seed Admin/Demo trước để tránh đụng `uq_users_single_admin` |
| `metagym_capi_live` | DB chạy Backend + Fixture + Emulator | **PASS** — `47 migration(s) applied` | N/A | Dùng riêng cho API server local `127.0.0.1:3055` |

---

## 2. Kết quả kiểm tra Health Endpoint Local Backend

- `GET http://127.0.0.1:3055/api/v1/health` → **HTTP 200**
  ```json
  {"data":{"api":"AVAILABLE","database":"AVAILABLE"}}
  ```

---

## 3. Bảng kiểm tra cấu hình Provider (không lộ secret)

Kiểm tra file `backend/.env` trong workspace và biến môi trường runtime của tiến trình test:

| Nhóm dịch vụ | Biến môi trường kiểm tra | Trạng thái trong `backend/.env` | Cấu hình trên Backend Test Local (`3055`) | Tác động & Ghi chú |
|---|---|---|---|---|
| File `backend/.env` | `f:\MetaGym\backend\.env` | **Không tồn tại** (`not_configured`) | Truyền env test cô lập theo tiến trình | Không dùng DB/secret production |
| Database | `DATABASE_URL` | `not_configured` | `configured` (PG 17 local `127.0.0.1:15455`) | Cô lập hoàn toàn khỏi Render/cloud |
| Auth / JWT | `JWT_SECRET`, `APP_TIMEZONE` | `not_configured` | `configured` (JWT test cục bộ, `Asia/Ho_Chi_Minh`) | Không dùng secret thật |
| Coach V1 Flag | `ENABLE_COACH_WORKFLOWS` | `not_configured` (mặc định `false`) | `false` (`retireLegacyWrites()` chặn write V1 `410`) | Khớp mặc định của `app.js` / `server.js` |
| Storage (Ảnh/Media) | `SUPABASE_URL`, `SUPABASE_SECRET_KEY`, `SUPABASE_STORAGE_BUCKET`, `MEDIA_STORAGE_DIR` | `not_configured` | `MEDIA_STORAGE_DIR` local (`%TEMP%\metagym-capi-pg17\media`); Supabase `not_configured` | `server.js` tự fallback sang `LocalImageStorage` ở `NODE_ENV=development` |
| LiveKit / Calls | `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `CALL_TOKEN_SERVICE_URL` | `not_configured` | `not_configured` | Token phòng gọi trả `503` khi thiếu credential LiveKit thật (cần cho CAPI-10) |
| AI Assistant | `OPENAI_API_KEY`, `AI_API_KEY`, `OPENAI_MODEL` | `not_configured` | `not_configured` | Trợ lý AI ngoài trả `503` nếu không có API key (cần cho CAPI-12) |
| Push FCM | `FCM_PROJECT_ID`, `FCM_CLIENT_EMAIL`, `FCM_PRIVATE_KEY` | `not_configured` | `not_configured` | In-app notifications hoạt động trên DB; push FCM thực cần credential Google Service Account |
| Password Reset OTP | `PASSWORD_RESET_DELIVERY_URL`, `PASSWORD_RESET_DELIVERY_TOKEN` | `not_configured` | `not_configured` | Thiếu webhook gửi OTP bên ngoài ở local test |
| Cổng thanh toán Sandbox | `VNPAY_*`, `MOMO_*`, `ZALOPAY_*`, `PAYMENT_GATEWAY` | `not_configured` | `PAYMENT_GATEWAY=ZALOPAY`; merchant sandbox `not_configured` | `mock-confirmations` vẫn khả dụng khi `NODE_ENV!=production` để test hold/voucher local |
