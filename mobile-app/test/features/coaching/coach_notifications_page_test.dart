import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_notifications_page.dart';
import 'package:meta_gym_app/features/notifications/data/fcm_push_service.dart';
import 'package:meta_gym_app/features/notifications/data/local_notification_service.dart';
import 'package:meta_gym_app/features/notifications/data/notifications_api.dart';
import 'package:meta_gym_app/features/notifications/presentation/notifications_controller.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'shows notification summary, marks unread as read, and handles empty/retry at 375x812',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _NotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: const MaterialApp(home: CoachNotificationsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thông báo'), findsOneWidget);
      expect(find.text('Chưa đọc'), findsOneWidget);
      expect(find.text('Tổng thông báo'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Có lịch tập mới với Coach'), findsOneWidget);
      expect(find.text('Gói Coach đã kích hoạt'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Có lịch tập mới với Coach'));
      await tester.pumpAndSettle();

      expect(adapter.markedIds, ['notif-1']);
      expect(find.text('0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('retries notification error and renders empty state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = _NotificationsAdapter(failFirst: true, empty: true);
    final api = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: adapter,
    );

    await tester.pumpWidget(
      Provider<ApiClient>.value(
        value: api,
        child: const MaterialApp(home: CoachNotificationsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Không thể kết nối máy chủ. Vui lòng kiểm tra mạng và thử lại.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();

    expect(find.text('Chưa có thông báo.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mark-all-read via ApiClient drops unread count without success SnackBar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 792);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = _NotificationsAdapter();
    final api = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: adapter,
    );

    await tester.pumpWidget(
      Provider<ApiClient>.value(
        value: api,
        child: const MaterialApp(home: CoachNotificationsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Đọc tất cả'));
    await tester.pumpAndSettle();

      expect(adapter.markedIds, ['notif-1']);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(MetaNotice), findsNothing);
      expect(find.text('Đã đánh dấu tất cả thông báo đã đọc.'), findsNothing);
      expect(find.text('0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('mark-all-read partial failure reloads and keeps error notice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 792);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = _NotificationsAdapter(addSecondUnread: true, failPatchId: 'notif-3');
    final api = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: adapter,
    );

    await tester.pumpWidget(
      Provider<ApiClient>.value(
        value: api,
        child: const MaterialApp(home: CoachNotificationsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Đọc tất cả'));
    await tester.pumpAndSettle();

    expect(adapter.markedIds, ['notif-1']);
    expect(find.byType(MetaNotice), findsOneWidget);
    expect(
      find.text('Đã đánh dấu tất cả thông báo đã đọc.'),
      findsNothing,
    );
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mark-all-read via NotificationsController emits no success SnackBar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 792);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = _NotificationsAdapter();
    final api = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: adapter,
    );
    const coachUser = AuthUser(
      id: 'coach-1',
      email: 'coach@metagym.vn',
      fullName: 'Coach Test',
      role: UserRole.coach,
      status: 'ACTIVE',
    );
    final session = SessionController(
      _FakeTokenStorage('tok'),
      (_) async => coachUser,
    );
    await session.authenticate(
      const AuthSession(accessToken: 'tok-1', user: coachUser),
    );
    final ctrl = NotificationsController(
      api: NotificationsApi(api),
      session: session,
      localNotifications: const NoopLocalNotificationService(),
      fcmPush: const NoopFcmPushService(),
    );
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SessionController>.value(value: session),
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<NotificationsController>.value(value: ctrl),
        ],
        child: const MaterialApp(home: CoachNotificationsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text('Đọc tất cả'));
    await tester.pumpAndSettle();

      expect(adapter.readAllCalled, isTrue);
      expect(ctrl.unreadCount, 0);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(MetaNotice), findsNothing);
      expect(find.text('Đã đánh dấu tất cả thông báo đã đọc.'), findsNothing);
      expect(find.text('0'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}

class _NotificationsAdapter implements HttpClientAdapter {
  _NotificationsAdapter({
    this.failFirst = false,
    this.empty = false,
    this.addSecondUnread = false,
    this.failPatchId,
  }) {
    if (addSecondUnread) {
      _items.add({
        'id': 'notif-3',
        'kind': 'NEW_MESSAGE',
        'readAt': null,
        'createdAt': '2026-11-16T08:30:00Z',
      });
    }
  }

  final bool failFirst;
  final bool empty;
  final bool addSecondUnread;
  final String? failPatchId;
  bool readAllCalled = false;
  int gets = 0;
  final List<String> markedIds = [];
  final List<Map<String, dynamic>> _items = [
    {
      'id': 'notif-1',
      'kind': 'BOOKED',
      'readAt': null,
      'createdAt': '2026-11-16T08:00:00Z',
    },
    {
      'id': 'notif-2',
      'kind': 'PACKAGE_ACTIVE',
      'readAt': '2026-11-16T07:00:00Z',
      'createdAt': '2026-11-16T06:00:00Z',
    },
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'GET' && options.path == '/notifications') {
      return _json(empty ? [] : _items);
    }
    if (options.method == 'GET' && options.path == '/notifications/unread-count') {
      final count = _items.where((e) => e['readAt'] == null).length;
      return _json({'unreadCount': count});
    }
    if (options.method == 'GET' && options.path == '/notifications/preferences') {
      return _json({'pushEnabled': true, 'dailyReminderEnabled': false, 'ptBeforeMinutes': 30});
    }
    if (options.method == 'PATCH' &&
        (options.path == '/notifications/read-all' ||
            options.path == '/coach-notifications/read-all')) {
      readAllCalled = true;
      for (final item in _items) {
        item['readAt'] = '2026-11-16T09:00:00Z';
      }
      return _json({'updatedCount': _items.length});
    }
    if (options.method == 'GET' && options.path == '/coach-notifications') {
      gets++;
      if (failFirst && gets == 1) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Offline',
        );
      }
      return _json(empty ? [] : _items);
    }
    if (options.method == 'PATCH' &&
        options.path.startsWith('/coach-notifications/') &&
        options.path.endsWith('/read')) {
      final id = options.path.split('/')[2];
      if (failPatchId == id) {
        return ResponseBody.fromString(
          jsonEncode({'message': 'Lỗi cập nhật một phần.'}),
          500,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      markedIds.add(id);
      for (final item in _items) {
        if (item['id'] == id) {
          item['readAt'] = '2026-11-16T09:00:00Z';
        }
      }
      return _json(_items.firstWhere((item) => item['id'] == id));
    }
    if (options.method == 'PATCH' &&
        options.path == '/coach-notifications/read-all') {
      for (final item in _items) {
        item['readAt'] = '2026-11-16T09:00:00Z';
      }
      return _json({'updated': _items.length});
    }
    throw StateError('Unhandled path: ${options.method} ${options.path}');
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

class _FakeTokenStorage implements TokenStorage {
  _FakeTokenStorage(this._token);
  String? _token;
  @override
  Future<void> delete() async => _token = null;
  @override
  Future<String?> read() async => _token;
  @override
  Future<void> write(String token) async => _token = token;
}
