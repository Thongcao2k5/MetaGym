import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';

void main() {
  group('C1: WeeklyPlanDates & WeeklyPlanCache', () {
    setUp(() {
      WeeklyPlanCache.instance.clearAll();
    });

    test('computes Vietnam week bounds, cross-year range, and date shifting', () {
      expect(
        WeeklyPlanDates.resolveCurrentWeekStart(DateTime.utc(2026, 12, 20, 16, 59, 59)),
        '2026-12-14',
      );
      expect(
        WeeklyPlanDates.resolveCurrentWeekStart(DateTime.utc(2026, 12, 20, 17, 0, 0)),
        '2026-12-21',
      );
      expect(WeeklyPlanDates.weekEndFor('2026-12-28'), '2027-01-03');
      expect(
        WeeklyPlanDates.formatRangeVi('2026-12-28'),
        '28/12/2026 – 03/01/2027',
      );
      expect(WeeklyPlanDates.dateForWeekday('2026-12-28', 7), '2027-01-03');
      expect(WeeklyPlanDates.isDateInWeek('2027-01-03', '2026-12-28'), isTrue);
      expect(WeeklyPlanDates.isDateInWeek('2027-01-04', '2026-12-28'), isFalse);
      expect(WeeklyPlanDates.parseIsoDate('2026-02-29'), isNull);
    });

    test('drops stale responses when switching week/member/kind rapidly and clears on account switch', () {
      final cache = WeeklyPlanCache.instance;
      final keyWeek1 = const WeeklyPlanCacheKey(
        userId: 'coach-1',
        memberId: 'member-a',
        kind: WeeklyPlanKind.training,
        weekStart: '2026-12-14',
      );
      final keyWeek2 = const WeeklyPlanCacheKey(
        userId: 'coach-1',
        memberId: 'member-a',
        kind: WeeklyPlanKind.training,
        weekStart: '2026-12-21',
      );

      final t1 = cache.beginRequest(keyWeek1.scopeKey);
      final t2 = cache.beginRequest(keyWeek2.scopeKey);

      final bundle1 = WeeklyPlanBundle.fromJson({
        'kind': 'TRAINING',
        'weekStart': '2026-12-14',
        'weekEnd': '2026-12-20',
        'isCurrentWeek': true,
        'isFutureWeek': false,
        'canCopyPreviousWeek': false,
        'previousWeekStart': '2026-12-07',
        'legacyUnmappedCount': 0,
        'hasBlockingDanger': false,
      });
      final bundle2 = WeeklyPlanBundle.fromJson({
        'kind': 'TRAINING',
        'weekStart': '2026-12-21',
        'weekEnd': '2026-12-27',
        'isCurrentWeek': false,
        'isFutureWeek': true,
        'canCopyPreviousWeek': true,
        'previousWeekStart': '2026-12-14',
        'legacyUnmappedCount': 0,
        'hasBlockingDanger': false,
      });

      // Late response for request 1 must be ignored after request 2 starts
      expect(cache.putBundleIfLatest(keyWeek1, t1, bundle1), isFalse);
      expect(cache.getBundle(keyWeek1), isNull);

      expect(cache.putBundleIfLatest(keyWeek2, t2, bundle2), isTrue);
      expect(cache.getBundle(keyWeek2)?.weekStart, '2026-12-21');

      cache.clearAll();
      expect(cache.getBundle(keyWeek2), isNull);
    });

    test('TrainingPlan.daysForDate scopes recurring weekday fallback to plan.weekStart', () {
      final plan = TrainingPlan.fromJson({
        'id': 'p1',
        'title': 'Tuần 14-20',
        'status': 'ACTIVE',
        'version': 1,
        'weekStart': '2026-12-14',
        'days': [
          {'id': 'd1', 'dayNumber': 1, 'title': 'Push', 'exercises': []},
        ],
      });

      expect(plan.daysForDate(DateTime(2026, 12, 14)).length, 1);
      expect(plan.daysForDate(DateTime(2026, 12, 21)), isEmpty);
    });
  });
}
