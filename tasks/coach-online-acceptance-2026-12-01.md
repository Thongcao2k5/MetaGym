# Coach online acceptance review — 2026-12-01

## Environment and scope

- Android emulator `emulator-5554`, application built from local `6cf45d2`, production API URL, `ENABLE_LOCAL_DEMO=false`.
- API: `https://metagym-api.onrender.com/api/v1`; deployed Admin: `https://metagym-admin.pages.dev`.
- Exercise real deployed API calls, Android UI via ADB, and authenticated Admin UI. Not every negative API scenario was repeated through UI.
- This session changes test data and documents findings; it does not change application source, push, merge or deploy.
- Previous profile fixes and 496 Flutter tests are documented separately in `coach-online-fixes-2026-12-01.md`; they are not counted as online acceptance cases here.

## Training and nutrition

| Scenario | Evidence / result |
|---|---|
| Coach edits training plan in emulator; Member reads it | Saved title `TEST_0112_UI_Coach_Training`, 6 scheduled days, exercise sets/reps/rest and meals match independent Member API and emulator. |
| Sunday rest day | Member sees recovery day; available slots empty; attempted booking rejected `409 REST_DAY_BOOKING_NOT_ALLOWED`. |
| Coach edits structured nutrition plan in emulator | 28 food entries across 7 days; title `TEST_0112_UI_Coach_Nutrition` persisted and returned to Member. Display defect below remains. |
| API-valid sparse training plan edited in Coach UI | Reproduced validation mismatch below; subsequently completed the fixture so normal save/read scenarios could proceed. |

## Bookings and session accounting

| Scenario | Result |
|---|---|
| Member books in emulator | Both Member and Coach APIs show BOOKED. |
| Duplicate slot | `409 BOOKING_CONFLICT`. |
| Member attempts Coach completion | `403 FORBIDDEN`. |
| Coach marks future session COMPLETE or NO_SHOW | `409 BOOKING_TIME`. |
| Member reschedules early in emulator | Old booking CANCELLED, new booking BOOKED, 30 remaining sessions unchanged. |
| Member cancels early in emulator, then API replay | CANCELLED, no charge, 30 remaining unchanged on replay. |
| Coach cancels | Missing reason rejected 422; valid reason succeeds, no Member credit charged. |
| Change Coach weekly schedule with commitments | `409 SCHEDULE_HAS_COMMITMENTS`; existing schedule retained. |
| Past booking NO_SHOW, replay | Isolated Member 30 → 29; replay remains 29. |
| Past booking COMPLETE, replay | Same isolated Member 29 → 28; replay remains 28. |
| Member cancellation within 12 hours, replay | Separate isolated Member 30 → 29; replay remains 29. |

Past completion/no-show use two explicitly scoped historical booking fixtures within the test entitlement dates and Coach work slots. No server or emulator clock was changed. Late reschedule charging was not separately verified.

## Admin transfer and termination

| Scenario | Result |
|---|---|
| Admin transfers isolated Member between Coaches | 28 remaining sessions and original expiry preserved; old relationship ended, old Coach access 404, new Coach access 200; old future bookings cancelled and active training archived. |
| Member initiates termination | PENDING_COUNTERPARTY; response deadline exactly 72 hours after creation. |
| Requester self-accept / unrelated Coach / duplicate request | Rejected 403 / 404 / 409 respectively. |
| Requester withdraws | Request CANCELLED, package remains active. |
| Counterparty rejects | Reason required (422); valid rejection becomes DISPUTED. |
| Admin rejects disputed termination | ADMIN_REJECTED; relationship and remaining sessions preserved. |
| Counterparty accepts separate request | ACCEPTED; relationship and affected PT entitlements closed. |
| Admin approves separate disputed request | ADMIN_APPROVED; PT entitlements closed, future bookings cancelled, active training unavailable. |
| Expired 72-hour response window | Only one test request's timestamps moved to 73 hours old; counterparty action returns `409 TERMINATION_DEADLINE_EXPIRED`, persisted status DISPUTED / TIMEOUT_72H; withdraw rejected. Admin then resolves it. |

The Admin-approval scenario uses a new isolated fixture entitlement after mutual termination, preserving the earlier closed history. This is fixture preparation, not purchase verification. The 72-hour case verifies deadline handling with controlled timestamps, not 72 hours of elapsed wall time.

## Coach lock, resume and simulated refund

