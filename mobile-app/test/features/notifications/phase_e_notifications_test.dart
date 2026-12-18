import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/metagym_realtime.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/notifications/data/fcm_push_service.dart';
import 'package:meta_gym_app/features/notifications/data/local_notification_service.dart';
import 'package:meta_gym_app/features/notifications/data/notifications_api.dart';
import 'package:meta_gym_app/features/notifications/domain/notification_models.dart';
import 'package:meta_gym_app/features/notifications/presentation/in_app_notification_listener.dart';
import 'package:meta_gym_app/features/notifications/presentation/notification_router.dart';
import 'package:meta_gym_app/features/notifications/presentation/notifications_controller.dart';
import 'package:meta_gym_app/features/training/data/member_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/member_coach_nutrition_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_training_page.dart';
import 'package:provider/provider.dart';

void main() {
  test(
    'E2: Realtime + FCM deduplicate same event even across missing/synthetic ids & reverse arrival order',
    () async {
      final adapter = _PhaseENotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createSession(_memberUserA);
      final realtime = _FakeRealtime();
      final fcm = _FakeFcmService();
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        realtime: realtime,
        localNotifications: _NoopLocalSpy(),
        fcmPush: fcm,
      );
      addTearDown(() async {
        controller.dispose();
        await realtime.close();
      });

      await _waitUntil(() => !controller.isLoading && controller.items.length == 1);
      final banners = <AppNotification>[];
      final sub = controller.bannerEvents.listen(banners.add);
      addTearDown(sub.cancel);

      // 1) Realtime arrives with server id '201', then FCM foreground arrives without numeric id (synthetic)
      realtime.emitNotification({
        'id': '201',
        'kind': 'TRAINING_PLAN_UPDATED',
        'category': 'TRAINING',
        'subjectId': 'plan-future-201',
        'title': 'Coach đã gửi giáo trình tuần mới',
        'body': 'Giáo trình mới sẵn sàng.',
        'actionRoute':
            '/member/features/training?weekStart=2026-12-28&planId=plan-future-201&kind=TRAINING',
        'metadata': {
          'weekStart': '2026-12-28',
          'planId': 'plan-future-201',
          'kind': 'TRAINING',
        },
        'readAt': null,
      });
      fcm.triggerForeground(
        const {
          'kind': 'TRAINING_PLAN_UPDATED',
          'category': 'TRAINING',
          'subjectId': 'plan-future-201',
          'actionRoute':
              '/member/features/training?weekStart=2026-12-28&planId=plan-future-201&kind=TRAINING',
          'weekStart': '2026-12-28',
          'planId': 'plan-future-201',
          'planKind': 'TRAINING',
        },
        'Coach đã gửi giáo trình tuần mới',
        'Giáo trình mới sẵn sàng.',
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.items.length, 2);
      expect(controller.unreadCount, 2);
      expect(banners.length, 1);

      // 2) Reverse order: FCM synthetic arrives FIRST, then Realtime with real id '202' arrives SECOND
      fcm.triggerForeground(
        const {
          'kind': 'NUTRITION_UPDATED',
          'category': 'TRAINING',
          'subjectId': 'guide-future-202',
          'weekStart': '2026-12-28',
          'planId': 'guide-future-202',
          'planKind': 'NUTRITION',
        },
        'Coach đã gửi thực đơn tuần mới',
        'Thực đơn mới sẵn sàng.',
      );
      realtime.emitNotification({
        'id': '202',
        'kind': 'NUTRITION_UPDATED',
        'category': 'TRAINING',
        'subjectId': 'guide-future-202',
        'title': 'Coach đã gửi thực đơn tuần mới',
        'body': 'Thực đơn mới sẵn sàng.',
        'actionRoute':
            '/member/features/nutrition?weekStart=2026-12-28&planId=guide-future-202&kind=NUTRITION',
        'metadata': {
          'weekStart': '2026-12-28',
          'planId': 'guide-future-202',
          'kind': 'NUTRITION',
        },
        'readAt': null,
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.items.length, 3);
      expect(controller.unreadCount, 3);
      expect(banners.length, 2);
      expect(controller.items.first.id, '202');

      // 3) Codex P1 reproduction: 2 distinct NEW_MESSAGE events in the SAME conversation (`subjectId: conv-a`) must BOTH arrive!
      realtime.emitNotification({
        'id': '303',
        'kind': 'NEW_MESSAGE',
        'category': 'MESSAGE',
        'subjectId': 'conv-a',
        'title': 'Tin nhắn mới từ Coach A',
        'body': 'Tập khởi động kỹ nhé',
        'actionRoute': '/member/features/messages?conversationId=conv-a',
        'metadata': {
          'conversationId': 'conv-a',
          'messageId': 'm-303',
        },
        'readAt': null,
      });
      realtime.emitNotification({
        'id': '304',
        'kind': 'NEW_MESSAGE',
        'category': 'MESSAGE',
        'subjectId': 'conv-a',
        'title': 'Tin nhắn mới từ Coach A',
        'body': 'Nhớ quay lại kỹ thuật',
        'actionRoute': '/member/features/messages?conversationId=conv-a',
        'metadata': {
          'conversationId': 'conv-a',
          'messageId': 'm-304',
        },
        'readAt': null,
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.items.length, 5);
      expect(controller.unreadCount, 5);
      expect(banners.length, 4);
      expect(
        controller.items.map((e) => e.id).toList(),
        ['304', '303', '202', '201', '100'],
      );
    },
  );

  test(
    'E2 Round 2: NEW_MESSAGE keeps 2-way Realtime+FCM dedupe via messageId without dropping consecutive messages or post-refresh events sharing route',
    () async {
      final adapter = _PhaseENotificationsAdapter(
        seedItems: [
          {
            'id': '100',
            'kind': 'TRAINING_PLAN_UPDATED',
            'category': 'TRAINING',
            'subjectId': null,
            'title': 'Đến giờ tập luyện cùng Meta Gym',
            'body': 'Nhắc nhở hôm qua',
            'actionRoute': '/member/features/training',
            'metadata': {'type': 'DAILY_WORKOUT', 'reminderDate': '2026-12-16'},
            'readAt': null,
          },
        ],
      );
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createSession(_memberUserA);
      final realtime = _FakeRealtime();
      final fcm = _FakeFcmService();
      var fakeNow = DateTime.utc(2026, 12, 17, 14, 0, 0);
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        realtime: realtime,
        localNotifications: _NoopLocalSpy(),
        fcmPush: fcm,
        now: () => fakeNow,
      );
      addTearDown(() async {
        controller.dispose();
        await realtime.close();
      });

      await _waitUntil(() => !controller.isLoading && controller.items.length == 1);
      final banners = <AppNotification>[];
      final sub = controller.bannerEvents.listen(banners.add);
      addTearDown(sub.cancel);

      // A) m-303 via Realtime then flat FCM (no notificationId, carries messageId) -> deduped
      realtime.emitNotification({
        'id': '303',
        'kind': 'NEW_MESSAGE',
        'category': 'MESSAGE',
        'subjectId': 'conv-a',
        'title': 'Coach A',
        'body': 'Tin 303',
        'actionRoute': '/member/features/messages?conversationId=conv-a',
        'metadata': {'conversationId': 'conv-a', 'messageId': 'm-303'},
      });
      await Future<void>.delayed(Duration.zero);
      fcm.triggerForeground(
        const {
          'kind': 'NEW_MESSAGE',
          'category': 'MESSAGE',
          'subjectId': 'conv-a',
          'conversationId': 'conv-a',
          'messageId': 'm-303',
          'actionRoute': '/member/features/messages?conversationId=conv-a',
        },
        'Coach A',
        'Tin 303',
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.map((e) => e.id).toList(), ['303', '100']);
      expect(controller.unreadCount, 2);
      expect(banners.length, 1);

      // B) Reverse order for m-304: synthetic FCM first (flat messageId), then Realtime id '304' -> upgrades in-place
      fcm.triggerForeground(
        const {
          'kind': 'NEW_MESSAGE',
          'category': 'MESSAGE',
          'subjectId': 'conv-a',
          'conversationId': 'conv-a',
          'messageId': 'm-304',
          'actionRoute': '/member/features/messages?conversationId=conv-a',
        },
        'Coach A',
        'Tin 304',
      );
      realtime.emitNotification({
        'id': '304',
        'kind': 'NEW_MESSAGE',
        'category': 'MESSAGE',
        'subjectId': 'conv-a',
        'title': 'Coach A',
        'body': 'Tin 304',
        'actionRoute': '/member/features/messages?conversationId=conv-a',
        'metadata': {'conversationId': 'conv-a', 'messageId': 'm-304'},
      });
      // Followed immediately by a 3rd message m-305 in the same conversation
      realtime.emitNotification({
        'id': '305',
        'kind': 'NEW_MESSAGE',
        'category': 'MESSAGE',
        'subjectId': 'conv-a',
        'title': 'Coach A',
        'body': 'Tin 305',
        'actionRoute': '/member/features/messages?conversationId=conv-a',
        'metadata': {'conversationId': 'conv-a', 'messageId': 'm-305'},
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.items.map((e) => e.id).toList(), ['305', '304', '303', '100']);
      expect(controller.unreadCount, 4);
      expect(banners.length, 3);

      // C) Same route (/member/features/training, subjectId null) after refresh() MUST accept new distinct notifications
      realtime.emitNotification({
        'id': '401',
        'kind': 'TRAINING_PLAN_UPDATED',
        'category': 'TRAINING',
        'subjectId': null,
        'title': 'Đến giờ tập luyện cùng Meta Gym',
        'body': 'Nhắc nhở hôm nay',
        'actionRoute': '/member/features/training',
        'metadata': {'type': 'DAILY_WORKOUT', 'reminderDate': '2026-12-17'},
      });
      realtime.emitNotification({
        'id': '402',
        'kind': 'TRAINING_PLAN_UPDATED',
        'category': 'TRAINING',
        'subjectId': null,
        'title': 'Coach cập nhật giáo trình',
        'body': 'Phiên bản mới',
        'actionRoute': '/member/features/training',
      });
      // D) Distinct MEMBERSHIP_EXPIRING milestones sharing subjectId + route MUST both arrive
      realtime.emitNotification({
        'id': '501',
        'kind': 'MEMBERSHIP_EXPIRING',
        'category': 'SYSTEM',
        'subjectId': 'mem-1',
        'title': 'Gói tập Gym còn 7 ngày',
        'body': 'Hết hạn 24/12',
        'actionRoute': '/member/features/membership',
        'metadata': {'membershipId': 'mem-1', 'daysLeft': 7},
      });
      realtime.emitNotification({
        'id': '502',
        'kind': 'MEMBERSHIP_EXPIRING',
        'category': 'SYSTEM',
        'subjectId': 'mem-1',
        'title': 'Gói tập Gym còn 3 ngày',
        'body': 'Hết hạn 24/12',
        'actionRoute': '/member/features/membership',
        'metadata': {'membershipId': 'mem-1', 'daysLeft': 3},
      });
      // E) New plan version on the same week & screen + synthetic FCM dedupe for v2
      realtime.emitNotification({
        'id': '601',
        'kind': 'TRAINING_PLAN_UPDATED',
        'category': 'TRAINING',
        'subjectId': 'plan-v1',
        'title': 'Coach đã gửi giáo trình tuần mới',
        'body': 'V1',
        'actionRoute': '/member/features/training?weekStart=2026-12-28&planId=plan-v1&kind=TRAINING',
        'metadata': {'weekStart': '2026-12-28', 'planId': 'plan-v1', 'kind': 'TRAINING'},
      });
      realtime.emitNotification({
        'id': '602',
        'kind': 'TRAINING_PLAN_UPDATED',
        'category': 'TRAINING',
        'subjectId': 'plan-v2',
        'title': 'Coach đã gửi giáo trình tuần mới',
        'body': 'V2',
        'actionRoute': '/member/features/training?weekStart=2026-12-28&planId=plan-v2&kind=TRAINING',
        'metadata': {'weekStart': '2026-12-28', 'planId': 'plan-v2', 'kind': 'TRAINING'},
      });
      await Future<void>.delayed(Duration.zero);
      fcm.triggerForeground(
        const {
          'kind': 'TRAINING_PLAN_UPDATED',
          'category': 'TRAINING',
          'subjectId': 'plan-v2',
          'weekStart': '2026-12-28',
          'planId': 'plan-v2',
          'planKind': 'TRAINING',
        },
        'Coach đã gửi giáo trình tuần mới',
        'V2',
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        controller.items.map((e) => e.id).toList(),
        ['602', '601', '502', '501', '402', '401', '305', '304', '303', '100'],
      );
      expect(controller.unreadCount, 10);
      expect(banners.length, 9);

      // F) Missing both ID and messageId: time-bounded fallback deduplicates within 15s, allows new event after window expires
      realtime.emitNotification({
        'id': '701',
        'kind': 'NEW_MESSAGE',
        'category': 'MESSAGE',
        'subjectId': 'conv-z',
        'title': 'Tin nhắn mới',
        'body': 'Hẹn 18h',
        'actionRoute': '/member/features/messages?conversationId=conv-z',
      });
      await Future<void>.delayed(Duration.zero);
      fakeNow = fakeNow.add(const Duration(seconds: 3));
      fcm.triggerForeground(
        const {
          'kind': 'NEW_MESSAGE',
          'category': 'MESSAGE',
          'subjectId': 'conv-z',
          'actionRoute': '/member/features/messages?conversationId=conv-z',
        },
        'Tin nhắn mới',
        'Hẹn 18h',
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.unreadCount, 11);

      fakeNow = fakeNow.add(const Duration(seconds: 20));
      fcm.triggerForeground(
        const {
          'kind': 'NEW_MESSAGE',
          'category': 'MESSAGE',
          'subjectId': 'conv-z',
          'actionRoute': '/member/features/messages?conversationId=conv-z',
        },
        'Tin nhắn mới',
        'Hẹn 18h',
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.unreadCount, 12);

      // G) Account switch clears dedupe caches so User B receives '303' / 'm-303' cleanly
      await session.authenticate(
        const AuthSession(accessToken: 'tok-user-b', user: _memberUserB),
      );
      await _waitUntil(() => !controller.isLoading && controller.items.length == 1);
      realtime.emitNotification({
        'id': '303',
        'kind': 'NEW_MESSAGE',
        'category': 'MESSAGE',
        'subjectId': 'conv-b',
        'title': 'Tin nhắn mới cho B',
        'body': 'Chào B',
        'actionRoute': '/member/features/messages?conversationId=conv-b',
        'metadata': {'conversationId': 'conv-b', 'messageId': 'm-303'},
      });
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.first.id, '303');
      expect(controller.unreadCount, 2);
    },
  );

  test(
    'E2: Permission denial degrades gracefully & signOut clears pendingTap, unread, items & device registration before account switch',
    () async {
      final adapter = _PhaseENotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createSession(_memberUserA);
      final localSpy = _NoopLocalSpy();
      final fcmPermissionDenied = FirebaseFcmPushService(
        bypassTestGuard: true,
        initializeFirebase: () async {},
        requestPermission: () async {
          throw StateError('USER_DENIED_NOTIFICATIONS');
        },
        getToken: () async => 'tok-device-a',
      );
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: localSpy,
        fcmPush: fcmPermissionDenied,
      );
      addTearDown(() {
        controller.dispose();
        fcmPermissionDenied.dispose();
      });

      await _waitUntil(() => !controller.isLoading && controller.items.isNotEmpty);
      expect(controller.error, isNull);

      controller.deferPendingTap(
        const AppNotification(
          id: 'tap-user-a',
          kind: 'TRAINING_PLAN_UPDATED',
          category: NotificationCategory.training,
          actionRoute: '/member/features/training?weekStart=2026-12-28',
        ),
      );
      expect(controller.pendingTap, isNotNull);

      await session.signOut();
      expect(controller.items, isEmpty);
      expect(controller.unreadCount, 0);
      expect(controller.pendingTap, isNull);
      expect(localSpy.cancelAllCount, greaterThanOrEqualTo(1));

      // Account switch to User B must not inherit User A's pendingTap
      await session.authenticate(
        const AuthSession(accessToken: 'tok-user-b', user: _memberUserB),
      );
      await _waitUntil(() => !controller.isLoading);
      expect(controller.pendingTap, isNull);
    },
  );

  test('E2: Lock-screen privacy uses PRIVATE visibility & flat FCM payload preserves weekStart/planId without actionRoute', () {
    final local = FlutterLocalNotificationService();
    for (final channel in const [
      'metagym_general',
      'metagym_alerts',
      'metagym_reminders',
      'metagym_messages',
      'metagym_calls',
    ]) {
      final details = local.buildDetailsForChannel(channel);
      expect(details.android?.visibility, NotificationVisibility.private);
    }

    final fcmItem = AppNotification.fromJson({
      'notificationId': '301',
      'kind': 'NUTRITION_UPDATED',
      'category': 'TRAINING',
      'subjectId': 'guide-f9',
      'weekStart': '2026-12-28',
      'planId': 'guide-f9',
      'planKind': 'NUTRITION',
      'title': 'Coach đã gửi thực đơn tuần mới',
      'body': 'Thực đơn "Tuần mới" đã sẵn sàng.',
    });
    expect(
      resolveNotificationRoute(fcmItem, UserRole.member),
      '/member/features/nutrition?weekStart=2026-12-28&planId=guide-f9&kind=NUTRITION',
    );
  });

  testWidgets(
    'E2: Cold-start deferred tap navigates after login & opens future-week Training + Nutrition screens cleanly',
    (tester) async {
      final futureWeek = WeeklyPlanDates.adjacentWeekStart(
        WeeklyPlanDates.resolveCurrentWeekStart(),
        2,
      );
      final adapter = _PhaseENotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = SessionController(_MemoryTokenStorage(), (_) async => _memberUserA);
      final fcm = _FakeFcmService();
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: _NoopLocalSpy(),
        fcmPush: fcm,
      );
      addTearDown(controller.dispose);

      final trainingService = _FakeTrainingService(futureWeek);
      final nutritionAdapter = _NutritionWeekAdapter(futureWeek);
      final nutritionApiClient = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: nutritionAdapter,
      );
      final navKey = GlobalKey<NavigatorState>();
      final router = GoRouter(
        navigatorKey: navKey,
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Center(child: Text('HOME_E2'))),
          ),
          GoRoute(
            path: '/member/features/training',
            builder: (_, state) => MultiProvider(
              providers: [
                Provider<MemberTrainingService>.value(value: trainingService),
              ],
              child: MemberTrainingPage(
                service: trainingService,
                initialWeekStart: state.uri.queryParameters['weekStart'],
                initialPlanId: state.uri.queryParameters['planId'],
              ),
            ),
          ),
          GoRoute(
            path: '/member/features/nutrition',
            builder: (_, state) => MemberCoachNutritionPage(
              apiClient: nutritionApiClient,
              initialWeekStart: state.uri.queryParameters['weekStart'],
              initialPlanId: state.uri.queryParameters['planId'],
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: MetaGymTheme.dark,
          routerConfig: router,
          builder: (_, child) => InAppNotificationListener(
            navigatorKey: navKey,
            controller: controller,
            session: session,
            router: router,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Cold-start tap while unauthenticated is queued until sign-in
      fcm.triggerTap({
        'notificationId': '401',
        'kind': 'TRAINING_PLAN_UPDATED',
        'category': 'TRAINING',
        'subjectId': 'plan-future-401',
        'weekStart': futureWeek,
        'planId': 'plan-future-401',
        'planKind': 'TRAINING',
      });
      await tester.pump();
      expect(find.text('HOME_E2'), findsOneWidget);

      await session.authenticate(
        const AuthSession(accessToken: 'tok-cold-start', user: _memberUserA),
      );
      await tester.pumpAndSettle();
      expect(trainingService.requestedWeekStarts, contains(futureWeek));
      expect(find.textContaining('Buổi mở đầu'), findsWidgets);
      expect(
        find.textContaining(WeeklyPlanDates.formatDateVi(futureWeek)),
        findsOneWidget,
      );
      expect(find.text('Về hôm nay'), findsOneWidget);

      // Background/foreground tap for future-week Nutrition opens exact week & plan
      fcm.triggerTap({
        'notificationId': '402',
        'kind': 'NUTRITION_UPDATED',
        'category': 'TRAINING',
        'subjectId': 'guide-future-402',
        'actionRoute':
            '/member/features/nutrition?weekStart=$futureWeek&planId=guide-future-402&kind=NUTRITION',
        'weekStart': futureWeek,
        'planId': 'guide-future-402',
      });
      await tester.pumpAndSettle();
      expect(nutritionAdapter.requestedWeeks, contains(futureWeek));
      expect(find.textContaining('Thực đơn tuần tương lai E2'), findsOneWidget);
    },
  );
}

