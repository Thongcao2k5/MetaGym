# Meta Gym — Kiểm chứng Quote & 6 API Loyalty (CAPI-02)

- **Ngày kiểm chứng:** 2026-11-30 (UTC+7)
- **Backend kiểm thử cục bộ:** `http://127.0.0.1:3055/api/v1` trên PostgreSQL 17.11 (`metagym_capi_live` / `metagym_capi_clean`).
- **Lưu ý Render:** Kết quả dưới đây xác nhận contract & hành vi trên backend/DB local; môi trường Render (`https://metagym-api.onrender.com/api/v1`) **chưa deploy** trong Checkpoint A (thuộc CAPI-14).

---

## 1. Thay đổi OpenAPI & Bảo vệ Contract Route

- [openapi.yaml](file:///f:/MetaGym/backend/docs/openapi.yaml):
  - Bổ sung đầy đủ 6 endpoint `/loyalty/*` dưới tag `06. Vouchers & Promotions` (giữ nguyên đúng 19 section theo invariant của `docs.routes.test.js`):
    - `GET /loyalty/me`
    - `GET /loyalty/rewards`
    - `GET /loyalty/redemptions/me`
    - `POST /loyalty/redemptions`
    - `POST /loyalty/redemptions/{redemptionId}/use`
    - `GET /loyalty/transactions/me`
  - Bổ sung response `401 / 403 / 404 / 422` cho `GET /coach-payment-holds/quote`.
- [docs.routes.test.js](file:///f:/MetaGym/backend/test/docs.routes.test.js):
  - Bổ sung `createLoyaltyRouter` vào `listMountedOperations()` để CI bắt buộc kiểm tra phủ OpenAPI cho cả `/loyalty/*`.

---

## 2. Kết quả chạy kiểm thử tự động (Automated Suites)

| Lệnh kiểm thử | Exit code | Pass / Fail / Skip | Phạm vi |
|---|---|---|---|
| `cd f:\MetaGym\backend && node --test test/docs.routes.test.js` | `0` | `1 / 0 / 0` | OpenAPI JSON hợp lệ, 19 tag, mọi route gắn trên Express (kể cả `/loyalty/*` & `/coach-payment-holds/quote`) đều khớp |
| `cd f:\MetaGym\backend && npm run check` | `0` | N/A (cú pháp toàn bộ file `src/` OK) | Kiểm tra `node --check` toàn bộ backend |
| `cd f:\MetaGym\backend && $env:TEST_DATABASE_URL='postgresql://postgres@127.0.0.1:15455/metagym_capi_clean'; node --test --test-concurrency=1 test/loyalty-voucher-coach-pricing.postgres.test.js` | `0` | `3 / 0 / 0` | R1 (khóa voucher khi payment PENDING & concurrency), R2 (báo giá Bronze–Diamond & giữ/hoàn tiền), RR1 (voucher hết hạn khi payment PENDING) trên PostgreSQL 17 thật |
| `cd f:\MetaGym\backend && npm test` (không đặt `TEST_DATABASE_URL`) | `0` | `120 / 0 / 53` | Suite unit/mock đạt 120; 53 test Postgres bị skip khi không đặt `TEST_DATABASE_URL` |
| `cd f:\MetaGym\mobile-app && flutter test test/features/coaching/coach_offers_pricing_sync_test.dart test/features/membership/membership_checkout_voucher_quote_test.dart` | `0` | `6 / 0 / 0` | Widget/API regression R2, R3, RR2 trên Flutter |

---

## 3. Kết quả kiểm thử HTTP thật cho Quote & 6 API Loyalty

Tất cả các cuộc gọi thực thi trực tiếp trên `http://127.0.0.1:3055/api/v1` sau khi seed `purchase@coachtest.metagym.local` (`DIAMOND`, `availablePoints=1200`, `tierPoints=6200`) và `gain@coachtest.metagym.local` (`BRONZE`). Mọi JWT/mật khẩu đã được lược bỏ khỏi log:

1. **`GET /coach-payment-holds/quote`**
   - Không có `planCode` (Member `DIAMOND`): HTTP `200`, `tier: "DIAMOND"`, `discountPercent: 10`, đủ 3 gói `quotes`.
   - `?planCode=BASIC` (Member `DIAMOND`): HTTP `200`, `{ planCode: "BASIC", originalAmount: 1500000, discountPercent: 10, discountAmount: 150000, amount: 1350000 }`.
   - `?planCode=BASIC` (Member `BRONZE`): HTTP `200`, `{ planCode: "BASIC", originalAmount: 1500000, discountPercent: 0, discountAmount: 0, amount: 1500000 }`.
   - `?planCode=bad!`: HTTP `422 VALIDATION_ERROR`.
   - Caller role `COACH`: HTTP `403 FORBIDDEN`.
2. **`GET /loyalty/me`**
   - Member `DIAMOND`: HTTP `200`, `{ availablePoints: 1200, tierPoints: 6200, tier: "DIAMOND" }`.
   - Caller role `COACH`: HTTP `403 FORBIDDEN`.
3. **`GET /loyalty/rewards`**
   - `?category=ALL`: HTTP `200`, `5` ưu đãi.
   - `?category=SERVICE`: HTTP `200`, `2` ưu đãi dịch vụ.
   - `?category=BAD`: HTTP `422 VALIDATION_ERROR`.
4. **`POST /loyalty/redemptions`**
   - Đổi `rw-voucher-100` (`300` điểm) kèm `Idempotency-Key`: HTTP `201`, trừ `availablePoints` còn `900`, giữ nguyên `tierPoints = 6200`.
   - Gửi lại cùng `Idempotency-Key`: HTTP `200`, trả lại cùng `redemption.id` không trừ thêm điểm.
   - Caller role `COACH`: HTTP `403 FORBIDDEN`.
5. **`GET /loyalty/redemptions/me`**
   - `?status=UNUSED`: HTTP `200`, thấy `1` bản ghi vừa đổi.
   - Caller role `COACH`: HTTP `403 FORBIDDEN`.
6. **`POST /loyalty/redemptions/:redemptionId/use`**
   - Member tự dùng voucher thường (`rw-voucher-100`): HTTP `200`, `status: "USED"`.
   - Member tự dùng dịch vụ quầy (`rw-inbody`, `requiresStaffConfirm: true`): HTTP `403 STAFF_CONFIRM_REQUIRED`.
   - Admin xác nhận `rw-inbody`: HTTP `200`, `status: "USED"`.
7. **`GET /loyalty/transactions/me`**
   - `?type=ALL`: HTTP `200`, `3` giao dịch (`EARN` khởi tạo + `2 SPEND`).
   - `?type=SPEND`: HTTP `200`, `2` giao dịch trừ điểm.
   - Caller role `COACH`: HTTP `403 FORBIDDEN`.
