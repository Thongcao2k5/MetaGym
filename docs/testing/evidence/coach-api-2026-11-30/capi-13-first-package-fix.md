# CAPI-13 — first paid PT package on an existing Coach relationship

## Reproduction and contract

`coach-workflows.postgres.test.js` exposed a real settlement failure: a Member with an accepted Coach relationship and no PT entitlement could create a hold, but verified payment confirmation returned `FAILED / QUEUED_UNAVAILABLE`. The settlement treated the mere existence of a relationship as a renewal.

The existing contract in `docs/testing/coach-fullflow-data.md` requires the first verified paid package to become ACTIVE on that relationship, without duplicating it. The original test assertion is retained. It failed before the production fix.

## Fix

`backend/src/modules/coaching/coach-entitlements.js` distinguishes an ACTIVE entitlement from an existing relationship. A first package receives ACTIVE status and its start/end dates; an actual renewal retains QUEUED status, null dates and the existing early/late capacity checks. Existing queued packages still reject a second queued purchase. Payment amount, participant eligibility, capacity, snapshot price and idempotent confirmation guards remain in force.

The fixture now respects the fixed eight-seat schema rather than inserting `member_limit = 2`; six additional fixture relationships fill the remaining seats. The test verifies the first package on the original relationship at full seat capacity, one relationship/entitlement after replay, and amount mismatch rejection. Booking is tested on the fixture's actual training day (next Monday in gym timezone), preserving the rule that rest days have no bookable slots.

The legacy ownership portion runs only through explicit `enableLegacyWrites: true` in its test server. Default server assertions still require 410; no retired route was reopened in runtime.

## Verification

Real PostgreSQL 17: `coach-workflows.postgres.test.js`, `coach-payment-holds.postgres.test.js`, `loyalty-voucher-coach-pricing.postgres.test.js`: **5/5 passed**, zero skipped. Final full regression is recorded separately.
