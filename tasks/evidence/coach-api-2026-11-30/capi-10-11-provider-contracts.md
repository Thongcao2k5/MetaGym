# CAPI-10 / CAPI-11 — local contracts; external providers deferred

2026-11-30. Repository F:/MetaGym. User explicitly deferred configuring LiveKit, AI and FCM. These results do **not** establish real audio/video, AI generation or device push delivery. Those acceptance checks remain deferred to CAPI-14/provider setup.

## CAPI-10

`backend/test/capi10-live-calls.postgres.test.js`: PostgreSQL 17, actual HTTP routes, LiveKit SDK with a local test signing key and invalid non-network room URL. Passed 1/1, zero skipped.

Checks: unavailable provider 503; outsider 404; duplicate ringing call 409; incoming recipient; caller cannot answer; no token before answer; both participants receive verified JWTs restricted to the correct room and identity; voice grants microphone only, video grants microphone/camera; end closes room and prevents further tokens; rejected/missed calls; expired ringing calls; ended relationship; disabled user's existing session rejected. No external provider was contacted.

## CAPI-11

`backend/test/capi11-coach-ai-notifications.postgres.test.js`: actual PostgreSQL/HTTP routes with injected local AI/FCM adapters. Passed 1/1, zero skipped.

Checks: Coach AI conversation create/rename/history/delete, other Coach denied, absent provider 503, retry with same request ID generates exactly one answer, changed payload conflicts. Notification preferences persist; dispatch dedupes storage/push; route payload persists; unread/read/read-all and ownership; device token reassignment clears the previous device label; unregister deactivates token. Adapter delivery is not proof of physical push reception.

Related backend provider/notification tests: 19/19 passed. Related Flutter calls/AI/notification tests: 36/36 passed. Runtime business logic unchanged in this slice.

## Outstanding external acceptance

- LiveKit: two-device audio/video, microphone/camera permissions, network interruptions.
- AI: actual configured model response, provider quota/timeout behavior.
- FCM: foreground/background/tap-to-open delivery on target devices.

No deployment, remote database operation or provider configuration performed.
