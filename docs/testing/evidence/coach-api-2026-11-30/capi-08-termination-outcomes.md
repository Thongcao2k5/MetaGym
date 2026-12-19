# CAPI-08 — Early termination V2, outcomes and consent

Repository: `F:/MetaGym`, branch `feature/mobile/coach-experience`.
08a was committed by Anti at `b6c53b7`. Codex took over 08b when Anti reported quota exhaustion; no pending source-writing task remained.

## Environment and verification

- API: `http://127.0.0.1:3058/api/v1`; emulator: `emulator-5554`, demo disabled.
- Live fixture DB: PostgreSQL 17, `127.0.0.1:15460/metagym_capi08_live`; LOCAL image storage in the task's temporary directory.
- Independent Codex tests: `127.0.0.1:15448/capi04_review`, originally migrated through all 47 migrations. No Render data was used.
- User confirmed emulator interaction requires commands; Codex used ADB after that instruction. Earlier native window capture failed because the emulator was outside the captured monitor.
- Screenshots show the installed 08a APK. New 08b error/toggle behavior is separately covered by the source widget tests; final source APK smoke is tracked under CAPI-13.

## 08a — Early termination

Changes preserve member details on transient errors, clear inaccessible details on 403/404, and prevent submitting another request while the termination status cannot be loaded. PAUSED relationships permit requests only for `MEMBERSHIP_EXPIRED`, matching the backend. The member screen preserves existing requests and exposes loading failures instead of treating them as an empty list.

Anti's emulator flow used Coach A and `expiry@coachtest.metagym.local`: Coach submits, Member accepts, relationship is resolved. Codex checked the live DB: request `f363d7fa-8cab-43b4-97da-aa51805782a4`, relationship `c0ac2026-60a5-4d21-873e-28360c9dde1f`, status `ACCEPTED`, requester role `COACH`.

Independent tests:

| Command | Result |
| --- | --- |
| `node --test --test-concurrency=1 test/capi08a-early-termination.postgres.test.js` | 1 passed, 0 failed/skipped |
| `flutter test --no-pub test/features/coaching/capi08a_early_termination_test.dart` | 2 passed |
| Mutation outside Git: invert the termination-load guard | Test fails, confirming the guard is exercised |

The PG test covers duplicate concurrent requests, actor ownership, withdraw, reject/dispute, the 72-hour deadline, Admin resolution, entitlement/booking/hold effects, PAUSED restrictions and retired V1 routes returning 410. It does not enable legacy writes or introduce automatic refunds.

## 08b — Outcomes, names and photos

Inherited source changes in `member_outcome_consent_page.dart` distinguish a load failure from a consent-update failure. A failed approved-name toggle retains the last server-confirmed state. Loading an existing list can be retried without falsely reporting an empty list.

Codex uploaded two synthetic PNGs through the real local API and created outcome `ce7a25f4-c969-4d13-9dde-82ac62fc488b` for Member `c0ac2026-c579-4213-8067-34e0bbb0a2d3`. Before consent, public listing excludes it; unauthenticated photo access returns 401; outsider/Coach B photo and signed-URL requests return 404. No private journal data is used.

On the emulator, the Member opened **Coach → Duyệt thành quả của bạn**, then:

1. Approved anonymously: public API reports `Học viên ẩn danh`, authorized outsider photo read returns 200.
2. Enabled real-name display: UI and public API report `TEST Coach · Nguyễn Thanh Bình`.
3. Selected **Thu hồi công khai và gỡ ảnh**: UI reports withdrawal and removes the images; DB is `WITHDRAWN`, `allow_real_name=false`, both media references null. Public listing excludes the outcome, proxy and previously minted signed URL return 404.

Screenshots in `screenshots-capi08/`: `01`/`02` are Anti's termination evidence; `03` pending, `04` anonymous approval, `05` name opt-in and `06` withdrawal were captured by Codex and visually checked.

Independent tests:

| Command | Result |
| --- | --- |
| `node --test --test-concurrency=1 test/capi08b-outcomes-media.postgres.test.js test/coach-outcomes.postgres.test.js` | 2 passed, 0 failed/skipped |
| `flutter test --no-pub test/features/coaching/capi08b_outcomes_consent_test.dart` | 2 passed |

The PG suite uses actual temporary LOCAL disk storage and checks upload, ownership, anonymity, real-name opt-in, withdrawal, file removal and deletion permissions.

Photo access semantics: the proxy checks current authorization on each request but permits private client caching for 60 seconds. Owner-minted signed URLs have a 300-second TTL while the media remains READY. Withdrawing without deleting photos does not revoke that capability immediately. The app's withdrawal sends `removePhotos=true`, marking media DELETED and invalidating subsequent proxy and signed-URL requests. Previously downloaded bytes cannot be recalled.

## Remaining work

CAPI-09–13 continues locally. LiveKit, AI and FCM provider E2E is deferred by user request; CAPI-14 remains user-owned. Final build/smoke, full PostgreSQL suite, baseline test isolation and offline-header overlap are tracked under CAPI-13. No push or deployment was performed.
