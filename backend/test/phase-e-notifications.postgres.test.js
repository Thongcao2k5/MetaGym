import assert from 'node:assert/strict';
import { generateKeyPairSync, randomUUID } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

import { createFcmFromEnv } from '../src/config/fcm.js';
import {
  deliverPushAndRealtime,
  processPendingNotificationRetries,
} from '../src/services/notification-dispatcher.js';
import { saveWeeklyDraft } from '../src/modules/training/weekly-plan-draft.service.js';
import { publishWeeklyDraft } from '../src/modules/training/weekly-plan-publish.service.js';
import { getAdjacentWeekStart, resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const { privateKey } = generateKeyPairSync('rsa', {
  modulusLength: 2048,
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  publicKeyEncoding: { type: 'spki', format: 'pem' },
});

test(
  'E1 Postgres: atomic in-tx notifications across draft & current update, rollback safety, post-commit crash recovery, replay dedup & privacy',
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const [coachId, memberId, relId, exId, foodId] = Array.from({ length: 5 }, randomUUID);
    const futureWeek = getAdjacentWeekStart(resolveCurrentWeekStart(), 2);

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES ($1, $3, 'hash', 'COACH', 'Coach E1', 'ACTIVE'),
              ($2, $4, 'hash', 'MEMBER', 'Member E1', 'ACTIVE')`,
      [coachId, memberId, `${coachId}@metagym.test`, `${memberId}@metagym.test`],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)`, [coachId]);
    await database.query(
      `INSERT INTO member_profiles (user_id, fitness_goal, health_notes, injury_notes, dietary_preferences)
       VALUES ($1, 'Phục hồi', 'SECRET_HEALTH_ASTHMA', 'SECRET_INJURY_KNEE', 'SECRET_ALLERGY_PEANUT')`,
      [memberId],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at)
       VALUES ($1, $2, $3, 'ACTIVE', now())`,
      [relId, memberId, coachId],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Incline Push-Up', 'Kiểm soát vai', 'ACTIVE', $2)`,
      [exId, coachId],
    );
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES ($1, 'Yến mạch cán dẹt', 389, true)`,
      [foodId],
    );
    await database.query(
      `INSERT INTO user_device_tokens (id, user_id, token, platform, is_active)
       VALUES ($1, $2, 'secret-fcm-tok-999', 'ANDROID', true)`,
      [randomUUID(), memberId],
    );

    t.after(async () => {
      await database.query(`DELETE FROM notification_delivery_logs WHERE user_id = $1`, [memberId]);
      await database.query(`DELETE FROM user_device_tokens WHERE user_id = $1`, [memberId]);
      await database.query(`DELETE FROM coach_notifications WHERE user_id = $1`, [memberId]);
      await database.query(`DELETE FROM coach_weekly_publish_receipts WHERE member_id = $1`, [memberId]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1`, [memberId]);
      await database.query(`DELETE FROM nutrition_guide_revisions WHERE member_id = $1`, [memberId]);
      await database.query(`DELETE FROM nutrition_guides WHERE member_id = $1`, [memberId]);
      await database.query(
        `DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1))`,
        [memberId],
      );
      await database.query(
        `DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1)`,
        [memberId],
      );
      await database.query(`DELETE FROM training_plans WHERE member_id = $1`, [memberId]);
      await database.query(`DELETE FROM nutrition_foods WHERE id = $1`, [foodId]);
      await database.query(`DELETE FROM exercises WHERE id = $1`, [exId]);
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [relId]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [memberId]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id = $1`, [coachId]);
      await database.query(`DELETE FROM users WHERE id = ANY($1::uuid[])`, [[coachId, memberId]]);
      await database.end();
    });

    const rtEvents = [];
    const fcmPayloads = [];
    const realtime = {
      async publish(userId, event, payload) {
        rtEvents.push({ userId, event, payload });
      },
    };
    const fcm = {
      async sendToTokens(tokens, payload) {
        fcmPayloads.push({ tokens, payload });
        return { sent: tokens.length, failed: 0, invalidTokens: [], retryableTokens: [], errors: [] };
      },
    };

    const trDraft = await saveWeeklyDraft({
      database,
      coachId,
      memberId,
      kind: 'TRAINING',
      weekStart: futureWeek,
      expectedDraftId: null,
      payload: {
        title: 'Giáo án tương lai E1',
        goal: 'Ổn định',
        days: [{ dayNumber: 1, title: 'D1', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 3, reps: '10' }] }],
      },
    });

    // 1) Failure inserting notification INSIDE tx must roll back the publish so Member never sees plan without notification
    const failingNotifDb = {
      query: (...args) => database.query(...args),
      async connect() {
        const realClient = await database.connect();
        return {
          release: (...args) => realClient.release(...args),
          async query(sql, params) {
            if (typeof sql === 'string' && sql.includes('INSERT INTO coach_notifications')) {
              throw new Error('SIMULATED_NOTIFICATION_INSERT_FAIL');
            }
            return realClient.query(sql, params);
          },
        };
      },
    };
    await assert.rejects(
      () =>
        publishWeeklyDraft({
          database: failingNotifDb,
          coachId,
          draftId: trDraft.draft.id,
          expectedRevision: 1,
          idempotencyKey: `fail-notif-${randomUUID()}`,
          realtime,
          fcm,
        }),
      /SIMULATED_NOTIFICATION_INSERT_FAIL/,
    );
    assert.equal(
      (await database.query(`SELECT COUNT(*)::int AS cnt FROM training_plans WHERE member_id = $1`, [memberId])).rows[0].cnt,
      0,
      'Rollback when notification insert fails must prevent orphan published plan',
    );
    assert.equal(rtEvents.length, 0);
    assert.equal(fcmPayloads.length, 0);

    // 2) Rollback beforeCommitHook leaves 0 notifications and 0 pushes
    await assert.rejects(
      () =>
        publishWeeklyDraft({
          database,
          coachId,
          draftId: trDraft.draft.id,
          expectedRevision: 1,
          idempotencyKey: `rb-${randomUUID()}`,
          realtime,
          fcm,
          beforeCommitHook: async () => {
            throw new Error('SIMULATED_TX_ROLLBACK');
          },
        }),
      /SIMULATED_TX_ROLLBACK/,
    );
    assert.equal(
      (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberId])).rows[0].cnt,
      0,
    );
    assert.equal(rtEvents.length, 0);
    assert.equal(fcmPayloads.length, 0);

    // 3) Simulate process stop RIGHT AFTER COMMIT (before realtime/FCM flush):
    // In-app notification MUST ALREADY be durably committed inside DB!
    const trPubKey = `tr-pub-${randomUUID()}`;
    await assert.rejects(
      () =>
        publishWeeklyDraft({
          database,
          coachId,
          draftId: trDraft.draft.id,
          expectedRevision: 1,
          idempotencyKey: trPubKey,
          realtime,
          fcm,
          afterCommitHook: async () => {
            throw new Error('SIMULATED_PROCESS_STOP_AFTER_COMMIT');
          },
        }),
      /SIMULATED_PROCESS_STOP_AFTER_COMMIT/,
    );

    const activeAfterCrash = (
      await database.query(`SELECT id, title FROM training_plans WHERE member_id = $1 AND status = 'ACTIVE'`, [memberId])
    ).rows;
    assert.equal(activeAfterCrash.length, 1);
    const pubTrId = activeAfterCrash[0].id;

    const notifsAfterCrash = (
      await database.query(
        `SELECT kind, category, subject_id, title, body, action_route, metadata FROM coach_notifications WHERE user_id = $1`,
        [memberId],
      )
    ).rows;
    assert.equal(notifsAfterCrash.length, 1, 'In-app notification must already exist immediately after COMMIT');
    assert.equal(notifsAfterCrash[0].kind, 'TRAINING_PLAN_UPDATED');
    assert.equal(notifsAfterCrash[0].subject_id, pubTrId);
    assert.match(notifsAfterCrash[0].action_route, new RegExp(`^/member/features/training\\?weekStart=${futureWeek}&planId=${pubTrId}&kind=TRAINING$`));
    const serializedTr = JSON.stringify(notifsAfterCrash[0]);
    assert.equal(serializedTr.includes('SECRET_HEALTH_ASTHMA'), false);
    assert.equal(serializedTr.includes('SECRET_INJURY_KNEE'), false);
    assert.equal(serializedTr.includes('SECRET_ALLERGY_PEANUT'), false);

    // 4) Idempotent replay emits 0 duplicate DB notifications & 0 realtime/FCM calls
    const replayTr = await publishWeeklyDraft({
      database,
      coachId,
      draftId: trDraft.draft.id,
      expectedRevision: 1,
      idempotencyKey: trPubKey,
      realtime,
      fcm,
    });
    assert.equal(replayTr.alreadyPublished, true);
    assert.equal(
      (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberId])).rows[0].cnt,
      1,
    );
    assert.equal(rtEvents.length, 0);
    assert.equal(fcmPayloads.length, 0);

    // 5) Direct current update (TRAINING V1 -> V2) creates a NEW notification, and post-commit FCM error logs sanitized & records finite RETRYING
    const origWarn = console.warn;
    const warnings = [];
    let retryLogId = null;
    console.warn = (...args) => warnings.push(args.map(String).join(' '));
    try {
      const failingFcm = {
        async sendToTokens() {
          throw new Error('ECONNRESET secret-fcm-tok-999 SECRET_INJURY_KNEE');
        },
      };
      const updKey = `upd-tr-${randomUUID()}`;
      const v2 = await publishWeeklyDraft({
        database,
        coachId,
        draftId: randomUUID(),
        expectedRevision: 1,
        idempotencyKey: updKey,
        realtime,
        fcm: failingFcm,
        update: {
          memberId,
          kind: 'TRAINING',
          weekStart: futureWeek,
          baselinePublishedId: pubTrId,
          payload: {
            title: 'Giáo án E1 V2',
            goal: 'Tăng nhẹ',
            days: [{ dayNumber: 1, title: 'D1', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 4, reps: '10' }] }],
          },
        },
      });
      assert.equal(v2.alreadyPublished, false);
      assert.notEqual(v2.published.id, pubTrId);
      assert.equal(
        (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberId])).rows[0].cnt,
        2,
      );
      assert.equal(rtEvents.length, 1);
      assert.equal(rtEvents[0].payload.metadata.weekStart, futureWeek);
      assert.equal(rtEvents[0].payload.metadata.planId, v2.published.id);

      const retryLogs = (
        await database.query(
          `SELECT id, status, attempt_count, max_attempts, last_error_code FROM notification_delivery_logs WHERE user_id = $1 ORDER BY created_at ASC`,
          [memberId],
        )
      ).rows;
      assert.equal(retryLogs.length, 1);
      retryLogId = retryLogs[0].id;
      assert.equal(retryLogs[0].status, 'RETRYING');
      assert.equal(retryLogs[0].attempt_count, 1);
      assert.equal(retryLogs[0].max_attempts, 3);
      assert.equal(warnings.some((w) => w.includes('secret-fcm-tok-999') || w.includes('SECRET_INJURY_KNEE')), false);
      assert.equal(warnings.some((w) => w.includes(memberId)), false);

      // Replay of V2 current update emits 0 new notifications and 0 pushes
      const rtCountBefore = rtEvents.length;
      const v2Replay = await publishWeeklyDraft({
        database,
        coachId,
        draftId: randomUUID(),
        expectedRevision: 1,
        idempotencyKey: updKey,
        realtime,
        fcm: failingFcm,
        update: {
          memberId,
          kind: 'TRAINING',
          weekStart: futureWeek,
          baselinePublishedId: pubTrId,
          payload: {
            title: 'Giáo án E1 V2',
            goal: 'Tăng nhẹ',
            days: [{ dayNumber: 1, title: 'D1', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 4, reps: '10' }] }],
          },
        },
      });
      assert.equal(v2Replay.alreadyPublished, true);
      assert.equal(rtEvents.length, rtCountBefore);
      assert.equal(
        (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberId])).rows[0].cnt,
        2,
      );
    } finally {
      console.warn = origWarn;
    }

    // 6) NUTRITION draft publish + direct current update atomic notification & route params
    const nuDraft = await saveWeeklyDraft({
      database,
      coachId,
      memberId,
      kind: 'NUTRITION',
      weekStart: futureWeek,
      expectedDraftId: null,
      payload: {
        title: 'Thực đơn E1 V1',
        notes: 'Uống đủ nước',
        items: [{ day: 1, meal: 'BREAKFAST', foodId, grams: 80 }],
      },
    });
    const nuPub = await publishWeeklyDraft({
      database,
      coachId,
      draftId: nuDraft.draft.id,
      expectedRevision: 1,
      idempotencyKey: `nu-pub-${randomUUID()}`,
      realtime,
      fcm,
    });
    assert.equal(nuPub.alreadyPublished, false);
    assert.equal(fcmPayloads.length, 1);
    assert.equal(fcmPayloads[0].payload.data.kind, 'NUTRITION_UPDATED');
    assert.equal(fcmPayloads[0].payload.data.weekStart, futureWeek);
    assert.equal(fcmPayloads[0].payload.data.planId, nuPub.published.id);

    const nuUpd = await publishWeeklyDraft({
      database,
      coachId,
      draftId: randomUUID(),
      expectedRevision: 1,
      idempotencyKey: `nu-upd-${randomUUID()}`,
      realtime,
      fcm,
      update: {
        memberId,
        kind: 'NUTRITION',
        weekStart: futureWeek,
        baselinePublishedId: nuPub.published.id,
        payload: {
          title: 'Thực đơn E1 V2',
          notes: 'Thêm cữ nhẹ',
          items: [{ day: 1, meal: 'BREAKFAST', foodId, grams: 100 }],
        },
      },
    });
    assert.equal(nuUpd.alreadyPublished, false);
    assert.equal(fcmPayloads.length, 2);
    assert.equal(
      (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberId])).rows[0].cnt,
      4,
    );

    // 7) Exhaust finite retry budget cleanly (attempt 1 -> 2 -> 3 transitions to FAILED)
    await database.query(`UPDATE notification_delivery_logs SET next_retry_at = now() - interval '1 minute' WHERE id = $1`, [retryLogId]);
    await processPendingNotificationRetries({
      database,
      fcm: { async sendToTokens(tokens) { return { sent: 0, failed: tokens.length, invalidTokens: [], retryableTokens: tokens, errors: [{ errorCode: 'UNAVAILABLE' }] }; } },
    });
    await database.query(`UPDATE notification_delivery_logs SET next_retry_at = now() - interval '1 minute' WHERE id = $1`, [retryLogId]);
    await processPendingNotificationRetries({
      database,
      fcm: { async sendToTokens(tokens) { return { sent: 0, failed: tokens.length, invalidTokens: [], retryableTokens: tokens, errors: [{ errorCode: 'UNAVAILABLE' }] }; } },
    });
    const finalRetryRow = (
      await database.query(`SELECT status, attempt_count, max_attempts FROM notification_delivery_logs WHERE id = $1`, [retryLogId])
    ).rows[0];
    assert.equal(finalRetryRow.attempt_count, 3);
    assert.equal(finalRetryRow.status, 'FAILED');
  },
);

test('E1/E2 FCM Android payload sets visibility PRIVATE for lock-screen privacy & sanitizes logs', async () => {
  const sentPayloads = [];
  const fcm = createFcmFromEnv(
    {
      FCM_PROJECT_ID: 'metagym-local',
      FCM_CLIENT_EMAIL: 'fcm@metagym-local.iam.gserviceaccount.com',
      FCM_PRIVATE_KEY: privateKey.replaceAll('\n', '\\n'),
    },
    async (url, init) => {
      if (String(url).includes('oauth2.googleapis.com')) {
        return new Response(JSON.stringify({ access_token: 'oauth-tok', expires_in: 3600 }), { status: 200 });
      }
      sentPayloads.push(JSON.parse(init.body));
      return new Response(JSON.stringify({ name: 'projects/metagym-local/messages/1' }), { status: 200 });
    },
    { retryDelayMs: 0 },
  );

  await deliverPushAndRealtime({
    database: {
      async query(sql) {
        if (sql.includes('FROM user_notification_preferences')) return { rows: [] };
        if (sql.includes('FROM user_device_tokens')) return { rows: [{ token: 'dev-tok-1' }] };
        return { rows: [] };
      },
    },
    realtime: null,
    fcm,
    userId: 'u-1',
    notification: {
      id: '99',
      kind: 'TRAINING_PLAN_UPDATED',
      category: 'TRAINING',
      subjectId: 'plan-99',
      title: 'Coach đã gửi giáo trình tuần mới',
      body: 'Giáo trình mới đã sẵn sàng.',
      actionRoute: '/member/features/training?weekStart=2026-12-28&planId=plan-99&kind=TRAINING',
      metadata: { weekStart: '2026-12-28', planId: 'plan-99', kind: 'TRAINING' },
    },
    prefs: undefined,
    highPriority: true,
  });

  assert.equal(sentPayloads.length, 1);
  assert.equal(sentPayloads[0].message.android.notification.visibility, 'PRIVATE');
  assert.equal(sentPayloads[0].message.data.weekStart, '2026-12-28');
  assert.equal(sentPayloads[0].message.data.planId, 'plan-99');

  // Also verify flat event-identity fields (e.g. messageId, conversationId) are forwarded for NEW_MESSAGE
  await deliverPushAndRealtime({
    database: {
      async query(sql) {
        if (sql.includes('FROM user_notification_preferences')) return { rows: [] };
        if (sql.includes('FROM user_device_tokens')) return { rows: [{ token: 'dev-tok-1' }] };
        return { rows: [] };
      },
    },
    realtime: null,
    fcm,
    userId: 'u-1',
    notification: {
      id: '303',
      kind: 'NEW_MESSAGE',
      category: 'MESSAGE',
      subjectId: 'conv-a',
      title: 'Tin nhắn mới từ Coach A',
      body: 'Khởi động kỹ nhé',
      actionRoute: '/member/features/messages?conversationId=conv-a',
      metadata: { conversationId: 'conv-a', messageId: 'm-303', senderId: 'coach-1' },
    },
    prefs: undefined,
    highPriority: true,
  });
  assert.equal(sentPayloads.length, 2);
  assert.equal(sentPayloads[1].message.data.conversationId, 'conv-a');
  assert.equal(sentPayloads[1].message.data.messageId, 'm-303');
  assert.equal(sentPayloads[1].message.android.notification.visibility, 'PRIVATE');
});
