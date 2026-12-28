import { compactMemberQuestion } from './member-ai-budget.js';

const normalize = value => String(value ?? '').normalize('NFD')
  .replace(/[\u0300-\u036f]/g, '').toLowerCase().replaceAll('đ', 'd');

// Only infer a diary assessment from the current request or a direct follow-up.
// A calorie unit by itself says nothing about whether the user logged a meal.
function asksAboutIntake(text) {
  const food = /\b(dinh duong|thuc don|bua|nhat ky an|an uong|kcal|calo|protein|dam|carb|chat beo|da an|an du|an thieu|nap vao)\b/.test(text);
  if (!food) return false;
  const portion = /\b(?:\d+\s*(?:g|kg|ml)|(?:\d+|mot|hai|ba)\s+(?:chen|bat|to|dia|phan|suat|qua|trai|ly|mieng|hop|muong|o))\b/.test(text);
  const diary = /\b(nhat ky|da ghi|ca ngay)\b/.test(text);
  const daily = /\b(hom nay|hom qua|ngay \d+)\b/.test(text);
  const personal = daily || diary || /\b(toi|minh|em|da an|da nap|an du|an thieu|chua|con thieu)\b/.test(text);
  const advice = /\b(nen|lam sao de|an gi de|cach de|co sao khong)\b/.test(text);
  if (/\b(tuan thu|dat muc tieu)\b/.test(text) && !advice) return true;
  if (personal && !advice && /\b(du|thieu|thua|vuot)\b/.test(text)) return true;
  if (/\bbo bua\b/.test(text) && personal && !advice) return true;
  if (/\b(danh gia|phan tich|nhan xet|kiem tra)\b/.test(text)) {
    return diary || daily || !portion;
  }

  const total = /\b(tong|bao nhieu|bn|may|het)\b/.test(text);
  if (!total || advice || /\b(can|muc tieu)\b/.test(text)) return false;
  const recorded = /\b(da an|da nap|da tieu thu|toi an|minh an|toi nap|minh nap|cua toi|cua minh)\b/.test(text);
  return diary || (!portion && (recorded || daily));
}

function continuesIntakeCheck(text, history) {
  const followup = /^(?:(?:vay|the|con|thi|toi|minh|em|da) )*(?:hom qua|hom nay|ngay mai|ngay \d+[/.-]\d+|du|du chua|thieu bao nhieu|ghi (?:du|day du|het)(?: cac bua)?|co|roi|chua)(?: roi| thi sao| nua| khong| a| nhe)*$/.test(text);
  if (!followup) return false;
  const previousAnswer = history.findLast(m => m.role === 'assistant')?.content;
  const previousQuestion = history.findLast(m => m.role === 'user')?.content;
  return /Mình chưa đủ dữ liệu để kết luận/.test(previousAnswer)
    || asksAboutIntake(normalize(previousQuestion));
}

// Daily completeness, measured macros and a Coach-approved energy target are
// not recorded by the current diary contract. Neither rows nor model prose can
// establish them. Fail closed for adequacy/compliance assessment, not for general
// food advice. Applied after cache/model/fast-path resolution and before saving.
export function guardMemberNutritionReply({ reply, question, context, history = [] }) {
  if (context?.role !== 'MEMBER' || !reply
    || !['GYM', 'MIXED', 'CLARIFY'].includes(reply.safetyCategory)) return reply;
  const text = normalize(question).trim().replace(/[?!.]+$/g, '').replace(/\s+/g, ' ').trim();
  if (!asksAboutIntake(text) && !continuesIntakeCheck(text, history)) return reply;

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
