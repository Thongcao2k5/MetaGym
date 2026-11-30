# CAPI-09 — Coach/Member messages and actual image upload

Completed by Codex after Anti exhausted quota. Local API/DB/storage from CAPI-08 were reused; no external accounts or providers were contacted.

## Actual round trip

Conversation: `c0ac2026-53ec-423a-8fae-e0787fd87fb7`, Coach A and fixture Member `gain@coachtest.metagym.local`.

- Member sent `CAPI09-MEMBER-HELLO` in the emulator. Coach opened the same conversation and read it.
- Coach replied `CAPI09-COACH-ACK` in the emulator. Member logged in again, opened the conversation and read the reply. Each text exists exactly once; Member unread count becomes zero.
- A real LOCAL PNG upload and IMAGE message via API was replayed with the same client message ID: 201 then 200, same message ID, one row. Member can fetch its signed image; outsider and Coach B cannot obtain access (404).
- Coach then selected a synthetic photo through the Android Photo Picker. This initially failed before any HTTP upload: Android resizing produced JPEG bytes under filename `scaled_301.png`. The shared picker trusted the filename/MIME, so validation rejected the actual JPEG.
- After the fix and a newly built/installed debug APK, the same Android picker flow uploaded JPEG media `1a6d53bc-3e7e-4478-bf1e-05ba53b6ec8d`, message `621cbdf4-fb43-4379-a470-ffb19f68c7ba`. Member saw the image on reopening the chat.

The fix detects supported PNG/JPEG signatures once in the shared picker/validator, normalizes MIME and filename after native resizing, and retains size/format checks. It applies to chat, outcomes and progress-photo callers instead of adding a chat-only workaround. New tests failed on the old picker and pass after the change. Unsupported bytes remain rejected.

Screenshots `screenshots-capi09/01`–`06` show Member send, received image, Coach read/reply, corrected picker upload and Member receipt. User instructed command-based emulator interaction; ADB was used.

## Checks

| Check | Result |
| --- | --- |
| Fresh 47-migration PG DB `127.0.0.1:15448/capi09_review` | Pass |
| `messaging.postgres.test.js`, `direct-messaging.postgres.test.js`, `messaging-lifecycle.test.js` | 3 passed, 0 skipped |
| Messaging API/image/UI + Coach group 5 Flutter tests | 28 passed |
| Device picker + progress photo API/UI + messaging image tests after fix | 8 passed |
| Analyze picker and new regression | No issues |
| Debug APK, explicit local API and `ENABLE_LOCAL_DEMO=false` | Built and installed; real picker upload passed |

Both messaging PG tests had a teardown defect: message notifications were left behind and deleting fixture users failed with FK 23503. Cleanup now deletes notifications for only their fixture users, and test resource hooks close servers/pools even if cleanup fails. No runtime access rule was weakened.

Existing direct-chat contract permits messaging without a current coaching relationship, including PAUSED/ENDED history. Tests intentionally preserve that behavior. Disabled recipients remain blocked; participant ownership, pagination, retry IDs, media access and readable history are covered by the existing suites. This is not permission to open private Member journals.
