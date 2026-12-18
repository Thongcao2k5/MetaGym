const normalize = value => String(value ?? '').normalize('NFD')
  .replace(/[\u0300-\u036f]/g, '').toLowerCase().replaceAll('đ', 'd');
const bytes = value => JSON.stringify(value).length;

// This is a provider projection, never a mutation of app records or cache data.
export function compactMemberQuestion(question) {
  if (question.context?.role !== 'MEMBER') return question;
  const source = question.context;
  const history = question.history ?? [];
  const content = normalize(question.content);
  const followup = content.length < 80 && !/tap|khoi dong|dinh duong|thuc don|bua|an|calo|kcal/.test(content);
  const topic = content + (followup ? '\n' + normalize(history.filter(m => m.role === 'user').at(-1)?.content) : '');
  const food = /dinh duong|thuc don|bua|nhat ky an|calo|kcal|protein|thuc pham/.test(topic);
  const training = /tap|khoi dong|bai|chan thuong|lich|giao an/.test(topic);
  const includeTraining = training || !food;
  const includeFood = food || !training;
  const dates = [...content.matchAll(/\b\d{4}-\d{2}-\d{2}\b/g)].map(m => m[0]);
  let selectedDate = dates[0] ?? source.today;
  const vnDate = content.match(/\b(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?\b/);
  if (!dates.length && vnDate && source.today) {
    const candidate = `${vnDate[3] ?? source.today.slice(0, 4)}-${vnDate[2].padStart(2, '0')}-${vnDate[1].padStart(2, '0')}`;
    const parsed = new Date(`${candidate}T12:00:00Z`);
    if (!Number.isNaN(parsed.valueOf()) && parsed.toISOString().startsWith(candidate)) selectedDate = candidate;
  }
  if (/hom qua|ngay mai/.test(content) && source.today) {
    const date = new Date(`${source.today}T12:00:00Z`);
    date.setUTCDate(date.getUTCDate() + (/hom qua/.test(content) ? -1 : 1));
    selectedDate = date.toISOString().slice(0, 10);
  }
  const broad = /tuan|thang|gan day|week|month|thu\s*(?:hai|ba|tu|nam|sau|bay|[2-7])|chu nhat/.test(content);
  const matches = item => {
    const value = item.date ?? item.plan_date ?? item.scheduled_date ?? item.scheduledDate ?? item.scheduled_start_at ?? item.scheduled_at ?? item.performed_at ?? item.performedAt;
    const date = value instanceof Date ? new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit' }).format(value) : String(value ?? '');
    return broad || date.startsWith(selectedDate);
  };
  const context = structuredClone({ role: source.role, today: source.today,
    timeZone: source.timeZone, profile: source.profile });
  for (const key of ['healthNotes', 'injuryNotes', 'dietaryPreferences', 'allergies', 'allergens',
    'health_notes', 'injury_notes', 'dietary_preferences']) {
    if (source[key] !== undefined) context[key] = structuredClone(source[key]);
  }
  const lists = [];
  const available = {};
  const select = (key, items, filter = matches, limit = broad ? 7 : 3) => {
    available[key] = Array.isArray(items) ? items.length : 0;
    const result = (Array.isArray(items) ? items : []).filter(filter).slice(0, limit);
    lists.push(result);
    return result;
  };
  if (includeTraining) {
    context.activePlan = source.activePlan ? { ...structuredClone(source.activePlan),
      days: select('trainingDays', source.activePlan.days, item => matches(item) || (!item.scheduled_date && !item.scheduledDate)) } : null;
    context.selfTraining = select('selfTraining', source.selfTraining);
    context.coachSessions = select('coachSessions', source.coachSessions);
    context.recentWorkouts = select('recentWorkouts', source.recentWorkouts);
  }
  if (includeFood && source.nutrition) {
    const nutrition = source.nutrition;
    const weekday = new Date(`${selectedDate}T12:00:00Z`).getUTCDay() || 7;
    context.nutrition = {
      ...(nutrition.logSummary ? { logSummary: { queryLimitReached: nutrition.logSummary.queryLimitReached,
        days: structuredClone(nutrition.logSummary.days.filter(matches)) } } : {}),
      activePlan: nutrition.activePlan ? { ...structuredClone(nutrition.activePlan),
        content: nutrition.activePlan.content?.slice(0, 600),
        items: select('activeMeals', nutrition.activePlan.items, item => broad || Number(item.day) === weekday, broad ? 42 : 12) } : null,
      days: select('nutritionDays', nutrition.days),
      entries: select('mealLogs', nutrition.entries, matches, broad ? 28 : 12),
    };
    // Snapshot remains paired to its own date; never substitute today's active
    // menu for yesterday's missing snapshot or treat null calories as zero.
  }
  if (source.webResearch) context.webResearch = structuredClone(source.webResearch);
  context.dataScope = { selectedDate, period: broad ? 'recent bounded records' : 'selected date', available,
    summary: 'Dữ liệu đã chọn theo câu hỏi và bị giới hạn. Phần bị lược bỏ/không có không chứng minh chưa tập/chưa ăn. Chỉ đối chiếu nhật ký với thực đơn cùng ngày; kcal null là chưa biết. Hồ sơ sức khỏe được giữ nguyên. Nếu thiếu dữ liệu, hỏi bổ sung.' };
  while (bytes(context) > 6000) {
    const largest = lists.filter(list => list.length).sort((a, b) => bytes(b) - bytes(a))[0];
    if (!largest) throw Object.assign(new Error('Hồ sơ hoặc câu hỏi vượt ngân sách dữ liệu AI; hãy chia nhỏ yêu cầu.'), { status: 413, apiCode: 'AI_PROMPT_BUDGET_EXCEEDED' });
    largest.pop();
  }
  // Keep only complete recent user/assistant pairs, without cutting a turn.
  const pairs = [];
  for (let i = 0; i + 1 < history.length; i++) {
    if (history[i].role === 'user' && history[i + 1].role === 'assistant') {
      pairs.push([history[i], history[++i]]);
    }
  }
  const selectedHistory = [];
  for (const pair of pairs.reverse()) {
    if (bytes([...pair, ...selectedHistory]) > 1200) break;
    selectedHistory.unshift(...pair);
    if (selectedHistory.length >= 4) break;
  }
  return { ...question, context, history: selectedHistory };
}
