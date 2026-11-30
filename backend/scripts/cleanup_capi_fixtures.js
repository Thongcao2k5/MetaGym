import dotenv from 'dotenv';
import { createDatabasePool } from '../src/config/database.js';

// Removes ONLY Checkpoint A / coach_fullflow deterministic fixtures (c0ac2026-% / ca102026-% / [COACH_TEST]%).
dotenv.config({ quiet: true });
const APPLY = process.argv.includes('--apply');
const targetUrl = new URL(process.env.DATABASE_URL);
if (!['localhost', '127.0.0.1', '[::1]'].includes(targetUrl.hostname)) {
  throw new Error('Cleanup script only supports a local test database.');
}

const pool = createDatabasePool();
const client = await pool.connect();

try {
  await client.query('BEGIN');

  const testUserRows = (await client.query(
    `SELECT id FROM users WHERE id::text LIKE 'c0ac2026-%' OR id::text LIKE 'ca102026-%'`,
  )).rows;
  const testUserIds = testUserRows.map((r) => r.id);
  const counts = {};

  async function remove(label, sql, params) {
    const result = await client.query(sql, params);
    counts[label] = result.rowCount;
  }

  if (testUserIds.length > 0) {
    await remove('loyalty_point_transactions', `DELETE FROM loyalty_point_transactions WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'ca102026-%'`, [testUserIds]);
    await remove('member_memberships', `DELETE FROM member_memberships WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('payments_by_fixture_or_redemption', `DELETE FROM payments WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%' OR id::text LIKE 'ca102026-%'`, [testUserIds]);
    await remove('loyalty_redemptions', `DELETE FROM loyalty_redemptions WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'ca102026-%'`, [testUserIds]);
    await remove('loyalty_accounts', `DELETE FROM loyalty_accounts WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('coach_notifications', `DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[]) OR subject_id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('notification_delivery_logs', `DELETE FROM notification_delivery_logs WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('user_device_tokens', `DELETE FROM user_device_tokens WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('user_notification_preferences', `DELETE FROM user_notification_preferences WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('call_logs', `DELETE FROM call_logs WHERE caller_id = ANY($1::uuid[]) OR receiver_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('messages', `DELETE FROM messages WHERE sender_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('conversation_participants', `DELETE FROM conversation_participants WHERE user_id = ANY($1::uuid[]) OR conversation_id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('conversations', `DELETE FROM conversations WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_outcome_cases', `DELETE FROM coach_outcome_cases WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_bookings', `DELETE FROM coach_bookings WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_slot_blocks', `DELETE FROM coach_slot_blocks WHERE coach_id = ANY($1::uuid[]) OR reason LIKE '[COACH_TEST]%'`, [testUserIds]);
    await remove('training_sessions', `DELETE FROM training_sessions WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('workout_log_exercises', `DELETE FROM workout_log_exercises WHERE workout_log_id::text LIKE 'c0ac2026-%' OR id::text LIKE 'c0ac2026-%'`, []);
    await remove('progress_comments', `DELETE FROM progress_comments WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('progress_photos', `DELETE FROM progress_photos WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('workout_logs', `DELETE FROM workout_logs WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('meal_logs', `DELETE FROM meal_logs WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('body_measurements', `DELETE FROM body_measurements WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('member_journal_entries', `DELETE FROM member_journal_entries WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('training_plan_day_meals', `DELETE FROM training_plan_day_meals WHERE id::text LIKE 'c0ac2026-%'`, []);
    await remove('training_plan_exercises', `DELETE FROM training_plan_exercises WHERE id::text LIKE 'c0ac2026-%'`, []);
    await remove('training_plan_days', `DELETE FROM training_plan_days WHERE id::text LIKE 'c0ac2026-%'`, []);
    await remove('training_plans', `DELETE FROM training_plans WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('member_nutrition_days', `DELETE FROM member_nutrition_days WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('nutrition_guide_revisions', `DELETE FROM nutrition_guide_revisions WHERE member_id = ANY($1::uuid[]) OR guide_id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('nutrition_guides', `DELETE FROM nutrition_guides WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_termination_requests', `DELETE FROM coach_termination_requests WHERE id::text LIKE 'c0ac2026-%'`, []);
    await remove('coach_entitlements', `DELETE FROM coach_entitlements WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_payment_holds', `DELETE FROM coach_payment_holds WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_relationships', `DELETE FROM coach_relationships WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_requests', `DELETE FROM coach_requests WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('coach_weekly_slots', `DELETE FROM coach_weekly_slots WHERE coach_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('member_profiles', `DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('coach_profiles', `DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('users', `DELETE FROM users WHERE id = ANY($1::uuid[])`, [testUserIds]);
    await remove('exercises', `DELETE FROM exercises WHERE id::text LIKE 'c0ac2026-%'`, []);
    await remove('nutrition_foods', `DELETE FROM nutrition_foods WHERE id::text LIKE 'c0ac2026-%'`, []);
  }

  const remainingBaselineUsers = (await client.query(`SELECT count(*)::int AS cnt FROM users WHERE id::text NOT LIKE 'c0ac2026-%' AND id::text NOT LIKE 'capi2026-%'`)).rows[0].cnt;

  if (APPLY) {
    await client.query('COMMIT');
  } else {
    await client.query('ROLLBACK');
  }

  console.log(JSON.stringify({
    mode: APPLY ? 'COMMITTED' : 'DRY_RUN_ROLLED_BACK',
    deletedByTable: counts,
    remainingNonFixtureUsers: remainingBaselineUsers,
  }, null, 2));
} catch (error) {
  await client.query('ROLLBACK').catch(() => {});
  console.error(JSON.stringify({ error: error.message, code: error.code, detail: error.detail }));
  process.exitCode = 1;
} finally {
  client.release();
  await pool.end();
}
