import assert from 'node:assert/strict';
import test from 'node:test';
import { derivePlanRequirements, validatePlanRequirements } from '../src/modules/communication/coach-ai-plan-requirements.js';
const id = '11111111-1111-4111-8111-111111111111';
const catalog = [{ id, kcalPer100g: 200 }];
test('extracts the latest explicit sessions, meals and daily kcal without confusing weekdays', () => {
  assert.equal(derivePlanRequirements('Tạo 2 buổi 45 phút. Đổi thành ba buổi mỗi tuần', 'TRAINING').sessionsPerWeek, 3);
  assert.equal(derivePlanRequirements('Sửa buổi thứ 2, ngày 3', 'TRAINING').sessionsPerWeek, null);
  assert.equal(derivePlanRequirements('Tạo thực đơn 3 bữa mỗi ngày, 2.000 kcal/ngày', 'NUTRITION').dailyKcal, 2000);
  assert.equal(derivePlanRequirements('Thực đơn 3 bữa/ngày', 'NUTRITION').mealsPerDay, 3);
  assert.equal(derivePlanRequirements('Bữa sáng 500 kcal', 'NUTRITION').dailyKcal, null);
});
test('checks sessions without silently truncating a seven-day proposal', () => {
 const requirements = derivePlanRequirements('2 buổi/tuần', 'TRAINING');
 assert.match(validatePlanRequirements({ days: Array.from({length:7},(_,i)=>({dayNumber:i+1})) }, { kind:'TRAINING', requirements, catalog }).join(' '), /SESSION_COUNT/);
 assert.deepEqual(validatePlanRequirements({ days:[{dayNumber:1},{dayNumber:4}] }, {kind:'TRAINING', requirements, catalog}), []);
});
test('checks each day using catalog energy, not model calorie claims or weekly average', () => {
 const requirements = derivePlanRequirements('3 bữa/ngày, 2000 kcal/ngày', 'NUTRITION');
 const items = Array.from({length:7}, (_,i)=>['BREAKFAST','LUNCH','DINNER'].map(meal=>({day:i+1,meal,foodId:id,grams:333}))).flat();
 assert.deepEqual(validatePlanRequirements({ items }, {kind:'NUTRITION', requirements, catalog}), []);
 items[0].grams = 10;
 assert.match(validatePlanRequirements({ items }, {kind:'NUTRITION', requirements, catalog}).join(' '), /DAILY_ENERGY/);
 assert.match(validatePlanRequirements({ items:items.filter(i=>i.day!==7) }, {kind:'NUTRITION', requirements, catalog}).join(' '), /MISSING_DAY/);
});
test('missing daily target asks rather than inventing energy, while single-day edits preserve other days', () => {
 const requirements = derivePlanRequirements('3 bữa/ngày', 'NUTRITION');
 assert.match(validatePlanRequirements({items:[]}, {kind:'NUTRITION',requirements,catalog}).join(' '), /ENERGY_TARGET_REQUIRED/);
 const partial = derivePlanRequirements('Đổi món thứ hai', 'NUTRITION', 1);
 assert.deepEqual(validatePlanRequirements({items:[{day:1,meal:'BREAKFAST',foodId:id,grams:150}]}, {kind:'NUTRITION',requirements:partial,catalog}), []);
});
test('main meals cannot meet kcal targets solely with supplement powder or nuts',()=>{
 const req=derivePlanRequirements('2000 kcal/ngày, 3 bữa', 'NUTRITION');
 const foods=[{id,name:'Whey Protein Isolate',kcalPer100g:400}];
 const items=Array.from({length:7},(_,i)=>['BREAKFAST','LUNCH','DINNER'].map(meal=>({day:i+1,meal,foodId:id,grams:167}))).flat();
 assert.match(validatePlanRequirements({items},{kind:'NUTRITION',requirements:req,catalog:foods}).join(' '),/MAIN_MEAL_FOOD_REQUIRED/);
});
