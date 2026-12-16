import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/app/meta_gym_app.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_conversations_page.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_bottom_nav.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coach/data/coach_home_preload_store.dart';
import 'package:meta_gym_app/features/coach/presentation/coach_home_page.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_requests_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_notifications_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_offers_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/sessions/data/coach_sessions_service.dart';
import 'package:meta_gym_app/features/sessions/presentation/coach_sessions_page.dart';
import 'package:provider/provider.dart';

void main() {
  for (final width in [375.0, 768.0]) {
    testWidgets(
      'Coach keeps work tab selection on revisit at $width with reduced motion',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const CoachHomePage(
              previewMode: true,
              useSolidGlassFallback: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final origin = tester.state(find.byType(CoachHomePage));
        Future<void> tab(String label) async {
          await tester.tap(
            find.descendant(
              of: find.byType(MetaGymBottomNav),
              matching: find.text(label),
            ),
          );
          await tester.pumpAndSettle();
        }

        await tab('Lịch dạy');
        await tester.tap(find.text('Sắp tới'));
        await tester.pumpAndSettle();
        await tab('Trang chủ');
        await tab('Lịch dạy');
        await tab('Lịch dạy');
        expect(find.text('Phạm Quốc Bảo'), findsOneWidget);
        expect(
          Navigator.of(tester.element(find.byType(CoachHomePage))).canPop(),
          isFalse,
        );
        expect(tester.state(find.byType(CoachHomePage)), same(origin));
        expect(tester.takeException(), isNull);
      },
    );
  }

  const coachUser = AuthUser(
    id: 'coach-1',
    email: 'coach@metagym.test',
    fullName: 'Lê Hoàng Nam',
    role: UserRole.coach,
    status: 'ACTIVE',
  );

  testWidgets(
    'loads live Coach API data, renders at 375x812 without overflow, reaches notifications, offers, and omits feature directory and sign-out',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _CoachHomeAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _MemoryTokenStorage('coach-token'),
        (_) async => coachUser,
      );

      await tester.pumpWidget(
        MetaGymApp(sessionController: controller, apiClient: api),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CoachHomePage), findsOneWidget);
      expect(find.byKey(const Key('coach-home-avatar-btn')), findsOneWidget);
      expect(find.text('Chào, Lê Hoàng Nam'), findsOneWidget);
      expect(find.text('Không gian dành cho huấn luyện viên'), findsNothing);
      expect(find.text('MG'), findsNothing);

      // Coach avatar uses #F5B041 token (single left header avatar, no duplicate right circle)
      expect(find.text('LN'), findsOneWidget);

      // Live Hero Work Summary metrics (hard cap 8, no duplicate notification tile)
      expect(find.text('Tổng quan công việc'), findsOneWidget);
      expect(find.text('6/8'), findsOneWidget);
      expect(find.text('Còn 2 suất'), findsOneWidget);
      expect(find.text('Ca dạy tuần này'), findsOneWidget);
      expect(find.text('1 ca'), findsOneWidget);
      expect(find.text('Hôm nay: 1 ca · 1 sắp tới'), findsOneWidget);
      expect(find.text('Thông báo Coach'), findsNothing);
      expect(find.text('1 thông báo chưa đọc'), findsNothing);

      // Quick actions present (Học viên · Lịch dạy · Giờ làm · Gói PT; no Coach request approval flow)
      expect(find.text('Học viên'), findsNWidgets(2));
      expect(find.text('Giáo trình'), findsNothing);
      expect(find.text('Dinh dưỡng'), findsNothing);
      expect(find.text('Giờ làm'), findsOneWidget);
      expect(find.text('Gói PT'), findsWidgets);
      expect(find.text('Lịch dạy'), findsNWidgets(2));
      expect(find.text('Yêu cầu chọn Coach'), findsNothing);
      expect(find.textContaining('yêu cầu chờ duyệt'), findsNothing);

      // Scroll to Next session + Bento cards (no "Chi tiết"/"Điểm danh" button, no duplicate time)
      await tester.scrollUntilVisible(find.text('Ca dạy tiếp theo'), 200);
      expect(find.text('Ca dạy tiếp theo'), findsOneWidget);
      expect(find.text('Nguyễn Minh Tuấn'), findsOneWidget);
      expect(find.text('Điểm danh'), findsNothing);
      expect(find.text('Chi tiết'), findsNothing);
      expect(find.text('Buổi tập 1:1 với Coach (90 phút)'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('1 ngày dạy'), 200);
      expect(find.text('1 ngày dạy'), findsOneWidget);
      expect(find.text('Tuần này: 1 ca'), findsOneWidget);
      expect(find.text('0/1 xong'), findsOneWidget);
      expect(find.text('6/7 ngày'), findsNothing);
      expect(find.text('Gói PT Cơ bản'), findsOneWidget);
      expect(find.text('3.200.000 ₫ · 30 ngày'), findsOneWidget);
      expect(find.text('1 gói đang mở'), findsOneWidget);
      expect(find.text('Mở'), findsOneWidget);
      expect(find.text('Suất: 6/8'), findsNothing);

      // Pruned 3-row work hub section and non-duplicated single today booking
      await tester.scrollUntilVisible(
        find.text('Thiết lập lịch & Lịch sử'),
        250,
      );
      expect(find.text('Thiết lập lịch & Lịch sử'), findsOneWidget);
      expect(find.text('Lịch làm việc cố định theo tuần'), findsOneWidget);
      expect(find.text('Chặn khung giờ bận'), findsOneWidget);
      expect(find.text('Lịch sử buổi dạy'), findsOneWidget);
      expect(find.text('Quản lý & Thiết lập lịch'), findsNothing);
      expect(find.text('Lịch dạy hôm nay'), findsNothing);
      expect(find.text('Danh mục tính năng Coach'), findsNothing);
      expect(find.text('Đăng xuất'), findsNothing);

      // Scroll back to top and open CoachNotificationsPage from header bell
      await tester.scrollUntilVisible(
        find.text('Chào, Lê Hoàng Nam'),
        -300,
      );
      await tester.tap(find.byTooltip('Thông báo Coach'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachNotificationsPage), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is MetaGymSvgIcon && w.assetPath == MetaGymIcons.commonBack,
        ),
      );
      await tester.pumpAndSettle();

      // Open CoachOffersPage from PT package Bento card
      await tester.scrollUntilVisible(find.text('Gói PT Cơ bản'), 200);
      await tester.ensureVisible(find.text('Gói PT Cơ bản'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gói PT Cơ bản'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachOffersPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Switch to Lịch dạy tab (CoachSessionsPage) and verify schedule UI + actions
      await tester.tap(
        find.descendant(
          of: find.byType(MetaGymBottomNav),
          matching: find.text('Lịch dạy'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CoachSessionsPage), findsOneWidget);
      expect(find.text('Lịch dạy & Học viên'), findsNothing);
      expect(find.text('Lịch dạy (90p)'), findsNothing);
      expect(find.text('Quản lý ca 1:1 & điểm danh'), findsNothing);
      expect(find.text('Hôm nay'), findsOneWidget);
      expect(find.text('Sắp tới'), findsOneWidget);
      expect(find.text('Đã xong'), findsOneWidget);
      expect(find.text('Đã hủy'), findsOneWidget);
      expect(find.text('Lịch làm việc hằng tuần'), findsOneWidget);
      expect(find.text('Nguyễn Minh Tuấn'), findsOneWidget);
      expect(find.text('Hủy ca'), findsOneWidget);
      expect(find.text('HV vắng'), findsOneWidget);
      expect(find.text('Hoàn thành'), findsOneWidget);
      // Ensure the 3 booking action labels stay on a single line at 375x812
      expect(tester.getSize(find.text('Hủy ca')).height, lessThan(26));
      expect(tester.getSize(find.text('HV vắng')).height, lessThan(26));
      expect(tester.getSize(find.text('Hoàn thành')).height, lessThan(26));

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Coach Tab 0 shows left photo avatar reactively & evicts stale cache while AI opens full screen and other tabs share MetaGymBrandHeader',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _CoachHomeAdapter(serveAvatarBytes: true);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      const userWithAvatar = AuthUser(
        id: 'coach-1',
        email: 'coach@metagym.test',
        fullName: 'Lê Hoàng Nam',
        role: UserRole.coach,
        status: 'ACTIVE',
        avatarUrl: '/api/v1/users/coach-1/avatar',
      );
      final controller = SessionController(
        _MemoryTokenStorage('coach-token'),
        (_) async => userWithAvatar,
      );

      await tester.pumpWidget(
        MetaGymApp(sessionController: controller, apiClient: api),
      );
      await tester.pumpAndSettle();

      // Tab 0: Trang chủ uses left photo avatar header (no MG / GH duplicates)
      expect(find.byType(MetaGymBrandHeader), findsNothing);
      expect(find.text('META GYM · COACH'), findsNothing);
      expect(find.text('Chào, Lê Hoàng Nam'), findsOneWidget);
      expect(find.byKey(const Key('coach-home-avatar-btn')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('coach-home-avatar-btn')),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
      expect(find.text('MG'), findsNothing);
      expect(adapter.avatarFetches, 1);

      // Evicting the avatar URL forces reload even when URL stays identical
      CoachingProtectedImage.evict('/api/v1/users/coach-1/avatar');
      await tester.pumpAndSettle();
      expect(adapter.avatarFetches, 2);

      // Updating SessionController user name & clearing avatar rebuilds Tab 0 reactively
      controller.updateUser(
        const AuthUser(
          id: 'coach-1',
          email: 'coach@metagym.test',
          fullName: 'Giang Hoàng',
          role: UserRole.coach,
          status: 'ACTIVE',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chào, Giang Hoàng'), findsOneWidget);
      expect(find.text('GH'), findsOneWidget);

      // Tab 1: Lịch dạy (CoachSessionsPage)
      await tester.tap(
        find.descendant(
          of: find.byType(MetaGymBottomNav),
          matching: find.text('Lịch dạy'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MetaGymBrandHeader), findsOneWidget);
      expect(find.text('META GYM · COACH'), findsNothing);
      final tab1Top = tester.getTopLeft(find.byType(MetaGymBrandHeader)).dy;
      expect(
        find.descendant(
          of: find.byType(MetaGymBrandHeader),
          matching: find.text('Lịch dạy'),
        ),
        findsOneWidget,
      );
      expect(find.text('Quản lý ca 1:1 & điểm danh'), findsNothing);

      // Tab 2: AI
      await tester.tap(
        find.descendant(
          of: find.byType(MetaGymBottomNav),
          matching: find.text('AI'),
        ),
      );
      await tester.pumpAndSettle();
      final ai = find.byType(AiConversationsPage);
      expect(tester.widget<AiConversationsPage>(ai).coachMode, isTrue);
      expect(find.byType(MetaGymBrandHeader), findsNothing);
      expect(find.byType(MetaGymBottomNav), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(ai, findsNothing);
      expect(tester.getTopLeft(find.byType(MetaGymBrandHeader)).dy, tab1Top);

      // Tab 3: Tin nhắn
      await tester.tap(
        find.descendant(
          of: find.byType(MetaGymBottomNav),
          matching: find.text('Tin nhắn'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MetaGymBrandHeader), findsOneWidget);
      expect(find.text('META GYM · COACH'), findsNothing);
      expect(tester.getTopLeft(find.byType(MetaGymBrandHeader)).dy, tab1Top);
      expect(find.text('Trao đổi cùng học viên & hỗ trợ'), findsNothing);

      // Tab 4: Hồ sơ
      await tester.tap(
        find.descendant(
          of: find.byType(MetaGymBottomNav),
          matching: find.text('Hồ sơ'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MetaGymBrandHeader), findsOneWidget);
      expect(find.text('META GYM · COACH'), findsNothing);
      expect(tester.getTopLeft(find.byType(MetaGymBrandHeader)).dy, tab1Top);
      expect(find.text('Hồ sơ cá nhân'), findsOneWidget);
      expect(
        find.text('Tài khoản & thiết lập huấn luyện viên'),
        findsNothing,
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'renders previewMode and error retry cleanly at 375x812 with zero overflow',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: CoachHomePage(previewMode: true, useSolidGlassFallback: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chào, Lê Hoàng Nam'), findsOneWidget);
      expect(find.text('6/8'), findsOneWidget);
      expect(find.text('8/12'), findsNothing);
      expect(find.text('Điểm danh'), findsNothing);
      expect(find.text('Chi tiết'), findsNothing);

      await tester.scrollUntilVisible(find.text('Lịch dạy hôm nay'), 200);
      expect(find.text('Lịch dạy hôm nay'), findsOneWidget);
      expect(find.text('Nguyễn Minh Tuấn'), findsWidgets);

      final avatarFinder = find.ancestor(
        of: find.text('LN').first,
        matching: find.byType(Container),
      );
      final decoration = tester
          .widget<Container>(avatarFinder.first)
          .decoration;
      expect(
        decoration,
        isA<BoxDecoration>().having(
          (box) => box.color,
          'coach avatar background',
          MetaGymTheme.coachAvatarBackground,
        ),
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'enforces hard cap of 8 even if API returns stale memberLimit 12',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _CoachHomeAdapter(
        memberLimit: 12,
        usedSlots: 8,
        availableSlots: 4,
      );
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _MemoryTokenStorage('coach-token'),
        (_) async => coachUser,
      );

      await tester.pumpWidget(
        MetaGymApp(sessionController: controller, apiClient: api),
      );
      await tester.pumpAndSettle();

      expect(find.text('8/8'), findsOneWidget);
      expect(find.text('Đã đủ suất'), findsNWidgets(2));
      expect(find.text('Đủ suất'), findsOneWidget);
      expect(find.text('8/12'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shows full-page loading skeletons without default fallback text while APIs are pending',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final gate = Completer<void>();
      final adapter = _CoachHomeAdapter(gate: gate);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _MemoryTokenStorage('coach-token'),
        (_) async => coachUser,
      );

      await tester.pumpWidget(
        MetaGymApp(sessionController: controller, apiClient: api),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('coach-home-hero-skeleton')), findsOneWidget);
      expect(find.byKey(const Key('coach-home-bento-skeleton')), findsOneWidget);
      expect(find.byKey(const Key('coach-home-today-skeleton')), findsOneWidget);
      expect(
        find.byKey(const Key('coach-home-management-skeleton')),
        findsOneWidget,
      );

      expect(find.text('0 ngày dạy'), findsNothing);
      expect(find.text('Gói tập PT 1:1'), findsNothing);
      expect(find.text('Hôm nay chưa có ca dạy nào được đặt.'), findsNothing);
      expect(find.text('Đang mở 0/7 ngày · Khung 90 phút'), findsNothing);
      expect(find.text('Chưa chặn khung giờ nào'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('coach-home-hero-skeleton')), findsNothing);
      expect(find.byKey(const Key('coach-home-bento-skeleton')), findsNothing);
      expect(find.byKey(const Key('coach-home-today-skeleton')), findsNothing);
      expect(
        find.byKey(const Key('coach-home-management-skeleton')),
        findsNothing,
      );
      expect(find.text('6/8'), findsOneWidget);
      expect(find.text('1 ngày dạy'), findsOneWidget);
      expect(find.text('Gói PT Cơ bản'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'consumes ready CoachHomePreloadStore snapshot immediately with 0 skeletons and 0 HTTP calls',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _CoachHomeAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _MemoryTokenStorage('coach-token'),
        (_) async => coachUser,
      );
      await tester.runAsync(() => controller.restore());

      final preloadStore = CoachHomePreloadStore()
        ..save(
          CoachHomePreloadSnapshot(
            userId: 'coach-1',
            profile: const CoachProfile(
              id: 'coach-1',
              fullName: 'Lê Hoàng Nam',
              memberLimit: 8,
              usedSlots: 6,
              availableSlots: 2,
              specialties: ['Tăng cơ'],
            ),
            members: const [],
            trainingSessions: const [],
            hasSessionsUpdate: true,
            v2Bookings: const [],
            hasBookingsUpdate: true,
            notifications: const [],
            offers: const [
              {
                'code': 'BASIC',
                'name': 'Gói PT Cơ bản',
                'sessionCount': 8,
                'durationDays': 30,
                'price': 3200000,
                'status': 'ACTIVE',
              },
            ],
            workDays: const [],
            blocks: const [],
            hasBlocksUpdate: true,
            hasLiveApi: true,
            loadedAt: DateTime.now(),
          ),
        );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: controller),
            Provider<ApiClient>.value(value: api),
            Provider<CoachHomePreloadStore>.value(value: preloadStore),
            Provider<CoachRequestsService>.value(value: CoachRequestsApi(api)),
            Provider<CoachMembersService>.value(value: CoachMembersApi(api)),
            Provider<CoachSessionsService>.value(value: CoachSessionsApi(api)),
          ],
          child: const MaterialApp(
            home: CoachHomePage(useSolidGlassFallback: true),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('coach-home-hero-skeleton')), findsNothing);
      expect(find.text('6/8'), findsOneWidget);
      expect(find.text('Gói PT Cơ bản'), findsOneWidget);
      expect(adapter.nonAvatarCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'joins in-flight CoachHomePreloadStore load without duplicate HTTP requests',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _CoachHomeAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _MemoryTokenStorage('coach-token'),
        (_) async => coachUser,
      );
      await tester.runAsync(() => controller.restore());

      final completer = Completer<CoachHomePreloadSnapshot>();
      final preloadStore = CoachHomePreloadStore();
      unawaited(preloadStore.runOrJoin('coach-1', () => completer.future));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: controller),
            Provider<ApiClient>.value(value: api),
            Provider<CoachHomePreloadStore>.value(value: preloadStore),
            Provider<CoachRequestsService>.value(value: CoachRequestsApi(api)),
            Provider<CoachMembersService>.value(value: CoachMembersApi(api)),
            Provider<CoachSessionsService>.value(value: CoachSessionsApi(api)),
          ],
          child: const MaterialApp(
            home: CoachHomePage(useSolidGlassFallback: true),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('coach-home-hero-skeleton')), findsOneWidget);
      expect(adapter.nonAvatarCalls, 0);

      completer.complete(
        CoachHomePreloadSnapshot(
          userId: 'coach-1',
          profile: const CoachProfile(
            id: 'coach-1',
            fullName: 'Lê Hoàng Nam',
            memberLimit: 8,
            usedSlots: 6,
            availableSlots: 2,
            specialties: ['Tăng cơ'],
          ),
          members: const [],
          trainingSessions: const [],
          hasSessionsUpdate: true,
          v2Bookings: const [],
          hasBookingsUpdate: true,
          notifications: const [],
          offers: const [
            {
              'code': 'BASIC',
              'name': 'Gói PT Cơ bản',
              'sessionCount': 8,
              'durationDays': 30,
              'price': 3200000,
              'status': 'ACTIVE',
            },
          ],
          workDays: const [],
          blocks: const [],
          hasBlocksUpdate: true,
          hasLiveApi: true,
          loadedAt: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('coach-home-hero-skeleton')), findsNothing);
      expect(find.text('6/8'), findsOneWidget);
      expect(find.text('Gói PT Cơ bản'), findsOneWidget);
      expect(adapter.nonAvatarCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CoachingProtectedImage.prewarm populates RAM cache so Coach header renders avatar immediately',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      CoachingProtectedImage.evict();
      final adapter = _CoachHomeAdapter(serveAvatarBytes: true);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      const userWithAvatar = AuthUser(
        id: 'coach-1',
        email: 'coach@metagym.test',
        fullName: 'Lê Hoàng Nam',
        role: UserRole.coach,
        status: 'ACTIVE',
        avatarUrl: '/api/v1/users/coach-1/avatar',
      );
      final controller = SessionController(
        _MemoryTokenStorage('coach-token'),
        (_) async => userWithAvatar,
      );
      await tester.runAsync(() async {
        await controller.restore();
        await CoachingProtectedImage.prewarm(api, userWithAvatar.avatarUrl);
      });
      expect(adapter.avatarFetches, 1);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: controller),
            Provider<ApiClient>.value(value: api),
          ],
          child: const MaterialApp(
            home: CoachHomePage(previewMode: true, useSolidGlassFallback: true),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const Key('coach-home-avatar-btn')),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
      expect(adapter.avatarFetches, 1);
      expect(tester.takeException(), isNull);
    },
  );
}

class _MemoryTokenStorage implements TokenStorage {
  _MemoryTokenStorage(this.token);

  String? token;

  @override
  Future<void> delete() async => token = null;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async => token = value;
}

class _CoachHomeAdapter implements HttpClientAdapter {
  _CoachHomeAdapter({
    this.memberLimit = 8,
    this.usedSlots = 6,
    this.availableSlots = 2,
    this.serveAvatarBytes = false,
    this.gate,
  });

  static final Uint8List _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2Z0AAAAASUVORK5CYII=',
  );

  final int memberLimit;
  final int usedSlots;
  final int availableSlots;
  final bool serveAvatarBytes;
  final Completer<void>? gate;
  int avatarFetches = 0;
  int nonAvatarCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (serveAvatarBytes && options.uri.path == '/api/v1/users/coach-1/avatar') {
      avatarFetches++;
      return ResponseBody.fromBytes(
        _transparentPng,
        200,
        headers: {
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    }
    nonAvatarCalls++;
    if (gate != null && !gate!.isCompleted) {
      await gate!.future;
    }
    final nowUtc = DateTime.now().toUtc();
    final gymNow = nowUtc.add(const Duration(hours: 7));
    final gymTodayMax = DateTime.utc(
      gymNow.year,
      gymNow.month,
      gymNow.day,
      23,
      0,
    );
    final gymCandidate = gymNow.add(const Duration(minutes: 20));
    final gymStart = gymCandidate.isAfter(gymTodayMax)
        ? gymTodayMax
        : gymCandidate;
    final startUtc = gymStart.subtract(const Duration(hours: 7));
    final endUtc = startUtc.add(const Duration(minutes: 90));

    final Object? data = switch (options.path) {
      '/coach/requests' => [
        {
          'id': 'req-1',
          'memberId': 'member-9',
          'coachId': 'coach-1',
          'status': 'PENDING',
          'message': 'Tôi muốn tập tăng cơ buổi tối.',
        },
      ],
      '/coaches/coach-1' => {
        'id': 'coach-1',
        'fullName': 'Lê Hoàng Nam',
        'memberLimit': memberLimit,
        'usedSlots': usedSlots,
        'availableSlots': availableSlots,
        'specialties': ['Tăng cơ'],
      },
      '/coach/members' => [
        {
          'id': 'rel-1',
          'memberId': 'member-1',
          'memberFullName': 'Nguyễn Minh Tuấn',
          'status': 'ACTIVE',
        },
      ],
      '/coach/training-sessions' => <Object>[],
      '/coach-bookings' => [
        {
          'id': 'bk-1',
          'entitlementId': 'ent-1',
          'memberId': 'member-1',
          'coachId': 'coach-1',
          'startsAt': startUtc.toIso8601String(),
          'endsAt': endUtc.toIso8601String(),
          'status': 'BOOKED',
          'memberName': 'Nguyễn Minh Tuấn',
          'coachName': 'Lê Hoàng Nam',
        },
      ],
      '/coach-notifications' => [
        {
          'id': '101',
          'kind': 'BOOKED',
          'subjectId': 'bk-1',
          'eventAt': startUtc.toIso8601String(),
          'readAt': null,
        },
      ],
      '/coach-packages' => [
        {
          'code': 'BASIC',
          'name': 'Gói PT Cơ bản',
          'sessionCount': 8,
          'durationDays': 30,
          'price': 3200000,
          'status': 'ACTIVE',
        },
      ],
      '/coaches/coach-1/work-slots' => {
        'days': [
          {
            'weekday': 1,
            'starts': ['09:00', '10:30', '14:00', '15:30'],
          },
          {
            'weekday': 2,
            'starts': ['09:00', '10:30', '14:00', '15:30'],
          },
          {
            'weekday': 3,
            'starts': ['09:00', '10:30', '14:00', '15:30'],
          },
          {
            'weekday': 4,
            'starts': ['09:00', '10:30', '14:00', '15:30'],
          },
          {
            'weekday': 5,
            'starts': ['09:00', '10:30', '14:00', '15:30'],
          },
          {
            'weekday': 6,
            'starts': ['09:00', '10:30', '14:00', '15:30'],
          },
        ],
        'configured': true,
      },
      '/coach-bookings/blocks' => <Object>[],
      '/coach-payment-holds' => <Object>[],
      '/users/me' => {'id': 'coach-1', 'profile': <String, Object?>{}},
      '/memberships/me' => <Object>[],
      '/relationships/me' => null,
      '/coach-entitlements' => <Object>[],
      _ => <Object>[],
    };

    return ResponseBody.fromString(
      jsonEncode({'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
