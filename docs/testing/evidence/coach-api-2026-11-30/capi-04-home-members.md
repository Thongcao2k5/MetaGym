# Meta Gym — CAPI-04 Handover & Verification Report (Coach Home, Roster, Member Detail & Ownership)

- **Repository:** `F:/MetaGym`
- **Branch:** `feature/mobile/coach-experience`
- **Base commit SHA:** `ff79e1d4da168d2fe193911d2b3cdd5d4ae04628`
- **Pre-existing dirty files preserved untouched & unstaged:**
  - `mobile-app/assets/videos/catalog/.gitkeep`
  - `mobile-app/android/app/google-services.json`
  - `tasks/plan.md`
  - `tasks/todo.md`
  - `tasks/coach-api-integration-2026-11-30.md`
  - `docs/testing/evidence/coach-api-2026-11-30/capi-03-auth-emulator.md` (CRLF stat-only, zero diff)

---

## 1. CAPI-04 Code & Test Changes

1. `mobile-app/lib/features/coach/presentation/coach_home_page.dart`:
   - Preserves existing `_snapshot` data when a refresh fails instead of clearing UI into empty/mock state, while surfacing `firstError` from `getCoach` (live `ApiException` / `useV2Api`), `coach-notifications`, `coach-packages`, `work-slots`, and `coach-bookings/blocks` with retry banner.
   - **B04-R1 fix (follow-up on `5d2d210`)**: Replaced `_mergeBookings` JSON re-serialization with typed per-source helpers (`_parseV2Bookings`, `_parseV1Sessions`) merged by `entry.isV2Booking`: when either `GET /coach-bookings` (`hasBookingsUpdate`) or `GET /coach/training-sessions` (`hasSessionsUpdate`) fails, that source keeps its existing typed entries untouched while a `200 []` response clears only its own source.
   - Wired booking detail sheet CTAs (`Xem hồ sơ học viên`, `Nhắn tin`, `Mở trang Lịch dạy`) to preserve exact `memberId` / `bookingId` context via `_openBookingMemberProfile`, `_openBookingMemberMessages`, and `_openBookingSessionsPage`.
2. `mobile-app/lib/features/coaching/presentation/coach_members_page.dart`:
   - Preserves previously loaded `_members` and `_requests` on refresh failure so `CoachingErrorBanner` + `"Thử lại"` render alongside existing roster data instead of wiping the list.
3. `mobile-app/lib/features/coaching/presentation/coach_member_detail_page.dart`:
   - Added `_outcomesError` handling so failure on `GET /coach/members/:memberId/outcomes` shows `CoachingErrorBanner` + `"Thử lại"` instead of false empty copy (`"Chưa có thành quả nào được gửi cho học viên này."`).
   - Updated `_openMemberSessions(member)` to push `CoachSessionsPage` filtered by `filterMemberId` and `filterMemberName`.
   - Updated `_openMemberMessages(member)` to surface `ApiException` feedback instead of silently swallowing errors into generic conversations list.
4. `mobile-app/lib/features/sessions/presentation/coach_sessions_page.dart`:
   - Added optional `filterMemberId` and `filterMemberName`, `_activeFilterMemberId` state filtering `allItems`, and `_buildMemberFilterBanner` with `"Học viên: ..."` + `>=48dp` `"Xem tất cả"` clear button.
5. `mobile-app/test/features/coaching/capi04_home_members_navigation_test.dart` (new + B04-R1 follow-up):
   - Regression widget/navigation suite covering `5/8` occupied seats vs `4` ACTIVE distinction, partial 503 surface + data preservation + retry recovery, booking sheet CTA context (`memberId`, `bookingId`), roster refresh preservation, outcomes 503 error (`'Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'` per `ApiException.fromDio`), member-filtered `CoachSessionsPage`, exact `memberId` on `CoachMemberPlansPage` and `MealPlansPage(editable: true)`, chat failure snackbar, and B04-R1 partial refresh (`V1 fail / V2 ok`, `V2 fail / V1 ok`, `both fail`, `V1 200 []` clears only V1, `V2 200 []` clears only V2 with V1 preserved on 503, `both 200 []`).
