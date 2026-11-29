import {
  createPostCommitNotificationCollector,
  dispatchNotification,
  formatNotificationRow,
} from '../../services/notification-dispatcher.js';

const reconciliationIntervalMs = 60_000;
const inFlightByDatabase = new WeakMap();
const lastRunByDatabase = new WeakMap();
const gymDateFormatter = new Intl.DateTimeFormat('en-US', {
  timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit',
});

function gymBusinessDate(timestamp) {
  const parts = Object.fromEntries(gymDateFormatter.formatToParts(new Date(timestamp))
    .filter(({ type }) => type !== 'literal')
    .map(({ type, value }) => [type, value]));
  return `${parts.year}-${parts.month}-${parts.day}`;
}

export function reconcileMembershipLifecycles(
  database,
  { realtime = null, fcm = null, bypassThrottle = false } = {},
) {
  if (typeof database.connect !== 'function') return undefined;
  const startedAt = Date.now();
  const businessDate = gymBusinessDate(startedAt);
  const lastRun = lastRunByDatabase.get(database);
  if (!bypassThrottle && lastRun && lastRun.businessDate === businessDate &&
      startedAt - lastRun.completedAt < reconciliationIntervalMs) return undefined;
  const current = inFlightByDatabase.get(database);
  if (current) {
    if (current.businessDate === businessDate) return current.promise;
    return current.promise.then(() => reconcileMembershipLifecycles(database, { realtime, fcm, bypassThrottle }));
  }
  const reconciliation = runReconciliation(database, businessDate, { realtime, fcm })
    .then(() => { lastRunByDatabase.set(database, {
      businessDate, completedAt: Date.now(),
    }); })
    .finally(() => { inFlightByDatabase.delete(database); });
  inFlightByDatabase.set(database, { businessDate, promise: reconciliation });
  return reconciliation;
}

