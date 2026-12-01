# CAPI-13 — local regression review completed

Date: 2026-11-30. Repository `F:/MetaGym`, branch `feature/mobile/coach-experience`. No push/deployment/remote database changes. **CAPI-13 is signed off for the agreed local scope**, including the explicit external-provider deferrals below. CAPI-14 remains user-owned.

## Final source checks

| Check | Actual result |
|---|---|
| PostgreSQL 17, fresh schema | 47 migrations applied; schema assertions passed; no migration files changed |
| Backend `npm run check` | exit 0 |
| Backend `TEST_DATABASE_URL=.../capi13_admin_policy_final npm test -- --test-timeout=30000` | **190 tests: 189 passed, 0 failed, 1 skipped**, no cancelled tests |
| Flutter analyze `--no-fatal-infos` | exit 0; 0 errors, 0 warnings, 12 existing info diagnostics |
| Full Flutter tests | **490/490 passed**; Flutter source unchanged by the final Admin policy fix |
| Full Admin web tests / build | **65/65 passed**, build exit 0 |
| Debug APK | Built and installed; `APP_ENV=emulator`, `API_BASE_URL=http://10.0.2.2:3058/api/v1`, `ENABLE_LOCAL_DEMO=false` |
| Diff whitespace | `git diff --check` clean |

The one skipped test is the external Supabase Storage test, which requires separate credentials. Actual disk-backed media is covered by the LOCAL storage integration tests and emulator uploads. No PostgreSQL integration tests were skipped for lack of `TEST_DATABASE_URL` in this run.

## Admin policy resolved by the user on 2026-11-30

The user chose **Admin operations only**. The formerly failing T18 list privacy and T9 detail privacy assertions now pass without weakening their restrictions.

- Admin Member serializers omit `profile` and date of birth, gender, height, fitness goal, experience level, activity level and dietary preferences. Operational queries no longer join/select Member private profile columns.
- PATCH rejects writes and null clears of these fields, including mixed payloads with valid contact changes. Rejection leaves both the account and profile unchanged. Contact/account and public Coach professional fields remain supported.
- Existing audit metadata is filtered recursively on read, including the additional gender/experience/activity keys. New operational audit snapshots contain no private Member profile.
- Admin detail and edit screens omit the private fields, including when handed a stale response containing them. Contact editing and avatar actions remain available. Browser interaction on actual source with a synthetic local fixture verified the edit form, successful contact save and operations-only detail panel. The browser screenshot command timed out; no screenshot claim is made. PostgreSQL API checks are separate from this browser fixture.
- A related privacy bypass was caught and closed: PATCH could attach a READY private image as a public avatar. The media must now be AVATAR/PUBLIC/READY; real PostgreSQL regression verifies private media is rejected and the avatar reference remains unchanged.
- OpenAPI and the Admin contract document record this policy. No Member self-service profile endpoint, stored private profile data or historical raw audit record was deleted.

The full backend run used a new DB with all 47 migrations and schema assertions. The new unit tests were red before the restriction and green afterward; the final strengthened response/audit checks also pass (12/12). No policy decision remains pending.

## Fixed issues discovered by the full suite

- Real settlement bug: first paid PT package on an existing relationship was rejected as a renewal. See `capi-13-first-package-fix.md`; original acceptance assertion preserved and verified on real PostgreSQL.
- Settlement replay test now asserts two consumed responses, same entitlement, exactly one initial application and one replay, and exactly one DB entitlement with the paid snapshot. No payment logic was loosened to equalize replay metadata.
- Package tests restore the catalog values they changed, including session count and duration; they no longer reset BASIC to invented defaults.
- Test teardown now removes fixture notifications before users; server/pool resources close on failure in affected suites. CAPI-07 drains its app pool before separate cleanup, removes guide revisions, and propagates cleanup failures instead of swallowing them. This eliminated leaked fixture users and the cascading single-Admin constraint failures.
- Legacy fixture respects eight seats, runs historical writes only in its explicit test server, and chooses its actual gym-local training weekday for booking. Default runtime V1 writes remain retired.
- Media test verifies and reads the versioned public URL actually returned by the server. Public owned avatars are tested separately from private progress/meal/message/outcome media; private ACL assertions remain enforced.
- Schedule preview fixture now uses contiguous 90-minute starts, preserving the current validation rule.

## Emulator and native UI audit

User explicitly authorized command-only emulator operation; all interaction used ADB. Rendered at **375dp** (750x1624 pixels, density 320), font scale **1.3**, Light/Dark, reduced blur. See `capi-12-profile-runtime.md` and screenshots 02–11.

- Real server profile/avatar persisted across login/restart; avatar removed in UI and API confirmed null/old URL 404.
- Offline/cached banner previously covered custom page headers. It now reserves layout space above the Navigator and transfers the consumed top inset. Regression failed before the fix; all 8 banner tests passed. Emulator screenshot 08 shows the banner above the back button and connection error; restarting the local API and tapping Retry restores the empty roster (09).
- Fixture Coach B session version was advanced locally. Its old token returned 401 and the app returned to login with no demo/pretend biometric controls (10). Credentials were not changed.
- Primary Coach action and professional save button now use the existing accessible orange variant. Shared action tests compute >=4.5:1 in both themes and measure >=48dp; final APK screenshot 11 records the professional form.
- Existing Member–Coach messaging round-trip and real native image picker/upload evidence are in `capi-09-messaging.md`. Five-tab navigation, responsive layouts and the affected loading/error/retry behavior are also covered by the full Flutter suite.

Impeccable context and native audit guidance were used while preserving the approved design. Its mechanical detector returned `[]` for the changed Dart targets; this is limited tooling coverage, not proof of complete native accessibility. Screen-reader behavior, frame profiling and physical Android/iOS testing are not certified by these checks.

## Deferred provider acceptance

At the user's explicit request, LiveKit two-device audio/video, real AI model output and physical FCM delivery remain deferred. Local PostgreSQL/HTTP contracts, SDK grants, unconfigured-provider errors, AI idempotency, notification persistence/dedupe/ownership and Flutter UI tests passed; see `capi-10-11-provider-contracts.md`. No real-provider claim is made.
