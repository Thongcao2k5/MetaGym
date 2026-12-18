import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/notifications/domain/notification_models.dart';
import 'package:meta_gym_app/features/notifications/presentation/notification_router.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/member_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_coach_nutrition_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_curriculum_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/widgets/weekly_plan_widgets.dart';
import 'package:provider/provider.dart';

void main() {
  setUp(() {
    WeeklyPlanCache.instance.clearAll();
  });

  group('#02: Concurrency contract & 409 draft form preservation', () {
    testWidgets(
      'CoachPlanFormPage sends expectedDraftId: null + baselinePublishedId and keeps entered form data on 409 DRAFT_CONFLICT',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
        final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);
        final adapter = _Round2DraftContractAdapter(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
          conflictOnSave: true,
        );
        final api = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );

        final baselinePlan = TrainingPlan(
          id: 'pub-base-tr',
          title: 'Giáo án nền tuần',
          status: 'ACTIVE',
          version: 1,
          weekStart: nextWeek,
          days: [
            TrainingDay(
              dayNumber: 1,
              scheduledDate: WeeklyPlanDates.dateForWeekday(nextWeek, 1),
              title: 'Ngày 1 Ngực',
              exercises: const [
                TrainingExercise(
                  exerciseId: 'ex-1',
                  exerciseName: 'Bench Press',
                  displayOrder: 1,
                  sets: 3,
                  reps: '10',
                ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: CoachPlanFormPage(
              memberId: 'member-1',
              memberName: 'Nguyễn Minh Anh',
              service: CoachTrainingApi(api),
              weeklyPlanApi: WeeklyPlanApi(api),
              plan: baselinePlan,
              weekStart: nextWeek,
              draftId: null,
              baselinePublishedId: 'pub-base-tr',
            ),
          ),
        );
        await tester.pumpAndSettle();

        const editedTitle = 'Giáo án 409 phải giữ nguyên dữ liệu';
        await tester.enterText(
          find.byKey(const Key('ai-plan-title')),
          editedTitle,
        );
        await tester.pumpAndSettle();

        final formScroll = find
            .descendant(
              of: find.byKey(const Key('coach-plan-form-list')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('plan-form-save-draft-btn')),
          250,
          scrollable: formScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('plan-form-save-draft-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('plan-form-save-draft-btn')));
        await tester.pumpAndSettle();

        expect(adapter.putDraftBodies, isNotEmpty);
        final body = adapter.putDraftBodies.last;
        expect(body.containsKey('expectedDraftId'), isTrue);
        expect(body['expectedDraftId'], isNull);
        expect(body['baselinePublishedId'], 'pub-base-tr');

        // Form stays open on 409 and entered text is preserved intact.
        await tester.scrollUntilVisible(
          find.byKey(const Key('ai-plan-title')),
          -250,
          scrollable: formScroll,
        );
        expect(find.byKey(const Key('ai-plan-title')), findsOneWidget);
        final titleField = tester.widget<TextField>(
          find.byKey(const Key('ai-plan-title')),
        );
        expect(titleField.controller?.text, editedTitle);
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets(
      'MealPlansPage sends expectedDraftId: null on first save and preserves entered notes/grams on 409 DRAFT_CONFLICT',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
        final adapter = _Round2DraftContractAdapter(
          currentWeek: currentWeek,
          nextWeek: WeeklyPlanDates.adjacentWeekStart(currentWeek, 1),
          conflictOnSave: true,
        );
        final api = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: MealPlansPage(
              memberId: 'member-1',
              memberName: 'Nguyễn Minh Anh',
              editable: true,
              apiClient: api,
              initialWeekStart: currentWeek,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('meal-edit-notes-btn')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('meal-edit-notes-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('meal-edit-notes-btn')));
        await tester.pumpAndSettle();

        const editedNotes = 'Ghi chú giữ nguyên khi lỗi 409 từ Coach khác';
        await tester.enterText(
          find.byKey(const Key('meal-notes-input')),
          editedNotes,
        );
        await tester.tap(find.byKey(const Key('meal-save-notes-btn')));
        await tester.pumpAndSettle();

        expect(adapter.putDraftBodies, isNotEmpty);
        final body = adapter.putDraftBodies.last;
        expect(body.containsKey('expectedDraftId'), isTrue);
        expect(body['expectedDraftId'], isNull);

        // Notes remain preserved on screen after 409!
        await tester.scrollUntilVisible(
          find.textContaining(editedNotes),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.textContaining(editedNotes), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });

  group('#06: Weekly notification deep-linking', () {
    test(
      'resolveNotificationRoute enriches training & nutrition routes with weekStart, planId, kind',
      () {
        const trainingNotif = AppNotification(
          id: 'n-tr-1',
          kind: 'TRAINING_PLAN_UPDATED',
          category: NotificationCategory.training,
          actionRoute: '/member/features/training',
          subjectId: 'plan-next-99',
          metadata: {'weekStart': '2026-12-21', 'kind': 'TRAINING'},
        );
        final resolvedTraining = resolveNotificationRoute(
          trainingNotif,
          UserRole.member,
        );
        final trUri = Uri.parse(resolvedTraining!);
        expect(trUri.path, '/member/features/training');
        expect(trUri.queryParameters['weekStart'], '2026-12-21');
        expect(trUri.queryParameters['planId'], 'plan-next-99');
        expect(trUri.queryParameters['kind'], 'TRAINING');

        const nutritionNotif = AppNotification(
          id: 'n-nu-1',
          kind: 'NUTRITION_GUIDE_UPDATED',
          category: NotificationCategory.training,
          actionRoute: '/member/features/nutrition',
          metadata: {
            'weekStart': '2026-12-21',
            'planId': 'guide-next-88',
            'kind': 'NUTRITION',
          },
        );
        final resolvedNutrition = resolveNotificationRoute(
          nutritionNotif,
          UserRole.member,
        );
        final nuUri = Uri.parse(resolvedNutrition!);
        expect(nuUri.path, '/member/features/nutrition');
        expect(nuUri.queryParameters['weekStart'], '2026-12-21');
        expect(nuUri.queryParameters['planId'], 'guide-next-88');
        expect(nuUri.queryParameters['kind'], 'NUTRITION');

        // Backend query params already present are preserved cleanly.
        const preParameterized = AppNotification(
          id: 'n-tr-2',
          kind: 'TRAINING_PLAN_UPDATED',
          category: NotificationCategory.training,
          actionRoute:
              '/member/features/training?weekStart=2026-12-28&planId=plan-28&kind=TRAINING',
          metadata: {'weekStart': '2026-12-21'},
        );
        final keptUri = Uri.parse(
          resolveNotificationRoute(preParameterized, UserRole.member)!,
        );
        expect(keptUri.queryParameters['weekStart'], '2026-12-28');
        expect(keptUri.queryParameters['planId'], 'plan-28');
      },
    );

    testWidgets(
      'MemberCurriculumDetailPage and MemberCoachNutritionPage open directly on initialWeekStart from deep-link',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
        final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);
        final service = _Round2MemberTrainingService(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        );
        final nutAdapter = _Round2MemberNutritionAdapter(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        );
        final api = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: nutAdapter,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<ApiClient>.value(value: api),
              Provider<MemberTrainingService>.value(value: service),
            ],
            child: MaterialApp(
              theme: MetaGymTheme.dark,
              home: MemberCurriculumDetailPage(
                service: service,
                initialWeekStart: nextWeek,
                initialPlanId: 'plan-next',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(service.requestedWeeks, contains(nextWeek));
        expect(find.text('Buổi 1 tuần kế tiếp'), findsOneWidget);
        expect(find.text('TUẦN SAU'), findsOneWidget);

        // Cross-navigate to Nutrition -> preserves nextWeek!
        await tester.tap(find.byTooltip('Thực đơn Coach'));
        await tester.pumpAndSettle();

        expect(nutAdapter.requestedWeeks, contains(nextWeek));
        expect(find.text('Thực đơn Tuần Sau'), findsOneWidget);
      },
    );
  });

  group('#08: Dynamic week labels, future nutrition status, & reciprocal cross-nav', () {
    testWidgets(
      'MetaGymScheduleCalendar dynamically labels TUẦN HIỆN TẠI, TUẦN SAU, TUẦN TRƯỚC and never hardcodes TUẦN NÀY',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final today = DateTime(2026, 12, 16); // Wednesday in 2026-12-14 week
        DateTime selected = today;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => MaterialApp(
              theme: MetaGymTheme.dark,
              home: Scaffold(
                body: MetaGymScheduleCalendar(
                  selectedDate: selected,
                  today: today,
                  mode: MetaGymCalendarMode.week,
                  onSelectDate: (d) => setState(() => selected = d),
                  onModeChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('TUẦN HIỆN TẠI'), findsOneWidget);
        expect(find.text('TUẦN NÀY'), findsNothing);

        // Next week
        await tester.tap(find.byTooltip('Kỳ sau'));
        await tester.pumpAndSettle();
        expect(find.text('TUẦN SAU'), findsOneWidget);

        // Back twice -> previous week
        await tester.tap(find.byTooltip('Kỳ trước'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Kỳ trước'));
        await tester.pumpAndSettle();
        expect(find.text('TUẦN TRƯỚC'), findsOneWidget);
      },
    );

    testWidgets(
      'MemberCoachNutritionPage shows Đã gửi · từ DD/MM on future week and preserves weekStart when cross-navigating to Training',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
        final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);
        final trainingService = _Round2MemberTrainingService(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        );
        final nutAdapter = _Round2MemberNutritionAdapter(
          currentWeek: currentWeek,
          nextWeek: nextWeek,
        );
        final api = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: nutAdapter,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<ApiClient>.value(value: api),
              Provider<MemberTrainingService>.value(value: trainingService),
            ],
            child: MaterialApp(
              theme: MetaGymTheme.dark,
              home: MemberCoachNutritionPage(
                apiClient: api,
                initialWeekStart: nextWeek,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Đã gửi · từ ${WeeklyPlanDates.formatDateVi(nextWeek)}'),
          findsOneWidget,
        );
        expect(find.text('Đang áp dụng'), findsNothing);

        await tester.tap(find.byTooltip('Giáo trình Coach'));
        await tester.pumpAndSettle();
        expect(trainingService.requestedWeeks, contains(nextWeek));
        expect(find.text('Buổi 1 tuần kế tiếp'), findsOneWidget);
      },
    );
  });

  group('UI01–UI07: Dark, Light, Dark-reduced-blur themes, contrast tokens, and zero overflow', () {
    final themes = <(String, ThemeData)>[
      ('Dark', MetaGymTheme.dark),
      ('Light', MetaGymTheme.light),
      ('Dark-ReducedBlur', MetaGymTheme.darkWith(reduceBlur: true)),
    ];
    final viewports = <(String, double, double)>[
      ('375px', 375, 1.0),
      ('768px', 768, 1.0),
      ('375px-textScale1.3', 375, 1.3),
    ];

    for (final (themeName, themeData) in themes) {
      for (final (vpName, width, scale) in viewports) {
        testWidgets(
          'Weekly Coach overview, selector, calendar, CTA & preview render without overflow and valid tokens [$themeName @ $vpName]',
          (tester) async {
            tester.view.physicalSize = Size(width, 900);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
            final colorsExpected = themeData.extension<MetaGymColors>()!;

            final bundle = WeeklyPlanBundle.fromJson({
              'relationshipId': 'rel-1',
              'relationshipStatus': 'ACTIVE',
              'kind': 'TRAINING',
              'weekStart': currentWeek,
              'weekEnd': WeeklyPlanDates.weekEndFor(currentWeek),
              'isCurrentWeek': true,
              'isFutureWeek': false,
              'canCopyPreviousWeek': false,
              'copyDisabledReason': 'Tuần trước chưa có dữ liệu.',
              'previousWeekStart': WeeklyPlanDates.adjacentWeekStart(
                currentWeek,
                -1,
              ),
              'legacyUnmappedCount': 0,
              'hasBlockingDanger': true,
              'published': {
                'id': 'pub-1',
                'title':
                    'Giáo án Siêu Dài Để Kiểm Tra Wrap Text Trên Nhiều Kích Cỡ Màn Hình',
                'version': 2,
                'days': [
                  {
                    'dayNumber': 1,
                    'exercises': [
                      {'exerciseId': 'ex-1', 'exerciseName': 'Bench Press'},
                    ],
                  },
                ],
              },
              'draft': {
                'id': 'draft-1',
                'relationshipId': 'rel-1',
                'memberId': 'm-1',
                'coachId': 'c-1',
                'kind': 'TRAINING',
                'weekStart': currentWeek,
                'weekEnd': WeeklyPlanDates.weekEndFor(currentWeek),
                'status': 'OPEN',
                'source': 'AI',
                'title':
                    'Bản nháp Tuần Chuẩn An Toàn Khớp Gối Và Không Quá Tải Lưng Dưới',
                'revision': 3,
                'payload': {
                  'days': [
                    {
                      'dayNumber': 1,
                      'title': 'Ngày 1',
                      'exercises': [
                        {'exerciseId': 'ex-1', 'exerciseName': 'Squat'},
                      ],
                    },
                  ],
                },
                'healthWarnings': [
                  {
                    'severity': 'DANGER',
                    'code': 'INJURY_CONTRAINDICATION',
                    'message': 'Cảnh báo: Squat xung đột chấn thương gối phải.',
                  },
                  {
                    'severity': 'WARNING',
                    'code': 'TRAINING_SAFETY_UNVERIFIED',
                    'message': 'Lưu ý: Kiểm tra lại khởi động khớp háng.',
                  },
                ],
              },
            });

            final preview = WeeklyPlanPreview(
              draft: bundle.draft!,
              member: const WeeklyPlanMemberSummary(
                memberId: 'm-1',
                fullName: 'Nguyễn Minh Anh',
                fitnessGoal: 'Tăng cơ an toàn khớp gối',
                injuryNotes: 'Đau khớp gối phải',
                dietaryPreferences: 'Dị ứng đậu phộng',
              ),
              kind: WeeklyPlanKind.training,
              weekStart: currentWeek,
              weekEnd: WeeklyPlanDates.weekEndFor(currentWeek),
              weekLabel: WeeklyPlanDates.formatRangeVi(currentWeek),
              currentPublished: bundle.publishedRaw,
              healthWarnings: bundle.draft!.healthWarnings,
              hasBlockingDanger: true,
              isEmpty: false,
              canPublish: true,
            );

            BuildContext? hostContext;
            await tester.pumpWidget(
              MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 900),
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  theme: themeData,
                  home: Scaffold(
                    body: Builder(
                      builder: (ctx) {
                        hostContext = ctx;
                        return SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              WeeklyPlanWeekSelector(
                                weekStart: currentWeek,
                                onWeekChanged: (_) {},
                              ),
                              const SizedBox(height: 12),
                              WeeklyPlanOverviewSection(
                                bundle: bundle,
                                onCreateManual: () {},
                                onCopyPreviousWeek: () {},
                                onOpenDraft: () {},
                                onEditPublished: () {},
                                onPreviewAndSend: () {},
                              ),
                              const SizedBox(height: 12),
                              MetaGymScheduleCalendar(
                                selectedDate: DateTime.now(),
                                mode: MetaGymCalendarMode.week,
                                onSelectDate: (_) {},
                                onModeChanged: (_) {},
                              ),
                              const SizedBox(height: 12),
                              CoachingPrimaryButton(
                                key: const Key('test-enabled-cta'),
                                label: 'Hành động chính',
                                onPressed: () {},
                              ),
                              const SizedBox(height: 8),
                              const CoachingPrimaryButton(
                                key: Key('test-disabled-cta'),
                                label: 'Hành động bị khóa',
                                onPressed: null,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // Live widget tree WCAG check on WeeklyPlanWeekSelector badge pill
            final isLightMode = themeData.brightness == Brightness.light;
            final selectorCardBg = isLightMode
                ? colorsExpected.surface
                : colorsExpected.warmGlassSolidTop;
            final weekBadgeContainer = tester.widget<Container>(
              find
                  .ancestor(
                    of: find.descendant(
                      of: find.byType(WeeklyPlanWeekSelector),
                      matching: find.text('Tuần này'),
                    ),
                    matching: find.byType(Container),
                  )
                  .first,
            );
            final weekBadgeText = tester.widget<Text>(
              find.descendant(
                of: find.byType(WeeklyPlanWeekSelector),
                matching: find.text('Tuần này'),
              ),
            );
            final weekPillFill =
                (weekBadgeContainer.decoration! as BoxDecoration).color!;
            final weekPillEffectiveBg = Color.alphaBlend(
              weekPillFill,
              selectorCardBg,
            );
            expect(
              _contrastRatio(
                weekBadgeText.style!.color!,
                weekPillEffectiveBg,
              ),
              greaterThanOrEqualTo(4.5),
            );

            // UI03: Published overview card uses neutral border, not green/amber card border.
            final publishedBox = tester.widget<Container>(
              find.byKey(const Key('weekly-published-section')),
            );
            final dec = publishedBox.decoration! as BoxDecoration;
            final expectedBorder =
                themeData.brightness == Brightness.light
                ? colorsExpected.border
                : colorsExpected.warmGlassBorder;
            expect(dec.border?.top.color, expectedBorder);

            // UI05: Enabled CTA uses brandOrangeAccessible, Disabled CTA uses theme-adaptive disabled style.
            final enabledBtn = tester.widget<FilledButton>(
              find.descendant(
                of: find.byKey(const Key('test-enabled-cta')),
                matching: find.byType(FilledButton),
              ),
            );
            expect(
              enabledBtn.style?.backgroundColor?.resolve({}),
              MetaGymTheme.brandOrangeAccessible,
            );
            final disabledBtn = tester.widget<FilledButton>(
              find.descendant(
                of: find.byKey(const Key('test-disabled-cta')),
                matching: find.byType(FilledButton),
              ),
            );
            final expectedDisabledBg =
                themeData.brightness == Brightness.light
                ? colorsExpected.surfaceRaised
                : Color.alphaBlend(
                    Colors.white.withValues(alpha: 0.06),
                    colorsExpected.surface,
                  );
            expect(
              disabledBtn.style?.backgroundColor?.resolve({
                WidgetState.disabled,
              }),
              expectedDisabledBg,
            );
            expect(
              disabledBtn.style?.foregroundColor?.resolve({
                WidgetState.disabled,
              }),
              colorsExpected.textSecondary,
            );

            // Open Preview sheet with mixed DANGER + WARNING and verify UI01 & UI07.
            unawaited(
              showWeeklyPlanPreviewSheet(hostContext!, preview: preview),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.text('Cảnh báo'), findsOneWidget);
            final confirm = tester.widget<CoachingPrimaryButton>(
              find.ancestor(of: find.text('Xác nhận gửi'), matching: find.byType(CoachingPrimaryButton)),
            );
            expect(confirm.onPressed, isNotNull);

            expect(find.text('Lưu ý'), findsOneWidget);

            for (final badgeLabel in ['Cảnh báo', 'Lưu ý']) {
              final badgePill = tester.widget<Container>(
                find
                    .ancestor(
                      of: find.descendant(
                        of: find.byType(BottomSheet),
                        matching: find.text(badgeLabel),
                      ),
                      matching: find.byType(Container),
                    )
                    .first,
              );
              final badgeText = tester.widget<Text>(
                find.descendant(
                  of: find.byType(BottomSheet),
                  matching: find.text(badgeLabel),
                ),
              );
              final badgeFill =
                  (badgePill.decoration! as BoxDecoration).color!;
              expect(
                _contrastRatio(badgeText.style!.color!, badgeFill),
                greaterThanOrEqualTo(4.5),
              );
            }
            expect(
              find.descendant(
                of: find.byType(BottomSheet),
                matching: find.textContaining(
                  'Cảnh báo: Squat xung đột chấn thương gối phải.',
                ),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byType(BottomSheet),
                matching: find.textContaining(
                  'Lưu ý: Kiểm tra lại khởi động khớp háng.',
                ),
              ),
              findsOneWidget,
            );
            final confirmBtn = tester.widget<FilledButton>(
              find.descendant(
                of: find.byKey(const Key('weekly-preview-confirm-btn')),
                matching: find.byType(FilledButton),
              ),
            );
            expect(confirmBtn.onPressed, isNotNull);
            expect(
              confirmBtn.style?.backgroundColor?.resolve({}),
              MetaGymTheme.brandOrangeAccessible,
            );

            await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
            await tester.pumpAndSettle();
          },
        );
      }
    }
  });

  group('Round 3 Regressions: copy-previous contract, #08 stat label & WCAG >= 4.5:1', () {
    test(
      'WeeklyPlanApi.copyPreviousWeek sends expectedDraftId, expectedRevision, baselinePublishedId & replaceExisting',
      () async {
        final adapter = _Round3CopyPreviousAdapter();
        final api = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final weeklyApi = WeeklyPlanApi(api);
        await weeklyApi.copyPreviousWeek(
          memberId: 'member-1',
          kind: WeeklyPlanKind.training,
          weekStart: '2026-12-21',
          expectedDraftId: null,
          baselinePublishedId: null,
          replaceExisting: false,
        );
        expect(adapter.lastCopyBody, containsPair('expectedDraftId', null));
        expect(adapter.lastCopyBody, containsPair('baselinePublishedId', null));

        await weeklyApi.copyPreviousWeek(
          memberId: 'member-1',
          kind: WeeklyPlanKind.training,
          weekStart: '2026-12-21',
          expectedDraftId: 'draft-abc',
          expectedRevision: 4,
          baselinePublishedId: 'pub-xyz',
          replaceExisting: true,
        );
        expect(adapter.lastCopyBody, isNotNull);
        expect(adapter.lastCopyBody!['expectedDraftId'], 'draft-abc');
        expect(adapter.lastCopyBody!['expectedRevision'], 4);
        expect(adapter.lastCopyBody!['baselinePublishedId'], 'pub-xyz');
        expect(adapter.lastCopyBody!['replaceExisting'], true);
      },
    );

    testWidgets(
      '#08: MemberCurriculumDetailPage displays week-aware stat label (Tuần sau) instead of hardcoded Tuần này',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
        final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);

        expect(
          WeeklyPlanDates.statPeriodLabelVi(
            DateTime.parse('${currentWeek}T00:00:00'),
            isWeekMode: true,
          ),
          'Tuần này',
        );
        expect(
          WeeklyPlanDates.statPeriodLabelVi(
            DateTime.parse('${nextWeek}T00:00:00'),
            isWeekMode: true,
          ),
          'Tuần sau',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: MemberCurriculumDetailPage(
              initialWeekStart: nextWeek,
              service: _Round2MemberTrainingService(
                currentWeek: currentWeek,
                nextWeek: nextWeek,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tuần sau'), findsWidgets);
        expect(find.text('Tuần này'), findsNothing);
      },
    );

    test('WCAG 2.1 blended contrast >= 4.5:1 on Light & Dark Weekly Coach badges and alert boxes', () {
      final light = MetaGymColors.light;
      final dark = MetaGymColors.dark;

      for (final fg in [
        light.primaryText,
        light.info,
        light.textSecondary,
        light.success,
        light.warning,
        light.error,
      ]) {
        final pillBg = Color.alphaBlend(
          fg.withValues(alpha: 0.05),
          light.surface,
        );
        expect(_contrastRatio(fg, pillBg), greaterThanOrEqualTo(4.5));
      }

      for (final fg in [
        dark.primaryText,
        dark.info,
        dark.textSecondary,
        dark.success,
        dark.warning,
        dark.error,
      ]) {
        final pillBg = Color.alphaBlend(
          fg.withValues(alpha: 0.06),
          dark.warmGlassSolidTop,
        );
        expect(_contrastRatio(fg, pillBg), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(fg, dark.surface), greaterThanOrEqualTo(4.5));
      }
    });

    testWidgets(
      'F-R3: showWeeklyPlanPreviewSheet computes kcal fallback from grams + kcalPer100g, preserves explicit 0, and omits missing kcal',
      (tester) async {
        final preview = WeeklyPlanPreview.fromJson({
          'draft': {
            'id': 'draft-nu-r3',
            'memberId': 'member-1',
            'kind': 'NUTRITION',
            'weekStart': '2026-12-21',
            'weekEnd': '2026-12-27',
            'title': 'Thực đơn kiểm tra kcal preview',
            'revision': 1,
            'payload': {
              'title': 'Thực đơn kiểm tra kcal preview',
              'notes': '',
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
                  'foodName': 'Ức gà áp chảo',
                  'grams': 200,
                  'kcalPer100g': 165,
                  'kcal': 300,
                },
                {
                  'day': 1,
                  'meal': 'SNACK',
                  'foodId': 'food-3',
                  'foodName': 'Trà xanh không đường',
                  'grams': 250,
                  'kcalPer100g': 10,
                  'kcal': 0,
                },
                {
                  'day': 1,
                  'meal': 'DINNER',
                  'foodId': 'food-4',
                  'foodName': 'Nước điện giải',
                  'grams': 120,
                },
                {
                  'day': 2,
                  'meal': 'SNACK',
                  'foodId': 'food-5',
                  'foodName': 'Món thiếu định lượng',
                  'kcalPer100g': 200,
                },
              ],
            },
          },
          'kind': 'NUTRITION',
          'weekStart': '2026-12-21',
          'weekEnd': '2026-12-27',
          'weekLabel': '21/12 – 27/12/2026',
          'healthWarnings': const <Object>[],
          'hasBlockingDanger': false,
          'isEmpty': false,
          'canPublish': true,
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () =>
                      showWeeklyPlanPreviewSheet(context, preview: preview),
                  child: const Text('Mở preview'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Mở preview'));
        await tester.pumpAndSettle();

        expect(find.textContaining('150g (315 kcal)'), findsOneWidget);
        expect(find.textContaining('150g (0 kcal)'), findsNothing);
        expect(find.textContaining('200g (300 kcal)'), findsOneWidget);
        expect(find.textContaining('250g (0 kcal)'), findsOneWidget);
        expect(find.textContaining('Nước điện giải · 120g'), findsOneWidget);
        expect(find.textContaining('120g (0 kcal)'), findsNothing);
        expect(find.textContaining('Món thiếu định lượng'), findsOneWidget);
        expect(
          find.textContaining('Món thiếu định lượng · nullg'),
          findsNothing,
        );
        expect(
          find.textContaining('Món thiếu định lượng (0 kcal)'),
          findsNothing,
        );
      },
    );
  });
}

class _Round2DraftContractAdapter implements HttpClientAdapter {
  _Round2DraftContractAdapter({
    required this.currentWeek,
    required this.nextWeek,
    required this.conflictOnSave,
  });

  final String currentWeek;
  final String nextWeek;
  final bool conflictOnSave;
  final List<Map<String, dynamic>> putDraftBodies = [];

  ResponseBody _json(Object? data, [int status = 200]) => ResponseBody.fromString(
    jsonEncode({'data': data}),
    status,
    headers: {Headers.contentTypeHeader: ['application/json']},
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final method = options.method;
    if (path.endsWith('/exercises') && method == 'GET') {
      return _json(const [
        {
          'id': 'ex-1',
          'name': 'Bench Press',
          'targetMuscles': ['Ngực'],
          'difficulty': 'BEGINNER',
          'status': 'ACTIVE',
        },
      ]);
    }
    if (path.endsWith('/nutrition/foods')) {
      return _json(const [
        {'id': 'food-1', 'name': 'Yến mạch', 'kcalPer100g': 380, 'active': true},
      ]);
    }
    if (path.endsWith('/weekly-plans') && method == 'GET') {
      final week = options.queryParameters['weekStart']?.toString() ?? currentWeek;
      return _json({
        'member': {'memberId': 'member-1', 'fullName': 'Nguyễn Minh Anh'},
        'relationshipId': 'rel-1',
        'relationshipStatus': 'ACTIVE',
        'kind': options.queryParameters['kind']?.toString() ?? 'NUTRITION',
        'weekStart': week,
        'weekEnd': WeeklyPlanDates.weekEndFor(week),
        'isCurrentWeek': week == currentWeek,
        'isFutureWeek': WeeklyPlanDates.isFutureWeek(week),
        'draft': null,
        'published': {
          'id': 'pub-nut-curr',
          'title': 'Thực đơn nền',
          'notes': 'Ghi chú ban đầu',
          'status': 'ACTIVE',
          'weekStart': week,
          'version': 1,
          'items': [
            {
              'day': DateTime.now().weekday,
              'meal': 'BREAKFAST',
              'foodId': 'food-1',
              'foodName': 'Yến mạch',
              'kcalPer100g': 380,
              'grams': 100,
              'kcal': 380,
            },
          ],
        },
        'canCopyPreviousWeek': false,
        'previousWeekStart': WeeklyPlanDates.adjacentWeekStart(week, -1),
        'healthWarnings': const <Object>[],
        'hasBlockingDanger': false,
      });
    }
    if (path.endsWith('/weekly-plans/draft') && method == 'PUT') {
      putDraftBodies.add(Map<String, dynamic>.from(options.data as Map));
      if (conflictOnSave) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {
              'code': 'DRAFT_CONFLICT',
              'message': 'Xung đột phiên bản bản nháp (409).',
            },
          }),
          409,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
    }
    return _json(const <Object>[]);
  }

  @override
  void close({bool force = false}) {}
}

double _channelLum(int c) {
  final v = c / 255.0;
  return v <= 0.03928
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _contrastRatio(Color fg, Color bg) {
  double relLum(Color color) {
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();
    return 0.2126 * _channelLum(r) +
        0.7152 * _channelLum(g) +
        0.0722 * _channelLum(b);
  }

  final l1 = relLum(fg);
  final l2 = relLum(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

class _Round2MemberTrainingService implements MemberTrainingService {
  _Round2MemberTrainingService({
    required this.currentWeek,
    required this.nextWeek,
  });

  final String currentWeek;
  final String nextWeek;
  final List<String?> requestedWeeks = [];

  @override
  Future<TrainingPlan?> getActive({String? weekStart}) async {
    requestedWeeks.add(weekStart);
    if (weekStart == nextWeek) {
      return TrainingPlan(
        id: 'plan-next',
        title: 'Giáo án tuần kế tiếp',
        status: 'ACTIVE',
        version: 1,
        weekStart: nextWeek,
        days: [
          TrainingDay(
            dayNumber: 1,
            scheduledDate: WeeklyPlanDates.dateForWeekday(nextWeek, 1),
            title: 'Buổi 1 tuần kế tiếp',
            exercises: const [
              TrainingExercise(
                exerciseId: 'ex-1',
                exerciseName: 'Incline Press',
                displayOrder: 1,
                sets: 3,
                reps: '10',
              ),
            ],
          ),
        ],
      );
    }
    if (weekStart == currentWeek || weekStart == null) {
      return TrainingPlan(
        id: 'plan-curr',
        title: 'Giáo án tuần hiện tại',
        status: 'ACTIVE',
        version: 1,
        weekStart: currentWeek,
        days: [
          TrainingDay(
            dayNumber: 1,
            scheduledDate: WeeklyPlanDates.dateForWeekday(currentWeek, 1),
            title: 'Buổi 1 tuần hiện tại',
          ),
        ],
      );
    }
    return null;
  }

  @override
  Future<List<TrainingPlan>> getHistory({String? weekStart}) async => const [];

  @override
  Future<TrainingPlan> getPlan(String id) => throw UnimplementedError();
}

class _Round2MemberNutritionAdapter implements HttpClientAdapter {
  _Round2MemberNutritionAdapter({
    required this.currentWeek,
    required this.nextWeek,
  });

  final String currentWeek;
  final String nextWeek;
  final List<String?> requestedWeeks = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/meal-plans/me') {
      final week = options.queryParameters['weekStart']?.toString();
      requestedWeeks.add(week);
      if (week == nextWeek) {
        return ResponseBody.fromString(
          jsonEncode({
            'data': [
              {
                'id': 'mp-next',
                'title': 'Thực đơn Tuần Sau',
                'status': 'ACTIVE',
                'weekStart': nextWeek,
                'items': [
                  {
                    'day': 1,
                    'meal': 'BREAKFAST',
                    'foodId': 'f-1',
                    'foodName': 'Yến mạch',
                    'kcalPer100g': 380,
                    'grams': 120,
                  },
                ],
              },
            ],
          }),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
    }
    return ResponseBody.fromString(
      jsonEncode({'data': const <Object>[]}),
      200,
      headers: {Headers.contentTypeHeader: ['application/json']},
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Round3CopyPreviousAdapter implements HttpClientAdapter {
  Map<String, dynamic>? lastCopyBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/weekly-plans/draft/copy-previous') &&
        options.method == 'POST') {
      lastCopyBody = Map<String, dynamic>.from(options.data as Map);
      return ResponseBody.fromString(
        jsonEncode({
          'data': {
            'draft': {
              'id': 'draft-copied-1',
              'relationshipId': 'rel-1',
              'memberId': 'member-1',
              'coachId': 'coach-1',
              'kind': 'TRAINING',
              'weekStart': '2026-12-21',
              'status': 'OPEN',
              'source': 'COPY_PREVIOUS_WEEK',
              'title': 'Copied Week',
              'payload': {'title': 'Copied Week', 'days': const <Object>[]},
              'revision': 1,
              'healthWarnings': const <Object>[],
            },
            'hasBlockingDanger': false,
          },
        }),
        200,
        headers: {Headers.contentTypeHeader: ['application/json']},
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'data': null}),
      404,
      headers: {Headers.contentTypeHeader: ['application/json']},
    );
  }

  @override
  void close({bool force = false}) {}
}
