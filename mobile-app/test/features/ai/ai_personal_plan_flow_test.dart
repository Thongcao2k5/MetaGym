import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';
import 'package:meta_gym_app/features/ai/presentation/member_ai_suggestion_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_self_training_page.dart';
import 'package:meta_gym_app/features/training/presentation/nutrition_tracking_page.dart';
import 'package:provider/provider.dart';

const _conversation = AiConversation(
  id: 'ai-personal',
  title: 'AI',
  createdAt: '2026-12-11T00:00:00Z',
  updatedAt: '2026-12-11T00:00:00Z',
);
const _workout = AiWorkoutSuggestion(
  title: 'Buổi cá nhân từ AI',
  exercises: [AiWorkoutExercise(name: 'Leg Press', sets: 3, reps: '10')],
);
const _meal = AiMealSuggestion(
  title: 'Thực đơn cá nhân từ AI',
  totalCalories: 600,
  meals: [
    AiMealItem(
      mealType: 'BREAKFAST',
      mealName: 'Yến mạch từ AI',
      estimatedCalories: 250,
    ),
    AiMealItem(
      mealType: 'LUNCH',
      mealName: 'Cơm đậu hũ từ AI',
      estimatedCalories: 350,
    ),
  ],
);

void main() {
  testWidgets(
    'reopened AI meal card sends stable source identity for each saved item',
    (tester) async {
      final adapter = await _mount(tester);
      await _ask(tester, 'Thực đơn mẫu');
      await _tap(tester, const Key('ai-open-meal-detail'));
      await _tap(tester, const Key('ai-add-meal-to-nutrition-btn'));
      expect(adapter.meals, hasLength(2));
      expect(adapter.meals[0]['aiImport'], {
        'messageId': 'ai-reply',
        'mealIndex': 0,
      });
      expect(adapter.meals[1]['aiImport'], {
        'messageId': 'ai-reply',
        'mealIndex': 1,
      });
      // Recreate the page, as after leaving/reopening a conversation; backend remembers imports.
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: client,
          child: MaterialApp(
            home: AiMessagesPage(
              service: _AiFixture(),
              conversation: _conversation,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _ask(tester, 'Thực đơn mẫu');
      await _tap(tester, const Key('ai-open-meal-detail'));
      await _tap(tester, const Key('ai-add-meal-to-nutrition-btn'));
      expect(adapter.meals, hasLength(2));
      expect(find.textContaining('Không thêm bản trùng'), findsOneWidget);
    },
  );
  testWidgets(
    'AI import reuses existing session and still opens the personal calendar',
    (tester) async {
      final adapter = await _mount(tester);
      final today = _iso(DateTime.now().toUtc().add(const Duration(hours: 7)));
      adapter.reuseExisting = true;
      adapter.workouts.add({
        'id': 'existing-session',
        'planDate': today,
        'title': _workout.title,
        'startTime': '17:30',
        'notes': 'Original notes',
        'exercises': [
          {
            'id': 'original-exercise',
            'name': 'Leg Press',
            'sets': 3,
            'reps': '10',
          },
        ],
      });
      await _ask(tester, 'Bài tập hôm nay');
      await _tap(tester, const Key('ai-open-workout-detail'));
      await _tap(tester, const Key('ai-add-workout-to-training-btn'));
      await tester.tap(find.byKey(const Key('ai-workout-pick-today')));
      await tester.pumpAndSettle();
      expect(adapter.lastWorkoutBody?['deduplicate'], true);
      expect(adapter.workouts, hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('ai-suggestion-saved-banner')), findsOneWidget);
      expect(find.textContaining('Không thêm bản trùng'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-view-workout-schedule-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(MemberSelfTrainingPage), findsOneWidget);
      expect(find.textContaining('17:30'), findsWidgets);
    },
  );
  for (final tomorrow in [false, true]) {
    testWidgets(
      'workout save opens the personal calendar on ${tomorrow ? 'tomorrow' : 'today'}',
      (tester) async {
        final adapter = await _mount(tester);
        await _ask(tester, 'Bài tập hôm nay');
        await _tap(tester, const Key('ai-open-workout-detail'));
        await _tap(tester, const Key('ai-add-workout-to-training-btn'));
        await tester.tap(
          find.byKey(
            Key(
              tomorrow ? 'ai-workout-pick-tomorrow' : 'ai-workout-pick-today',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(adapter.workouts, hasLength(1));
        final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
        final day = DateTime(
          vnNow.year,
          vnNow.month,
          vnNow.day + (tomorrow ? 1 : 0),
        );
        expect(adapter.workouts.single['planDate'], _iso(day));
        expect(find.byType(SnackBar), findsNothing);
        expect(
          find.byKey(const Key('ai-suggestion-saved-banner')),
          findsOneWidget,
        );
        // A second tap after success cannot create a duplicate session.
        await _tap(tester, const Key('ai-add-workout-to-training-btn'));
        expect(adapter.workouts, hasLength(1));
        await tester.tap(find.byKey(const Key('ai-view-workout-schedule-btn')));
        await tester.pumpAndSettle();
        expect(find.byType(MemberSelfTrainingPage), findsOneWidget);
        expect(find.text('COACH_WORKOUT_DESTINATION'), findsNothing);
        expect(find.text('Buổi cá nhân từ AI'), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(AiMessagesPage), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byKey(const Key('ai-card-view-workout-btn')), findsOneWidget);
      },
    );
  }

  testWidgets(
    'meal save opens the personal nutrition journal and prevents duplicate taps',
    (tester) async {
      final adapter = await _mount(tester);
      await _ask(tester, 'Thực đơn mẫu');
      await _tap(tester, const Key('ai-open-meal-detail'));
      await _tap(tester, const Key('ai-add-meal-to-nutrition-btn'));
      expect(adapter.meals, hasLength(2));
      expect(adapter.meals.map((e) => e['mealName']), [
        'Yến mạch từ AI',
        'Cơm đậu hũ từ AI',
      ]);
      expect(
        adapter.meals.every((e) => (e['eatenAt'] as String).endsWith('+07:00')),
        isTrue,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('ai-suggestion-saved-banner')), findsOneWidget);
      await _tap(tester, const Key('ai-add-meal-to-nutrition-btn'));
      expect(adapter.meals, hasLength(2));
      await tester.tap(find.byKey(const Key('ai-view-nutrition-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(NutritionTrackingPage), findsOneWidget);
      expect(find.text('COACH_MEAL_DESTINATION'), findsNothing);
      expect(find.textContaining('Yến mạch từ AI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'requesting AI edit from suggestion detail returns to chat and prefills composer without writing',
    (tester) async {
      final adapter = await _mount(tester);
      await _ask(tester, 'Bài tập hôm nay');
      await _tap(tester, const Key('ai-open-workout-detail'));
      expect(find.byType(MemberAiSuggestionDetailPage), findsOneWidget);
      await _tap(tester, const Key('ai-request-edit-btn'));
      expect(find.byType(AiMessagesPage), findsOneWidget);
      expect(adapter.workouts, isEmpty);
      expect(adapter.meals, isEmpty);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, contains(_workout.title));
    },
  );

  testWidgets(
    'canceling the date sheet or date picker does not save a workout',
    (tester) async {
      final adapter = await _mount(tester);
      await _ask(tester, 'Bài tập hôm nay');
      await _tap(tester, const Key('ai-open-workout-detail'));
      await _tap(tester, const Key('ai-add-workout-to-training-btn'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(adapter.workouts, isEmpty);
      await _tap(tester, const Key('ai-add-workout-to-training-btn'));
      await tester.tap(find.text('Chọn ngày khác…'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(adapter.workouts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final meal in [false, true]) {
    testWidgets(
      '${meal ? 'meal' : 'workout'} save failure stays on detail page and can retry',
      (tester) async {
        final adapter = await _mount(tester);
        adapter.failNextWrite = true;
        await _ask(tester, meal ? 'Thực đơn mẫu' : 'Bài tập hôm nay');
        await _tap(
          tester,
          Key(meal ? 'ai-open-meal-detail' : 'ai-open-workout-detail'),
        );
        final key = Key(
          meal
              ? 'ai-add-meal-to-nutrition-btn'
              : 'ai-add-workout-to-training-btn',
        );
        await _tap(tester, key);
        if (!meal) {
          await tester.tap(find.byKey(const Key('ai-workout-pick-today')));
          await tester.pumpAndSettle();
        }
        expect(find.byType(MemberAiSuggestionDetailPage), findsOneWidget);
        expect(
          find.text(meal ? 'Xem dinh dưỡng' : 'Xem lịch tập'),
          findsNothing,
        );
        expect(adapter.workouts, isEmpty);
        expect(adapter.meals, isEmpty);
        await _tap(tester, key);
        if (!meal) {
          await tester.tap(find.byKey(const Key('ai-workout-pick-today')));
          await tester.pumpAndSettle();
        }
        expect(
          meal ? adapter.meals.length : adapter.workouts.length,
          meal ? 2 : 1,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'retry after a partial meal save does not duplicate saved entries',
    (tester) async {
      final adapter = await _mount(tester);
      adapter.failAtWrite = 2;
      await _ask(tester, 'Thực đơn mẫu');
      await _tap(tester, const Key('ai-open-meal-detail'));
      await _tap(tester, const Key('ai-add-meal-to-nutrition-btn'));
      expect(adapter.meals, hasLength(1));
      expect(find.text('Xem dinh dưỡng'), findsNothing);
      await _tap(tester, const Key('ai-add-meal-to-nutrition-btn'));
      expect(adapter.meals, hasLength(2));
      expect(adapter.meals.map((e) => e['mealName']).toSet(), hasLength(2));
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('ai-view-nutrition-btn')), findsOneWidget);
      expect(find.text('Xem dinh dưỡng'), findsOneWidget);
    },
  );

  testWidgets(
    'popping back to chat immediately after saving workout leaves no SnackBar covering composer',
    (tester) async {
      final adapter = await _mount(tester);
      await _ask(tester, 'Bài tập hôm nay');
      await _tap(tester, const Key('ai-open-workout-detail'));
      await _tap(tester, const Key('ai-add-workout-to-training-btn'));
      await tester.tap(find.byKey(const Key('ai-workout-pick-today')));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(AiMessagesPage), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('ai-card-view-workout-btn')), findsOneWidget);
      expect(adapter.workouts, hasLength(1));
      await tester.tap(find.byTooltip('Hỏi AI'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'coach AI never offers writes to the coach personal member plans',
    (tester) async {
      final adapter = await _mount(tester, coach: true);
      await tester.enterText(
        find.byType(TextField),
        'Gợi ý tập luyện và dinh dưỡng',
      );
      await tester.tap(find.byTooltip('Hỏi AI'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-open-workout-detail')), findsNothing);
      expect(find.byKey(const Key('ai-open-meal-detail')), findsNothing);
      expect(
        find.byKey(const Key('ai-add-workout-to-training-btn')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('ai-add-meal-to-nutrition-btn')),
        findsNothing,
      );
      expect(adapter.workouts, isEmpty);
      expect(adapter.meals, isEmpty);
    },
  );
}

String _iso(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

Future<_PlanAdapter> _mount(WidgetTester tester, {bool coach = false}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final adapter = _PlanAdapter();
  final client = ApiClient.withAdapter(
    config: ApiConfig.fromValues(environment: 'local'),
    adapter: adapter,
  );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => AiMessagesPage(
          service: _AiFixture(),
          conversation: _conversation,
          coachMode: coach,
        ),
      ),
      GoRoute(
        path: '/member/features/training',
        builder: (_, _) =>
            const Scaffold(body: Text('COACH_WORKOUT_DESTINATION')),
      ),
      GoRoute(
        path: '/member/features/nutrition',
        builder: (_, _) => const Scaffold(body: Text('COACH_MEAL_DESTINATION')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    Provider<ApiClient>.value(
      value: client,
      child: MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return adapter;
}

Future<void> _ask(WidgetTester tester, String prompt) async {
  final text = prompt == 'Thực đơn mẫu' ? 'Gợi ý thực đơn mẫu' : prompt;
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  await tester.tap(find.text('Hỏi AI'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

class _AiFixture implements AiService {
  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async =>
      [];
  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientRequestId,
  ) async => AiAnswerResult(
    requestId: clientRequestId,
    status: 'COMPLETED',
    reply: AiReply(
      id: 'ai-reply',
      content: 'Gợi ý cá nhân.',
      createdAt: '2026-12-11T00:00:00Z',
      workoutSuggestion: content.contains('thực đơn') ? null : _workout,
      mealSuggestion: content.contains('thực đơn') ? _meal : null,
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PlanAdapter implements HttpClientAdapter {
  bool reuseExisting = false;
  Map<String, dynamic>? lastWorkoutBody;
  final workouts = <Map<String, dynamic>>[];
  final meals = <Map<String, dynamic>>[];
  bool failNextWrite = false;
  int? failAtWrite;
  int writeAttempts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object data;
    var status = 200;
    if (options.method == 'POST') {
      writeAttempts++;
      if (failNextWrite || writeAttempts == failAtWrite) {
        failNextWrite = false;
        return _response({
          'error': {
            'code': 'FORBIDDEN',
            'message': 'Không thể lưu lúc này.',
            'details': {},
          },
        }, 403);
      }
      final body = Map<String, dynamic>.from(
        jsonDecode(
          utf8.decode(
            (await requestStream!.toList()).expand((e) => e).toList(),
          ),
        ) as Map,
      );
      if (options.path == '/member/self-training-days') {
        lastWorkoutBody = body;
        if (reuseExisting && body['deduplicate'] == true) {
          return _response({
            'data': {...workouts.first, 'alreadyExists': true},
          }, 200);
        }
        final saved = {...body, 'id': 'session-${workouts.length}'};
        workouts.add(saved);
        data = saved;
      } else if (options.path == '/member/nutrition/entries') {
        if (body['aiImport'] != null &&
            meals.any(
              (entry) =>
                  jsonEncode(entry['aiImport']) == jsonEncode(body['aiImport']),
            )) {
          return _response({
            'data': {'id': 'existing', 'alreadyExists': true},
          }, 200);
        }
        final saved = {...body, 'id': 'entry-${meals.length}'};
        meals.add(saved);
        data = saved;
      } else {
        throw StateError('Unexpected write: ${options.path}');
      }
      status = 201;
    } else if (options.path == '/member/self-training-days') {
      data = workouts;
    } else if (options.path == '/member/nutrition/day') {
      data = {
        'entries': meals,
        'totals': {'calories': 600},
        'coachPlan': null,
        'canWrite': true,
      };
    } else {
      throw StateError('Unexpected read: ${options.path}');
    }
    return _response({'data': data}, status);
  }

  ResponseBody _response(Object value, int status) => ResponseBody.fromString(
    jsonEncode(value),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
  @override
  void close({bool force = false}) {}
}
