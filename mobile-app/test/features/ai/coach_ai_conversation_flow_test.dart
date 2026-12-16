import 'package:meta_gym_app/features/ai/presentation/coach_ai_nutrition_edit_page.dart';

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_conversations_page.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';

void main() {
  testWidgets(
    'nutrition save stays above keyboard and saves without publishing',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = _WorkflowAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      var saved = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(viewInsets: const EdgeInsets.only(bottom: 300)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CoachAiNutritionEditPage(
                      client: client,
                      payload: Map<String, dynamic>.from(
                        adapter.results['nutrition-1']!['payload'] as Map,
                      ),
                      onSave: (_) async {
                        saved = true;
                      },
                    ),
                  ),
                ),
                child: const Text('Mở editor'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Mở editor'));
      final save = find.byKey(const Key('coach-ai-nutrition-save'));
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(600));
      await _tap(tester, save);
      expect(saved, isTrue);
      expect(adapter.publishes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Coach chooses student & week in chat; edits unified drafts directly and confirms via shared preview sheet',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = _WorkflowAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: AiConversationsPage(service: AiApi(client), coachMode: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.creates, 0);
      expect(find.byKey(const Key('coach-ai-plan-entry')), findsNothing);
      expect(find.text('Chưa có câu hỏi nào.'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'Tạo giáo án cho học viên',
      );
      await _tap(tester, find.byTooltip('Hỏi AI'));
      expect(adapter.stage, 1);
      await _tap(tester, find.text('Cả hai'));
      await _tap(tester, find.text('Test Member'));
      expect(find.byKey(const Key('coach-ai-select-week-card')), findsOneWidget);
      await _tap(
        tester,
        find.byKey(Key('coach-ai-week-option-${adapter.weekStart}')),
      );
      expect(
        find.text('Bạn muốn tập bao nhiêu phút mỗi buổi?'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), '45 phút mỗi buổi');
      await _tap(tester, find.byTooltip('Hỏi AI'));
      expect(adapter.creates, 1);
      expect(adapter.selections.any((s) => s['type'] == 'SELECT_WEEK'), isTrue);
      expect(
        find.byKey(const ValueKey('coach-ai-result-training-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('coach-ai-result-nutrition-1')),
        findsOneWidget,
      );

      // Open TRAINING result directly (no intermediate apply button)
      await _tap(
        tester,
        find.byKey(const ValueKey('coach-ai-result-training-1')),
      );
      expect(find.byType(CoachAiPlanResultPage), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-apply-workspace')), findsNothing);
      expect(find.text('Áp dụng vào giáo án'), findsNothing);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-review-send')), findsOneWidget);

      await _tap(tester, find.byKey(const Key('coach-ai-edit-draft')));
      expect(find.byType(CoachPlanFormPage), findsOneWidget);
      expect(adapter.publishes, 0);
      await tester.enterText(
        find.widgetWithText(TextField, 'Lịch tăng cơ'),
        'Lịch Coach đã sửa',
      );
      final reps = find.byKey(const Key('exercise-reps-0-0'));
      await tester.ensureVisible(reps);
      await tester.enterText(reps, '12');
      await _tap(tester, find.byKey(const Key('plan-form-save-draft-btn')));
      expect(
        adapter.results['training-1']!['payload']['days'][0]['exercises'][0]['reps'],
        '12',
      );
      expect(adapter.publishes, 0);

      // Preview & cancel keeps draft unpublished; preview & confirm publishes
      await _tap(tester, find.byKey(const Key('coach-ai-review-send')));
      await _tap(tester, find.byKey(const Key('weekly-preview-cancel-btn')));
      expect(adapter.publishes, 0);
      await _tap(tester, find.byKey(const Key('coach-ai-review-send')));
      await _tap(tester, find.byKey(const Key('weekly-preview-confirm-btn')));
      expect(adapter.publishes, 1);
      expect(find.text('Đã gửi cho học viên'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Lịch Coach đã sửa'), findsOneWidget);
      expect(find.text('Lịch tăng cơ'), findsNothing);
      expect(find.text('Đã gửi'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isFalse,
      );

      // Open NUTRITION result -> edit via shared MealPlansPage -> retry idempotent publish
      await _tap(
        tester,
        find.byKey(const ValueKey('coach-ai-result-nutrition-1')),
      );
      expect(find.text('Giáo án dinh dưỡng AI'), findsOneWidget);
      expect(find.text('200 kcal/ngày'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('coach-ai-edit-draft')));
      expect(find.byType(MealPlansPage), findsOneWidget);

      final editGrams = find.byKey(const Key('meal-edit-grams-0'));
      final mealScrollable = find
          .descendant(
            of: find.byType(MealPlansPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        editGrams,
        240,
        scrollable: mealScrollable,
      );
      await Scrollable.ensureVisible(tester.element(editGrams), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(editGrams);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('meal-inline-grams-input')),
        '150',
      );
      await tester.tap(find.byKey(const Key('meal-inline-grams-confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('meal-save-draft-btn')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('300 kcal/ngày'), findsOneWidget);
      expect(adapter.publishes, 1);

      adapter.failPublish = true;
      await _tap(tester, find.byKey(const Key('coach-ai-review-send')));
      await _tap(tester, find.byKey(const Key('weekly-preview-confirm-btn')));
      expect(adapter.publishes, 1);
      expect(find.text('Chưa gửi • Chỉ Coach xem được'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('coach-ai-review-send')));
      await _tap(tester, find.byKey(const Key('weekly-preview-confirm-btn')));
      expect(adapter.publishes, 2);
      expect(adapter.publishKeys['nutrition-1']!.length, 2);
      expect(
        adapter.publishKeys['nutrition-1']![0],
        adapter.publishKeys['nutrition-1']![1],
      );
      expect(adapter.results['nutrition-1']!['status'], 'PUBLISHED');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const Key('ai-open-history')));
      await _tap(tester, find.text('Giáo án Test Member').last);
      expect(
        find.byKey(const ValueKey('coach-ai-result-training-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('coach-ai-result-nutrition-1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty &&
      find.byKey(const Key('coach-plan-form-list')).evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(
      finder,
      400,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('coach-plan-form-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

class _WorkflowAdapter implements HttpClientAdapter {
  final String weekStart = WeeklyPlanDates.resolveCurrentWeekStart();
  late final String nextWeek = WeeklyPlanDates.adjacentWeekStart(weekStart, 1);
  int creates = 0, publishes = 0, stage = 0;
  bool failPublish = false;
  final selections = <Map<String, dynamic>>[];
  final messages = <Map<String, dynamic>>[];
  final Map<String, List<String>> publishKeys = {};
  late final results = <String, Map<String, dynamic>>{
    'training-1': {
      'id': 'training-1',
      'draftId': 'training-1',
      'memberId': 'member-1',
      'memberName': 'Test Member',
      'kind': 'TRAINING',
      'weekStart': weekStart,
      'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
      'source': 'AI',
      'status': 'OPEN',
      'revision': 1,
      'summary': 'Ưu tiên hồ sơ app.',
      'sources': [
        {'title': 'ACSM Guidelines', 'url': 'https://example.org/acsm'},
      ],
      'payload': {
        'title': 'Lịch tăng cơ',
        'goal': 'Tăng cơ',
        'days': [
          {
            'dayNumber': 1,
            'scheduledDate': weekStart,
            'title': 'Toàn thân',
            'notes': '',
            'exercises': [
              {
                'exerciseId': 'exercise-1',
                'exerciseName': 'Leg Press',
                'displayOrder': 1,
                'sets': 2,
                'reps': '10',
                'restSeconds': 60,
                'notes': '',
              },
            ],
          },
        ],
      },
    },
    'nutrition-1': {
      'id': 'nutrition-1',
      'draftId': 'nutrition-1',
      'memberId': 'member-1',
      'memberName': 'Test Member',
      'kind': 'NUTRITION',
      'weekStart': weekStart,
      'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
      'source': 'AI',
      'status': 'OPEN',
      'revision': 1,
      'summary': 'Nguồn thực phẩm trong app.',
      'sources': [],
      'payload': {
        'title': 'Thực đơn riêng',
        'notes': 'Lưu ý dị ứng',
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
    },
  };
  Map<String, dynamic> get conversation => {
    'id': 'conv-1',
    'title': 'Giáo án Test Member',
    'createdAt': '2026-12-12',
    'updatedAt': '2026-12-12',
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
    final path = options.path;
    Object? data;
    if (path == '/ai-conversations' && options.method == 'POST') {
      creates++;
      data = conversation;
    } else if (path == '/ai-conversations') {
      data = creates == 0 ? [] : [conversation];
    } else if (path.endsWith('/messages') && options.method == 'GET') {
      data = messages;
    } else if (path.endsWith('/messages')) {
      stage++;
      Map<String, dynamic> action;
      String content;
      if (stage == 1) {
        action = {'type': 'SELECT_KIND'};
        content = 'Bạn muốn giáo án nào?';
      } else if (stage == 2) {
        action = {
          'type': 'SELECT_STUDENT',
          'members': [
            {'memberId': 'member-1', 'memberName': 'Test Member'},
          ],
        };
        content = 'Chọn học viên';
      } else if (stage == 3) {
        selections.add(Map<String, dynamic>.from(body['coachAction'] as Map));
        action = {
          'type': 'SELECT_WEEK',
          'memberId': 'member-1',
          'memberName': 'Test Member',
          'weekOptions': [
            {
              'weekStart': weekStart,
              'label': 'Tuần này (${WeeklyPlanDates.formatRangeVi(weekStart)})',
            },
            {
              'weekStart': nextWeek,
              'label': 'Tuần sau (${WeeklyPlanDates.formatRangeVi(nextWeek)})',
            },
          ],
        };
        content = 'Chọn tuần áp dụng cho Test Member:';
      } else if (stage == 4) {
        selections.add(Map<String, dynamic>.from(body['coachAction'] as Map));
        action = {'type': 'AWAIT_INFORMATION', 'memberName': 'Test Member'};
        content = 'Bạn muốn tập bao nhiêu phút mỗi buổi?';
      } else {
        action = {
          'type': 'PLAN_RESULTS',
          'memberName': 'Test Member',
          'weekStart': weekStart,
          'results': results.entries
              .map(
                (e) => {
                  'id': e.key,
                  'kind': e.value['kind'],
                  'title': e.value['payload']['title'],
                  'weekStart': weekStart,
                  'status': e.value['status'],
                  'sources': e.value['sources'],
                },
              )
              .toList(),
        };
        content = 'Đã tạo hai bản nháp tuần.';
      }
      final user = {
        'id': 'user-$stage',
        'role': 'USER',
        'content': body['content'],
        'status': 'COMPLETED',
        'createdAt': '2026-12-12',
      };
      final reply = {
        'id': 'reply-$stage',
        'content': content,
        'createdAt': '2026-12-12',
        'coachAction': action,
      };
      messages.add(user);
      messages.add({...reply, 'role': 'ASSISTANT', 'status': 'COMPLETED'});
      data = {'requestId': user['id'], 'status': 'COMPLETED', 'reply': reply};
    } else if (path == '/exercises') {
      data = [
        {'id': 'exercise-1', 'name': 'Leg Press', 'status': 'ACTIVE'},
      ];
    } else if (path == '/nutrition-foods') {
      data = [
        {
          'id': 'food-1',
          'name': 'Yến mạch',
          'kcalPer100g': 200,
          'active': true,
        },
      ];
    } else if (path == '/coach/members/member-1/weekly-plans' &&
        options.method == 'GET') {
      final kind =
          options.queryParameters['kind']?.toString() ?? 'NUTRITION';
      final draft =
          kind == 'TRAINING' ? results['training-1']! : results['nutrition-1']!;
      data = {
        'member': {
          'memberId': 'member-1',
          'memberName': 'Test Member',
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
        'draft': draft['status'] == 'OPEN' ? draft : null,
      };
    } else if (path == '/coach/members/member-1/weekly-plans/draft' &&
        options.method == 'PUT') {
      final kind = body['kind'] as String? ?? 'TRAINING';
      final key = kind == 'TRAINING' ? 'training-1' : 'nutrition-1';
      final current = results[key]!;
      final payload = Map<String, dynamic>.from(body['payload'] as Map);
      if (kind == 'NUTRITION') {
        for (final item in (payload['items'] as List)) {
          item['foodName'] = 'Yến mạch';
          item['kcalPer100g'] = 200;
        }
      }
      current['payload'] = payload;
      current['revision'] = (current['revision'] as int) + 1;
      data = {'draft': current, 'supersededPreviousDraft': false};
    } else if (path.startsWith('/coach/weekly-plan-drafts/')) {
      final parts = path.split('/');
      final id = parts[3];
      final result = results[id]!;
      if (parts.length > 4 && parts[4] == 'preview') {
        final payload = Map<String, dynamic>.from(result['payload'] as Map);
        final items = payload['items'] as List? ?? const [];
        final totalKcal = items.fold<double>(
          0,
          (sum, i) =>
              sum +
              ((i['grams'] as num? ?? 0).toDouble() *
                  (i['kcalPer100g'] as num? ?? 0).toDouble() /
                  100.0),
        );
        data = {
          'draft': result,
          'publishedPlan': null,
          'hasPublishedPlan': false,
          'summary': {
            'title': payload['title'],
            'itemCount': result['kind'] == 'TRAINING'
                ? (payload['days'] as List? ?? const []).length
                : items.length,
            'estimatedTotalKcal': result['kind'] == 'NUTRITION' ? totalKcal : 0,
            'sessionCount': result['kind'] == 'TRAINING'
                ? (payload['days'] as List? ?? const []).length
                : 0,
          },
          'warnings': [],
          'hasBlockingDanger': false,
          'canPublish': true,
        };
      } else if (parts.length > 4 && parts[4] == 'publish') {
        final key = (body['idempotencyKey'] ?? '').toString();
        publishKeys.putIfAbsent(id, () => []).add(key);
        if (failPublish) {
          failPublish = false;
          return ResponseBody.fromString(
            jsonEncode({
              'error': {
                'code': 'TEMPORARY_FAILURE',
                'message': 'Chưa gửi được, thử lại.',
                'details': {},
              },
            }),
            503,
            headers: {
              'content-type': ['application/json'],
            },
          );
        }
        publishes++;
        result['status'] = 'PUBLISHED';
        result['revision'] = (result['revision'] as int) + 1;
        data = {'published': result, 'draft': result, 'idempotent': false};
      } else {
        data = result;
      }
    } else if (path.startsWith('/coach/ai-plans/')) {
      final parts = path.split('/');
      final result = results[parts[3]]!;
      data = result;
    } else {
      throw StateError('Unexpected ${options.method} $path');
    }
    return ResponseBody.fromString(
      jsonEncode({'data': data}),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
