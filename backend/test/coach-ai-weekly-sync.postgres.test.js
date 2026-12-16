import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';
import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'coach-ai-weekly-sync-secret-32chars';

function tokenFor(id, role) {
  return jwt.sign({ role, sessionVersion: 0 }, secret, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

async function callApi(baseUrl, path, bearer, method = 'GET', body) {
  const response = await fetch(`${baseUrl}/api/v1${path}`, {
    method,
    headers: {
      ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
      ...(body === undefined ? {} : { 'content-type': 'application/json' }),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  let json = null;
  try {
    json = await response.json();
  } catch {}
  return { status: response.status, json };
}

test(
  'D2: Coach explicitly saves AI proposals to weekly drafts, handles two-way overwrites, slow races, provider errors, renames, and stale cards',
  { skip: !databaseUrl },
  async (t) => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const [coach, memberA, relA, exId1, exId2, foodRice, foodChicken] = Array.from({ length: 7 }, randomUUID);
    const curWeek = resolveCurrentWeekStart();

    const generatedKinds = [];
    let slowGate = null;
    let failMode = null;

    const app = createApp({
      database,
      jwtSecret: secret,
      enableLegacyWrites: false,
      nodeEnv: 'test',
      aiResponder: async () => ({ content: 'OK', provider: 'mock', modelName: 'mock', safetyCategory: 'GYM' }),
      aiPlanDrafter: async (input) => {
        generatedKinds.push('TRAINING');
        if (failMode === '503') {
          const err = new Error('UPSTREAM_HTTP_503');
          err.status = 503;
          throw err;
        }
        if (slowGate) {
          await slowGate;
        }
        return {
          scope: 'GYM',
          answer: 'AI tạo lịch 5 buổi an toàn.',
          plan: {
            weekStart: curWeek,
            title: input.content.includes('Đợt 2') ? 'AI 5 buổi Đợt 2' : 'AI 5 buổi Đợt 1',
            goal: 'Tăng cơ',
            days: [1, 2, 3, 4, 5].map((dayNumber) => ({
              dayNumber,
              title: `Buổi ${dayNumber}`,
              notes: 'Kỹ thuật chuẩn',
              exercises: [{ exerciseId: exId2, sets: 3, reps: '10', restSeconds: 60, notes: '' }],
            })),
          },
        };
      },
      aiNutritionDrafter: async () => (generatedKinds.push('NUTRITION'), {
        scope: 'GYM',
        answer: 'Thực đơn AI tuần này.',
        plan: {
          weekStart: curWeek,
          title: 'Thực đơn AI 1',
          notes: 'Đủ đạm',
          items: [{ day: 1, meal: 'LUNCH', foodId: foodChicken, grams: 200 }],
        },
      }),
    });

    const server = app.listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    const baseUrl = `http://127.0.0.1:${server.address().port}`;
    const coachToken = tokenFor(coach, 'COACH');
    const memberToken = tokenFor(memberA, 'MEMBER');

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await database.query(`DELETE FROM coach_notifications WHERE user_id = $1`, [memberA]);
      await database.query(`DELETE FROM ai_messages WHERE conversation_id IN (SELECT id FROM ai_conversations WHERE user_id = $1)`, [coach]);
      await database.query(`DELETE FROM coach_ai_plan_results WHERE coach_id=$1`, [coach]);
      await database.query(`DELETE FROM ai_conversations WHERE user_id = $1`, [coach]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM nutrition_guide_revisions WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM nutrition_guides WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1))`, [memberA]);
      await database.query(`DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = $1)`, [memberA]);
      await database.query(`DELETE FROM training_plans WHERE member_id = $1`, [memberA]);
      await database.query(`DELETE FROM nutrition_foods WHERE id IN ($1, $2)`, [foodRice, foodChicken]);
      await database.query(`DELETE FROM exercises WHERE id IN ($1, $2)`, [exId1, exId2]);
      await database.query(`DELETE FROM coach_relationships WHERE id = $1`, [relA]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = $1`, [memberA]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id = $1`, [coach]);
      await database.query(`DELETE FROM users WHERE id IN ($1, $2)`, [coach, memberA]);
      await database.end();
    });

    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES ($1, $3, 'hash', 'COACH', 'Coach AI', 'ACTIVE'), ($2, $4, 'hash', 'MEMBER', 'Member A', 'ACTIVE')`,
      [coach, memberA, `${coach}@test.local`, `${memberA}@test.local`],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)`, [coach]);
    await database.query(`INSERT INTO member_profiles (user_id, fitness_goal) VALUES ($1, 'Tăng cơ')`, [memberA]);
    await database.query(`INSERT INTO coach_relationships (id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`, [relA, memberA, coach]);
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Push-up', 'Push', 'ACTIVE', $3), ($2, 'Pull-up', 'Pull', 'ACTIVE', $3)`,
      [exId1, exId2, coach],
    );
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES ($1, 'Cơm gạo lứt', 112, true), ($2, 'Ức gà hấp', 165, true)`,
      [foodRice, foodChicken],
    );

    // Seed an existing published 3-day plan so Member must keep seeing it until final confirm!
    const seedDraft = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: curWeek,
      expectedDraftId: null,
      baselinePublishedId: null,
      payload: {
        title: 'Bản đang áp dụng 3 buổi',
        days: [1, 3, 5].map((d) => ({
          dayNumber: d,
          title: `Buổi ${d}`,
          exercises: [{ exerciseId: exId1, displayOrder: 1, sets: 3, reps: '10' }],
        })),
      },
    });
    const seedPub = await callApi(
      baseUrl,
      `/coach/weekly-plan-drafts/${seedDraft.json.data.draft.id}/publish`,
      coachToken,
      'POST',
      { expectedRevision: 1, idempotencyKey: 'd2-seed-1' },
    );
    assert.equal(seedPub.status, 200);

    // 1. Manual 4-day draft -> AI creates 5-day draft -> replaces old manual draft cleanly, Member still sees 3 days
    const manual4 = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: curWeek,
      expectedDraftId: null,
      baselinePublishedId: seedPub.json.data.published.id,
      payload: {
        title: 'Nháp tay 4 buổi',
        days: [1, 2, 4, 6].map((d) => ({
          dayNumber: d,
          title: `Tay ${d}`,
          exercises: [{ exerciseId: exId1, displayOrder: 1, sets: 3, reps: '10' }],
        })),
      },
    });
    assert.equal(manual4.status, 200);
    const manual4Id = manual4.json.data.draft.id;

    const conv1 = (await callApi(baseUrl, '/ai-conversations', coachToken, 'POST', {})).json.data.id;
    const aiTurn1 = await callApi(baseUrl, `/ai-conversations/${conv1}/messages`, coachToken, 'POST', {
      clientRequestId: randomUUID(),
      content: 'Tạo giáo án tập luyện tuần này',
      coachAction: { type: 'START', kind: 'TRAINING', memberId: memberA, weekStart: curWeek },
    });
    assert.equal(aiTurn1.status, 201, JSON.stringify(aiTurn1.json));
    const aiCard1 = aiTurn1.json.data.reply.coachAction.results[0];
    assert.equal(aiCard1.source, 'AI');
    assert.equal(aiCard1.status, 'PROPOSED');
    assert.equal(aiCard1.draftId, undefined);
    const accept = (card, replaceExisting = false) => callApi(baseUrl, `/coach/ai-plans/${card.id}/save-draft`, coachToken, 'POST', { revision: 1, replaceExisting });
    assert.equal((await callApi(baseUrl, `/coach/ai-plans/${aiCard1.id}/send`, coachToken, 'POST', { revision: 1 })).status, 404);
    assert.equal((await accept(aiCard1)).status, 409);
    const historyBeforeSave = await callApi(baseUrl, `/ai-conversations/${conv1}/messages`, coachToken);
    const pending = historyBeforeSave.json.data.find((m) => m.coachAction?.type === 'PLAN_RESULTS').coachAction.results[0];
    assert.equal(pending.status, 'PROPOSED');
    assert.equal(pending.draftId, undefined);
    const untouched = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans?kind=TRAINING&weekStart=${curWeek}`, coachToken);
    assert.equal(untouched.json.data.draft.id, manual4Id);
    const [saved, replay] = await Promise.all([accept(aiCard1, true), accept(aiCard1, true)]);
    assert.equal(saved.status, 200, JSON.stringify(saved.json));
    assert.equal(saved.json.data.draftId, replay.json.data.draftId);
    aiCard1.draftId = saved.json.data.draftId;
    assert.notEqual(aiCard1.draftId, manual4Id);

    // Old /applications endpoint is retired (410)
    assert.equal(
      (await callApi(baseUrl, `/coach/ai-plans/${aiCard1.draftId}/applications`, coachToken, 'POST', { revision: 1 })).status,
      410,
    );

    // Bundle shows ONLY 1 open draft (5 days AI), Member still sees 3 days
    const bundleAfterAi = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans?kind=TRAINING&weekStart=${curWeek}`, coachToken);
    assert.equal(bundleAfterAi.json.data.draft.id, aiCard1.draftId);
    assert.equal(bundleAfterAi.json.data.draft.payload.days.length, 5);
    assert.equal((await callApi(baseUrl, `/training-plans/me/active?weekStart=${curWeek}`, memberToken)).json.data.days.length, 3);

    // 2. Rename AI draft via manual endpoint -> chat message hydration & profile bundle both reflect new title!
    const renamed = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: curWeek,
      expectedDraftId: aiCard1.draftId,
      expectedRevision: 1,
      payload: {
        ...bundleAfterAi.json.data.draft.payload,
        title: 'AI 5 buổi Đã Đổi Tên',
      },
    });
    assert.equal(renamed.status, 200);
    assert.equal(renamed.json.data.draft.revision, 2);

    const msgsAfterRename = await callApi(baseUrl, `/ai-conversations/${conv1}/messages`, coachToken);
    const hydratedCard = msgsAfterRename.json.data.find((m) => m.coachAction?.type === 'PLAN_RESULTS').coachAction.results[0];
    assert.equal(hydratedCard.title, 'AI 5 buổi Đã Đổi Tên');
    assert.equal(hydratedCard.revision, 2);

    // 3. Provider 503 error -> existing open draft stays intact
    failMode = '503';
    const convFail = (await callApi(baseUrl, '/ai-conversations', coachToken, 'POST', {})).json.data.id;
    const failedTurn = await callApi(baseUrl, `/ai-conversations/${convFail}/messages`, coachToken, 'POST', {
      clientRequestId: randomUUID(),
      content: 'Tạo giáo án tập luyện tuần này',
      coachAction: { type: 'START', kind: 'TRAINING', memberId: memberA, weekStart: curWeek },
    });
    assert.equal(failedTurn.status, 503);
    failMode = null;

    const bundleAfterFail = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans?kind=TRAINING&weekStart=${curWeek}`, coachToken);
    assert.equal(bundleAfterFail.json.data.draft.id, aiCard1.draftId);
    assert.equal(bundleAfterFail.json.data.draft.title, 'AI 5 buổi Đã Đổi Tên');

    // 4. Slow AI race vs manual save -> slow AI returns DRAFT_CONFLICT and NEVER overwrites newer manual edit
    let releaseSlowAi;
    slowGate = new Promise((resolve) => {
      releaseSlowAi = resolve;
    });
    const convSlow = (await callApi(baseUrl, '/ai-conversations', coachToken, 'POST', {})).json.data.id;
    const slowPromise = callApi(baseUrl, `/ai-conversations/${convSlow}/messages`, coachToken, 'POST', {
      clientRequestId: randomUUID(),
      content: 'Tạo giáo án tập luyện tuần này Đợt 2',
      coachAction: { type: 'START', kind: 'TRAINING', memberId: memberA, weekStart: curWeek },
    });

    // Wait briefly so slow AI captures baseline revision=2, then Coach manually edits to revision=3
    await new Promise((r) => setTimeout(r, 80));
    const raceManualEdit = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: curWeek,
      expectedDraftId: aiCard1.draftId,
      expectedRevision: 2,
      payload: {
        ...bundleAfterFail.json.data.draft.payload,
        title: 'Bản tay mới hơn khi AI đang chạy',
      },
    });
    assert.equal(raceManualEdit.status, 200);
    assert.equal(raceManualEdit.json.data.draft.revision, 3);

    releaseSlowAi();
    slowGate = null;
    const slowResult = await slowPromise;
    assert.equal(slowResult.status, 201);
    assert.equal((await accept(slowResult.json.data.reply.coachAction.results[0], true)).status, 409);

    const bundleAfterRace = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans?kind=TRAINING&weekStart=${curWeek}`, coachToken);
    assert.equal(bundleAfterRace.json.data.draft.title, 'Bản tay mới hơn khi AI đang chạy');
    assert.equal(bundleAfterRace.json.data.draft.revision, 3);

    // 5. AI -> Manual overwrite on NUTRITION: AI creates nutrition draft, then manual replaceExisting replaces it;
    //    old AI chat card becomes SUPERSEDED (isStale=true) and cannot send!
    const nutriConv = (await callApi(baseUrl, '/ai-conversations', coachToken, 'POST', {})).json.data.id;
    const nutriAiTurn = await callApi(baseUrl, `/ai-conversations/${nutriConv}/messages`, coachToken, 'POST', {
      clientRequestId: randomUUID(),
      content: 'Lên thực đơn tuần này',
      coachAction: { type: 'START', kind: 'NUTRITION', memberId: memberA, weekStart: curWeek },
    });
    assert.equal(nutriAiTurn.status, 201, JSON.stringify(nutriAiTurn.json));
    assert.equal(nutriAiTurn.json.data.reply.coachAction?.type, 'PLAN_RESULTS', JSON.stringify(nutriAiTurn.json));
    const oldNutriCardId = (await accept(nutriAiTurn.json.data.reply.coachAction.results[0])).json.data.draftId;

    const manualOverwriteNutri = await callApi(baseUrl, `/coach/members/${memberA}/weekly-plans/draft`, coachToken, 'PUT', {
      kind: 'NUTRITION',
      weekStart: curWeek,
      expectedDraftId: oldNutriCardId,
      expectedRevision: 1,
      replaceExisting: true,
      payload: {
        title: 'Thực đơn tay thay thế AI',
        notes: 'Chỉ giữ bản tay mới',
        items: [{ day: 2, meal: 'DINNER', foodId: foodRice, grams: 220 }],
      },
    });
    assert.equal(manualOverwriteNutri.status, 200);
    const newNutriDraftId = manualOverwriteNutri.json.data.draft.id;
    assert.notEqual(newNutriDraftId, oldNutriCardId);

    const nutriMsgs = await callApi(baseUrl, `/ai-conversations/${nutriConv}/messages`, coachToken);
    const oldCardReloaded = nutriMsgs.json.data.find((m) => m.coachAction?.type === 'PLAN_RESULTS').coachAction.results[0];
    assert.equal(oldCardReloaded.status, 'SUPERSEDED');
    assert.equal(oldCardReloaded.isStale, true);
    assert.equal(oldCardReloaded.supersededByDraftId, newNutriDraftId);

    const sendStale = await callApi(baseUrl, `/coach/ai-plans/${oldNutriCardId}/send`, coachToken, 'POST', { revision: 1 });
    assert.equal(sendStale.status, 409);
    assert.equal(sendStale.json.error.code, 'DRAFT_SUPERSEDED');

    // 6. Publish the winning 5-day training draft & verify Member receives it
    const pubWin = await callApi(baseUrl, `/coach/ai-plans/${aiCard1.draftId}/send`, coachToken, 'POST', { revision: 3 });
    assert.equal(pubWin.status, 200);
    assert.equal(pubWin.json.data.status, 'PUBLISHED');
    assert.equal((await callApi(baseUrl, `/training-plans/me/active?weekStart=${curWeek}`, memberToken)).json.data.days.length, 5);
    // Regression: a follow-up selects only the requested kind even after BOTH.
    const bothConv = (await callApi(baseUrl, '/ai-conversations', coachToken, 'POST', {})).json.data.id;
    const both = await callApi(baseUrl, `/ai-conversations/${bothConv}/messages`, coachToken, 'POST', {
      clientRequestId: randomUUID(), content: 'Tạo cả hai giáo án tập luyện và dinh dưỡng tuần này',
      coachAction: { type: 'START', kind: 'BOTH', memberId: memberA, weekStart: curWeek },
    });
    assert.equal(both.status, 201);
    for (const card of both.json.data.reply.coachAction.results) {
      assert.equal((await accept(card, true)).status, 200);
    }
    const snapshot = async (kind) => (await database.query(
      "SELECT row_to_json(d) AS draft FROM coach_weekly_plan_drafts d WHERE member_id=$1 AND kind=$2 AND week_start=$3 AND status='OPEN'",
      [memberA, kind, curWeek],
    )).rows[0].draft;
    for (const [content, changed, preserved] of [
      ['Chỉnh giáo án tập luyện thứ hai giảm còn 2 hiệp', 'TRAINING', 'NUTRITION'],
      ['Chỉnh giáo án tập luyện còn 2 hiệp và giữ nguyên dinh dưỡng', 'TRAINING', 'NUTRITION'],
      ['Chỉnh thực đơn dinh dưỡng, không sửa tập luyện', 'NUTRITION', 'TRAINING'],
      ['Chỉnh giáo án dinh dưỡng, giữ nguyên giáo án tập luyện', 'NUTRITION', 'TRAINING'],
    ]) {
      const before = await snapshot(preserved);
      const original = await snapshot(changed);
      generatedKinds.length = 0;
      const turn = await callApi(baseUrl, `/ai-conversations/${bothConv}/messages`, coachToken, 'POST', {
        clientRequestId: randomUUID(), content,
      });
      assert.equal(turn.status, 201, JSON.stringify(turn.json));
      assert.deepEqual(generatedKinds, [changed], content);
      assert.deepEqual(await snapshot(changed), original, 'AI suggestions must not alter a draft before consent');
      assert.deepEqual(await snapshot(preserved), before, 'Preserved draft must remain byte-for-byte unchanged');
      assert.deepEqual(turn.json.data.reply.coachAction.results.map(r => r.kind), [changed]);
    }
    generatedKinds.length = 0;
    const bothAgain = await callApi(baseUrl, `/ai-conversations/${bothConv}/messages`, coachToken, 'POST', {
      clientRequestId: randomUUID(), content: 'Chỉnh cả hai giáo án tập luyện và dinh dưỡng',
    });
    assert.equal(bothAgain.status, 201);
    assert.deepEqual(generatedKinds.sort(), ['NUTRITION', 'TRAINING']);

  },
);
