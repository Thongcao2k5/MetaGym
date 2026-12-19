import dotenv from 'dotenv';
import { createDatabasePool } from '../../src/config/database.js';

// Removes Checkpoint A / coach_fullflow fixtures via FK-owned graph traversal (including random-UUID runtime children)
// and restores baseline catalog overrides recorded by seed_capi_supplemental.js unless modified later by an operator.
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
  const testUserIds = testUserRows.map((row) => row.id);
  const counts = {};

  async function remove(label, sql, params = []) {
    const result = await client.query(sql, params);
    counts[label] = result.rowCount;
  }

  async function selectIds(sql, params = []) {
    const { rows } = await client.query(sql, params);
    return rows.map((row) => row.id);
  }

  if (testUserIds.length > 0) {
    // Derive owned parent & runtime-created entity IDs bottom-up across FK ownership.
    const relIds = await selectIds(
      `SELECT id FROM coach_relationships WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[])`,
      [testUserIds],
    );
    const planIds = await selectIds(
      `SELECT id FROM training_plans WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`,
      [testUserIds, relIds],
    );
    const planDayIds = await selectIds(
      `SELECT id FROM training_plan_days WHERE plan_id = ANY($1::uuid[])`,
      [planIds],
    );
    const guideIds = await selectIds(
      `SELECT id FROM nutrition_guides WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`,
      [testUserIds, relIds],
    );
    const workoutLogIds = await selectIds(
      `SELECT id FROM workout_logs WHERE member_id = ANY($1::uuid[]) OR training_plan_id = ANY($2::uuid[])`,
      [testUserIds, planIds],
    );
    const conversationIds = await selectIds(
      `SELECT id FROM conversations WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`,
      [testUserIds, relIds],
    );
    const aiConversationIds = await selectIds(
      `SELECT id FROM ai_conversations WHERE user_id = ANY($1::uuid[])`,
      [testUserIds],
    );
    const entitlementIds = await selectIds(
      `SELECT id FROM coach_entitlements WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`,
      [testUserIds, relIds],
    );
    const bookingIds = await selectIds(
      `SELECT id FROM coach_bookings WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR entitlement_id = ANY($2::uuid[])`,
      [testUserIds, entitlementIds],
    );
    const journalEntryIds = await selectIds(
      `SELECT id FROM member_journal_entries WHERE member_id = ANY($1::uuid[])`,
      [testUserIds],
    );
    const sessionIds = await selectIds(
      `SELECT id FROM training_sessions WHERE member_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`,
      [testUserIds, relIds],
    );
    const holdIds = await selectIds(
      `SELECT id FROM coach_payment_holds WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[])`,
      [testUserIds],
    );
    const terminationIds = await selectIds(
      `SELECT id FROM coach_termination_requests
        WHERE relationship_id = ANY($1::uuid[])
           OR coach_id = ANY($2::uuid[])
           OR requested_by_user_id = ANY($2::uuid[])
           OR counterparty_user_id = ANY($2::uuid[])`,
      [relIds, testUserIds],
    );
    const outcomeIds = await selectIds(
      `SELECT id FROM coach_outcome_cases WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`,
      [testUserIds, relIds],
    );

    // Break self-references / mutually-referencing FKs cleanly before deletes.
    if (conversationIds.length > 0) {
      await client.query(
        `UPDATE conversation_participants SET last_read_message_id = NULL WHERE conversation_id = ANY($1::uuid[])`,
        [conversationIds],
      );
    }
    if (aiConversationIds.length > 0) {
      await client.query(
        `UPDATE ai_messages SET reply_to_message_id = NULL WHERE conversation_id = ANY($1::uuid[])`,
        [aiConversationIds],
      );
    }
    if (entitlementIds.length > 0) {
      await client.query(
        `UPDATE coach_entitlements SET source_entitlement_id = NULL WHERE id = ANY($1::uuid[]) OR source_entitlement_id = ANY($1::uuid[])`,
        [entitlementIds],
      );
    }
    await client.query(
      `UPDATE payments SET renewed_membership_id = NULL WHERE member_id = ANY($1::uuid[])`,
      [testUserIds],
    );
    await client.query(
      `UPDATE users SET avatar_media_id = NULL WHERE id = ANY($1::uuid[])`,
      [testUserIds],
    );

    // 1. Loyalty, Vouchers & Payments
    await remove('loyalty_point_transactions', `DELETE FROM loyalty_point_transactions WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'ca102026-%'`, [testUserIds]);
    await remove('voucher_redemptions', `DELETE FROM voucher_redemptions WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('payment_adjustments', `DELETE FROM payment_adjustments WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('member_memberships', `DELETE FROM member_memberships WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);
    await remove('payments', `DELETE FROM payments WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%' OR id::text LIKE 'ca102026-%'`, [testUserIds]);
    await remove('loyalty_redemptions', `DELETE FROM loyalty_redemptions WHERE member_id = ANY($1::uuid[]) OR id::text LIKE 'ca102026-%'`, [testUserIds]);
    await remove('loyalty_accounts', `DELETE FROM loyalty_accounts WHERE member_id = ANY($1::uuid[])`, [testUserIds]);

    // 2. Notifications, AI, Chat & Calls
    await remove(
      'coach_notifications',
      `DELETE FROM coach_notifications
        WHERE user_id = ANY($1::uuid[])
           OR subject_id = ANY($2::uuid[])
           OR subject_id = ANY($3::uuid[])
           OR subject_id = ANY($4::uuid[])
           OR subject_id = ANY($5::uuid[])
           OR subject_id = ANY($6::uuid[])
           OR subject_id = ANY($7::uuid[])
           OR subject_id::text LIKE 'c0ac2026-%'
           OR subject_id::text LIKE 'ca102026-%'`,
      [testUserIds, bookingIds, entitlementIds, relIds, holdIds, terminationIds, outcomeIds],
    );
    await remove('notification_delivery_logs', `DELETE FROM notification_delivery_logs WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('user_device_tokens', `DELETE FROM user_device_tokens WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('user_notification_preferences', `DELETE FROM user_notification_preferences WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('ai_messages', `DELETE FROM ai_messages WHERE conversation_id = ANY($1::uuid[])`, [aiConversationIds]);
    await remove('ai_conversations', `DELETE FROM ai_conversations WHERE id = ANY($1::uuid[])`, [aiConversationIds]);
    await remove('call_logs', `DELETE FROM call_logs WHERE caller_id = ANY($1::uuid[]) OR receiver_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`, [testUserIds, relIds]);
    await remove('messages', `DELETE FROM messages WHERE conversation_id = ANY($1::uuid[]) OR sender_id = ANY($2::uuid[])`, [conversationIds, testUserIds]);
    await remove('conversation_participants', `DELETE FROM conversation_participants WHERE conversation_id = ANY($1::uuid[]) OR user_id = ANY($2::uuid[])`, [conversationIds, testUserIds]);
    await remove('conversations', `DELETE FROM conversations WHERE id = ANY($1::uuid[])`, [conversationIds]);

    // 3. Coaching Incidents, Refunds, Outcomes, Bookings, Sessions
    await remove('coach_outcome_cases', `DELETE FROM coach_outcome_cases WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`, [testUserIds, relIds]);
    await remove('simulated_refunds', `DELETE FROM simulated_refunds WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`, [testUserIds, relIds]);
    await remove('coach_lock_incidents', `DELETE FROM coach_lock_incidents WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`, [testUserIds, relIds]);
    await remove('coach_transfer_history', `DELETE FROM coach_transfer_history WHERE member_id = ANY($1::uuid[]) OR old_coach_id = ANY($1::uuid[]) OR new_coach_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('coach_bookings', `DELETE FROM coach_bookings WHERE id = ANY($1::uuid[])`, [bookingIds]);
    await remove('coach_slot_blocks', `DELETE FROM coach_slot_blocks WHERE coach_id = ANY($1::uuid[]) OR reason LIKE '[COACH_TEST]%'`, [testUserIds]);

    // 4. Progress, Logs & Journal
    await remove('workout_log_exercises', `DELETE FROM workout_log_exercises WHERE workout_log_id = ANY($1::uuid[])`, [workoutLogIds]);
    await remove('progress_comments', `DELETE FROM progress_comments WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('progress_photos', `DELETE FROM progress_photos WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('workout_logs', `DELETE FROM workout_logs WHERE id = ANY($1::uuid[])`, [workoutLogIds]);
    await remove('training_sessions', `DELETE FROM training_sessions WHERE id = ANY($1::uuid[])`, [sessionIds]);
    await remove('meal_logs', `DELETE FROM meal_logs WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('body_measurements', `DELETE FROM body_measurements WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('member_journal_photos', `DELETE FROM member_journal_photos WHERE journal_id = ANY($1::uuid[]) OR member_id = ANY($2::uuid[])`, [journalEntryIds, testUserIds]);
    await remove('member_journal_entries', `DELETE FROM member_journal_entries WHERE id = ANY($1::uuid[])`, [journalEntryIds]);
    await remove('gym_visits', `DELETE FROM gym_visits WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('member_self_training_days', `DELETE FROM member_self_training_days WHERE member_id = ANY($1::uuid[])`, [testUserIds]);

    // 5. Training Plans & Structured Nutrition (bottom-up via derived planIds / planDayIds / guideIds)
    await remove('coach_weekly_plan_drafts', `DELETE FROM coach_weekly_plan_drafts WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[]) OR relationship_id = ANY($2::uuid[])`, [testUserIds, relIds]);
    await remove('training_plan_day_meals', `DELETE FROM training_plan_day_meals WHERE plan_day_id = ANY($1::uuid[])`, [planDayIds]);
    await remove('training_plan_exercises', `DELETE FROM training_plan_exercises WHERE plan_day_id = ANY($1::uuid[])`, [planDayIds]);
    await remove('training_plan_days', `DELETE FROM training_plan_days WHERE id = ANY($1::uuid[])`, [planDayIds]);
    await remove('training_plans', `DELETE FROM training_plans WHERE id = ANY($1::uuid[])`, [planIds]);
    await remove('member_nutrition_days', `DELETE FROM member_nutrition_days WHERE member_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('nutrition_guide_revisions', `DELETE FROM nutrition_guide_revisions WHERE guide_id = ANY($1::uuid[]) OR member_id = ANY($2::uuid[]) OR relationship_id = ANY($3::uuid[])`, [guideIds, testUserIds, relIds]);
    await remove('nutrition_guides', `DELETE FROM nutrition_guides WHERE id = ANY($1::uuid[])`, [guideIds]);

    // 6. Relationships, Entitlements, Holds, Requests & Weekly Slots
    await remove(
      'coach_termination_requests',
      `DELETE FROM coach_termination_requests
        WHERE relationship_id = ANY($1::uuid[])
           OR coach_id = ANY($2::uuid[])
           OR requested_by_user_id = ANY($2::uuid[])
           OR counterparty_user_id = ANY($2::uuid[])`,
      [relIds, testUserIds],
    );
    await remove('coach_entitlements', `DELETE FROM coach_entitlements WHERE id = ANY($1::uuid[])`, [entitlementIds]);
    await remove('coach_payment_holds', `DELETE FROM coach_payment_holds WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('coach_relationships', `DELETE FROM coach_relationships WHERE id = ANY($1::uuid[])`, [relIds]);
    await remove('coach_requests', `DELETE FROM coach_requests WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('coach_weekly_slots', `DELETE FROM coach_weekly_slots WHERE coach_id = ANY($1::uuid[]) OR id::text LIKE 'c0ac2026-%'`, [testUserIds]);

    // 7. Users, Auth & Media + Fixture-owned Catalog Items (guarded against any non-fixture references)
    await remove('password_reset_codes', `DELETE FROM password_reset_codes WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('media_assets', `DELETE FROM media_assets WHERE owner_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('member_profiles', `DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('coach_profiles', `DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [testUserIds]);
    await remove('users', `DELETE FROM users WHERE id = ANY($1::uuid[])`, [testUserIds]);
    await remove(
      'exercises',
      `DELETE FROM exercises e
        WHERE e.id::text LIKE 'c0ac2026-%'
          AND NOT EXISTS (SELECT 1 FROM training_plan_exercises tpe WHERE tpe.exercise_id = e.id)
          AND NOT EXISTS (SELECT 1 FROM workout_log_exercises wle WHERE wle.exercise_id = e.id)`,
    );
    await remove(
      'nutrition_foods',
      `DELETE FROM nutrition_foods nf
        WHERE nf.id::text LIKE 'c0ac2026-%'
          AND NOT EXISTS (SELECT 1 FROM meal_logs ml WHERE ml.food_id = nf.id)`,
    );
  }

  // A3: Restore baseline coach_package_plans overrides only when untouched since seed.
  const catalogRestorations = [];
  const hasSnapshotTable = (await client.query(
    `SELECT to_regclass('metagym_ops.capi_fixture_catalog_snapshots') IS NOT NULL AS exists`,
  )).rows[0].exists;

  if (hasSnapshotTable) {
    const snapshots = (await client.query(
      `SELECT code, before_status, before_price, after_status, after_price
         FROM metagym_ops.capi_fixture_catalog_snapshots
        ORDER BY code`,
    )).rows;
    for (const snap of snapshots) {
      const current = (await client.query(
        `SELECT code, status, price FROM coach_package_plans WHERE code = $1 FOR UPDATE`,
        [snap.code],
      )).rows[0];
      const before = { status: snap.before_status, price: Number(snap.before_price) };
      const expectedAfter = { status: snap.after_status, price: Number(snap.after_price) };
      if (!current) {
        catalogRestorations.push({ code: snap.code, action: 'SKIPPED_MISSING', before, expectedAfter });
        continue;
      }
      const currentState = { status: current.status, price: Number(current.price) };
      if (currentState.status === expectedAfter.status && currentState.price === expectedAfter.price) {
        if (APPLY) {
          await client.query(
            `UPDATE coach_package_plans SET status = $2, price = $3 WHERE code = $1`,
            [snap.code, before.status, before.price],
          );
        }
        catalogRestorations.push({
          code: snap.code,
          action: APPLY ? 'RESTORED' : 'WOULD_RESTORE',
          before,
          current: currentState,
        });
      } else {
        catalogRestorations.push({
          code: snap.code,
          action: 'SKIPPED_OPERATOR_MODIFIED',
          before,
          expectedAfter,
          current: currentState,
        });
      }
    }
    if (APPLY) {
      await client.query(`DROP TABLE IF EXISTS metagym_ops.capi_fixture_catalog_snapshots`);
    }
  }

  const remainingBaselineUsers = (await client.query(
    `SELECT count(*)::int AS cnt
       FROM users
      WHERE id::text NOT LIKE 'c0ac2026-%' AND id::text NOT LIKE 'ca102026-%'`,
  )).rows[0].cnt;

  if (APPLY) {
    await client.query('COMMIT');
  } else {
    await client.query('ROLLBACK');
  }

  console.log(JSON.stringify({
    mode: APPLY ? 'COMMITTED' : 'DRY_RUN_ROLLED_BACK',
    deletedByTable: counts,
    catalogRestorations,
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
