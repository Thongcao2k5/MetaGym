# Groq provider trial

- Worktree: `develop-integration/MetaGym`. Production remains unchanged.
- Select `AI_PROVIDER=groq`, `GROQ_MODEL=openai/gpt-oss-20b`, and set `GROQ_API_KEY` as a private environment variable. Never commit the key.
- Reuses the existing Member chat, Coach training and nutrition contracts, parsers, app context, prompt budget and bounded retry policy. No database migration or Flutter changes required.
- Uses strict JSON output and low reasoning effort. Nullable optional date properties are required only in the Groq wire schema; other providers retain their existing schemas.
- No automatic fallback to another provider.

## Local upstream smoke results

Actual HTTPS calls to Groq, synthetic context only (not emulator or production E2E):

| Case | Result |
| --- | --- |
| Member asks about supplied app schedule | Correct Seated Cable Row, 3 sets × 12 reps; 989 ms |
| Coach asks for a training tip | Vietnamese answer; 706 ms |
| Coach generates training for one week | Valid training object, supplied exercise ID, two sessions within 21–27 December; subsequent successful call approximately 1.5 s |
| Coach generates nutrition for one week | Valid 21 meal items across 7 days; 8,892 ms |

Limitations: Two initial training requests returned HTTP 400 `json_validate_failed`; subsequent one-session and two-session requests succeeded without code changes. This remains an upstream reliability finding, not a verified fix. Rapid consecutive calls reached HTTP 429; the account reported an 8,000 tokens/minute limit. The free service does not provide unlimited tests. The deliberately tiny nutrition catalog produced a low-energy menu: schema success does not establish nutritional adequacy; Coach must review it.

## Deployment

Review/merge the provider code before changing Render. Then configure the three environment variables above and deploy the merged version. Test both roles through the real app before calling this production-ready. Keeping the Gemini variables permits an explicit rollback with `AI_PROVIDER=gemini`; no secret is included in this document.

References: https://console.groq.com/docs/structured-outputs and https://console.groq.com/docs/api-reference.
