import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/data/member_coaching_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/member_coaching_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_notifications_page.dart';
import 'package:meta_gym_app/features/member/data/member_home_preload_store.dart';
import 'package:meta_gym_app/features/member/presentation/member_dashboard_view.dart';
import 'package:meta_gym_app/features/member/presentation/member_explore_articles.dart';
import 'package:meta_gym_app/features/member/presentation/widgets/member_home_empty_membership_card.dart';
import 'package:meta_gym_app/features/member/presentation/widgets/member_home_explore_and_news.dart';
import 'package:meta_gym_app/features/member/presentation/widgets/member_home_fan_deck.dart';
import 'package:meta_gym_app/features/member/presentation/widgets/member_home_qr_modal.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/data/plan_card_image_cache.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/news/data/news_service.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';
import 'package:meta_gym_app/features/progress/data/member_journal_service.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('MemberHomeFanDeck renders 4 tiers and switches on dot tap', (
    tester,
  ) async {
    var membershipTapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                MemberHomeExploreGrid(
                  onOpenAll: () {},
                  onOpenEquipment: () {},
                  onOpenVisits: () {},
                  onOpenMeasurements: () {},
                  onOpenCoach: () {},
                ),
                const SizedBox(height: 16),
                MemberHomeFanDeck(
                  plans: MemberHomeFanDeck.previewPlans,
                  onOpenMembership: () => membershipTapped++,
                ),
                const SizedBox(height: 16),
                MemberHomeArticlesSection(
                  articles: MemberHomeArticlesSection.previewArticles,
                  onOpenAll: () {},
                  onOpenArticle: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Khám phá Meta Gym'), findsOneWidget);
    expect(find.text('Đặc quyền Hội viên'), findsOneWidget);
    expect(find.text('Thẻ Vàng — Pro VIP'), findsOneWidget);
    expect(find.text('Tin tức & Bài viết'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('fan-card-2')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('fan-card-2')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey<String>('fan-card-3')));
    await tester.pumpAndSettle();
    expect(find.text('Thẻ Kim Cương — Elite'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Xem gói tập ›'));
    await tester.tap(find.text('Xem gói tập ›'));
    await tester.pumpAndSettle();
    expect(membershipTapped, 1);
  });

  testWidgets(
    'MemberHomeFanDeck omits deactivated Diamond plan and renders 3 tiers cleanly at 360x640',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final threePlans = MemberHomeFanDeck.previewPlans
          .where((p) => p.cardTier != 'DIAMOND')
          .toList();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MemberHomeFanDeck(
                plans: threePlans,
                onOpenMembership: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thẻ Vàng — Pro VIP'), findsOneWidget);
      expect(find.text('Thẻ Kim Cương — Elite'), findsNothing);
      expect(find.byKey(const ValueKey<String>('fan-card-0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('fan-card-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('fan-card-2')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('fan-card-3')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('fan-card-0')));
      await tester.pumpAndSettle();
      expect(find.text('Thẻ Đồng — Starter'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberHomeFanDeck renders single active plan without overflow and flips on tap',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MemberHomeFanDeck(
                plans: [MemberHomeFanDeck.previewPlans[2]],
                onOpenMembership: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thẻ Vàng — Pro VIP'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('fan-card-0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('fan-card-1')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('fan-card-0')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberHomeFanDeck renders clean empty state without hardcoded cards when no plans are active',
    (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MemberHomeFanDeck(
                plans: const [],
                isLoading: false,
                onOpenMembership: () => tapped++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hiện chưa có gói tập đang mở bán.'), findsOneWidget);
      expect(find.text('Thẻ Kim Cương — Elite'), findsNothing);
      expect(find.text('Thẻ Vàng — Pro VIP'), findsNothing);
      expect(find.text('Thẻ Đồng — Starter'), findsNothing);
      await tester.tap(find.text('Xem gói tập ›'));
      await tester.pumpAndSettle();
      expect(tapped, 1);
    },
  );

  test('MembershipPlan.fromJson parses card metadata and filters unavailable plans', () {
    final diamond = MembershipPlan.fromJson({
      'id': 'plan-d',
      'name': 'Kim Cương Elite',
      'price': 8490000,
      'durationDays': 365,
      'status': 'ACTIVE',
      'cardTier': 'DIAMOND',
      'frontImageUrl': '/api/v1/media/public/front-1',
      'backImageUrl': '/api/v1/media/public/back-1',
      'cardHighlights': ['  Thẻ kim loại VIP  ', '', 'InBody không giới hạn'],
      'salePhase': 'ON_SALE',
      'isOnSale': true,
    });
    final paused = MembershipPlan.fromJson({
      'id': 'plan-paused',
      'name': 'Kim Cương Tạm Dừng',
      'price': 8490000,
      'durationDays': 365,
      'status': 'INACTIVE',
      'cardTier': 'DIAMOND',
    });
    final upcoming = MembershipPlan.fromJson({
      'id': 'plan-upcoming',
      'name': 'Gói Sắp Mở Bán',
      'price': 2000000,
      'durationDays': 90,
      'status': 'ACTIVE',
      'salePhase': 'UPCOMING',
      'isOnSale': false,
    });

    expect(diamond.cardTier, 'DIAMOND');
    expect(diamond.frontImageUrl, '/api/v1/media/public/front-1');
    expect(diamond.backImageUrl, '/api/v1/media/public/back-1');
    expect(diamond.cardHighlights, [
      'Thẻ kim loại VIP',
      'InBody không giới hạn',
    ]);
    expect(diamond.isCurrentlyAvailable, isTrue);
    expect(paused.isCurrentlyAvailable, isFalse);
    expect(upcoming.isCurrentlyAvailable, isFalse);
  });

  testWidgets(
    'MemberDashboardView loads active plans from MembershipService and hides deactivated Diamond card',
    (tester) async {
      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Nguyễn Minh Quân',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      final membershipService = _FakeDashboardMembershipService(
        plans: const [
          MembershipPlan(
            id: 'plan-gold',
            name: 'Gói Vàng Custom Admin',
            price: 4590000,
            durationDays: 180,
            status: 'ACTIVE',
            cardTier: 'GOLD',
            cardHighlights: [
              'Quyền lợi cấu hình từ Admin',
              'Tặng 2 buổi PT 1:1',
            ],
          ),
          MembershipPlan(
            id: 'plan-diamond-off',
            name: 'Kim Cương Tạm Ngừng',
            price: 8490000,
            durationDays: 365,
            status: 'INACTIVE',
            cardTier: 'DIAMOND',
          ),
        ],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MembershipService>.value(value: membershipService),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: MemberDashboardView(
              useSolidGlassFallback: true,
              onNavigateTab: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Đặc quyền Hội viên'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Gói Vàng Custom Admin'), findsOneWidget);
      expect(
        find.text('Quyền lợi cấu hình từ Admin · Tặng 2 buổi PT 1:1'),
        findsOneWidget,
      );
      expect(find.text('Kim Cương Tạm Ngừng'), findsNothing);
      expect(find.text('Thẻ Kim Cương — Elite'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberDashboardView renders fan deck cards as soon as getPlans resolves without waiting for slower APIs',
    (tester) async {
      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Nguyễn Minh Quân',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      final slowCoachingGate = Completer<MemberCoachRelationship?>();
      final membershipService = _FakeDashboardMembershipService(
        plans: const [
          MembershipPlan(
            id: 'plan-fast',
            name: 'Gói Vàng Tức Thì',
            price: 4490000,
            durationDays: 180,
            status: 'ACTIVE',
            cardTier: 'GOLD',
          ),
        ],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MembershipService>.value(value: membershipService),
            Provider<MemberCoachingService>.value(
              value: _SlowCoachingService(slowCoachingGate),
            ),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: MemberDashboardView(
              useSolidGlassFallback: true,
              onNavigateTab: (_) {},
            ),
          ),
        ),
      );

      // Pump microtasks/frames so fast getPlans resolves while coaching is still pending.
      await tester.pump();
      await tester.pump();

      await tester.scrollUntilVisible(
        find.text('Đặc quyền Hội viên'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      expect(find.text('Gói Vàng Tức Thì'), findsOneWidget);
      expect(find.text('Đang cập nhật các gói hội viên...'), findsNothing);

      slowCoachingGate.complete(null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  test('PlanCardImageCache deduplicates in-flight fetches and serves RAM hits synchronously', () async {
    PlanCardImageCache.clearForTest();
    const url =
        'https://metagym-api.onrender.com/api/v1/media/public/abc?v=abc';
    var fetchCalls = 0;
    final gate = Completer<List<int>?>();

    final future1 = PlanCardImageCache.load(
      url,
      fetcher: () {
        fetchCalls += 1;
        return gate.future;
      },
    );
    final future2 = PlanCardImageCache.load(
      url,
      fetcher: () {
        fetchCalls += 1;
        return gate.future;
      },
    );

    expect(fetchCalls, 1);
    gate.complete([1, 2, 3, 4]);
    final results = await Future.wait([future1, future2]);
    expect(results[0], [1, 2, 3, 4]);
    expect(results[1], [1, 2, 3, 4]);
    expect(PlanCardImageCache.getMemory(url), [1, 2, 3, 4]);
    PlanCardImageCache.clearForTest();
  });

  testWidgets(
    'MemberDashboardView renders Splash-preloaded MemberHomeSnapshot on first frame without spinner',
    (tester) async {
      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Nguyễn Minh Quân',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      final preloadStore = MemberHomePreloadStore()
        ..save(
          MemberHomeSnapshot(
            userId: 'member-1',
            memberships: const [],
            plans: const [
              MembershipPlan(
                id: 'plan-splash-gold',
                name: 'Gói Vàng Nạp Sẵn Từ Splash',
                price: 4490000,
                durationDays: 180,
                status: 'ACTIVE',
                cardTier: 'GOLD',
              ),
            ],
            activeRelationship: null,
            coachNames: const {},
            coachRequests: const [],
            activeNutrition: null,
            activePlan: null,
            sessions: const [],
            progressSummary: null,
            articles: [
              NewsArticle(
                id: 'news-splash-1',
                categoryId: 'cat-1',
                categoryName: 'Kiến thức tập luyện',
                categorySlug: 'kien-thuc-tap-luyen',
                title: 'Bài viết nạp sẵn từ Splash',
                slug: 'bai-viet-nap-san-tu-splash',
                summary: 'Hiển thị tức thì không cần chờ mạng.',
                isFeatured: true,
                publishedAt: DateTime(2026, 11, 29),
              ),
            ],
            loadedAt: DateTime.now(),
          ),
        );

      // Even if MembershipService & NewsService never complete, the preloaded snapshot paints immediately.
      final neverCompletesPlans = Completer<List<MembershipPlan>>();
      final neverCompletesNews = Completer<NewsPageResult>();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MemberHomePreloadStore>.value(value: preloadStore),
            Provider<MembershipService>.value(
              value: _PendingPlansMembershipService(neverCompletesPlans.future),
            ),
            Provider<NewsService>.value(
              value: _PendingNewsService(neverCompletesNews.future),
            ),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: MemberDashboardView(
              useSolidGlassFallback: true,
              onNavigateTab: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.scrollUntilVisible(
        find.text('Đặc quyền Hội viên'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      expect(find.text('Gói Vàng Nạp Sẵn Từ Splash'), findsOneWidget);
      expect(find.text('Đang cập nhật các gói hội viên...'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Bài viết nạp sẵn từ Splash'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('Bài viết nạp sẵn từ Splash'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberDashboardView updates fan deck immediately when MembershipController refreshes without Diamond',
    (tester) async {
      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Nguyễn Minh Quân',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      final service = _MutableDashboardMembershipService(
        initialPlans: MemberHomeFanDeck.previewPlans,
      );
      final membershipController = MembershipController(service);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MembershipService>.value(value: service),
            ChangeNotifierProvider<MembershipController>.value(
              value: membershipController,
            ),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: MemberDashboardView(
              useSolidGlassFallback: true,
              onNavigateTab: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Đặc quyền Hội viên'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      // Initially 4 cards exist (index 0..3).
      expect(find.byKey(const ValueKey<String>('fan-card-3')), findsOneWidget);

      // Admin deactivates Diamond on backend -> silent refresh runs.
      service.currentPlans = MemberHomeFanDeck.previewPlans
          .where((p) => p.cardTier != 'DIAMOND')
          .toList();
      await membershipController.refreshPlansSilently();
      await tester.pumpAndSettle();

      // Diamond card disappears from Home immediately without pull-to-refresh.
      expect(find.byKey(const ValueKey<String>('fan-card-3')), findsNothing);
      expect(find.byKey(const ValueKey<String>('fan-card-2')), findsOneWidget);
      expect(find.text('Thẻ Kim Cương — Elite'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Home updates purchased membership when plan catalog stays unchanged',
    (tester) async {
      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Hội viên',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();
      addTearDown(session.dispose);
      final service = _MutableDashboardMembershipService(
        initialPlans: MemberHomeFanDeck.previewPlans,
      );
      final controller = MembershipController(service);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MembershipService>.value(value: service),
            ChangeNotifierProvider<MembershipController>.value(
              value: controller,
            ),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: MemberDashboardView(
              useSolidGlassFallback: true,
              onNavigateTab: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MemberHomeEmptyMembershipCard), findsOneWidget);
      service.currentMemberships = const [
        Membership(
          id: 'new-purchase',
          startDate: '2026-12-01',
          endDate: '2027-12-31',
          status: 'ACTIVE',
          planName: 'Gói vừa mua',
        ),
      ];
      await controller.load();
      await tester.pumpAndSettle();
      expect(find.byType(MemberHomeEmptyMembershipCard), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberHomeEmptyMembershipCard renders cleanly on 360px in Dark and Light themes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final samplePlans = MemberHomeFanDeck.previewPlans.take(3).toList();
      for (final theme in <ThemeData>[AppTheme.dark, AppTheme.light]) {
        var tapped = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: MemberHomeEmptyMembershipCard(
                  activePlans: samplePlans,
                  onExploreTap: () => tapped += 1,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? err.toStringDeep() : '$err',
        );
        expect(find.text('Mở khóa đặc quyền tập luyện'), findsOneWidget);
        expect(
          find.text('Chưa có gói tập · Chạm để khám phá gói'),
          findsOneWidget,
        );
        expect(find.textContaining('Khám phá 3 gói · Từ'), findsOneWidget);
        expect(find.textContaining('890.000'), findsOneWidget);

        await tester.tap(find.textContaining('Khám phá 3 gói · Từ'));
        await tester.pump();
        expect(tapped, 1);
      }
    },
  );

  testWidgets(
    'MemberHomeEmptyMembershipCard handles 0 active plans gracefully',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MemberHomeEmptyMembershipCard(
                activePlans: const <MembershipPlan>[],
                onExploreTap: () => tapped += 1,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.text('Khám phá gói tập'), findsOneWidget);
      expect(
        find.text('Chưa có gói tập · Chạm để khám phá gói'),
        findsOneWidget,
      );

      await tester.tap(find.text('Khám phá gói tập'));
      await tester.pump();
      expect(tapped, 1);
    },
  );

  testWidgets('Member QR Check-in modal opens and regenerates session token', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showMemberQrCheckinModal(
                  context,
                  memberName: 'Nguyễn Minh Quân',
                  memberCode: 'MG-2048',
                ),
                child: const Text('Mở QR'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở QR'));
    await tester.pumpAndSettle();
    expect(find.text('QR Check-in Phòng Tập'), findsOneWidget);
    expect(find.byKey(const Key('qr-regen-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('qr-regen-btn')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('qr-close-btn')));
    await tester.pumpAndSettle();
    expect(find.text('QR Check-in Phòng Tập'), findsNothing);
  });

  testWidgets(
    'MemberExploreArticleDetailPage bolds Nhật ký tập luyện and CTA routes to /member/features/workouts',
    (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => MemberExploreArticleDetailPage(
              article: MemberHomeArticlesSection.previewArticles.first,
            ),
          ),
          GoRoute(
            path: '/member/features/workouts',
            builder: (_, _) => const Scaffold(body: Text('Workouts Target')),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Nhật ký tập luyện', findRichText: true),
        findsWidgets,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('article-detail-cta')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('article-detail-cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('article-detail-cta')));
      await tester.pumpAndSettle();
      expect(find.text('Workouts Target'), findsOneWidget);
    },
  );

  testWidgets(
    'tapping member home bell opens full CoachNotificationsPage directly without mini sheet',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Nguyễn Minh Quân',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      final membershipService = _FakeDashboardMembershipService(
        plans: const [],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MembershipService>.value(value: membershipService),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: MemberDashboardView(
                useSolidGlassFallback: true,
                onNavigateTab: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('member-home-bell-btn')));
      await tester.pumpAndSettle();

      expect(find.byType(CoachNotificationsPage), findsOneWidget);
      expect(find.text('Xem tất cả thông báo'), findsNothing);
      expect(find.text('Thông báo mới'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberDashboardView hides Nutrition and Progress bento cards during loading skeleton and when Member has no package or Coach',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Thong',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      final slowCoachingGate = Completer<MemberCoachRelationship?>();
      final membershipService = _FakeDashboardMembershipService(
        plans: const [],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MembershipService>.value(value: membershipService),
            Provider<MemberCoachingService>.value(
              value: _SlowCoachingService(slowCoachingGate),
            ),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: MemberDashboardView(
                useSolidGlassFallback: true,
                onNavigateTab: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Loading skeleton renders the loading indicators without leaking Bento cards.
      expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
      expect(find.text('Thực đơn tăng cơ'), findsNothing);
      expect(find.text('Đạm: 140 / 160g'), findsNothing);
      expect(find.text('Tiến độ'), findsNothing);
      expect(find.text('Chuỗi: 5 ngày'), findsNothing);
      expect(tester.takeException(), isNull);

      slowCoachingGate.complete(null);
      await tester.pumpAndSettle();

      expect(
        find.text('Chưa có gói tập · Chạm để khám phá gói'),
        findsOneWidget,
      );
      expect(find.text('Thực đơn tăng cơ'), findsNothing);
      expect(find.text('Tiến độ'), findsNothing);
      expect(find.text('Chuỗi: 5 ngày'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberDashboardView still renders Nutrition and Progress bento cards in previewMode',
    (tester) async {
      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Minh Quân',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MemberJournalService?>.value(value: null),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: MemberDashboardView(
                previewMode: true,
                useSolidGlassFallback: true,
                onNavigateTab: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Thực đơn tăng cơ'), findsOneWidget);
      expect(find.text('Tiến độ'), findsOneWidget);
      expect(find.text('Chuỗi: 5 ngày'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MemberDashboardView renders redesigned Membership-only and Workout Journal cards cleanly at 375x812 @ 1.3x in Dark and Light themes',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final start = now.subtract(const Duration(days: 1));
      final end = now.add(const Duration(days: 29));
      String isoDate(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      final session = SessionController(
        _FakeTokenStorage('valid-token'),
        (_) async => const AuthUser(
          id: 'member-no-coach',
          email: 'member@metagym.test',
          fullName: 'Minh Quân',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await session.restore();

      final membershipService =
          _MutableDashboardMembershipService(initialPlans: const [])
            ..currentMemberships = [
              Membership(
                id: 'mem-trial-30',
                startDate: isoDate(start),
                endDate: isoDate(end),
                status: 'ACTIVE',
                planName: 'Gói tập thử 30 ngày',
              ),
            ];
      final membershipController = MembershipController(membershipService);

      for (final theme in [AppTheme.dark, AppTheme.light]) {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SessionController>.value(value: session),
              Provider<MembershipService>.value(value: membershipService),
              ChangeNotifierProvider<MembershipController>.value(
                value: membershipController,
              ),
              Provider<MemberJournalService?>.value(value: null),
            ],
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: Scaffold(
                body: MemberDashboardView(
                  useSolidGlassFallback: true,
                  onNavigateTab: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gói tập'), findsOneWidget);
        expect(find.text('Giáo trình'), findsOneWidget);
        expect(find.text('Coach'), findsWidgets);
        expect(find.text('Nhật ký'), findsOneWidget);
        expect(find.text('Dinh dưỡng'), findsNothing);
        expect(find.text('Gói tập thử 30 ngày'), findsOneWidget);
        expect(find.text('Hiệu lực'), findsOneWidget);
        expect(find.text('THỜI HẠN CÒN LẠI'), findsOneWidget);
        expect(find.text('SỐ LẦN CHECK-IN'), findsOneWidget);
        expect(find.text('Chu kỳ gói tập'), findsOneWidget);
        expect(find.text('Nhật ký tập luyện'), findsOneWidget);
        expect(find.text('Hiệp & mức tạ'), findsOneWidget);
        expect(find.text('Tiến độ tuần'), findsOneWidget);
        expect(find.text('Kỷ lục PR'), findsOneWidget);
        expect(find.text('Mở nhật ký'), findsOneWidget);
      }
    },
  );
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

class _FakeDashboardMembershipService implements MembershipService {
  _FakeDashboardMembershipService({required this.plans});

  final List<MembershipPlan> plans;

  @override
  Future<List<MembershipPlan>> getPlans() async => plans;

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<List<Membership>> getMembershipHistory() async => const [];

  @override
  Future<MembershipQuote> getQuote(String planId) async =>
      throw UnimplementedError();

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) async => throw UnimplementedError();

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) async =>
      throw UnimplementedError();
}

class _SlowCoachingService implements MemberCoachingService {
  _SlowCoachingService(this._relationshipGate);

  final Completer<MemberCoachRelationship?> _relationshipGate;

  @override
  Future<MemberCoachRelationship?> getCurrentRelationship() =>
      _relationshipGate.future;

  @override
  Future<Map<String, String>> getCoachNames() async => const {};

  @override
  Future<List<MemberCoachRequest>> getRequests() async => const [];

  @override
  Future<List<MemberCoachRelationship>> getRelationshipHistory() async =>
      const [];

  @override
  Future<void> cancelRequest(String id) async {}

  @override
  Future<CoachLockChoiceResult> submitCoachLockChoice({
    required String choice,
    String? note,
  }) async => throw UnimplementedError();

  @override
  Future<List<CoachTerminationRequest>> getEarlyTerminationRequests() async =>
      const [];

  @override
  Future<CoachTerminationRequest> requestEarlyTermination(
    String relationshipId,
    String reason,
  ) async => throw UnimplementedError();

  @override
  Future<CoachTerminationRequest> respondEarlyTermination(
    String requestId, {
    required String decision,
    String? reason,
  }) async => throw UnimplementedError();
}

class _PendingPlansMembershipService implements MembershipService {
  _PendingPlansMembershipService(this._plansFuture);

  final Future<List<MembershipPlan>> _plansFuture;

  @override
  Future<List<MembershipPlan>> getPlans() => _plansFuture;

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<List<Membership>> getMembershipHistory() async => const [];

  @override
  Future<MembershipQuote> getQuote(String planId) async =>
      throw UnimplementedError();

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) async => throw UnimplementedError();

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) async =>
      throw UnimplementedError();
}

class _MutableDashboardMembershipService implements MembershipService {
  _MutableDashboardMembershipService({
    required List<MembershipPlan> initialPlans,
  }) : currentPlans = initialPlans;

  List<MembershipPlan> currentPlans;
  List<Membership> currentMemberships = const [];

  @override
  Future<List<MembershipPlan>> getPlans() async => currentPlans;

  @override
  Future<List<Membership>> getCurrentMemberships() async => currentMemberships;

  @override
  Future<List<Membership>> getMembershipHistory() async => const [];

  @override
  Future<MembershipQuote> getQuote(String planId) async =>
      throw UnimplementedError();

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) async => throw UnimplementedError();

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) async =>
      throw UnimplementedError();
}

class _PendingNewsService implements NewsService {
  _PendingNewsService(this._newsFuture);

  final Future<NewsPageResult> _newsFuture;

  @override
  Future<List<NewsCategory>> getCategories() async => const [];

  @override
  Future<NewsPageResult> getArticles({
    String? categoryId,
    String? categorySlug,
    bool? featured,
    String? search,
    int page = 1,
    int pageSize = 12,
  }) => _newsFuture;

  @override
  Future<NewsArticle> getArticleDetail(String idOrSlug) async =>
      throw UnimplementedError();
}
