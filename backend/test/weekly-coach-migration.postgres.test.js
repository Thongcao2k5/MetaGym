import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

import { migrate } from '../scripts/migrate.js';

const migrationsDir = fileURLToPath(new URL('../../database/migrations/', import.meta.url));

function withDatabaseName(connectionString, dbName) {
  const url = new URL(connectionString);
  url.pathname = `/${dbName}`;
  return url.toString();
}

test(
  '0056_weekly_coach_plans up/down migration preserves legacy fixtures, enforces weekly uniqueness, and guards rollback',
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    const baseUrl = process.env.TEST_DATABASE_URL;
    const tempDbName = `metagym_mig_0056_${randomUUID().slice(0, 8)}`;
    const adminPool = new pg.Pool({ connectionString: withDatabaseName(baseUrl, 'postgres') });

    await adminPool.query(`CREATE DATABASE "${tempDbName}"`);
    const tempUrl = withDatabaseName(baseUrl, tempDbName);
    const pool = new pg.Pool({ connectionString: tempUrl });
    const createdDbs = [tempDbName];

    t.after(async () => {
      await pool.end();
      for (const dbName of createdDbs) {
        await adminPool.query(
          `SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = $1 AND pid <> pg_backend_pid()`,
          [dbName],
        );
        await adminPool.query(`DROP DATABASE IF EXISTS "${dbName}"`);
      }
      await adminPool.end();
    });

    const allNames = (await (await import('node:fs/promises')).readdir(migrationsDir))
      .filter((n) => n.endsWith('.up.sql'))
      .sort();
    const pre0056 = allNames.filter((n) => n.slice(0, 4) < '0056');
    assert.ok(allNames.includes('0056_weekly_coach_plans.up.sql'));

    for (const fileName of pre0056) {
      const sql = (await readFile(path.join(migrationsDir, fileName), 'utf8')).replace(/\r\n/g, '\n').trim();
      await pool.query(sql);
    }

    // Seed legacy fixtures before 0056
    const [coach1, coach2, member, rel1, rel2, exId, foodId, convId] = Array.from({ length: 8 }, randomUUID);
    const [undatedPlanId, multiWeekPlanId, singleWeekPlanId, daysOnlyPlanId, legacyGuideId, aiResId, workoutLogId] =
      Array.from({ length: 7 }, randomUUID);

    await pool.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES
         ($1, 'coach1@test.local', 'hash', 'COACH', 'Coach One', 'ACTIVE'),
         ($2, 'coach2@test.local', 'hash', 'COACH', 'Coach Two', 'ACTIVE'),
         ($3, 'member@test.local', 'hash', 'MEMBER', 'Member A', 'ACTIVE')`,
      [coach1, coach2, member],
    );
    await pool.query(
      `INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8), ($2, 8)`,
      [coach1, coach2],
    );
    await pool.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at)
       VALUES ($1, $2, $3, 'ACTIVE', now())`,
      [rel1, member, coach1],
    );
    await pool.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Push-up', 'Keep core tight', 'ACTIVE', $2)`,
      [exId, coach1],
    );
    await pool.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active) VALUES ($1, 'Com gao lut', 112, true)`,
      [foodId],
    );

    // 1) Undated ACTIVE training plan + workout_log FK
    await pool.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'Legacy Undated', 1, 'ACTIVE', now())`,
      [undatedPlanId, rel1, member, coach1],
    );
    await pool.query(
      `INSERT INTO training_plan_days (id, plan_id, day_number, title) VALUES ($1, $2, 1, 'Day 1')`,
      [randomUUID(), undatedPlanId],
    );
    await pool.query(
      `INSERT INTO workout_logs (id, member_id, training_plan_id, performed_at, duration_minutes)
       VALUES ($1, $2, $3, now(), 45)`,
      [workoutLogId, member, undatedPlanId],
    );

    // 2) Multi-week ARCHIVED training plan (4 weeks) -> must stay week_start NULL
    await pool.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, start_date, end_date, version, status, published_at, archived_at)
       VALUES ($1, $2, $3, $4, 'Legacy 4 Weeks', '2026-11-02', '2026-11-29', 2, 'ARCHIVED', now(), now())`,
      [multiWeekPlanId, rel1, member, coach1],
    );

    // 3) Single-week ARCHIVED training plan (Mon..Sun) -> must backfill 2026-12-07
    await pool.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, start_date, end_date, version, status, published_at, archived_at)
       VALUES ($1, $2, $3, $4, 'Legacy Single Week', '2026-12-07', '2026-12-13', 3, 'ARCHIVED', now(), now())`,
      [singleWeekPlanId, rel1, member, coach1],
    );

    // 4) Undated header, but all day scheduled_dates inside 2026-12-14..2026-12-20 -> must backfill 2026-12-14
    await pool.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, version, status, published_at, archived_at)
       VALUES ($1, $2, $3, $4, 'Days In One Week', 4, 'ARCHIVED', now(), now())`,
      [daysOnlyPlanId, rel1, member, coach1],
    );
    await pool.query(
      `INSERT INTO training_plan_days (id, plan_id, day_number, scheduled_date, title)
       VALUES ($1, $2, 1, '2026-12-14', 'Mon'), ($3, $2, 5, '2026-12-18', 'Fri')`,
      [randomUUID(), daysOnlyPlanId, randomUUID()],
    );

    // 5) Legacy ACTIVE nutrition guide
    await pool.query(
      `INSERT INTO nutrition_guides (id, relationship_id, member_id, coach_id, title, content, meal_items, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'Legacy Menu', 'Content', $5::jsonb, 1, 'ACTIVE', now())`,
      [legacyGuideId, rel1, member, coach1, JSON.stringify([{ day: 1, meal: 'BREAKFAST', foodId, grams: 150 }])],
    );

    // 6) Legacy AI conversation + coach_ai_plan_results
    await pool.query(
      `INSERT INTO ai_conversations (id, user_id, title) VALUES ($1, $2, 'Legacy Coach AI')`,
      [convId, coach1],
    );
    await pool.query(
      `INSERT INTO coach_ai_plan_results (id, conversation_id, coach_id, member_id, relationship_id, kind, status, payload, summary)
       VALUES ($1, $2, $3, $4, $5, 'TRAINING', 'EDITING', '{"title":"Old AI"}'::jsonb, 'Summary')`,
      [aiResId, convId, coach1, member, rel1],
    );

    // Run 0056 UP
    const upSql = (await readFile(path.join(migrationsDir, '0056_weekly_coach_plans.up.sql'), 'utf8'))
      .replace(/\r\n/g, '\n')
      .trim();
    await pool.query(upSql);

    // Verify deterministic backfill
    const plansRes = await pool.query(
      `SELECT id, to_char(week_start, 'YYYY-MM-DD') AS week_start FROM training_plans WHERE member_id = $1`,
      [member],
    );
    const byId = new Map(plansRes.rows.map((r) => [r.id, r.week_start]));
    assert.equal(byId.get(undatedPlanId), null);
    assert.equal(byId.get(multiWeekPlanId), null);
    assert.equal(byId.get(singleWeekPlanId), '2026-12-07');
    assert.equal(byId.get(daysOnlyPlanId), '2026-12-14');

    // Verify workout_logs and nutrition_guide_revisions intact
    const logsCount = await pool.query(`SELECT COUNT(*)::int AS cnt FROM workout_logs WHERE id = $1`, [workoutLogId]);
    assert.equal(logsCount.rows[0].cnt, 1);
    const revCount = await pool.query(`SELECT COUNT(*)::int AS cnt FROM nutrition_guide_revisions WHERE guide_id = $1`, [legacyGuideId]);
    assert.equal(revCount.rows[0].cnt, 1);

    // Prove 2 ACTIVE training plans in different weeks coexist
    const wk1Plan = randomUUID();
    const wk2Plan = randomUUID();
    await pool.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
       VALUES
         ($1, $3, $4, $5, 'Week 14-20', '2026-12-14', '2026-12-14', '2026-12-20', 5, 'ACTIVE', now()),
         ($2, $3, $4, $5, 'Week 21-27', '2026-12-21', '2026-12-21', '2026-12-27', 6, 'ACTIVE', now())`,
      [wk1Plan, wk2Plan, rel1, member, coach1],
    );

    // Prove 2 ACTIVE nutrition guides in different weeks coexist & trigger writes week_start
    const wk1Guide = randomUUID();
    const wk2Guide = randomUUID();
    await pool.query(
      `INSERT INTO nutrition_guides (id, relationship_id, member_id, coach_id, title, content, meal_items, week_start, version, status, published_at)
       VALUES
         ($1, $3, $4, $5, 'Menu W1', 'C1', $6::jsonb, '2026-12-14', 2, 'ACTIVE', now()),
         ($2, $3, $4, $5, 'Menu W2', 'C2', $6::jsonb, '2026-12-21', 3, 'ACTIVE', now())`,
      [wk1Guide, wk2Guide, rel1, member, coach1, JSON.stringify([{ day: 1, meal: 'LUNCH', foodId, grams: 200 }])],
    );
    const revWeek = await pool.query(
      `SELECT to_char(week_start, 'YYYY-MM-DD') AS week_start FROM nutrition_guide_revisions WHERE guide_id = $1`,
      [wk2Guide],
    );
    assert.equal(revWeek.rows[0]?.week_start, '2026-12-21');

    // Prove duplicate OPEN drafts for same (member_id, kind, week_start) fail with 23505
    const draft1 = randomUUID();
    await pool.query(
      `INSERT INTO coach_weekly_plan_drafts (id, relationship_id, member_id, coach_id, kind, week_start, title, payload)
       VALUES ($1, $2, $3, $4, 'TRAINING', '2026-12-14', 'Draft 1', '{"title":"Draft 1","days":[]}'::jsonb)`,
      [draft1, rel1, member, coach1],
    );
    await assert.rejects(
      () =>
        pool.query(
          `INSERT INTO coach_weekly_plan_drafts (id, relationship_id, member_id, coach_id, kind, week_start, title, payload)
           VALUES ($1, $2, $3, $4, 'TRAINING', '2026-12-14', 'Draft 2', '{"title":"Draft 2","days":[]}'::jsonb)`,
          [randomUUID(), rel1, member, coach1],
        ),
      (err) => err.code === '23505',
    );

    // Ending relationship automatically discards OPEN drafts & archives ACTIVE plans, letting coach2 open a fresh draft
    await pool.query(
      `UPDATE coach_relationships SET status = 'ENDED', ended_at = now(), ended_by = $2, end_reason = 'Chuyen HLV' WHERE id = $1`,
      [rel1, coach1],
    );
    const oldDraftStatus = await pool.query(`SELECT status FROM coach_weekly_plan_drafts WHERE id = $1`, [draft1]);
    assert.equal(oldDraftStatus.rows[0].status, 'DISCARDED');

    await pool.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at)
       VALUES ($1, $2, $3, 'ACTIVE', now())`,
      [rel2, member, coach2],
    );
    const draftCoach2 = randomUUID();
    await pool.query(
      `INSERT INTO coach_weekly_plan_drafts (id, relationship_id, member_id, coach_id, kind, week_start, title, payload)
       VALUES ($1, $2, $3, $4, 'TRAINING', '2026-12-14', 'Coach 2 Draft', '{"title":"Coach 2 Draft","days":[]}'::jsonb)`,
      [draftCoach2, rel2, member, coach2],
    );

    // Test rollback guard: OPEN draft exists -> down migration MUST fail without deleting data
    const downSql = (await readFile(path.join(migrationsDir, '0056_weekly_coach_plans.down.sql'), 'utf8'))
      .replace(/\r\n/g, '\n')
      .trim();
    await assert.rejects(() => pool.query(downSql), /Cannot rollback 0056_weekly_coach_plans/);

    // Also test rollback guard for multiple ACTIVE plans (re-activate two training plans on rel2, discard draft)
    await pool.query(`UPDATE coach_weekly_plan_drafts SET status = 'DISCARDED' WHERE id = $1`, [draftCoach2]);
    await pool.query(`UPDATE training_plans SET relationship_id = $3, coach_id = $4, status = 'ACTIVE', archived_at = NULL WHERE id IN ($1, $2)`, [wk1Plan, wk2Plan, rel2, coach2]);
    await assert.rejects(() => pool.query(downSql), /multiple ACTIVE training_plans/);

    // Verify existing data was NOT deleted by the failed rollback attempt
    const stillThere = await pool.query(`SELECT COUNT(*)::int AS cnt FROM training_plans WHERE id IN ($1, $2)`, [wk1Plan, wk2Plan]);
    assert.equal(stillThere.rows[0].cnt, 2);

    // Cleanly resolve multi-week test state so rollback can succeed cleanly
    await pool.query(`UPDATE training_plans SET status = 'ARCHIVED', archived_at = now() WHERE id IN ($1, $2)`, [wk1Plan, wk2Plan]);
    await pool.query(downSql);

    const colCheck = await pool.query(
      `SELECT column_name FROM information_schema.columns WHERE table_name = 'training_plans' AND column_name = 'week_start'`,
    );
    assert.equal(colCheck.rowCount, 0);

    // Re-apply via scripts/migrate.js baseline + up to ensure runner checksum/order pass
    const baselineDb = `metagym_mig_runner_${randomUUID().slice(0, 8)}`;
    createdDbs.push(baselineDb);
    await adminPool.query(`CREATE DATABASE "${baselineDb}"`);
    await migrate({ connectionString: withDatabaseName(baseUrl, baselineDb), log: () => {} });
  },
);
