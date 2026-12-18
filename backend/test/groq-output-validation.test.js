import assert from 'node:assert/strict';
import test from 'node:test';
import { createAiPlanDrafterFromEnv, createAiNutritionDrafterFromEnv,
  createAiResponderFromEnv } from '../src/config/providers.js';

const env = { AI_PROVIDER: 'groq', GROQ_API_KEY: 'test-secret' };
const allowedId = '11111111-1111-4111-8111-111111111111';
const outsideId = '22222222-2222-4222-8222-222222222222';
const context = { catalog: [{ id: allowedId, name: 'Push-up', kcalPer100g: 200 }],
  targetWeekStart: '2026-12-21' };
const training = (exerciseId = allowedId) => ({ scope: 'GYM', answer: 'Đề xuất', plan: {
  weekStart: '2026-12-21', title: 'Lịch tập', goal: 'Tăng cơ', days: [{ dayNumber: 1,
    scheduledDate: '2026-12-21', title: 'Thân trên', notes: '', exercises: [{ exerciseId,
      sets: 3, reps: '10', restSeconds: 60, notes: '' }] }] } });
const nutrition = () => ({ scope: 'GYM', answer: 'Đề xuất', plan: {
  weekStart: '2026-12-21', title: 'Thực đơn', notes: '',
  items: [{ day: 1, meal: 'BREAKFAST', foodId: allowedId, grams: 150 }] } });
const response = (value) => Response.json({ id: 'test-request', choices: [{
  finish_reason: 'stop', message: { content: JSON.stringify(value) } }] });

test('Groq regenerates an exercise outside app catalog instead of accepting or remapping it', async () => {
  let calls = 0;
  const original = structuredClone(context);
  const result = await createAiPlanDrafterFromEnv(env, async () => {
    calls++;
    return response(training(calls === 1 ? outsideId : allowedId));
  })({ content: 'Tạo lịch tập', context });
  assert.equal(calls, 2);
  assert.equal(result.plan.days[0].exercises[0].exerciseId, allowedId);
  assert.deepEqual(context, original);
});

test('Groq refuses repeated outside-catalog exercises within three attempts', async () => {
  let calls = 0;
  await assert.rejects(createAiPlanDrafterFromEnv(env, async () => {
    calls++;
    return response(training(outsideId));
  })({ content: 'Tạo lịch tập', context }));
  assert.equal(calls, 3);
});

for (const invalid of ['grams-string', 'food-id-not-uuid']) {
  test(`Groq regenerates Coach HTTP 200 schema failure: ${invalid}`, async () => {
    let calls = 0;
    const result = await createAiNutritionDrafterFromEnv(env, async (_url, options) => {
      calls++;
      assert.doesNotMatch(options.body, /PRIVATE_INVALID_FOOD/);
      const value = nutrition();
      if (calls === 1) {
        if (invalid === 'grams-string') value.plan.items[0].grams = '150';
        else value.plan.items[0].foodId = 'PRIVATE_INVALID_FOOD';
      }
      return response(value);
    })({ content: 'Đổi bữa sáng thứ hai', context: { ...context, focusSingleWeekday: 1 } });
    assert.equal(calls, 2);
    assert.equal(result.plan.items[0].grams, 150);
    assert.equal(result.plan.items[0].foodId, allowedId);
  });
}

test('Groq regenerates malformed Coach JSON without echoing rejected content', async () => {
  let calls = 0;
  const result = await createAiPlanDrafterFromEnv(env, async (_url, options) => {
    calls++;
    assert.doesNotMatch(options.body, /PRIVATE_BROKEN_JSON/);
    return calls === 1 ? Response.json({ choices: [{ finish_reason: 'stop',
      message: { content: 'PRIVATE_BROKEN_JSON' } }] }) : response(training());
  })({ content: 'Tạo lịch tập', context });
  assert.equal(calls, 2);
  assert.equal(result.scope, 'GYM');
});

test('Groq general Member chat still rejects malformed HTTP 200 without retries', async () => {
  let calls = 0;
  await assert.rejects(createAiResponderFromEnv(env, async () => {
    calls++;
    return Response.json({ choices: [{ finish_reason: 'stop', message: { content: '{broken' } }] });
  })({ content: 'Hướng dẫn khởi động' }));
  assert.equal(calls, 1);
});
const planReply = days => ({ scope:'GYM', answer:'Đề xuất', plan:{weekStart:'2026-12-21', title:'Lịch',goal:'Tăng cơ', days:Array.from({length:days},(_,i)=>({dayNumber:i+1,scheduledDate:null,title:'Buổi',notes:'',exercises:[{exerciseId:allowedId,sets:3,reps:'10',restSeconds:60,notes:''}]}))} });
test('Groq regenerates seven sessions to exactly two without truncating or mutating input', async () => {
 let calls=0;
 const result=await createAiPlanDrafterFromEnv(env, async (_url,options)=>{
   const body=JSON.parse(options.body);
   assert.deepEqual(body.response_format.json_schema.schema.properties.plan.anyOf.find(x=>x.type==='object').properties.days.items.properties.exercises.items.properties.exerciseId.enum,['E1']);
   return response(planReply(++calls===1?7:2));
 })({content:'2 buổi mỗi tuần, 45 phút',context});
 assert.equal(calls,2); assert.equal(result.plan.days.length,2);
});
test('Groq resolves only exact request catalog references back to UUIDs', async () => {
 const result=await createAiPlanDrafterFromEnv(env,async()=>response(training('E1')))({content:'1 buổi',context});
 assert.equal(result.plan.days[0].exercises[0].exerciseId,allowedId);
});
test('Groq asks Coach for a daily target before generating a full menu', async () => {
 let calls=0;
 const result=await createAiNutritionDrafterFromEnv(env,async()=>{calls++;return response(nutrition());})({content:'3 bữa mỗi ngày',context});
 assert.equal(calls,0);assert.equal(result.scope,'CLARIFY');assert.equal(result.plan,null);
 assert.match(result.answer,/kcal mỗi ngày/);
});
test('Groq regenerates low-energy portions to meet every day target with three meals', async () => {
 let calls=0;
 const result=await createAiNutritionDrafterFromEnv(env,async()=>{
  const grams=++calls===1?100:333;
  return response({scope:'GYM',answer:'Đề xuất',plan:{weekStart:'2026-12-21',title:'Thực đơn',notes:'',items:Array.from({length:7},(_,i)=>['BREAKFAST','LUNCH','DINNER'].map(meal=>({day:i+1,meal,foodId:'F1',grams}))).flat()}});
 })({content:'3 bữa mỗi ngày, 2000 kcal/ngày',context});
 assert.equal(calls,2);assert.equal(result.plan.items.length,21);
 for(let day=1;day<=7;day++) assert.equal(result.plan.items.filter(x=>x.day===day).reduce((sum,x)=>sum+x.grams*2,0),1998);
});
test('Groq catalog references stay internal and render app names in narrative fields', async () => {
 const value=training('E1');value.answer='Chọn E1 theo hồ sơ.';value.plan.goal='Tập E1';value.plan.days[0].notes='Kỹ thuật E1';value.plan.days[0].exercises[0].notes='E1 vừa sức';
 const result=await createAiPlanDrafterFromEnv(env,async()=>response(value))({content:'1 buổi',context});
 assert.equal(result.answer,'Chọn Push-up theo hồ sơ.');assert.equal(result.plan.days[0].notes,'Kỹ thuật Push-up');assert.equal(result.plan.days[0].exercises[0].notes,'Push-up vừa sức');
});
