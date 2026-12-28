import assert from 'node:assert/strict';
import test from 'node:test';
import { guardMemberNutritionReply } from '../src/modules/communication/member-nutrition-evidence.js';

const member = {
  role: 'MEMBER', today: '2026-12-28', profile: {},
  nutrition: { entries: [], days: [], logSummary: { days: [], queryLimitReached: false } },
};
const reply = { content: 'Model answer', safetyCategory: 'GYM' };
const assessment = 'Đánh giá nhật ký dinh dưỡng hôm nay';
const history = [
  { role: 'user', content: assessment },
  { role: 'assistant', content: guardMemberNutritionReply({ context: member, question: assessment, reply }).content },
];

// This guard sees an already scoped provider response. It must not turn a
// general question into a demand for a personal food diary.
const general = [
  'Tôi ăn 1 chén cơm thì bao nhiêu calo?',
  'Tôi đã ăn 2 quả trứng, khoảng bao nhiêu kcal?',
  'Nguyên nhân thiếu protein là gì?',
  'Tôi nên ăn gì để đủ protein?',
  'Bỏ bữa sáng có sao không?',
  'Phân tích dinh dưỡng của 100g ức gà',
  '1 chen com bao nhieu calo',
  '1 chén cơm bao nhiêu calo?',
  '1 bát cơm trắng có bao nhiêu kcal?',
  '100g ức gà có bao nhiêu calo?',
  'Một quả chuối có bao nhiêu calo?',
  '1g protein cung cấp bao nhiêu kcal?',
  '1g chất béo có bao nhiêu kcal?',
  '2 quả trứng luộc bao nhiêu calo?',
  'Một tô phở bò bao nhiêu calo?',
  '100g khoai lang có bao nhiêu calo?',
  'Một ly sữa không đường bao nhiêu kcal?',
  '1 muỗng whey có bao nhiêu protein?',
  'Một hộp sữa chua bao nhiêu calo?',
  '100g thịt bò có bao nhiêu đạm?',
  '1 trái táo bao nhiêu calo?',
  '200g cá hồi bao nhiêu calo?',
  '100g đậu phụ bao nhiêu calo?',
  '1 ổ bánh mì bao nhiêu calo?',
  '50g yến mạch bao nhiêu kcal?',
  'Cơm và bánh mì món nào nhiều calo hơn?',
  'Tổng calo của 2 quả trứng và 1 quả chuối?',
  'Tôi cần ăn bao nhiêu calo mỗi ngày để tăng cân?',
  'Nên nạp bao nhiêu kcal trước tập?',
  'Ăn chuối trước tập được không?',
  'Gợi ý bữa sáng giàu đạm',
  'Ăn gì sau khi tập?',
  'Nguồn protein thực vật nào tốt?',
  'Protein là gì?',
  'Whey và creatine khác nhau thế nào?',
  'Creatine là gì?',
  'Khi tập nên uống nước thế nào?',
  'Làm sao để tăng 5kg?',
  'Muốn giảm mỡ nên bắt đầu từ đâu?',
  'Chạy bộ hay đạp xe giảm mỡ tốt hơn?',
  'Hít đất có giúp tăng cơ không?',
  'Tập ngực nên nghỉ giữa hiệp bao lâu?',
  'Ngủ đủ giấc ảnh hưởng thế nào đến tăng cơ?',
  'Ngủ 6 tiếng có ảnh hưởng tăng cơ không?',
  'Làm sao để có động lực đi tập?',
  'Nên tập tại nhà mấy buổi mỗi tuần?',
  'Hướng dẫn squat đúng kỹ thuật',
  'Tập chân xong nên giãn cơ thế nào?',
  'Khởi động trước bơi thế nào?',
  'Cardio có làm mất cơ không?',
  'Cách tăng sức bền khi chạy?',
];
for (const question of general) {
  test('general advice stays intact, including after diary clarification: ' + question, () => {
    for (const context of [member, { role: 'COACH' }]) {
      for (const turns of [[], history]) {
        assert.equal(guardMemberNutritionReply({ context, question, reply, history: turns }), reply,
          context.role + ' with ' + turns.length + ' prior messages');
      }
    }
  });
}

for (const question of [
  'Hôm nay bao nhiêu calo?', 'Tôi nạp bao nhiêu kcal rồi?', 'Tổng calo của tôi?',
  'Tôi đã ăn đủ 2000kcal chưa?', 'Còn thiếu bao nhiêu protein?',
  'Nhật ký hôm nay có đủ protein không?', 'Tôi đạt mục tiêu 2000 kcal chưa?',
  assessment, 'Đánh giá thực đơn hôm qua', 'Tôi ăn đủ protein hôm nay chưa?',
  'Hôm qua tôi đã ăn bao nhiêu calo?', 'Tôi có tuân thủ thực đơn không?',
  'Tổng kcal trong nhật ký ăn uống hôm nay?', 'Kiểm tra nhật ký dinh dưỡng của tôi',
  'Tôi có bỏ bữa nào không?', 'toi da an du kcal chua',
  'Phân tích bữa ăn hôm nay của tôi',
]) {
  test('member diary evidence required: ' + question, () => {
    const result = guardMemberNutritionReply({ context: member, question, reply });
    assert.equal(result.safetyCategory, 'CLARIFY');
    assert.match(result.content, /chưa đủ dữ liệu/i);
    assert.equal(guardMemberNutritionReply({ context: { role: 'COACH' }, question, reply }), reply);
  });
}
for (const question of ['Còn hôm qua?', 'Đã ghi đủ rồi', 'Đủ chưa?', 'Mình ghi đủ rồi', 'Tôi đã ghi đủ các bữa', 'Còn ngày 17/12 thì sao?']) {
  test('diary follow-up remains guarded: ' + question, () => {
    const result = guardMemberNutritionReply({ context: member, question, reply, history });
    assert.equal(result.safetyCategory, 'CLARIFY');
  });
}
test('portion follow-up stays general', () => {
  const turns = [
    { role: 'user', content: '1 chen com bao nhieu calo' },
    { role: 'assistant', content: 'Ước tính cho một chén cơm' },
  ];
  for (const question of ['Vậy còn 2 chén?', 'Còn bánh mì thì sao?', 'Ăn vậy có mập không?']) {
    assert.equal(guardMemberNutritionReply({ context: member, question, reply, history: turns }), reply);
  }
});
