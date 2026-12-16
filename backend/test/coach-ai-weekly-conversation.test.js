import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import { createAiPlanDrafterFromEnv } from '../src/config/providers.js';
import { resolveCoachPlanTurn } from '../src/modules/communication/coach-ai-conversation.js';

function createMockDb({
  memberId,
  coachId,
  relId,
  exId1,
  exId2,
  foodId1,
  foodId2,
  openDraft = null,
  publishedPlan = null,
}) {
  return {
    async query(sql, params = []) {
      if (sql.includes('FROM coach_relationships') && sql.includes('member_profiles')) {
        return {
          rows: [
            {
              id: relId,
              name: 'Học viên Kiểm thử',
              profile: {
                fitness_goal: 'Giảm mỡ',
                injury_notes: 'Đau khớp gối nặng, tránh Squat',
                dietary_preferences: 'Dị ứng đậu phộng',
                health_notes: 'Huyết áp ổn định',
              },
            },
          ],
        };
      }
      if (sql.includes('FROM coach_relationships') && sql.includes('ORDER BY u.full_name')) {
        return { rows: [{ memberId, memberName: 'Học viên Kiểm thử' }] };
      }
      if (sql.includes('FROM coach_relationships')) {
        return { rows: [{ id: relId }] };
      }
      if (sql.includes('FROM coach_weekly_plan_drafts')) {
        return { rows: openDraft ? [openDraft] : [] };
      }
      if (sql.includes('FROM training_plans') && sql.includes('week_start')) {
        return { rows: publishedPlan && params[1] === publishedPlan.weekStart ? [{ id: publishedPlan.id }] : [] };
      }
      if (sql.includes('FROM training_plans WHERE id =')) {
        return { rows: publishedPlan ? [publishedPlan] : [] };
      }
      if (sql.includes('FROM training_plan_days')) {
        return { rows: [] };
      }
      if (sql.includes('FROM nutrition_guides')) {
        return { rows: [] };
      }
      if (sql.includes('FROM exercises')) {
        return {
          rows: [
            { id: exId1, name: 'Push-up', instructions: 'Keep core tight', safetyNotes: null },
            { id: exId2, name: 'Lat Pulldown', instructions: 'Pull to chest', safetyNotes: null },
          ],
        };
      }
      if (sql.includes('FROM nutrition_foods')) {
        return {
          rows: [
            { id: foodId1, name: 'Ức gà hấp', kcalPer100g: 165 },
            { id: foodId2, name: 'Bơ đậu phộng', kcalPer100g: 588 },
          ],
        };
      }
      return { rows: [] };
    },
  };
}

test('D1: providers enforce pre-call input budget and clamp plan output tokens <= 6000', async () => {
  let seenTokens = null;
  const drafter = createAiPlanDrafterFromEnv(
    {
      AI_PROVIDER: 'gemini',
      GEMINI_API_KEY: 'test-key',
      GEMINI_MODEL: 'gemini-3.5-flash',
      AI_PLAN_MAX_OUTPUT_TOKENS: '99999',
      AI_MAX_INPUT_CHARS: '8000',
    },
    async (_url, options) => {
      const body = JSON.parse(options.body);
      seenTokens = body.generationConfig.maxOutputTokens;
      return new Response(
        JSON.stringify({
          candidates: [
            {
              finishReason: 'STOP',
              content: {
                parts: [
                  {
                    text: JSON.stringify({
                      scope: 'CLARIFY',
                      answer: 'Bạn tập mấy buổi?',
                      plan: null,
                    }),
                  },
                ],
              },
            },
          ],
        }),
        { status: 200 },
      );
    },
  );

  const ok = await drafter({ content: 'Tạo giáo án 3 buổi' });
  assert.equal(ok.scope, 'CLARIFY');
  assert.equal(seenTokens, 6000);

  await assert.rejects(
    () => drafter({ content: 'x'.repeat(9000) }),
    (err) => err.apiCode === 'AI_PROMPT_BUDGET_EXCEEDED' && err.status === 413,
  );
});

test('D1: monthly request prompts SELECT_WEEK before calling AI drafter', async () => {
  const [coachId, memberId, relId, exId1, exId2, foodId1, foodId2] = Array.from({ length: 7 }, randomUUID);
  const database = createMockDb({ memberId, coachId, relId, exId1, exId2, foodId1, foodId2 });
  let drafterCalls = 0;

  const res = await resolveCoachPlanTurn({
    database,
    authUser: { id: coachId, role: 'COACH' },
    content: 'Lập giáo án tập luyện 1 tháng cho học viên',
    action: { type: 'SELECT_STUDENT', memberId },
    previousTask: { kind: 'TRAINING', mode: 'CREATE', instructions: ['Lập giáo án tập luyện 1 tháng cho học viên'] },
    aiPlanDrafter: async () => {
      drafterCalls += 1;
      throw new Error('Should not call drafter on monthly request');
    },
    now: new Date('2026-12-14T03:00:00Z'),
  });

  assert.equal(drafterCalls, 0);
  assert.equal(res.reply.coachAction.type, 'SELECT_WEEK');
  assert.equal(res.reply.coachAction.weekOptions.length, 4);
  assert.equal(res.reply.coachAction.weekOptions[0].weekStart, '2026-12-14');
});