6. `backend/test/capi04-coach-ownership.postgres.test.js` (new):
   - Real PostgreSQL 17 integration test verifying Coach A (`5/8` occupied seats vs `4` ACTIVE), `PAUSED` member hidden health (`null`), `ENDED`/`DISABLED` -> `404`, private journal -> `403`, Coach B isolation (`[]`, `404`, `403`, outcomes `200 []` with zero cross-coach leakage), Member calling Coach routes -> `403`, and `DISABLED` login -> `403 ACCOUNT_DISABLED`.

---

## 2. Fixture IDs & Live DB <-> API Reconciliation (`metagym_capi04_live` on PG 17.11 `:15458`)

Seeded in order: `0001_baseline.sql` -> `0002_demo.sql` (`demo_seed_environment='test'`) -> `0003_gym_plans_demo.sql` (`demo_seed_environment='test'`) -> `seed_coach_fullflow.js --apply` -> `seed_capi_supplemental.js --apply`.

| Entity / Scenario | Email | UUID | DB / API Expected & Observed |
|---|---|---|---|
| Coach A (primary) | `coach@metagym.local` | `10000000-0000-4000-8000-000000000002` | `coach_occupied_seats = 5`, `memberLimit = 8`, `usedSlots = 5`, `availableSlots = 3`; `4` ACTIVE + `1` PAUSED + `1` ENDED in DB |
| Coach B (empty / isolation) | `schedule@coachtest.metagym.local` | `c0ac2026-0666-464d-877e-3a403e9f0495` | `GET /coach/members` -> `200 []`; `0/8` occupied seats |
| Member ACTIVE (`gain`) | `gain@coachtest.metagym.local` | `c0ac2026-c579-4213-8067-34e0bbb0a2d3` | In `GET /coach/members` (`ACTIVE`); `GET /coach/members/:id` -> `200`, `heightCm = 170`, `healthNotes` populated |
| Member ACTIVE (`lose`) | `lose@coachtest.metagym.local` | `c0ac2026-420b-4b18-80aa-0d4191659e96` | In `GET /coach/members` (`ACTIVE`) |
| Member ACTIVE (`expiry`) | `expiry@coachtest.metagym.local` | `c0ac2026-d2a3-4ca6-84e3-67a2128a4530` | In `GET /coach/members` (`ACTIVE`), next booking card on Coach A Home |
| Member ACTIVE (`new`) | `new@coachtest.metagym.local` | `c0ac2026-f525-4373-8ba0-cee86bd95c18` | In `GET /coach/members` (`ACTIVE`) |
| Member PAUSED (`paused`) | `paused@coachtest.metagym.local` | `c0ac2026-f740-47da-8a5b-a2b3c74ab35b` | In `GET /coach/members` (`PAUSED`, `MEMBERSHIP_EXPIRED`), occupies 5th seat; `GET /coach/members/:id` -> `200`, all 7 health fields `null` |
| Member ENDED (`ended`) | `ended@coachtest.metagym.local` | `c0ac2026-2458-480c-8993-9769f5b4beb7` | Excluded from `GET /coach/members`; `GET /coach/members/:id` -> `404` |
| Member DISABLED (`locked`) | `locked@coachtest.metagym.local` | `ca102026-81b9-4091-8c2e-ec72ec80f6c8` | `POST /auth/sessions` -> `403 ACCOUNT_DISABLED`; `GET /coach/members/:id` -> `404` |

---

## 3. Route & Ownership Matrix Verified on Real PG 17 + Express (`:3056`)

