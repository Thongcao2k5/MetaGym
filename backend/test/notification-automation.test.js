import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import test from 'node:test';

import { classifyFcmError, createFcmFromEnv } from '../src/config/fcm.js';
import { createNotificationsRouter } from '../src/routes/notifications.routes.js';
import {
  createPostCommitNotificationCollector,
  deliverPushAndRealtime,
  dispatchNotification,
  processPendingNotificationRetries,
} from '../src/services/notification-dispatcher.js';
import {
  getZonedDateTimeParts,
  runNotificationSchedulerTick,
} from '../src/services/notification-scheduler.js';

const { privateKey } = generateKeyPairSync('rsa', {
  modulusLength: 2048,
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  publicKeyEncoding: { type: 'spki', format: 'pem' },
});

function createFcmHarness(fetchHandler, options = {}) {
  return createFcmFromEnv(
    {
      FCM_PROJECT_ID: 'metagym-prod',
      FCM_CLIENT_EMAIL: 'fcm@metagym-prod.iam.gserviceaccount.com',
      FCM_PRIVATE_KEY: privateKey.replaceAll('\n', '\\n'),
    },
    fetchHandler,
    { retryDelayMs: 0, ...options },
  );
}

test('classifyFcmError distinguishes permanent token errors from payload and permission errors', () => {
  const unregistered = classifyFcmError(404, {
    error: {
      status: 'NOT_FOUND',
      message: 'Requested entity was not found.',
      details: [{ '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode: 'UNREGISTERED' }],
    },
  });
  assert.equal(unregistered.permanentTokenInvalid, true);
  assert.equal(unregistered.retryable, false);

  const payloadError = classifyFcmError(400, {
    error: {
      status: 'INVALID_ARGUMENT',
      message: 'Invalid JSON payload received.',
    },
  });
  assert.equal(payloadError.category, 'PAYLOAD_ERROR');
  assert.equal(payloadError.permanentTokenInvalid, false);
  assert.equal(payloadError.retryable, false);

  const tokenArgError = classifyFcmError(400, {
    error: {
      status: 'INVALID_ARGUMENT',
      message: 'The registration token is not a valid FCM registration token',
    },
  });
  assert.equal(tokenArgError.permanentTokenInvalid, true);

  const permissionError = classifyFcmError(403, {
    error: {
      status: 'PERMISSION_DENIED',
      details: [{ errorCode: 'SENDER_ID_MISMATCH' }],
    },
  });
  assert.equal(permissionError.category, 'CONFIG_OR_PERMISSION');
  assert.equal(permissionError.permanentTokenInvalid, false);
  assert.equal(permissionError.retryable, false);

  const transient = classifyFcmError(503, {
    error: { status: 'UNAVAILABLE', message: 'Backend Error' },
  });
  assert.equal(transient.category, 'TRANSIENT');
  assert.equal(transient.permanentTokenInvalid, false);
  assert.equal(transient.retryable, true);
});

test('FCM sendToTokens refreshes OAuth token on 401 and classifies transient vs payload vs invalid tokens', async () => {
  let oauthCalls = 0;
  let sendAttempts = 0;
  const fcm = createFcmHarness(async (url, init) => {
    if (String(url).includes('oauth2.googleapis.com')) {
      oauthCalls += 1;
      return new Response(
        JSON.stringify({ access_token: `oauth-${oauthCalls}`, expires_in: 3600 }),
        { status: 200 },
      );
    }
    sendAttempts += 1;
    const payload = JSON.parse(init.body);
    const token = payload.message.token;
    if (token === 'tok-refresh') {
      if (init.headers.authorization === 'Bearer oauth-1') {
        return new Response(
          JSON.stringify({ error: { status: 'UNAUTHENTICATED', message: 'Expired token' } }),
          { status: 401 },
        );
      }
      return new Response(JSON.stringify({ name: 'projects/metagym-prod/messages/1' }), { status: 200 });
    }
    if (token === 'tok-payload-fail') {
      return new Response(
        JSON.stringify({ error: { status: 'INVALID_ARGUMENT', message: 'Invalid JSON payload' } }),
        { status: 400 },
      );
    }
    if (token === 'tok-transient') {
      return new Response(
        JSON.stringify({ error: { status: 'UNAVAILABLE', message: 'Try again later' } }),
        { status: 503 },
      );
    }
    return new Response(
      JSON.stringify({
        error: {
          status: 'NOT_FOUND',
          details: [{ errorCode: 'UNREGISTERED' }],
        },
      }),
      { status: 404 },
    );
  }, { maxAttempts: 2 });

  const result = await fcm.sendToTokens(
    ['tok-refresh', 'tok-payload-fail', 'tok-transient', 'tok-dead'],
    { title: 'Ping', body: 'Body', data: { id: '12' } },
  );

  assert.equal(oauthCalls, 2);
  assert.equal(result.sent, 1);
  assert.equal(result.failed, 3);
  assert.deepEqual(result.invalidTokens, ['tok-dead']);
  assert.deepEqual(result.retryableTokens, ['tok-transient']);
  assert.ok(sendAttempts >= 5);
});

test('dispatchNotification deduplicates via dedupeKey and prevents duplicate realtime/FCM emission', async () => {
  const seenDedupeKeys = new Set();
  const realtimeEvents = [];
  const fcmBatches = [];
  let seq = 1;

  const database = {
    async query(sql, params) {
      if (sql.includes('INSERT INTO coach_notifications')) {
        const dedupeKey = params[8];
        if (seenDedupeKeys.has(dedupeKey)) {
          return { rows: [] };
        }
        seenDedupeKeys.add(dedupeKey);
        return {
          rows: [{
            id: seq++,
            user_id: params[0],
            kind: params[1],
            category: params[2],
            subject_id: params[3],
            title: params[4],
            body: params[5],
            action_route: params[6],
            metadata: JSON.parse(params[7]),
            event_at: '2026-11-30T10:00:00Z',
            read_at: null,
          }],
        };
      }
      if (sql.includes('FROM user_notification_preferences')) return { rows: [] };
      if (sql.includes('FROM user_device_tokens')) return { rows: [{ token: 'fcm-1' }] };
      if (sql.includes('INSERT INTO notification_delivery_logs')) return { rows: [] };
      throw new Error(`Unexpected SQL: ${sql}`);
    },
  };
  const realtime = { publish: async (u, ev, data) => realtimeEvents.push({ u, ev, data }) };
  const fcm = {
    sendToTokens: async (tokens, payload) => {
      fcmBatches.push({ tokens, payload });
      return { sent: tokens.length, failed: 0, invalidTokens: [], retryableTokens: [], errors: [] };
    },
  };

  const first = await dispatchNotification({
    database,
    realtime,
    fcm,
    userId: 'user-1',
    kind: 'PAYMENT_SUCCESS',
    subjectId: 'pay-1',
    title: 'Thanh toán thành công',
    body: 'Giao dịch đã hoàn tất.',
    actionRoute: '/member/features/payments?paymentId=pay-1',
    metadata: { paymentId: 'pay-1' },
    dedupeKey: 'payment_success:pay-1',
  });
  const second = await dispatchNotification({
    database,
    realtime,
    fcm,
    userId: 'user-1',
    kind: 'PAYMENT_SUCCESS',
    subjectId: 'pay-1',
    title: 'Thanh toán thành công',
    body: 'Giao dịch đã hoàn tất.',
    actionRoute: '/member/features/payments?paymentId=pay-1',
    metadata: { paymentId: 'pay-1' },
    dedupeKey: 'payment_success:pay-1',
  });

  assert.ok(first);
  assert.equal(second, null);
  assert.equal(realtimeEvents.length, 1);
  assert.equal(fcmBatches.length, 1);
});

test('createPostCommitNotificationCollector emits nothing until flush() after COMMIT', async () => {
  const realtimeEvents = [];
  const fcmCalls = [];
  const collector = createPostCommitNotificationCollector();
  const mockClient = {
    async query(sql, params) {
      if (sql.includes('INSERT INTO coach_notifications')) {
        return {
          rows: [{
            id: 501,
            user_id: params[0],
            kind: params[1],
            category: params[2],
            subject_id: params[3],
            title: params[4],
            body: params[5],
            action_route: params[6],
            metadata: JSON.parse(params[7]),
            event_at: '2026-11-30T10:00:00Z',
            read_at: null,
          }],
        };
      }
      return { rows: [] };
    },
  };
  const database = {
    async query(sql) {
      if (sql.includes('FROM user_notification_preferences')) return { rows: [] };
      if (sql.includes('FROM user_device_tokens')) return { rows: [{ token: 'fcm-u1' }] };
      if (sql.includes('INSERT INTO notification_delivery_logs')) return { rows: [] };
      return { rows: [] };
    },
  };
  const realtime = { publish: async (u, ev, p) => realtimeEvents.push({ u, ev, p }) };
  const fcm = {
    sendToTokens: async (tokens, payload) => {
      fcmCalls.push({ tokens, payload });
      return { sent: 1, failed: 0, invalidTokens: [], retryableTokens: [], errors: [] };
    },
  };

  await dispatchNotification({
    database,
    client: mockClient,
    collector,
    realtime,
    fcm,
    userId: 'user-1',
    kind: 'BOOKED',
    subjectId: 'book-1',
  });

  // Before COMMIT / rollback case: flush() not called
  assert.equal(collector.size, 1);
  assert.equal(realtimeEvents.length, 0);
  assert.equal(fcmCalls.length, 0);

  // After COMMIT:
  await collector.flush({ database, realtime, fcm });
  assert.equal(collector.size, 0);
  assert.equal(realtimeEvents.length, 1);
  assert.equal(fcmCalls.length, 1);
});

test('deliverPushAndRealtime logs transient retry queue and processPendingNotificationRetries resolves SENT and FAILED', async () => {
  const logs = [];
  const database = {
    async query(sql, params) {
      if (sql.includes('FROM user_device_tokens')) return { rows: [{ token: 'tok-1' }] };
      if (sql.includes('INSERT INTO notification_delivery_logs')) {
        logs.push({
          id: logs.length + 1,
          notificationId: params[0],
          userId: params[1],
          status: params[3],
          attemptCount: params[4],
          maxAttempts: params[5],
          payload: JSON.parse(params[9]),
        });
        return { rows: [] };
      }
      if (sql.includes('FROM notification_delivery_logs') && sql.includes('SELECT')) {
        return {
          rows: logs.filter((l) => l.status === 'RETRYING').map((l) => ({
            id: l.id,
            notificationId: l.notificationId,
            userId: l.userId,
            attemptCount: l.attemptCount,
            maxAttempts: l.maxAttempts,
            payload: l.payload,
          })),
        };
      }
      if (sql.includes('UPDATE notification_delivery_logs')) {
        const log = logs.find((l) => l.id === params[0]);
        if (log) {
          log.attemptCount = params[1];
          log.status = sql.includes("SET status = 'SENT'")
            ? 'SENT'
            : (sql.includes("SET status = 'RETRYING'") ? 'RETRYING' : 'FAILED');
        }
        return { rows: [] };
      }
      return { rows: [] };
    },
  };

  await deliverPushAndRealtime({
    database,
    realtime: { publish: async () => {} },
    fcm: {
      sendToTokens: async () => ({
        sent: 0,
        failed: 1,
        invalidTokens: [],
        retryableTokens: ['tok-1'],
        errors: [{ errorCode: 'UNAVAILABLE', message: '503' }],
      }),
    },
    userId: 'user-1',
    notification: { id: '77', kind: 'BOOKED', category: 'COACH', title: 'PT', body: 'OK' },
  });

  assert.equal(logs.length, 1);
  assert.equal(logs[0].status, 'RETRYING');

  // Second retry still fails transients -> moves to RETRYING (attempt 2 < 3)
  await processPendingNotificationRetries({
    database,
    fcm: {
      sendToTokens: async () => ({
        sent: 0,
        failed: 1,
        invalidTokens: [],
        retryableTokens: ['tok-1'],
        errors: [{ errorCode: 'UNAVAILABLE', message: '503' }],
      }),
    },
  });
  assert.equal(logs[0].status, 'RETRYING');
  assert.equal(logs[0].attemptCount, 2);

  // Third retry succeeds -> SENT
  const finalRetry = await processPendingNotificationRetries({
    database,
    fcm: {
      sendToTokens: async () => ({
        sent: 1,
        failed: 0,
        invalidTokens: [],
        retryableTokens: [],
        errors: [],
      }),
    },
  });
  assert.equal(finalRetry.sent, 1);
  assert.equal(logs[0].status, 'SENT');
  assert.equal(logs[0].attemptCount, 3);
});

test('notification REST routes enforce ownership isolation and clear previous device_label on user switch', async () => {
  const tokenStore = new Map([
    ['shared-fcm-token', { user_id: 'user-a', platform: 'ANDROID', device_label: 'Phone of User A' }],
  ]);
  const database = {
    async query(sql, params) {
      if (sql.includes('UPDATE coach_notifications') && sql.includes('WHERE id = $1 AND user_id = $2')) {
        // User B trying to mark User A's notification 999 read -> 0 rows
        return { rows: [] };
      }
      if (sql.includes('INSERT INTO user_device_tokens')) {
        const [, userId, token, platform, deviceLabel] = params;
        const existing = tokenStore.get(token);
        const resolvedLabel = existing && existing.user_id === userId
          ? (deviceLabel ?? existing.device_label)
          : deviceLabel;
        tokenStore.set(token, { user_id: userId, platform, device_label: resolvedLabel });
        return { rows: [{ id: params[0], platform, isActive: true }] };
      }
      throw new Error(`Unexpected SQL: ${sql}`);
    },
  };

  const router = createNotificationsRouter({ database, jwtSecret: 'test-secret' });
  const patchRead = router.stack.find((l) => l.route?.path === '/notifications/:id/read' && l.route.methods.patch).route.stack[0].handle;
  const registerToken = router.stack.find((l) => l.route?.path === '/notifications/device-tokens' && l.route.methods.post).route.stack[0].handle;

  let readStatus = 200;
  let readBody = null;
  await patchRead(
    { params: { id: '999' }, authUser: { id: 'user-b', role: 'MEMBER' } },
    { status(c) { readStatus = c; return this; }, json(b) { readBody = b; } },
  );
  assert.equal(readStatus, 404);
  assert.equal(readBody.error.code, 'NOT_FOUND');

  let tokenStatus = 200;
  await registerToken(
    {
      body: { token: 'shared-fcm-token', platform: 'ANDROID' },
      authUser: { id: 'user-b', role: 'MEMBER' },
    },
    { status(c) { tokenStatus = c; return this; }, json() {} },
  );
  assert.equal(tokenStatus, 201);
  assert.equal(tokenStore.get('shared-fcm-token').user_id, 'user-b');
  assert.equal(tokenStore.get('shared-fcm-token').device_label, null);
});

test('runNotificationSchedulerTick triggers Asia/Ho_Chi_Minh expiry milestones, PT reminders, daily reminders, and stale RINGING sweep', async () => {
  const vnLunchParts = getZonedDateTimeParts(new Date('2026-11-30T05:05:00.000Z'), 'Asia/Ho_Chi_Minh');
  assert.equal(vnLunchParts.dateStr, '2026-11-30');
  assert.equal(vnLunchParts.hhmm, '12:05');

  const dispatched = [];
  const seenDedupe = new Set();
  const makeDb = (bookings) => ({
    async query(sql, params) {
      if (sql.includes('pg_try_advisory_lock')) return { rows: [{ locked: true }] };
      if (sql.includes('pg_advisory_unlock')) return { rows: [] };
      if (sql.includes('FROM member_memberships m')) {
        if (params[1] === 3) {
          return { rows: [{ id: 'mem-1', member_id: 'u-member-1', end_date: '2026-12-03', plan_name: 'Meta Pro' }] };
        }
        return { rows: [] };
      }
      if (sql.includes('FROM coach_entitlements e')) {
        if (params[1] === 3) {
          return { rows: [{ id: 'ent-1', member_id: 'u-member-1', plan_name: 'PT 12', ends_on: '2026-12-03', remaining_sessions: 4 }] };
        }
        return { rows: [] };
      }
      if (sql.includes('FROM coach_bookings b')) {
        return { rows: bookings };
      }
      if (sql.includes('LEFT JOIN user_notification_preferences p ON p.user_id = u.id')) {
        return {
          rows: [{
            user_id: 'u-member-1',
            workout_enabled: true,
            reminder_time: '17:30',
            nutrition_enabled: true,
          }],
        };
      }
      if (sql.includes('UPDATE call_logs c')) {
        return {
          rows: [{
            id: 'call-9',
            caller_id: 'u-coach-1',
            receiver_id: 'u-member-1',
            call_type: 'VIDEO',
            caller_name: 'Coach Minh Anh',
            receiver_role: 'MEMBER',
          }],
        };
      }
      if (sql.includes('INSERT INTO coach_notifications')) {
        const dedupeKey = params[8];
        if (seenDedupe.has(dedupeKey)) return { rows: [] };
        seenDedupe.add(dedupeKey);
        const row = {
          id: dispatched.length + 1,
          user_id: params[0],
          kind: params[1],
          category: params[2],
          subject_id: params[3],
          title: params[4],
          body: params[5],
          action_route: params[6],
          metadata: JSON.parse(params[7]),
          event_at: '2026-11-30T05:05:00.000Z',
          read_at: null,
        };
        dispatched.push({ dedupeKey, row });
        return { rows: [row] };
      }
      if (sql.includes('FROM user_notification_preferences')) return { rows: [] };
      if (sql.includes('FROM user_device_tokens')) return { rows: [] };
      if (sql.includes('FROM notification_delivery_logs')) return { rows: [] };
      return { rows: [] };
    },
  });

  const lunchDb = makeDb([
    {
      id: 'book-1',
      member_id: 'u-member-1',
      coach_id: 'u-coach-1',
      starts_at: '2026-11-30T05:25:00.000Z', // 20 mins after 05:05Z
      member_name: 'Quân',
      coach_name: 'Minh Anh',
      member_pt_before: 30,
      coach_pt_before: 0, // Coach disabled PT reminder
    },
  ]);

  const lunchStats = await runNotificationSchedulerTick({
    database: lunchDb,
    now: new Date('2026-11-30T05:05:00.000Z'),
  });
  assert.equal(lunchStats.gymExpirySent, 1);
  assert.equal(lunchStats.coachExpirySent, 1);
  assert.equal(lunchStats.ptRemindersSent, 1); // only member, coach lead=0 skipped
  assert.equal(lunchStats.dailyNutritionSent, 1);
  assert.equal(lunchStats.dailyWorkoutSent, 0);
  assert.equal(lunchStats.missedCallsSent, 1);

  const kinds = dispatched.map((d) => d.row.kind);
  assert.deepEqual(kinds, [
    'MEMBERSHIP_EXPIRING',
    'PACKAGE_EXPIRING',
    'PT_SESSION_REMINDER',
    'NUTRITION_UPDATED',
    'MISSED_CALL',
  ]);
  assert.equal(dispatched[2].row.user_id, 'u-member-1');
  assert.equal(dispatched[2].row.action_route, '/member/features/sessions?bookingId=book-1');

  // Running at 17:35 VN triggers daily workout reminder
  const eveningStats = await runNotificationSchedulerTick({
    database: lunchDb,
    now: new Date('2026-11-30T10:35:00.000Z'),
  });
  assert.equal(eveningStats.dailyWorkoutSent, 1);
});

test('retry excludes tokens moved to another account or deactivated since the original send', async () => {
  const log = { id: 'retry-1', userId: 'user-a', attemptCount: 1, maxAttempts: 3,
    payload: { tokens: ['moved-token', 'inactive-token'], data: { kind: 'NEW_MESSAGE' } } };
  let sends = 0;
  let validated = false;
  const database = { async query(sql, params) {
    if (sql.includes('FROM notification_delivery_logs')) return { rows: [log] };
    if (sql.includes('FROM user_device_tokens')) {
      assert.equal(params[0], 'user-a');
      assert.deepEqual(params[1], ['moved-token', 'inactive-token']);
      assert.match(sql, /d\.is_active = true/);
      validated = true;
      return { rows: [] };
    }
    return { rows: [] };
  } };
  await processPendingNotificationRetries({ database, fcm: { async sendToTokens() {
    sends += 1; return { sent: 1 };
  } } });
  assert.equal(validated, true);
  assert.equal(sends, 0);
});

test('scheduler acquires and releases its session lock on one reserved connection', async () => {
  const events = [];
  const lockClient = { async query(sql) {
    if (sql.includes('pg_try_advisory_lock')) { events.push('lock'); return { rows: [{ locked: true }] }; }
    if (sql.includes('pg_advisory_unlock')) { events.push('unlock'); return { rows: [{ pg_advisory_unlock: true }] }; }
    return { rows: [] };
  }, release() { events.push('release'); } };
  const database = {
    async connect() { return lockClient; },
    async query(sql) {
      assert.equal(sql.includes('advisory'), false, 'Pool must not acquire or release session locks');
      return { rows: [] };
    },
  };
  await runNotificationSchedulerTick({ database });
  assert.equal(events[0], 'lock');
  assert.deepEqual(events.slice(-2), ['unlock', 'release']);
});

test('scheduler releases a connection and skips work when another session holds the lock', async () => {
  let released = false;
  const result = await runNotificationSchedulerTick({ database: {
    async connect() { return { query: async () => ({ rows: [{ locked: false }] }), release() { released = true; } }; },
    async query() { throw new Error('Scheduler work must not run'); },
  } });
  assert.equal(result.reason, 'LOCK_HELD');
  assert.equal(released, true);
});

test('retry respects a notification category disabled after the original send', async () => {
  let skipped = false;
  let sent = false;
  await processPendingNotificationRetries({ database: { async query(sql) {
    if (sql.includes('FROM notification_delivery_logs')) return { rows: [{ id: 'retry-muted', userId: 'user-a', payload: { tokens: ['token-a'], data: { kind: 'NEW_MESSAGE', category: 'MESSAGE' } } }] };
    if (sql.includes('FROM user_device_tokens')) return { rows: [{ token: 'token-a' }] };
    if (sql.includes('FROM user_notification_preferences')) return { rows: [{ user_id: 'user-a', messagesEnabled: false }] };
    if (sql.includes("status = 'SKIPPED'")) skipped = true;
    return { rows: [] };
  } }, fcm: { async sendToTokens() { sent = true; return { sent: 1 }; } } });
  assert.equal(sent, false);
  assert.equal(skipped, true);
});

test('dispatchNotification uses ON CONFLICT DO NOTHING so legacy uq_coach_expiry_reminder duplicates skip cleanly', async () => {
  const queries = [];
  const res = await dispatchNotification({
    database: {
      async query(sql) {
        queries.push(sql);
        if (sql.includes('INSERT INTO coach_notifications')) {
          return { rows: [] };
        }
        return { rows: [] };
      },
    },
    userId: 'u-member-1',
    kind: 'PACKAGE_EXPIRING',
    category: 'COACH',
    subjectId: 'ent-1',
    dedupeKey: 'package_expiring:ent-1:d3',
  });
  assert.equal(res, null);
  const insertSql = queries.find((q) => q.includes('INSERT INTO coach_notifications'));
  assert.ok(insertSql, 'expected INSERT into coach_notifications');
  assert.match(insertSql, /ON CONFLICT DO NOTHING/);
  assert.doesNotMatch(insertSql, /ON CONFLICT \(dedupe_key\)/);
});
