import assert from 'node:assert/strict';
import test from 'node:test';
import { AI_CONTEXT_CHARACTERS, AI_HISTORY_CHARACTERS,
  loadAiHistory, loadAiUserContext } from '../src/modules/communication/ai-context.js';

test('AI memory keeps recent complete turns in chronological order within its budget', async () => {
  const turns = Array.from({ length: 10 }, (_, index) => ({
    question: `${index}:` + 'q'.repeat(3998), answer: 'a'.repeat(6000),
  }));
  const history = await loadAiHistory({ query: async () => ({ rows: turns }) },
    { conversationId: 'conversation', userId: 'owner' });
  assert.equal(history.length, 4);
  assert.equal(history[0].content.slice(0, 2), '1:');
  assert.equal(history[2].content.slice(0, 2), '0:');
  assert.ok(history.reduce((total, item) => total + item.content.length, 0) <= AI_HISTORY_CHARACTERS);
});

test('AI context retains health notes and bounds large schedules without forwarding credentials', async () => {
  const database = { query: async (sql) => {
    if (sql.includes('FROM training_plans WHERE')) return { rows: [{ id: 'plan', title: 'Plan' }] };
    if (sql.includes('FROM training_plan_days')) return { rows: Array.from({ length: 14 }, () => ({
      exercises: Array.from({ length: 20 }, () => ({ name: 'Squat', notes: 'a'.repeat(500) })),
    })) };
    if (sql.includes('FROM member_self_training_days')) return { rows: Array.from({ length: 21 }, () => ({
      title: 'Tập', notes: 'a'.repeat(500), exercises: [{ id: 'private-id', name: 'Squat', sets: 3 }],
    })) };
    return { rows: [] };
  } };
  const context = await loadAiUserContext(database, { id: 'member', role: 'MEMBER',
    date_of_birth: '2000-12-11', injury_notes: 'Đau đầu gối',
    email: 'secret@example.com', phone: 'private-phone', session_version: 42,
  }, new Date('2026-12-10T18:00:00Z'));
  assert.equal(context.today, '2026-12-11');
  assert.equal(context.profile.age, 26);
  assert.equal(context.profile.injuryNotes, 'Đau đầu gối');
  const serialized = JSON.stringify(context);
  assert.ok(serialized.length <= AI_CONTEXT_CHARACTERS);
  assert.doesNotMatch(serialized, /secret@example|private-phone|private-id|session_version/);
});

test('AI coach context never loads member schedules or includes student data', async () => {
  const context = await loadAiUserContext({ query: () => { throw new Error('Unexpected member query'); } },
    { id: 'coach', role: 'COACH', specialties: ['Strength'], experience_years: 4,
      email: 'secret@example.com' });
  assert.deepEqual(context.profile, { specialties: ['Strength'], qualifications: null, experienceYears: 4 });
  assert.equal(context.activePlan, undefined);
  assert.equal(context.email, undefined);
  assert.equal(context.nutrition, undefined);
});

