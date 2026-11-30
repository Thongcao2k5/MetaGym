# CAPI-05 Handover — Weekly Schedule (`05a`), Blocked Slots, and V2 Booking Lifecycle (`05b`)

- **Repository / Branch:** `F:/MetaGym` · `feature/mobile/coach-experience`
- **Slice 05a commit SHA:** `24937d5` (`fix(coaching): harden CAPI-05a weekly schedule contiguity, timezone and block error handling`)
- **Slice 05b base:** `24937d5` (staged for next sequential commit)
- **Live E2E Test Environment:** PostgreSQL 17.11 (`127.0.0.1:15459`, `metagym_capib_clean` & `metagym_capib_live`) + local Express API (`http://127.0.0.1:3057/api/v1`, `ENABLE_COACH_WORKFLOWS=false`) + Android Emulator (`emulator-5554`, `com.metagym.meta_gym_app`, `APP_ENV=emulator`, `API_BASE_URL=http://10.0.2.2:3057/api/v1`, `ENABLE_LOCAL_DEMO=false`).
- **Credentials hygiene:** Zero passwords, hashes, or tokens written into repo files or evidence.

---

## 1. Fixes & Behavior Verified

### Slice 05a (`24937d5`) — Weekly Work Slots & Blocked Slots (`coach_schedule_management_pages.dart`)
- Fixed `_kSchedulePresets['full-day']` to strictly 8 contiguous 90-minute slots (`06:00` through `16:30`) and added `'13:30'`, `'15:00'`, `'16:30'` to `_kWorkSlotCatalog`.
- Added client-side 90-minute contiguity & end-of-day (`<= 1440`) validation in `_CoachWorkWeekPageState._save()` before `PUT /coach/work-slots`.
- Normalized `_CoachBlockedSlotsPageState` selected dates in `Asia/Ho_Chi_Minh` (`+07:00`) via `DateTime.utc(gymNow.year, gymNow.month, gymNow.day)`.
- Propagated errors from `GET /coaches/$coachId/work-slots` (instead of silently swallowing) with retry UI; on unconfigured `200 []` weekdays in live mode, `_slotsForSelectedDate()` returns `const []` without injecting fake slots and disables submit (`Khóa ca 90 phút này`).

### Slice 05b — V2 Booking Lifecycle & Legacy V1 Isolation (`coach_sessions_page.dart`)
- Hid legacy `+ Tạo buổi tập` FAB in `_useV2Api == true` live mode (`canCreate` gated by `!_useV2Api`).
- Hardened `_CoachSessionsPageState._load()` and `build()` to track per-source fetch completion (`membersOk`, `sessionsOk`, `bookingsOk`, `workDaysOk`, `blocksOk`, `notifsOk`), preserve prior entries on partial `503` refresh failure while clearing only sources that succeed with `200 []`, and render `CoachingErrorBanner` + `Thử lại` above preserved items.
- Verified Coach V2 `COMPLETE` / `NO_SHOW` / `CANCEL` (mandatory reason) call `PATCH /coach-bookings/:id` without offering a Coach `RESCHEDULE` CTA, while legacy V1 rows (`isV2Booking == false`) stay isolated on `CoachSessionsService` and never route to `/coach-bookings/:id`.

---

## 2. Live Emulator + API + PostgreSQL E2E Evidence (`metagym_capib_live`)

**Fixtures used:**
- Coach A: `coach@metagym.local` (`10000000-0000-4000-8000-000000000002`)
- Coach B (empty initial schedule): `schedule@coachtest.metagym.local` (`c0ac2026-0666-464d-877e-3a403e9f0495`)
- Member (`gain`): `gain@coachtest.metagym.local` (`c0ac2026-c579-4213-8067-34e0bbb0a2d3`)
  - Active entitlement: `c0ac2026-17b8-43de-8730-f53384d1ac95` (initial `remaining_sessions = 8 / 10`)
  - Ended V2 booking completed via UI: `c0ac2026-5e49-4db6-896f-37c8afdf54c3` (`2026-11-30 08:30–10:00`)
  - Future V2 booking cancelled via UI: `c0ac2026-9f70-40ed-8edb-f0050fb43b12` (`2026-12-02 08:30–10:00`)

