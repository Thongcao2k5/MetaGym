import assert from 'node:assert/strict';
import test from 'node:test';
import {COACH_AI_NUTRITION_INSTRUCTIONS,parseCoachAiNutritionResponse} from '../src/modules/communication/coach-ai-nutrition-contract.js';
import {COACH_AI_PLAN_INSTRUCTIONS} from '../src/modules/communication/coach-ai-plan-contract.js';
test('Coach task prompts do not inherit general-chat empty CLARIFY answer instructions',()=>{
 for(const prompt of [COACH_AI_PLAN_INSTRUCTIONS,COACH_AI_NUTRITION_INSTRUCTIONS])assert.doesNotMatch(prompt,/đặt answer là chuỗi rỗng/);
});
test('empty model clarification is recoverable without inventing a menu or returning 502',()=>{
 const reply=parseCoachAiNutritionResponse({scope:'CLARIFY',answer:'',plan:null});
 assert.equal(reply.scope,'CLARIFY');assert.equal(reply.plan,null);assert.ok(reply.answer.trim());
});
