import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

import bcrypt from 'bcryptjs';
import express from 'express';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createStructuredNutritionRouter } from '../src/modules/nutrition/structured-nutrition.routes.js';
import { createTrainingRouter } from '../src/modules/training/training.routes.js';
import { createWeeklyPlansRouter } from '../src/modules/training/weekly-plans.routes.js';
import { redeemLoyaltyReward } from '../src/services/loyalty.js';

const execFileAsync = promisify(execFile);
import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const backendDir = fileURLToPath(new URL('..', import.meta.url));
const secret = 'capi-fixture-lifecycle-pg-secret-32chars';

function tokenFor(id, role) {
  return jwt.sign({ role, sessionVersion: 0 }, secret, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

async function runScript(scriptRelativePath, args, envExtra) {
  const { stdout } = await execFileAsync(
    process.execPath,
    [path.join(backendDir, scriptRelativePath), ...args],
    {
      cwd: backendDir,
      env: { ...process.env, DATABASE_URL: databaseUrl, ...envExtra },
      timeout: 30_000,
    },
  );
  return JSON.parse(stdout);
}

test(
  'Checkpoint A fixtures (Postgres): A1 idempotent loyalty grant, A2 FK/random-UUID child cleanup & control isolation, A3 catalog restore & operator-edit guard',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const isolatedHome = await mkdtemp(path.join(tmpdir(), 'metagym-capi-home-'));
    const scriptEnv = {
      USERPROFILE: isolatedHome,
      HOME: isolatedHome,
      COACH_TEST_PASSWORD: 'TestFixture!2026',
    };

    const adminId = '00000000-0000-4000-8000-000000000001';
    const coachId = '10000000-0000-4000-8000-000000000002';
    const controlMemberId = '10000000-0000-4000-8000-000000000003';
    const gymPlanId = randomUUID();
    const controlReqId = randomUUID();
    const controlRelId = randomUUID();
    const controlExerciseId = randomUUID();
    const controlPlanId = randomUUID();
    const controlDayId = randomUUID();
    const controlPlanExerciseId = randomUUID();
    const controlDayMealId = randomUUID();

    const hash = await bcrypt.hash('BaselineControl!2026', 10);

    // Seed minimal non-fixture baseline prerequisites + a non-fixture control student with child plan/day/meal/exercise rows.
    const existingAdmin = (await database.query(`SELECT id FROM users WHERE role = 'ADMIN' LIMIT 1`)).rows[0];
    const effectiveAdminId = existingAdmin?.id ?? adminId;
    if (!existingAdmin) {
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, 'admin@metagym.local', $2, 'ADMIN', 'Control Admin', 'ACTIVE')`,
        [adminId, hash],
      );
    }
    await database.query(
      `INSERT INTO gym_profile (id, name, address, opening_hours, updated_by)
       VALUES (1, 'Meta Gym Control', 'Control Address', '{}'::jsonb, $1)
       ON CONFLICT (id) DO NOTHING`,
      [effectiveAdminId],
    );
    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES
         ($1, 'coach@metagym.local', $3, 'COACH', 'Control Coach', 'ACTIVE'),
         ($2, 'member@metagym.local', $3, 'MEMBER', 'Control Member', 'ACTIVE')
       ON CONFLICT (id) DO NOTHING`,
      [coachId, controlMemberId, hash],
    );
    await database.query(
      `INSERT INTO coach_profiles (user_id, biography, specialties, qualifications, experience_years, availability_note, member_limit)
       VALUES ($1, 'Control coach bio', ARRAY['Strength'], 'Control cert', 3, 'Control note', 8)
       ON CONFLICT (user_id) DO NOTHING`,
      [coachId],
    );
    await database.query(
      `INSERT INTO member_profiles (user_id, gender, height_cm, weight_kg, fitness_goal)
       VALUES ($1, 'MALE', 175, 70, 'Control member goal')
       ON CONFLICT (user_id) DO NOTHING`,
      [controlMemberId],
    );
    await database.query(
      `INSERT INTO membership_plans (id, name, duration_days, price, status, created_by)
       VALUES ($1, 'Control Gym Plan', 90, 990000, 'ACTIVE', $2)`,
      [gymPlanId, effectiveAdminId],
    );
    await database.query(
      `INSERT INTO exercises (id, name, target_muscles, instructions, difficulty, status, created_by)
       VALUES ($1, 'Control Squat', ARRAY['Quads'], 'Control squat instructions', 'BEGINNER', 'ACTIVE', $2)`,
      [controlExerciseId, effectiveAdminId],
    );
    await database.query(
      `INSERT INTO coach_requests (id, member_id, coach_id, message, status, requested_at, decided_at)
       VALUES ($1, $2, $3, 'Control request', 'ACCEPTED', now() - interval '5 days', now() - interval '4 days')`,
      [controlReqId, controlMemberId, coachId],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, source_request_id, status, started_at)
       VALUES ($1, $2, $3, $4, 'ACTIVE', now() - interval '4 days')`,
      [controlRelId, controlMemberId, coachId, controlReqId],
    );
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'Control Active Plan', 1, 'ACTIVE', now())`,
      [controlPlanId, controlRelId, controlMemberId, coachId],
    );
    await database.query(
      `INSERT INTO training_plan_days (id, plan_id, day_number, title)
       VALUES ($1, $2, 1, 'Control Day 1')`,
      [controlDayId, controlPlanId],
    );
    await database.query(
      `INSERT INTO training_plan_exercises (id, plan_day_id, exercise_id, exercise_name_snapshot, display_order, sets, reps)
       VALUES ($1, $2, $3, 'Control Squat', 1, 3, '10')`,
      [controlPlanExerciseId, controlDayId, controlExerciseId],
    );
    await database.query(
      `INSERT INTO training_plan_day_meals (id, plan_day_id, display_order, meal_type, title)
       VALUES ($1, $2, 1, 'BREAKFAST', 'Control Meal')`,
      [controlDayMealId, controlDayId],
    );

    const baselineCatalog = (await database.query(
      `SELECT code, status, price::int AS price
         FROM coach_package_plans
        WHERE code IN ('BASIC', 'STANDARD', 'ADVANCED')
        ORDER BY code`,
    )).rows;

    const app = express();
    app.use(express.json());
    app.use('/api/v1', createTrainingRouter({ database, jwtSecret: secret }));
    app.use('/api/v1', createWeeklyPlansRouter({ database, jwtSecret: secret }));
    app.use('/api/v1', createStructuredNutritionRouter({ database, jwtSecret: secret }));
    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}/api/v1`;

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await runScript('scripts/fixtures/cleanup_capi_fixtures.js', ['--apply'], scriptEnv).catch(() => {});
      for (const row of baselineCatalog) {
        await database.query(
          `UPDATE coach_package_plans SET status = $2, price = $3 WHERE code = $1`,
          [row.code, row.status, row.price],
        ).catch(() => {});
      }
      await database.query(`DELETE FROM training_plan_day_meals WHERE id = $1`, [controlDayMealId]).catch(() => {});
      await database.query(`DELETE FROM training_plan_exercises WHERE id = $1`, [controlPlanExerciseId]).catch(() => {});
      await database.query(`DELETE FROM training_plan_days WHERE id = $1`, [controlDayId]).catch(() => {});
      await database.query(`DELETE FROM training_plans WHERE id = $1`, [controlPlanId]).catch(() => {});
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [controlRelId]).catch(() => {});
      await database.query(`DELETE FROM coach_requests WHERE id = $1`, [controlReqId]).catch(() => {});
      await database.query(`DELETE FROM exercises WHERE id = $1`, [controlExerciseId]).catch(() => {});
      await database.query(`DELETE FROM membership_plans WHERE id = $1`, [gymPlanId]).catch(() => {});
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [controlMemberId]).catch(() => {});
      await database.query(`DELETE FROM coach_profiles WHERE user_id = $1`, [coachId]).catch(() => {});
      await database.query(`DELETE FROM users WHERE id IN ($1, $2)`, [controlMemberId, coachId]).catch(() => {});
      if (!existingAdmin) {
        await database.query(`DELETE FROM gym_profile WHERE id = 1`).catch(() => {});
        await database.query(`DELETE FROM users WHERE id = $1`, [adminId]).catch(() => {});
      }
      await database.end();
      await rm(isolatedHome, { recursive: true, force: true });
    });

    // --- 1. Initial Seed ---
    const fullSeed1 = await runScript('scripts/fixtures/seed_coach_fullflow.js', ['--apply'], scriptEnv);
    assert.equal(fullSeed1.mode, 'COMMITTED');
    const suppSeed1 = await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    assert.equal(suppSeed1.mode, 'COMMITTED');
    assert.equal(suppSeed1.diamondMember.grantApplied, true);
    assert.equal(suppSeed1.diamondMember.availablePoints, 1200);
    assert.equal(suppSeed1.diamondMember.tierPoints, 6200);
    assert.equal(suppSeed1.diamondMember.ledgerBalance, 1200);

    // --- 2. A1: Rerun supplemental seed before spend -> no change ---
    const suppSeed2 = await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    assert.equal(suppSeed2.diamondMember.grantApplied, false);
    assert.equal(suppSeed2.diamondMember.availablePoints, 1200);
    assert.equal(suppSeed2.diamondMember.ledgerBalance, 1200);

    // Spend 300 points using real loyalty service, then rerun seed -> balance stays 900 and equals ledger sum.
    const txClient = await database.connect();
    try {
      await txClient.query('BEGIN');
      await redeemLoyaltyReward(txClient, {
        memberId: suppSeed1.diamondMember.id,
        rewardId: 'a0000000-0000-4000-8000-000000000001',
        idempotencyKey: `a1-repro-${randomUUID()}`,
      });
      await txClient.query('COMMIT');
    } catch (err) {
      await txClient.query('ROLLBACK').catch(() => {});
      throw err;
    } finally {
      txClient.release();
    }

    const suppSeedAfterSpend = await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    assert.equal(suppSeedAfterSpend.diamondMember.grantApplied, false);
    assert.equal(suppSeedAfterSpend.diamondMember.availablePoints, 900);
    assert.equal(suppSeedAfterSpend.diamondMember.tierPoints, 6200);
    assert.equal(suppSeedAfterSpend.diamondMember.ledgerBalance, 900);

    // --- 3. A2: Simulate API writes that create random-UUID children ---
    const newStudent = fullSeed1.members.find((m) => m.email === 'new@coachtest.metagym.local');
    const gainStudent = fullSeed1.members.find((m) => m.email === 'gain@coachtest.metagym.local');
    const coachToken = tokenFor(coachId, 'COACH');

    const currentWeek = resolveCurrentWeekStart();
    const savePlanDraftRes = await fetch(`${baseUrl}/coach/members/${newStudent.id}/weekly-plans/draft`, {
      method: 'PUT',
      headers: { Authorization: `Bearer ${coachToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        kind: 'TRAINING',
        weekStart: currentWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: {
          title: 'Runtime Random UUID Plan',
          goal: 'A2 test',
          days: [
            {
              dayNumber: 1,
              title: 'Runtime Day',
              exercises: [
                { exerciseId: controlExerciseId, displayOrder: 1, sets: 3, reps: '12' },
              ],
              meals: [
                { displayOrder: 1, mealType: 'LUNCH', scheduledTime: '12:00', title: 'Runtime Random Meal' },
              ],
            },
          ],
        },
      }),
    });
    assert.equal(savePlanDraftRes.status, 200);
    const savePlanDraftJson = await savePlanDraftRes.json();
    const savePlanRes = await fetch(`${baseUrl}/coach/weekly-plan-drafts/${savePlanDraftJson.data.draft.id}/publish`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${coachToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ expectedRevision: 1, idempotencyKey: `capi-fix-plan-${newStudent.id}` }),
    });
    assert.equal(savePlanRes.status, 200);

    const foodRow = (await database.query(`SELECT id FROM nutrition_foods WHERE id::text LIKE 'c0ac2026-%' LIMIT 1`)).rows[0];
    const saveMealDraftRes = await fetch(`${baseUrl}/coach/members/${gainStudent.id}/weekly-plans/draft`, {
      method: 'PUT',
      headers: { Authorization: `Bearer ${coachToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        kind: 'NUTRITION',
        weekStart: currentWeek,
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: {
          title: 'Runtime Meal Plan V2',
          notes: 'A2 runtime guide revision test',
          items: [{ day: 1, meal: 'DINNER', foodId: foodRow.id, grams: 200 }],
        },
      }),
    });
    assert.equal(saveMealDraftRes.status, 200);
    const saveMealDraftJson = await saveMealDraftRes.json();
    const saveMealRes = await fetch(`${baseUrl}/coach/weekly-plan-drafts/${saveMealDraftJson.data.draft.id}/publish`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${coachToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ expectedRevision: 1, idempotencyKey: `capi-fix-meal-${gainStudent.id}` }),
    });
    assert.equal(saveMealRes.status, 200);

    // Also add an ad-hoc random-UUID training_plan_day_meals directly on a c0ac2026 day + random-UUID message cursor.
    await database.query(
      `INSERT INTO training_plan_day_meals (id, plan_day_id, display_order, meal_type, title)
       SELECT gen_random_uuid(), id, 99, 'SNACK', 'Adhoc random meal'
         FROM training_plan_days WHERE id::text LIKE 'c0ac2026-%' LIMIT 1`,
    );

    // Dry-run cleanup must succeed cleanly without altering DB.
    const dryCleanup = await runScript('scripts/fixtures/cleanup_capi_fixtures.js', [], scriptEnv);
    assert.equal(dryCleanup.mode, 'DRY_RUN_ROLLED_BACK');
    assert.equal(dryCleanup.catalogRestorations.length, 3);
    assert.ok(dryCleanup.catalogRestorations.every((r) => r.action === 'WOULD_RESTORE'));
    const fixtureUsersDuringDry = (await database.query(
      `SELECT count(*)::int AS cnt FROM users WHERE id::text LIKE 'c0ac2026-%' OR id::text LIKE 'ca102026-%'`,
    )).rows[0].cnt;
    assert.equal(fixtureUsersDuringDry, 15);

    // Apply cleanup -> must remove all fixture & runtime random-UUID child rows while preserving control rows.
    const applyCleanup = await runScript('scripts/fixtures/cleanup_capi_fixtures.js', ['--apply'], scriptEnv);
    assert.equal(applyCleanup.mode, 'COMMITTED');
    assert.ok(applyCleanup.catalogRestorations.every((r) => r.action === 'RESTORED'));

    const remainingFixtureUsers = (await database.query(
      `SELECT count(*)::int AS cnt FROM users WHERE id::text LIKE 'c0ac2026-%' OR id::text LIKE 'ca102026-%'`,
    )).rows[0].cnt;
    assert.equal(remainingFixtureUsers, 0);

    const remainingNewStudentPlans = (await database.query(
      `SELECT count(*)::int AS cnt FROM training_plans WHERE member_id = $1`,
      [newStudent.id],
    )).rows[0].cnt;
    assert.equal(remainingNewStudentPlans, 0);

    // Control rows (non-fixture member & children) must be 100% preserved.
    const controlIntact = (await database.query(
      `SELECT count(*)::int AS cnt FROM training_plan_day_meals WHERE id = $1`,
      [controlDayMealId],
    )).rows[0].cnt;
    assert.equal(controlIntact, 1);

    // --- 4. A3: Catalog matches baseline & snapshot table removed; operator edit is never overwritten ---
    const catalogAfterCleanup = (await database.query(
      `SELECT code, status, price::int AS price
         FROM coach_package_plans
        WHERE code IN ('BASIC', 'STANDARD', 'ADVANCED')
        ORDER BY code`,
    )).rows;
    assert.deepEqual(catalogAfterCleanup, baselineCatalog);
    const hasSnapshotAfter = (await database.query(
      `SELECT to_regclass('metagym_ops.capi_fixture_catalog_snapshots') IS NOT NULL AS exists`,
    )).rows[0].exists;
    assert.equal(hasSnapshotAfter, false);

    // Reseed, simulate an operator editing STANDARD after seed, then run cleanup --apply.
    await runScript('scripts/fixtures/seed_coach_fullflow.js', ['--apply'], scriptEnv);
    await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    await database.query(`UPDATE coach_package_plans SET price = 3100000 WHERE code = 'STANDARD'`);

    const applyCleanupWithEdit = await runScript('scripts/fixtures/cleanup_capi_fixtures.js', ['--apply'], scriptEnv);
    const byCode = Object.fromEntries(applyCleanupWithEdit.catalogRestorations.map((r) => [r.code, r]));
    assert.equal(byCode.BASIC.action, 'RESTORED');
    assert.equal(byCode.ADVANCED.action, 'RESTORED');
    assert.equal(byCode.STANDARD.action, 'SKIPPED_OPERATOR_MODIFIED');

    const catalogAfterOperatorEdit = Object.fromEntries(
      (await database.query(
        `SELECT code, status, price::int AS price FROM coach_package_plans WHERE code IN ('BASIC', 'STANDARD', 'ADVANCED')`,
      )).rows.map((r) => [r.code, r]),
    );
    assert.equal(catalogAfterOperatorEdit.BASIC.status, baselineCatalog.find((b) => b.code === 'BASIC').status);
    assert.equal(catalogAfterOperatorEdit.STANDARD.status, 'ACTIVE');
    assert.equal(catalogAfterOperatorEdit.STANDARD.price, 3100000);

    // --- 5. A3 Rerun Guard: operator disables STANDARD (both same-price & modified-price) -> re-seed must NOT re-enable -> cleanup must preserve operator state ---
    // Case 5a: Operator disables STANDARD keeping seed price (INACTIVE, 2800000)
    const baselineStandard = baselineCatalog.find((b) => b.code === 'STANDARD');
    await database.query(`UPDATE coach_package_plans SET status = $2, price = $3 WHERE code = $1`, [
      'STANDARD',
      baselineStandard.status,
      baselineStandard.price,
    ]);
    await runScript('scripts/fixtures/seed_coach_fullflow.js', ['--apply'], scriptEnv);
    await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    await database.query(`UPDATE coach_package_plans SET status = 'INACTIVE' WHERE code = 'STANDARD'`);

    const rerunSamePrice = await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    const rerunSameByCode = Object.fromEntries(rerunSamePrice.catalogOverrides.map((r) => [r.code, r]));
    assert.equal(rerunSameByCode.STANDARD.action, 'SKIPPED_OPERATOR_MODIFIED');
    assert.equal(rerunSameByCode.BASIC.action, 'SKIPPED_ALREADY_OVERRIDDEN');
    assert.equal(rerunSameByCode.ADVANCED.action, 'SKIPPED_ALREADY_OVERRIDDEN');

    const stdAfterRerunSamePrice = (await database.query(
      `SELECT status, price::int AS price FROM coach_package_plans WHERE code = 'STANDARD'`,
    )).rows[0];
    assert.deepEqual(stdAfterRerunSamePrice, { status: 'INACTIVE', price: 2800000 });

    const cleanupSamePrice = await runScript('scripts/fixtures/cleanup_capi_fixtures.js', ['--apply'], scriptEnv);
    const cleanupSameByCode = Object.fromEntries(cleanupSamePrice.catalogRestorations.map((r) => [r.code, r]));
    assert.equal(cleanupSameByCode.STANDARD.action, 'SKIPPED_OPERATOR_MODIFIED');
    assert.equal(cleanupSameByCode.BASIC.action, 'RESTORED');
    assert.equal(cleanupSameByCode.ADVANCED.action, 'RESTORED');
    const stdAfterCleanupSamePrice = (await database.query(
      `SELECT status, price::int AS price FROM coach_package_plans WHERE code = 'STANDARD'`,
    )).rows[0];
    assert.deepEqual(stdAfterCleanupSamePrice, { status: 'INACTIVE', price: 2800000 });

    // Case 5b: Operator disables STANDARD AND changes price (INACTIVE, 3100000)
    await database.query(`UPDATE coach_package_plans SET status = $2, price = $3 WHERE code = $1`, [
      'STANDARD',
      baselineStandard.status,
      baselineStandard.price,
    ]);
    await runScript('scripts/fixtures/seed_coach_fullflow.js', ['--apply'], scriptEnv);
    await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    await database.query(`UPDATE coach_package_plans SET status = 'INACTIVE', price = 3100000 WHERE code = 'STANDARD'`);

    const rerunChangedPrice = await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    const rerunChangedByCode = Object.fromEntries(rerunChangedPrice.catalogOverrides.map((r) => [r.code, r]));
    assert.equal(rerunChangedByCode.STANDARD.action, 'SKIPPED_OPERATOR_MODIFIED');
    assert.equal(rerunChangedByCode.BASIC.action, 'SKIPPED_ALREADY_OVERRIDDEN');
    assert.equal(rerunChangedByCode.ADVANCED.action, 'SKIPPED_ALREADY_OVERRIDDEN');

    const stdAfterRerunChangedPrice = (await database.query(
      `SELECT status, price::int AS price FROM coach_package_plans WHERE code = 'STANDARD'`,
    )).rows[0];
    assert.deepEqual(stdAfterRerunChangedPrice, { status: 'INACTIVE', price: 3100000 });

    const cleanupChangedPrice = await runScript('scripts/fixtures/cleanup_capi_fixtures.js', ['--apply'], scriptEnv);
    const cleanupChangedByCode = Object.fromEntries(cleanupChangedPrice.catalogRestorations.map((r) => [r.code, r]));
    assert.equal(cleanupChangedByCode.STANDARD.action, 'SKIPPED_OPERATOR_MODIFIED');
    assert.equal(cleanupChangedByCode.BASIC.action, 'RESTORED');
    assert.equal(cleanupChangedByCode.ADVANCED.action, 'RESTORED');
    const stdAfterCleanupChangedPrice = (await database.query(
      `SELECT status, price::int AS price FROM coach_package_plans WHERE code = 'STANDARD'`,
    )).rows[0];
    assert.deepEqual(stdAfterCleanupChangedPrice, { status: 'INACTIVE', price: 3100000 });
  },
);