test('D1: rejects 8-day / out-of-week AI output without silent truncation, and preserves untouched days on single-day edit', async () => {
  const [coachId, memberId, relId, exId1, exId2, foodId1, foodId2] = Array.from({ length: 7 }, randomUUID);
  const existingDraft = {
    id: randomUUID(),
    revision: 2,
    payload: {
      title: 'Lịch tuần 14-20',
      goal: 'Giữ sức',
      days: [
        {
          dayNumber: 1,
          scheduledDate: '2026-12-14',
          title: 'Thứ 2 giữ nguyên',
          notes: '',
          exercises: [{ exerciseId: exId1, exerciseName: 'Push-up', displayOrder: 1, sets: 3, reps: '12', restSeconds: 60 }],
          meals: [],
        },
        {
          dayNumber: 3,
          scheduledDate: '2026-12-16',
          title: 'Thứ 4 cũ',
          notes: '',
          exercises: [{ exerciseId: exId1, exerciseName: 'Push-up', displayOrder: 1, sets: 3, reps: '10', restSeconds: 60 }],
          meals: [],
        },
      ],
    },
  };
  const database = createMockDb({ memberId, coachId, relId, exId1, exId2, foodId1, foodId2, openDraft: existingDraft });

  // 1. Out-of-week scheduledDate rejected cleanly
  await assert.rejects(
    () =>
      resolveCoachPlanTurn({
        database,
        authUser: { id: coachId, role: 'COACH' },
        content: 'Tạo giáo án tuần 2026-12-14',
        action: { type: 'SELECT_WEEK', weekStart: '2026-12-14' },
        previousTask: { kind: 'TRAINING', memberId, mode: 'CREATE', instructions: ['Tạo giáo án'] },
        aiPlanDrafter: async () => ({
          scope: 'GYM',
          answer: 'Ok',
          plan: {
            weekStart: '2026-12-14',
            title: 'Ngoài tuần',
            goal: 'Test',
            days: [
              {
                dayNumber: 1,
                scheduledDate: '2026-12-21', // Outside 2026-12-14..2026-12-20!
                title: 'Ngày sai tuần',
                notes: '',
                exercises: [{ exerciseId: exId1, sets: 3, reps: '10', restSeconds: 60, notes: '' }],
              },
            ],
          },
        }),
      }),
    /AI_PLAN_DATE_OUTSIDE_WEEK/,
  );

  // 2. Single-day edit on "thứ 4" preserves day 1 untouched and updates day 3
  const singleDayRes = await resolveCoachPlanTurn({
    database,
    authUser: { id: coachId, role: 'COACH' },
    content: 'Đổi bài tập thứ 4 sang Lat Pulldown',
    previousTask: { kind: 'TRAINING', memberId, relationshipId: relId, weekStart: '2026-12-14', mode: 'REVISE', instructions: [] },
    aiPlanDrafter: async () => ({
      scope: 'GYM',
      answer: 'Đã đổi bài ngày thứ 4.',
      plan: {
        weekStart: '2026-12-14',
        title: 'AI đổi tiêu đề',
        goal: 'Tăng lưng',
        days: [
          {
            dayNumber: 3,
            scheduledDate: '2026-12-16',
            title: 'Thứ 4 mới',
            notes: 'Tập trung kéo lưng',
            exercises: [{ exerciseId: exId2, sets: 4, reps: '10', restSeconds: 75, notes: '' }],
          },
        ],
      },
    }),
  });

  assert.equal(singleDayRes.results.length, 1);
  const days = singleDayRes.results[0].payload.days;
  assert.equal(days.length, 2);
  assert.equal(days[0].dayNumber, 1);
  assert.equal(days[0].title, 'Thứ 2 giữ nguyên');
  assert.equal(days[1].dayNumber, 3);
  assert.equal(days[1].title, 'Thứ 4 mới');
  assert.equal(days[1].exercises[0].exerciseId, exId2);
});

test('D1: BOTH handles partial provider failure safely and surfaces health conflict warnings', async () => {
  const [coachId, memberId, relId, exId1, exId2, foodId1, foodId2] = Array.from({ length: 7 }, randomUUID);
  const database = createMockDb({ memberId, coachId, relId, exId1, exId2, foodId1, foodId2 });

  const bothRes = await resolveCoachPlanTurn({
    database,
    authUser: { id: coachId, role: 'COACH' },
    content: 'Lên thực đơn và lịch tập tuần này',
    previousTask: { kind: 'BOTH', memberId, relationshipId: relId, weekStart: '2026-12-14', mode: 'CREATE', instructions: [] },
    aiPlanDrafter: async () => {
      const err = new Error('UPSTREAM_HTTP_503');
      err.status = 503;
      throw err;
    },
    aiNutritionDrafter: async () => ({
      scope: 'GYM',
      answer: 'Thực đơn mẫu.',
      plan: {
        weekStart: '2026-12-14',
        title: 'Thực đơn cảnh báo dị ứng',
        notes: 'Test',
        items: [{ day: 1, meal: 'SNACK', foodId: foodId2, grams: 30 }],
      },
    }),
  });

  assert.equal(bothRes.results.length, 1);
  assert.equal(bothRes.results[0].kind, 'NUTRITION');
  assert.equal(bothRes.results[0].hasBlockingDanger, true);
  assert.equal(bothRes.errors.length, 1);
  assert.equal(bothRes.errors[0].kind, 'TRAINING');
  assert.match(bothRes.reply.content, /Lỗi|Tập luyện/i);
});
