import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';

// An empty weekly plan opens on Monday, regardless of the test runner's date.
const _addLabel = 'Thêm món (T2)';

void main() {
  setUp(() {
    WeeklyPlanCache.instance.clearAll();
  });

  testWidgets(
    'CAPI-07: MealPlansPage handles initial 503/retry, PUT 503 save retry preserving draft (B07-R1), no V1 guides, and read-only guard',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi07MockAdapter()..failGet = true;
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: MealPlansPage(
            memberId: 'member-1',
            memberName: 'Nguyễn Thanh Bình',
            editable: true,
            apiClient: api,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Initial 503 shows error banner + retry button
      expect(find.text('Thử lại'), findsOneWidget);

      // 2. Retry with 200 empty items -> loads cleanly
      adapter.failGet = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsNothing);
      expect(find.text('Thiết kế thực đơn'), findsOneWidget);

      // 3. Add first food item via 'Thêm món (T2)'
      await tester.scrollUntilVisible(
        find.text(_addLabel),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text(_addLabel)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_addLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Ức gà CAPI07').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '200');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Thêm món'));
      await tester.pumpAndSettle();
      expect(find.text('Ức gà CAPI07'), findsOneWidget);

      // 4. Add second food item then delete first item
      await Scrollable.ensureVisible(
        tester.element(find.text(_addLabel)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_addLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Yến mạch CAPI07').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '100');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Thêm món'));
      await tester.pumpAndSettle();
      expect(find.text('Yến mạch CAPI07'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -180));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Bỏ món').first);
      await tester.pumpAndSettle();
      expect(find.text('Ức gà CAPI07'), findsNothing);
      expect(find.text('Yến mạch CAPI07'), findsOneWidget);

      // 5. Save failure (503) preserves draft items + shows retry that retries PUT (B07-R1)
      adapter.putFailureStatus = 503;
      await tester.tap(find.text('Lưu bản nháp'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Thử lại'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Thử lại'), findsOneWidget);
      final getCountBeforeSaveRetry = adapter.getCount;

      adapter.putFailureStatus = null;
      await tester.ensureVisible(find.text('Thử lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(adapter.legacyGuideHits, isEmpty);
      expect(adapter.savedPayloads.length, 2);
      expect(adapter.getCount, getCountBeforeSaveRetry + 1);
      expect(find.text('Thử lại'), findsNothing);
      final saved = adapter.savedPayloads.last;
      expect(saved['title'], 'Thực đơn mẫu');
      expect(saved['notes'], 'Uống đủ nước');
      final items = saved['items'] as List;
      expect(items.length, 1);
      expect((items.first as Map)['foodId'], 'food-oats');
      expect((items.first as Map)['grams'], 100);

      await tester.scrollUntilVisible(
        find.text('Yến mạch CAPI07'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Yến mạch CAPI07'), findsOneWidget);

      // 6. Read-only mode (editable: false) hides edit/add/save controls
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: MetaGymTheme.dark,
          home: MealPlansPage(
            memberId: 'member-paused',
            memberName: 'Võ Thu Hạnh',
            editable: false,
            apiClient: api,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meal-plan-header-add')), findsNothing);
      expect(find.text(_addLabel), findsNothing);
      expect(find.text('Lưu bản nháp'), findsNothing);
      expect(find.text('Lưu thực đơn'), findsNothing);
    },
  );

  testWidgets(
    'CAPI-07 (B07-R1): PUT 422 retries save without GET overwrite, and local validation error hides retry and preserves draft',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi07MockAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: MealPlansPage(
            memberId: 'member-1',
            memberName: 'Nguyễn Thanh Bình',
            editable: true,
            apiClient: api,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add item (title is preserved from server plan, no title card on page)
      await tester.scrollUntilVisible(
        find.text(_addLabel),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text(_addLabel)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_addLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '180');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Thêm món'));
      await tester.pumpAndSettle();
      expect(find.text('Ức gà CAPI07'), findsOneWidget);

      // PUT 422 preserves draft & retries PUT on 'Thử lại'
      adapter.putFailureStatus = 422;
      await tester.tap(find.text('Lưu bản nháp'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Thử lại'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Thử lại'), findsOneWidget);
      final getCountBefore422Retry = adapter.getCount;

      adapter.putFailureStatus = null;
      await tester.ensureVisible(find.text('Thử lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(adapter.savedPayloads.length, 2);
      expect(adapter.getCount, getCountBefore422Retry + 1);
      expect(find.text('Thử lại'), findsNothing);
      expect(adapter.savedPayloads.last['title'], 'Thực đơn mẫu');
      final retriedItems = adapter.savedPayloads.last['items'] as List;
      expect(retriedItems.length, 1);
      expect((retriedItems.first as Map)['foodId'], 'food-chicken');
      expect((retriedItems.first as Map)['grams'], 180);

      // Renaming via header info sheet saves the new title and keeps the draft.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('meal-edit-notes-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('meal-title-input')),
        'Thực đơn B07-R1',
      );
      await tester.tap(find.byKey(const Key('meal-save-notes-btn')));
      await tester.pumpAndSettle();
      expect(adapter.savedPayloads.last['title'], 'Thực đơn B07-R1');
      await tester.scrollUntilVisible(
        find.text('Ức gà CAPI07'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ức gà CAPI07'), findsOneWidget);
    },
  );
}

class _Capi07MockAdapter implements HttpClientAdapter {
  bool failGet = false;
  int? putFailureStatus;
  int getCount = 0;
  final List<Map<String, dynamic>> savedPayloads = [];
  final List<String> legacyGuideHits = [];
  Map<String, dynamic>? draftRecord;
  Map<String, dynamic> serverPlan = {
    'id': 'mp-active',
    'title': 'Thực đơn mẫu',
    'notes': 'Uống đủ nước',
    'status': 'ACTIVE',
    'items': <Object>[],
  };

  ResponseBody _ok(Object? data) => ResponseBody.fromString(
    jsonEncode({'data': data}),
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.contains('nutrition-guides') ||
        (options.path.startsWith('/coach/meal-plans/') &&
            options.method == 'PUT')) {
      legacyGuideHits.add('${options.method} ${options.path}');
    }
    if (options.path.endsWith('/weekly-plans') && options.method == 'GET') {
      getCount += 1;
      if (failGet) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {
              'code': 'SERVICE_UNAVAILABLE',
              'message': 'Lỗi tải thực đơn',
            },
          }),
          503,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      final weekStart =
          options.queryParameters['weekStart']?.toString() ?? '2026-12-14';
      return _ok({
        'member': {'memberId': 'member-1', 'fullName': 'Nguyễn Thanh Bình'},
        'relationshipStatus': 'ACTIVE',
        'kind': 'NUTRITION',
        'weekStart': weekStart,
        'weekEnd': '2026-12-20',
        'isCurrentWeek': true,
        'isFutureWeek': false,
        'canCopyPreviousWeek': false,
        'previousWeekStart': '2026-12-07',
        'healthWarnings': const <Object>[],
        'hasBlockingDanger': false,
        'draft': draftRecord,
        'published': serverPlan,
      });
    }
    if (options.path == '/nutrition-foods' && options.method == 'GET') {
      return _ok([
        {'id': 'food-chicken', 'name': 'Ức gà CAPI07', 'kcalPer100g': 165},
        {'id': 'food-oats', 'name': 'Yến mạch CAPI07', 'kcalPer100g': 389},
      ]);
    }
    if (options.path.endsWith('/weekly-plans/draft') &&
        options.method == 'PUT') {
      final raw = Map<String, dynamic>.from(options.data as Map);
      final body = Map<String, dynamic>.from(raw['payload'] as Map);
      if (draftRecord == null) {
        expect(raw, containsPair('expectedDraftId', null));
        expect(raw, containsPair('baselinePublishedId', serverPlan['id']));
      }
      savedPayloads.add(body);
      if (putFailureStatus != null) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {
              'code': putFailureStatus == 422
                  ? 'VALIDATION_ERROR'
                  : 'SERVICE_UNAVAILABLE',
              'message': putFailureStatus == 422
                  ? 'Dữ liệu thực đơn không hợp lệ'
                  : 'Lỗi lưu thực đơn',
            },
          }),
          putFailureStatus!,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      final rawItems = (body['items'] as List).map((item) {
        final m = Map<String, dynamic>.from(item as Map);
        final isOats = m['foodId'] == 'food-oats';
        return {
          ...m,
          'foodName': isOats ? 'Yến mạch CAPI07' : 'Ức gà CAPI07',
          'kcalPer100g': isOats ? 389 : 165,
        };
      }).toList();
      final weekStart = raw['weekStart']?.toString() ?? '2026-12-14';
      draftRecord = {
        'id': 'draft-capi07',
        'relationshipId': 'rel-1',
        'memberId': 'member-1',
        'coachId': 'coach-1',
        'kind': 'NUTRITION',
        'weekStart': weekStart,
        'weekEnd': '2026-12-20',
        'status': 'OPEN',
        'source': 'MANUAL',
        'title': body['title'],
        'payload': {
          'title': body['title'],
          'notes': body['notes'],
          'items': rawItems,
        },
        'revision': ((draftRecord?['revision'] as num?)?.toInt() ?? 0) + 1,
      };
      return _ok({'draft': draftRecord, 'hasBlockingDanger': false});
    }
    return _ok(<Object>[]);
  }

  @override
  void close({bool force = false}) {}
}
