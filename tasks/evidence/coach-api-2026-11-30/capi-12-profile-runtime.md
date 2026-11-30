# CAPI-12 — Coach profile, catalog and live login

Local API `127.0.0.1:3058/api/v1`, emulator `emulator-5554`, synthetic fixture Coach B (`schedule@coachtest.metagym.local`). No production account or remote database changed.

## Fixes and regression evidence

- Live login now hides the demo account disclosure and simulated Face ID/fingerprint shortcuts. Visibility follows the actual `ApiClient.isLocalDemoMode`, falling back to `ENABLE_LOCAL_DEMO` when no client is provided. Demo-enabled tests retain the shortcuts. Default-false widget test failed before the fix; all 12 auth UI tests passed afterward.
- Server avatar paths such as `/api/v1/users/:id/avatar` previously became `/api/v1/api/v1/users/:id/avatar` in Dio. `ProfileApi` now resolves the server-root path against the configured API origin before fetching bytes. The regression test failed on the duplicated path before the fix and passed afterward. Absolute foreign paths remain rejected by the existing resolver.
- Coach profile save and the shared Coach primary action use the existing accessible orange token for white small text. Both theme variants are covered by a computed 4.5:1 contrast and 48dp target test. No layout redesign.

## Live checks

- Patched fixture biography, specialty and experience through `/users/me`; uploaded a synthetic PNG through `/users/me/avatar` (200). A new login and profile GET retained the same media ID and fields; public avatar GET returned WebP, 200.
- Installed the debug APK with `ENABLE_LOCAL_DEMO=false` and local API URL. At 375dp, after clearing/restarting the app, the avatar and professional form displayed the server data. Screenshots 01 (before fix), 02 and 03 record this.
- Deleted the avatar through the app's avatar sheet. API profile then contained no avatar and the old user avatar URL returned 404. Restored the fixture's original professional fields afterward.
- Light/Dark settings, text scale 1.3 and reduced blur were exercised through the app on the emulator. Screenshots 04–07 record the rendered settings/home. Blur preference applies immediately and survives process restart; it is a local preference, not a server API.
- Catalog filtering/RBAC and profile ownership/password session revocation are covered by the real PostgreSQL suites `catalog.postgres.test.js`, `users.postgres.test.js` and media tests in the final regression report.

Screenshots are synthetic fixture data under `screenshots-capi12/`. Final suite results and remaining provider acceptance are tracked in CAPI-13; these screenshots alone are not performance or physical-device certification.
