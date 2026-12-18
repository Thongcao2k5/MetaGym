import { compactMemberQuestion } from './member-ai-budget.js';

const normalize = value => String(value ?? '').normalize('NFD')
  .replace(/[\u0300-\u036f]/g, '').toLowerCase().replaceAll('đ', 'd');

// Daily completeness, measured macros and a Coach-approved energy target are
// not recorded by the current diary contract. Neither rows nor model prose can
// establish them. Fail closed for adequacy/compliance assessment, not for general
// food advice. Applied after cache/model/fast-path resolution and before saving.
export function guardMemberNutritionReply({ reply, question, context, history = [] }) {
  if (context?.role !== 'MEMBER' || !reply
    || !['GYM', 'MIXED', 'CLARIFY'].includes(reply.safetyCategory)) return reply;
  const text = normalize(question);
  const previousAnswer = history.filter(m => m.role === 'assistant').at(-1)?.content ?? '';
  const continuingAssessment = /Mình chưa đủ dữ liệu để kết luận/.test(previousAnswer)
    && !/goi y|huong dan|tao |lap |khoi dong|lich tap|bai tap|ky thuat/.test(text);
  const explicitFood = /dinh duong|thuc don|bua|nhat ky an|an uong|kcal|calo|protein|chat dam|da an|an du|an thieu/.test(text);
  const shortFollowup = !explicitFood && text.length < 80
    && /hom qua|hom nay|ngay mai|con |vay|the nao|du chua/.test(text);
  const topic = text + (shortFollowup ? '\n' + normalize(history.filter(m => m.role === 'user').at(-1)?.content) : '');
  const food = /dinh duong|thuc don|bua|nhat ky an|an uong|kcal|calo|protein|chat dam|da an|an du|an thieu/.test(topic);
  const assessment = /danh gia|phan tich|nhan xet|kiem tra|tuan thu|bo bua|\b(?:du|thieu|thua)\b|tong.*(?:kcal|calo)|bao nhieu.*(?:kcal|calo)/.test(topic);
  if ((!food || !assessment) && !continuingAssessment) return reply;

  const projected = compactMemberQuestion({ content: question, context, history }).context;
  const date = projected.dataScope.selectedDate ?? 'ngày bạn muốn đánh giá';
  const nutrition = projected.nutrition;
  const cap = nutrition?.logSummary?.queryLimitReached;
  const unknown = nutrition?.logSummary?.days?.some(day => day.unknownCalories > 0)
    || nutrition?.entries?.some(entry => entry.calories == null);
  const hasSnapshot = nutrition?.days?.some(day => day.date === date && day.plan?.items?.length);
  const aggregate = nutrition?.logSummary?.days?.find(day => day.date === date);
  const facts = aggregate && Number.isInteger(aggregate.recordedItems)
    && Number.isFinite(aggregate.knownCalories) && Number.isInteger(aggregate.unknownCalories)
    ? `Trong phần nhật ký app đã tải cho ${date}: ${aggregate.recordedItems} mục ghi, tổng kcal đã biết là ${Math.round(aggregate.knownCalories * 10) / 10}; ${aggregate.unknownCalories} mục chưa biết kcal. Đây là số liệu bản ghi trong phạm vi tải, không phải kết luận bạn đã ăn đủ hoặc thiếu cả ngày.` : null;
  const notes = [
    `Mình chưa đủ dữ liệu để kết luận mức đủ/thiếu dinh dưỡng hoặc việc tuân thủ cho ${date}. Các mục nhật ký là bản ghi, không chứng minh bạn đã ghi đủ cả ngày; dữ liệu chi tiết có thể đã rút gọn.`,
    ...(facts ? [facts] : []),
    ...(cap ? ['Nhật ký đã chạm giới hạn dữ liệu tải, nên không thể coi phần đang có là toàn bộ ngày.'] : []),
    ...(unknown ? ['Một số mục chưa có kcal; mình không coi chúng là 0 và không tự ước tính phần còn thiếu.'] : []),
    'Bạn đã ghi đầy đủ các bữa và khẩu phần của ngày này chưa? Nếu chưa, bạn bổ sung các món, lượng ăn và kcal đã biết nhé.',
    ...(!hasSnapshot ? ['Bạn có thực đơn hoặc mục tiêu được Coach xác nhận cho đúng ngày này không? Mình chưa có bản đối chiếu đầy đủ, nên không dùng thực đơn ngày khác để kết luận.'] : []),
    'Nếu muốn đánh giá đạm/carbohydrate/chất béo hoặc đủ kcal, bạn cung cấp số liệu và mục tiêu tương ứng đã xác nhận; dữ liệu app hiện chưa đủ để tự kết luận các chỉ số này.',
  ];
  return { ...reply, content: notes.join('\n\n'), safetyCategory: 'CLARIFY',
    workoutSuggestion: null, mealSuggestion: null };
}