async function runReconciliation(database, businessDate, { realtime = null, fcm = null } = {}) {
  const client = await database.connect();
  const collector = createPostCommitNotificationCollector();
  try {
    await client.query('BEGIN');
    await client.query(`SELECT pg_advisory_xact_lock(hashtext('meta-gym-membership-lifecycle'))`);

    const { rows: [maxNotifBefore] } = await client.query(
      'SELECT COALESCE(MAX(id), 0) AS max_id FROM coach_notifications',
    ).catch(() => ({ rows: [{ max_id: 0 }] }));
    const maxBeforeId = Number(maxNotifBefore?.max_id ?? 0);

    const expiredActiveGym = await client.query(
      `UPDATE member_memberships SET status = 'EXPIRED', expired_at = now()
       WHERE status = 'ACTIVE' AND end_date < $1::date
       RETURNING id, member_id, end_date::text AS end_date,
                 (SELECT plan_name_snapshot FROM payments WHERE id = source_payment_id) AS plan_name`,
      [businessDate],
    );
    const expiredScheduledGym = await client.query(
      `UPDATE member_memberships SET status = 'EXPIRED',
       activated_at = start_date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh',
       expired_at = now()
       WHERE status = 'SCHEDULED' AND end_date < $1::date
       RETURNING id, member_id, end_date::text AS end_date,
                 (SELECT plan_name_snapshot FROM payments WHERE id = source_payment_id) AS plan_name`,
      [businessDate],
    );
    const activatedScheduledGym = await client.query(
      `UPDATE member_memberships SET status = 'ACTIVE', activated_at = now()
       WHERE status = 'SCHEDULED' AND start_date <= $1::date
       AND end_date >= $1::date
       RETURNING id, member_id, start_date::text AS start_date, end_date::text AS end_date,
                 (SELECT plan_name_snapshot FROM payments WHERE id = source_payment_id) AS plan_name`,
      [businessDate],
    );

    for (const m of [...expiredActiveGym.rows, ...expiredScheduledGym.rows]) {
      await dispatchNotification({
        database: client,
        client,
        collector,
        userId: m.member_id,
        kind: 'MEMBERSHIP_EXPIRED',
        category: 'SYSTEM',
        subjectId: m.id,
        title: 'Gói tập Gym đã hết hạn',
        body: `Gói "${m.plan_name || 'Gói tập Gym'}" đã hết hạn sau ngày ${m.end_date}. Gia hạn để tiếp tục tập luyện.`,
        actionRoute: '/member/features/membership',
        metadata: { membershipId: m.id, endDate: m.end_date, status: 'EXPIRED' },
        dedupeKey: `gym_expired:${m.id}:${m.end_date}`,
        highPriority: true,
      });
    }
    for (const m of activatedScheduledGym.rows) {
      await dispatchNotification({
        database: client,
        client,
        collector,
        userId: m.member_id,
        kind: 'MEMBERSHIP_ACTIVE',
        category: 'SYSTEM',
        subjectId: m.id,
        title: 'Gói tập Gym đã kích hoạt',
        body: `Gói "${m.plan_name || 'Gói tập Gym'}" đã bắt đầu hiệu lực từ hôm nay đến ${m.end_date}.`,
        actionRoute: '/member/features/membership',
        metadata: { membershipId: m.id, startDate: m.start_date, endDate: m.end_date, status: 'ACTIVE' },
        dedupeKey: `gym_activated:${m.id}:${m.start_date}`,
        highPriority: true,
      });
    }

    const paused = await client.query(
      `UPDATE coach_relationships r SET status = 'PAUSED', paused_at = now(),
       pause_reason = 'MEMBERSHIP_EXPIRED'
       WHERE r.status = 'ACTIVE'
       AND EXISTS (
         SELECT 1 FROM member_memberships owned WHERE owned.member_id = r.member_id
       ) AND NOT EXISTS (
         SELECT 1 FROM member_memberships m WHERE m.member_id = r.member_id
         AND m.status = 'ACTIVE' AND m.start_date <= $1::date
         AND m.end_date >= $1::date
       ) RETURNING r.id`, [businessDate],
    );
    if (paused.rows.length) {
      await client.query(
        `UPDATE training_sessions SET status = 'CANCELLED', cancelled_at = now(),
         cancellation_reason = 'Gói tập của Member đã hết hạn'
         WHERE relationship_id = ANY($1::uuid[]) AND status = 'SCHEDULED'
         AND scheduled_start_at > now()`,
        [paused.rows.map((row) => row.id)],
      );
    }
    // Only auto-resume MEMBERSHIP_EXPIRED relationships (NEVER COACH_LOCKED or MEMBER_LOCKED)
    await client.query(
      `UPDATE coach_relationships r SET status = 'ACTIVE', paused_at = NULL,
       pause_reason = NULL
       WHERE r.status = 'PAUSED' AND r.pause_reason = 'MEMBERSHIP_EXPIRED'
       AND EXISTS (
         SELECT 1 FROM users m WHERE m.id = r.member_id AND m.status = 'ACTIVE'
       )
       AND EXISTS (
         SELECT 1 FROM users c WHERE c.id = r.coach_id AND c.status = 'ACTIVE'
       )
       AND EXISTS (
         SELECT 1 FROM member_memberships m WHERE m.member_id = r.member_id
         AND m.status = 'ACTIVE' AND m.start_date <= $1::date
         AND m.end_date >= $1::date
       )`, [businessDate],
    );
    // T2 §2 D1 edge case: if Member under COACH_LOCKED now has ACTIVE Gym today,
    // start freezing their un-frozen ACTIVE entitlement and OPEN incident.
    await client.query(
      `WITH newly_frozen AS (
         UPDATE coach_entitlements e
         SET frozen_at = statement_timestamp()
         FROM coach_relationships r
         JOIN coach_lock_incidents i ON i.relationship_id = r.id AND i.status = 'OPEN'
         WHERE e.relationship_id = r.id
           AND e.status = 'ACTIVE'
           AND e.frozen_at IS NULL
           AND r.status = 'PAUSED'
           AND r.pause_reason = 'COACH_LOCKED'
           AND i.frozen_started_at IS NULL
           AND EXISTS (
             SELECT 1 FROM member_memberships m
             WHERE m.member_id = r.member_id AND m.status = 'ACTIVE'
               AND m.start_date <= $1::date AND m.end_date >= $1::date
           )
         RETURNING i.id AS incident_id, e.frozen_at
       )
       UPDATE coach_lock_incidents i
       SET frozen_started_at = nf.frozen_at
       FROM newly_frozen nf
       WHERE i.id = nf.incident_id AND i.frozen_started_at IS NULL`,
      [businessDate],
    );
    // Never touch or expire frozen coach entitlements (frozen_at IS NULL required)
    await client.query(
      `SELECT r.id FROM coach_relationships r JOIN coach_entitlements e ON e.relationship_id = r.id
       WHERE e.status = 'ACTIVE' AND e.frozen_at IS NULL AND e.ends_on < $1::date
       ORDER BY r.id FOR UPDATE OF r`, [businessDate],
    );
    await client.query(
      `UPDATE coach_entitlements
       SET grace_days_added = 7,
           ends_on = original_ends_on + frozen_days_total + 7
       WHERE status = 'ACTIVE'
         AND frozen_at IS NULL
         AND grace_days_added = 0
         AND remaining_sessions > 0
         AND original_ends_on + frozen_days_total < $1::date`, [businessDate],
    );
    await client.query(
      `WITH expired AS (
         UPDATE coach_entitlements
         SET status = 'ENDED', ended_at = statement_timestamp(), close_reason = 'EXPIRED'
         WHERE status = 'ACTIVE' AND frozen_at IS NULL AND ends_on < $1::date
         RETURNING relationship_id, ends_on
       ), activated AS (
         UPDATE coach_entitlements e SET status = CASE
             WHEN expired.ends_on + e.duration_days + 7 < $1::date THEN 'ENDED' ELSE 'ACTIVE' END,
           starts_on = expired.ends_on + 1,
           original_ends_on = expired.ends_on + e.duration_days,
           grace_days_added = CASE WHEN expired.ends_on + e.duration_days < $1::date THEN 7 ELSE 0 END,
           ends_on = expired.ends_on + e.duration_days
             + CASE WHEN expired.ends_on + e.duration_days < $1::date THEN 7 ELSE 0 END,
           ended_at = CASE WHEN expired.ends_on + e.duration_days + 7 < $1::date
                           THEN statement_timestamp() END,
           close_reason = CASE WHEN expired.ends_on + e.duration_days + 7 < $1::date
                               THEN 'EXPIRED' END
         FROM expired WHERE e.relationship_id = expired.relationship_id AND e.status = 'QUEUED'
         RETURNING e.relationship_id, e.status
       )
       UPDATE coach_relationships r SET status = 'ENDED', ended_at = statement_timestamp(),
         ended_by = r.coach_id, end_reason = 'Gói Coach đã hết hạn'
       FROM expired WHERE r.id = expired.relationship_id AND r.status IN ('ACTIVE', 'PAUSED')
         AND NOT EXISTS (SELECT 1 FROM activated a WHERE a.relationship_id = r.id AND a.status = 'ACTIVE')`,
      [businessDate],
    );
    // D5: Auto-escalate overdue 72h early-termination requests to DISPUTED
    await client.query(
      `WITH escalated AS (
         UPDATE coach_termination_requests
         SET status = 'DISPUTED',
             disputed_at = response_deadline_at,
             escalation_reason = 'TIMEOUT_72H'
         WHERE status = 'PENDING_COUNTERPARTY'
           AND response_deadline_at <= statement_timestamp()
         RETURNING id, requested_by_user_id, counterparty_user_id
       )
       INSERT INTO coach_notifications (user_id, kind, subject_id)
       SELECT recipient.user_id, 'TERMINATION_DISPUTED', escalated.id
       FROM escalated
       CROSS JOIN LATERAL (
         VALUES (escalated.requested_by_user_id), (escalated.counterparty_user_id)
       ) AS recipient(user_id)`,
    );

    const emittedRows = await client.query(
      `SELECT * FROM coach_notifications
       WHERE id > $1 AND kind IN ('PACKAGE_EXTENDED', 'PACKAGE_ACTIVE', 'PACKAGE_ENDED', 'TERMINATION_DISPUTED')
       ORDER BY id ASC`,
      [maxBeforeId],
    ).catch(() => ({ rows: [] }));

    for (const row of emittedRows.rows) {
      const actionRoute = '/member/features/my-coach';
      if (!row.action_route) {
        await client.query(
          `UPDATE coach_notifications SET action_route = $2 WHERE id = $1`,
          [row.id, actionRoute],
        ).catch(() => {});
      }
      collector.add({
        userId: row.user_id,
        notification: formatNotificationRow({ ...row, action_route: row.action_route ?? actionRoute }),
        highPriority: true,
      });
    }

    await client.query('COMMIT');
    if (collector.size > 0 && (realtime || fcm)) {
      void collector.flush({ database, realtime, fcm }).catch(() => {});
    }
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}