| Route | Coach A (`coach@metagym.local`) | Coach B (`schedule@coachtest`) | Member (`gain@coachtest`) |
|---|---|---|---|
| `GET /api/v1/coaches/:coachId` | `200` (`memberLimit=8, usedSlots=5, availableSlots=3`) | `200` (own `0/8` on emulator) | Authenticated read |
| `GET /api/v1/coach/members` | `200` (5 rows: 4 ACTIVE + 1 PAUSED) | `200 []` | `403` |
| `GET /api/v1/coach/members/:gainId` | `200` (`ACTIVE`, health visible) | `404` | `403` |
| `GET /api/v1/coach/members/:pausedId` | `200` (`PAUSED`, 7 health fields `null`) | — | — |
| `GET /api/v1/coach/members/:endedId` | `404` | — | — |
| `GET /api/v1/coach/members/:disabledId` | `404` | — | — |
| `GET /api/v1/coach/members/:gainId/training-plans` | `200` (verified on emulator Giáo trình CTA) | `404` | `403` |
| `PUT /api/v1/coach/members/:gainId/training-plans/current` | Scope CAPI-06 | `403` | — |
| `GET /api/v1/coach/members/:gainId/outcomes` | `200` | `200 []` (filtered by `o.coach_id = $1`, zero leakage) | `403` |
| `GET /api/v1/coach/meal-plans/:gainId` | `200` (verified on emulator Thực đơn CTA) | — | `403` |
| `GET /api/v1/coach/training-sessions` | `200` (verified on emulator Lịch dạy CTA) | — | `403` |
| `GET /api/v1/coach/members/:gainId/progress/summary` | `403` (private journal protected) | `403` | — |
| `POST /api/v1/conversations` | `200` (verified on emulator Nhắn tin CTA) | — | — |

---

## 4. Real Emulator UI Screenshots (`emulator-5554`, `ENABLE_LOCAL_DEMO=false`, `http://10.0.2.2:3056/api/v1`)

All PNGs stored under `docs/testing/evidence/coach-api-2026-11-30/screenshots-capi04/` and visually inspected:

- `01-coach-a-home.png`: Coach A Home shows `5/8 suất học viên`, `Còn 3 suất`, and `Đang phụ trách 4 học viên`.
- `02-coach-a-booking-sheet.png` & `03-coach-a-detail-from-booking.png`: Tapping `Ca dạy tiếp theo` (`Lê Minh Dũng`) -> `Xem hồ sơ học viên` opens `TEST Coach · Lê Minh Dũng`.
- `04-coach-a-roster.png`: Roster shows `5 / 8 suất`, `4 Hiệu lực`, `1 Chờ xử lý`, `3 Suất trống`, chips `Tất cả (5)`, `Hiệu lực (4)`, `Tạm dừng (1)`, `Chờ xử lý (1)`, and 5 cards (no `ENDED`/`DISABLED`).
- `05-coach-a-active-detail-binh.png`: `TEST Coach · Nguyễn Thanh Bình` (`ACTIVE`) shows BMI `22.5`, `170.0 cm`, `65.0 kg`, `22.0%`, health note, and 4 CTAs.
- `06-cta-training.png`: `Giáo trình` opens Bình's 2 plans (`Đã công bố · Phiên bản 2`, `Đã lưu trữ · Phiên bản 1`).
- `07-cta-nutrition.png`: `Thực đơn` opens Bình's 7-day meal plan (`~1098 TB kcal/ngày`, `21 bữa`, `7/7 Ngày T2 – CN`).
- `08-cta-sessions-filtered.png`: `Lịch dạy` opens with filter banner `Học viên: TEST Coach · Nguyễn Thanh Bình` + `Xem tất cả` and `Buổi hẹn hôm nay (1)`.
- `09-cta-chat.png`: `Nhắn tin` opens direct 1:1 thread with `TEST Coach · Nguyễn Thanh Bình`.
- `10-coach-a-paused-detail-hanh.png`: `TEST Coach · Võ Thu Hạnh` (`Tạm dừng`) hides health declaration card and active CTAs.
- `11-coach-a-error.png`: Stopping Express `:3056` and pulling to refresh Coach A Home preserves `5/8` data and surfaces offline cache notice (`Đang xem dữ liệu đã lưu`).
- `11b-coach-a-detail-error.png` & `12-coach-a-retry-recovered.png`: Opening uncached `Phạm Khánh Linh` detail while `:3056` is stopped displays `'Không thể kết nối máy chủ. Vui lòng kiểm tra mạng và thử lại.'` + `'Thử lại'`; restarting `:3056` and tapping `'Thử lại'` loads Linh's full detail.
- `13-coach-b-home-empty.png` & `14-coach-b-roster-empty.png`: Coach B (`schedule@coachtest.metagym.local`) renders `0/8` empty Home and `Chưa có hội viên đang phụ trách.` empty Roster.
- `15-member-home.png`: Member (`gain@coachtest.metagym.local`) lands in Member Home (`META GYM`), isolated from Coach space.

---

## 5. Verification Commands & Exact Results