- Admin locks the isolated Coach: old Coach JWT rejected 401; Member relationship PAUSED / COACH_LOCKED; PT frozen with 29 sessions; Gym membership unchanged.
- Emulator shows the locked/frozen state and WAIT / REFUND choices. WAIT was tapped; its persistence was not independently asserted. Booking blocked `409 COACH_PACKAGE_REQUIRED`; chat creation to disabled Coach rejected 404.
- Admin unlocks: relationship ACTIVE, PT unfrozen, 29 sessions and same expiry retained; Coach can log in again. This was a same-day freeze, so multi-day expiry compensation remains untested.
- A second lock exercises Member REFUND choice and Admin D3 confirmation. Admin ledger shows **5,993,000 VND**: `floor((6,200,000 × 29 / 30) / 1000) × 1000`.
- Incident resolves as RESOLVED_REFUNDED. Independent Member APIs show PT ENDED, no relationship, Gym ACTIVE.
- Unified `/notifications` contains SIMULATED_REFUND_COMPLETED with `isSimulated: true` and `totalRefundAmount: 5993000`, matching Admin ledger.
- Unlock after refund restores no closed PT relationship; isolated Coach roster is empty and login succeeds.
- No real bank transfer, wallet transfer, collection or payment gateway transaction was performed.

## Outcome consent

- Created a clearly labelled synthetic outcome without photos.
- Hidden from another Member's Coach gallery before consent.
- Another Member cannot approve (404); Coach cannot self-approve (403).
- Member approval with real-name permission disabled produces anonymous gallery entry; enabling permission exposes the intended display name.
- Withdrawal removes the outcome from the gallery. Final consent state WITHDRAWN.
- Photo upload, photo access control and real transformation evidence are outside this scenario.

## Findings still open

### ONL-03 — P2: Member nutrition hero displays serialized full meal content

`mobile-app/lib/features/training/presentation/member_coach_nutrition_page.dart:361` reads `plan['content']` as the hero note. For a structured 28-item plan, this includes `[NGUYÊN TẮC ĂN UỐNG]`, `[CHI TIẾT THỰC ĐƠN]` and all 7 days before the calendar. Screenshot `183-member-nutrition-loaded.png` reproduces the oversized card. API also supplies clean `notes` and structured `items`.

Use structured notes for the hero, retaining an explicit legacy fallback only when necessary. Verify structured calendar remains usable and legacy plans still render. The structured detail UI exists below; this finding does not claim the plan failed to synchronize.

### ONL-04 — P2: Coach editor rejects valid existing training plans

`mobile-app/lib/features/training/presentation/coach_plan_form_page.dart:121`, `:125`, `:151` require every day to have a date, exercise and meal. Backend `backend/src/modules/training/training.routes.js:33` accepts nullable/omitted dates, empty exercise arrays and optional meals. An API-created valid plan with a rest day / no meals cannot be saved through the editor even when changing only its title.

Align the editor and API product contract. Cover sparse existing plans, rest days and plans whose nutrition is supplied separately. Complete forms save successfully; this is an existing-data compatibility issue, not a claim that every Coach edit fails.

### ONL-05 — P2: Member Home reports hardcoded achievement data online

`mobile-app/lib/features/member/presentation/member_dashboard_view.dart:1869`, `:1947`, `:1985` render 85%, 3/7 and a 5-day streak; the nearby protein label and 0.85 progress are also static. Newly created test Members without corresponding journal history see these values in the online build. Replace with authoritative calculations or an honest empty state; do not present seeded achievements as actual progress.

### Existing Admin limitation

The deployed Create Member form still reports that API integration is pending. Test Members were therefore created through the real registration API. Admin Create Coach was exercised successfully through UI. These are separate capabilities.

Minor copy: reschedule page retains the multiple-date instruction although rescheduling selects one slot. Not a blocker for the tested early-reschedule flow.

## Final test-data state

| Account | Final state |
|---|---|
| `coach@gmail.com` + `member.coach.test.0112@example.com` | Main test relationship ACTIVE, ADVANCED 30/30, Gym ACTIVE. Training/nutrition test plans retained for continued UI testing. |
| `coach.lifecycle.0112@example.com` | ACTIVE/unlocked, zero assigned Members, login succeeds. |
| `member.coach.lifecycle.0112@example.com` | Gym ACTIVE; PT history ENDED; no active relationship. |
| `member.coach.refund.0112@example.com` | Gym ACTIVE; PT ENDED by simulated refund; no active relationship. |

Fixture setup used exact test identities, scoped transactions, synthetic snapshots, MOCK_QR and explicit audit markers. Existing real-user accounts were not used for these destructive lifecycle scenarios. Test history is retained for audit. Secrets and session tokens are outside Git.

## Limits and evidence

- LiveKit two-device calls, real AI and physical-device FCM remain deferred by user instruction.
- Real payment gateway purchase/refund, multi-day freeze compensation, photo-based outcome privacy and late-reschedule debit are not certified by this run.
- Do not describe these results as complete production acceptance. Core tested flows work, with the open UI/contract findings above.
- Private screenshots, UI XML and saved API results: `C:/Users/thong/AppData/Local/MetaGym/online-coach-test-20261201/`. This directory contains private session material and must not be committed wholesale.
- Useful captures: 156–160 (sparse-plan validation), 164–180 (plan sync), 181 (rest day), 183 (nutrition defect), 188–199 (booking), 207–213 (freeze/refund), 215 (post-refund Coach discovery).
- No app source changes in this session; Flutter suites were not rerun for a documentation-only report.