test('Member nutrition context separates current menu, daily snapshots and recorded meals without identifiers', async () => {
  const queries = [];
  const database = { query: async (sql, params) => {
    queries.push({ sql, params });
    if (sql.includes('FROM nutrition_guides g')) return { rows: [{ title: 'Thực đơn hiện tại', content: 'Ghi chú Coach',
      items: [{ day: 5, meal: 'LUNCH', foodName: 'Cơm', grams: 150, kcalPer100g: 130, foodId: 'private-food' }] }] };
    if (sql.includes('FROM member_nutrition_days')) return { rows: [
      { date: '2026-12-10', plan_snapshot: { revisionId: 'private-revision', title: 'Thực đơn cũ', items: [
        { day: 4, meal: 'LUNCH', foodName: 'Đậu hũ', grams: 100, kcalPer100g: 80, foodId: 'private-food' },
        { day: 5, meal: 'DINNER', foodName: 'Món ngày khác', grams: 200 },
      ] } }, { date: '2026-12-11', plan_snapshot: null },
    ] };
    if (sql.includes('FROM meal_logs')) return { rows: [{ date: '2026-12-11', eatenAt: '2026-12-10T18:00:00Z',
      mealType: 'BREAKFAST', mealName: 'Yến mạch', quantity: 1, unit: 'bát', calories: null, notes: 'Tự ghi' }] };
    return { rows: [] };
  } };
  const context = await loadAiUserContext(database, { id: 'owner', role: 'MEMBER' }, new Date('2026-12-10T18:00:00Z'));
  assert.equal(context.nutrition.activePlan.title, 'Thực đơn hiện tại');
  assert.equal(context.nutrition.activePlan.items[0].grams, 150);
  assert.equal(context.nutrition.days[0].plan.title, 'Thực đơn cũ');
  assert.equal(context.nutrition.days[0].plan.items.length, 1);
  assert.equal(context.nutrition.days[1].plan, null);
  assert.equal(context.nutrition.entries[0].calories, null, 'Unknown energy must remain unknown');
  assert.equal(context.nutrition.entries[0].date, '2026-12-11');
  assert.doesNotMatch(JSON.stringify(context), /private-food|private-revision|foodId|revisionId/);
  const nutritionQueries = queries.filter(({ sql }) => /FROM (nutrition_guides g|member_nutrition_days|meal_logs)/.test(sql));
  assert.equal(nutritionQueries.length, 3);
  assert.ok(nutritionQueries.every(({ sql, params }) => /^\s*SELECT/.test(sql) && params[0] === 'owner'));
});

test('nutrition data shares the bounded context budget and preserves health constraints', async () => {
  const items = Array.from({ length: 210 }, () => ({ day: 5, meal: 'LUNCH', foodName: 'x'.repeat(150), grams: 100 }));
  const context = await loadAiUserContext({ query: async (sql) => {
    if (sql.includes('FROM nutrition_guides g')) return { rows: [{ title: 'Menu', content: 'x'.repeat(10000), items }] };
    if (sql.includes('FROM member_nutrition_days')) return { rows: Array.from({ length: 7 }, () => ({
      date: '2026-12-11', plan_snapshot: { title: 'Snapshot', items },
    })) };
    if (sql.includes('FROM meal_logs')) return { rows: Array.from({ length: 100 }, () => ({ mealName: 'x'.repeat(150), notes: 'x'.repeat(500) })) };
    return { rows: [] };
  } }, { id: 'member', role: 'MEMBER', health_notes: 'Tiểu đường', dietary_preferences: 'Dị ứng sữa' });
  assert.ok(JSON.stringify(context).length <= AI_CONTEXT_CHARACTERS);
  assert.equal(context.profile.healthNotes, 'Tiểu đường');
  assert.equal(context.profile.dietaryPreferences, 'Dị ứng sữa');
});

test('nutrition query failures are not silently treated as an empty journal', async () => {
  await assert.rejects(loadAiUserContext({ query: async (sql) => {
    if (sql.includes('FROM meal_logs')) throw new Error('Nutrition unavailable');
    return { rows: [] };
  } }, { id: 'member', role: 'MEMBER' }), /Nutrition unavailable/);
});
test('nutrition log aggregate survives context trimming and never converts unknown calories to zero',async()=>{const database={query:async(sql)=>sql.includes('FROM meal_logs')?{rows:Array.from({length:100},(_,i)=>({date:'2026-12-18',mealName:'Synthetic',notes:'x'.repeat(500),calories:i===0?null:200}))}:{rows:[]}};const c=await loadAiUserContext(database,{id:'member',role:'MEMBER'},new Date('2026-12-18T12:00:00Z'));assert.ok(c.nutrition.entries.length<100);assert.deepEqual(c.nutrition.logSummary.days,[{date:'2026-12-18',recordedItems:100,knownCalories:19800,unknownCalories:1}]);assert.equal(c.nutrition.logSummary.queryLimitReached,true);});
