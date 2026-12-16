export const WEEK_TIME_ZONE = 'Asia/Ho_Chi_Minh';

const VN_DATE_FORMATTER = new Intl.DateTimeFormat('en-CA', {
  timeZone: WEEK_TIME_ZONE,
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

export class WeeklyPlanDateError extends Error {
  constructor(code, message, details = {}) {
    super(message);
    this.name = 'WeeklyPlanDateError';
    this.status = 422;
    this.code = code;
    this.details = details;
  }
}

export function isValidIsoDate(value) {
  if (typeof value !== 'string') return false;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value.trim());
  if (!match) return false;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  if (month < 1 || month > 12 || day < 1 || day > 31) return false;
  const dt = new Date(Date.UTC(year, month - 1, day));
  return (
    dt.getUTCFullYear() === year &&
    dt.getUTCMonth() === month - 1 &&
    dt.getUTCDate() === day
  );
}

function toUtcDate(isoDate) {
  if (!isValidIsoDate(isoDate)) {
    throw new WeeklyPlanDateError('INVALID_DATE', `Ngày không hợp lệ: ${isoDate}`, { date: isoDate });
  }
  const [y, m, d] = isoDate.trim().split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d));
}

function formatUtcDate(dt) {
  const y = String(dt.getUTCFullYear()).padStart(4, '0');
  const m = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const d = String(dt.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function addDaysToIsoDate(isoDate, deltaDays) {
  const dt = toUtcDate(isoDate);
  dt.setUTCDate(dt.getUTCDate() + deltaDays);
  return formatUtcDate(dt);
}

export function getVietnamToday(now = new Date()) {
  return VN_DATE_FORMATTER.format(now);
}

/**
 * Returns ISO weekday: 1 = Monday .. 7 = Sunday.
 */
export function getIsoWeekday(isoDate) {
  const dt = toUtcDate(isoDate);
  const day = dt.getUTCDay();
  return day === 0 ? 7 : day;
}

export function getWeekStart(isoDate) {
  const weekday = getIsoWeekday(isoDate);
  return addDaysToIsoDate(isoDate, -(weekday - 1));
}

export function resolveCurrentWeekStart(now = new Date()) {
  return getWeekStart(getVietnamToday(now));
}

export function assertMondayWeekStart(weekStart) {
  if (!isValidIsoDate(weekStart)) {
    throw new WeeklyPlanDateError(
      'INVALID_WEEK_START',
      'Ngày bắt đầu tuần phải đúng định dạng YYYY-MM-DD.',
      { weekStart },
    );
  }
  if (getIsoWeekday(weekStart) !== 1) {
    throw new WeeklyPlanDateError(
      'INVALID_WEEK_START',
      'Ngày bắt đầu tuần phải là thứ Hai.',
      { weekStart, weekday: getIsoWeekday(weekStart) },
    );
  }
  return weekStart.trim();
}

export function getWeekEnd(weekStart) {
  const monday = assertMondayWeekStart(weekStart);
  return addDaysToIsoDate(monday, 6);
}

export function getWeekDates(weekStart) {
  const monday = assertMondayWeekStart(weekStart);
  return Array.from({ length: 7 }, (_, index) => addDaysToIsoDate(monday, index));
}

export function getAdjacentWeekStart(weekStart, deltaWeeks) {
  const monday = assertMondayWeekStart(weekStart);
  if (!Number.isInteger(deltaWeeks)) {
    throw new WeeklyPlanDateError('INVALID_WEEK_DELTA', 'Số tuần dịch chuyển phải là số nguyên.');
  }
  return addDaysToIsoDate(monday, deltaWeeks * 7);
}

export function dateForWeekdayInWeek(weekStart, weekday1To7) {
  const monday = assertMondayWeekStart(weekStart);
  if (!Number.isInteger(weekday1To7) || weekday1To7 < 1 || weekday1To7 > 7) {
    throw new WeeklyPlanDateError(
      'INVALID_WEEKDAY',
      'Thứ trong tuần phải nằm trong khoảng 1..7 (Thứ 2..Chủ nhật).',
      { weekday: weekday1To7 },
    );
  }
  return addDaysToIsoDate(monday, weekday1To7 - 1);
}

export function isDateInWeek(isoDate, weekStart) {
  if (!isValidIsoDate(isoDate)) return false;
  const monday = assertMondayWeekStart(weekStart);
  const sunday = getWeekEnd(monday);
  const normalized = isoDate.trim();
  return normalized >= monday && normalized <= sunday;
}

export function isFutureWeek(weekStart, now = new Date()) {
  const monday = assertMondayWeekStart(weekStart);
  return monday > resolveCurrentWeekStart(now);
}

export function formatWeekRangeVi(weekStart) {
  const monday = assertMondayWeekStart(weekStart);
  const sunday = getWeekEnd(monday);
  const [my, mm, md] = monday.split('-');
  const [sy, sm, sd] = sunday.split('-');
  if (my === sy) {
    return `${md}/${mm} – ${sd}/${sm}/${sy}`;
  }
  return `${md}/${mm}/${my} – ${sd}/${sm}/${sy}`;
}

/**
 * Validates training days belong strictly to [weekStart, weekEnd].
 * Supports multi-session days via dayNumber = sessionSlot * 7 + weekday (1..7),
 * or unique scheduledDates when single-session per day.
 * Never silently truncates out-of-week or duplicate days.
 */
export function validateAndNormalizeTrainingDaysInWeek(days, weekStart) {
  const monday = assertMondayWeekStart(weekStart);
  const sunday = getWeekEnd(monday);
  if (!Array.isArray(days)) {
    throw new WeeklyPlanDateError('INVALID_DAYS', 'Danh sách ngày tập không hợp lệ.');
  }
  if (days.length > 28) {
    throw new WeeklyPlanDateError(
      'WEEK_LIMIT_EXCEEDED',
      'Mỗi tuần chỉ cho phép tối đa 28 buổi tập (7 ngày, tối đa 4 buổi/ngày).',
      { count: days.length },
    );
  }
  const seenSlots = new Set();
  const uniqueWeekdays = new Set();
  const normalized = [];

  for (const day of days) {
    const dayNumber = Number(day.dayNumber);
    if (!Number.isInteger(dayNumber) || dayNumber < 1 || dayNumber > 28) {
      throw new WeeklyPlanDateError(
        'INVALID_DAY_NUMBER',
        `dayNumber không hợp lệ trong tuần (${day.dayNumber}).`,
        { dayNumber: day.dayNumber },
      );
    }
    const weekdayFromDayNumber = ((dayNumber - 1) % 7) + 1;
    const sessionSlot = Math.floor((dayNumber - 1) / 7);
    let scheduledDate = day.scheduledDate ? String(day.scheduledDate).trim() : null;

    if (scheduledDate) {
      if (!isValidIsoDate(scheduledDate)) {
        throw new WeeklyPlanDateError(
          'INVALID_SCHEDULED_DATE',
          `Ngày tập không hợp lệ: ${scheduledDate}`,
          { scheduledDate, dayNumber },
        );
      }
      if (scheduledDate < monday || scheduledDate > sunday) {
        throw new WeeklyPlanDateError(
          'DATE_OUTSIDE_WEEK',
          `Ngày ${scheduledDate} nằm ngoài tuần ${monday}..${sunday}.`,
          { scheduledDate, weekStart: monday, weekEnd: sunday, dayNumber },
        );
      }
      const actualWeekday = getIsoWeekday(scheduledDate);
      if (actualWeekday !== weekdayFromDayNumber) {
        throw new WeeklyPlanDateError(
          'WEEKDAY_MISMATCH',
          `Ngày ${scheduledDate} (thứ ${actualWeekday === 7 ? 'CN' : actualWeekday + 1}) không khớp dayNumber ${dayNumber}.`,
          { scheduledDate, actualWeekday, dayNumber },
        );
      }
    } else {
      scheduledDate = dateForWeekdayInWeek(monday, weekdayFromDayNumber);
    }

    const slotKey = `${scheduledDate}:${sessionSlot}`;
    if (seenSlots.has(slotKey)) {
      throw new WeeklyPlanDateError(
        'DUPLICATE_DAY_IN_WEEK',
        `Trùng lịch ngày ${scheduledDate} (buổi ${sessionSlot + 1}).`,
        { scheduledDate, sessionSlot, dayNumber },
      );
    }
    seenSlots.add(slotKey);
    uniqueWeekdays.add(weekdayFromDayNumber);
    normalized.push({
      ...structuredClone(day),
      dayNumber,
      scheduledDate,
    });
  }

  if (uniqueWeekdays.size > 7) {
    throw new WeeklyPlanDateError('WEEK_LIMIT_EXCEEDED', 'Một tuần tối đa 7 ngày.');
  }

  normalized.sort((a, b) => a.dayNumber - b.dayNumber);
  return normalized;
}

export function shiftTrainingDaysToWeek(days, targetWeekStart) {
  const monday = assertMondayWeekStart(targetWeekStart);
  if (!Array.isArray(days)) return [];
  return days.map((day) => {
    const weekday = day.scheduledDate && isValidIsoDate(day.scheduledDate)
      ? getIsoWeekday(day.scheduledDate)
      : ((Number(day.dayNumber) - 1) % 7) + 1;
    const slot = Math.floor((Number(day.dayNumber) - 1) / 7);
    const cloned = structuredClone(day);
    delete cloned.id;
    cloned.dayNumber = slot * 7 + weekday;
    cloned.scheduledDate = dateForWeekdayInWeek(monday, weekday);
    cloned.exercises = (cloned.exercises ?? []).map((ex) => {
      const next = structuredClone(ex);
      delete next.id;
      return next;
    });
    cloned.meals = (cloned.meals ?? []).map((meal) => {
      const next = structuredClone(meal);
      delete next.id;
      return next;
    });
    return cloned;
  });
}

export function shiftNutritionItemsToWeek(items, targetWeekStart) {
  assertMondayWeekStart(targetWeekStart);
  if (!Array.isArray(items)) return [];
  return items.map((item) => structuredClone(item));
}
