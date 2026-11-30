# CAPI-07 Handover — Structured Meal Plans V2 & Save Retry (`B07-R1`)

- **Repository / Branch:** `F:/MetaGym` · `feature/mobile/coach-experience`
- **Previous Checkpoint B commits:** `24937d5` (`05a`), `f340345` (`05b`), `d753240` (`06`), `0962480` (`B06-R1`)
- **Live E2E Test Environment:** PostgreSQL 17.11 (`127.0.0.1:15459`, `metagym_capib_clean` & `metagym_capib_live`) + local Express API (`http://127.0.0.1:3057/api/v1`, `ENABLE_COACH_WORKFLOWS=false`) + Android Emulator (`emulator-5554`, `com.metagym.meta_gym_app`, `APP_ENV=emulator`, `API_BASE_URL=http://10.0.2.2:3057/api/v1`, `ENABLE_LOCAL_DEMO=false`).

---

## 1. Fixes & Behavior Verified (`B07-R1` Included)

- **`mobile-app/lib/features/training/presentation/meal_plans_page.dart` (`MealPlansPage`)**:
  - Added retry button (`CoachingSecondaryButton(label: 'Thử lại')`) directly under `CoachingErrorBanner` for recoverable API failures when `_api != null && !widget.previewMode && _retryAction != null`.
  - **B07-R1 fix (`_MealPlanRetryAction { load, save }`)**:
    - Separated load retry vs save retry via `_retryAction` and `_run(..., retryAction: ...)` + `_retry()` without nested `_run(...)` calls.
    - When `PUT /coach/meal-plans/:memberId` fails (`503` / `422` / network error), `_title`, `_notes`, and `_items` draft edits are preserved and tapping `'Thử lại'` retries `_save()` directly with the exact draft payload instead of calling `_load()` and overwriting the draft with stale server state.
    - When `PUT` succeeds and only the post-save `_load()` fails, `_retryAction` transitions to `_MealPlanRetryAction.load` so retrying reloads rather than sending a duplicate `PUT`.
    - When local form validation fails (`title.trim().isEmpty` -> `'Nhập tên thực đơn.'`), `_retryAction` is cleared to `null` so no retry button is shown and `_load()` is never silently invoked.
- **V2 Contract & Legacy Guard Verification**:
  - `GET /nutrition-foods`, `GET /coach/meal-plans/:memberId`, `PUT /coach/meal-plans/:memberId`, and `GET /meal-plans/me` preserve structured `items` (`day`, `meal`, `foodId`, `grams`, `foodName`, `kcalPer100g`) and per-day kcal totals.
  - Hidden/inactive/unknown `foodId` values and non-ACTIVE relationships (`PAUSED` / `ENDED`) are rejected (`422` / `403`); Member `PUT` returns `403`.
  - Legacy V1 nutrition-guides write routes remain disabled at `410 LEGACY_WORKFLOW_RETIRED` when `ENABLE_COACH_WORKFLOWS=false`.

---

## 2. Live Emulator + API + PostgreSQL E2E Evidence (`metagym_capib_live`)

**Fixtures used:**
- Coach A: `coach@metagym.local` (`10000000-0000-4000-8000-000000000002`)
- Member (`gain`): `gain@coachtest.metagym.local` (`c0ac2026-c579-4213-8067-34e0bbb0a2d3`)
  - Structured nutrition guide row updated via UI: `c0ac2026-188a-4099-8ffb-e1d04e48b459` (`TEST · Đang áp dụng · Thực đơn cân bằng 7 ngày`)
  - Added food catalog item: `TEST · Cá hồi` (`c0ac2026-02d4-47aa-8044-1950ed937b63`, `250g`, `208 kcal/100g`)

**Observed end-to-end flow:**
1. **Coach A UI -> `PUT /coach/meal-plans/:memberId`**: Opened `Thực đơn` for `TEST Coach · Nguyễn Thanh Bình` (initially `42` items across 7 days) -> deleted `TEST · Cơm gạo lứt` from `Bữa sáng` (`Thứ 2` remaining `Bữa sáng 248 kcal`: `TEST · Ức gà 150 g`) -> opened `Thêm món (T2)` -> added `TEST · Cá hồi` (`250g`, `Bữa trưa 999 kcal`) -> tapped `Lưu thực đơn` -> SnackBar `"Đã lưu thực đơn."`.
2. **PG17 Verification (`nutrition_guides`)**: `c0ac2026-188a-4099-8ffb-e1d04e48b459` persisted `item_count = 42` with last item `{"day": 1, "meal": "LUNCH", "grams": 250, "foodId": "c0ac2026-02d4-47aa-8044-1950ed937b63", "foodName": "TEST · Cá hồi", "kcalPer100g": 208}`.
3. **Member `gain@coachtest.metagym.local` UI Sync**: Logged in as `gain@coachtest.metagym.local` -> opened `Dinh dưỡng` -> read-only `Thực đơn & Dinh dưỡng` rendered `TEST · Đang áp dụng · Thực đơn cân bằng 7 ngày` from `Coach Demo` starting with `Ngày 1 · Sáng · TEST · Ức gà 150 g` (`Cơm gạo lứt` removed) and synced `Ngày 1 · Trưa · TEST · Cá hồi 250 g`.

### Screenshots (all visually inspected)
- [01-coacha-meal-saved.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi07/01-coacha-meal-saved.png)
- [02-member-meal-synced.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi07/02-member-meal-synced.png)

---

## 3. Automated Checks (Fresh After Final Edit)

- **Backend syntax check (`npm run check`):** PASS (`exit 0`).
- **Backend PG17 Checkpoint B suite (`test/coach-schedule.postgres.test.js`, `test/capi05a-schedule-blocks.postgres.test.js`, `test/capi05b-bookings-lifecycle.postgres.test.js`, `test/training.postgres.test.js`, `test/capi06-training-v2.postgres.test.js`, `test/structured-nutrition.routes.test.js`, `test/capi07-meal-plans.postgres.test.js`):** `8/8` PASS (`0` fail, `0` skip, `exit 0`).
- **Backend PG17 loyalty pricing isolation check (`test/loyalty-voucher-coach-pricing.postgres.test.js`):** `3/3` PASS (`0` fail, `0` skip, `exit 0`).
- **Flutter `flutter analyze` (all 9 Checkpoint B touched Dart source + test files):** `No issues found!`.
- **Codex Repro `C:/Users/thong/AppData/Local/MetaGym-checkpoint-B-review/paused_plan_detail_test.dart` (`B06-R1`):** `1/1` PASS (`0` fail, `0` skip, `exit 0`).
- **Codex Repro `C:/Users/thong/AppData/Local/MetaGym-checkpoint-B-review/meal_save_retry_test.dart` (`B07-R1`):** `1/1` PASS (`0` fail, `0` skip, `exit 0`; note: test file logged a harmless tap hit-test warning at step 6 because the `'Đã lưu thực đơn.'` SnackBar covered `'Lưu thực đơn'` immediately after retry PUT #2 succeeded).
- **Flutter focused Checkpoint B 12-file suite (`capi04_home_members_navigation_test`, `capi05a_schedule_blocks_test`, `capi05b_booking_lifecycle_test`, `capi06_training_v2_test`, `capi07_meal_plans_test`, `coach_sessions_page_test`, `coach_training_page_test`, `coach_plan_publication_test`, `meal_plans_page_test`, `coach_nutrition_page_test`, `member_coach_nutrition_page_test`, `coach_offers_pricing_sync_test`):** `39/39` PASS (`0` fail, `0` skip, `exit 0`).
