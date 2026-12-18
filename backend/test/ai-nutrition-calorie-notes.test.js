import assert from 'node:assert/strict';
import test from 'node:test';
import { parseCoachAiNutritionResponse } from '../src/modules/communication/coach-ai-nutrition-contract.js';

test('AI nutrition notes use app calories while preserving portions and allergy advice', () => {
  const original = { scope: 'GYM', answer: 'Thực đơn khoảng 2.000 kcal/ngày.',
    plan: { title: 'Thực đơn', notes: 'Không dùng đậu phộng; dùng 150 g gà, tổng năng lượng khoảng 2000 kcal/ngày. Uống nước đầy đủ.',
      items: [{ day: 1, meal: 'LUNCH', foodId: '22222222-2222-4222-8222-222222222222', grams: 150 }] } };
  const result = parseCoachAiNutritionResponse(original);
  assert.doesNotMatch(result.plan.notes + result.answer, /(?:2000|2\.000)\s*kcal/i);
  assert.match(result.plan.notes, /Không dùng đậu phộng/);
  assert.match(result.plan.notes, /150 g gà/);
  assert.match(result.plan.notes, /Uống nước đầy đủ/);
  assert.deepEqual(result.plan.items, original.plan.items);
  assert.match(original.plan.notes, /2000 kcal/);
});

test('AI energy ranges and English claims cannot override app-calculated calories', () => {
  const result = parseCoachAiNutritionResponse({ scope: 'GYM', answer: 'About 1,800–2,000 calories per day.',
    plan: { title: 'Thực đơn', notes: 'Ước tính 1 800 calo/ngày; dùng 100 g yến mạch.',
      items: [{ day: 1, meal: 'BREAKFAST', foodId: '22222222-2222-4222-8222-222222222222', grams: 100 }] } });
  assert.doesNotMatch(result.answer, /\d[\d,–]*\s*calories/i);
  assert.doesNotMatch(result.plan.notes, /1 800 calo/);
  assert.match(result.plan.notes, /100 g yến mạch/);
});