const _memberUserA = AuthUser(
  id: 'member-a',
  email: 'member.a@metagym.test',
  fullName: 'Member A',
  role: UserRole.member,
  status: 'ACTIVE',
);

const _memberUserB = AuthUser(
  id: 'member-b',
  email: 'member.b@metagym.test',
  fullName: 'Member B',
  role: UserRole.member,
  status: 'ACTIVE',
);

Future<SessionController> _createSession(AuthUser user) async {
  final session = SessionController(_MemoryTokenStorage(), (_) async => user);
  await session.authenticate(AuthSession(accessToken: 'tok-${user.id}', user: user));
  return session;
}

Future<void> _waitUntil(bool Function() check) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!check() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
}

class _MemoryTokenStorage implements TokenStorage {
  String? _token;
  @override
  Future<void> delete() async => _token = null;
  @override
  Future<String?> read() async => _token;
  @override
  Future<void> write(String token) async => _token = token;
}

class _NoopLocalSpy extends NoopLocalNotificationService {
  int cancelAllCount = 0;
  @override
  Future<void> cancelAll() async {
    cancelAllCount += 1;
  }
}

class _FakeRealtime extends MetaGymRealtime {
  _FakeRealtime()
      : super(
          ApiClient(config: ApiConfig.fromValues(environment: 'local')),
          SessionController(_MemoryTokenStorage(), (_) async => _memberUserA),
        );
  final _notifs = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> get notifications => _notifs.stream;
  void emitNotification(Map<String, dynamic> payload) => _notifs.add(payload);
  Future<void> close() => _notifs.close();
}

