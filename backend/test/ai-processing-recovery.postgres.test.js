import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import express from 'express';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createApp } from '../src/app.js';
import {
  createAiConversationsRouter,
  getProcessingStartedAtMs,
  isProcessingStale,
  sanitizeAiTurnMetrics,
} from '../src/modules/communication/ai-conversations.routes.js';

const databaseUrl = process.env.TEST_DATABASE_URL;

function makeToken(userId, role, secret) {
  return jwt.sign({ role, sessionVersion: 0 }, secret, {
    subject: userId,
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    expiresIn: 3600,
  });
}

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

async function apiCall(baseUrl, path, token, { method = 'GET', body } = {}) {
  const response = await fetch(`${baseUrl}/api/v1${path}`, {
    method,
    headers: {
      authorization: `Bearer ${token}`,
      'content-type': 'application/json',
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  return { status: response.status, body: await response.json() };
}

async function cleanupUsers(database, userIds, extra = {}) {
  if (extra.exercises?.length) {
    await database.query('DELETE FROM coach_ai_plan_results WHERE coach_id = ANY($1::uuid[])', [userIds]);
    await database.query('DELETE FROM coach_weekly_plan_drafts WHERE member_id = ANY($1::uuid[])', [userIds]);
  }
  await database.query(
    `DELETE FROM ai_messages WHERE role = 'ASSISTANT' AND conversation_id IN (
      SELECT id FROM ai_conversations WHERE user_id = ANY($1::uuid[])
    )`,
    [userIds],
  );
  await database.query(
    `DELETE FROM ai_messages WHERE conversation_id IN (
      SELECT id FROM ai_conversations WHERE user_id = ANY($1::uuid[])
    )`,
    [userIds],
  );
  await database.query('DELETE FROM ai_conversations WHERE user_id = ANY($1::uuid[])', [userIds]);
  await database.query('DELETE FROM coach_relationships WHERE member_id = ANY($1::uuid[]) OR coach_id = ANY($1::uuid[])', [userIds]);
  if (extra.exercises?.length) {
    await database.query('DELETE FROM exercises WHERE id = ANY($1::uuid[])', [extra.exercises]);
  }
  await database.query('DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])', [userIds]);
  await database.query('DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])', [userIds]);
  await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [userIds]);
}

test('lease fencing timestamp helpers handle attempt tokens and legacy fallback', () => {
  const created = '2026-12-17T00:00:00.000Z';
  const createdMs = Date.parse(created);
  const legacyRow = { provider_request_id: null, created_at: created };
  assert.equal(getProcessingStartedAtMs(legacyRow), createdMs);
  assert.equal(isProcessingStale(legacyRow, createdMs + 179_999, 180_000), false);
  assert.equal(isProcessingStale(legacyRow, createdMs + 180_000, 180_000), true);

  const attemptRow = {
    provider_request_id: `attempt:${randomUUID()}:${createdMs + 600_000}`,
    created_at: created,
  };
  assert.equal(getProcessingStartedAtMs(attemptRow), createdMs + 600_000);
  assert.equal(isProcessingStale(attemptRow, createdMs + 779_999, 180_000), false);
  assert.equal(isProcessingStale(attemptRow, createdMs + 780_000, 180_000), true);
});

test(
  'B2: in-flight 202, read-only status polling, concurrent turn 409, stale reclaim & per-attempt lease fencing',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const member = randomUUID();
    const otherMember = randomUUID();
    const coach = randomUUID();
    const relation = randomUUID();
    const exercise = randomUUID();
    const users = [member, otherMember, coach];
    const secret = 'b2-recovery-test-secret-32-characters';

    let nowMs = Date.now();
    const timeoutMs = 5_000;
    const responderGates = [];
    const responderEntered = [];
    const responderModes = [];
    let responderCalls = 0;
    const drafterGates = [];
    const drafterEntered = [];
    let drafterCalls = 0;
    const metricsLog = [];

    const app = express();
    app.use(express.json());
    app.use(
      '/api/v1',
      createAiConversationsRouter({
        database,
        jwtSecret: secret,
        processingTimeoutMs: timeoutMs,
        now: () => nowMs,
        onTurnMetrics: (m) => metricsLog.push(m),
        aiResponder: async ({ content }) => {
          responderCalls += 1;
          const idx = responderCalls - 1;
          responderEntered[idx]?.resolve();
          const gate = responderGates[idx];
          if (gate) await gate.promise;
          const mode = responderModes[idx] ?? 'OK';
          if (mode === 'FAIL_503') {
            throw Object.assign(new Error('Simulated 503'), { status: 503 });
          }
          return {
            content: `Reply #${idx + 1}: ${content}`,
            provider: 'GEMINI',
            modelName: 'gemini-3.5-flash',
            safetyCategory: 'GYM',
          };
        },
        aiPlanDrafter: async () => {
          drafterCalls += 1;
          const idx = drafterCalls - 1;
          drafterEntered[idx]?.resolve();
          const gate = drafterGates[idx];
          if (gate) await gate.promise;
          return {
            scope: 'GYM',
            provider: 'GEMINI',
            modelName: 'gemini-3.5-flash',
            answer: `Coach plan #${idx + 1}`,
            plan: {
              title: `Plan Attempt #${idx + 1}`,
              goal: 'Strength',
              days: [
                {
                  dayNumber: 1,
                  title: 'Day 1',
                  notes: '',
                  exercises: [{ exerciseId: exercise, sets: 3, reps: '10', restSeconds: 60, notes: '' }],
                },
              ],
            },
          };
        },
      }),
    );

    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;

    t.after(async () => {
      for (const gate of [...responderGates, ...drafterGates]) gate?.resolve();
      await new Promise((resolve) => {
        server.close(resolve);
        server.closeAllConnections?.();
      });
      try {
        await cleanupUsers(database, users, { exercises: [exercise] });
      } finally {
        await database.end();
      }
    });

    for (const id of users) {
      const role = id === coach ? 'COACH' : 'MEMBER';
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, status)
         VALUES ($1, $2, 'hash', $3, 'Test User', 'ACTIVE')`,
        [id, `${id}@metagym.test`, role],
      );
      if (role === 'MEMBER') {
        await database.query(
          `INSERT INTO member_profiles (user_id, fitness_goal, health_notes)
           VALUES ($1, 'Tăng cơ', 'SENSITIVE_HEALTH_NOTE')`,
          [id],
        );
      } else {
        await database.query('INSERT INTO coach_profiles (user_id) VALUES ($1)', [id]);
      }
    }
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`,
      [relation, member, coach],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Goblet Squat', 'Keep upright', 'ACTIVE', $2)`,
      [exercise, coach],
    );

    const memberToken = makeToken(member, 'MEMBER', secret);
    const otherToken = makeToken(otherMember, 'MEMBER', secret);
    const coachToken = makeToken(coach, 'COACH', secret);

    const convRes = await apiCall(baseUrl, '/ai-conversations', memberToken, { method: 'POST', body: {} });
    assert.equal(convRes.status, 201);
    const convId = convRes.body.data.id;

    // 1. In-flight 202 + read-only GET polling + 409 conflict + 409 AI_TURN_PROCESSING
    const gate1 = deferred();
    const entered1 = deferred();
    responderGates[0] = gate1;
    responderEntered[0] = entered1;
    const req1Id = randomUUID();
    const inFlightPromise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req1Id, content: 'Câu hỏi đang xử lý' },
    });

    await entered1.promise;

    // Read-only GET returns 202 PROCESSING and triggers 0 model calls
    const pollProcessing = await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${req1Id}`, memberToken);
    assert.equal(pollProcessing.status, 202);
    assert.equal(pollProcessing.body.data.status, 'PROCESSING');
    assert.equal(pollProcessing.body.data.clientRequestId, req1Id);
    assert.equal(pollProcessing.body.data.reply, null);
    assert.equal(responderCalls, 1);

    // Duplicate POST while fresh PROCESSING returns 202 with 0 extra model calls
    const dupProcessing = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req1Id, content: 'Câu hỏi đang xử lý' },
    });
    assert.equal(dupProcessing.status, 202);
    assert.equal(dupProcessing.body.data.status, 'PROCESSING');
    assert.equal(responderCalls, 1);

    // Same clientRequestId with different content -> 409 REQUEST_ID_CONFLICT
    const hashConflict = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req1Id, content: 'Nội dung khác' },
    });
    assert.equal(hashConflict.status, 409);
    assert.equal(hashConflict.body.error.code, 'REQUEST_ID_CONFLICT');

    // Different clientRequestId while fresh PROCESSING -> 409 AI_TURN_PROCESSING
    const concurrentOther = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: randomUUID(), content: 'Câu hỏi xen ngang' },
    });
    assert.equal(concurrentOther.status, 409);
    assert.equal(concurrentOther.body.error.code, 'AI_TURN_PROCESSING');

    // Access control & validation on GET status endpoint
    assert.equal((await apiCall(baseUrl, `/ai-conversations/bad-uuid/requests/${req1Id}`, memberToken)).status, 422);
    assert.equal((await apiCall(baseUrl, `/ai-conversations/${convId}/requests/bad-uuid`, memberToken)).status, 422);
    assert.equal((await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${req1Id}`, otherToken)).status, 404);
    assert.equal((await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${randomUUID()}`, memberToken)).status, 404);

    // Release gate1 -> 201 COMPLETED
    gate1.resolve();
    const res1 = await inFlightPromise;
    assert.equal(res1.status, 201);
    assert.equal(res1.body.data.status, 'COMPLETED');
    assert.equal(res1.body.data.reply.content, 'Reply #1: Câu hỏi đang xử lý');

    // GET status & replay POST both return 200 COMPLETED with 0 extra model calls
    const pollDone = await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${req1Id}`, memberToken);
    assert.equal(pollDone.status, 200);
    assert.equal(pollDone.body.data.status, 'COMPLETED');
    assert.equal(pollDone.body.data.reply.id, res1.body.data.reply.id);

    const replayDone = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req1Id, content: 'Câu hỏi đang xử lý' },
    });
    assert.equal(replayDone.status, 200);
    assert.equal(replayDone.body.data.reply.id, res1.body.data.reply.id);
    assert.equal(responderCalls, 1);

    // GET /messages must never leak provider_request_id
    const msgsRes = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken);
    assert.equal(msgsRes.status, 200);
    assert.doesNotMatch(JSON.stringify(msgsRes.body), /attempt:/);

    // 2. Stale reclaim + lease fencing: Attempt 1 finishes late AFTER Attempt 2 reclaims (before Attempt 2 finishes)
    const gateStale1 = deferred();
    const enteredStale1 = deferred();
    const gateStale2 = deferred();
    const enteredStale2 = deferred();
    responderGates[1] = gateStale1; // responderCalls index 1 (call #2)
    responderEntered[1] = enteredStale1;
    responderGates[2] = gateStale2; // responderCalls index 2 (call #3)
    responderEntered[2] = enteredStale2;
    const req2Id = randomUUID();

    const attempt1Promise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req2Id, content: 'Tranh chấp lease' },
    });
    await enteredStale1.promise;

    // Advance clock past processingTimeoutMs -> Attempt 1 is now stale
    nowMs += timeoutMs;

    const attempt2Promise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req2Id, content: 'Tranh chấp lease' },
    });
    await enteredStale2.promise;
    assert.equal(responderCalls, 3);

    // Attempt 1 finishes late BEFORE Attempt 2 commits -> lease lost -> 202 PROCESSING, NO ASSISTANT row saved!
    gateStale1.resolve();
    const attempt1Res = await attempt1Promise;
    assert.equal(attempt1Res.status, 202);
    assert.equal(attempt1Res.body.data.status, 'PROCESSING');
    assert.equal(attempt1Res.body.data.reply, null);

    const midReplies = await database.query(
      `SELECT id FROM ai_messages WHERE reply_to_message_id = $1`,
      [attempt1Res.body.data.requestId],
    );
    assert.equal(midReplies.rows.length, 0, 'Late Attempt 1 must not insert an ASSISTANT reply');

    // Attempt 2 finishes -> 201 COMPLETED, single ASSISTANT row saved
    gateStale2.resolve();
    const attempt2Res = await attempt2Promise;
    assert.equal(attempt2Res.status, 201);
    assert.equal(attempt2Res.body.data.reply.content, 'Reply #3: Tranh chấp lease');

    // 3. Stale reclaim where Attempt 1 FAILS late after Attempt 2 reclaimed: must NOT overwrite Attempt 2 to FAILED
    const gateFailLate1 = deferred();
    const enteredFailLate1 = deferred();
    const gateWin2 = deferred();
    const enteredWin2 = deferred();
    responderGates[3] = gateFailLate1;
    responderEntered[3] = enteredFailLate1;
    responderModes[3] = 'FAIL_503';
    responderGates[4] = gateWin2;
    responderEntered[4] = enteredWin2;
    const req3Id = randomUUID();

    const failLatePromise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req3Id, content: 'Attempt 1 lỗi trễ' },
    });
    await enteredFailLate1.promise;
    nowMs += timeoutMs;

    const win2Promise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req3Id, content: 'Attempt 1 lỗi trễ' },
    });
    await enteredWin2.promise;

    // Attempt 1 fails while Attempt 2 is still running
    gateFailLate1.resolve();
    const failLateRes = await failLatePromise;
    assert.equal(failLateRes.status, 503);

    // Attempt 2 MUST still be PROCESSING in DB (not clobbered to FAILED)
    const pollStillRunning = await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${req3Id}`, memberToken);
    assert.equal(pollStillRunning.status, 202);
    assert.equal(pollStillRunning.body.data.status, 'PROCESSING');

    // Attempt 2 finishes -> 201 COMPLETED
    gateWin2.resolve();
    const win2Res = await win2Promise;
    assert.equal(win2Res.status, 201);
    assert.equal(win2Res.body.data.reply.content, 'Reply #5: Attempt 1 lỗi trễ');

    // 4. Stale reclaim where Attempt 1 finishes AFTER Attempt 2 ALREADY committed -> returns 200 with Attempt 2's reply
    const gateAfter1 = deferred();
    const enteredAfter1 = deferred();
    const gateAfter2 = deferred();
    const enteredAfter2 = deferred();
    responderGates[5] = gateAfter1;
    responderEntered[5] = enteredAfter1;
    responderGates[6] = gateAfter2;
    responderEntered[6] = enteredAfter2;
    const req4Id = randomUUID();

    const after1Promise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req4Id, content: 'Attempt 1 xong sau cùng' },
    });
    await enteredAfter1.promise;
    nowMs += timeoutMs;

    const after2Promise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: req4Id, content: 'Attempt 1 xong sau cùng' },
    });
    await enteredAfter2.promise;

    gateAfter2.resolve();
    const after2Res = await after2Promise;
    assert.equal(after2Res.status, 201);

    gateAfter1.resolve();
    const after1Res = await after1Promise;
    assert.equal(after1Res.status, 200);
    assert.equal(after1Res.body.data.status, 'COMPLETED');
    assert.equal(after1Res.body.data.reply.id, after2Res.body.data.reply.id);

    // 5. Old FAILED row (created_at 10 mins ago) retried: must NOT appear stale while in-flight!
    const oldFailedClientReqId = randomUUID();
    const oldFailedMsgId = randomUUID();
    const tenMinutesAgo = new Date(nowMs - 600_000);
    await database.query(
      `INSERT INTO ai_messages
       (id, conversation_id, role, content, client_request_id, request_hash, status, failed_at, created_at)
       VALUES ($1, $2, 'USER', 'Thử lại câu cũ', $3, encode(sha256('Thử lại câu cũ'::bytea), 'hex'),
               'FAILED', $4, $4)`,
      [oldFailedMsgId, convId, oldFailedClientReqId, tenMinutesAgo],
    );
    const preRetryStatus = await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${oldFailedClientReqId}`, memberToken);
    assert.equal(preRetryStatus.status, 200);
    assert.equal(preRetryStatus.body.data.status, 'FAILED');

    const gateRetryOld = deferred();
    const enteredRetryOld = deferred();
    responderGates[7] = gateRetryOld;
    responderEntered[7] = enteredRetryOld;
    const retryOldPromise = apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: oldFailedClientReqId, content: 'Thử lại câu cũ' },
    });
    await enteredRetryOld.promise;

    // Must be 202 PROCESSING even though created_at is 10 minutes old!
    const duringRetryPoll = await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${oldFailedClientReqId}`, memberToken);
    assert.equal(duringRetryPoll.status, 202);
    assert.equal(duringRetryPoll.body.data.status, 'PROCESSING');

    gateRetryOld.resolve();
    const retryOldRes = await retryOldPromise;
    assert.equal(retryOldRes.status, 201);
    assert.equal(retryOldRes.body.data.requestId, oldFailedMsgId);

    // 6. R3 strictly read-only GET: legacy stale PROCESSING -> GET returns 200 FAILED without writing DB,
    //    and inconsistent PROCESSING+reply -> GET returns 200 COMPLETED without writing DB until POST heals it.
    const legacyStaleClientId = randomUUID();
    const legacyStaleId = randomUUID();
    await database.query(
      `INSERT INTO ai_messages
       (id, conversation_id, role, content, client_request_id, request_hash, status, created_at)
       VALUES ($1, $2, 'USER', 'Legacy stale', $3, encode(sha256('Legacy stale'::bytea), 'hex'),
               'PROCESSING', $4)`,
      [legacyStaleId, convId, legacyStaleClientId, tenMinutesAgo],
    );
    const legacyStatusRes = await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${legacyStaleClientId}`, memberToken);
    assert.equal(legacyStatusRes.status, 200);
    assert.equal(legacyStatusRes.body.data.status, 'FAILED');
    assert.equal(
      (await database.query('SELECT status FROM ai_messages WHERE id = $1', [legacyStaleId])).rows[0].status,
      'PROCESSING',
      'Read-only GET must not mutate stale PROCESSING row in DB',
    );

    // Inconsistent PROCESSING USER row that already has an ASSISTANT reply -> GET returns 200 COMPLETED without DB write; POST heals to COMPLETED
    const healClientId = randomUUID();
    const healUserId = randomUUID();
    const healReplyId = randomUUID();
    await database.query(
      `INSERT INTO ai_messages
       (id, conversation_id, role, content, client_request_id, request_hash, status, created_at)
       VALUES ($1, $2, 'USER', 'Heal me', $3, encode(sha256('Heal me'::bytea), 'hex'),
               'PROCESSING', $4)`,
      [healUserId, convId, healClientId, tenMinutesAgo],
    );
    await database.query(
      `INSERT INTO ai_messages
       (id, conversation_id, role, content, status, provider, model_name, reply_to_message_id, completed_at)
       VALUES ($1, $2, 'ASSISTANT', 'Healed reply', 'COMPLETED', 'GEMINI', 'gemini-3.5-flash', $3, now())`,
      [healReplyId, convId, healUserId],
    );
    const healedGet = await apiCall(baseUrl, `/ai-conversations/${convId}/requests/${healClientId}`, memberToken);
    assert.equal(healedGet.status, 200);
    assert.equal(healedGet.body.data.status, 'COMPLETED');
    assert.equal(healedGet.body.data.reply.id, healReplyId);
    assert.equal(
      (await database.query('SELECT status FROM ai_messages WHERE id = $1', [healUserId])).rows[0].status,
      'PROCESSING',
      'Read-only GET must leave DB row untouched until POST heals it',
    );
    const healedPost = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: healClientId, content: 'Heal me' },
    });
    assert.equal(healedPost.status, 200);
    assert.equal(healedPost.body.data.reply.id, healReplyId);
    const healedRow = await database.query('SELECT status FROM ai_messages WHERE id = $1', [healUserId]);
    assert.equal(healedRow.rows[0].status, 'COMPLETED');

    // Stale other PROCESSING rows (one with reply -> heal COMPLETED, one without reply -> mark FAILED) do not block new turn
    const staleOtherWithReplyId = randomUUID();
    const staleOtherNoReplyId = randomUUID();
    await database.query(
      `INSERT INTO ai_messages
       (id, conversation_id, role, content, client_request_id, request_hash, status, created_at)
       VALUES ($1, $3, 'USER', 'Other stale with reply', $4, encode(sha256('Other stale with reply'::bytea), 'hex'), 'PROCESSING', $6),
              ($2, $3, 'USER', 'Other stale no reply', $5, encode(sha256('Other stale no reply'::bytea), 'hex'), 'PROCESSING', $6)`,
      [staleOtherWithReplyId, staleOtherNoReplyId, convId, randomUUID(), randomUUID(), tenMinutesAgo],
    );
    await database.query(
      `INSERT INTO ai_messages
       (id, conversation_id, role, content, status, provider, model_name, reply_to_message_id, completed_at)
       VALUES ($1, $2, 'ASSISTANT', 'Other reply', 'COMPLETED', 'GEMINI', 'gemini-3.5-flash', $3, now())`,
      [randomUUID(), convId, staleOtherWithReplyId],
    );
    const afterStaleOtherRes = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: randomUUID(), content: 'Câu hỏi mới sau khi dọn stale' },
    });
    assert.equal(afterStaleOtherRes.status, 201);
    const cleanedRows = await database.query(
      `SELECT id, status FROM ai_messages WHERE id = ANY($1::uuid[])`,
      [[staleOtherWithReplyId, staleOtherNoReplyId]],
    );
    const cleanedStatus = new Map(cleanedRows.rows.map((r) => [r.id, r.status]));
    assert.equal(cleanedStatus.get(staleOtherWithReplyId), 'COMPLETED');
    assert.equal(cleanedStatus.get(staleOtherNoReplyId), 'FAILED');

    // 7. Coach turn lease fencing: stale Attempt 1 must NOT insert coach_ai_plan_results or overwrite coach_task
    const coachConvRes = await apiCall(baseUrl, '/ai-conversations', coachToken, { method: 'POST', body: {} });
    assert.equal(coachConvRes.status, 201);
    const coachConvId = coachConvRes.body.data.id;

    const coachGate1 = deferred();
    const coachEntered1 = deferred();
    const coachGate2 = deferred();
    const coachEntered2 = deferred();
    drafterGates[0] = coachGate1;
    drafterEntered[0] = coachEntered1;
    drafterGates[1] = coachGate2;
    drafterEntered[1] = coachEntered2;
    const coachReqId = randomUUID();

    const coachAttempt1 = apiCall(baseUrl, `/ai-conversations/${coachConvId}/messages`, coachToken, {
      method: 'POST',
      body: {
        clientRequestId: coachReqId,
        content: 'Tạo giáo án tập luyện tuần này',
        coachAction: { type: 'START', kind: 'TRAINING', memberId: member },
      },
    });
    await coachEntered1.promise;

    // Concurrent different clientRequestId for Coach must return 409 AI_TURN_PROCESSING
    const coachConcurrent = await apiCall(baseUrl, `/ai-conversations/${coachConvId}/messages`, coachToken, {
      method: 'POST',
      body: { clientRequestId: randomUUID(), content: 'Hỏi khác khi coach turn đang chạy' },
    });
    assert.equal(coachConcurrent.status, 409);
    assert.equal(coachConcurrent.body.error.code, 'AI_TURN_PROCESSING');

    // Advance clock -> concurrent stale GET (read-only) + POST retry + late Attempt 1 completion
    nowMs += timeoutMs;
    const staleCoachGet = await apiCall(baseUrl, `/ai-conversations/${coachConvId}/requests/${coachReqId}`, coachToken);
    assert.equal(staleCoachGet.status, 200);
    assert.equal(staleCoachGet.body.data.status, 'FAILED');
    assert.equal(
      (await database.query('SELECT status FROM ai_messages WHERE conversation_id = $1 AND client_request_id = $2', [coachConvId, coachReqId])).rows[0].status,
      'PROCESSING',
    );

    const coachAttempt2 = apiCall(baseUrl, `/ai-conversations/${coachConvId}/messages`, coachToken, {
      method: 'POST',
      body: {
        clientRequestId: coachReqId,
        content: 'Tạo giáo án tập luyện tuần này',
        coachAction: { type: 'START', kind: 'TRAINING', memberId: member },
      },
    });
    await coachEntered2.promise;

    // Late Attempt 1 resolves BEFORE Attempt 2 -> must NOT write coach_ai_plan_results!
    coachGate1.resolve();
    const coachRes1 = await coachAttempt1;
    assert.equal(coachRes1.status, 202);
    const midCoachResults = await database.query(
      'SELECT id FROM coach_ai_plan_results WHERE conversation_id = $1',
      [coachConvId],
    );
    assert.equal(midCoachResults.rows.length, 0);

    coachGate2.resolve();
    const coachRes2 = await coachAttempt2;
    assert.equal(coachRes2.status, 201);
    const finalCoachResults = await database.query(
      `SELECT payload->>'title' AS title FROM coach_ai_plan_results WHERE conversation_id = $1`,
      [coachConvId],
    );
    assert.deepEqual(finalCoachResults.rows, [{ title: 'Plan Attempt #2' }]);
    const finalCoachReplies = await database.query(
      `SELECT count(*)::int AS n FROM ai_messages WHERE conversation_id = $1 AND role = 'ASSISTANT'`,
      [coachConvId],
    );
    assert.equal(finalCoachReplies.rows[0].n, 1);

    // Verify metrics emitted safely: null for unexecuted phases, >= 0 for executed, zero PII/IDs/prompts/health notes
    const completedMemberMetric = metricsLog.find((m) => m.outcome === 'COMPLETED' && m.role === 'MEMBER');
    assert.ok(completedMemberMetric);
    for (const key of ['dbClaimMs', 'contextLoadMs', 'generationMs', 'parseValidateMs', 'dbSaveMs']) {
      assert.equal(typeof completedMemberMetric.phases[key], 'number');
      assert.ok(completedMemberMetric.phases[key] >= 0);
    }
    assert.equal(completedMemberMetric.phases.webResearchMs, null);
    assert.equal(completedMemberMetric.phases.coachOrchestrationMs, null);

    const completedCoachMetric = metricsLog.find((m) => m.outcome === 'COMPLETED' && m.role === 'COACH');
    assert.ok(completedCoachMetric);
    assert.ok(completedCoachMetric.phases.coachOrchestrationMs >= 0);
    assert.ok(completedCoachMetric.phases.generationMs >= 0);
    assert.equal(completedCoachMetric.phases.webResearchMs, null);

    const replayedMetric = metricsLog.find((m) => m.outcome === 'REPLAYED');
    assert.ok(replayedMetric);
    assert.ok(replayedMetric.phases.dbClaimMs >= 0);
    for (const key of ['contextLoadMs', 'webResearchMs', 'coachOrchestrationMs', 'generationMs', 'parseValidateMs', 'dbSaveMs']) {
      assert.equal(replayedMetric.phases[key], null);
    }

    const serializedMetrics = JSON.stringify(metricsLog);
    assert.doesNotMatch(serializedMetrics, /SENSITIVE_HEALTH_NOTE|Câu hỏi|Reply #|@metagym\.test|conversationId|requestId|clientRequestId|userId/);
    assert.equal(
      sanitizeAiTurnMetrics({
        conversationId: convId,
        requestId: 'secret-req',
        clientRequestId: 'secret-client',
        userId: member,
        prompt: 'secret',
        role: 'MEMBER',
        outcome: 'COMPLETED',
        statusCode: 201,
        phases: { dbClaimMs: 1.2345 },
        totalMs: 5.6789,
      }).conversationId,
      undefined,
    );
  },
);

