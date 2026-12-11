import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_offers_page.dart';
import 'package:provider/provider.dart';

void main() {
  Future<_CatalogAdapter> mount(
    WidgetTester tester, {
    bool fail = false,
  }) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const coach = AuthUser(
      id: 'coach-1',
      email: 'coach@example.com',
      fullName: 'Coach Test',
      role: UserRole.coach,
      status: 'ACTIVE',
    );
    final session = SessionController(_Tokens(), (_) async => coach);
    await session.authenticate(
      const AuthSession(accessToken: 'test', user: coach),
    );
    addTearDown(session.dispose);
    final adapter = _CatalogAdapter()..failCatalog = fail;
    final api = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: adapter,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider.value(value: api),
          ChangeNotifierProvider.value(value: session),
        ],
        child: MaterialApp(
          theme: MetaGymTheme.dark,
          home: const CoachOffersPage(coachId: 'coach-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return adapter;
  }

  testWidgets('Coach reads catalog without Member APIs or checkout controls', (
    tester,
  ) async {
    final adapter = await mount(tester);
    expect(find.text('Gói cơ bản'), findsWidgets);
    expect(find.text('2.500.000 ₫'), findsWidgets);
    expect(adapter.paths.toSet(), {'/coach-packages', '/coaches/coach-1'});
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Thanh toán'), findsNothing);
    expect(find.text('Chọn gói & Thanh toán'), findsNothing);
    expect(find.text('Chọn gói'), findsNothing);
    expect(find.text('Đã chọn'), findsNothing);
    expect(find.textContaining('Khai báo thể trạng'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Coach can retry catalog failure without Member permissions', (
    tester,
  ) async {
    final adapter = await mount(tester, fail: true);
    expect(
      find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
      findsOneWidget,
    );
    adapter.failCatalog = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Gói cơ bản'), findsWidgets);
    expect(
      find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
      findsNothing,
    );
    expect(adapter.paths.toSet(), {'/coach-packages', '/coaches/coach-1'});
    expect(tester.takeException(), isNull);
  });
}

class _CatalogAdapter implements HttpClientAdapter {
  bool failCatalog = false;
  final paths = <String>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    paths.add(options.path);
    final catalog = options.path == '/coach-packages';
    final allowed = catalog || options.path == '/coaches/coach-1';
    final status = !allowed
        ? 403
        : catalog && failCatalog
        ? 503
        : 200;
    return ResponseBody.fromString(
      jsonEncode(
        status == 200
            ? {
                'data': catalog
                    ? [
                        {
                          'code': 'BASIC',
                          'name': 'Gói cơ bản',
                          'sessionCount': 10,
                          'durationDays': 30,
                          'price': 2500000,
                        },
                      ]
                    : {
                        'id': 'coach-1',
                        'fullName': 'Coach Test',
                        'availableSlots': 7,
                      },
              }
            : {
                'error': {
                  'code': 'UNAVAILABLE',
                  'message': allowed
                      ? 'Không tải được danh mục gói.'
                      : 'Chỉ Member được giữ suất thuê Coach',
                },
              },
      ),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Tokens implements TokenStorage {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String token) async {}
  @override
  Future<void> delete() async {}
}
