import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'Coach edits structured 7-day meal plan, adds dish via sheet, and saves at 375x812',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _MealPlanAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: const MealPlansPage(memberId: 'member-1', editable: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thiết kế thực đơn'), findsOneWidget);
      expect(find.text('Thực đơn tuần'), findsNothing);
      expect(find.text('+ Chọn món'), findsNothing);
      // Initial selection jumps to the first day/meal that has dishes (T2 · Trưa).
      await tester.scrollUntilVisible(
        find.byKey(const Key('meal-panel-LUNCH')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('meal-panel-LUNCH')), findsOneWidget);
      expect(find.text('Ức gà áp chảo'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Thêm món (T2)'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Thêm món (T2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm món (T2)'));
      await tester.pumpAndSettle();
      expect(find.text('Thêm món vào thực đơn'), findsOneWidget);

      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Ức gà áp chảo').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).last, '200');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Thêm món'));
      await tester.pumpAndSettle();

      expect(find.text('Ức gà áp chảo'), findsNWidgets(2));

      // Switching meal tabs shows the corresponding meal panel.
      await tester.tap(find.byKey(const Key('meal-type-tab-BREAKFAST')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meal-panel-BREAKFAST')), findsOneWidget);
      expect(find.text('Chưa có món ăn cho bữa này.'), findsOneWidget);

      await tester.ensureVisible(find.text('Lưu bản nháp'));
      await tester.tap(find.text('Lưu bản nháp'));
      await tester.pumpAndSettle();

      expect(adapter.savedCount, 1);
      expect(adapter.lastSavedTitle, 'Thực đơn tăng cơ');
      expect(adapter.legacyPutHits, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Member views structured 7-day meal plan cleanly at 375x812', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: _MealPlanAdapter(),
    );

    await tester.pumpWidget(
      Provider<ApiClient>.value(
        value: api,
        child: MaterialApp(
          theme: MetaGymTheme.dark,
          home: const MealPlansPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Thực đơn 7 ngày'), findsOneWidget);
    expect(find.text('Thực đơn tăng cơ'), findsOneWidget);
    expect(find.text('Đang áp dụng'), findsOneWidget);
    expect(find.byKey(const Key('meal-plan-calendar')), findsOneWidget);
    expect(find.text('Ức gà áp chảo'), findsOneWidget);
    expect(find.textContaining('150 g'), findsOneWidget);
    expect(find.textContaining('248 kcal'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

class _MealPlanAdapter implements HttpClientAdapter {
  int savedCount = 0;
  String? lastSavedTitle;
  final List<String> legacyPutHits = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'PUT' &&
        options.path == '/coach/meal-plans/member-1') {
      legacyPutHits.add(options.path);
      return ResponseBody.fromString(
        jsonEncode({'error': {'code': 'LEGACY_DIRECT_PUBLISH_DISABLED', 'message': 'Disabled'}}),
        410,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (options.method == 'PUT' &&
        options.path == '/coach/members/member-1/weekly-plans/draft') {
      savedCount++;
      final body = options.data as Map;
      final payload = body['payload'] as Map? ?? const {};
      lastSavedTitle = payload['title'] as String?;
      final weekStart = body['weekStart']?.toString() ?? '2026-12-14';
      return _json({
        'draft': {
          'id': 'nut-draft-1',
          'relationshipId': 'rel-1',
          'memberId': 'member-1',
          'coachId': 'coach-1',
          'kind': 'NUTRITION',
          'weekStart': weekStart,
          'weekEnd': '2026-12-20',
          'status': 'OPEN',
          'source': 'MANUAL',
          'title': lastSavedTitle ?? 'Thực đơn tăng cơ',
          'payload': payload,
          'revision': savedCount,
        },
        'hasBlockingDanger': false,
      });
    }
    final Object data = switch (options.path) {
      '/coach/members/member-1/weekly-plans' => {
        'member': {'memberId': 'member-1', 'fullName': 'Nguyễn Minh Quân'},
        'relationshipStatus': 'ACTIVE',
        'kind': 'NUTRITION',
        'weekStart': options.queryParameters['weekStart'] ?? '2026-12-14',
        'weekEnd': '2026-12-20',
        'isCurrentWeek': true,
        'isFutureWeek': false,
        'canCopyPreviousWeek': false,
        'previousWeekStart': '2026-12-07',
        'healthWarnings': const <Object>[],
        'hasBlockingDanger': false,
        'draft': null,
        'published': {
          'id': 'mp-1',
          'title': 'Thực đơn tăng cơ',
          'status': 'ACTIVE',
          'items': [
            {
              'day': 1,
              'meal': 'LUNCH',
              'foodId': 'f-1',
              'foodName': 'Ức gà áp chảo',
              'kcalPer100g': 165,
              'grams': 150,
            },
          ],
        },
      },
      '/meal-plans/me' => [
        {
          'id': 'mp-1',
          'title': 'Thực đơn tăng cơ',
          'status': 'ACTIVE',
          'items': [
            {
              'day': 1,
              'meal': 'LUNCH',
              'foodId': 'f-1',
              'foodName': 'Ức gà áp chảo',
              'kcalPer100g': 165,
              'grams': 150,
            },
          ],
        },
      ],
      '/nutrition-foods' => [
        {'id': 'f-1', 'name': 'Ức gà áp chảo', 'kcalPer100g': 165},
      ],
      _ => <Object>[],
    };
    return _json(data);
  }

  ResponseBody _json(Object? data) => ResponseBody.fromString(
    jsonEncode({'data': data}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}
