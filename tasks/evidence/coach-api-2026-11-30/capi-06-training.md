# CAPI-06 Handover — Training Plans V2 (`PUT /current` + Catalog Exercises + Member Sync)

- **Repository / Branch:** `F:/MetaGym` · `feature/mobile/coach-experience`
- **Previous Checkpoint B commits:** `24937d5` (`05a`), `f340345` (`05b`)
- **Live E2E Test Environment:** PostgreSQL 17.11 (`127.0.0.1:15459`, `metagym_capib_clean` & `metagym_capib_live`) + local Express API (`http://127.0.0.1:3057/api/v1`, `ENABLE_COACH_WORKFLOWS=false`) + Android Emulator (`emulator-5554`, `com.metagym.meta_gym_app`, `APP_ENV=emulator`, `API_BASE_URL=http://10.0.2.2:3057/api/v1`, `ENABLE_LOCAL_DEMO=false`).

---

## 1. Fixes & Behavior Verified

- **`mobile-app/lib/features/training/presentation/coach_training_page.dart` (`CoachMemberPlansPage`)**:
  - Removed premature `_plans = const [];` clearing in `_load()` so pull-to-refresh or reload errors preserve loaded `ACTIVE` and `ARCHIVED` plans.
  - Updated `build()` so `CoachingErrorBanner` + `Thử lại` render above preserved plans (`visiblePlans.isNotEmpty`) rather than replacing the list on partial refresh errors.
  - Gated write CTAs (`canWrite = widget.member.status == 'ACTIVE'`, `canCreate`, and bottom sticky dock) so `PAUSED` and `ENDED` members do not show create/update plan CTAs.
- **`backend/test/training.postgres.test.js`**:
  - Added cleanup deletion of `coach_notifications` (and `notifications`) before `DELETE FROM users` to avoid FK `coach_notifications_user_id_fkey` (`23503`) failure when running against fresh PostgreSQL 17 schemas.
- **V2 Contract Verification**:
  - `PUT /coach/members/:memberId/training-plans/current` stays active; `ENABLE_COACH_WORKFLOWS` remains `false`; retired V1 endpoints (`POST /coach/members/:memberId/training-plans`, `POST /coach/training-plans/:planId/publications`) stay blocked at `410 LEGACY_WORKFLOW_RETIRED`.

---

## 2. Live Emulator + API + PostgreSQL E2E Evidence (`metagym_capib_live`)

**Fixtures used:**
- Coach A: `coach@metagym.local` (`10000000-0000-4000-8000-000000000002`)
- Member (`gain`): `gain@coachtest.metagym.local` (`c0ac2026-c579-4213-8067-34e0bbb0a2d3`)
  - ACTIVE plan updated via UI: `c0ac2026-7803-43fb-8163-d46831d5c78e` (`version = 2`)
  - Pre-existing ARCHIVED plan preserved: `c0ac2026-e7e8-4f80-892e-63b28be1242e` (`version = 1`)
  - Pre-existing DRAFT v3 row (`c0ac2026-8c70-4cef-87b0-eaeec69ae923`): hidden from V2 Coach UI (`2 giáo trình đã tạo`).

**Observed end-to-end flow:**
1. **Coach A UI -> `PUT /coach/members/:memberId/training-plans/current`**: Opened `Giáo trình` -> `TEST Coach · Nguyễn Thanh Bình` -> `Cập nhật giáo trình hiện tại` -> updated plan title to `TEST · Đang áp dụn-CAPI06g · Nền tảng sức mạnh 4 tuần` -> tapped `Lưu giáo trình`.
2. **Coach Detail Reload & PG Check**: Coach UI reloaded `Chi tiết giáo trình` showing `Đã công bố · Phiên bản 2`, `3 ngày/tuần · 9 bài tập · 9 bữa ăn` (`1. TEST · Goblet Squat`, `2. TEST · Dumbbell Chest Press`, `3. TEST · Seated Cable Row`). PG `training_plans` confirmed `c0ac2026-7803-43fb-8163-d46831d5c78e` (`ACTIVE`, `version = 2`) updated while `c0ac2026-e7e8-4f80-892e-63b28be1242e` (`ARCHIVED`, `version = 1`) remained intact.
3. **Member `gain@coachtest.metagym.local` UI Sync**: Logged in as `gain@coachtest.metagym.local` -> opened `Giáo trình` -> confirmed updated title `TEST · Đang áp dụn-CAPI06g · Nền tảng sức mạnh 4 tuần` and exercises (`Goblet Squat`, `Dumbbell Chest Press`, `Seated Cable Row`) rendered cleanly.

### Screenshots (all visually inspected)
- [01-coacha-training-saved.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi06/01-coacha-training-saved.png)
- [02-member-training-synced.png](file:///f:/MetaGym/tasks/evidence/coach-api-2026-11-30/screenshots-capi06/02-member-training-synced.png)

---

## 3. Automated Checks

- **Backend PG17 (`test/training.postgres.test.js` + `test/capi06-training-v2.postgres.test.js`)**: `3/3` PASS (`0` fail, `0` skip).
- **Flutter `flutter analyze` (`coach_training_page.dart`, `coach_plan_detail_page.dart`, `capi06_training_v2_test.dart`)**: `No issues found!`.
- **Codex Repro (`C:/Users/thong/AppData/Local/MetaGym-checkpoint-B-review/paused_plan_detail_test.dart`)**: `1/1` PASS (`exit 0`).
- **Flutter focused suite (`capi06_training_v2_test`, `coach_training_page_test`, `coach_plan_publication_test`, `capi04_home_members_navigation_test`)**: PASS (`0` fail, `0` skip).

---

## 4. B06-R1 Follow-up Fix (Read-Only Detail for `PAUSED`/`ENDED` Members)

- **`mobile-app/lib/features/training/presentation/coach_plan_detail_page.dart`**: Added optional `readOnly` flag (`this.readOnly = false`), gated `canEditActive`, `canEditOrPublishDraft`, `_edit()`, and `_publish()` on `!widget.readOnly`.
- **`mobile-app/lib/features/training/presentation/coach_training_page.dart`**: `_openPlan` passes `readOnly: widget.member.status != 'ACTIVE'` to `CoachPlanDetailPage`, and `_createOrUpdate` early-returns when `widget.member.status != 'ACTIVE'`.
- **`mobile-app/test/features/training/capi06_training_v2_test.dart`**: Fixed detail mock field from `exerciseNameSnapshot` to `exerciseName` (matching `TrainingPlan.fromJson`) and added `B06-R1` widget regressions verifying fresh `PAUSED` detail (read-only), fresh `ACTIVE` detail (editable), and fresh `ARCHIVED` detail (read-only).
