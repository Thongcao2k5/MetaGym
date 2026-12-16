import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';
import 'package:provider/provider.dart';

void main() {
  test('past days follow Vietnam dates and never include today', () {
    const start = '2026-12-14';
    expect(
      WeeklyPlanDates.pastDaysNotice(start, DateTime.utc(2026, 12, 14, 16)),
      isNull,
    );
    expect(
      WeeklyPlanDates.pastDaysNotice(start, DateTime.utc(2026, 12, 14, 17)),
      contains('Thứ Hai'),
    );
    expect(
      WeeklyPlanDates.pastDaysNotice(start, DateTime.utc(2026, 12, 21)),
      contains('kết thúc'),
    );
  });
  for (final replace in [true, false]) {
    testWidgets(
      'Coach saves proposal only after explicit consent replace=$replace',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final store = _UnifiedStore(
          weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
        )..existing = replace;
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: store,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: CoachAiPlanResultPage(client: client, resultId: 'proposal'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('coach-ai-edit-draft')), findsNothing);
        final save = find.byKey(const Key('coach-ai-save-proposal'));
        await tester.tap(save);
        await tester.pumpAndSettle();
        if (replace) {
          expect(find.text('Thay thế bản nháp?'), findsOneWidget);
          await tester.tap(find.text('Hủy'));
          await tester.pumpAndSettle();
          expect(store.saves, isEmpty);
          await tester.tap(save);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Thay thế'));
          await tester.pumpAndSettle();
        }
        expect(store.saves, [replace]);
        expect(find.byKey(const Key('coach-ai-edit-draft')), findsOneWidget);
        expect(save, findsNothing);
      },
    );
  }
  testWidgets(
    'D3: AI chat & Member profile open and edit the exact same unified TRAINING and NUTRITION drafts & revisions',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = _UnifiedStore(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: store,
      );

      // 1) Open TRAINING draft from AI chat & verify content + Rev 1
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: client,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: AiMessagesPage(
              service: _UnifiedChatService(store),
              coachMode: true,
              conversation: const AiConversation(
                id: 'conv-1',
                title: 'Giáo án Minh Anh',
                createdAt: '2026-12-14',
                updatedAt: '2026-12-14',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('coach-ai-result-draft-tr-1')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CoachAiPlanResultPage), findsOneWidget);
      expect(find.text('Giáo án AI Tuần Này'), findsOneWidget);
      expect(find.text('Rev 1'), findsOneWidget);

      // 2) Edit & save TRAINING draft from AI chat -> increments to Rev 2
      await tester.tap(find.byKey(const Key('coach-ai-edit-draft')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Giáo án AI Tuần Này'),
        'Giáo án Unified Rev2',
      );
      final saveDraftBtn = find.byKey(const Key('plan-form-save-draft-btn'));
      await tester.scrollUntilVisible(
        saveDraftBtn,
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('coach-plan-form-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(saveDraftBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveDraftBtn);
      await tester.pumpAndSettle();
      expect(find.text('Giáo án Unified Rev2'), findsOneWidget);
      expect(find.text('Rev 2'), findsOneWidget);

      // 3) Verify opening the SAME member week from CoachPlanDetailPage sees Rev 2 & edited title!
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('profile-check'),
          child: Provider<ApiClient>.value(
            value: client,
            child: MaterialApp(
              theme: MetaGymTheme.dark,
              home: CoachPlanDetailPage(
                memberId: 'member-1',
                memberName: 'Minh Anh',
                service: CoachTrainingApi(client),
                initialWeekStart: store.weekStart,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Giáo án Unified Rev2'), findsOneWidget);

      // 4) Open NUTRITION draft via AI chat, then open shared MealPlansPage for same week and verify identical title & items
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('nutrition-check'),
          child: Provider<ApiClient>.value(
            value: client,
            child: MaterialApp(
              theme: MetaGymTheme.dark,
              home: CoachAiPlanResultPage(
                client: client,
                resultId: 'draft-nu-1',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thực đơn AI Tuần Này'), findsOneWidget);
      expect(find.text('Rev 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('coach-ai-edit-draft')));
      await tester.pumpAndSettle();
      expect(find.byType(MealPlansPage), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Yến mạch'),
        240,
        scrollable: find
            .descendant(
              of: find.byType(MealPlansPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Yến mạch'), findsOneWidget);
    },
  );
}

class _UnifiedChatService implements AiService {
  _UnifiedChatService(this.store);
  final _UnifiedStore store;

  @override
  Future<AiConversation> create() => throw UnimplementedError();
  @override
  Future<List<AiConversation>> getConversations(int page) async => const [];
  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async =>
      [
        AiMessage(
          id: 'm-1',
          role: 'ASSISTANT',
          content: 'Đã lưu bản nháp tuần.',
          status: 'COMPLETED',
          createdAt: '2026-12-14T00:00:00Z',
          coachAction: {
            'type': 'PLAN_RESULTS',
            'memberName': 'Minh Anh',
            'weekStart': store.weekStart,
            'results': [
              {
                'id': 'draft-tr-1',
                'kind': 'TRAINING',
                'title': store.training['payload']['title'],
                'weekStart': store.weekStart,
                'status': store.training['status'],
              },
              {
                'id': 'draft-nu-1',
                'kind': 'NUTRITION',
                'title': store.nutrition['payload']['title'],
                'weekStart': store.weekStart,
                'status': store.nutrition['status'],
              },
            ],
          },
        ),
      ];
  @override
  Future<AiConversation> rename(String conversationId, String title) =>
      throw UnimplementedError();
  @override
  Future<void> delete(String conversationId) async {}
  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientMessageId,
  ) => throw UnimplementedError();
}

class _UnifiedStore implements HttpClientAdapter {
  bool existing = false;
  final saves = <bool>[];
  _UnifiedStore({required this.weekStart});
  final String weekStart;

  late Map<String, dynamic> training = {
    'id': 'draft-tr-1',
    'draftId': 'draft-tr-1',
    'memberId': 'member-1',
    'memberName': 'Minh Anh',
    'kind': 'TRAINING',
    'weekStart': weekStart,
    'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
    'source': 'AI',
    'status': 'OPEN',
    'revision': 1,
    'summary': 'Tối ưu phục hồi khớp gối.',
    'sources': [
      {'title': 'ACSM', 'url': 'https://example.org/acsm'},
    ],
    'payload': {
      'title': 'Giáo án AI Tuần Này',
      'goal': 'Tăng sức mạnh',
      'days': [
        {
          'dayNumber': 1,
          'scheduledDate': weekStart,
          'title': 'Buổi 1',
          'notes': '',
          'exercises': [
            {
              'exerciseId': 'ex-1',
              'exerciseName': 'Leg Press',
              'displayOrder': 1,
              'sets': 3,
              'reps': '10',
              'restSeconds': 60,
              'notes': '',
            },
          ],
        },
      ],
    },
  };

  late Map<String, dynamic> nutrition = {
    'id': 'draft-nu-1',
    'draftId': 'draft-nu-1',
    'memberId': 'member-1',
    'memberName': 'Minh Anh',
    'kind': 'NUTRITION',
    'weekStart': weekStart,
    'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
    'source': 'AI',
    'status': 'OPEN',
    'revision': 1,
    'summary': 'Đủ đạm.',
    'sources': [],
    'payload': {
      'title': 'Thực đơn AI Tuần Này',
      'notes': 'Uống 2L nước',
      'items': [
        {
          'day': 1,
          'meal': 'BREAKFAST',
          'foodId': 'food-1',
          'foodName': 'Yến mạch',
          'grams': 100,
          'kcalPer100g': 200,
        },
      ],
    },
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = requestStream == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(
            jsonDecode(
              utf8.decode(
                (await requestStream.toList()).expand((e) => e).toList(),
              ),
            ) as Map,
          );
    Object data;
    if (options.path == '/coach/ai-plans/proposal') {
      data = {
        ...(existing ? training : nutrition),
        'id': 'proposal',
        'draftId': null,
        'status': 'PROPOSED',
        'hasExistingDraft': existing,
      };
    } else if (options.path == '/coach/ai-plans/proposal/save-draft') {
      saves.add(options.data['replaceExisting'] as bool);
      data = existing ? training : nutrition;
    } else if (options.path == '/exercises') {
      data = [
        {'id': 'ex-1', 'name': 'Leg Press', 'status': 'ACTIVE'},
      ];
    } else if (options.path == '/nutrition-foods') {
      data = [
        {
          'id': 'food-1',
          'name': 'Yến mạch',
          'kcalPer100g': 200,
          'active': true,
        },
      ];
    } else if (options.path == '/coach/ai-plans/draft-tr-1') {
      data = training;
    } else if (options.path == '/coach/ai-plans/draft-nu-1') {
      data = nutrition;
    } else if (options.path == '/coach/members/member-1/weekly-plans') {
      final kind = options.queryParameters['kind']?.toString() ?? 'TRAINING';
      data = {
        'member': {
          'memberId': 'member-1',
          'memberName': 'Minh Anh',
          'relationshipStatus': 'ACTIVE',
        },
        'kind': kind,
        'weekStart': weekStart,
        'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
        'isCurrentWeek': true,
        'isFutureWeek': false,
        'isEditable': true,
        'canCopyPreviousWeek': false,
        'published': null,
        'draft': kind == 'TRAINING' ? training : nutrition,
      };
    } else if (options.path == '/coach/members/member-1/weekly-plans/draft' &&
        options.method == 'PUT') {
      final kind = body['kind'] as String? ?? 'TRAINING';
      final target = kind == 'TRAINING' ? training : nutrition;
      target['payload'] = Map<String, dynamic>.from(body['payload'] as Map);
      target['revision'] = (target['revision'] as int) + 1;
      data = {'draft': target, 'supersededPreviousDraft': false};
    } else {
      throw StateError('Unexpected ${options.method} ${options.path}');
    }
    return ResponseBody.fromString(
      jsonEncode({'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
