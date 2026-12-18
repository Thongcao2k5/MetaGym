const normalize = value => String(value ?? '').normalize('NFD')
  .replace(/[\u0300-\u036f]/g, '').replaceAll('đ', 'd').toLowerCase();

// Only explicit Coach instructions determine numeric targets. Never infer a
// calorie prescription from weight/diagnosis, or confuse a weekday with frequency.
export function derivePlanRequirements(content, kind, focusSingleWeekday = null) {
  const text = normalize(content);
  const numbers = { mot: 1, hai: 2, ba: 3, bon: 4, nam: 5, sau: 6, bay: 7 };
  const count = '(\\d+|mot|hai|ba|bon|nam|sau|bay)';
  const lastCount = unit => {
    const matches = [...text.matchAll(new RegExp(`\\b${count}\\s*(?:${unit})\\b`, 'g'))];
    const token = matches.at(-1)?.[1];
    const value = numbers[token] ?? Number(token);
    return Number.isInteger(value) && value >= 1 && value <= 7 ? value : null;
  };
  const energy = [...text.matchAll(/\b(\d{1,2}[.,]\d{3}|\d{3,5})\s*(?:kcal|calo|calories?)\b(?:\s*(?:\/|moi|per)\s*(ngay|day|bua|meal|tuan|week))?/g)]
    .filter(match => !['bua', 'meal', 'tuan', 'week'].includes(match[2])
      && (match[2] || !/bua\s+(?:sang|trua|toi|phu)[^.\n]*$/.test(text.slice(0, match.index))));
  const dailyKcal = energy.length ? Number(energy.at(-1)[1].replace(/[.,]/g, '')) : null;
  return {
    sessionsPerWeek: kind === 'TRAINING' ? lastCount('buoi|sessions?|workouts?') : null,
    mealsPerDay: kind === 'NUTRITION' ? lastCount('bua|meals?') : null,
    dailyKcal: kind === 'NUTRITION' ? dailyKcal : null,
    focusSingleWeekday,
  };
}

export function validatePlanRequirements(plan, { kind, requirements, catalog }) {
  const issues = [];
  if (kind === 'TRAINING') {
    if (requirements.sessionsPerWeek && !requirements.focusSingleWeekday
      && plan.days.length !== requirements.sessionsPerWeek) {
      issues.push(`SESSION_COUNT: cần đúng ${requirements.sessionsPerWeek} buổi, đã nhận ${plan.days.length}; ngày nghỉ không xuất thành buổi tập.`);
    }
    return issues;
  }
  // No invented default daily target. Full menus need a Coach-approved target;
  // changing a single meal/day does not prescribe a new full-week energy goal.
  if (!requirements.dailyKcal && !requirements.focusSingleWeekday) {
    return ['ENERGY_TARGET_REQUIRED'];
  }
  const foods = new Map(catalog.map(food => [food.id, food]));
  const days = requirements.focusSingleWeekday ? [requirements.focusSingleWeekday] : [1, 2, 3, 4, 5, 6, 7];
  for (const day of days) {
    const items = plan.items.filter(item => item.day === day);
    if (!items.length) { issues.push(`MISSING_DAY: thiếu ngày ${day}.`); continue; }
    if (requirements.mealsPerDay && new Set(items.map(item => item.meal)).size !== requirements.mealsPerDay) {
      issues.push(`MEAL_COUNT: ngày ${day} cần ${requirements.mealsPerDay} bữa.`);
    }
    for (const meal of ['BREAKFAST', 'LUNCH', 'DINNER']) {
      const main = items.filter(item => item.meal === meal);
      const isExtra = item => /\b(?:whey|protein isolate|protein powder|bot protein|dau an|olive oil|hat hanh nhan|hat dieu|bo dau phong)\b/
        .test(normalize(foods.get(item.foodId)?.name));
      if (main.length && main.every(isExtra)) {
        issues.push(`MAIN_MEAL_FOOD_REQUIRED: ngày ${day}, ${meal} không được chỉ có bột bổ sung, dầu hoặc hạt. Chọn món ăn chính từ catalog; nếu thiếu thì hỏi Coach, không tăng bột/hạt để đạt kcal.`);
      }
    }
    if (requirements.dailyKcal) {
      const kcal = items.reduce((sum, item) => sum + item.grams * Number(foods.get(item.foodId)?.kcalPer100g) / 100, 0);
      if (!Number.isFinite(kcal) || Math.abs(kcal - requirements.dailyKcal) > requirements.dailyKcal * 0.1) {
        issues.push(`DAILY_ENERGY: ngày ${day} tính theo catalog là ${Number.isFinite(kcal) ? Math.round(kcal) : 'chưa biết'} kcal; cần ${requirements.dailyKcal} kcal/ngày ±10%. Tự chọn lại món và khẩu phần, không đổi tổng bằng lời ghi chú.`);
      }
    }
  }
  return issues;
}
