import {
  dispatchNotification,
  formatVnDateTime,
  processPendingNotificationRetries,
} from './notification-dispatcher.js';
import { reconcileMembershipLifecycles } from '../modules/memberships/membership-lifecycle.js';
import { runSessionIncidentMaintenanceTick } from '../modules/coaching/session-incidents.service.js';

function parseDaysList(raw, fallback) {
  const source = typeof raw === 'string' && raw.trim().length > 0 ? raw : fallback;
  const parsed = source
    .split(',')
    .map((part) => Number.parseInt(part.trim(), 10))
    .filter((num) => Number.isInteger(num) && num >= 1 && num <= 60);
  return parsed.length ? [...new Set(parsed)].sort((a, b) => b - a) : [7, 3, 1];
}

export function parseSchedulerConfig(env = process.env) {
  return {
    enabled: env.ENABLE_NOTIFICATION_SCHEDULER !== 'false',
    intervalMs: Math.max(15_000, Number.parseInt(env.NOTIFICATION_SCHEDULER_INTERVAL_MS ?? '60000', 10) || 60_000),
    timeZone: env.APP_TIMEZONE?.trim() || 'Asia/Ho_Chi_Minh',
    gymExpiryReminderDays: parseDaysList(env.GYM_MEMBERSHIP_EXPIRY_REMINDER_DAYS, '7,3,1'),
    coachExpiryReminderDays: parseDaysList(env.COACH_PACKAGE_EXPIRY_REMINDER_DAYS, '7,3,1'),
  };
}

export function getZonedDateTimeParts(date = new Date(), timeZone = 'Asia/Ho_Chi_Minh') {
  const formatter = new Intl.DateTimeFormat('en-US', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  });
  const parts = Object.fromEntries(
    formatter
      .formatToParts(date)
      .filter(({ type }) => type !== 'literal')
      .map(({ type, value }) => [type, value]),
  );
  const hour = Number.parseInt(parts.hour, 10);
  const minute = Number.parseInt(parts.minute, 10);
  return {
    dateStr: `${parts.year}-${parts.month}-${parts.day}`,
    hhmm: `${parts.hour}:${parts.minute}`,
    minutesOfDay: hour * 60 + minute,
  };
}

function parseHhmmToMinutes(hhmm) {
  const match = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(String(hhmm ?? '').trim());
  if (!match) return null;
  return Number.parseInt(match[1], 10) * 60 + Number.parseInt(match[2], 10);
}

async function tryAcquireAdvisoryLock(database) {
  const res = await database.query(
    `SELECT pg_try_advisory_lock(hashtext('meta-gym-notification-scheduler')) AS locked`,
  );
  return res?.rows?.[0]?.locked === true;
}

