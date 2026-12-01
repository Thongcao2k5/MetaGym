import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';

void main() {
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

      // Edit title before adding foods
      await tester.enterText(
        find.widgetWithText(TextField, 'Thực đơn mẫu'),
        'Thực đơn tuần mới',
      );
      await tester.pumpAndSettle();

      // 3. Add first food item via 'Thêm món (T2)'
      await tester.scrollUntilVisible(
        find.text('Thêm món (T2)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Thêm món (T2)'));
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
      await tester.tap(find.text('Thêm món (T2)'));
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
      await tester.tap(find.text('Lưu thực đơn'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Thử lại'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Thử lại'), findsOneWidget);
      final getCountBeforeSaveRetry = adapter.getCount;

      adapter.putFailureStatus = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(adapter.legacyGuideHits, isEmpty);
      expect(adapter.savedPayloads.length, 2);
      expect(adapter.getCount, getCountBeforeSaveRetry + 1);
      expect(find.text('Thử lại'), findsNothing);
      final saved = adapter.savedPayloads.last;
      expect(saved['title'], 'Thực đơn tuần mới');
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
      expect(find.text('Thêm món (T2)'), findsNothing);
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

      // Edit title + add item
      await tester.enterText(
        find.widgetWithText(TextField, 'Thực đơn mẫu'),
        'Thực đơn B07-R1',
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Thêm món (T2)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Thêm món (T2)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '180');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Thêm món'));
      await tester.pumpAndSettle();
      expect(find.text('Ức gà CAPI07'), findsOneWidget);

      // PUT 422 preserves draft & retries PUT on 'Thử lại'
      adapter.putFailureStatus = 422;
      await tester.tap(find.text('Lưu thực đơn'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Thử lại'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Thử lại'), findsOneWidget);
      final getCountBefore422Retry = adapter.getCount;

      adapter.putFailureStatus = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(adapter.savedPayloads.length, 2);
      expect(adapter.getCount, getCountBefore422Retry + 1);
      expect(find.text('Thử lại'), findsNothing);
      expect(adapter.savedPayloads.last['title'], 'Thực đơn B07-R1');
      final retriedItems = adapter.savedPayloads.last['items'] as List;
      expect(retriedItems.length, 1);
      expect((retriedItems.first as Map)['foodId'], 'food-chicken');
      expect((retriedItems.first as Map)['grams'], 180);

      // Local validation error (empty title) hides retry and never calls GET or PUT
      await tester.scrollUntilVisible(
        find.widgetWithText(TextField, 'Thực đơn B07-R1'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Thực đơn B07-R1'),
        '   ',
      );
      await tester.pumpAndSettle();

      final getCountBeforeValidation = adapter.getCount;
      final putCountBeforeValidation = adapter.savedPayloads.length;
      // Dismiss any active success SnackBar covering the bottom save dock
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thực đơn'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Nhập tên thực đơn.'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Nhập tên thực đơn.'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(adapter.getCount, getCountBeforeValidation);
      expect(adapter.savedPayloads.length, putCountBeforeValidation);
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
    headers: {Headers.contentTypeHeader: ['application/json']},
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.contains('nutrition-guides')) {
      legacyGuideHits.add('${options.method} ${options.path}');
    }
    if (options.path.startsWith('/coach/meal-plans/') && options.method == 'GET') {
      getCount += 1;
      if (failGet) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {'code': 'SERVICE_UNAVAILABLE', 'message': 'Lỗi tải thực đơn'},
          }),
          503,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      return _ok(serverPlan);
    }
    if (options.path == '/nutrition-foods' && options.method == 'GET') {
      return _ok([
        {'id': 'food-chicken', 'name': 'Ức gà CAPI07', 'kcalPer100g': 165},
        {'id': 'food-oats', 'name': 'Yến mạch CAPI07', 'kcalPer100g': 389},
      ]);
    }
    if (options.path.startsWith('/coach/meal-plans/') && options.method == 'PUT') {
      final body = Map<String, dynamic>.from(options.data as Map);
      savedPayloads.add(body);
      if (putFailureStatus != null) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {
              'code': putFailureStatus == 422 ? 'VALIDATION_ERROR' : 'SERVICE_UNAVAILABLE',
              'message': putFailureStatus == 422 ? 'Dữ liệu thực đơn không hợp lệ' : 'Lỗi lưu thực đơn',
            },
          }),
          putFailureStatus!,
          headers: {Headers.contentTypeHeader: ['application/json']},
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
      serverPlan = {
        ...serverPlan,
        'title': body['title'],
        'notes': body['notes'],
        'items': rawItems,
      };
      return _ok(serverPlan);
    }
    return _ok(<Object>[]);
  }

  @override
  void close({bool force = false}) {}
}
