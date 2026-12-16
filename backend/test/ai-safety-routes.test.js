import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import test from 'node:test';
import express from 'express';
import jwt from 'jsonwebtoken';
import { createAiConversationsRouter } from '../src/modules/communication/ai-conversations.routes.js';

// Exercise real HTTP routing and history/context loading without an external database/provider.
for (const scenario of [
  { name: 'scheduled app exercises are read exactly', scheduled:true, plan:{id:randomUUID(),title:'Lịch đã sửa'}, question:'Gợi ý bài tập hôm nay phù hợp với mình.' },
  { name: 'first-turn allergy profile', profile: { dietary_preferences: 'Dị ứng trứng và sữa' } },
  { name: 'first-turn food exclusion', question: 'Thực đơn không sữa' },
  { name: 'meal follow-up after allergy disclosure', previous: 'Tôi dị ứng trứng và sữa.' },
  { name: 'workout follow-up after injury disclosure', previous: 'Tôi đang đau vai.',
    question: 'Gợi ý bài tập hôm nay phù hợp với mình.' },
  { name: 'existing active plan', plan: { id: randomUUID(), title: 'Giáo án riêng trong app' },
    question: 'Gợi ý bài tập hôm nay phù hợp với mình.' },
  { name: 'existing self-training schedule', selfTraining: [{ title: 'Lịch cá nhân trong app', exercises: [] }],
    question: 'Gợi ý bài tập hôm nay phù hợp với mình.' },
  { name: 'existing coach session', coachSessions: [{ title: 'Buổi với Coach trong app' }],
    question: 'Gợi ý bài tập hôm nay phù hợp với mình.' },
  { name: 'existing Member menu', mealPlan: { title: 'Thực đơn trong app', content: 'Theo mục tiêu', items: [] } },
  { name: 'recorded Member meal', meals: [{ date: '2026-12-11', mealName: 'Bữa đã ăn', calories: null }] },
  { name: 'historical nutrition snapshot', nutritionDays: [{ date: '2026-12-11',
    plan_snapshot: { title: 'Thực đơn đối chiếu', items: [] } }] },
  { name: 'nutrition data unavailable', nutritionError: true },
  { name: 'temporary provider overload', transient:503, question:'Đánh giá nhật ký dinh dưỡng khi dịch vụ quá tải' },
  { name: 'temporary provider timeout', transient:'TimeoutError', question:'Đánh giá nhật ký dinh dưỡng khi dịch vụ phản hồi chậm' },
  { name: 'web evidence with app profile', question: 'Tra cứu web và trích nguồn về protein', web: 'FOUND' },
  { name: 'web search unavailable', question: 'Tra cứu web về protein', web: 'ERROR' },
  { name: 'web search without results', question: 'Tra cứu web về protein', web: 'NO_RESULTS' },
  { name: 'unbacked web citation', question: 'Tra cứu web về protein', web: 'FOUND', badCitation: true },
]) {
  test(`AI route avoids static templates for ${scenario.name}`, async (t) => {
    const userId = randomUUID();
    const conversationId = randomUUID();
    const secret = 'ai-safety-route-test-secret';
    const providerCalls = [];
    const searchCalls = [];
    let savedCards;
    const database = {
      async query(sql, params = []) {
        if (sql.includes('FROM users u')) return { rows: [{ id: userId, role: 'MEMBER',
          status: 'ACTIVE', session_version: 0, weight_kg: 68, ...scenario.profile }] };
        if ((/SELECT id(?:, coach_task)? FROM ai_conversations/).test(sql)) return { rows: [{ id: conversationId }] };
        if (sql.includes('FROM ai_messages q')) return { rows: scenario.previous
          ? [{ question: scenario.previous, answer: 'Tôi sẽ điều chỉnh gợi ý cho bạn.' }] : [] };
        if (sql.includes('FROM training_plans WHERE')) return { rows: scenario.plan ? [scenario.plan] : [] };
        if (sql.includes('FROM training_plan_days d JOIN')) return {rows:scenario.scheduled
          ? Array.from({length:7},(_,i)=>({day_number:i+1,title:`Buổi ${i+1}`,exercises:[{name:'Dead Bug',sets:2,reps:'12 mỗi bên'}]})) : []};
        if (sql.includes('FROM member_self_training_days')) return { rows: scenario.selfTraining ?? [] };
        if (sql.includes('FROM training_sessions WHERE')) return { rows: scenario.coachSessions ?? [] };
        if (sql.includes('FROM nutrition_guides g')) return { rows: scenario.mealPlan ? [scenario.mealPlan] : [] };
        if (sql.includes('FROM member_nutrition_days')) return { rows: scenario.nutritionDays ?? [] };
        if (sql.includes('FROM meal_logs')) {
          if (scenario.nutritionError) throw new Error('Nutrition storage unavailable');
          return { rows: scenario.meals ?? [] };
        }
        if (sql.includes('INSERT INTO ai_messages') && sql.includes("'ASSISTANT'")) {
          savedCards = { workout: params[9], meal: params[10] };
          return { rows: [{ id: params[0], content: params[2], provider: params[3],
            model_name: params[4], workout_suggestion: params[9] && JSON.parse(params[9]),
            meal_suggestion: params[10] && JSON.parse(params[10]), created_at: new Date() }] };
        }
        return { rows: [] };
      },
      async connect() { return { query: this.query.bind(this), release() {} }; },
    };
    const app = express();
    app.use(express.json());
    app.use('/api/v1', createAiConversationsRouter({ database, jwtSecret: secret,
      aiWebSearcher: async (query) => {
        searchCalls.push(query);
        if (scenario.web === 'ERROR') throw new Error('PRIVATE_SEARCH_ERROR');
        return { status: scenario.web, searchedAt: '2026-12-11T03:00:00Z', sources: scenario.web === 'FOUND'
          ? [{ id: 'S1', title: 'Public evidence', url: 'https://example.org/paper', excerpt: 'Exercise protein evidence' }] : [] };
      },
      aiResponder: async (input) => {
        providerCalls.push(input);
        if (scenario.transient) throw Object.assign(new Error('SECRET_UPSTREAM'),
          typeof scenario.transient==='number' ? {status:scenario.transient}:{name:scenario.transient});
        return { content: `Cần điều chỉnh thực đơn và bài tập theo thông tin của bạn.${input.context.webResearch?.status === 'FOUND' ? ` [${scenario.badCitation ? 'S9' : 'S1'}]` : ''}`,
          provider: 'GEMINI', modelName: 'test', safetyCategory: 'GYM',
          mealSuggestion: null, workoutSuggestion: null };
      },
    }));
    const server = app.listen(0, '127.0.0.1');
    t.after(() => new Promise((resolve, reject) => {
      server.close((error) => error ? reject(error) : resolve());
      server.closeAllConnections();
    }));
    await once(server, 'listening');
    const token = jwt.sign({ role: 'MEMBER', sessionVersion: 0 }, secret,
      { subject: userId, audience: 'meta-gym-clients', issuer: 'meta-gym-api', expiresIn: 60 });
    const response = await fetch(`http://127.0.0.1:${server.address().port}/api/v1/ai-conversations/${conversationId}/messages`, {
      method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify({ clientRequestId: randomUUID(),
        content: scenario.question ?? 'Gợi ý thực đơn dinh dưỡng phù hợp với mục tiêu của mình.' }),
    });
    const body = await response.json();
    if (scenario.transient) {
      assert.equal(response.status,503);
      assert.equal(body.error.code,'AI_TEMPORARILY_UNAVAILABLE');
      assert.equal(savedCards,undefined);
      assert.doesNotMatch(JSON.stringify(body),/SECRET_UPSTREAM/);
      return;
    }
    if (scenario.badCitation) {
      assert.equal(response.status, 502);
      assert.equal(body.error.code, 'AI_PROVIDER_ERROR');
      assert.equal(savedCards, undefined);
      return;
    }
    if (scenario.nutritionError) {
      assert.equal(response.status, 500);
      assert.equal(body.error.code, 'AI_CONTEXT_ERROR');
      assert.equal(providerCalls.length, 0, 'Do not assess a journal when reading it failed');
      assert.equal(savedCards, undefined);
      return;
    }
    assert.equal(response.status, 201, JSON.stringify(body));
    if (scenario.scheduled) {
      assert.equal(providerCalls.length,0);
      assert.equal(body.data.reply.provider,'METAGYM_APP');
      assert.equal(body.data.reply.workoutSuggestion.exercises[0].sets,2);
      assert.deepEqual(JSON.parse(savedCards.workout),body.data.reply.workoutSuggestion);
      return;
    }
    assert.equal(providerCalls.length, 1, 'Must consult the provider with current context and history');
    assert.equal(searchCalls.length, scenario.web ? 1 : 0);
    if (scenario.web) {
      assert.doesNotMatch(searchCalls[0], /68|Dị ứng|đau|MEMBER/);
      assert.equal(providerCalls[0].context.profile.weightKg, 68);
      if (scenario.web === 'FOUND') assert.match(body.data.reply.content, /\[1\]\(https:\/\/example.org\/paper\)/);
      else assert.doesNotMatch(body.data.reply.content, /https:\/\//);
    }
    if (scenario.previous) assert.equal(providerCalls[0].history[0].content, scenario.previous);
    if (scenario.plan) assert.equal(providerCalls[0].context.activePlan.title, scenario.plan.title);
    if (scenario.selfTraining) assert.equal(providerCalls[0].context.selfTraining[0].title, scenario.selfTraining[0].title);
    if (scenario.coachSessions) assert.equal(providerCalls[0].context.coachSessions[0].title, scenario.coachSessions[0].title);
    if (scenario.mealPlan) assert.equal(providerCalls[0].context.nutrition.activePlan.title, scenario.mealPlan.title);
    if (scenario.meals) assert.equal(providerCalls[0].context.nutrition.entries[0].mealName, scenario.meals[0].mealName);
    if (scenario.nutritionDays) assert.equal(providerCalls[0].context.nutrition.days[0].plan.title, 'Thực đơn đối chiếu');
    assert.equal(body.data.reply.provider, 'GEMINI');
    assert.equal(body.data.reply.mealSuggestion, null);
    assert.equal(body.data.reply.workoutSuggestion, null);
    assert.deepEqual(savedCards, { workout: null, meal: null });
  });
}