export async function runNotificationSchedulerTick({
  database,
  realtime = null,
  fcm = null,
  imageStorage = null,
  now = new Date(),
  config = parseSchedulerConfig(),
} = {}) {
  if (!database?.query) return { skipped: true };
  const lockClient = typeof database.connect === 'function'
    ? await database.connect()
    : database;
  let acquired = false;
  try {
    acquired = await tryAcquireAdvisoryLock(lockClient);
  } catch (err) {
    lockClient.release?.(err);
    throw err;
  }
  if (!acquired) {
    lockClient.release?.();
    return { skipped: true, reason: 'LOCK_HELD' };
  }

  const stats = {
    gymExpirySent: 0,
    coachExpirySent: 0,
    ptRemindersSent: 0,
    dailyWorkoutSent: 0,
    dailyNutritionSent: 0,
    missedCallsSent: 0,
    retriesProcessed: 0,
    sessionIncidents: null,
  };

  try {
    const { dateStr, minutesOfDay } = getZonedDateTimeParts(now, config.timeZone);
    const nowIso = now instanceof Date ? now.toISOString() : new Date(now).toISOString();

    if (typeof database.connect === 'function') {
      await reconcileMembershipLifecycles(database, { realtime, fcm, bypassThrottle: true }).catch(() => {});
    }

    // 1. Gym Membership Expiring Soon milestones in configured timezone
    for (const daysLeft of config.gymExpiryReminderDays) {
      const res = await database.query(
        `SELECT m.id, m.member_id, m.end_date::text AS end_date,
                p.plan_name_snapshot AS plan_name
         FROM member_memberships m
         JOIN payments p ON p.id = m.source_payment_id
         JOIN users u ON u.id = m.member_id AND u.status = 'ACTIVE'
         WHERE m.status = 'ACTIVE'
           AND (m.end_date - $1::date) = $2::int
           AND NOT EXISTS (
             SELECT 1 FROM member_memberships next_m
             WHERE next_m.member_id = m.member_id AND next_m.status = 'SCHEDULED'
           )`,
        [dateStr, daysLeft],
      ).catch(() => ({ rows: [] }));

      for (const row of res.rows ?? []) {
        const sent = await dispatchNotification({
          database,
          realtime,
          fcm,
          userId: row.member_id,
          kind: 'MEMBERSHIP_EXPIRING',
          category: 'SYSTEM',
          subjectId: row.id,
          title: `Gói tập Gym còn ${daysLeft} ngày`,
          body: `Gói "${row.plan_name || 'Gói tập Gym'}" sẽ hết hạn vào ${row.end_date}. Gia hạn sớm để không gián đoạn tập luyện.`,
          actionRoute: '/member/features/membership',
          metadata: { membershipId: row.id, daysLeft, endDate: row.end_date },
          dedupeKey: `membership_expiring:${row.id}:d${daysLeft}`,
          highPriority: true,
        });
        if (sent) stats.gymExpirySent += 1;
      }
    }

    // 2. Coach Package Expiring Soon milestones (excluding frozen entitlements)
    for (const daysLeft of config.coachExpiryReminderDays) {
      const res = await database.query(
        `SELECT e.id, e.member_id, e.plan_name, e.ends_on::text AS ends_on, e.remaining_sessions
         FROM coach_entitlements e
         JOIN users u ON u.id = e.member_id AND u.status = 'ACTIVE'
         WHERE e.status = 'ACTIVE'
           AND e.frozen_at IS NULL
           AND (e.ends_on - $1::date) = $2::int`,
        [dateStr, daysLeft],
      ).catch(() => ({ rows: [] }));

      for (const row of res.rows ?? []) {
        const sent = await dispatchNotification({
          database,
          realtime,
          fcm,
          userId: row.member_id,
          kind: 'PACKAGE_EXPIRING',
          category: 'COACH',
          subjectId: row.id,
          title: `Gói Coach còn ${daysLeft} ngày`,
          body: `Gói "${row.plan_name || 'Gói Coach'}" (còn ${row.remaining_sessions} buổi) sẽ hết hạn vào ${row.ends_on}.`,
          actionRoute: '/member/features/my-coach',
          metadata: { entitlementId: row.id, daysLeft, endsOn: row.ends_on },
          dedupeKey: `package_expiring:${row.id}:d${daysLeft}`,
          highPriority: true,
        });
        if (sent) stats.coachExpirySent += 1;
      }
    }

    // 3. Upcoming PT Session Reminders (15 / 30 / 60 mins before starts_at)
    const bookingRes = await database.query(
      `SELECT b.id, b.member_id, b.coach_id, b.starts_at,
              m.full_name AS member_name, c.full_name AS coach_name,
              COALESCE(pm.pt_before_minutes, 30) AS member_pt_before,
              COALESCE(pc.pt_before_minutes, 30) AS coach_pt_before
       FROM coach_bookings b
       JOIN users m ON m.id = b.member_id AND m.status = 'ACTIVE'
       JOIN users c ON c.id = b.coach_id AND c.status = 'ACTIVE'
       LEFT JOIN user_notification_preferences pm ON pm.user_id = b.member_id
       LEFT JOIN user_notification_preferences pc ON pc.user_id = b.coach_id
       WHERE b.status = 'BOOKED'
         AND b.starts_at > $1::timestamptz
         AND b.starts_at <= $1::timestamptz + interval '65 minutes'`,
      [nowIso],
    ).catch(() => ({ rows: [] }));

    const nowMs = new Date(nowIso).getTime();
    for (const row of bookingRes.rows ?? []) {
      const startMs = new Date(row.starts_at).getTime();
      if (!Number.isFinite(startMs) || startMs <= nowMs) continue;
      const minsUntil = Math.ceil((startMs - nowMs) / 60_000);
      const timeLabel = formatVnDateTime(row.starts_at);

      for (const participant of [
        { userId: row.member_id, lead: Number(row.member_pt_before), isCoach: false, peer: `Coach ${row.coach_name}` },
        { userId: row.coach_id, lead: Number(row.coach_pt_before), isCoach: true, peer: row.member_name },
      ]) {
        if (!participant.lead || participant.lead <= 0 || minsUntil > participant.lead) continue;
        const baseRoute = participant.isCoach ? '/coach/features/sessions' : '/member/features/sessions';
        const sent = await dispatchNotification({
          database,
          realtime,
          fcm,
          userId: participant.userId,
          kind: 'PT_SESSION_REMINDER',
          category: 'COACH',
          subjectId: row.id,
          title: `Sắp đến buổi tập PT (${minsUntil} phút nữa)`,
          body: `Buổi tập lúc ${timeLabel} cùng ${participant.peer} sắp bắt đầu.`,
          actionRoute: `${baseRoute}?bookingId=${encodeURIComponent(row.id)}`,
          metadata: { bookingId: row.id, leadMinutes: participant.lead },
          dedupeKey: `pt_reminder:${row.id}:${participant.userId}:m${participant.lead}`,
          bypassPreferences: true,
          highPriority: true,
        });
        if (sent) stats.ptRemindersSent += 1;
      }
    }

    // 4. Daily Workout & Nutrition Reminders in Asia/Ho_Chi_Minh (only Members)
    const prefRes = await database.query(
      `SELECT u.id AS user_id,
              COALESCE(p.workout_reminders_enabled, true) AS workout_enabled,
              COALESCE(p.reminder_time, '17:30') AS reminder_time,
              COALESCE(p.nutrition_reminders_enabled, true) AS nutrition_enabled
       FROM users u
       LEFT JOIN user_notification_preferences p ON p.user_id = u.id
       WHERE u.role = 'MEMBER' AND u.status = 'ACTIVE'`,
    ).catch(() => ({ rows: [] }));

    const isLunchWindow = minutesOfDay >= 12 * 60 && minutesOfDay <= 12 * 60 + 15;
    const isDinnerWindow = minutesOfDay >= 18 * 60 + 30 && minutesOfDay <= 18 * 60 + 45;

    for (const user of prefRes.rows ?? []) {
      if (user.workout_enabled !== false) {
        const targetMinutes = parseHhmmToMinutes(user.reminder_time);
        if (targetMinutes !== null && minutesOfDay >= targetMinutes && minutesOfDay <= targetMinutes + 15) {
          const sent = await dispatchNotification({
            database,
            realtime,
            fcm,
            userId: user.user_id,
            kind: 'TRAINING_PLAN_UPDATED',
            category: 'TRAINING',
            title: 'Đến giờ tập luyện cùng Meta Gym',
            body: 'Khởi động nhẹ và bắt đầu buổi tập hôm nay để giữ vững nhịp độ.',
            actionRoute: '/member/features/training',
            metadata: { reminderDate: dateStr, type: 'DAILY_WORKOUT' },
            dedupeKey: `daily_workout:${user.user_id}:${dateStr}`,
            bypassPreferences: true,
          });
          if (sent) stats.dailyWorkoutSent += 1;
        }
      }

      if (user.nutrition_enabled !== false && (isLunchWindow || isDinnerWindow)) {
        const slot = isLunchWindow ? 'lunch' : 'dinner';
        const sent = await dispatchNotification({
          database,
          realtime,
          fcm,
          userId: user.user_id,
          kind: 'NUTRITION_UPDATED',
          category: 'TRAINING',
          title: isLunchWindow ? 'Nhắc dinh dưỡng bữa trưa' : 'Tổng kết dinh dưỡng buổi tối',
          body: isLunchWindow
            ? 'Đừng quên ghi lại bữa trưa và bổ sung đủ nước hôm nay.'
            : 'Kiểm tra lượng kcal và protein còn lại trong ngày.',
          actionRoute: '/member/features/nutrition',
          metadata: { reminderDate: dateStr, slot, type: 'DAILY_NUTRITION' },
          dedupeKey: `daily_nutrition:${user.user_id}:${dateStr}:${slot}`,
          bypassPreferences: true,
        });
        if (sent) stats.dailyNutritionSent += 1;
      }
    }

    // 5. Stale RINGING call timeout -> MISSED_CALL sweep
    const staleCalls = await database.query(
      `UPDATE call_logs c
       SET status = 'MISSED', ended_at = statement_timestamp()
       FROM users caller, users receiver
       WHERE c.status = 'RINGING'
         AND c.initiated_at <= $1::timestamptz - interval '45 seconds'
         AND caller.id = c.caller_id
         AND receiver.id = c.receiver_id
       RETURNING c.id, c.caller_id, c.receiver_id, c.call_type,
                 caller.full_name AS caller_name, receiver.role AS receiver_role`,
      [nowIso],
    ).catch(() => ({ rows: [] }));

    for (const call of staleCalls.rows ?? []) {
      const isCoachReceiver = call.receiver_role === 'COACH';
      const sent = await dispatchNotification({
        database,
        realtime,
        fcm,
        userId: call.receiver_id,
        kind: 'MISSED_CALL',
        category: 'MESSAGE',
        subjectId: call.id,
        title: 'Cuộc gọi nhỡ',
        body: call.caller_name
          ? `Bạn có một cuộc gọi nhỡ từ ${call.caller_name}.`
          : 'Bạn có một cuộc gọi nhỡ.',
        actionRoute: isCoachReceiver ? '/coach/features/calls' : '/member/features/calls',
        metadata: { callId: call.id, callerId: call.caller_id, callType: call.call_type },
        dedupeKey: `missed_call:${call.id}`,
        highPriority: true,
      });
      if (sent) stats.missedCallsSent += 1;
    }

    // 6. Session confirmation reminders (+30m/+12h), +24h review escalation,
    //    24h explanation expiry -> ADMIN_REVIEW, orphan evidence cleanup & 180d purge
    stats.sessionIncidents = await runSessionIncidentMaintenanceTick({
      database,
      realtime,
      fcm,
      imageStorage,
      now,
    }).catch(() => null);

    // 7. Retry pending failed transient FCM deliveries
    const retryResult = await processPendingNotificationRetries({ database, fcm });
    stats.retriesProcessed = retryResult.processed;

    return stats;
  } finally {
    try {
      await lockClient.query(
        `SELECT pg_advisory_unlock(hashtext('meta-gym-notification-scheduler'))`,
      );
      lockClient.release?.();
    } catch (err) {
      lockClient.release?.(err);
      throw err;
    }
  }
}

export function startNotificationScheduler({
  database,
  realtime = null,
  fcm = null,
  imageStorage = null,
  env = process.env,
} = {}) {
  const config = parseSchedulerConfig(env);
  if (!config.enabled) {
    return { stop() {} };
  }
  let stopped = false;
  let running = false;

  const runSafely = async () => {
    if (stopped || running) return;
    running = true;
    try {
      await runNotificationSchedulerTick({ database, realtime, fcm, imageStorage, config });
    } catch (err) {
      console.warn(`Notification scheduler tick error: ${err?.message ?? err}`);
    } finally {
      running = false;
    }
  };

  const initialTimer = setTimeout(() => { void runSafely(); }, 5000);
  initialTimer.unref?.();
  const interval = setInterval(() => { void runSafely(); }, config.intervalMs);
  interval.unref?.();

  return {
    stop() {
      stopped = true;
      clearTimeout(initialTimer);
      clearInterval(interval);
    },
  };
}
