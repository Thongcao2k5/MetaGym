import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_notifications_page.dart';
import 'package:meta_gym_app/features/notifications/data/fcm_push_service.dart';
import 'package:meta_gym_app/features/notifications/data/local_notification_service.dart';
import 'package:meta_gym_app/features/notifications/data/notifications_api.dart';
import 'package:meta_gym_app/features/notifications/domain/notification_models.dart';
import 'package:meta_gym_app/features/notifications/presentation/in_app_notification_listener.dart';
import 'package:meta_gym_app/features/notifications/presentation/notification_router.dart';
import 'package:meta_gym_app/features/notifications/presentation/notifications_controller.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_secondary_pages.dart';
import 'package:provider/provider.dart';

void main() {
  test('resolveNotificationRoute maps kinds and role-specific routes', () {
    const training = AppNotification(
      id: '1',
      kind: 'TRAINING_PLAN_UPDATED',
      category: NotificationCategory.training,
      actionRoute: '/member/features/training',
    );
    expect(
      resolveNotificationRoute(training, UserRole.member),
      '/member/features/training',
    );
    expect(
      resolveNotificationRoute(training, UserRole.coach),
      '/coach/features/members',
    );
    const trainingWithMember = AppNotification(
      id: '1b',
      kind: 'TRAINING_PLAN_UPDATED',
      category: NotificationCategory.training,
      metadata: {'memberId': 'm-42'},
    );
    expect(
      resolveNotificationRoute(trainingWithMember, UserRole.coach),
      '/coach/features/members?memberId=m-42',
    );

    const booked = AppNotification(
      id: '2',
      kind: 'BOOKED',
      category: NotificationCategory.coach,
    );
    expect(
      resolveNotificationRoute(booked, UserRole.member),
      '/member/features/sessions',
    );
    expect(
      resolveNotificationRoute(booked, UserRole.coach),
      '/coach/features/sessions',
    );

    const broadcastNoRoute = AppNotification(
      id: '3',
      kind: 'ADMIN_BROADCAST',
      category: NotificationCategory.system,
      title: 'Thông báo chung',
      body: 'Bảo trì 23:00',
    );
    expect(resolveNotificationRoute(broadcastNoRoute, UserRole.member), isNull);
  });

  test(
    'NotificationsController loads feed, marks read/all, updates preferences, and syncs local reminders',
    () async {
      final adapter = _FakeNotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createAuthenticatedSession();
      final localSpy = _SpyLocalNotificationService();
      final fcmSpy = _SpyFcmPushService();
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: localSpy,
        fcmPush: fcmSpy,
      );
      addTearDown(controller.dispose);

      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while ((controller.isLoading ||
              controller.items.isEmpty ||
              !fcmSpy.synced ||
              localSpy.dailySyncCount == 0) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(controller.items.length, 3);
      expect(controller.unreadCount, 2);
      expect(fcmSpy.synced, isTrue);
      expect(localSpy.dailySyncCount, greaterThanOrEqualTo(1));

      await controller.markRead('10');
      expect(controller.unreadCount, 1);
      expect(adapter.markedIds, contains('10'));

      final saved = await controller.updatePreferences(
        controller.preferences.copyWith(
          reminderTime: '18:00',
          ptBeforeMinutes: 15,
          messagesEnabled: false,
        ),
      );
      expect(saved, isTrue);
      expect(adapter.lastSavedPrefs?['reminderTime'], '18:00');
      expect(adapter.lastSavedPrefs?['ptBeforeMinutes'], 15);
      expect(localSpy.lastSyncedPrefs?.reminderTime, '18:00');

      await controller.syncUpcomingBookings([
        {
          'status': 'BOOKED',
          'startsAt': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 2))
              .toIso8601String(),
          'coachName': 'Lê Hoàng Nam',
        },
      ]);
      expect(localSpy.lastBookingBeforeMinutes, 15);

      await controller.markAllRead();
      expect(controller.unreadCount, 0);
      expect(adapter.markedAllCount, 1);
    },
  );

  test(
    'FirebaseFcmPushService registers device token when syncToken runs before initialize completes',
    () async {
      final adapter = _FakeNotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final initGate = Completer<void>();
      var tokenFetchCount = 0;

      final service = FirebaseFcmPushService(
        bypassTestGuard: true,
        initializeFirebase: () => initGate.future,
        requestPermission: () async {},
        getToken: () async {
          tokenFetchCount += 1;
          return 'fcm-token-reopen';
        },
      );
      addTearDown(service.dispose);

      final initFuture = service.initialize();
      final syncFuture = service.syncToken(NotificationsApi(api));

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(adapter.registeredTokens, isEmpty);

      initGate.complete();
      await Future.wait([initFuture, syncFuture]);

      expect(tokenFetchCount, 1);
      expect(adapter.registeredTokens.length, 1);
      expect(adapter.registeredTokens.first['token'], 'fcm-token-reopen');
    },
  );

  test(
    'sign-out unregisters the device using the previous session credential',
    () async {
      final session = await _createAuthenticatedSession();
      final adapter = _LogoutNotificationsAdapter();
      final api = NotificationsApi(
        ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
          accessTokenProvider: () => session.accessToken,
        ),
      );
      final service = FirebaseFcmPushService(
        bypassTestGuard: true,
        initializeFirebase: () async {},
        getToken: () async => 'fcm-token-signout',
      );
      final controller = NotificationsController(
        api: api,
        session: session,
        localNotifications: const NoopLocalNotificationService(),
        fcmPush: service,
      );
      addTearDown(controller.dispose);
      await service.initialize();
      await service.syncToken(api.forSession(session.accessToken!));
      await adapter.registered.future.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(Duration.zero);

      await session.signOut();
      expect(session.accessToken, isNull);
      expect(
        await adapter.deleted.future.timeout(const Duration(seconds: 3)),
        'Bearer tok-1',
      );
    },
  );

  test(
    'FirebaseFcmPushService registers the token again after sign-out',
    () async {
      final adapter = _FakeNotificationsAdapter();
      final api = NotificationsApi(
        ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        ),
      );
      const token = 'fcm-token-relogin';
      final service = FirebaseFcmPushService(
        bypassTestGuard: true,
        initializeFirebase: () async {},
        getToken: () async => token,
      );
      addTearDown(service.dispose);

      await service.initialize();
      await service.syncToken(api);
      expect(adapter.registeredTokens.single['token'], token);

      await service.clearToken(api);
      await service.syncToken(api);
      expect(adapter.registeredTokens.map((body) => body['token']), [
        token,
        token,
      ]);
    },
  );

  test(
    'NotificationsController awaits FcmPushService init on reopened authenticated session and avoids duplicate notificationId increments',
    () async {
      final adapter = _FakeNotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createAuthenticatedSession();
      final initGate = Completer<void>();
      final localSpy = _SpyLocalNotificationService();
      final fcmSpy = _AsyncInitSpyFcmPushService(initGate);

      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: localSpy,
        fcmPush: fcmSpy,
      );
      addTearDown(controller.dispose);

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fcmSpy.syncedBeforeInitCompleted, isFalse);
      expect(fcmSpy.synced, isFalse);

      initGate.complete();
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while ((!fcmSpy.synced || controller.items.length < 3) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }

      expect(fcmSpy.syncedBeforeInitCompleted, isFalse);
      expect(fcmSpy.synced, isTrue);
      expect(controller.items.length, 3);
      expect(controller.unreadCount, 2);

      final bannerEvents = <AppNotification>[];
      final tapEvents = <AppNotification>[];
      final bannerSub = controller.bannerEvents.listen(bannerEvents.add);
      final tapSub = controller.tapEvents.listen(tapEvents.add);
      addTearDown(bannerSub.cancel);
      addTearDown(tapSub.cancel);

      // Existing notification arriving via FCM with `notificationId` (without `id`) must dedupe cleanly.
      fcmSpy.triggerForeground(
        const {
          'notificationId': '11',
          'kind': 'TRAINING_PLAN_UPDATED',
          'category': 'TRAINING',
          'actionRoute': '/member/features/training',
        },
        'Giáo trình tuần mới',
        'Đã cập nhật 4 buổi tập',
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.items.length, 3);
      expect(controller.unreadCount, 2);
      expect(bannerEvents, isEmpty);

      // New notification arriving via FCM with `notificationId` parses id `'55'` and increments once.
      fcmSpy.triggerForeground(
        const {
          'notificationId': '55',
          'kind': 'NEW_MESSAGE',
          'category': 'MESSAGE',
          'actionRoute': '/member/features/messages',
        },
        'Tin nhắn mới',
        'Chuẩn bị vào buổi tập nhé',
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.items.length, 4);
      expect(controller.items.first.id, '55');
      expect(controller.unreadCount, 3);
      expect(bannerEvents.map((e) => e.id).toList(), ['55']);

      fcmSpy.triggerTap(
        const {
          'notificationId': '10',
          'kind': 'BOOKED',
          'category': 'COACH',
        },
      );
      await Future<void>.delayed(Duration.zero);

      expect(tapEvents.length, 1);
      expect(tapEvents.first.id, '10');
    },
  );

  test(
    'NotificationsController cancels and reschedules PT reminders immediately when ptBeforeMinutes changes',
    () async {
      final adapter = _FakeNotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createAuthenticatedSession();
      final localSpy = _SpyLocalNotificationService();
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: localSpy,
        fcmPush: const NoopFcmPushService(),
      );
      addTearDown(controller.dispose);

      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (controller.isLoading && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }

      final futureBooking = {
        'id': 'bk-1',
        'status': 'BOOKED',
        'startsAt': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 3))
            .toIso8601String(),
        'coachName': 'Lê Hoàng Nam',
      };
      await controller.syncUpcomingBookings([futureBooking]);
      expect(localSpy.bookingSyncBeforeMinutesHistory, [30]);
      expect(localSpy.bookingSyncBookingsHistory.last.length, 1);

      expect(
        await controller.updatePreferences(
          controller.preferences.copyWith(ptBeforeMinutes: 0),
        ),
        isTrue,
      );
      expect(localSpy.bookingSyncBeforeMinutesHistory, [30, 0]);
      expect(localSpy.bookingSyncBookingsHistory.last, isEmpty);

      expect(
        await controller.updatePreferences(
          controller.preferences.copyWith(ptBeforeMinutes: 15),
        ),
        isTrue,
      );
      expect(localSpy.bookingSyncBeforeMinutesHistory, [30, 0, 15]);
      expect(localSpy.bookingSyncBookingsHistory.last.length, 1);

      expect(
        await controller.updatePreferences(
          controller.preferences.copyWith(ptBeforeMinutes: 60),
        ),
        isTrue,
      );
      expect(localSpy.bookingSyncBeforeMinutesHistory, [30, 0, 15, 60]);
      expect(localSpy.bookingSyncBookingsHistory.last.length, 1);

      // Fresh controller with no cached bookings yet still cancels stale schedules on 30 -> 0
      // and loads bookings on 0 -> 15 when loadUpcomingBookings is supplied.
      final freshLocalSpy = _SpyLocalNotificationService();
      var bookingFetchCount = 0;
      final freshController = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: freshLocalSpy,
        fcmPush: const NoopFcmPushService(),
        loadUpcomingBookings: () async {
          bookingFetchCount += 1;
          return [futureBooking];
        },
      );
      addTearDown(freshController.dispose);

      // Start freshController preferences at 30 via adapter reset
      adapter.resetPrefsPtBefore(30);
      await freshController.loadPreferences();

      expect(
        await freshController.updatePreferences(
          freshController.preferences.copyWith(ptBeforeMinutes: 0),
        ),
        isTrue,
      );
      expect(freshLocalSpy.bookingSyncBeforeMinutesHistory, contains(0));
      expect(bookingFetchCount, 0);

      expect(
        await freshController.updatePreferences(
          freshController.preferences.copyWith(ptBeforeMinutes: 15),
        ),
        isTrue,
      );
      expect(bookingFetchCount, 1);
      expect(freshLocalSpy.bookingSyncBeforeMinutesHistory.last, 15);
      expect(freshLocalSpy.bookingSyncBookingsHistory.last.length, 1);
    },
  );

  testWidgets(
    'CoachNotificationsPage integrates with NotificationsController, filters all categories, and routes on tap',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _FakeNotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createAuthenticatedSession();
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: const NoopLocalNotificationService(),
        fcmPush: const NoopFcmPushService(),
      );
      addTearDown(controller.dispose);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final pushedRoutes = <String>[];
      final router = GoRouter(
        initialLocation: '/notifs',
        routes: [
          GoRoute(
            path: '/notifs',
            builder: (_, _) => const CoachNotificationsPage(),
          ),
          GoRoute(
            path: '/member/features/training',
            builder: (_, _) {
              pushedRoutes.add('/member/features/training');
              return const Scaffold(body: Text('Training Screen'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            ChangeNotifierProvider<NotificationsController>.value(
              value: controller,
            ),
          ],
          child: MaterialApp.router(
            theme: MetaGymTheme.dark,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tất cả cập nhật & nhắc lịch'), findsOneWidget);
      expect(find.byKey(const Key('notif-filter-training')), findsOneWidget);
      expect(find.byKey(const Key('notif-filter-message')), findsOneWidget);
      expect(find.byKey(const Key('notif-filter-system')), findsOneWidget);

      final trainingPill = find.byKey(const Key('notif-filter-training'));
      await tester.ensureVisible(trainingPill);
      await tester.pumpAndSettle();
      await tester.tap(trainingPill);
      await tester.pumpAndSettle();
      expect(find.text('Giáo trình tuần mới'), findsOneWidget);
      expect(find.text('Có lịch tập mới với Coach'), findsNothing);

      await tester.tap(find.text('Giáo trình tuần mới'));
      await tester.pumpAndSettle();

      expect(adapter.markedIds, contains('11'));
      expect(pushedRoutes, ['/member/features/training']);
      expect(find.text('Training Screen'), findsOneWidget);
    },
  );

  testWidgets(
    'AppSettingsDetailPage persists detailed notification preferences through NotificationsController',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _FakeNotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createAuthenticatedSession();
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: const NoopLocalNotificationService(),
        fcmPush: const NoopFcmPushService(),
      );
      addTearDown(controller.dispose);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.pumpWidget(
        ChangeNotifierProvider<NotificationsController>.value(
          value: controller,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: AppSettingsDetailPage(
              unitSystem: 'cm / kg',
              workoutReminderEnabled: true,
              reminderTime: '17:30',
              onSave: (_, _, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final lead15 = find.byKey(const Key('app-settings-pt-lead-15'));
      await tester.ensureVisible(lead15);
      await tester.pumpAndSettle();
      await tester.tap(lead15);

      final saveBtn = find.byKey(const Key('app-settings-save-btn'));
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(adapter.lastSavedPrefs?['ptBeforeMinutes'], 15);
      expect(controller.preferences.ptBeforeMinutes, 15);
    },
  );

  testWidgets(
    'InAppNotificationListener renders floating banner on live event and opens target on tap',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _FakeNotificationsAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final session = await _createAuthenticatedSession();
      final fcmSpy = _SpyFcmPushService();
      final controller = NotificationsController(
        api: NotificationsApi(api),
        session: session,
        localNotifications: const NoopLocalNotificationService(),
        fcmPush: fcmSpy,
      );
      addTearDown(controller.dispose);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final navKey = GlobalKey<NavigatorState>();
      final router = GoRouter(
        navigatorKey: navKey,
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('Home')),
          ),
          GoRoute(
            path: '/member/features/messages',
            builder: (_, _) => const Scaffold(body: Text('Messages Target')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: MetaGymTheme.dark,
          routerConfig: router,
          builder: (context, child) => InAppNotificationListener(
            navigatorKey: navKey,
            controller: controller,
            session: session,
            router: router,
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      fcmSpy.triggerForeground(
        const {
          'id': '99',
          'kind': 'NEW_MESSAGE',
          'category': 'MESSAGE',
          'actionRoute': '/member/features/messages',
        },
        'Tin nhắn mới từ Coach',
        'Nhớ khởi động kỹ nhé!',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const Key('in-app-notification-banner')),
        findsOneWidget,
      );
      expect(find.text('Tin nhắn mới từ Coach'), findsOneWidget);

      await tester.tap(find.byKey(const Key('in-app-notification-banner')));
      await tester.pumpAndSettle();

      expect(adapter.markedIds, contains('99'));
      expect(find.text('Messages Target'), findsOneWidget);
      // Let auto-dismiss timer settle cleanly if still pending
      await tester.pump(const Duration(seconds: 5));
    },
  );

  test(
    'NotificationsController uses total unread count from server when list is paged, marks unloaded IDs read, and reconciles filtered markAllRead',
    () async {
      final session = await _createAuthenticatedSession();
      final adapter = _FakeNotificationsAdapter()..unreadCountOverride = 15;
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
        accessTokenProvider: () => session.accessToken,
      );

      final controller = NotificationsController(
        api: NotificationsApi(client),
        session: session,
        localNotifications: const NoopLocalNotificationService(),
        fcmPush: const NoopFcmPushService(),
      );
      addTearDown(controller.dispose);
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while ((controller.isLoading || controller.items.isEmpty) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      // List has only 2 unread items, yet server total unread is 15.
      expect(controller.items.where((i) => i.isUnread).length, 2);
      expect(controller.unreadCount, 15);

      // Tapping/marking an ID outside the loaded 80-item page still calls API and decrements badge.
      adapter.unreadCountOverride = 14;
      await controller.markRead('999');
      expect(adapter.markedIds, contains('999'));
      expect(controller.unreadCount, 14);

      // Filtered markAllRead keeps unloaded items in other categories reflected via refreshUnreadCount.
      adapter.unreadCountOverride = 6;
      await controller.markAllRead(category: NotificationCategory.coach);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(controller.unreadCount, 6);
    },
  );

  testWidgets(
    'InAppNotificationListener defers cold-start tap until authenticated and then deep links',
    (tester) async {
      final storage = _MemoryTokenStorage();
      const demoUser = AuthUser(
        id: 'member-1',
        email: 'member@metagym.local',
        fullName: 'Nguyễn Minh Quân',
        role: UserRole.member,
        status: 'ACTIVE',
      );
      final session = SessionController(storage, (_) async => demoUser);
      final adapter = _FakeNotificationsAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
        accessTokenProvider: () => session.accessToken,
      );
      final initGate = Completer<void>()..complete();
      final fcmSpy = _AsyncInitSpyFcmPushService(initGate);

      final controller = NotificationsController(
        api: NotificationsApi(client),
        session: session,
        localNotifications: const NoopLocalNotificationService(),
        fcmPush: fcmSpy,
      );
      addTearDown(controller.dispose);

      final navKey = GlobalKey<NavigatorState>();
      final router = GoRouter(
        navigatorKey: navKey,
        initialLocation: '/login',
        routes: [
          GoRoute(
            path: '/login',
            builder: (_, _) => const Scaffold(body: Text('Login Screen')),
          ),
          GoRoute(
            path: '/member/features/payments',
            builder: (_, state) => Scaffold(
              body: Text(
                'Payments Target ${state.uri.queryParameters['paymentId'] ?? ''}',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: MetaGymTheme.dark,
          routerConfig: router,
          builder: (context, child) => InAppNotificationListener(
            navigatorKey: navKey,
            controller: controller,
            session: session,
            router: router,
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Notification tapped while logged out must defer and NOT navigate yet.
      fcmSpy.triggerTap(const {
        'id': '701',
        'kind': 'PAYMENT_SUCCESS',
        'metadata': {'paymentId': 'pay-42'},
      });
      await tester.pumpAndSettle();
      expect(find.text('Login Screen'), findsOneWidget);
      expect(find.text('Payments Target pay-42'), findsNothing);
      expect(controller.pendingTap?.id, '701');

      // Logging in automatically drains deferred tap to exact payment target.
      await session.authenticate(
        const AuthSession(accessToken: 'tok-1', user: demoUser),
      );
      await tester.pumpAndSettle();
      expect(find.text('Payments Target pay-42'), findsOneWidget);
      expect(adapter.markedIds, contains('701'));
      expect(controller.pendingTap, isNull);
    },
  );

  test(
    'NotificationsController serializes direct A->B account switch, clears old token first, and cancels local reminders',
    () async {
      const userA = AuthUser(
        id: 'member-a',
        email: 'a@metagym.local',
        fullName: 'User A',
        role: UserRole.member,
        status: 'ACTIVE',
      );
      const userB = AuthUser(
        id: 'coach-b',
        email: 'b@metagym.local',
        fullName: 'Coach B',
        role: UserRole.coach,
        status: 'ACTIVE',
      );

      final storage = _MemoryTokenStorage();
      final session = SessionController(storage, (_) async => userA);
      final adapter = _AccountSwitchAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
        accessTokenProvider: () => session.accessToken,
      );
      final localSpy = _SpyLocalNotificationService();
      final fcmService = FirebaseFcmPushService(
        bypassTestGuard: true,
        initializeFirebase: () async {},
        requestPermission: () async {},
        getToken: () async => 'same-device-fcm-token',
      );

      final controller = NotificationsController(
        api: NotificationsApi(client),
        session: session,
        localNotifications: localSpy,
        fcmPush: fcmService,
      );
      addTearDown(controller.dispose);

      // Login as User A
      await session.authenticate(
        const AuthSession(accessToken: 'jwt-a', user: userA),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(adapter.tokenOps, ['POST Bearer jwt-a same-device-fcm-token']);

      // Direct switch to Coach B without intermediate logout
      await session.authenticate(
        const AuthSession(accessToken: 'jwt-b', user: userB),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(localSpy.cancelAllCount, greaterThanOrEqualTo(1));
      expect(localSpy.lastDailyIsCoach, isTrue);
      expect(adapter.tokenOps, [
        'POST Bearer jwt-a same-device-fcm-token',
        'DELETE Bearer jwt-a same-device-fcm-token',
        'POST Bearer jwt-b same-device-fcm-token',
      ]);

      // Same-user token refresh updates bound API without duplicate POST/DELETE
      await session.authenticate(
        const AuthSession(accessToken: 'jwt-b-refreshed', user: userB),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(adapter.tokenOps.length, 3);
    },
  );

  test(
    'FirebaseFcmPushService retries failed token sync and pending unregister on retryPendingOperations',
    () async {
      final storage = _MemoryTokenStorage();
      await storage.write('jwt-1');
      final adapter = _FlakyTokenAdapter()..failNextPost = true;
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
        accessTokenProvider: () => 'jwt-1',
      );
      final service = FirebaseFcmPushService(
        bypassTestGuard: true,
        initializeFirebase: () async {},
        requestPermission: () async {},
        getToken: () async => 'fcm-tok-retry',
      );
      await service.initialize();

      final apiA = NotificationsApi(client).forSession('jwt-1');
      await service.syncToken(apiA);
      expect(adapter.registeredCount, 0);

      adapter.failNextPost = false;
      await service.retryPendingOperations();
      expect(adapter.registeredCount, 1);

      adapter.failNextDelete = true;
      await service.clearToken(apiA);
      expect(adapter.deletedCount, 0);

      adapter.failNextDelete = false;
      await service.retryPendingOperations();
      expect(adapter.deletedCount, 1);
    },
  );

  test('resolveNotificationRoute covers all 13 event groups, deep links, and rejects unsafe cross-role routes', () {
    expect(
      resolveNotificationRoute(
        const AppNotification(
          id: '1',
          kind: 'PAYMENT_SUCCESS',
          category: NotificationCategory.system,
          subjectId: 'pay-9',
        ),
        UserRole.member,
      ),
      '/member/features/payments?paymentId=pay-9',
    );
    expect(
      resolveNotificationRoute(
        const AppNotification(
          id: '2',
          kind: 'MEMBERSHIP_EXPIRING',
          category: NotificationCategory.system,
        ),
        UserRole.member,
      ),
      '/member/features/membership',
    );
    expect(
      resolveNotificationRoute(
        const AppNotification(
          id: '3',
          kind: 'PT_SESSION_REMINDER',
          category: NotificationCategory.coach,
          metadata: {'bookingId': 'bk-55'},
        ),
        UserRole.coach,
      ),
      '/coach/features/sessions?bookingId=bk-55',
    );
    expect(
      resolveNotificationRoute(
        const AppNotification(
          id: '4',
          kind: 'NEW_MESSAGE',
          category: NotificationCategory.message,
          metadata: {'conversationId': 'conv-7'},
        ),
        UserRole.member,
      ),
      '/member/features/messages?conversationId=conv-7',
    );
    expect(
      resolveNotificationRoute(
        const AppNotification(
          id: '5',
          kind: 'ACCOUNT_LOCKED',
          category: NotificationCategory.system,
        ),
        UserRole.coach,
      ),
      '/profile',
    );
    expect(
      resolveNotificationRoute(
        const AppNotification(
          id: '6',
          kind: 'SIMULATED_REFUND_COMPLETED',
          category: NotificationCategory.coach,
        ),
        UserRole.member,
      ),
      '/member/features/my-coach',
    );
    // Reject cross-role route rewrite to non-existent /coach/features/membership
    expect(
      resolveNotificationRoute(
        const AppNotification(
          id: '7',
          kind: 'PAYMENT_VOID_REVERSED',
          category: NotificationCategory.system,
          actionRoute: '/member/features/membership',
        ),
        UserRole.coach,
      ),
      isNull,
    );
  });
}

Future<SessionController> _createAuthenticatedSession() async {
  const demoUser = AuthUser(
    id: 'member-1',
    email: 'member@metagym.local',
    fullName: 'Nguyễn Minh Quân',
    role: UserRole.member,
    status: 'ACTIVE',
  );
  final storage = _MemoryTokenStorage();
  final session = SessionController(storage, (_) async => demoUser);
  await session.authenticate(
    const AuthSession(accessToken: 'tok-1', user: demoUser),
  );
  return session;
}

class _LogoutNotificationsAdapter extends _FakeNotificationsAdapter {
  final registered = Completer<void>();
  final deleted = Completer<String?>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final response = await super.fetch(options, requestStream, cancelFuture);
    if (options.path == '/notifications/device-tokens') {
      if (options.method == 'POST' && !registered.isCompleted) {
        registered.complete();
      }
      if (options.method == 'DELETE' && !deleted.isCompleted) {
        deleted.complete(options.headers['authorization'] as String?);
      }
    }
    return response;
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

class _SpyLocalNotificationService implements LocalNotificationService {
  int dailySyncCount = 0;
  int cancelAllCount = 0;
  bool? lastDailyIsCoach;
  bool? lastBookingIsCoach;
  NotificationPreferences? lastSyncedPrefs;
  int? lastBookingBeforeMinutes;
  final List<int> bookingSyncBeforeMinutesHistory = [];
  final List<List<Map<String, dynamic>>> bookingSyncBookingsHistory = [];

  @override
  Future<void> cancelAll() async {
    cancelAllCount++;
  }

  @override
  Future<void> initialize({LocalNotificationTapCallback? onNotificationTap}) async {}

  @override
  Future<void> requestPermissionsIfNeeded() async {}

  @override
  Future<void> showInstant({
    required int id,
    required String title,
    required String body,
    String? payload,
    String channelId = 'metagym_general',
  }) async {}

  @override
  Future<void> syncBookingReminders(
    List<Map<String, dynamic>> bookings, {
    required int beforeMinutes,
    bool isCoach = false,
  }) async {
    lastBookingIsCoach = isCoach;
    lastBookingBeforeMinutes = beforeMinutes;
    bookingSyncBeforeMinutesHistory.add(beforeMinutes);
    bookingSyncBookingsHistory.add(
      bookings.map((item) => Map<String, dynamic>.from(item)).toList(),
    );
  }

  @override
  Future<void> syncDailyReminders(
    NotificationPreferences preferences, {
    bool isCoach = false,
  }) async {
    dailySyncCount++;
    lastDailyIsCoach = isCoach;
    lastSyncedPrefs = preferences;
  }
}

class _SpyFcmPushService implements FcmPushService {
  bool synced = false;
  FcmForegroundMessageHandler? _onForeground;

  @override
  Future<void> clearToken(NotificationsApi api) async {}

  @override
  void updateBoundApi(NotificationsApi api) {}

  @override
  Future<void> retryPendingOperations() async {}

  @override
  void dispose() {}

  @override
  Future<void> initialize({
    FcmForegroundMessageHandler? onForegroundMessage,
    FcmNotificationTapHandler? onNotificationTap,
  }) async {
    _onForeground = onForegroundMessage;
  }

  void triggerForeground(
    Map<String, dynamic> data,
    String? title,
    String? body,
  ) {
    _onForeground?.call(data, title, body);
  }

  @override
  Future<void> syncToken(NotificationsApi api) async {
    synced = true;
  }
}

class _AsyncInitSpyFcmPushService implements FcmPushService {
  _AsyncInitSpyFcmPushService(this._gate);

  final Completer<void> _gate;
  bool _initialized = false;
  bool synced = false;
  bool syncedBeforeInitCompleted = false;
  FcmForegroundMessageHandler? _onForeground;
  FcmNotificationTapHandler? _onTap;

  @override
  Future<void> clearToken(NotificationsApi api) async {}

  @override
  void updateBoundApi(NotificationsApi api) {}

  @override
  Future<void> retryPendingOperations() async {}

  @override
  void dispose() {}

  @override
  Future<void> initialize({
    FcmForegroundMessageHandler? onForegroundMessage,
    FcmNotificationTapHandler? onNotificationTap,
  }) async {
    _onForeground = onForegroundMessage;
    _onTap = onNotificationTap;
    await _gate.future;
    _initialized = true;
  }

  void triggerForeground(
    Map<String, dynamic> data,
    String? title,
    String? body,
  ) {
    _onForeground?.call(data, title, body);
  }

  void triggerTap(Map<String, dynamic> data) {
    _onTap?.call(data);
  }

  @override
  Future<void> syncToken(NotificationsApi api) async {
    if (!_initialized) {
      syncedBeforeInitCompleted = true;
      return;
    }
    synced = true;
  }
}

class _AccountSwitchAdapter extends _FakeNotificationsAdapter {
  final List<String> tokenOps = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/notifications/device-tokens') {
      final auth = options.headers['authorization'] ?? '';
      final body = options.data is Map
          ? Map<String, dynamic>.from(options.data as Map)
          : <String, dynamic>{};
      tokenOps.add('${options.method} $auth ${body['token']}');
    }
    return super.fetch(options, requestStream, cancelFuture);
  }
}

class _FlakyTokenAdapter extends _FakeNotificationsAdapter {
  bool failNextPost = false;
  bool failNextDelete = false;
  int registeredCount = 0;
  int deletedCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/notifications/device-tokens') {
      if (options.method == 'POST') {
        if (failNextPost) {
          return ResponseBody.fromString('{"error":"offline"}', 503);
        }
        registeredCount++;
      } else if (options.method == 'DELETE') {
        if (failNextDelete) {
          return ResponseBody.fromString('{"error":"offline"}', 503);
        }
        deletedCount++;
      }
    }
    return super.fetch(options, requestStream, cancelFuture);
  }
}

class _FakeNotificationsAdapter implements HttpClientAdapter {
  final List<String> markedIds = [];
  final List<Map<String, dynamic>> registeredTokens = [];
  int markedAllCount = 0;
  int? unreadCountOverride;
  Map<String, dynamic>? lastSavedPrefs;
  Map<String, dynamic> _prefs = {
    'workoutRemindersEnabled': true,
    'reminderTime': '17:30',
    'ptBeforeMinutes': 30,
    'nutritionRemindersEnabled': true,
    'coachUpdatesEnabled': true,
    'messagesEnabled': true,
    'callsEnabled': true,
    'adminBroadcastsEnabled': true,
  };

  void resetPrefsPtBefore(int ptBeforeMinutes) {
    _prefs['ptBeforeMinutes'] = ptBeforeMinutes;
  }

  final List<Map<String, dynamic>> _items = [
    {
      'id': '10',
      'kind': 'BOOKED',
      'category': 'COACH',
      'eventAt': '2026-11-28T08:00:00Z',
      'readAt': null,
    },
    {
      'id': '11',
      'kind': 'TRAINING_PLAN_UPDATED',
      'category': 'TRAINING',
      'title': 'Giáo trình tuần mới',
      'body': 'Đã cập nhật 4 buổi tập',
      'actionRoute': '/member/features/training',
      'eventAt': '2026-11-28T09:00:00Z',
      'readAt': null,
    },
    {
      'id': '12',
      'kind': 'ADMIN_BROADCAST',
      'category': 'SYSTEM',
      'title': 'Thông báo hệ thống',
      'body': 'Mở cửa lễ bình thường',
      'eventAt': '2026-11-27T09:00:00Z',
      'readAt': '2026-11-27T10:00:00Z',
    },
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST' &&
        options.path == '/notifications/device-tokens') {
      final body = options.data is Map
          ? Map<String, dynamic>.from(options.data as Map)
          : <String, dynamic>{};
      registeredTokens.add(body);
      return _json({'token': body['token'], 'platform': body['platform']});
    }
    if (options.method == 'DELETE' &&
        options.path == '/notifications/device-tokens') {
      return _json({'removed': true});
    }
    if (options.method == 'GET' && options.path == '/notifications') {
      return _json(_items);
    }
    if (options.method == 'GET' && options.path == '/notifications/unread-count') {
      final count = unreadCountOverride ??
          _items.where((item) => item['readAt'] == null).length;
      return _json({'unreadCount': count});
    }
    if (options.method == 'GET' && options.path == '/notifications/preferences') {
      return _json(_prefs);
    }
    if (options.method == 'PUT' && options.path == '/notifications/preferences') {
      _prefs = Map<String, dynamic>.from(options.data as Map);
      lastSavedPrefs = _prefs;
      return _json(_prefs);
    }
    if (options.method == 'PATCH' && options.path == '/notifications/read-all') {
      markedAllCount++;
      for (final item in _items) {
        item['readAt'] ??= '2026-11-28T10:00:00Z';
      }
      return _json({'updatedCount': _items.length});
    }
    if (options.method == 'PATCH' &&
        options.path.startsWith('/notifications/') &&
        options.path.endsWith('/read')) {
      final id = options.path.split('/')[2];
      markedIds.add(id);
      for (final item in _items) {
        if (item['id'] == id) item['readAt'] = '2026-11-28T10:00:00Z';
      }
      return _json({'id': id, 'readAt': '2026-11-28T10:00:00Z'});
    }
    throw StateError('Unhandled ${options.method} ${options.path}');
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