| Check | Command | Exit | Pass / Fail / Skip |
|---|---|---|---|
| Flutter analyze (5 files, post-B04-R1) | `flutter analyze lib/features/coach/presentation/coach_home_page.dart lib/features/coaching/presentation/coach_members_page.dart lib/features/coaching/presentation/coach_member_detail_page.dart lib/features/sessions/presentation/coach_sessions_page.dart test/features/coaching/capi04_home_members_navigation_test.dart` | `0` | `0 issues` (`No issues found!`) |
| Flutter focused tests (6 files, post-B04-R1) | `flutter test test/features/coaching/capi04_home_members_navigation_test.dart test/features/coach/coach_home_page_test.dart test/features/coaching/coach_members_page_test.dart test/features/sessions/coach_sessions_page_test.dart test/features/coaching/coach_offers_pricing_sync_test.dart test/features/membership/membership_checkout_voucher_quote_test.dart` | `0` | `28 pass / 0 fail / 0 skip` |
| Codex external repro (post-B04-R1) | `flutter test --no-pub --plain-name "CAPI-04: CoachHomePage distinguishes" C:/Users/thong/AppData/Local/MetaGym-CAPI04-review-5d2d210/v1_partial_refresh_test.dart` | `1` (line 78) | Line 66 passed (`Review V1 ca` survived partial refresh); line 78 retry assertion failed only because the unmodified external test kept `failTrainingSessions = true` |
| Schema assertions (fresh 47 migrations) | `psql ... metagym_capi04_clean -f database/tests/schema_assertions.sql` | `0` | `schema assertions passed` |
| Backend syntax check | `npm run check` (in `backend/`) | `0` | `all modules syntax OK` |
| OpenAPI contract test | `node --test test/docs.routes.test.js` | `0` | `1 pass / 0 fail / 0 skip` |
| PostgreSQL 17 focused suite | `TEST_DATABASE_URL=postgresql://postgres@127.0.0.1:15458/metagym_capi04_clean node --test --test-concurrency=1 test/capi-fixtures-lifecycle.postgres.test.js test/capi04-coach-ownership.postgres.test.js test/loyalty-voucher-coach-pricing.postgres.test.js` | `0` | `5 pass / 0 fail / 0 skip` |
| Backend default suite (no DB) | `npm test` (unset `TEST_DATABASE_URL`) | `0` | `120 pass / 0 fail / 55 skip` |
| Fixture cleanup verification | `node scripts/fixtures/cleanup_capi_fixtures.js --apply` (against `metagym_capi04_live`) | `0` | `COMMITTED`, `remainingNonFixtureUsers: 3`, catalog `RESTORED` |

---

## 6. Open Items & Handoff to CAPI-13 / Policy Notes

1. **Catalog test isolation (`loyalty-voucher-coach-pricing.postgres.test.js` -> CAPI-13)**: `loyalty-voucher-coach-pricing.postgres.test.js:348` updates `coach_package_plans.BASIC` (`session_count = 12, duration_days = 45`) while its cleanup (`line 96`) only restores `status` and `price`. Running `seed_coach_fullflow.js` afterwards on the same DB fails with `"Entitlement balance mismatch."`. Left untouched in CAPI-04; fix test isolation in **CAPI-13** alongside baseline `alreadyConsumed` without skipping tests.
2. **Offline banner overlay on pushed detail pages (`11b-coach-a-detail-error.png` -> CAPI-13)**: When `ApiCacheStatusController` shows `'Đang xem dữ liệu đã lưu'` at top without SafeArea/header clearance, it obscures the custom back button on pushed detail views. Re-verify and polish in **CAPI-13** (not counted as a full UI pass while the back button is obscured).
3. **Provider & Deploy policy (`CAPI-10–11`, `CAPI-14`)**: Per user/Codex directive, real LiveKit, AI, and FCM configuration/testing are temporarily deferred; **CAPI-10–11** will verify contracts, RBAC, mock providers, and error handling while marking real provider cases **`HOÃN THEO YÊU CẦU`** (not pass). **CAPI-14** (Render deploy/sync) remains user-owned.
4. **Coach-side writes (`CAPI-05`–`CAPI-12`)**: Ready for Codex re-review before starting **CAPI-05**.