class _FakeFcmService implements FcmPushService {
  FcmForegroundMessageHandler? _onForeground;
  FcmNotificationTapHandler? _onTap;
  @override
  Future<void> initialize({
    FcmForegroundMessageHandler? onForegroundMessage,
    FcmNotificationTapHandler? onNotificationTap,
  }) async {
    _onForeground = onForegroundMessage;
    _onTap = onNotificationTap;
  }

  void triggerForeground(Map<String, dynamic> data, String? title, String? body) =>
      _onForeground?.call(data, title, body);
  void triggerTap(Map<String, dynamic> data) => _onTap?.call(data);
  @override
  Future<void> syncToken(NotificationsApi api) async {}
  @override
  void updateBoundApi(NotificationsApi api) {}
  @override
  Future<void> clearToken(NotificationsApi api) async {}
  @override
  Future<void> retryPendingOperations() async {}
  @override
  void dispose() {}
}

class _FakeTrainingService implements MemberTrainingService {
  _FakeTrainingService(this.futureWeek);
  final String futureWeek;
  final List<String?> requestedWeekStarts = [];

  @override
  Future<TrainingPlan?> getActive({String? weekStart}) async {
    requestedWeekStarts.add(weekStart);
    return TrainingPlan(
      id: 'plan-future-401',
      title: 'Giáo trình tuần tương lai E2',
      status: 'ACTIVE',
      version: 1,
      weekStart: weekStart ?? futureWeek,
      days: [
        TrainingDay(
          dayNumber: 1,
          scheduledDate: WeeklyPlanDates.dateForWeekday(weekStart ?? futureWeek, 1),
          title: 'Buổi mở đầu',
        ),
      ],
    );
  }

