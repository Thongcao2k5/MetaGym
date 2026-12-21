import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import http from 'node:http';
import test from 'node:test';
import express from 'express';
import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';
import { createAiConversationsRouter } from '../src/modules/communication/ai-conversations.routes.js';
import { clearAiReplyCache } from '../src/modules/communication/ai-playbooks.js';
import { loadAiUserContext } from '../src/modules/communication/ai-context.js';
import { resolveCurrentWeekStart, getAdjacentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

async function callApi(baseUrl, path, token, method = 'GET', body) {
  const res = await fetch(`${baseUrl}/api/v1${path}`, {
    method,
    headers: {
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...(body === undefined ? {} : { 'content-type': 'application/json' }),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  const raw = await res.text();
  return { status: res.status, json: raw ? JSON.parse(raw) : null };
}

test(
  'D1-D4 Postgres suite: VN day/week boundaries, cache freshness, Member import dedup, Coach safety/ownership & 2-client current update concurrency',
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    clearAiReplyCache();
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const secret = 'phase-d-integration-jwt-secret-32chars';

    const [
      coachA, coachB, memberRich, memberEmpty,
      relARich, relBRichPaused,
      exPush, exSquat, foodOats, foodChicken, foodPeanut,
      planW1, planW2, guideW1, guideW2,
      legacyPlanId, legacyGuideId,
    ] = Array.from({ length: 17 }, randomUUID);

    const tokenFor = (id, role) =>
      jwt.sign({ role, sessionVersion: 0 }, secret, {
        subject: id,
        audience: 'meta-gym-clients',
        issuer: 'meta-gym-api',
        expiresIn: 3600,
      });

    const coachAToken = tokenFor(coachA, 'COACH');
    const coachBToken = tokenFor(coachB, 'COACH');
    const memberRichToken = tokenFor(memberRich, 'MEMBER');
    const memberEmptyToken = tokenFor(memberEmpty, 'MEMBER');

    let responderCalls = 0;
    let lastCapturedContext = null;
    let clockIso = '2026-12-19T23:59:00+07:00'; // Saturday 23:59 VN (Week 2026-12-14)

    const aiApp = express();
    aiApp.use(express.json());
    aiApp.use(
      '/api/v1',
      createAiConversationsRouter({
        database,
        jwtSecret: secret,
        now: () => new Date(clockIso).getTime(),
        aiResponder: async ({ content, context }) => {
          responderCalls += 1;
          lastCapturedContext = structuredClone(context);
          const logs = (context.recentWorkouts ?? []).map((w) => w.notes).join(',');
          const meals = (context.nutrition?.entries ?? []).map((m) => `${m.mealName}:${m.calories ?? 'null'}`).join(',');
          const menuTitle = context.nutrition?.activePlan?.title ?? 'NONE';
          const planTitle = context.activePlan?.title ?? 'NONE';
          const personalCount = (context.selfTraining ?? []).length;
          return {
            content: `[MOCK_D1] today=${context.today}|plan=${planTitle}|menu=${menuTitle}|personal=${personalCount}|workouts=${logs}|meals=${meals}|q=${content}`,
            provider: 'GEMINI',
            modelName: 'gemini-3.5-flash',
            safetyCategory: 'GYM',
          };
        },
      }),
    );

    const weeklyApp = createApp({
      database,
      jwtSecret: secret,
      enableLegacyWrites: false,
      nodeEnv: 'test',
    });

    const aiServer = http.createServer(aiApp);
    const weeklyServer = http.createServer(weeklyApp);
    await Promise.all([
      new Promise((r) => aiServer.listen(0, '127.0.0.1', r)),
      new Promise((r) => weeklyServer.listen(0, '127.0.0.1', r)),
    ]);
    const aiBase = `http://127.0.0.1:${aiServer.address().port}`;
    const weeklyBase = `http://127.0.0.1:${weeklyServer.address().port}`;

    t.after(async () => {
      clearAiReplyCache();
      await Promise.all([
        new Promise((r) => aiServer.close(r)),
        new Promise((r) => weeklyServer.close(r)),
      ]);
      const allUsers = [coachA, coachB, memberRich, memberEmpty];
      const members = [memberRich, memberEmpty];
      await database.query(`DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])`, [allUsers]);
      await database.query(`DELETE FROM coach_weekly_publish_receipts WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM coach_ai_plan_results WHERE coach_id = ANY($1::uuid[])`, [[coachA, coachB]]);
      await database.query(`DELETE FROM ai_messages WHERE conversation_id IN (SELECT id FROM ai_conversations WHERE user_id = ANY($1::uuid[]))`, [allUsers]);
      await database.query(`DELETE FROM ai_conversations WHERE user_id = ANY($1::uuid[])`, [allUsers]);
      await database.query(`DELETE FROM coach_weekly_plan_drafts WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM nutrition_guide_revisions WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM nutrition_guides WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM training_plan_day_meals WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = ANY($1::uuid[])))`, [members]);
      await database.query(`DELETE FROM training_plan_exercises WHERE plan_day_id IN (SELECT id FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = ANY($1::uuid[])))`, [members]);
      await database.query(`DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id = ANY($1::uuid[]))`, [members]);
      await database.query(`DELETE FROM training_plans WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM member_self_training_days WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM workout_logs WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM meal_logs WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM nutrition_foods WHERE id = ANY($1::uuid[])`, [[foodOats, foodChicken, foodPeanut]]);
      await database.query(`DELETE FROM exercises WHERE id = ANY($1::uuid[])`, [[exPush, exSquat]]);
      await database.query(`DELETE FROM coach_relationships WHERE member_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])`, [members]);
      await database.query(`DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])`, [[coachA, coachB]]);
      await database.query(`DELETE FROM users WHERE id = ANY($1::uuid[])`, [allUsers]);
      await database.end();
    });

    // Seed base users, relationships, catalog, profiles
    await database.query(
      `INSERT INTO users (id, email, password_hash, role, full_name, status)
       VALUES
         ($1, $5, 'h', 'COACH', 'Coach Alpha', 'ACTIVE'),
         ($2, $6, 'h', 'COACH', 'Coach Beta', 'ACTIVE'),
         ($3, $7, 'h', 'MEMBER', 'Member Rich', 'ACTIVE'),
         ($4, $8, 'h', 'MEMBER', 'Member Empty', 'ACTIVE')`,
      [
        coachA, coachB, memberRich, memberEmpty,
        `${coachA}@metagym.test`, `${coachB}@metagym.test`, `${memberRich}@metagym.test`, `${memberEmpty}@metagym.test`,
      ],
    );
    await database.query(`INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8), ($2, 8)`, [coachA, coachB]);
    await database.query(
      `INSERT INTO member_profiles (user_id, fitness_goal, weight_kg, height_cm, health_notes, injury_notes, dietary_preferences)
       VALUES
         ($1, 'Sức mạnh an toàn', 70, 175, 'Huyết áp ổn định', 'Đau vai nhẹ', 'Ăn bình thường'),
         ($2, 'Giảm mỡ', 62, 168, NULL, NULL, NULL)`,
      [memberRich, memberEmpty],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at, ended_at, ended_by, end_reason)
       VALUES ($1, $3, $4, 'ACTIVE', now() - interval '30 days', NULL, NULL, NULL),
              ($2, $3, $5, 'ENDED', now() - interval '60 days', now() - interval '31 days', $5, 'Chuyển Coach')`,
      [relARich, relBRichPaused, memberRich, coachA, coachB],
    );
    await database.query(
      `INSERT INTO coach_relationships (id, member_id, coach_id, status, started_at, paused_at, pause_reason)
       VALUES ($1, $2, $3, 'PAUSED', now() - interval '20 days', now() - interval '2 days', 'MEMBERSHIP_EXPIRED')`,
      [randomUUID(), memberEmpty, coachB],
    );
    await database.query(
      `INSERT INTO exercises (id, name, instructions, status, created_by)
       VALUES ($1, 'Incline Push-Up', 'Kiểm soát vai', 'ACTIVE', $3),
              ($2, 'Barbell Squat', 'Gập gối sâu', 'ACTIVE', $3)`,
      [exPush, exSquat, coachA],
    );
    await database.query(
      `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active)
       VALUES ($1, 'Yến mạch cán dẹt', 389, true),
              ($2, 'Ức gà luộc', 165, true),
              ($3, 'Bơ đậu phộng', 588, true)`,
      [foodOats, foodChicken, foodPeanut],
    );

    // Seed Week 1 (2026-12-14) and Week 2 (2026-12-21) active training & nutrition for VN boundary checks
    const week1 = '2026-12-14';
    const week2 = '2026-12-21';
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
       VALUES
         ($1, $3, $4, $5, 'Giáo án Tuần 1', '2026-12-14', '2026-12-14', '2026-12-20', 1, 'ACTIVE', now() - interval '2 days'),
         ($2, $3, $4, $5, 'Giáo án Tuần 2', '2026-12-21', '2026-12-21', '2026-12-27', 2, 'ACTIVE', now() - interval '1 day')`,
      [planW1, planW2, relARich, memberRich, coachA],
    );
    // Saturday 2026-12-19 session in Coach W1 (day 6), Sunday 2026-12-20 is REST day!
    await database.query(
      `INSERT INTO training_plan_days (id, plan_id, day_number, scheduled_date, title)
       VALUES ($1, $3, 6, '2026-12-19', 'Buổi Coach T7'),
              ($2, $4, 1, '2026-12-21', 'Buổi Coach T2 Tuần 2')`,
      [randomUUID(), randomUUID(), planW1, planW2],
    );
    await database.query(
      `INSERT INTO nutrition_guides (id, relationship_id, member_id, coach_id, title, content, meal_items, week_start, version, status, published_at)
       VALUES
         ($1, $3, $4, $5, 'Thực đơn Tuần 1', 'W1 notes', $6::jsonb, '2026-12-14', 1, 'ACTIVE', now() - interval '2 days'),
         ($2, $3, $4, $5, 'Thực đơn Tuần 2', 'W2 notes', $7::jsonb, '2026-12-21', 2, 'ACTIVE', now() - interval '1 day')`,
      [
        guideW1, guideW2, relARich, memberRich, coachA,
        JSON.stringify([{ day: 6, meal: 'LUNCH', foodId: foodChicken, foodName: 'Ức gà luộc', grams: 150, kcalPer100g: 165 }]),
        JSON.stringify([{ day: 1, meal: 'BREAKFAST', foodId: foodOats, foodName: 'Yến mạch cán dẹt', grams: 80, kcalPer100g: 389 }]),
      ],
    );

    // Personal schedule overlaps Saturday 2026-12-19 (prioritized over Coach session)
    const selfDaySat = randomUUID();
    await database.query(
      `INSERT INTO member_self_training_days (id, member_id, plan_date, title, start_time, notes, exercises)
       VALUES ($1, $2, '2026-12-19', 'Lịch cá nhân T7 ưu tiên', '08:00', 'Tự nhập', $3::jsonb)`,
      [selfDaySat, memberRich, JSON.stringify([{ name: 'Push-Up', sets: 4, reps: '12' }])],
    );

    // Partial nutrition journal (one gram-calculated food, one null estimated kcal)
    await database.query(
      `INSERT INTO meal_logs (id, member_id, eaten_at, meal_type, meal_name, quantity, unit, food_id, kcal_per_100g, estimated_calories, notes)
       VALUES
         ($1, $3, '2026-12-19T12:00:00+07:00', 'LUNCH', 'Ức gà cân gram', 200, 'g', $4, 165, NULL, 'Đã cân'),
         ($2, $3, '2026-12-19T15:00:00+07:00', 'SNACK', 'Sinh tố tự pha', 1, 'ly', NULL, NULL, NULL, 'Chưa rõ kcal')`,
      [randomUUID(), randomUUID(), memberRich, foodChicken],
    );

    // Workout & meal logs at 2026-12-20T00:00:30+07:00 (after 23:59 Sat, before 00:01 Sun!)
    await database.query(
      `INSERT INTO workout_logs (id, member_id, performed_at, duration_minutes, completion_level, notes)
       VALUES ($1, $2, '2026-12-20T00:00:30+07:00', 40, 100, 'AFTER_MIDNIGHT_WORKOUT')`,
      [randomUUID(), memberRich],
    );
    await database.query(
      `INSERT INTO meal_logs (id, member_id, eaten_at, meal_type, meal_name, quantity, unit, estimated_calories, notes)
       VALUES ($1, $2, '2026-12-20T00:00:30+07:00', 'SNACK', 'Sữa đêm sau 00:00', 1, 'cốc', 140, 'Sau nửa đêm')`,
      [randomUUID(), memberRich],
    );

    // --- D1 assertions ---
    // 1. Overlapping schedule on 2026-12-19 prefers personal over Coach, Sunday 2026-12-20 rest day stays empty
    const convSat = (await callApi(aiBase, '/ai-conversations', memberRichToken, 'POST', {})).json.data.id;
    const satScheduled = await callApi(aiBase, `/ai-conversations/${convSat}/messages`, memberRichToken, 'POST', {
      content: 'Hôm nay tập gì?',
      clientRequestId: randomUUID(),
    });
    assert.equal(satScheduled.status, 201);
    assert.match(satScheduled.json.data.reply.content, /lịch tập cá nhân/i);
    assert.match(satScheduled.json.data.reply.content, /Lịch cá nhân T7 ưu tiên/);

    // 2. Clock = 2026-12-19T23:59:00+07:00: AFTER_MIDNIGHT_WORKOUT & Sữa đêm must NOT leak before midnight!
    const qContext = 'Đọc hồ sơ ăn uống và tập luyện giúp mình';
    const d1Conv1 = (await callApi(aiBase, '/ai-conversations', memberRichToken, 'POST', {})).json.data.id;
    const at2359 = await callApi(aiBase, `/ai-conversations/${d1Conv1}/messages`, memberRichToken, 'POST', {
      content: qContext,
      clientRequestId: randomUUID(),
    });
    assert.equal(at2359.status, 201);
    assert.match(at2359.json.data.reply.content, /today=2026-12-19/);
    assert.match(at2359.json.data.reply.content, /plan=Giáo án Tuần 1/);
    assert.match(at2359.json.data.reply.content, /menu=Thực đơn Tuần 1/);
    assert.match(at2359.json.data.reply.content, /Sinh tố tự pha:null/);
    assert.doesNotMatch(at2359.json.data.reply.content, /AFTER_MIDNIGHT_WORKOUT|Sữa đêm/);
    assert.equal(lastCapturedContext.nutrition.entries.find((e) => e.mealName === 'Ức gà cân gram')?.calories, 330);

    // 3. Cross midnight 23:59 -> 00:01 (Sat -> Sun, same week): today switches to 2026-12-20, midnight logs appear, rest day returns no invented session
    clockIso = '2026-12-20T00:01:00+07:00';
    const d1ConvSun = (await callApi(aiBase, '/ai-conversations', memberRichToken, 'POST', {})).json.data.id;
    const at0001Sun = await callApi(aiBase, `/ai-conversations/${d1ConvSun}/messages`, memberRichToken, 'POST', {
      content: qContext,
      clientRequestId: randomUUID(),
    });
    assert.equal(at0001Sun.status, 201);
    assert.match(at0001Sun.json.data.reply.content, /today=2026-12-20/);
    assert.match(at0001Sun.json.data.reply.content, /AFTER_MIDNIGHT_WORKOUT/);
    assert.match(at0001Sun.json.data.reply.content, /Sữa đêm sau 00:00:140/);
    assert.match(at0001Sun.json.data.reply.content, /plan=Giáo án Tuần 1/);

    const restDayReply = await callApi(aiBase, `/ai-conversations/${d1ConvSun}/messages`, memberRichToken, 'POST', {
      content: 'Hôm nay tập gì?',
      clientRequestId: randomUUID(),
    });
    assert.equal(restDayReply.status, 201);
    assert.equal(restDayReply.json.data.reply.workoutSuggestion, null);
    assert.match(restDayReply.json.data.reply.content, /chưa có buổi tập|không tự thêm bài/i);

    // 4. Edit nutrition menu + self-training schedule -> BOTH existing conv (with history) and new conv reflect updated data!
    await database.query(`UPDATE nutrition_guides SET title = 'Thực đơn Tuần 1 ĐÃ SỬA' WHERE id = $1`, [guideW1]);
    await database.query(
      `INSERT INTO member_self_training_days (id, member_id, plan_date, title, start_time, exercises)
       VALUES ($1, $2, '2026-12-20', 'Buổi CN mới thêm', '16:00', $3::jsonb)`,
      [randomUUID(), memberRich, JSON.stringify([{ name: 'Plank', sets: 3, reps: '45s' }])],
    );
    const repeatOldConv = await callApi(aiBase, `/ai-conversations/${d1ConvSun}/messages`, memberRichToken, 'POST', {
      content: qContext,
      clientRequestId: randomUUID(),
    });
    const d1ConvSunNew = (await callApi(aiBase, '/ai-conversations', memberRichToken, 'POST', {})).json.data.id;
    const repeatNewConv = await callApi(aiBase, `/ai-conversations/${d1ConvSunNew}/messages`, memberRichToken, 'POST', {
      content: qContext,
      clientRequestId: randomUUID(),
    });
    assert.match(repeatOldConv.json.data.reply.content, /menu=Thực đơn Tuần 1 ĐÃ SỬA/);
    assert.match(repeatNewConv.json.data.reply.content, /menu=Thực đơn Tuần 1 ĐÃ SỬA/);
    assert.match(repeatNewConv.json.data.reply.content, /personal=2/);

    // 5. Account switch isolation (memberEmpty asks exact same question, sees NONE / empty)
    const emptyConv = (await callApi(aiBase, '/ai-conversations', memberEmptyToken, 'POST', {})).json.data.id;
    const emptyRes = await callApi(aiBase, `/ai-conversations/${emptyConv}/messages`, memberEmptyToken, 'POST', {
      content: qContext,
      clientRequestId: randomUUID(),
    });
    assert.equal(emptyRes.status, 201);
    assert.match(emptyRes.json.data.reply.content, /plan=NONE\|menu=NONE\|personal=0/);

    // 6. Cross CN 23:59 -> T2 00:01 VN: week flips 2026-12-14 -> 2026-12-21, Week 2 plan & menu activate!
    clockIso = '2026-12-20T23:59:00+07:00';
    const cnConv = (await callApi(aiBase, '/ai-conversations', memberRichToken, 'POST', {})).json.data.id;
    const cnReply = await callApi(aiBase, `/ai-conversations/${cnConv}/messages`, memberRichToken, 'POST', {
      content: 'Kiểm tra ranh giới tuần',
      clientRequestId: randomUUID(),
    });
    assert.match(cnReply.json.data.reply.content, /today=2026-12-20\|plan=Giáo án Tuần 1\|menu=Thực đơn Tuần 1 ĐÃ SỬA/);

    clockIso = '2026-12-21T00:01:00+07:00';
    const t2Conv = (await callApi(aiBase, '/ai-conversations', memberRichToken, 'POST', {})).json.data.id;
    const t2Reply = await callApi(aiBase, `/ai-conversations/${t2Conv}/messages`, memberRichToken, 'POST', {
      content: 'Kiểm tra ranh giới tuần',
      clientRequestId: randomUUID(),
    });
    assert.match(t2Reply.json.data.reply.content, /today=2026-12-21\|plan=Giáo án Tuần 2\|menu=Thực đơn Tuần 2/);

    // 7. DB context error is NOT treated as empty schedule
    await assert.rejects(
      loadAiUserContext(
        {
          query: async (sql) => {
            if (sql.includes('FROM member_self_training_days')) throw new Error('DB_CONTEXT_DOWN');
            return { rows: [] };
          },
        },
        { id: memberRich, role: 'MEMBER' },
        new Date(clockIso),
      ),
      /DB_CONTEXT_DOWN/,
    );

    // --- D2 assertions: Member imports tomorrow's 3-exercise session & breakfast with retries ---
    const vnTomorrow = new Date(Date.now() + 86_400_000).toLocaleDateString('en-CA', { timeZone: 'Asia/Ho_Chi_Minh' });
    const workoutImport = {
      planDate: vnTomorrow,
      title: 'Buổi thân trên AI D2',
      startTime: '18:00',
      notes: 'AI D2',
      deduplicate: true,
      exercises: [
        { name: 'Incline Push-Up', sets: 3, reps: '10-12' },
        { name: 'Seated Row', sets: 3, reps: '10-12' },
        { name: 'Face Pull', sets: 3, reps: '15' },
      ],
    };
    const wImports = await Promise.all([
      callApi(weeklyBase, '/member/self-training-days', memberRichToken, 'POST', workoutImport),
      callApi(weeklyBase, '/member/self-training-days', memberRichToken, 'POST', workoutImport),
    ]);
    assert.deepEqual(wImports.map((r) => r.status).sort(), [200, 201]);
    assert.equal(wImports[0].json.data.id, wImports[1].json.data.id);
    assert.equal(wImports[0].json.data.exercises.length, 3);
    const satRowAfterImport = (
      await database.query(`SELECT title, notes FROM member_self_training_days WHERE id = $1`, [selfDaySat])
    ).rows[0];
    assert.equal(satRowAfterImport.title, 'Lịch cá nhân T7 ưu tiên');
    assert.equal(satRowAfterImport.notes, 'Tự nhập');

    // --- D3 & D4 assertions: Two independent HTTP clients + open draft + direct current update + legacy NULL ---
    // /me/active uses the real VN week, independently of the AI clock in D1-D2.
    const curWeekNow = resolveCurrentWeekStart();
    const seededPlans = new Map([[week1, planW1], [week2, planW2]]);
    const [futureWeek, futureOtherWeek] = [2, 3, 4, 5]
      .map((offset) => getAdjacentWeekStart(curWeekNow, offset))
      .filter((week) => !seededPlans.has(week));

    // Legacy week_start IS NULL vs current week precedence + fallback
    const currentPlanId = seededPlans.get(curWeekNow) ?? randomUUID();
    if (!seededPlans.has(curWeekNow)) {
      await database.query(
        `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
         VALUES ($1, $2, $3, $4, 'Current VN week', $5::date, $5::date, $5::date + 6, 3, 'ACTIVE', now())`,
        [currentPlanId, relARich, memberRich, coachA, curWeekNow],
      );
    }
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'Giáo án Legacy NULL D4', NULL, NULL, NULL, 10, 'ACTIVE', now())`,
      [legacyPlanId, relARich, memberRich, coachA],
    );
    await database.query(
      `INSERT INTO nutrition_guides (id, relationship_id, member_id, coach_id, title, content, meal_items, week_start, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'Thực đơn Legacy NULL D4', 'Legacy', '[]'::jsonb, NULL, 10, 'ACTIVE', now())`,
      [legacyGuideId, relARich, memberRich, coachA],
    );
    const weekSpecificWins = await callApi(weeklyBase, `/training-plans/me/active`, memberRichToken);
    assert.equal(weekSpecificWins.status, 200);
    assert.equal(weekSpecificWins.json.data.id, currentPlanId, 'Week-mapped ACTIVE plan must win over legacy NULL row');
    const explicitEmptyWeek = await callApi(weeklyBase, `/training-plans/me/active?weekStart=${futureWeek}`, memberRichToken);
    assert.equal(explicitEmptyWeek.status, 200);
    assert.equal(explicitEmptyWeek.json.data, null, 'Explicit empty week must not leak legacy NULL plan');
    // Without current-week plan, default /me/active falls back cleanly to legacy NULL plan
    await database.query(`UPDATE training_plans SET status = 'ARCHIVED', archived_at = now() WHERE id = $1`, [currentPlanId]);
    const legacyFallbackTraining = await callApi(weeklyBase, `/training-plans/me/active`, memberRichToken);
    assert.equal(legacyFallbackTraining.status, 200);
    assert.equal(legacyFallbackTraining.json.data.id, legacyPlanId, 'Default /me/active falls back to legacy NULL plan when current week has none');
    await database.query(`UPDATE training_plans SET status = 'ACTIVE', archived_at = NULL WHERE id = $1`, [currentPlanId]);

    // Transferred / ENDED Coach B cannot read bundle (404), and PAUSED Coach B cannot mutate draft (403)
    assert.equal(
      (await callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans?kind=TRAINING&weekStart=${futureWeek}`, coachBToken)).status,
      404,
    );
    assert.equal(
      (
        await callApi(weeklyBase, `/coach/members/${memberEmpty}/weekly-plans/draft`, coachBToken, 'PUT', {
          kind: 'TRAINING',
          weekStart: futureWeek,
          expectedDraftId: null,
          baselinePublishedId: null,
          payload: {
            title: 'Paused forbidden',
            days: [{ dayNumber: 1, title: 'D1', exercises: [{ exerciseId: exPush, displayOrder: 1, sets: 3, reps: '10' }] }],
          },
        })
      ).status,
      403,
    );

    // Client A and Client B race to create draft from empty on futureWeek
    const trDraftPayload = (title, exId = exPush) => ({
      title,
      goal: 'Kiểm thử D4',
      days: [{ dayNumber: 1, title: 'Ngày 1', exercises: [{ exerciseId: exId, displayOrder: 1, sets: 3, reps: '10', restSeconds: 60 }] }],
    });
    const raceCreate = await Promise.all([
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/draft`, coachAToken, 'PUT', {
        kind: 'TRAINING', weekStart: futureWeek, expectedDraftId: null, baselinePublishedId: null,
        payload: trDraftPayload('Client A tạo trước'),
      }),
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/draft`, coachAToken, 'PUT', {
        kind: 'TRAINING', weekStart: futureWeek, expectedDraftId: null, baselinePublishedId: null,
        payload: trDraftPayload('Client B tạo sau'),
      }),
    ]);
    assert.deepEqual(raceCreate.map((r) => r.status).sort(), [200, 409]);
    const openDraftId = raceCreate.find((r) => r.status === 200).json.data.draft.id;

    // Seed an ACTIVE published plan on futureWeek & futureOtherWeek + NUTRITION to verify direct current-update + preservation
    const [otherWeekPlanId, pubTrV1, pubNuV1] = [randomUUID(), randomUUID(), randomUUID()];
    await database.query(
      `INSERT INTO training_plans (id, relationship_id, member_id, coach_id, title, week_start, start_date, end_date, version, status, published_at)
       VALUES ($1, $4, $5, $6, 'Tuần khác giữ nguyên', $3, $3, ($3::date + 6), 11, 'ACTIVE', now()),
              ($2, $4, $5, $6, 'Bản hiện tại V1', $7, $7, ($7::date + 6), 12, 'ACTIVE', now())`,
      [otherWeekPlanId, pubTrV1, futureOtherWeek, relARich, memberRich, coachA, futureWeek],
    );
    await database.query(
      `INSERT INTO nutrition_guides (id, relationship_id, member_id, coach_id, title, content, meal_items, week_start, version, status, published_at)
       VALUES ($1, $2, $3, $4, 'Thực đơn hiện tại V1', 'Gốc', $5::jsonb, $6, 11, 'ACTIVE', now())`,
      [pubNuV1, relARich, memberRich, coachA, JSON.stringify([{ day: 1, meal: 'LUNCH', foodId: foodChicken, grams: 150 }]), futureWeek],
    );

    // CRITICAL D4 INVARIANT: An OPEN training draft exists (`openDraftId`, rev 1).
    // Now Coach directly previews & updates the PUBLISHED current plan via /current/preview & /current/update!
    // Must succeed, preserve the OPEN draft (with bumped revision), keep stale draft client blocked (409), AND replay idempotencyKey!
    const currentChanges = {
      kind: 'TRAINING',
      weekStart: futureWeek,
      baselinePublishedId: pubTrV1,
      payload: trDraftPayload('Bản hiện tại V2 (sửa trực tiếp)'),
    };
    const curPreview = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/preview`,
      coachAToken,
      'POST',
      currentChanges,
    );
    assert.equal(curPreview.status, 200, JSON.stringify(curPreview.json));
    assert.equal(curPreview.json.data.canPublish, true);

    const openDraftBeforeUpdate = (
      await database.query(`SELECT status, revision, title FROM coach_weekly_plan_drafts WHERE id = $1`, [openDraftId])
    ).rows[0];
    assert.equal(openDraftBeforeUpdate.status, 'OPEN');
    assert.equal(openDraftBeforeUpdate.revision, 1);

    const directKey = `cur-upd-${randomUUID()}`;
    const curUpdate1 = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/update`,
      coachAToken,
      'POST',
      { ...currentChanges, idempotencyKey: directKey },
    );
    assert.equal(curUpdate1.status, 200, `Expected 200 even with open draft: ${JSON.stringify(curUpdate1.json)}`);
    const pubTrV2Id = curUpdate1.json.data.published.id;
    assert.notEqual(pubTrV2Id, pubTrV1);

    // Retrying exact same /current/update with same idempotencyKey (simulating lost network response) MUST replay 200 alreadyPublished!
    const curUpdateReplay = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/update`,
      coachAToken,
      'POST',
      { ...currentChanges, idempotencyKey: directKey },
    );
    assert.equal(curUpdateReplay.status, 200, `Expected idempotent replay 200: ${JSON.stringify(curUpdateReplay.json)}`);
    assert.equal(curUpdateReplay.json.data.alreadyPublished, true);
    assert.equal(curUpdateReplay.json.data.published.id, pubTrV2Id);

    // D4 Round 2 (TRAINING): reusing directKey with changed payload OR changed baseline MUST fail 409 (never false 200)
    const trNotifBeforeReplay = (
      await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberRich])
    ).rows[0].cnt;
    const trVersionBeforeReplay = (
      await database.query(`SELECT COALESCE(MAX(version), 0)::int AS ver FROM training_plans WHERE member_id = $1`, [memberRich])
    ).rows[0].ver;

    const trMismatchPayload = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/update`,
      coachAToken,
      'POST',
      { ...currentChanges, payload: trDraftPayload('changed payload'), idempotencyKey: directKey },
    );
    assert.equal(trMismatchPayload.status, 409, `Expected 409 when payload differs on same key: ${JSON.stringify(trMismatchPayload.json)}`);
    assert.equal(trMismatchPayload.json.error.code, 'IDEMPOTENCY_KEY_CONFLICT');

    const trMismatchBaseline = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/update`,
      coachAToken,
      'POST',
      { ...currentChanges, baselinePublishedId: pubTrV2Id, idempotencyKey: directKey },
    );
    assert.equal(trMismatchBaseline.status, 409, `Expected 409 when baseline differs on same key: ${JSON.stringify(trMismatchBaseline.json)}`);
    assert.equal(trMismatchBaseline.json.error.code, 'IDEMPOTENCY_KEY_CONFLICT');

    // D4 Round 2 (TRAINING): retry with reordered JSON keys MUST replay 200 alreadyPublished with NO version/revision/notification bump!
    const trReorderedPayload = {
      days: [
        {
          exercises: [
            {
              restSeconds: 60,
              reps: '10',
              sets: 3,
              displayOrder: 1,
              exerciseId: exPush,
            },
          ],
          title: 'Ngày 1',
          dayNumber: 1,
        },
      ],
      goal: 'Kiểm thử D4',
      title: 'Bản hiện tại V2 (sửa trực tiếp)',
    };
    const trReorderedReplay = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/update`,
      coachAToken,
      'POST',
      { ...currentChanges, payload: trReorderedPayload, idempotencyKey: directKey },
    );
    assert.equal(trReorderedReplay.status, 200, `Expected 200 on reordered JSON keys replay: ${JSON.stringify(trReorderedReplay.json)}`);
    assert.equal(trReorderedReplay.json.data.alreadyPublished, true);
    assert.equal(trReorderedReplay.json.data.published.id, pubTrV2Id);
    assert.equal(
      (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberRich])).rows[0].cnt,
      trNotifBeforeReplay,
    );
    assert.equal(
      (await database.query(`SELECT COALESCE(MAX(version), 0)::int AS ver FROM training_plans WHERE member_id = $1`, [memberRich])).rows[0].ver,
      trVersionBeforeReplay,
    );

    // Existing OPEN draft MUST still exist OPEN, with revision bumped so stale rev=1 cannot silently overwrite pubTrV2!
    const openDraftAfterUpdate = (
      await database.query(`SELECT status, revision, title FROM coach_weekly_plan_drafts WHERE id = $1`, [openDraftId])
    ).rows[0];
    assert.equal(openDraftAfterUpdate.status, 'OPEN', 'Direct current update must preserve open draft');
    assert.ok(openDraftAfterUpdate.revision > 1, 'Open draft revision must bump when published baseline changes');

    const staleDraftPublish = await callApi(
      weeklyBase,
      `/coach/weekly-plan-drafts/${openDraftId}/publish`,
      coachAToken,
      'POST',
      { expectedRevision: 1, idempotencyKey: `pub-stale-${randomUUID()}` },
    );
    assert.equal(staleDraftPublish.status, 409, 'Stale open draft holding rev=1 must be rejected after direct current update');
    assert.equal(staleDraftPublish.json.error.code, 'REVISION_CONFLICT');

    // Nutrition direct current update + lost-response replay + D3 profile update advisory check
    await database.query(
      `UPDATE member_profiles SET injury_notes = 'Chấn thương đầu gối nặng, tránh Squat' WHERE user_id = $1`,
      [memberRich],
    );
    const kneeDraftRes = await callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/draft`, coachAToken, 'PUT', {
      kind: 'TRAINING',
      weekStart: futureWeek,
      expectedDraftId: openDraftId,
      expectedRevision: openDraftAfterUpdate.revision,
      payload: trDraftPayload('Nháp có Squat sau đổi hồ sơ', exSquat),
    });
    assert.equal(kneeDraftRes.status, 200);
    const kneePreview = await callApi(weeklyBase, `/coach/weekly-plan-drafts/${openDraftId}/preview`, coachAToken);
    assert.equal(kneePreview.status, 200);
    assert.equal(kneePreview.json.data.hasBlockingDanger, true);
    assert.equal(kneePreview.json.data.canPublish, true, 'Health warning remains advisory for Coach');

    // Concurrent direct current updates on Nutrition: 1 wins (200), 1 gets 409 STALE_WEEK_STATE; winner's retry replays 200
    const nuKeyA = `nu-a-${randomUUID()}`;
    const nuKeyB = `nu-b-${randomUUID()}`;
    const nuChanges = {
      kind: 'NUTRITION',
      weekStart: futureWeek,
      baselinePublishedId: pubNuV1,
      payload: { title: 'Thực đơn hiện tại V2', notes: 'Mới', items: [{ day: 1, meal: 'LUNCH', foodId: foodChicken, grams: 220 }] },
    };
    const [nuRaceA, nuRaceB] = await Promise.all([
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', { ...nuChanges, idempotencyKey: nuKeyA }),
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', { ...nuChanges, idempotencyKey: nuKeyB }),
    ]);
    assert.deepEqual([nuRaceA.status, nuRaceB.status].sort(), [200, 409]);
    const winnerKey = nuRaceA.status === 200 ? nuKeyA : nuKeyB;
    const winnerPubId = (nuRaceA.status === 200 ? nuRaceA : nuRaceB).json.data.published.id;
    const nuReplay = await callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
      ...nuChanges,
      idempotencyKey: winnerKey,
    });
    assert.equal(nuReplay.status, 200);
    assert.equal(nuReplay.json.data.alreadyPublished, true);
    assert.equal(nuReplay.json.data.published.id, winnerPubId);

    // D4 Round 2 (NUTRITION): changed payload OR changed baseline with winnerKey -> 409 IDEMPOTENCY_KEY_CONFLICT
    const nuNotifBeforeReplay = (
      await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberRich])
    ).rows[0].cnt;
    const nuVersionBeforeReplay = (
      await database.query(`SELECT COALESCE(MAX(version), 0)::int AS ver FROM nutrition_guides WHERE member_id = $1`, [memberRich])
    ).rows[0].ver;

    const nuMismatchPayload = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/update`,
      coachAToken,
      'POST',
      {
        ...nuChanges,
        payload: { title: 'Thực đơn đổi nội dung', notes: 'Mới', items: [{ day: 1, meal: 'LUNCH', foodId: foodChicken, grams: 250 }] },
        idempotencyKey: winnerKey,
      },
    );
    assert.equal(nuMismatchPayload.status, 409, `Expected 409 when nutrition payload differs: ${JSON.stringify(nuMismatchPayload.json)}`);
    assert.equal(nuMismatchPayload.json.error.code, 'IDEMPOTENCY_KEY_CONFLICT');

    const nuMismatchBaseline = await callApi(
      weeklyBase,
      `/coach/members/${memberRich}/weekly-plans/current/update`,
      coachAToken,
      'POST',
      { ...nuChanges, baselinePublishedId: winnerPubId, idempotencyKey: winnerKey },
    );
    assert.equal(nuMismatchBaseline.status, 409, `Expected 409 when nutrition baseline differs: ${JSON.stringify(nuMismatchBaseline.json)}`);
    assert.equal(nuMismatchBaseline.json.error.code, 'IDEMPOTENCY_KEY_CONFLICT');

    // D4 Round 2 (NUTRITION): retry with reordered JSON keys -> 200 alreadyPublished, no version or notification bump
    const nuReorderedPayload = {
      items: [{ grams: 220, foodId: foodChicken, meal: 'LUNCH', day: 1 }],
      notes: 'Mới',
      title: 'Thực đơn hiện tại V2',
    };
    const nuReorderedReplay = await callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
      ...nuChanges,
      payload: nuReorderedPayload,
      idempotencyKey: winnerKey,
    });
    assert.equal(nuReorderedReplay.status, 200);
    assert.equal(nuReorderedReplay.json.data.alreadyPublished, true);
    assert.equal(nuReorderedReplay.json.data.published.id, winnerPubId);
    assert.equal(
      (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE user_id = $1`, [memberRich])).rows[0].cnt,
      nuNotifBeforeReplay,
    );
    assert.equal(
      (await database.query(`SELECT COALESCE(MAX(version), 0)::int AS ver FROM nutrition_guides WHERE member_id = $1`, [memberRich])).rows[0].ver,
      nuVersionBeforeReplay,
    );

    // D4 Round 2: Concurrent identical same-key /current/update requests (TRAINING V2->V3 and NUTRITION V2->V3)
    const trRevBeforeConcurrent = (
      await database.query(`SELECT revision FROM coach_weekly_plan_drafts WHERE id = $1`, [openDraftId])
    ).rows[0].revision;
    const trConcurrentKey = `tr-same-${randomUUID()}`;
    const trV3PayloadA = trDraftPayload('Bản hiện tại V3 đồng thời');
    const trV3PayloadB = {
      days: [
        {
          exercises: [{ restSeconds: 60, reps: '10', sets: 3, displayOrder: 1, exerciseId: exPush }],
          title: 'Ngày 1',
          dayNumber: 1,
        },
      ],
      goal: 'Kiểm thử D4',
      title: 'Bản hiện tại V3 đồng thời',
    };
    const [trDup1, trDup2] = await Promise.all([
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
        kind: 'TRAINING',
        weekStart: futureWeek,
        baselinePublishedId: pubTrV2Id,
        payload: trV3PayloadA,
        idempotencyKey: trConcurrentKey,
      }),
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
        kind: 'TRAINING',
        weekStart: futureWeek,
        baselinePublishedId: pubTrV2Id,
        payload: trV3PayloadB,
        idempotencyKey: trConcurrentKey,
      }),
    ]);
    assert.equal(trDup1.status, 200, JSON.stringify(trDup1.json));
    assert.equal(trDup2.status, 200, JSON.stringify(trDup2.json));
    assert.deepEqual([trDup1.json.data.alreadyPublished, trDup2.json.data.alreadyPublished].sort(), [false, true]);
    const pubTrV3Id = trDup1.json.data.published.id;
    assert.equal(trDup2.json.data.published.id, pubTrV3Id);
    assert.equal(
      (await database.query(`SELECT revision FROM coach_weekly_plan_drafts WHERE id = $1`, [openDraftId])).rows[0].revision,
      trRevBeforeConcurrent + 1,
      'Concurrent same-key /current/update must bump open draft revision exactly once',
    );
    assert.equal(
      (await database.query(`SELECT COUNT(*)::int AS cnt FROM coach_notifications WHERE subject_id = $1`, [pubTrV3Id])).rows[0].cnt <= 1,
      true,
      'Concurrent same-key update must never create duplicate notifications',
    );

    const nuConcurrentKey = `nu-same-${randomUUID()}`;
    const [nuDup1, nuDup2] = await Promise.all([
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
        kind: 'NUTRITION',
        weekStart: futureWeek,
        baselinePublishedId: winnerPubId,
        payload: { title: 'Thực đơn V3 đồng thời', notes: 'Chuẩn', items: [{ day: 1, meal: 'LUNCH', foodId: foodChicken, grams: 240 }] },
        idempotencyKey: nuConcurrentKey,
      }),
      callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
        kind: 'NUTRITION',
        weekStart: futureWeek,
        baselinePublishedId: winnerPubId,
        payload: { items: [{ grams: 240, foodId: foodChicken, meal: 'LUNCH', day: 1 }], notes: 'Chuẩn', title: 'Thực đơn V3 đồng thời' },
        idempotencyKey: nuConcurrentKey,
      }),
    ]);
    assert.equal(nuDup1.status, 200, JSON.stringify(nuDup1.json));
    assert.equal(nuDup2.status, 200, JSON.stringify(nuDup2.json));
    assert.deepEqual([nuDup1.json.data.alreadyPublished, nuDup2.json.data.alreadyPublished].sort(), [false, true]);
    assert.equal(nuDup2.json.data.published.id, nuDup1.json.data.published.id);

    // D4 Round 2: Distinguish DRAFT_PUBLISH receipts from CURRENT_UPDATE receipts + handle legacy receipts safely
    const currentOpenRev = (
      await database.query(`SELECT revision FROM coach_weekly_plan_drafts WHERE id = $1`, [openDraftId])
    ).rows[0].revision;
    const draftPubKey = `draft-pub-${randomUUID()}`;
    const draftPubRes = await callApi(weeklyBase, `/coach/weekly-plan-drafts/${openDraftId}/publish`, coachAToken, 'POST', {
      expectedRevision: currentOpenRev,
      idempotencyKey: draftPubKey,
    });
    assert.equal(draftPubRes.status, 200, JSON.stringify(draftPubRes.json));
    const pubTrV4Id = draftPubRes.json.data.published.id;

    const draftReceiptRow = (
      await database.query(`SELECT metadata FROM coach_weekly_publish_receipts WHERE id = $1`, [openDraftId])
    ).rows[0];
    assert.equal(draftReceiptRow.metadata.operation_type, 'DRAFT_PUBLISH');

    // Reusing DRAFT_PUBLISH key on /current/update must return 409 IDEMPOTENCY_KEY_CONFLICT (never replay 200)
    const crossOpToUpdate = await callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
      kind: 'TRAINING',
      weekStart: futureWeek,
      baselinePublishedId: pubTrV4Id,
      payload: trDraftPayload('Nháp có Squat sau đổi hồ sơ', exSquat),
      idempotencyKey: draftPubKey,
    });
    assert.equal(crossOpToUpdate.status, 409);
    assert.equal(crossOpToUpdate.json.error.code, 'IDEMPOTENCY_KEY_CONFLICT');

    // Reusing CURRENT_UPDATE receipt id on /weekly-plan-drafts/:id/publish must NOT replay as a draft receipt
    const curReceiptRow = (
      await database.query(
        `SELECT id, metadata FROM coach_weekly_publish_receipts WHERE published_id = $1`,
        [pubTrV3Id],
      )
    ).rows[0];
    assert.equal(curReceiptRow.metadata.operation_type, 'CURRENT_UPDATE');
    assert.equal(curReceiptRow.metadata.baseline_published_id, pubTrV2Id);
    assert.match(curReceiptRow.metadata.request_fingerprint, /^[0-9a-f]{64}$/);
    assert.equal('payload' in curReceiptRow.metadata, false);
    assert.equal('health_notes' in curReceiptRow.metadata, false);
    assert.equal('injury_notes' in curReceiptRow.metadata, false);

    const crossOpToDraft = await callApi(weeklyBase, `/coach/weekly-plan-drafts/${curReceiptRow.id}/publish`, coachAToken, 'POST', {
      expectedRevision: 1,
      idempotencyKey: trConcurrentKey,
    });
    assert.equal(crossOpToDraft.status, 404);

    // Simulated legacy receipt without request_fingerprint or operation_type must return 409 IDEMPOTENCY_KEY_CONFLICT (never false 200)
    const legacyReceiptId = randomUUID();
    const legacyPubId = randomUUID();
    const legacyKey = `legacy-cur-${randomUUID()}`;
    await database.query(
      `INSERT INTO coach_weekly_publish_receipts (id, coach_id, member_id, published_id, metadata)
       VALUES ($1, $2, $3, $4, $5::jsonb)`,
      [
        legacyReceiptId,
        coachA,
        memberRich,
        legacyPubId,
        JSON.stringify({
          id: legacyReceiptId,
          relationship_id: relARich,
          member_id: memberRich,
          coach_id: coachA,
          kind: 'TRAINING',
          week_start_str: futureWeek,
          status: 'PUBLISHED',
          source: 'MANUAL',
          title: 'Legacy Receipt',
          last_publish_request_id: legacyKey,
          baseline_published_id: pubTrV4Id,
          published_plan_id: legacyPubId,
          revision: 1,
        }),
      ],
    );
    const legacyCollision = await callApi(weeklyBase, `/coach/members/${memberRich}/weekly-plans/current/update`, coachAToken, 'POST', {
      kind: 'TRAINING',
      weekStart: futureWeek,
      baselinePublishedId: pubTrV4Id,
      payload: trDraftPayload('Khác legacy receipt'),
      idempotencyKey: legacyKey,
    });
    assert.equal(legacyCollision.status, 409, `Legacy receipt without fingerprint must return 409: ${JSON.stringify(legacyCollision.json)}`);
    assert.equal(legacyCollision.json.error.code, 'IDEMPOTENCY_KEY_CONFLICT');

    // Other week active plan must remain completely untouched
    const otherWeekActive = (
      await database.query(`SELECT id, status FROM training_plans WHERE id = $1`, [otherWeekPlanId])
    ).rows[0];
    assert.equal(otherWeekActive.status, 'ACTIVE');
  },
);
