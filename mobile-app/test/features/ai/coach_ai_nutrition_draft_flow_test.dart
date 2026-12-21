import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';

void main() {
  Future<void> setPhoneViewport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Finder mealScrollable() => find
      .descendant(
        of: find.byType(MealPlansPage),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> editFirstMealGrams(WidgetTester tester, String grams) async {
    final editBtn = find.byKey(const Key('meal-edit-grams-0'));
    await tester.scrollUntilVisible(editBtn, 240, scrollable: mealScrollable());
    await Scrollable.ensureVisible(tester.element(editBtn), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(editBtn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('meal-inline-grams-input')),
      grams,
    );
    await tester.tap(find.byKey(const Key('meal-inline-grams-confirm')));
    await tester.pumpAndSettle();
  }

  Future<void> selectCalendarDay(WidgetTester tester, String weekdayLabel) async {
    final calendar = find.byKey(const Key('meal-plan-calendar'));
    await tester.scrollUntilVisible(
      calendar,
      -240,
      scrollable: mealScrollable(),
    );
    await Scrollable.ensureVisible(tester.element(calendar), alignment: 0.3);
    await tester.pumpAndSettle();
    final dayFinder = find.descendant(
      of: calendar,
      matching: find.text(weekdayLabel),
    );
    await tester.tap(dayFinder.first);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'multi-day portion edit (Day 1 & Day 2) saves private draft without publishing and refreshes daily kcal',
    (tester) async {
      await setPhoneViewport(tester);
      final weekStart = WeeklyPlanDates.resolveCurrentWeekStart();
      final adapter = _NutritionAiDraftAdapter(weekStart: weekStart);
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(client: client, resultId: 'draft-nu-1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thực đơn AI Tuần Này'), findsOneWidget);
      expect(find.text('Rev 1'), findsOneWidget);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);

      await tester.tap(find.byKey(const Key('coach-ai-edit-draft')));
      await tester.pumpAndSettle();
      expect(find.byType(MealPlansPage), findsOneWidget);

      // Edit Day 1 Yến mạch: 100g -> 150g (200 -> 300 kcal)
      await editFirstMealGrams(tester, '150');
      expect(find.text('300 kcal'), findsWidgets);

      // Switch to Day 2 (Tuesday = T3) on week calendar and edit Ức gà: 150g -> 200g (240 -> 320 kcal)
      await selectCalendarDay(tester, 'T3');
      expect(find.text('Ức gà'), findsWidgets);
      await editFirstMealGrams(tester, '200');
      expect(find.text('320 kcal'), findsWidgets);

      await tester.tap(find.byKey(const Key('meal-save-draft-btn')));
      await tester.pumpAndSettle();

      expect(adapter.draftPutCalls, 1);
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(
        find.text('Đã lưu bản nháp thực đơn. Học viên chưa nhìn thấy bản này.'),
        findsOneWidget,
      );
      final savedItems = (adapter.draft['payload']['items'] as List)
          .cast<Map<String, dynamic>>();
      expect(savedItems.firstWhere((i) => i['day'] == 1)['grams'], 150);
      expect(savedItems.firstWhere((i) => i['day'] == 2)['grams'], 200);
      expect(adapter.draft['revision'], 2);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(CoachAiPlanResultPage), findsOneWidget);
      expect(find.text('Rev 2'), findsOneWidget);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(find.text('~310'), findsOneWidget);
      expect(find.text('300 kcal/ngày'), findsOneWidget);
      await tester.tap(find.text('T3').first);
      await tester.pumpAndSettle();
      expect(find.text('320 kcal/ngày'), findsOneWidget);
      expect(adapter.publishCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MealPlansPage save-draft 503 preserves edited grams, masks raw backend message, and retries without publishing',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _NutritionAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(client: client, resultId: 'draft-nu-1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('coach-ai-edit-draft')));
      await tester.pumpAndSettle();

      await editFirstMealGrams(tester, '180');
      expect(find.text('360 kcal'), findsWidgets);

      adapter.failDraftPutOnce = true;
      await tester.tap(find.byKey(const Key('meal-save-draft-btn')));
      await tester.pumpAndSettle();

      expect(find.byType(MealPlansPage), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        -240,
        scrollable: mealScrollable(),
      );
      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.text('Lỗi lưu thực đơn nội bộ.'), findsNothing);
      expect(find.textContaining('180 g'), findsWidgets);
      expect(find.text('360 kcal'), findsWidgets);
      expect(adapter.draftPutCalls, 1);
      expect(adapter.draft['revision'], 1);
      expect(
        (adapter.draft['payload']['items'] as List).first['grams'],
        100,
      );
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);

      await tester.tap(find.byKey(const Key('meal-save-draft-btn')));
      await tester.pumpAndSettle();

      expect(adapter.draftPutCalls, 2);
      expect(adapter.draft['revision'], 2);
      expect(
        (adapter.draft['payload']['items'] as List).first['grams'],
        180,
      );
      expect(adapter.publishCalls, 0);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Rev 2'), findsOneWidget);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'direct preview & send from MealPlansPage keeps draft on cancel and publishes on confirm',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _NutritionAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(client: client, resultId: 'draft-nu-1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('coach-ai-edit-draft')));
      await tester.pumpAndSettle();

      await editFirstMealGrams(tester, '120');

      await tester.tap(find.byKey(const Key('meal-preview-send-btn')));
      await tester.pumpAndSettle();
      expect(adapter.draftPutCalls, 1);
      expect(adapter.previewCalls, 1);

      // Cancel preview -> stays OPEN draft
      await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
      await tester.pumpAndSettle();

      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(
        find.text('Đã giữ bản nháp, học viên chưa nhìn thấy bản này.'),
        findsOneWidget,
      );
      expect(adapter.draft['status'], 'OPEN');

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Re-open preview and confirm publish
      await tester.tap(find.byKey(const Key('meal-preview-send-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
      await tester.pumpAndSettle();

      expect(adapter.publishCalls, 1);
      expect(adapter.publishIdempotencyKeys.single, isNotEmpty);
      expect(adapter.sendCalls, 0);
      expect(adapter.draft['status'], 'PUBLISHED');

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(CoachAiPlanResultPage), findsOneWidget);
      expect(find.text('Đã gửi cho học viên'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsNothing);
      expect(find.byKey(const Key('coach-ai-review-send')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PROPOSED NUTRITION save-draft 503 retries privately and preview 503 blocks publish',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _NutritionAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      )..failSaveDraftOnce = true;
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final updatedEvents = <(String, String)>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(
            client: client,
            resultId: 'proposal-nu',
            onDraftUpdated: (title, status) =>
                updatedEvents.add((title, status)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('coach-ai-save-proposal')));
      await tester.pumpAndSettle();

      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.byType(MetaNotice), findsOneWidget);
      final saveRect = tester.getRect(
        find.byKey(const Key('coach-ai-save-proposal')),
      );
      final snackRect = tester.getRect(find.byType(MetaNotice));
      expect(
        saveRect.overlaps(snackRect),
        isFalse,
        reason: '1.02 error notice must not overlap save button',
      );
      expect(find.text('Lỗi lưu đề xuất dinh dưỡng.'), findsNothing);
      expect(find.text('Đề xuất AI • Chưa lưu'), findsOneWidget);
      expect(updatedEvents, isEmpty);
      expect(adapter.publishCalls, 0);

      await tester.tap(find.byKey(const Key('coach-ai-save-proposal')));
      await tester.pumpAndSettle();

      expect(adapter.saveDraftCalls, [false, false]);
      expect(
        find.text('Đã lưu bản nháp. Học viên chưa nhận giáo án.'),
        findsNothing,
      );
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(updatedEvents, [('Thực đơn AI Tuần Này', 'OPEN')]);
      expect(adapter.publishCalls, 0);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      adapter.failPreviewOnce = true;
      await tester.tap(find.byKey(const Key('coach-ai-review-send')));
      await tester.pumpAndSettle();

      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.text('Lỗi xem trước dinh dưỡng.'), findsNothing);
      expect(find.byKey(const Key('weekly-preview-confirm-btn')), findsNothing);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );
}

class _NutritionAiDraftAdapter implements HttpClientAdapter {
  _NutritionAiDraftAdapter({required this.weekStart});

  final String weekStart;
  final saveDraftCalls = <bool>[];
  final publishIdempotencyKeys = <String>[];
  int draftPutCalls = 0;
  int previewCalls = 0;
  int publishCalls = 0;
  int sendCalls = 0;

  bool failSaveDraftOnce = false;
  bool failDraftPutOnce = false;
  bool failPreviewOnce = false;
  bool _proposalSaved = false;

  late Map<String, dynamic> draft = {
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
    'summary': 'Cân bằng đạm và tinh bột theo ngày.',
    'sources': [
      {'title': 'ISSN', 'url': 'https://example.org/issn'},
    ],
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
        {
          'day': 2,
          'meal': 'LUNCH',
          'foodId': 'food-2',
          'foodName': 'Ức gà',
          'grams': 150,
          'kcalPer100g': 160,
        },
      ],
    },
  };

  Map<String, dynamic> get _proposalView => {
    ...draft,
    'id': 'proposal-nu',
    'draftId': null,
    'status': 'PROPOSED',
    'hasExistingDraft': false,
  };

  ResponseBody _json(Object data, {int statusCode = 200}) =>
      ResponseBody.fromString(
        jsonEncode(data),
        statusCode,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  ResponseBody _error(int statusCode, String code, String message) => _json(
    {
      'error': {'code': code, 'message': message, 'details': {}},
    },
    statusCode: statusCode,
  );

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

    if (path == '/coach/ai-plans/proposal-nu' && options.method == 'GET') {
      return _json({'data': _proposalSaved ? draft : _proposalView});
    }
    if (path == '/coach/ai-plans/proposal-nu/save-draft' &&
        options.method == 'POST') {
      saveDraftCalls.add(body['replaceExisting'] as bool? ?? false);
      if (failSaveDraftOnce) {
        failSaveDraftOnce = false;
        return _error(
          503,
          'DRAFT_SAVE_UNAVAILABLE',
          'Lỗi lưu đề xuất dinh dưỡng.',
        );
      }
      _proposalSaved = true;
      return _json({'data': draft});
    }
    if (path == '/coach/ai-plans/draft-nu-1' && options.method == 'GET') {
      return _json({'data': draft});
    }
    if (path == '/coach/ai-plans/draft-nu-1/send' && options.method == 'POST') {
      sendCalls++;
      return _error(400, 'UNEXPECTED_LEGACY_SEND', 'Unexpected legacy send');
    }
    if (path == '/nutrition-foods') {
      return _json({
        'data': [
          {
            'id': 'food-1',
            'name': 'Yến mạch',
            'kcalPer100g': 200,
            'active': true,
          },
          {
            'id': 'food-2',
            'name': 'Ức gà',
            'kcalPer100g': 160,
            'active': true,
          },
        ],
      });
    }
    if (path == '/coach/members/member-1/weekly-plans' &&
        options.method == 'GET') {
      return _json({
        'data': {
          'member': {
            'memberId': 'member-1',
            'memberName': 'Minh Anh',
            'relationshipStatus': 'ACTIVE',
          },
          'kind': 'NUTRITION',
          'weekStart': weekStart,
          'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
          'isCurrentWeek': true,
          'isFutureWeek': false,
          'isEditable': true,
          'canCopyPreviousWeek': false,
          'published': draft['status'] == 'PUBLISHED' ? draft['payload'] : null,
          'draft': draft['status'] == 'OPEN' ? draft : null,
        },
      });
    }
    if (path == '/coach/members/member-1/weekly-plans/draft' &&
        options.method == 'PUT') {
      draftPutCalls++;
      if (failDraftPutOnce) {
        failDraftPutOnce = false;
        return _error(
          503,
          'DRAFT_UPDATE_UNAVAILABLE',
          'Lỗi lưu thực đơn nội bộ.',
        );
      }
      final incomingPayload = Map<String, dynamic>.from(body['payload'] as Map);
      final catalog = <String, Map<String, dynamic>>{
        'food-1': {'foodName': 'Yến mạch', 'kcalPer100g': 200},
        'food-2': {'foodName': 'Ức gà', 'kcalPer100g': 160},
      };
      // Mirror backend enrichment of foodName/kcalPer100g on saved nutrition draft items.
      incomingPayload['items'] = (incomingPayload['items'] as List? ?? const [])
          .map((raw) {
            final item = Map<String, dynamic>.from(raw as Map);
            final meta = catalog[item['foodId']];
            return {
              ...item,
              ...?meta,
            };
          })
          .toList();
      draft['payload'] = incomingPayload;
      draft['revision'] = (draft['revision'] as int) + 1;
      return _json({
        'data': {'draft': draft, 'supersededPreviousDraft': false},
      });
    }
    if (path == '/coach/weekly-plan-drafts/draft-nu-1/preview' &&
        options.method == 'GET') {
      previewCalls++;
      if (failPreviewOnce) {
        failPreviewOnce = false;
        return _error(
          503,
          'PREVIEW_UNAVAILABLE',
          'Lỗi xem trước dinh dưỡng.',
        );
      }
      return _json({
        'data': {
          'draft': draft,
          'member': {
            'memberId': 'member-1',
            'memberName': 'Minh Anh',
            'relationshipStatus': 'ACTIVE',
          },
          'relationshipStatus': 'ACTIVE',
          'healthWarnings': <Map<String, dynamic>>[],
          'hasBlockingDanger': false,
          'canPublish': true,
        },
      });
    }
    if (path == '/coach/weekly-plan-drafts/draft-nu-1/publish' &&
        options.method == 'POST') {
      publishCalls++;
      final key = body['idempotencyKey']?.toString() ?? '';
      publishIdempotencyKeys.add(key);
      draft['status'] = 'PUBLISHED';
      return _json({
        'data': {
          'draft': draft,
          'published': draft['payload'],
          'publicationId': 'pub-nu-1',
        },
      });
    }
    throw StateError('Unexpected request ${options.method} $path');
  }

  @override
  void close({bool force = false}) {}
}