  @override
  Future<List<TrainingPlan>> getHistory({String? weekStart}) async => const [];

  @override
  Future<TrainingPlan> getPlan(String id) async =>
      (await getActive(weekStart: futureWeek))!;
}

class _NutritionWeekAdapter implements HttpClientAdapter {
  _NutritionWeekAdapter(this.futureWeek);
  final String futureWeek;
  final List<String?> requestedWeeks = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ResponseBody jsonResp(Object? data) => ResponseBody.fromString(
          jsonEncode({'data': data}),
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
    if (options.path == '/meal-plans/me') {
      final w = options.queryParameters['weekStart']?.toString();
      requestedWeeks.add(w);
      return jsonResp([
        {
          'id': 'guide-future-402',
          'title': 'Thực đơn tuần tương lai E2',
          'notes': 'Uống đủ 2L nước',
          'status': 'ACTIVE',
          'version': 1,
          'weekStart': w ?? futureWeek,
          'items': [
            {
              'day': 1,
              'meal': 'BREAKFAST',
              'foodId': 'food-1',
              'foodName': 'Yến mạch',
              'grams': 80,
              'kcalPer100g': 389,
            },
          ],
        },
      ]);
    }
    if (options.path == '/coaching/relationships/me/current') {
      return jsonResp(null);
    }
    return jsonResp(null);
  }

  @override
  void close({bool force = false}) {}
}

class _PhaseENotificationsAdapter implements HttpClientAdapter {
  _PhaseENotificationsAdapter({List<Map<String, dynamic>>? seedItems})
      : _items = seedItems ??
            [
              {
                'id': '100',
                'kind': 'BOOKED',
                'category': 'COACH',
                'readAt': null,
              },
            ];

  final List<Map<String, dynamic>> _items;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ResponseBody jsonResp(Object? data) => ResponseBody.fromString(
          jsonEncode({'data': data}),
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
    if (options.path == '/notifications') return jsonResp(_items);
    if (options.path == '/notifications/unread-count') return jsonResp({'unreadCount': 1});
    if (options.path == '/notifications/preferences') {
      return jsonResp(NotificationPreferences.defaults.toJson());
    }
    if (options.path == '/notifications/device-tokens') return jsonResp({'ok': true});
    if (options.method == 'PATCH' && options.path.endsWith('/read')) {
      return jsonResp({'id': options.path.split('/')[2], 'readAt': '2026-12-17T12:00:00Z'});
    }
    return jsonResp(null);
  }

  @override
  void close({bool force = false}) {}
}
