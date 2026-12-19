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
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';

const execFileAsync = promisify(execFile);
import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const backendDir = fileURLToPath(new URL('..', import.meta.url));
const secret = 'capi04-coach-ownership-pg-secret-32chars';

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
  'CAPI-04 (Postgres): Coach A 5/8 vs 4 ACTIVE, PAUSED hidden health, ENDED/DISABLED 404, Coach B isolation, Member 403, journal 403',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const isolatedHome = await mkdtemp(path.join(tmpdir(), 'metagym-capi04-home-'));
    const scriptEnv = {
      USERPROFILE: isolatedHome,
      HOME: isolatedHome,
      COACH_TEST_PASSWORD: 'TestFixture!2026',
    };

    const adminId = '00000000-0000-4000-8000-000000000001';
    const coachAId = '10000000-0000-4000-8000-000000000002';
    const gymPlanId = randomUUID();
    const adminHash = await bcrypt.hash('BaselineAdmin!2026', 10);
    const coachAPass = 'CoachATest!2026';
    const coachAHash = await bcrypt.hash(coachAPass, 10);

    const existingAdmin = (await database.query(`SELECT id FROM users WHERE role = 'ADMIN' LIMIT 1`)).rows[0];
    const effectiveAdminId = existingAdmin?.id ?? adminId;
    if (!existingAdmin) {
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, 'admin@metagym.local', $2, 'ADMIN', 'CAPI04 Admin', 'ACTIVE')`,
        [adminId, adminHash],
      );
    }
    await database.query(
      `INSERT INTO gym_profile (id, name, address, opening_hours, updated_by)
       VALUES (1, 'Meta Gym CAPI04', 'Address', '{}'::jsonb, $1)
       ON CONFLICT (id) DO NOTHING`,
      [effectiveAdminId],
    );
    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES ($1, 'coach@metagym.local', $2, 'COACH', 'Coach Demo', 'ACTIVE')
       ON CONFLICT (id) DO NOTHING`,
      [coachAId, coachAHash],
    );
    await database.query(
      `INSERT INTO coach_profiles (user_id, biography, specialties, qualifications, experience_years, availability_note, member_limit)
       VALUES ($1, 'Coach Demo bio', ARRAY['Strength'], 'Cert', 5, 'Mon-Sun', 8)
       ON CONFLICT (user_id) DO NOTHING`,
      [coachAId],
    );
    await database.query(
      `INSERT INTO membership_plans (id, name, duration_days, price, status, created_by)
       VALUES ($1, 'CAPI04 Gym 90', 90, 990000, 'ACTIVE', $2)`,
      [gymPlanId, effectiveAdminId],
    );

    const baselineCatalog = (await database.query(
      `SELECT code, status, price::int AS price
         FROM coach_package_plans WHERE code IN ('BASIC', 'STANDARD', 'ADVANCED') ORDER BY code`,
    )).rows;

    const app = createApp({
      database,
      jwtSecret: secret,
      nodeEnv: 'test',
    });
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
      await database.query(`DELETE FROM membership_plans WHERE id = $1`, [gymPlanId]).catch(() => {});
      await database.query(`DELETE FROM coach_profiles WHERE user_id = $1`, [coachAId]).catch(() => {});
      await database.query(`DELETE FROM users WHERE id = $1`, [coachAId]).catch(() => {});
      if (!existingAdmin) {
        await database.query(`DELETE FROM gym_profile WHERE id = 1`).catch(() => {});
        await database.query(`DELETE FROM users WHERE id = $1`, [adminId]).catch(() => {});
      }
      await database.end();
      await rm(isolatedHome, { recursive: true, force: true });
    });

    await runScript('scripts/fixtures/seed_coach_fullflow.js', ['--apply'], scriptEnv);
    const supp = await runScript('scripts/fixtures/seed_capi_supplemental.js', ['--apply'], scriptEnv);
    assert.equal(supp.mode, 'COMMITTED');

    const membersRes = await database.query(
      `SELECT id, email, status FROM users WHERE email LIKE '%@coachtest.metagym.local'`,
    );
    const byEmail = Object.fromEntries(membersRes.rows.map((r) => [r.email, r]));

    const coachBId = byEmail['schedule@coachtest.metagym.local'].id;
    const gainId = byEmail['gain@coachtest.metagym.local'].id;
    const pausedId = byEmail['paused@coachtest.metagym.local'].id;
    const endedId = byEmail['ended@coachtest.metagym.local'].id;
    const disabledId = byEmail['locked@coachtest.metagym.local'].id;

    const tokenFor = (id, role) =>
      jwt.sign({ role, sessionVersion: 0 }, secret, {
        algorithm: 'HS256',
        audience: 'meta-gym-clients',
        issuer: 'meta-gym-api',
        subject: id,
        expiresIn: 3600,
      });

    const coachAToken = tokenFor(coachAId, 'COACH');
    const coachBToken = tokenFor(coachBId, 'COACH');
    const memberToken = tokenFor(gainId, 'MEMBER');

    async function callApi(method, urlPath, token, body) {
      const res = await fetch(`${baseUrl}${urlPath}`, {
        method,
        headers: {
          ...(token ? { Authorization: `Bearer ${token}` } : {}),
          ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
        },
        ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
      });
      return { status: res.status, json: await res.json().catch(() => null) };
    }

    // 1. Coach A seats (5/8) vs ACTIVE students (4) + roster + details
    const coachAProfile = await callApi('GET', `/coaches/${coachAId}`, coachAToken);
    assert.equal(coachAProfile.status, 200);
    assert.equal(coachAProfile.json.data.usedSlots, 5);
    assert.equal(coachAProfile.json.data.memberLimit, 8);
    assert.equal(coachAProfile.json.data.availableSlots, 3);

    const coachARoster = await callApi('GET', '/coach/members', coachAToken);
    assert.equal(coachARoster.status, 200);
    assert.equal(coachARoster.json.data.length, 5);
    assert.equal(coachARoster.json.data.filter((m) => m.status === 'ACTIVE').length, 4);
    assert.equal(coachARoster.json.data.filter((m) => m.status === 'PAUSED').length, 1);
    assert.equal(coachARoster.json.data.some((m) => m.memberId === endedId || m.memberId === disabledId), false);

    // 2. ACTIVE member exposes health metrics; PAUSED hides all health metrics
    const activeDetail = await callApi('GET', `/coach/members/${gainId}`, coachAToken);
    assert.equal(activeDetail.status, 200);
    assert.equal(activeDetail.json.data.status, 'ACTIVE');
    assert.ok(activeDetail.json.data.member.heightCm > 0);
    assert.ok(activeDetail.json.data.member.healthNotes);

    const pausedDetail = await callApi('GET', `/coach/members/${pausedId}`, coachAToken);
    assert.equal(pausedDetail.status, 200);
    assert.equal(pausedDetail.json.data.status, 'PAUSED');
    assert.equal(pausedDetail.json.data.pauseReason, 'MEMBERSHIP_EXPIRED');
    for (const hiddenField of [
      'fitnessGoal',
      'healthNotes',
      'injuryNotes',
      'heightCm',
      'weightKg',
      'bodyFatPercent',
      'healthDeclarationCompletedAt',
    ]) {
      assert.equal(pausedDetail.json.data.member[hiddenField], null, `PAUSED must hide ${hiddenField}`);
    }

    // 3. ENDED and DISABLED accounts are NOT accessible in Coach active roster detail
    assert.equal((await callApi('GET', `/coach/members/${endedId}`, coachAToken)).status, 404);
    assert.equal((await callApi('GET', `/coach/members/${disabledId}`, coachAToken)).status, 404);

    // 4. Coach A private journal remains 403
    assert.equal((await callApi('GET', `/coach/members/${gainId}/progress/summary`, coachAToken)).status, 403);

    // 5. Coach B sees empty roster & cannot read/modify Coach A's students
    const coachBRoster = await callApi('GET', '/coach/members', coachBToken);
    assert.equal(coachBRoster.status, 200);
    assert.deepEqual(coachBRoster.json.data, []);
    assert.equal((await callApi('GET', `/coach/members/${gainId}`, coachBToken)).status, 404);
    assert.equal((await callApi('GET', `/coach/members/${gainId}/training-plans`, coachBToken)).status, 404);
    const coachBOutcomes = await callApi('GET', `/coach/members/${gainId}/outcomes`, coachBToken);
    assert.equal(coachBOutcomes.status, 200);
    assert.deepEqual(coachBOutcomes.json.data, []);
    assert.equal((await callApi('GET', `/coach/members/${gainId}/progress/summary`, coachBToken)).status, 403);
    assert.equal(
      (await callApi('PUT', `/coach/members/${gainId}/weekly-plans/draft`, coachBToken, {
        kind: 'TRAINING',
        weekStart: resolveCurrentWeekStart(),
        expectedDraftId: null,
        baselinePublishedId: null,
        payload: {
          title: 'Unauthorized',
          days: [{ dayNumber: 1, title: 'D1', exercises: [] }],
        },
      })).status,
      403,
    );

    // 6. Member token cannot call Coach endpoints (all 403)
    for (const coachOnlyPath of [
      '/coach/members',
      `/coach/members/${gainId}`,
      '/coach/training-sessions',
      `/coach/meal-plans/${gainId}`,
      `/coach/members/${gainId}/training-plans`,
      `/coach/members/${gainId}/outcomes`,
    ]) {
      assert.equal(
        (await callApi('GET', coachOnlyPath, memberToken)).status,
        403,
        `Member must receive 403 on ${coachOnlyPath}`,
      );
    }

    // 7. Disabled member login is blocked with 403 ACCOUNT_DISABLED
    const disabledLogin = await callApi('POST', '/auth/sessions', null, {
      email: 'locked@coachtest.metagym.local',
      password: 'TestFixture!2026',
    });
    assert.equal(disabledLogin.status, 403);
    assert.equal(disabledLogin.json?.error?.code, 'ACCOUNT_DISABLED');
  },
);
