import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_conversations_page.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/member_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_coach_nutrition_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_curriculum_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/widgets/weekly_plan_widgets.dart';
import 'package:provider/provider.dart';

const bool _capturePhaseF = bool.fromEnvironment('CAPTURE_PHASE_F');
bool _fontsLoaded = false;

Future<void> _ensureEvidenceFontsLoaded() async {
  if (!_capturePhaseF || _fontsLoaded) return;
  _fontsLoaded = true;
  for (final family in const ['Be Vietnam Pro', 'Roboto']) {
    final loader = FontLoader(family);
    for (final path in const [
      r'C:\Windows\Fonts\segoeui.ttf',
      r'C:\Windows\Fonts\segoeuib.ttf',
    ]) {
      final file = File(path);
      if (file.existsSync()) {
        final bytes = Uint8List.fromList(file.readAsBytesSync());
        loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
      }
    }
    try {
      await loader.load();
    } catch (_) {}
  }

  ByteData? materialBytes;
  for (final assetPath in const [
    'fonts/MaterialIcons-Regular.otf',
    'packages/flutter/fonts/MaterialIcons-Regular.otf',
  ]) {
    try {
      materialBytes = await rootBundle.load(assetPath);
      if (materialBytes.lengthInBytes > 100000) break;
    } catch (_) {}
  }
  if (materialBytes == null || materialBytes.lengthInBytes <= 100000) {
    final fallbackFile = File(
      'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
    );
    if (fallbackFile.existsSync()) {
      final raw = Uint8List.fromList(fallbackFile.readAsBytesSync());
      materialBytes = ByteData.view(raw.buffer);
    }
  }
  expect(
    materialBytes,
    isNotNull,
    reason: 'MaterialIcons-Regular.otf must load for widget screenshot capture',
  );
  expect(materialBytes!.lengthInBytes, greaterThan(100000));
  final materialLoader = FontLoader('MaterialIcons')
    ..addFont(Future<ByteData>.value(materialBytes));
  await materialLoader.load();

  try {
    final cupertinoBytes = await rootBundle.load(
      'packages/cupertino_icons/assets/CupertinoIcons.ttf',
    );
    final cupertinoLoader = FontLoader('packages/cupertino_icons/CupertinoIcons')
      ..addFont(Future<ByteData>.value(cupertinoBytes));
    await cupertinoLoader.load();
  } catch (_) {}
}

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  if (!_capturePhaseF) return;
  await tester.runAsync(() async {
    final context = boundaryKey.currentContext;
    if (context == null) return;
    final boundary = context.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    final outDir = Directory(
      '../tasks/weekly-coach/review-2026-12-17/evidence-phase-f',
    );
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    final file = File('${outDir.path}/$filename');
    file.writeAsBytesSync(byteData.buffer.asUint8List());
  });
}

