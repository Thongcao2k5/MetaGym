import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/training/data/member_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/member_coach_nutrition_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_curriculum_detail_page.dart';

void main() {
  testWidgets(
    'C4: MemberCurriculumDetailPage scopes by week, never exposes drafts/future on current week, and drops stale rapid responses',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);
      final prevWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, -1);

      final slowNextCompleter = Completer<TrainingPlan?>();
      final fakeService = _MemberWeeklyTrainingService(
        currentWeek: currentWeek,
        nextWeek: nextWeek,
        slowNextCompleter: slowNextCompleter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: MemberCurriculumDetailPage(service: fakeService),
        ),
      );
      await tester.pumpAndSettle();

      // Current week renders ONLY current week plan, never future week plan or Coach draft.
      expect(find.byKey(const Key('weekly-prev-week-btn')), findsOneWidget);
      expect(find.byKey(const Key('weekly-next-week-btn')), findsOneWidget);
      expect(find.text('Buổi 1 tuần hiện tại'), findsOneWidget);
      expect(find.text('Squat'), findsOneWidget);
      expect(find.text('Buổi tương lai'), findsNothing);
      expect(find.text('Bản nháp riêng của Coach'), findsNothing);

      // Tap Next (slow delayed response) then immediately tap Prev twice to go to prevWeek (empty):
      await tester.tap(find.byKey(const Key('weekly-next-week-btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('weekly-prev-week-btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('weekly-prev-week-btn')));
      await tester.pumpAndSettle();

      // Now even when slow nextWeek response completes late, prevWeek remains empty and does not flicker nextWeek!
      slowNextCompleter.complete(
        TrainingPlan(
          id: 'plan-future',
          title: 'Giáo án tuần tương lai',
          status: 'ACTIVE',
          version: 1,
          weekStart: nextWeek,
          days: const [TrainingDay(dayNumber: 1, title: 'Buổi tương lai')],
        ),
      );
      await tester.pumpAndSettle();
      expect(fakeService.requestedWeeks, containsAll([currentWeek, nextWeek, prevWeek]));
      expect(find.text('Buổi tương lai'), findsNothing);
      expect(find.text('Chưa có kế hoạch tập luyện'), findsOneWidget);
    },
  );

  testWidgets(
    'C4: MemberCoachNutritionPage uses week selector, passes weekStart query, and replaces Lặp hằng tuần with week range',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);
      final adapter = _MemberNutritionWeeklyAdapter(
        currentWeek: currentWeek,
        nextWeek: nextWeek,
      );
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: MemberCoachNutritionPage(apiClient: api),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.requestedWeekStarts, contains(currentWeek));
      expect(find.text('Thực đơn Tuần Hiện Tại'), findsOneWidget);
      expect(find.textContaining('Lặp hằng tuần'), findsNothing);
      expect(
        find.textContaining(WeeklyPlanDates.formatRangeVi(currentWeek)),
        findsWidgets,
      );

      // Next week has no published meal plan -> empty state.
      await tester.tap(find.byTooltip('Kỳ sau'));
      await tester.pumpAndSettle();
      expect(adapter.requestedWeekStarts, contains(nextWeek));
      expect(find.text('Chưa có thực đơn từ Coach'), findsOneWidget);
    },
  );
}

class _MemberWeeklyTrainingService implements MemberTrainingService {
  _MemberWeeklyTrainingService({
    required this.currentWeek,
    required this.nextWeek,
    required this.slowNextCompleter,
  });

  final String currentWeek;
  final String nextWeek;
  final Completer<TrainingPlan?> slowNextCompleter;
  final List<String?> requestedWeeks = [];

  @override
  Future<TrainingPlan?> getActive({String? weekStart}) async {
    requestedWeeks.add(weekStart);
    if (weekStart == nextWeek) {
      return slowNextCompleter.future;
    }
    if (weekStart == currentWeek || weekStart == null) {
      return TrainingPlan(
        id: 'plan-curr',
        title: 'Giáo án tuần hiện tại',
        status: 'ACTIVE',
        version: 1,
        weekStart: currentWeek,
        days: [
          TrainingDay(
            dayNumber: 1,
            scheduledDate: currentWeek,
            title: 'Buổi 1 tuần hiện tại',
            exercises: const [
              TrainingExercise(
                exerciseId: 'ex-1',
                exerciseName: 'Squat',
                displayOrder: 1,
                sets: 3,
                reps: '10',
              ),
            ],
          ),
        ],
      );
    }
    return null;
  }

  @override
  Future<List<TrainingPlan>> getHistory({String? weekStart}) async => const [];

  @override
  Future<TrainingPlan> getPlan(String id) => throw UnimplementedError();
}

class _MemberNutritionWeeklyAdapter implements HttpClientAdapter {
  _MemberNutritionWeeklyAdapter({
    required this.currentWeek,
    required this.nextWeek,
  });

  final String currentWeek;
  final String nextWeek;
  final List<String?> requestedWeekStarts = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/meal-plans/me') {
      final weekStart = options.queryParameters['weekStart']?.toString();
      requestedWeekStarts.add(weekStart);
      if (weekStart == currentWeek || weekStart == null) {
        return ResponseBody.fromString(
          jsonEncode({
            'data': [
              {
                'id': 'mp-curr',
                'title': 'Thực đơn Tuần Hiện Tại',
                'status': 'ACTIVE',
                'weekStart': currentWeek,
                'items': [
                  {
                    'day': DateTime.now().weekday,
                    'meal': 'BREAKFAST',
                    'foodId': 'f-1',
                    'foodName': 'Yến mạch',
                    'kcalPer100g': 380,
                    'grams': 100,
                  },
                ],
              },
            ],
          }),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'data': <Object>[]}),
        200,
        headers: {Headers.contentTypeHeader: ['application/json']},
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'data': const <Object>[]}),
      200,
      headers: {Headers.contentTypeHeader: ['application/json']},
    );
  }

  @override
  void close({bool force = false}) {}
}
