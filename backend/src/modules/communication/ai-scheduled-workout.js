// Read an existing schedule deterministically; never generate or change a plan here.
export function scheduledWorkoutReply({content, context = {}, role}) {
  if (role !== 'MEMBER') return null;
  const question = String(content).normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd').toLowerCase().trim().replace(/[.?!]+$/, '');
  const todayQueries = ['goi y bai tap hom nay phu hop voi minh', 'hom nay tap gi', 'bai tap hom nay', 'lich tap hom nay'];
  const tomorrowQueries = ['ngay mai tap gi', 'bai tap ngay mai', 'lich tap ngay mai'];
  if (!todayQueries.includes(question) && !tomorrowQueries.includes(question)) return null;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(context.today ?? '')) return null;
  const date = new Date(`${context.today}T12:00:00Z`);
  if (Number.isNaN(date.getTime())) return null;
  if (tomorrowQueries.includes(question)) date.setUTCDate(date.getUTCDate() + 1);
  const target = date.toISOString().slice(0,10);
  const personal = (context.selfTraining ?? []).filter(day => day.plan_date === target);
  const days = context.activePlan?.days ?? [];
  // Legacy plans with multiple sessions per weekday require their own mapping.
  if (!personal.length && days.some(day => !day.scheduled_date && (day.day_number < 1 || day.day_number > 7))) return null;
  const planInRange = (!context.activePlan?.startDate || target >= context.activePlan.startDate)
    && (!context.activePlan?.endDate || target <= context.activePlan.endDate);
  const selected = personal.length ? personal : !planInRange ? [] : days.filter(day => day.scheduled_date
    ? day.scheduled_date === target : day.day_number === (date.getUTCDay() || 7));
  if (!personal.length && !days.length) return null;
  if (!selected.length && context.coachSessions?.length) return null;
  const source = personal.length ? 'lịch tập cá nhân' : 'giáo án Coach đang áp dụng';
  let workoutSuggestion = null;
  if (selected.length === 1) {
    const exercises = selected[0].exercises ?? [];
    if (exercises.length > 0 && exercises.length <= 20 && exercises.every(item =>
      typeof item.name === 'string' && item.name.length <= 120 && item.name.trim() &&
      Number.isInteger(item.sets) && item.sets >= 1 && item.sets <= 20 &&
      typeof item.reps === 'string' && item.reps.trim() && item.reps.length <= 40)) {
      workoutSuggestion = {title:String(selected[0].title).slice(0,120),
        notes:`Theo ${source}, ngày ${target}. Giữ nguyên bài và khối lượng đã lưu.`,
        exercises:exercises.map(({name,sets,reps}) => ({name,sets,reps}))};
    }
  }
  const contentText = selected.length
    ? `Theo ${source}, ngày ${target}:\n${selected.map(day => `${day.title}\n${(day.exercises ?? []).map(item =>
      `• ${item.name}: ${item.sets ?? 'chưa ghi'} hiệp × ${item.reps ?? 'chưa ghi'} lần`).join('\n')}`).join('\n\n')}\n\nĐây là lịch đã lưu trong app, chưa thay đổi giáo án. Nếu có đau hoặc cần điều chỉnh, hãy trao đổi với Coach trước khi tập.`
    : `Ngày ${target} chưa có buổi tập trong lịch cá nhân hoặc giáo án Coach đã tải từ app. Mình không tự thêm bài hoặc chuyển buổi từ ngày khác.`;
  return {content:contentText, provider:'METAGYM_APP', modelName:'app-schedule-v1', safetyCategory:'GYM', workoutSuggestion, mealSuggestion:null};
}