**Observed end-to-end transitions:**
1. **Coach B Weekly Schedule (`PUT /coach/work-slots`)**: Applied `Cả ngày (8 ca 90p)` preset -> tapped `Lưu lịch làm việc tuần` -> snackbar `Đã lưu lịch làm việc tuần (6/7 ngày).` & home tile `6/7 ngày · Đủ chuẩn`. PG check on `coach_weekly_slots`: `schedule@coachtest.metagym.local` = `48` rows (`6 days × 8 slots`).
2. **Coach A Sessions V2 Mode**: Opened `Lịch dạy` tab on emulator -> legacy `+ Tạo buổi tập` FAB is absent.
3. **Coach A Block / Unblock (`PUT /coach-bookings/blocks`) & Member `available-slots`**:
   - Attempting to block an already-booked slot (`T3, 01/12 10:00–11:30`) surfaced inline `Khung ngoài lịch làm việc hoặc đã được đặt` (`409`).
   - Blocking open slot `T3, 01/12 13:00–14:30` (`Họp chuyên môn huấn luyện viên`) added PG row `2026-12-01 13:00:00` in `coach_slot_blocks`; unblocking via trash button (`Mở lại ca`) showed `Đã mở lại khung giờ.` and removed the block.
   - Verified `GET /coach-bookings/available-slots?entitlementId=c0ac2026-17b8-43de-8730-f53384d1ac95&date=2026-12-04` as `gain@coachtest.metagym.local` across block/unblock toggle: `2026-12-04T06:00:00.000Z` -> `beforeHas: true`, `blockedHas: false`, `afterHas: true`.
4. **Coach A `COMPLETE` on ended booking (`c0ac2026-5e49-4db6-896f-37c8afdf54c3`)**:
   - Confirmed via `Hoàn thành` -> `Xác nhận` on emulator.
   - PG after action: `status = 'COMPLETED'`, `charged_at = '2026-11-30 17:15:13.11194+07'`, `coach_entitlements.remaining_sessions`: `8 -> 7`, `coach_notifications` count for `gain`: `2 -> 3`.
5. **Coach A `CANCEL` with mandatory reason (`c0ac2026-9f70-40ed-8edb-f0050fb43b12`)**:
   - Opened `Sắp tới` -> detail sheet (confirmed no `Đổi lịch` CTA) -> `Hủy ca` -> selected reason `Bận đột xuất` -> `Xác nhận hủy ca`.
   - PG after action: `status = 'CANCELLED'`, `charged_at = NULL`, `reason = 'Bận đột xuất'`, `remaining_sessions` remained `7`, `coach_notifications` count for `gain`: `3 -> 4`.
6. **Member `gain@coachtest.metagym.local` UI Sync**:
   - `Lịch Coach` (`Tất cả` & `Lịch sử` tabs) showed `7/10 Còn lại · 0 buổi Đã đặt · 7 lượt Chưa đặt`, `Hôm nay · 08:30 – 10:00 Đã hoàn thành`, and `02/12/2026 · 08:30 – 10:00 Đã hủy · Lý do: Bận đột xuất`.

### Screenshots (all visually inspected)
- [01-coachb-workweek-saved.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi05/01-coachb-workweek-saved.png)
- [02-coacha-sessions-v2.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi05/02-coacha-sessions-v2.png)
- [03-coacha-blocked-slot.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi05/03-coacha-blocked-slot.png)
- [04-coacha-sessions-after-actions.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi05/04-coacha-sessions-after-actions.png)
- [05-member-bookings-synced.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi05/05-member-bookings-synced.png)
- [06-member-booking-history.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi05/06-member-booking-history.png)

---

## 3. Automated Checks

- **Backend `npm run check`**: PASS (`exit 0`).
- **Backend PG17 `05a` (`test/coach-schedule.postgres.test.js` + `test/capi05a-schedule-blocks.postgres.test.js`)**: `2/2` PASS (`0` fail, `0` skip).
- **Backend PG17 `05b` (`test/capi05b-bookings-lifecycle.postgres.test.js`)**: `1/1` PASS (`0` fail, `0` skip).
- **Flutter `flutter analyze` on touched `05a`/`05b` files**: PASS (`No issues found!`; repo-wide `flutter analyze` has 12 pre-existing `info` lints in unrelated untouched files).
- **Flutter focused suite (`05a` + `05b` + `coach_sessions_page_test` + `coach_booking_coach_mode_test` + `coach_booking_page_test` + `coach_schedule_picker_page_test` + `capi04_home_members_navigation_test`)**: `27/27` PASS (`0` fail, `0` skip).
