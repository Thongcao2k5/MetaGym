import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';

void main() {
  setUp(() {
    WeeklyPlanCache.instance.clearAll();
  });

  testWidgets(
    'D4: CoachPlanFormPage current-edit preserves form on 409 and reuses exact idempotencyKey when retrying after lost response',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final nextWeek = WeeklyPlanDates.adjacentWeekStart(
        WeeklyPlanDates.resolveCurrentWeekStart(),
        1,
      );
      final adapter = _CurrentUpdateAdapter(nextWeek: nextWeek);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final baseline = TrainingPlan(
        id: 'pub-cur-1',
        title: 'Giáo án hiện tại V1',
        status: 'ACTIVE',
        version: 1,
        weekStart: nextWeek,
        days: [
          TrainingDay(
            dayNumber: 1,
            scheduledDate: WeeklyPlanDates.dateForWeekday(nextWeek, 1),
            title: 'Thân trên',
            exercises: const [
              TrainingExercise(
                exerciseId: 'ex-1',
                exerciseName: 'Bench Press',
                displayOrder: 1,
                sets: 3,
                reps: '10',
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachPlanFormPage(
            memberId: 'member-d4',
            memberName: 'Học viên D4',
            service: CoachTrainingApi(api),
            weeklyPlanApi: WeeklyPlanApi(api),
            plan: baseline,
            weekStart: nextWeek,
            editingCurrent: true,
            baselinePublishedId: 'pub-cur-1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      const newTitle = 'Giáo án V2 retry cùng khóa';
      await tester.enterText(find.byKey(const Key('ai-plan-title')), newTitle);
      await tester.pumpAndSettle();

      // 1) First attempt returns 409 STALE_WEEK_STATE -> form stays open & preserves newTitle
      adapter.updateMode = _UpdateMode.conflict409;
      await _tapSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(1));
      final formScroll = find
          .descendant(
            of: find.byKey(const Key('coach-plan-form-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('ai-plan-title')),
        -250,
        scrollable: formScroll,
      );
      expect(find.byKey(const Key('ai-plan-title')), findsOneWidget);
      final titleAfter409 = tester.widget<TextField>(
        find.byKey(const Key('ai-plan-title')),
      );
      expect(titleAfter409.controller?.text, newTitle);

      // 2) Next attempt fails with transient 503 / lost response, then retry succeeds -> must reuse exact idempotencyKey!
      adapter.updateMode = _UpdateMode.transient503;
      await _tapSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(2));

      adapter.updateMode = _UpdateMode.ok200;
      await _tapSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(3));

      expect(
        adapter.updateBodies[1]['idempotencyKey'],
        isNotNull,
      );
      expect(
        adapter.updateBodies[2]['idempotencyKey'],
        adapter.updateBodies[1]['idempotencyKey'],
        reason: 'Retrying unchanged current-plan update must reuse the exact same idempotencyKey',
      );
    },
  );

  testWidgets(
    'D4 Round 2: CoachPlanFormPage generates fresh key after edit and resets conflicted key on 409 IDEMPOTENCY_KEY_CONFLICT while keeping form',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final nextWeek = WeeklyPlanDates.adjacentWeekStart(
        WeeklyPlanDates.resolveCurrentWeekStart(),
        1,
      );
      final adapter = _CurrentUpdateAdapter(nextWeek: nextWeek);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final baseline = TrainingPlan(
        id: 'pub-cur-1',
        title: 'Giáo án hiện tại V1',
        status: 'ACTIVE',
        version: 1,
        weekStart: nextWeek,
        days: [
          TrainingDay(
            dayNumber: 1,
            scheduledDate: WeeklyPlanDates.dateForWeekday(nextWeek, 1),
            title: 'Thân trên',
            exercises: const [
              TrainingExercise(
                exerciseId: 'ex-1',
                exerciseName: 'Bench Press',
                displayOrder: 1,
                sets: 3,
                reps: '10',
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachPlanFormPage(
            memberId: 'member-d4',
            memberName: 'Học viên D4',
            service: CoachTrainingApi(api),
            weeklyPlanApi: WeeklyPlanApi(api),
            plan: baseline,
            weekStart: nextWeek,
            editingCurrent: true,
            baselinePublishedId: 'pub-cur-1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      const firstTitle = 'Giáo án lần 1';
      await tester.enterText(find.byKey(const Key('ai-plan-title')), firstTitle);
      await tester.pumpAndSettle();
      adapter.updateMode = _UpdateMode.transient503;
      await _tapSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(1));

      // Editing title after failure MUST produce a strictly new idempotencyKey
      final formScroll = find
          .descendant(
            of: find.byKey(const Key('coach-plan-form-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('ai-plan-title')),
        -250,
        scrollable: formScroll,
      );
      const editedTitle = 'Giáo án đã sửa nội dung mới';
      await tester.enterText(find.byKey(const Key('ai-plan-title')), editedTitle);
      await tester.pumpAndSettle();

      adapter.updateMode = _UpdateMode.idempotencyConflict409;
      await _tapSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(2));
      expect(
        adapter.updateBodies[1]['idempotencyKey'],
        isNot(adapter.updateBodies[0]['idempotencyKey']),
        reason: 'Editing payload after failure must generate a new idempotencyKey',
      );

      // 409 IDEMPOTENCY_KEY_CONFLICT must preserve form text, show message, AND rotate key on retry
      await tester.scrollUntilVisible(
        find.byKey(const Key('ai-plan-title')),
        -250,
        scrollable: formScroll,
      );
      expect(
        tester.widget<TextField>(find.byKey(const Key('ai-plan-title'))).controller?.text,
        editedTitle,
      );
      await tester.scrollUntilVisible(
        find.textContaining('Khóa yêu cầu đã được dùng'),
        -250,
        scrollable: formScroll,
      );
      expect(find.textContaining('Khóa yêu cầu đã được dùng'), findsOneWidget);

      adapter.updateMode = _UpdateMode.ok200;
      await _tapSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(3));
      expect(
        adapter.updateBodies[2]['idempotencyKey'],
        isNot(adapter.updateBodies[1]['idempotencyKey']),
        reason: 'After 409 IDEMPOTENCY_KEY_CONFLICT, next retry must obtain a fresh key',
      );
    },
  );

  testWidgets(
    'D4 Round 2: MealPlansPage generates fresh key after notes edit and rotates key after 409 IDEMPOTENCY_KEY_CONFLICT while keeping edits',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final curWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      final adapter = _CurrentUpdateAdapter(nextWeek: curWeek, isNutrition: true);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: MealPlansPage(
            memberId: 'member-d4',
            memberName: 'Học viên D4',
            editable: true,
            apiClient: api,
            initialWeekStart: curWeek,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('weekly-edit-published-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('weekly-edit-published-btn')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('meal-edit-notes-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('meal-edit-notes-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('meal-notes-input')), 'Ghi chú A');
      await tester.tap(find.byKey(const Key('meal-save-notes-btn')));
      await tester.pumpAndSettle();

      adapter.updateMode = _UpdateMode.transient503;
      await _tapMealSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(1));

      // Edit notes after failure -> strictly new key + 409 IDEMPOTENCY_KEY_CONFLICT keeps form & message
      await tester.scrollUntilVisible(
        find.byKey(const Key('meal-edit-notes-btn')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('meal-edit-notes-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('meal-notes-input')), 'Ghi chú B đã sửa');
      await tester.tap(find.byKey(const Key('meal-save-notes-btn')));
      await tester.pumpAndSettle();

      adapter.updateMode = _UpdateMode.idempotencyConflict409;
      await _tapMealSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(2));
      expect(
        adapter.updateBodies[1]['idempotencyKey'],
        isNot(adapter.updateBodies[0]['idempotencyKey']),
      );
      expect(find.textContaining('Khóa yêu cầu đã được dùng'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Ghi chú B đã sửa'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Ghi chú B đã sửa'), findsOneWidget);

      // Subsequent attempt after 409 IDEMPOTENCY_KEY_CONFLICT must rotate to a fresh key
      adapter.updateMode = _UpdateMode.conflict409;
      await _tapMealSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(3));
      expect(
        adapter.updateBodies[2]['idempotencyKey'],
        isNot(adapter.updateBodies[1]['idempotencyKey']),
      );
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'D4: MealPlansPage current-edit preserves notes on 409 and reuses exact idempotencyKey across retry',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final curWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      final adapter = _CurrentUpdateAdapter(nextWeek: curWeek, isNutrition: true);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: MealPlansPage(
            memberId: 'member-d4',
            memberName: 'Học viên D4',
            editable: true,
            apiClient: api,
            initialWeekStart: curWeek,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch from published view into direct current-edit mode
      await tester.scrollUntilVisible(
        find.byKey(const Key('weekly-edit-published-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('weekly-edit-published-btn')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('meal-edit-notes-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('meal-edit-notes-btn')));
      await tester.pumpAndSettle();

      const updatedNotes = 'Ghi chú hiện tại D4 giữ nguyên khi 409';
      await tester.enterText(
        find.byKey(const Key('meal-notes-input')),
        updatedNotes,
      );
      await tester.tap(find.byKey(const Key('meal-save-notes-btn')));
      await tester.pumpAndSettle();

      // 1) Transient 503 then retry 200 -> exact same idempotencyKey
      adapter.updateMode = _UpdateMode.transient503;
      await _tapMealSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(1));

      adapter.updateMode = _UpdateMode.conflict409;
      await _tapMealSendAndConfirm(tester);
      expect(adapter.updateBodies, hasLength(2));
      expect(
        adapter.updateBodies[1]['idempotencyKey'],
        adapter.updateBodies[0]['idempotencyKey'],
        reason: 'Retrying MealPlansPage current-plan update must reuse the same idempotencyKey',
      );
      await tester.scrollUntilVisible(
        find.textContaining(updatedNotes),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining(updatedNotes), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    },
  );
}

Future<void> _tapSendAndConfirm(WidgetTester tester) async {
  final formScroll = find
      .descendant(
        of: find.byKey(const Key('coach-plan-form-list')),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(
    find.byKey(const Key('plan-form-preview-send-btn')),
    250,
    scrollable: formScroll,
  );
  await tester.ensureVisible(find.byKey(const Key('plan-form-preview-send-btn')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('plan-form-preview-send-btn')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
  await tester.pumpAndSettle();
}

Future<void> _tapMealSendAndConfirm(WidgetTester tester) async {
  final listScroll = find.byType(Scrollable).first;
  await tester.scrollUntilVisible(
    find.byKey(const Key('meal-preview-send-btn')),
    250,
    scrollable: listScroll,
  );
  await tester.ensureVisible(find.byKey(const Key('meal-preview-send-btn')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('meal-preview-send-btn')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
  await tester.pumpAndSettle();
}

enum _UpdateMode { conflict409, idempotencyConflict409, transient503, ok200 }

class _CurrentUpdateAdapter implements HttpClientAdapter {
  _CurrentUpdateAdapter({required this.nextWeek, this.isNutrition = false});

  final String nextWeek;
  final bool isNutrition;
  _UpdateMode updateMode = _UpdateMode.ok200;
  final List<Map<String, dynamic>> updateBodies = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    String rawBody = '';
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      rawBody = utf8.decode(bytes);
    }

    ResponseBody jsonResp(int status, Object data) => ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

    if (options.method == 'GET' && path.endsWith('/exercises')) {
      return jsonResp(200, {
        'data': [
          {'id': 'ex-1', 'name': 'Bench Press', 'status': 'ACTIVE'},
        ],
      });
    }
    if (options.method == 'GET' && path.endsWith('/nutrition-foods')) {
      return jsonResp(200, {
        'data': [
          {'id': 'food-1', 'name': 'Ức gà', 'kcalPer100g': 165},
        ],
      });
    }
    if (options.method == 'GET' && path.contains('/weekly-plans')) {
      return jsonResp(200, {
        'data': {
          'member': {
            'memberId': 'member-d4',
            'fullName': 'Học viên D4',
            'fitnessGoal': 'Tăng cơ',
          },
          'relationshipStatus': 'ACTIVE',
          'kind': isNutrition ? 'NUTRITION' : 'TRAINING',
          'weekStart': nextWeek,
          'weekEnd': WeeklyPlanDates.dateForWeekday(nextWeek, 7),
          'draft': null,
          'published': {
            'id': 'pub-cur-1',
            'title': 'Thực đơn V1',
            'notes': 'Gốc',
            'status': 'ACTIVE',
            'version': 1,
            'weekStart': nextWeek,
            'items': [
              {'day': 1, 'meal': 'LUNCH', 'foodId': 'food-1', 'foodName': 'Ức gà', 'grams': 150, 'kcalPer100g': 165},
            ],
          },
          'history': [],
          'canCopyPreviousWeek': false,
          'legacyUnmappedCount': 0,
          'healthWarnings': [],
          'hasBlockingDanger': false,
        },
      });
    }
    if (options.method == 'POST' && path.endsWith('/current/preview')) {
      return jsonResp(200, {
        'data': {
          'kind': isNutrition ? 'NUTRITION' : 'TRAINING',
          'weekStart': nextWeek,
          'weekEnd': WeeklyPlanDates.dateForWeekday(nextWeek, 7),
          'weekLabel': WeeklyPlanDates.formatRangeVi(nextWeek),
          'draft': {
            'id': 'preview-temp',
            'kind': isNutrition ? 'NUTRITION' : 'TRAINING',
            'weekStart': nextWeek,
            'status': 'OPEN',
            'source': 'MANUAL',
            'title': 'Preview',
            'payload': {},
            'revision': 1,
          },
          'healthWarnings': [],
          'hasBlockingDanger': false,
          'isEmpty': false,
          'canPublish': true,
        },
      });
    }
    if (options.method == 'POST' && path.endsWith('/current/update')) {
      final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
      updateBodies.add(decoded);
      if (updateMode == _UpdateMode.conflict409) {
        return jsonResp(409, {
          'error': {
            'code': 'STALE_WEEK_STATE',
            'message': 'Giáo án tuần này đã được cập nhật từ thiết bị khác.',
            'details': {},
          },
        });
      }
      if (updateMode == _UpdateMode.idempotencyConflict409) {
        return jsonResp(409, {
          'error': {
            'code': 'IDEMPOTENCY_KEY_CONFLICT',
            'message': 'Khóa yêu cầu đã được dùng cho một thao tác hoặc nội dung khác.',
            'details': {},
          },
        });
      }
      if (updateMode == _UpdateMode.transient503) {
        return jsonResp(503, {
          'error': {
            'code': 'SERVICE_UNAVAILABLE',
            'message': 'Mất phản hồi tạm thời khi cập nhật.',
            'details': {},
          },
        });
      }
      return jsonResp(200, {
        'data': {
          'draft': {
            'id': 'receipt-1',
            'kind': isNutrition ? 'NUTRITION' : 'TRAINING',
            'weekStart': nextWeek,
            'status': 'PUBLISHED',
            'source': 'MANUAL',
            'title': decoded['payload']?['title'] ?? 'Updated',
            'payload': {},
            'revision': 1,
          },
          'published': {'id': 'pub-cur-2', 'title': 'Updated'},
          'alreadyPublished': false,
        },
      });
    }
    return jsonResp(404, {
      'error': {'code': 'NOT_FOUND', 'message': 'Unexpected mock call: $path'},
    });
  }
}
