import assert from 'node:assert/strict';
import test from 'node:test';
import pg from 'pg';

import { createAiResponderFromEnv } from '../src/config/providers.js';
import { loadAiUserContext } from '../src/modules/communication/ai-context.js';
import { addDaysToIsoDate, resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';
import {
  PHASE1_SYNTHETIC_IDS,
  buildPhase1Manifest,
  cleanupPhase1Fixtures,
  createMockGeminiFetch,
  seedPhase1Fixtures,
} from './helpers/phase1-fixtures.js';

const databaseUrl = process.env.TEST_DATABASE_URL;

test(
  'Phase 1 fixtures seed isolated synthetic coaches, rich/empty/paused members, weekly+legacy plans, and clean teardown',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    t.after(async () => {
      try {
        await cleanupPhase1Fixtures(database);
      } finally {
        await database.end();
      }
    });

    const manifest = await seedPhase1Fixtures(database);
    const expectedManifest = buildPhase1Manifest();
    assert.deepEqual(manifest.ids, expectedManifest.ids);
    assert.deepEqual(manifest.counts, expectedManifest.counts);

    const curWeek = resolveCurrentWeekStart();
    const nextWeek = addDaysToIsoDate(curWeek, 7);
    assert.equal(manifest.weeks.currentWeekStart, curWeek);
    assert.equal(manifest.weeks.nextWeekStart, nextWeek);

    // 1. Verify zero real personal data & deterministic synthetic emails
    const usersRes = await database.query(
      `SELECT id, email::text AS email, role, full_name
       FROM users
       WHERE id = ANY($1::uuid[])
       ORDER BY email`,
      [Object.values(PHASE1_SYNTHETIC_IDS.users)],
    );
    assert.equal(usersRes.rowCount, 5);
    for (const row of usersRes.rows) {
      assert.match(row.email, /@metagym\.test$/);
    }
    assert.equal(manifest.counts.byType.coaches, 2);
    assert.equal(manifest.counts.byType.members, 3);

    // 2. Verify Coach-Member relationships (2 ACTIVE distinct pairs + 1 PAUSED)
    const relRes = await database.query(
      `SELECT id, member_id, coach_id, status, pause_reason
       FROM coach_relationships
       WHERE id = ANY($1::uuid[])`,
      [Object.values(PHASE1_SYNTHETIC_IDS.relationships)],
    );
    assert.equal(relRes.rowCount, 3);
    const relById = new Map(relRes.rows.map((r) => [r.id, r]));
    assert.equal(relById.get(manifest.relationships.richAlpha.id).status, 'ACTIVE');
    assert.equal(relById.get(manifest.relationships.richAlpha.id).coach_id, manifest.coaches.alpha.id);
    assert.equal(relById.get(manifest.relationships.emptyBeta.id).status, 'ACTIVE');
    assert.equal(relById.get(manifest.relationships.emptyBeta.id).coach_id, manifest.coaches.beta.id);
    assert.equal(relById.get(manifest.relationships.pausedAlpha.id).status, 'PAUSED');
    assert.equal(relById.get(manifest.relationships.pausedAlpha.id).pause_reason, 'MEMBERSHIP_EXPIRED');

    // Verify uq_relationship_current_member enforces uniqueness for ACTIVE/PAUSED per member
    await assert.rejects(
      database.query(
        `INSERT INTO coach_relationships (id, member_id, coach_id, status)
         VALUES (gen_random_uuid(), $1, $2, 'ACTIVE')`,
        [manifest.members.paused.id, manifest.coaches.beta.id],
      ),
      (err) => err.code === '23505',
    );

    // 3. Verify Member Rich profile (medical conditions, injuries, allergies) + AI context integration
    const richUserRes = await database.query(
      `SELECT u.id, u.role, mp.*
       FROM users u
       JOIN member_profiles mp ON mp.user_id = u.id
       WHERE u.id = $1`,
      [manifest.members.rich.id],
    );
    assert.equal(richUserRes.rowCount, 1);
    const richCtx = await loadAiUserContext(database, richUserRes.rows[0]);
    assert.match(richCtx.profile.healthNotes, /Tiểu đường/);
    assert.match(richCtx.profile.injuryNotes, /khớp gối/);
    assert.match(richCtx.profile.dietaryPreferences, /Dị ứng hải sản/);
    assert.equal(richCtx.activePlan.title, 'Giáo án tuần hiện tại (Alpha)');
    assert.equal(richCtx.nutrition.activePlan.title, 'Thực đơn tuần hiện tại (Alpha)');
    assert.ok(richCtx.selfTraining.length >= 2);
    assert.equal(richCtx.nutrition.days.length, 1);
    assert.ok(richCtx.nutrition.entries.length >= 2);

    // 4. Verify Member Rich plans & guides across legacy (NULL), currentWeek, nextWeek
    const plansRes = await database.query(
      `SELECT id, week_start::text AS week_start, version, status
       FROM training_plans
       WHERE member_id = $1
       ORDER BY version`,
      [manifest.members.rich.id],
    );
    assert.deepEqual(
      plansRes.rows.map((r) => ({ id: r.id, week_start: r.week_start, version: r.version, status: r.status })),
      [
        { id: manifest.trainingPlans.richLegacy.id, week_start: null, version: 1, status: 'ACTIVE' },
        { id: manifest.trainingPlans.richCurrentWeek.id, week_start: curWeek, version: 2, status: 'ACTIVE' },
        { id: manifest.trainingPlans.richNextWeek.id, week_start: nextWeek, version: 3, status: 'ACTIVE' },
      ],
    );

    const guidesRes = await database.query(
      `SELECT id, week_start::text AS week_start, version, status
       FROM nutrition_guides
       WHERE member_id = $1
       ORDER BY version`,
      [manifest.members.rich.id],
    );
    assert.deepEqual(
      guidesRes.rows.map((r) => ({ id: r.id, week_start: r.week_start, version: r.version, status: r.status })),
      [
        { id: manifest.nutritionGuides.richLegacy.id, week_start: null, version: 1, status: 'ACTIVE' },
        { id: manifest.nutritionGuides.richCurrentWeek.id, week_start: curWeek, version: 2, status: 'ACTIVE' },
        { id: manifest.nutritionGuides.richNextWeek.id, week_start: nextWeek, version: 3, status: 'ACTIVE' },
      ],
    );

    // Verify manifest week/type counts match DB
    assert.equal(manifest.counts.byWeek.legacy.trainingPlans, 1);
    assert.equal(manifest.counts.byWeek.legacy.nutritionGuides, 1);
    assert.equal(manifest.counts.byWeek.currentWeek.trainingPlans, 1);
    assert.equal(manifest.counts.byWeek.currentWeek.nutritionGuides, 1);
    assert.equal(manifest.counts.byWeek.nextWeek.trainingPlans, 1);
    assert.equal(manifest.counts.byWeek.nextWeek.nutritionGuides, 1);
    assert.equal(manifest.counts.byWeek.nextWeek.weeklyDrafts, 1);

    // 5. Verify Member Empty has 0 schedules/plans/logs
    const emptyUserRes = await database.query(
      `SELECT u.id, u.role, mp.*
       FROM users u
       JOIN member_profiles mp ON mp.user_id = u.id
       WHERE u.id = $1`,
      [manifest.members.empty.id],
    );
    const emptyCtx = await loadAiUserContext(database, emptyUserRes.rows[0]);
    assert.equal(emptyCtx.activePlan, null);
    assert.equal(emptyCtx.nutrition.activePlan, null);
    assert.deepEqual(emptyCtx.selfTraining, []);
    assert.deepEqual(emptyCtx.nutrition.days, []);
    assert.deepEqual(emptyCtx.nutrition.entries, []);

    // 6. Verify cleanup + idempotent re-seed
    const manifestAgain = await seedPhase1Fixtures(database);
    assert.deepEqual(manifestAgain.counts, manifest.counts);
    await cleanupPhase1Fixtures(database, manifestAgain);
    const remaining = await database.query(
      'SELECT count(*)::int AS count FROM users WHERE id = ANY($1::uuid[])',
      [Object.values(PHASE1_SYNTHETIC_IDS.users)],
    );
    assert.equal(remaining.rows[0].count, 0);
  },
);