test(
  'B4: parallelizes MEMBER context load + web research safely and beats sequential latency',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const member = randomUUID();
    const secret = 'b4-parallel-benchmark-secret-32-chars';
    const metrics = [];

    let delayMealQueryMs = 0;
    let failMealQuery = false;
    let delayWebMs = 0;
    let failWebSearch = false;

    const timedDatabase = {
      connect: () => database.connect(),
      async query(sql, params) {
        if (delayMealQueryMs > 0 && typeof sql === 'string' && sql.includes('FROM meal_logs')) {
          await new Promise((r) => setTimeout(r, delayMealQueryMs));
        }
        if (failMealQuery && typeof sql === 'string' && sql.includes('FROM meal_logs')) {
          throw new Error('DB_CONTEXT_FAILURE');
        }
        return database.query(sql, params);
      },
    };

    const app = createApp({
      database: timedDatabase,
      jwtSecret: secret,
      aiResponder: async ({ content, context }) => ({
        content: `Tư vấn về ${content}${context.webResearch?.status === 'FOUND' ? ' [S1]' : ''}`,
        provider: 'GEMINI',
        modelName: 'gemini-3.5-flash',
        safetyCategory: 'GYM',
      }),
      aiWebSearcher: async () => {
        if (delayWebMs > 0) await new Promise((r) => setTimeout(r, delayWebMs));
        if (failWebSearch) throw new Error('WEB_SEARCH_DOWN');
        return {
          status: 'FOUND',
          searchedAt: '2026-12-17T06:00:00Z',
          sources: [
            { id: 'S1', title: 'Protein timing review', url: 'https://example.org/protein', excerpt: 'Evidence summary' },
          ],
        };
      },
    });
    // Also mount dedicated router with onTurnMetrics to inspect exact phase breakdown
    const instrumentedApp = express();
    instrumentedApp.use(express.json());
    instrumentedApp.use(
      '/api/v1',
      createAiConversationsRouter({
        database: timedDatabase,
        jwtSecret: secret,
        onTurnMetrics: (m) => metrics.push(m),
        aiResponder: async ({ context }) => ({
          content: `Đánh giá protein${context.webResearch?.status === 'FOUND' ? ' [S1]' : ''}`,
          provider: 'GEMINI',
          modelName: 'gemini-3.5-flash',
          safetyCategory: 'GYM',
        }),
        aiWebSearcher: async () => {
          if (delayWebMs > 0) await new Promise((r) => setTimeout(r, delayWebMs));
          if (failWebSearch) throw new Error('WEB_SEARCH_DOWN');
          return {
            status: 'FOUND',
            searchedAt: '2026-12-17T06:00:00Z',
            sources: [
              { id: 'S1', title: 'Protein review', url: 'https://example.org/protein', excerpt: 'Summary' },
            ],
          };
        },
      }),
    );

    const server = instrumentedApp.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;
    assert.ok(app);

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      try {
        await cleanupUsers(database, [member]);
      } finally {
        await database.end();
      }
    });

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES ($1, $2, 'hash', 'MEMBER', 'Perf Member', 'ACTIVE')`,
      [member, `${member}@metagym.test`],
    );
    await database.query(`INSERT INTO member_profiles (user_id, fitness_goal) VALUES ($1, 'Tăng cơ')`, [member]);

    const token = makeToken(member, 'MEMBER', secret);
    const convId = (await apiCall(baseUrl, '/ai-conversations', token, { method: 'POST', body: {} })).body.data.id;

    // 1. Parallel benchmark: 140ms DB context + 140ms web search -> parallel wall time ~140ms instead of ~280ms
    delayMealQueryMs = 140;
    delayWebMs = 140;
    const parallelRes = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, token, {
      method: 'POST',
      body: { clientRequestId: randomUUID(), content: 'Tra cứu web và trích nguồn về protein cho mình' },
    });
    assert.equal(parallelRes.status, 201);
    assert.match(parallelRes.body.data.reply.content, /\[1\]\(https:\/\/example\.org\/protein\)/);

    const m = metrics.at(-1);
    const sumOfPhases =
      m.phases.dbClaimMs +
      m.phases.contextLoadMs +
      m.phases.webResearchMs +
      m.phases.generationMs +
      m.phases.parseValidateMs +
      m.phases.dbSaveMs;
    const parallelSavingsMs = sumOfPhases - m.totalMs;
    t.diagnostic(
      `B4 parallel benchmark: contextLoadMs=${m.phases.contextLoadMs}ms, webResearchMs=${m.phases.webResearchMs}ms, ` +
        `sequentialSum=${sumOfPhases.toFixed(2)}ms, actualTotalMs=${m.totalMs}ms, saved=${parallelSavingsMs.toFixed(2)}ms`,
    );
    assert.ok(m.phases.contextLoadMs >= 120, `expected contextLoadMs >= 120, got ${m.phases.contextLoadMs}`);
    assert.ok(m.phases.webResearchMs >= 120, `expected webResearchMs >= 120, got ${m.phases.webResearchMs}`);
    assert.ok(
      parallelSavingsMs >= 80,
      `expected parallelization savings >= 80ms (sequential=${sumOfPhases.toFixed(2)}ms, total=${m.totalMs}ms)`,
    );

    // 2. Web search error still degrades cleanly to UNAVAILABLE
    delayMealQueryMs = 0;
    delayWebMs = 0;
    failWebSearch = true;
    const webFailRes = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, token, {
      method: 'POST',
      body: { clientRequestId: randomUUID(), content: 'Tra cứu web về protein khi web lỗi' },
    });
    assert.equal(webFailRes.status, 201);
    assert.match(webFailRes.body.data.reply.content, /chưa tra cứu được web/);
    failWebSearch = false;

    // 3. Context failure still preserves 500 AI_CONTEXT_ERROR even when parallelized with web search
    failMealQuery = true;
    const ctxFailRes = await apiCall(baseUrl, `/ai-conversations/${convId}/messages`, token, {
      method: 'POST',
      body: { clientRequestId: randomUUID(), content: 'Tra cứu web và trích nguồn về protein khi lỗi DB' },
    });
    assert.equal(ctxFailRes.status, 500);
    assert.equal(ctxFailRes.body.error.code, 'AI_CONTEXT_ERROR');
  },
);

test(
  'R4: createApp wires sanitized nullable phase metrics, separates coach orchestration, and gates metrics logging',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const member = randomUUID();
    const coach = randomUUID();
    const relation = randomUUID();
    const exercise = randomUUID();
    const users = [member, coach];
    const secret = 'r4-createapp-observability-secret-32c';

    const collected = [];
    const defaultLogs = [];
    const optInLogs = [];

    const appDefaultLog = createApp({
      database,
      jwtSecret: secret,
      nodeEnv: 'test',
      onAiTurnMetrics: (m) => collected.push(m),
      aiMetricsLogger: (line) => defaultLogs.push(line),
      aiResponder: async () => ({
        content: 'PRIVATE_REPLY_TEXT',
        provider: 'GEMINI',
        modelName: 'gemini-3.5-flash',
        safetyCategory: 'GYM',
      }),
      aiPlanDrafter: async () => {
        await new Promise((r) => setTimeout(r, 25));
        return {
          scope: 'GYM',
          provider: 'GEMINI',
          modelName: 'gemini-3.5-flash',
          answer: 'PRIVATE_COACH_ANSWER',
          plan: {
            title: 'Plan R4',
            goal: 'Strength',
            days: [
              {
                dayNumber: 1,
                title: 'Day 1',
                notes: '',
                exercises: [{ exerciseId: exercise, sets: 3, reps: '10', restSeconds: 60, notes: '' }],
              },
            ],
          },
        };
      },
    });

    const appOptInLog = createApp({
      database,
      jwtSecret: secret,
      nodeEnv: 'test',
      enableAiTurnMetricsLog: true,
      aiMetricsLogger: (line) => optInLogs.push(line),
      aiResponder: async () => ({
        content: 'PRIVATE_OPTIN_REPLY',
        provider: 'GEMINI',
        modelName: 'gemini-3.5-flash',
        safetyCategory: 'GYM',
      }),
    });

    const serverDefault = appDefaultLog.listen(0, '127.0.0.1');
    const serverOptIn = appOptInLog.listen(0, '127.0.0.1');
    await Promise.all([
      new Promise((resolve) => serverDefault.once('listening', resolve)),
      new Promise((resolve) => serverOptIn.once('listening', resolve)),
    ]);

    const baseDefault = `http://127.0.0.1:${serverDefault.address().port}`;
    const baseOptIn = `http://127.0.0.1:${serverOptIn.address().port}`;

    t.after(async () => {
      await Promise.all([
        new Promise((resolve) => serverDefault.close(resolve)),
        new Promise((resolve) => serverOptIn.close(resolve)),
      ]);
      try {
        await cleanupUsers(database, users, { exercises: [exercise] });
      } finally {
        await database.end();
      }
    });

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES ($1, $3, 'hash', 'MEMBER', 'R4 Member', 'ACTIVE'),
              ($2, $4, 'hash', 'COACH', 'R4 Coach', 'ACTIVE')`,
      [member, coach, `${member}@metagym.test`, `${coach}@metagym.test`],
    );
    await database.query(
      `INSERT INTO member_profiles (user_id, fitness_goal, health_notes)
       VALUES ($1, 'Tăng cơ', 'R4_SECRET_HEALTH_NOTE')`,
      [member],
    );
    await database.query('INSERT INTO coach_profiles (user_id) VALUES ($1)', [coach]);
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`,
      [relation, member, coach],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Squat R4', 'Keep brace', 'ACTIVE', $2)`,
      [exercise, coach],
    );

    const memberToken = makeToken(member, 'MEMBER', secret);
    const coachToken = makeToken(coach, 'COACH', secret);

    const memberConvId = (await apiCall(baseDefault, '/ai-conversations', memberToken, { method: 'POST', body: {} })).body.data.id;
    const memberRes = await apiCall(baseDefault, `/ai-conversations/${memberConvId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: randomUUID(), content: 'PRIVATE_MEMBER_PROMPT' },
    });
    assert.equal(memberRes.status, 201);

    const memberMetric = collected.at(-1);
    assert.equal(memberMetric.role, 'MEMBER');
    assert.equal(memberMetric.outcome, 'COMPLETED');
    assert.equal(memberMetric.statusCode, 201);
    assert.ok(memberMetric.phases.dbClaimMs >= 0);
    assert.ok(memberMetric.phases.contextLoadMs >= 0);
    assert.equal(memberMetric.phases.webResearchMs, null);
    assert.equal(memberMetric.phases.coachOrchestrationMs, null);
    assert.ok(memberMetric.phases.generationMs >= 0);
    assert.ok(memberMetric.phases.parseValidateMs >= 0);
    assert.ok(memberMetric.phases.dbSaveMs >= 0);

    const coachConvId = (await apiCall(baseDefault, '/ai-conversations', coachToken, { method: 'POST', body: {} })).body.data.id;
    // Clarifying turn (SELECT_STUDENT): coachOrchestrationMs >= 0, generationMs === null
    const clarifyRes = await apiCall(baseDefault, `/ai-conversations/${coachConvId}/messages`, coachToken, {
      method: 'POST',
      body: {
        clientRequestId: randomUUID(),
        content: 'Tạo giáo án tập luyện',
        coachAction: { type: 'START', kind: 'TRAINING' },
      },
    });
    assert.equal(clarifyRes.status, 201);
    assert.equal(clarifyRes.body.data.reply.coachAction.type, 'SELECT_STUDENT');
    const clarifyMetric = collected.at(-1);
    assert.equal(clarifyMetric.role, 'COACH');
    assert.ok(clarifyMetric.phases.coachOrchestrationMs >= 0);
    assert.equal(clarifyMetric.phases.generationMs, null);
    assert.equal(clarifyMetric.phases.webResearchMs, null);

    // Drafting turn: coachOrchestrationMs >= generationMs >= 20ms
    const draftRes = await apiCall(baseDefault, `/ai-conversations/${coachConvId}/messages`, coachToken, {
      method: 'POST',
      body: {
        clientRequestId: randomUUID(),
        content: 'Tạo giáo án cho học viên tuần này',
        coachAction: { type: 'START', kind: 'TRAINING', memberId: member },
      },
    });
    assert.equal(draftRes.status, 201);
    const draftMetric = collected.at(-1);
    assert.ok(draftMetric.phases.coachOrchestrationMs >= 20);
    assert.ok(draftMetric.phases.generationMs >= 20);
    assert.ok(draftMetric.phases.coachOrchestrationMs >= draftMetric.phases.generationMs);
    assert.equal(draftMetric.phases.webResearchMs, null);

    // Default enableAiTurnMetricsLog=false emits zero logs
    assert.equal(defaultLogs.length, 0);

    // Opt-in enableAiTurnMetricsLog=true logs sanitized JSON with zero PII/prompts/IDs
    const optInConvId = (await apiCall(baseOptIn, '/ai-conversations', memberToken, { method: 'POST', body: {} })).body.data.id;
    const optInReqId = randomUUID();
    const optInRes = await apiCall(baseOptIn, `/ai-conversations/${optInConvId}/messages`, memberToken, {
      method: 'POST',
      body: { clientRequestId: optInReqId, content: 'PRIVATE_OPTIN_PROMPT' },
    });
    assert.equal(optInRes.status, 201);
    assert.equal(optInLogs.length, 1);
    assert.ok(optInLogs[0].startsWith('[AI_TURN_METRICS] '));
    const loggedPayload = JSON.parse(optInLogs[0].slice('[AI_TURN_METRICS] '.length));
    assert.deepEqual(Object.keys(loggedPayload).sort(), [
      'cacheHit',
      'fastPathHit',
      'modelName',
      'outcome',
      'phases',
      'provider',
      'role',
      'statusCode',
      'totalMs',
      'webResearchStatus',
    ]);
    assert.doesNotMatch(
      optInLogs[0],
      new RegExp(`PRIVATE_OPTIN_PROMPT|PRIVATE_OPTIN_REPLY|R4_SECRET_HEALTH_NOTE|@metagym\\.test|${member}|${optInConvId}|${optInReqId}|Bearer`),
    );
  },
);
