# Coach online: test Member and profile fixes — 2026-12-01

## Test account on Render

- Member: `member.coach.test.0112@example.com`, display name `Member Test Coach 0112`.
- Linked Coach: `coach@gmail.com` (`Coach Test`). Passwords/session tokens are kept outside Git.
- Gym VIP 12 months: ACTIVE, 2026-12-01 through 2027-11-30.
- Coach ADVANCED: ACTIVE, 30/30 sessions, 2026-12-01 through 2027-02-28.
- Synthetic health declaration submitted through the Member API; the goal is explicitly marked `[TEST FIXTURE]`.
- Registration API returned 201; login returned 200. Membership, relationship, entitlement and Coach roster APIs returned 200. Emulator Coach Home and roster show 1/8 assigned seats and the new Member.

The deployed Web Admin "Create Member" form currently reports a UI-only placeholder rather than calling an API. Registration therefore used the existing `/auth/registrations` API. Package setup used a single scoped database transaction in the authenticated Supabase SQL Editor, with exact new Member/Coach identity guards, empty-Member and Coach-capacity checks, and an idempotent `TEST_COACH_FULL_PACKAGE_SETUP` audit record. Gym payment uses `MOCK_QR`; package snapshots are prefixed `[TEST FIXTURE]`. Audit metadata records `testOnly: true` and `realPayment: false`.

This is fixture setup, **not evidence that the purchase/payment gateway works**. No real money was collected, no global mock-payment flag was enabled, and the existing local-only seed script safeguards were retained. Existing accounts/packages were not edited.

## ONL-01: fabricated Coach credentials — fixed

- Remove seeded biography, specialties, qualifications, experience and availability from the online profile state.
- Null/empty server fields clear the corresponding local state.
- Remove the unconditional verified badge because the API has no verification contract.
- Render "Chưa cập nhật chứng chỉ" for an empty qualification; clearing the form now submits empty values instead of restoring old content.
- Emulator confirms the new Coach has 0 years, 0 specialties, no invented biography/certificate and no verified badge.

## ONL-02: avatar false success / lost upload — fixed

- Real emulator reproduction identified a foreground profile refresh occupying `ProfileController` when returning from the native picker. The old busy guard dropped the upload, and the UI ignored the false result.
- Avatar upload/removal now wait for an in-flight profile read. Other conflicting writes are still rejected.
- Check server results before changing the visible avatar or reporting success. Upload/delete errors retain the previous avatar and show an error.
- Optional device cache/permission writes happen after server success and cannot prevent remote upload. Avatar API calls are exercised in widget tests rather than skipped in the test environment.
- Personal Info also respects avatar save failures and avoids resending an unchanged avatar.
- Real Android picker upload on emulator-5554 succeeded against Render. An independent `GET /users/me` confirmed a new avatar media ID, and the rendered profile shows the selected image.

## Validation

- Flutter Profile regression cases: empty new Coach; refresh/upload concurrency; conflicting busy write; failed delete preserves image; delayed upload only reports success after response; server upload error.
- `flutter test`: **496/496 passed**, no failures/skips.
- `flutter analyze --no-fatal-infos`: exit 0, 0 errors/warnings, 12 existing infos elsewhere.
- `flutter build apk --debug` with production API URL and `ENABLE_LOCAL_DEMO=false`: exit 0; installed successfully on emulator-5554.
- `git diff --check`: clean.

Private screenshots, API responses and logs are under `C:/Users/thong/AppData/Local/MetaGym/online-coach-test-20261201/` and are excluded from Git. Useful captures: `103-fixed-professional.png`, `113-coach-full-member-home.png`, `115-full-member-roster-loaded.png`, `145-avatar-server-success.png`.

The new account removes the missing-package blocker from the earlier review. Booking/session completion, published training/nutrition and termination/refund acceptance still require their own online scenarios; fixture creation alone does not mark those passed. LiveKit, real AI and physical-device FCM remain deferred by the user.