test('createMockGeminiFetch supports latency, 429 Retry-After, 503, network error, timeout, truncation, invalid JSON, and [MOCK_AI] logs', async () => {
  // Sequence: 429 with Retry-After -> 503 -> success
  const logMessages = [];
  const mockFetch = createMockGeminiFetch({
    latencyMs: 5,
    onLog: (entry) => logMessages.push(entry.formatted),
    scenarios: [
      { mode: 'rate_limit', retryAfter: '0' },
      { mode: 'service_unavailable' },
      { mode: 'success', scopedAnswer: { scope: 'GYM', answer: 'Phản hồi mock an toàn.' } },
    ],
  });

  const responder = createAiResponderFromEnv(
    { AI_PROVIDER: 'gemini', GEMINI_API_KEY: 'synthetic-test-key-never-real', GEMINI_MODEL: 'gemini-3.5-flash' },
    mockFetch,
  );
  const result = await responder({ content: 'Tôi nên tập gì?' });
  assert.equal(result.content, 'Phản hồi mock an toàn.');
  assert.equal(mockFetch.callCount, 3);
  assert.equal(logMessages.length, 3);
  for (const msg of logMessages) {
    assert.match(msg, /^\[MOCK_AI\]/);
    assert.doesNotMatch(msg, /synthetic-test-key-never-real/);
  }
  for (const req of mockFetch.requests) {
    assert.equal(req.headers['x-goog-api-key'], '[REDACTED]');
  }

  // Network error (TypeError: fetch failed)
  const netMock = createMockGeminiFetch({ scenario: { mode: 'network_error' } });
  await assert.rejects(
    netMock('https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash:generateContent', {
      method: 'POST',
      headers: { 'x-goog-api-key': 'secret' },
      body: '{}',
    }),
    (err) => err instanceof TypeError && err.message === 'fetch failed',
  );
  assert.match(netMock.logs[0].formatted, /\[MOCK_AI\].*network_error/);

  // Explicit timeout error & AbortSignal cancellation
  const timeoutMock = createMockGeminiFetch({ scenario: { mode: 'timeout' } });
  await assert.rejects(
    timeoutMock('https://example.invalid', { method: 'POST', body: '{}' }),
    (err) => err.name === 'TimeoutError',
  );

  const slowMock = createMockGeminiFetch({ scenario: { mode: 'success' }, latencyMs: 500 });
  await assert.rejects(
    slowMock('https://example.invalid', { method: 'POST', body: '{}', signal: AbortSignal.timeout(15) }),
    (err) => err.name === 'TimeoutError' || err.name === 'AbortError',
  );

  // Truncated / incomplete candidate (MAX_TOKENS)
  const truncatedMock = createMockGeminiFetch({
    scenario: { mode: 'truncated', text: '{"scope":"GYM","answer":"Bị cắt giữa chừng' },
  });
  const truncatedRes = await truncatedMock('https://example.invalid', { method: 'POST', body: '{}' });
  const truncatedBody = await truncatedRes.json();
  assert.equal(truncatedBody.candidates[0].finishReason, 'MAX_TOKENS');

  // Invalid JSON inside candidate text & raw malformed HTTP body
  const invalidJsonTextMock = createMockGeminiFetch({ scenario: { mode: 'invalid_json' } });
  const invalidJsonTextRes = await invalidJsonTextMock('https://example.invalid', { method: 'POST', body: '{}' });
  const envelope = await invalidJsonTextRes.json();
  assert.throws(() => JSON.parse(envelope.candidates[0].content.parts[0].text), SyntaxError);

  const invalidRawMock = createMockGeminiFetch({ scenario: { mode: 'invalid_json', rawBody: true } });
  const invalidRawRes = await invalidRawMock('https://example.invalid', { method: 'POST', body: '{}' });
  await assert.rejects(() => invalidRawRes.json(), SyntaxError);
});