void main() {
  testWidgets(
    'F1-A: Screens 31, 41 (empty/draft/published), 52, 63 invariants across Dark, Light, ReducedBlur, 375/768, textScale 1.3 & long Vietnamese names',
    (tester) async {
      await _ensureEvidenceFontsLoaded();
      final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);

      final variants = <(String, ThemeData, bool, Size, double)>[
        ('dark-375', MetaGymTheme.dark, false, const Size(375, 812), 1.0),
        ('light-375', MetaGymTheme.light, false, const Size(375, 812), 1.0),
        ('reduced-blur-375', MetaGymTheme.dark, true, const Size(375, 812), 1.0),
        ('dark-768', MetaGymTheme.dark, false, const Size(768, 1024), 1.0),
        ('dark-375-scale13', MetaGymTheme.dark, false, const Size(375, 812), 1.3),
      ];

      for (final (tag, theme, solidGlass, size, textScale) in variants) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final store = _PhaseFStore(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        );
        final api = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: store,
        );
        final trainingService = MemberTrainingApi(api);
        final coachService = CoachTrainingApi(api);
        final boundaryKey = GlobalKey();

        Widget wrapHost(Widget child) => MultiProvider(
          providers: [
            Provider<ApiClient>.value(value: api),
            Provider<MemberTrainingService>.value(value: trainingService),
          ],
          child: RepaintBoundary(
            key: boundaryKey,
            child: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
              ),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: theme,
                home: child,
              ),
            ),
          ),
        );

        // Screen 31: single calendar, zero WeeklyPlanWeekSelector, no overflow
        await tester.pumpWidget(
          wrapHost(
            MemberCurriculumDetailPage(
              service: trainingService,
              initialWeekStart: nextWeek,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(WeeklyPlanWeekSelector), findsNothing);
        expect(find.byType(MetaGymScheduleCalendar), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (tag == 'dark-375' || tag == 'light-375' || tag == 'dark-375-scale13' || tag == 'dark-768') {
          await _capturePng(tester, boundaryKey, 'widget-31-$tag.png');
        }

        // Screen 52: single calendar, zero WeeklyPlanWeekSelector
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('52-$tag'),
            child: wrapHost(
              MemberCoachNutritionPage(
                apiClient: api,
                initialWeekStart: nextWeek,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(WeeklyPlanWeekSelector), findsNothing);
        expect(find.byType(MetaGymScheduleCalendar), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (tag == 'dark-375' || tag == 'light-375') {
          await _capturePng(tester, boundaryKey, 'widget-52-$tag.png');
        }

        // Screen 41 WITH draft & existing published plan -> no duplicate cards/buttons
        store.hasDraftForMember = true;
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('41-draft-$tag'),
            child: wrapHost(
              CoachPlanDetailPage(
                memberId: 'member-long',
                memberName:
                    'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
                service: coachService,
                useSolidGlassFallback: solidGlass,
                initialWeekStart: nextWeek,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('weekly-preview-send-btn')), findsOneWidget);
        expect(find.byKey(const Key('weekly-create-manual-btn')), findsNothing);
        expect(find.byKey(const Key('weekly-published-section')), findsNothing);
        expect(tester.takeException(), isNull);
        if (tag == 'dark-375' || tag == 'reduced-blur-375') {
          await _capturePng(tester, boundaryKey, 'widget-41-with-draft-$tag.png');
        }

        // Screen 41 WITHOUT draft (published only) -> 1 edit button, 1 copy-previous button, no duplicate published card
        WeeklyPlanCache.instance.clearAll();
        final noDraftBoundaryKey = GlobalKey();
        final noDraftStore = _PhaseFStore(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        )..hasDraftForMember = false;
        final noDraftApi = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: noDraftStore,
        );
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('41-nodraft-$tag'),
            child: MultiProvider(
              providers: [
                Provider<ApiClient>.value(value: noDraftApi),
                Provider<MemberTrainingService>.value(
                  value: MemberTrainingApi(noDraftApi),
                ),
              ],
              child: RepaintBoundary(
                key: noDraftBoundaryKey,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(textScale),
                  ),
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: theme,
                    home: CoachPlanDetailPage(
                      memberId: 'member-long',
                      memberName:
                          'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
                      service: CoachTrainingApi(noDraftApi),
                      useSolidGlassFallback: solidGlass,
                      initialWeekStart: nextWeek,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (tag == 'dark-375' || tag == 'light-375') {
          await _capturePng(
            tester,
            noDraftBoundaryKey,
            'widget-41-no-draft-$tag.png',
          );
        }
        expect(find.byKey(const Key('weekly-edit-published-btn')), findsOneWidget);
        expect(find.byKey(const Key('weekly-copy-previous-btn')), findsOneWidget);
        expect(find.byKey(const Key('weekly-preview-send-btn')), findsNothing);
        expect(find.byKey(const Key('weekly-published-section')), findsNothing);
        expect(tester.takeException(), isNull);

        // True Screen 41 (Coach Nutrition - MealPlansPage) WITH draft
        WeeklyPlanCache.instance.clearAll();
        final mealDraftBoundaryKey = GlobalKey();
        final mealDraftStore = _PhaseFStore(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        )..hasNutritionDraftForMember = true;
        final mealDraftApi = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: mealDraftStore,
        );
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('41-meal-draft-$tag'),
            child: MultiProvider(
              providers: [Provider<ApiClient>.value(value: mealDraftApi)],
              child: RepaintBoundary(
                key: mealDraftBoundaryKey,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(textScale),
                  ),
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: theme,
                    home: MealPlansPage(
                      memberId: 'member-long',
                      memberName:
                          'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
                      editable: true,
                      apiClient: mealDraftApi,
                      useSolidGlassFallback: solidGlass,
                      initialWeekStart: nextWeek,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Thiết kế thực đơn'), findsOneWidget);
        expect(find.byType(WeeklyPlanOverviewSection), findsNothing);
        expect(find.byKey(const Key('meal-save-draft-btn')), findsOneWidget);
        expect(find.byKey(const Key('meal-preview-send-btn')), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (tag == 'dark-375' || tag == 'reduced-blur-375') {
          await _capturePng(
            tester,
            mealDraftBoundaryKey,
            'widget-41-meal-with-draft-$tag.png',
          );
        }

        // True Screen 41 (Coach Nutrition - MealPlansPage) WITHOUT draft + edit from published
        WeeklyPlanCache.instance.clearAll();
        final mealNoDraftBoundaryKey = GlobalKey();
        final mealNoDraftStore = _PhaseFStore(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        )..hasNutritionDraftForMember = false;
        final mealNoDraftApi = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: mealNoDraftStore,
        );
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('41-meal-nodraft-$tag'),
            child: MultiProvider(
              providers: [Provider<ApiClient>.value(value: mealNoDraftApi)],
              child: RepaintBoundary(
                key: mealNoDraftBoundaryKey,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(textScale),
                  ),
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: theme,
                    home: MealPlansPage(
                      memberId: 'member-long',
                      memberName:
                          'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
                      editable: true,
                      apiClient: mealNoDraftApi,
                      useSolidGlassFallback: solidGlass,
                      initialWeekStart: nextWeek,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(WeeklyPlanOverviewSection), findsOneWidget);
        expect(find.byKey(const Key('weekly-edit-published-btn')), findsOneWidget);
        expect(find.byKey(const Key('weekly-copy-previous-btn')), findsOneWidget);
        expect(find.byKey(const Key('weekly-create-manual-btn')), findsNothing);
        expect(find.byKey(const Key('meal-preview-send-btn')), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (tag == 'dark-375' || tag == 'light-375') {
          await _capturePng(
            tester,
            mealNoDraftBoundaryKey,
            'widget-41-meal-no-draft-$tag.png',
          );
        }
        if (tag == 'dark-375') {
          await tester.tap(find.byKey(const Key('weekly-edit-published-btn')));
          await tester.pumpAndSettle();
          expect(find.byType(WeeklyPlanOverviewSection), findsNothing);
          expect(find.textContaining('Chỉnh sửa thực đơn ·'), findsOneWidget);
          expect(find.text('Xem trước & cập nhật'), findsOneWidget);
          expect(find.byKey(const Key('meal-save-draft-btn')), findsNothing);
          expect(tester.takeException(), isNull);
          await _capturePng(
            tester,
            mealNoDraftBoundaryKey,
            'widget-41-meal-edit-published-dark-375.png',
          );
        }
      }
    },
  );

  testWidgets(
    'F1-B: Screen 63 AI flows (new chat, flat drawer, 202 pending, error/retry, Member import card, Coach dual cards, cancel replace draft & confirm send)',
    (tester) async {
      await _ensureEvidenceFontsLoaded();
      final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = _PhaseFStore(
        currentWeek: currentWeek,
        nextWeek: currentWeek,
      );
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: store,
      );
      final aiService = _PhaseFAiService(store);
      final memberSession = SessionController(
        _MemoryTokens(),
        (_) async => const AuthUser(
          id: 'member-1',
          email: 'member@metagym.test',
          fullName: 'Nguyễn Minh Anh',
          role: UserRole.member,
          status: 'ACTIVE',
        ),
      );
      await memberSession.authenticate(
        const AuthSession(
          accessToken: 'tok-m',
          user: AuthUser(
            id: 'member-1',
            email: 'member@metagym.test',
            fullName: 'Nguyễn Minh Anh',
            role: UserRole.member,
            status: 'ACTIVE',
          ),
        ),
      );

      Widget wrap(Widget child, GlobalKey boundaryKey, {SessionController? session}) => MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<SessionController>.value(
            value: session ?? memberSession,
          ),
        ],
        child: RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: MetaGymTheme.dark,
            home: child,
          ),
        ),
      );

      // 1) Screen 63 Member New Chat default + flat Drawer history (no time-group headings)
      var boundaryKey = GlobalKey();
      await tester.pumpWidget(
        wrap(AiConversationsPage(service: aiService, coachMode: false), boundaryKey),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AiMessagesView), findsOneWidget);
      await _capturePng(tester, boundaryKey, 'widget-63-member-new-chat.png');

      await tester.tap(find.byTooltip('Lịch sử hội thoại'));
      await tester.pumpAndSettle();
      expect(find.text('Lịch sử hội thoại'), findsOneWidget);
      expect(find.text('Hỏi về phục hồi vai'), findsOneWidget);
      expect(find.text('Thực đơn giàu protein'), findsOneWidget);
      expect(find.text('Hôm nay'), findsNothing);
      expect(find.text('7 ngày qua'), findsNothing);
      expect(find.text('Tháng trước'), findsNothing);
      await _capturePng(tester, boundaryKey, 'widget-63-member-flat-drawer.png');

      // 2) Member AI message with cited web source + import card
      boundaryKey = GlobalKey();
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('ai-member-cards'),
          child: wrap(
            AiMessagesPage(
              service: aiService,
              coachMode: false,
              conversation: const AiConversation(
                id: 'conv-m-1',
                title: 'Hỏi về phục hồi vai',
                createdAt: '2026-12-17T01:00:00Z',
                updatedAt: '2026-12-17T01:00:00Z',
              ),
            ),
            boundaryKey,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('ACSM'), findsWidgets);
      await _capturePng(tester, boundaryKey, 'widget-ai-member-sources-import.png');

      // 3) Pending 202 / Error Retry state
      aiService.mode = _AiReplyMode.pendingThenError;
      boundaryKey = GlobalKey();
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('ai-pending-error'),
          child: wrap(
            AiMessagesPage(
              service: aiService,
              coachMode: false,
              conversation: const AiConversation(
                id: 'conv-err',
                title: 'Kiểm tra trạng thái AI',
                createdAt: '2026-12-17T01:00:00Z',
                updatedAt: '2026-12-17T01:00:00Z',
              ),
            ),
            boundaryKey,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        'Gợi ý bài tập vai nhẹ',
      );
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await _capturePng(tester, boundaryKey, 'widget-ai-pending-202.png');

      aiService.pendingCompleter?.completeError(
        const ApiException(
          kind: ApiExceptionKind.server,
          message: 'Máy chủ AI bận tạm thời.',
          statusCode: 503,
          code: 'SERVICE_UNAVAILABLE',
        ),
      );
      await tester.pumpAndSettle();
      await _capturePng(tester, boundaryKey, 'widget-ai-error-retry.png');

      // 4a) Coach AI Chat: step 1 SELECT_STUDENT
      aiService.mode = _AiReplyMode.normal;
      boundaryKey = GlobalKey();
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('ai-coach-select-student'),
          child: wrap(
            AiMessagesPage(
              service: aiService,
              coachMode: true,
              conversation: const AiConversation(
                id: 'conv-c-select-student',
                title: 'Chọn học viên cho giáo án',
                createdAt: '2026-12-17T01:00:00Z',
                updatedAt: '2026-12-17T01:00:00Z',
              ),
            ),
            boundaryKey,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('CHỌN HỌC VIÊN PHỤ TRÁCH'), findsOneWidget);
      expect(find.text('2 học viên'), findsOneWidget);
      expect(find.textContaining('Nguyễn Trần Phương Thảo Minh Ngọc'), findsWidgets);
      expect(find.textContaining('Trần Quốc Bảo'), findsWidgets);
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-select-student.png');

      // 4b) Coach AI Chat: step 2 SELECT_WEEK
      boundaryKey = GlobalKey();
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('ai-coach-select-week'),
          child: wrap(
            AiMessagesPage(
              service: aiService,
              coachMode: true,
              conversation: const AiConversation(
                id: 'conv-c-select-week',
                title: 'Chọn tuần áp dụng giáo án',
                createdAt: '2026-12-17T01:00:00Z',
                updatedAt: '2026-12-17T01:00:00Z',
              ),
            ),
            boundaryKey,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach-ai-select-week-card')), findsOneWidget);
      expect(find.text('CHỌN TUẦN ÁP DỤNG'), findsOneWidget);
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-select-week.png');

      // 4c) Coach AI Chat with dual Training/Nutrition result cards
      boundaryKey = GlobalKey();
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('ai-coach-dual'),
          child: wrap(
            AiMessagesPage(
              service: aiService,
              coachMode: true,
              conversation: const AiConversation(
                id: 'conv-c-1',
                title: 'Giáo án tuần cho Minh Anh',
                createdAt: '2026-12-17T01:00:00Z',
                updatedAt: '2026-12-17T01:00:00Z',
              ),
            ),
            boundaryKey,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-dual-cards.png');

      // 5) Coach Training AI Proposal Detail + Cancel Replace Draft dialog
      store.hasExistingProposalDraft = true;
      boundaryKey = GlobalKey();
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('ai-coach-proposal'),
          child: wrap(
            CoachAiPlanResultPage(client: api, resultId: 'proposal-tr'),
            boundaryKey,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Giáo án Hiện hành (Tuần kiểm thử)'), findsOneWidget);
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-training-detail.png');

      await tester.tap(find.byKey(const Key('coach-ai-save-proposal')));
      await tester.pumpAndSettle();
      expect(find.text('Thay thế bản nháp?'), findsOneWidget);
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-cancel-replace-dialog.png');

      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();

      // 6) Coach Nutrition AI Draft Detail + Preview Sheet + Confirm Send Success
      store.nutritionDraftPublished = false;
      boundaryKey = GlobalKey();
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('ai-coach-nu-detail'),
          child: wrap(
            CoachAiPlanResultPage(client: api, resultId: 'draft-nu-1'),
            boundaryKey,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thực đơn Giàu Đạm AI'), findsOneWidget);
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-nutrition-detail.png');

      final reviewSendBtn = find.byKey(const Key('coach-ai-review-send'));
      expect(reviewSendBtn, findsOneWidget);
      await tester.ensureVisible(reviewSendBtn);
      await tester.tap(reviewSendBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('weekly-preview-confirm-btn')), findsOneWidget);
      expect(find.textContaining('150g (315 kcal)'), findsOneWidget);
      expect(find.textContaining('(0 kcal)'), findsNothing);
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-confirm-send-sheet.png');

      await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Đã gửi'), findsWidgets);
      expect(find.byKey(const Key('coach-ai-review-send')), findsNothing);
      await _capturePng(tester, boundaryKey, 'widget-ai-coach-send-success.png');
      expect(tester.takeException(), isNull);
    },
  );
}

enum _AiReplyMode { normal, pendingThenError }

class _MemoryTokens implements TokenStorage {
  String? _token;
  @override
  Future<void> delete() async => _token = null;
  @override
  Future<String?> read() async => _token;
  @override
  Future<void> write(String token) async => _token = token;
}

class _PhaseFAiService implements AiService {
  _PhaseFAiService(this.store);
  final _PhaseFStore store;
  _AiReplyMode mode = _AiReplyMode.normal;
  Completer<AiAnswerResult>? pendingCompleter;

  @override
  Future<AiConversation> create() async => const AiConversation(
    id: 'conv-new',
    title: 'Cuộc trò chuyện mới',
    createdAt: '2026-12-17T02:00:00Z',
    updatedAt: '2026-12-17T02:00:00Z',
  );

  @override
  Future<List<AiConversation>> getConversations(int page) async => const [
    AiConversation(
      id: 'conv-m-1',
      title: 'Hỏi về phục hồi vai',
      createdAt: '2026-12-17T01:00:00Z',
      updatedAt: '2026-12-17T01:00:00Z',
    ),
    AiConversation(
      id: 'conv-m-2',
      title: 'Thực đơn giàu protein',
      createdAt: '2026-12-10T01:00:00Z',
      updatedAt: '2026-12-10T01:00:00Z',
    ),
  ];

  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async {
    if (conversationId == 'conv-err') return const [];
    if (conversationId == 'conv-c-select-student') {
      return const [
        AiMessage(
          id: 'cs-0',
          role: 'USER',
          content: 'Lập giáo án tuần sau cho học viên của tôi',
          status: 'COMPLETED',
          createdAt: '2026-12-17T01:00:00Z',
        ),
        AiMessage(
          id: 'cs-1',
          role: 'ASSISTANT',
          content:
              'Bạn muốn lập giáo án cho học viên nào trong danh sách đang phụ trách?',
          status: 'COMPLETED',
          createdAt: '2026-12-17T01:00:04Z',
          coachAction: {
            'type': 'SELECT_STUDENT',
            'members': [
              {
                'memberId': 'member-long',
                'memberName':
                    'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
                'fitnessGoal': 'Phục hồi khớp vai & tăng cơ',
              },
              {
                'memberId': 'member-2',
                'memberName': 'Trần Quốc Bảo (Học viên dữ liệu giả)',
                'fitnessGoal': 'Giảm mỡ bền vững',
              },
            ],
          },
        ),
      ];
    }
    if (conversationId == 'conv-c-select-week') {
      final weekNext = WeeklyPlanDates.adjacentWeekStart(store.currentWeek, 1);
      return [
        const AiMessage(
          id: 'cw-0',
          role: 'USER',
          content: 'Chọn học viên: Nguyễn Trần Phương Thảo Minh Ngọc',
          status: 'COMPLETED',
          createdAt: '2026-12-17T01:00:05Z',
        ),
        AiMessage(
          id: 'cw-1',
          role: 'ASSISTANT',
          content:
              'Bạn muốn soạn giáo án cho tuần hiện tại hay tuần kế tiếp cho Nguyễn Trần Phương Thảo Minh Ngọc?',
          status: 'COMPLETED',
          createdAt: '2026-12-17T01:00:08Z',
          coachAction: {
            'type': 'SELECT_WEEK',
            'memberId': 'member-long',
            'memberName':
                'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
            'weekOptions': [
              {
                'weekStart': store.currentWeek,
                'label':
                    'Tuần này (${WeeklyPlanDates.formatRangeVi(store.currentWeek)})',
              },
              {
                'weekStart': weekNext,
                'label': 'Tuần sau (${WeeklyPlanDates.formatRangeVi(weekNext)})',
              },
            ],
          },
        ),
      ];
    }
    if (conversationId == 'conv-c-1') {
      return [
        const AiMessage(
          id: 'cm-0',
          role: 'USER',
          content: 'Lên giáo án tập và thực đơn tuần cho Nguyễn Trần Phương Thảo Minh Ngọc',
          status: 'COMPLETED',
          createdAt: '2026-12-17T01:00:00Z',
        ),
        AiMessage(
          id: 'cm-1',
          role: 'ASSISTANT',
          content:
              'Đã tổng hợp hồ sơ chấn thương vai nhẹ và tạo hai thẻ đề xuất riêng biệt cho Tập luyện & Dinh dưỡng.\n\nNguồn: [ACSM Shoulder Guideline](https://pubmed.ncbi.nlm.nih.gov/123456/)',
          status: 'COMPLETED',
          createdAt: '2026-12-17T01:00:10Z',
          coachAction: {
            'type': 'PLAN_RESULTS',
            'memberName': 'Nguyễn Trần Phương Thảo Minh Ngọc',
            'weekStart': store.nextWeek,
            'results': [
              {
                'id': 'proposal-tr',
                'kind': 'TRAINING',
                'title': 'Giáo án Phục hồi vai AI',
                'weekStart': store.nextWeek,
                'status': 'PROPOSED',
              },
              {
                'id': 'draft-nu-1',
                'kind': 'NUTRITION',
                'title': 'Thực đơn Giàu Đạm AI',
                'weekStart': store.nextWeek,
                'status': 'OPEN',
              },
            ],
          },
        ),
      ];
    }
    return const [
      AiMessage(
        id: 'mm-0',
        role: 'USER',
        content: 'Nghỉ giữa hiệp bao lâu để tăng cơ tốt và gợi ý buổi tập chân?',
        status: 'COMPLETED',
        createdAt: '2026-12-17T01:00:00Z',
      ),
      AiMessage(
        id: 'mm-1',
        role: 'ASSISTANT',
        content:
            'Nghỉ 90–120 giây giữa các hiệp giúp tối ưu khối lượng tạ và phì đại cơ.\n\nNguồn: [ACSM Resistance Progression](https://pubmed.ncbi.nlm.nih.gov/999001/)',
        status: 'COMPLETED',
        createdAt: '2026-12-17T01:00:10Z',
        workoutSuggestion: AiWorkoutSuggestion(
          title: 'Buổi tập chân từ AI',
          exercises: [
            AiWorkoutExercise(name: 'Goblet Squat', sets: 3, reps: '10-12'),
            AiWorkoutExercise(name: 'Romanian Deadlift', sets: 3, reps: '10'),
          ],
        ),
      ),
    ];
  }

  @override
  Future<AiConversation> rename(String conversationId, String title) async =>
      AiConversation(
        id: conversationId,
        title: title,
        createdAt: '2026-12-17T01:00:00Z',
        updatedAt: '2026-12-17T01:00:00Z',
      );

  @override
  Future<void> delete(String conversationId) async {}

  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientMessageId,
  ) {
    if (mode == _AiReplyMode.pendingThenError) {
      pendingCompleter = Completer<AiAnswerResult>();
      return pendingCompleter!.future;
    }
    throw UnimplementedError();
  }
}

class _PhaseFStore implements HttpClientAdapter {
  _PhaseFStore({required this.currentWeek, required this.nextWeek});

  final String currentWeek;
  final String nextWeek;
  bool hasDraftForMember = true;
  bool hasNutritionDraftForMember = true;
  bool hasExistingProposalDraft = true;
  bool nutritionDraftPublished = false;

  Map<String, dynamic> get _publishedNutrition => {
    'id': 'mp-next-1',
    'title': 'Thực đơn Hiện hành (Tuần kiểm thử)',
    'notes': 'Không dùng hải sản có vỏ. Ưu tiên 120g đạm/ngày.',
    'status': 'ACTIVE',
    'version': 1,
    'revision': 1,
    'weekStart': nextWeek,
    'weekEnd': WeeklyPlanDates.weekEndFor(nextWeek),
    'items': [
      {
        'day': 1,
        'meal': 'BREAKFAST',
        'foodId': 'food-1',
        'foodName': 'Yến mạch & Sữa chua Hy Lạp',
        'grams': 150,
        'kcalPer100g': 210,
      },
      {
        'day': 1,
        'meal': 'LUNCH',
        'foodId': 'food-2',
        'foodName': 'Ức gà áp chảo & Cơm gạo lứt',
        'grams': 200,
        'kcalPer100g': 165,
      },
    ],
  };

  Map<String, dynamic> get _publishedTraining => {
    'id': 'pub-tr-1',
    'title': 'Giáo án Hiện hành (Tuần kiểm thử)',
    'goal': 'Phục hồi vai & ổn định',
    'status': 'ACTIVE',
    'version': 2,
    'revision': 2,
    'weekStart': nextWeek,
    'weekEnd': WeeklyPlanDates.weekEndFor(nextWeek),
    'days': [
      {
        'dayNumber': 1,
        'scheduledDate': nextWeek,
        'title': 'Buổi 1: Thân dưới & Lưng',
        'notes': 'Khởi động vai kỹ trước khi tập.',
        'exercises': [
          {
            'exerciseId': 'ex-1',
            'exerciseName': 'Goblet Squat (Controlled)',
            'displayOrder': 1,
            'sets': 3,
            'reps': '10-12',
            'restSeconds': 90,
          },
        ],
      },
    ],
  };

  Map<String, dynamic> get _draftTraining => {
    'id': 'draft-tr-1',
    'draftId': 'draft-tr-1',
    'memberId': 'member-long',
    'memberName': 'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
    'kind': 'TRAINING',
    'weekStart': nextWeek,
    'weekEnd': WeeklyPlanDates.weekEndFor(nextWeek),
    'source': 'AI',
    'status': 'OPEN',
    'revision': 1,
    'summary': 'Ưu tiên biên độ an toàn cho khớp vai trái.',
    'healthWarnings': const [
      {'severity': 'WARN', 'message': 'Hội viên có tiền sử đau khớp vai trái.'},
    ],
    'sources': const [
      {'title': 'ACSM Shoulder Guideline', 'url': 'https://pubmed.ncbi.nlm.nih.gov/123456/'},
    ],
    'payload': _publishedTraining,
  };

  Map<String, dynamic> get _draftNutrition => {
    'id': 'draft-nu-1',
    'draftId': 'draft-nu-1',
    'memberId': 'member-long',
    'memberName': 'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
    'kind': 'NUTRITION',
    'weekStart': nextWeek,
    'weekEnd': WeeklyPlanDates.weekEndFor(nextWeek),
    'source': 'AI',
    'status': 'OPEN',
    'revision': 1,
    'summary': 'Đủ 120g đạm mỗi ngày, tránh dị ứng hải sản.',
    'healthWarnings': const [
      {'severity': 'WARN', 'message': 'Hội viên dị ứng tôm/cua biển.'},
    ],
    'sources': const [
      {'title': 'ISSN Protein Position Stand', 'url': 'https://pubmed.ncbi.nlm.nih.gov/888002/'},
    ],
    'payload': {
      'title': 'Thực đơn Giàu Đạm AI',
      'notes': 'Không dùng hải sản có vỏ.',
      'items': [
        {
          'day': 1,
          'meal': 'BREAKFAST',
          'foodId': 'food-1',
          'foodName': 'Yến mạch & Sữa chua Hy Lạp',
          'grams': 150,
          'kcalPer100g': 210,
        },
      ],
    },
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? data;
    final p = options.path;
    if (p == '/training-plans/me/active') {
      data = _publishedTraining;
    } else if (p == '/training-plans/me/history' ||
        p == '/exercises' ||
        p == '/notifications' ||
        p == '/coach/members/member-long/training-plans' ||
        p == '/coach/members/member-long/training-plans/history') {
      data = p == '/exercises'
          ? [
              {'id': 'ex-1', 'name': 'Goblet Squat (Controlled)', 'status': 'ACTIVE'},
            ]
          : <Object>[];
    } else if (p == '/nutrition-foods') {
      data = [
        {'id': 'food-1', 'name': 'Yến mạch & Sữa chua Hy Lạp', 'kcalPer100g': 210, 'active': true},
        {'id': 'food-2', 'name': 'Ức gà áp chảo & Cơm gạo lứt', 'kcalPer100g': 165, 'active': true},
      ];
    } else if (p == '/meal-plans/me') {
      data = [_publishedNutrition];
    } else if (p == '/coaching/relationships/me/current') {
      data = {'coachName': 'HLV Lê Minh Tuấn'};
    } else if (p == '/coach/members/member-long/weekly-plans') {
      final kind = (options.queryParameters['kind'] ?? 'TRAINING').toString();
      if (kind == 'NUTRITION') {
        data = {
          'relationshipId': 'rel-1',
          'relationshipStatus': 'ACTIVE',
          'member': {
            'memberId': 'member-long',
            'memberName': 'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
            'relationshipStatus': 'ACTIVE',
          },
          'kind': 'NUTRITION',
          'weekStart': nextWeek,
          'weekEnd': WeeklyPlanDates.weekEndFor(nextWeek),
          'isCurrentWeek': false,
          'isFutureWeek': true,
          'isEditable': true,
          'canCopyPreviousWeek': true,
          'published': _publishedNutrition,
          'draft': hasNutritionDraftForMember ? _draftNutrition : null,
        };
      } else {
        data = {
          'relationshipId': 'rel-1',
          'relationshipStatus': 'ACTIVE',
          'member': {
            'memberId': 'member-long',
            'memberName': 'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
            'relationshipStatus': 'ACTIVE',
          },
          'kind': 'TRAINING',
          'weekStart': nextWeek,
          'weekEnd': WeeklyPlanDates.weekEndFor(nextWeek),
          'isCurrentWeek': false,
          'isFutureWeek': true,
          'isEditable': true,
          'canCopyPreviousWeek': true,
          'published': _publishedTraining,
          'draft': hasDraftForMember ? _draftTraining : null,
        };
      }
    } else if (p == '/coach/ai-plans/proposal-tr') {
      data = {
        ..._draftTraining,
        'id': 'proposal-tr',
        'draftId': null,
        'status': 'PROPOSED',
        'hasExistingDraft': hasExistingProposalDraft,
      };
    } else if (p == '/coach/ai-plans/draft-nu-1') {
      data = {
        ..._draftNutrition,
        'status': nutritionDraftPublished ? 'SENT' : 'OPEN',
      };
    } else if (p.startsWith('/coach/weekly-plan-drafts/') && p.endsWith('/preview')) {
      data = {
        'draft': _draftNutrition,
        'member': {
          'memberId': 'member-long',
          'fullName': 'Nguyễn Trần Phương Thảo Minh Ngọc (Học viên nâng cao)',
          'fitnessGoal': 'Phục hồi khớp vai & tăng cơ',
          'dietaryPreferences': 'Dị ứng hải sản có vỏ (tôm/cua biển)',
        },
        'kind': 'NUTRITION',
        'weekStart': nextWeek,
        'weekEnd': WeeklyPlanDates.weekEndFor(nextWeek),
        'weekLabel': WeeklyPlanDates.formatRangeVi(nextWeek),
        'currentPublished': _publishedNutrition,
        'healthWarnings': const [
          {
            'severity': 'WARNING',
            'code': 'ALLERGY_SHELLFISH',
            'message': 'Hội viên dị ứng tôm/cua biển — kiểm tra kỹ nguồn đạm thay thế trước khi gửi.',
          },
        ],
        'hasBlockingDanger': false,
        'isEmpty': false,
        'canPublish': true,
      };
    } else if (p.startsWith('/coach/weekly-plan-drafts/') && p.endsWith('/publish')) {
      nutritionDraftPublished = true;
      data = {
        'draft': {..._draftNutrition, 'status': 'SENT'},
        'published': _publishedNutrition,
        'alreadyPublished': false,
      };
    } else {
      data = null;
    }

    return ResponseBody.fromString(
      jsonEncode({'data': data}),
      200,
      headers: {Headers.contentTypeHeader: ['application/json']},
    );
  }

  @override
  void close({bool force = false}) {}
}
