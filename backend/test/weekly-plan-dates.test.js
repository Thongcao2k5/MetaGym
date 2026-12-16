import assert from 'node:assert/strict';
import test from 'node:test';

import {
  WEEK_TIME_ZONE,
  WeeklyPlanDateError,
  dateForWeekdayInWeek,
  formatWeekRangeVi,
  getAdjacentWeekStart,
  getIsoWeekday,
  getVietnamToday,
  getWeekDates,
  getWeekEnd,
  getWeekStart,
  isDateInWeek,
  isValidIsoDate,
  resolveCurrentWeekStart,
  shiftNutritionItemsToWeek,
  shiftTrainingDaysToWeek,
  validateAndNormalizeTrainingDaysInWeek,
} from '../src/modules/training/weekly-plan-dates.js';

test('weekly-plan-dates: VN timezone, Monday-Sunday week bounds, and cross-year week', () => {
  assert.equal(WEEK_TIME_ZONE, 'Asia/Ho_Chi_Minh');

  // Week 14-20/12/2026
  assert.equal(getWeekStart('2026-12-14'), '2026-12-14');
  assert.equal(getWeekStart('2026-12-16'), '2026-12-14');
  assert.equal(getWeekStart('2026-12-20'), '2026-12-14');
  assert.equal(getWeekEnd('2026-12-14'), '2026-12-20');
  assert.deepEqual(getWeekDates('2026-12-14'), [
    '2026-12-14',
    '2026-12-15',
    '2026-12-16',
    '2026-12-17',
    '2026-12-18',
    '2026-12-19',
    '2026-12-20',
  ]);
  assert.equal(formatWeekRangeVi('2026-12-14'), '14/12 – 20/12/2026');

  // Week 21-27/12/2026
  assert.equal(getAdjacentWeekStart('2026-12-14', 1), '2026-12-21');
  assert.equal(getWeekEnd('2026-12-21'), '2026-12-27');
  assert.equal(getAdjacentWeekStart('2026-12-21', -1), '2026-12-14');

  // Cross-year week 28/12/2026 - 03/01/2027
  assert.equal(getAdjacentWeekStart('2026-12-21', 1), '2026-12-28');
  assert.equal(getWeekStart('2027-01-01'), '2026-12-28');
  assert.equal(getWeekStart('2027-01-03'), '2026-12-28');
  assert.equal(getWeekEnd('2026-12-28'), '2027-01-03');
  assert.equal(formatWeekRangeVi('2026-12-28'), '28/12/2026 – 03/01/2027');
});

test('weekly-plan-dates: Sunday 23:59:59 VN -> Monday 00:00:00 VN rollover', () => {
  // 2026-12-20 23:59:59 UTC+7 === 2026-12-20T16:59:59Z
  const sunEnd = new Date('2026-12-20T16:59:59Z');
  assert.equal(getVietnamToday(sunEnd), '2026-12-20');
  assert.equal(getIsoWeekday('2026-12-20'), 7);
  assert.equal(resolveCurrentWeekStart(sunEnd), '2026-12-14');

  // 2026-12-21 00:00:00 UTC+7 === 2026-12-20T17:00:00Z
  const monStart = new Date('2026-12-20T17:00:00Z');
  assert.equal(getVietnamToday(monStart), '2026-12-21');
  assert.equal(getIsoWeekday('2026-12-21'), 1);
  assert.equal(resolveCurrentWeekStart(monStart), '2026-12-21');
});

test('weekly-plan-dates: invalid dates, non-Monday weekStart, and out-of-week dates are rejected', () => {
  assert.equal(isValidIsoDate('2026-02-29'), false);
  assert.equal(isValidIsoDate('2026-02-30'), false);
  assert.equal(isValidIsoDate('2026-13-01'), false);
  assert.equal(isValidIsoDate('2026-W51'), false);
  assert.equal(isValidIsoDate('2024-02-29'), true);

  assert.throws(() => getWeekEnd('2026-12-15'), (err) => err instanceof WeeklyPlanDateError && err.code === 'INVALID_WEEK_START');
  assert.throws(() => getWeekEnd('2026-W51'), (err) => err instanceof WeeklyPlanDateError && err.code === 'INVALID_WEEK_START');
  assert.equal(isDateInWeek('2026-12-21', '2026-12-14'), false);
  assert.equal(isDateInWeek('2026-12-20', '2026-12-14'), true);
  assert.equal(dateForWeekdayInWeek('2026-12-28', 7), '2027-01-03');

  assert.throws(
    () =>
      validateAndNormalizeTrainingDaysInWeek(
        [{ dayNumber: 1, scheduledDate: '2026-12-21', title: 'Ngoài tuần', exercises: [] }],
        '2026-12-14',
      ),
    (err) => err instanceof WeeklyPlanDateError && err.code === 'DATE_OUTSIDE_WEEK',
  );

  assert.throws(
    () =>
      validateAndNormalizeTrainingDaysInWeek(
        [
          { dayNumber: 1, title: 'Buổi 1', exercises: [] },
          { dayNumber: 1, title: 'Trùng buổi 1', exercises: [] },
        ],
        '2026-12-14',
      ),
    (err) => err instanceof WeeklyPlanDateError && err.code === 'DUPLICATE_DAY_IN_WEEK',
  );

  assert.throws(
    () =>
      validateAndNormalizeTrainingDaysInWeek(
        [{ dayNumber: 1, scheduledDate: '2026-12-15', title: 'Sai thứ', exercises: [] }],
        '2026-12-14',
      ),
    (err) => err instanceof WeeklyPlanDateError && err.code === 'WEEKDAY_MISMATCH',
  );
});

test('weekly-plan-dates: shiftTrainingDaysToWeek & shiftNutritionItemsToWeek create independent week-aligned clones', () => {
  const sourceDays = [
    {
      id: 'old-day-1',
      dayNumber: 1,
      scheduledDate: '2026-12-14',
      title: 'Push',
      exercises: [{ id: 'old-ex-1', exerciseId: '00000000-0000-0000-0000-000000000001', sets: 3, reps: '10' }],
    },
    {
      id: 'old-day-2',
      dayNumber: 5,
      scheduledDate: '2026-12-18',
      title: 'Pull',
      exercises: [{ id: 'old-ex-2', exerciseId: '00000000-0000-0000-0000-000000000002', sets: 3, reps: '10' }],
    },
  ];
  const shifted = shiftTrainingDaysToWeek(sourceDays, '2026-12-28');
  assert.equal(shifted[0].scheduledDate, '2026-12-28');
  assert.equal(shifted[0].id, undefined);
  assert.equal(shifted[0].exercises[0].id, undefined);
  assert.equal(shifted[1].scheduledDate, '2027-01-01');
  // Mutating shifted copy must not mutate source
  shifted[0].title = 'Changed';
  assert.equal(sourceDays[0].title, 'Push');

  const sourceItems = [{ day: 1, meal: 'BREAKFAST', foodId: '00000000-0000-0000-0000-000000000003', grams: 150 }];
  const shiftedItems = shiftNutritionItemsToWeek(sourceItems, '2026-12-28');
  shiftedItems[0].grams = 200;
  assert.equal(sourceItems[0].grams, 150);
});
