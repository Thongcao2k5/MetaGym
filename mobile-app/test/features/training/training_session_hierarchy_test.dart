import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/catalog/presentation/exercise_video_player.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/plan_exercise_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/training_plan_content.dart';

class _FakeCoachTrainingService implements CoachTrainingService {
  _FakeCoachTrainingService(this.exercises);

  final List<CatalogItem> exercises;
  Map<String, Object?>? lastCreatedPayload;
  Map<String, Object?>? lastUpdatedPayload;

  @override
  Future<List<CoachMemberSummary>> getMembers() async => const [];

  @override
  Future<List<CatalogItem>> getExercises() async => exercises;

  @override
  Future<TrainingPlan> create(
    String memberId,
    Map<String, Object?> body,
  ) async {
    lastCreatedPayload = body;
    return TrainingPlan(
      id: 'created-plan',
      title: body['title'] as String? ?? 'Plan',
      status: 'DRAFT',
      version: 1,
    );
  }

  @override
  Future<TrainingPlan> update(String id, Map<String, Object?> body) async {
    lastUpdatedPayload = body;
    return TrainingPlan(
      id: id,
      title: body['title'] as String? ?? 'Plan',
      status: 'DRAFT',
      version: 1,
    );
  }

  @override
  Future<TrainingPlan> getPlan(String id) async => throw UnimplementedError();

  @override
  Future<List<TrainingPlan>> getPlans(String memberId) async => const [];

  @override
  Future<TrainingPlan> publish(String id) async => throw UnimplementedError();
}

void main() {
  group('Session metadata codec & chronological sorting', () {
    test(
      'encodeDayNotesWithMetadata & decodeDayNotesMetadata round-trip cleanly without leaking markers',
      () {
        final encoded = encodeDayNotesWithMetadata(
          'Khởi động kỹ trước buổi tập.',
          sessionMeta: const TrainingSessionMeta(
            period: TrainingSessionPeriod.morning,
            scheduledTime: '06:30',
            focusKey: 'chest,core',
          ),
          customExercises: const [
            TrainingExercise(
              exerciseId: 'custom-1-1',
              exerciseName: 'Chạy bộ nhẹ trên máy',
              displayOrder: 1,
              sets: 1,
              durationSeconds: 1200,
              notes: 'Giữ nhịp tim 135 bpm',
              instructions:
                  'Bước 1: Đi bộ khởi động 3 phút.\nBước 2: Chạy nhịp ổn định 17 phút.',
              videoUrl: 'https://youtu.be/dQw4w9WgXcQ',
              isCustom: true,
            ),
          ],
        );

        expect(encoded, isNotNull);
        expect(encoded, contains(kSessionMetaMarker));
        expect(encoded, contains(kCustomExercisesMarker));
        expect(encoded, contains('"ins"'));
        expect(encoded, contains('"v"'));

        final decoded = decodeDayNotesMetadata(encoded, 5);
        expect(decoded.displayNotes, equals('Khởi động kỹ trước buổi tập.'));
        expect(decoded.displayNotes, isNot(contains(kSessionMetaMarker)));
        expect(decoded.displayNotes, isNot(contains(kCustomExercisesMarker)));
        expect(decoded.sessionMeta.period, equals(TrainingSessionPeriod.morning));
        expect(decoded.sessionMeta.scheduledTime, equals('06:30'));
        expect(decoded.sessionMeta.focusKey, equals('chest,core'));
        expect(decoded.customExercises, hasLength(1));
        expect(
          decoded.customExercises.first.exerciseName,
          equals('Chạy bộ nhẹ trên máy'),
        );
        expect(
          decoded.customExercises.first.instructions,
          equals(
            'Bước 1: Đi bộ khởi động 3 phút.\nBước 2: Chạy nhịp ổn định 17 phút.',
          ),
        );
        expect(
          decoded.customExercises.first.videoUrl,
          equals('https://youtu.be/dQw4w9WgXcQ'),
        );

        final parsedFromJson = TrainingExercise.fromJson(const {
          'exerciseId': 'ex-1',
          'exerciseName': 'Bench Press',
          'displayOrder': 1,
          'videoUrl': 'https://cdn.example.com/bench.mp4',
        });
        expect(parsedFromJson.videoUrl, 'https://cdn.example.com/bench.mp4');
      },
    );

    test(
      'TrainingPlan.daysForDate sorts morning session before afternoon and untitled sessions regardless of dayNumber',
      () {
        final untitledAfternoon = TrainingDay(
          dayNumber: 5, // Friday session 1
          title: '[TEST] Training 4',
          notes: encodeDayNotesWithMetadata(
            null,
            sessionMeta: const TrainingSessionMeta(
              period: TrainingSessionPeriod.afternoon,
              scheduledTime: '17:30',
            ),
          ),
          exercises: const [
            TrainingExercise(
              exerciseId: 'ex-ohp',
              exerciseName: 'Đẩy tạ đòn đứng qua đầu',
              displayOrder: 1,
              sets: 3,
              reps: '10',
            ),
          ],
        );
        final morningSession = TrainingDay(
          dayNumber: 12, // Friday session 2
          title: 'Cardio & Core sáng',
          notes: encodeDayNotesWithMetadata(
            'Uống 300ml nước trước khi chạy.',
            sessionMeta: const TrainingSessionMeta(
              period: TrainingSessionPeriod.morning,
              scheduledTime: '06:30',
              focusKey: 'cardio,core',
            ),
          ),
          exercises: const [
            TrainingExercise(
              exerciseId: 'ex-plank',
              exerciseName: 'Plank cơ bản',
              displayOrder: 1,
              sets: 3,
              durationSeconds: 45,
            ),
          ],
        );

        final plan = TrainingPlan(
          id: 'plan-1',
          title: 'Giáo trình 2 buổi',
          status: 'ACTIVE',
          version: 1,
          days: [untitledAfternoon, morningSession],
        );

        // 2026-12-04 is Friday (weekday = 5)
        final friday = DateTime(2026, 12, 4);
        final ordered = plan.daysForDate(friday);

        expect(ordered, hasLength(2));
        expect(ordered[0].title, equals('Cardio & Core sáng'));
        expect(ordered[0].sessionScheduleBadge, equals('Buổi sáng · 06:30'));
        expect(ordered[1].title, equals('[TEST] Training 4'));
        expect(ordered[1].sessionScheduleBadge, equals('Buổi chiều · 17:30'));
      },
    );
  });

  group('Session → Exercise visual hierarchy & number-only exercise header', () {
    final catalog = {
      'ex-ohp': const CatalogItem(
        id: 'ex-ohp',
        name: 'Đẩy tạ đòn đứng qua đầu',
        targetMuscles: ['Vai', 'Vai trước', 'Tay sau', 'Cơ trọng tâm'],
        instructions: 'Bước 1: Nắm thanh đòn.\nBước 2: Đẩy thẳng qua đầu.',
        safetyNotes: 'Siết chặt cơ mông và cơ bụng.',
      ),
      'ex-plank': const CatalogItem(
        id: 'ex-plank',
        name: 'Plank cơ bản',
        targetMuscles: ['Bụng', 'Cơ trọng tâm'],
        instructions: 'Giữ lưng thẳng song song mặt sàn.',
      ),
    };

    testWidgets(
      'renders hierarchical session cards with time period badges, number-only exercise headers (no target-muscle text), and zero overflow at 375x812 @ 1.3x',
      (tester) async {
        final todayWeekday = DateTime.now().weekday;
        final morningDay = TrainingDay(
          dayNumber: DateTime.daysPerWeek + todayWeekday,
          title: 'Cardio & Core buổi sáng',
          notes: encodeDayNotesWithMetadata(
            null,
            sessionMeta: const TrainingSessionMeta(
              period: TrainingSessionPeriod.morning,
              scheduledTime: '06:30',
              focusKey: 'core',
            ),
          ),
          exercises: const [
            TrainingExercise(
              exerciseId: 'ex-plank',
              exerciseName: 'Plank cơ bản',
              displayOrder: 1,
              sets: 3,
              durationSeconds: 45,
            ),
          ],
        );
        final mainDay = TrainingDay(
          dayNumber: todayWeekday,
          title: '[TEST] Training 4',
          notes: encodeDayNotesWithMetadata(
            null,
            sessionMeta: const TrainingSessionMeta(
              period: TrainingSessionPeriod.afternoon,
              scheduledTime: '17:30',
            ),
          ),
          exercises: const [
            TrainingExercise(
              exerciseId: 'ex-ohp',
              exerciseName: 'Đẩy tạ đòn đứng qua đầu',
              displayOrder: 1,
              sets: 3,
              reps: '10',
              restSeconds: 60,
              weightGuidance: '[TEST] light',
              notes: 'Giữ lưng thẳng. https://youtu.be/dQw4w9WgXcQ',
              instructions: 'Bước 1: Nắm thanh đòn.\nBước 2: Đẩy thẳng qua đầu.',
              safetyNotes: 'Siết chặt cơ mông và cơ bụng.',
            ),
          ],
        );

        final plan = TrainingPlan(
          id: 'plan-1',
          title: 'Giáo trình tổng hợp',
          status: 'ACTIVE',
          version: 1,
          days: [mainDay, morningDay],
        );

        TrainingSessionPeriod? tappedSuggestedPeriod;

        for (final theme in [MetaGymTheme.dark, MetaGymTheme.light]) {
          tappedSuggestedPeriod = null;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(theme.brightness),
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(375, 812),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: TrainingPlanContent(
                      plan: plan,
                      catalogById: catalog,
                      useSolidGlassFallback: true,
                      onAddSessionForDate: (_, period) =>
                          tappedSuggestedPeriod = period,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Top plan-title hero card (test_0112 style) is removed from overview.
          expect(find.text('Giáo trình tổng hợp'), findsNothing);
          expect(find.text('Đã công bố · Phiên bản 1'), findsNothing);

          // Both chronological sessions and clear nested exercise sections render.
          expect(find.text('Buổi sáng · 06:30'), findsOneWidget);
          expect(find.text('Buổi chiều · 17:30'), findsOneWidget);
          expect(find.text('DANH SÁCH BÀI TẬP (1)'), findsNWidgets(2));

          // Overview exercise card shows only number, name, sets/reps, and subtle Video pill when present (no inline details or muscle text).
          expect(find.text('01'), findsNWidgets(2));
          expect(find.text('Đẩy tạ đòn đứng qua đầu'), findsOneWidget);
          expect(find.text('3 hiệp · 10 lần'), findsOneWidget);
          expect(find.text('Video'), findsOneWidget);
          expect(find.text('Plank cơ bản'), findsOneWidget);
          expect(find.text('3 hiệp · 45 giây'), findsOneWidget);
          expect(find.text('Hướng dẫn thực hiện'), findsNothing);
          expect(find.text('Lưu ý an toàn'), findsNothing);
          expect(find.text('MỨC TẠ'), findsNothing);
          expect(
            find.text('Vai · Vai trước · Tay sau · Cơ trọng tâm'),
            findsNothing,
          );
          expect(find.text('Bụng · Cơ trọng tâm'), findsNothing);

          // Quick CTA triggers suggestion when a day already has Morning + Afternoon -> suggests Evening.
          final addSessionBtn = find.byKey(
            const Key('plan-detail-add-session-btn'),
          );
          expect(addSessionBtn, findsOneWidget);
          await tester.ensureVisible(addSessionBtn);
          await tester.tap(addSessionBtn);
          await tester.pumpAndSettle();
          expect(tappedSuggestedPeriod, equals(TrainingSessionPeriod.evening));

          // Tapping compact exercise card opens dedicated full PlanExerciseDetailPage.
          final ohpCard = find.byKey(const Key('plan-exercise-card-ex-ohp'));
          await tester.ensureVisible(ohpCard);
          await tester.pumpAndSettle();
          await tester.tap(ohpCard);
          await tester.pumpAndSettle();

          expect(find.text('Chi tiết bài tập'), findsOneWidget);
          expect(find.text('KHỐI LƯỢNG'), findsOneWidget);
          expect(find.text('NGHỈ'), findsOneWidget);
          expect(find.text('MỨC TẠ'), findsOneWidget);
          expect(
            find.byKey(const Key('plan-exercise-video-ex-ohp')),
            findsOneWidget,
          );
          final detailListScrollable = find.byType(Scrollable).last;
          await tester.scrollUntilVisible(
            find.text('Hướng dẫn thực hiện'),
            180,
            scrollable: detailListScrollable,
          );
          expect(find.text('Hướng dẫn thực hiện'), findsOneWidget);
          expect(find.text('2 bước'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('Ghi chú của Coach'),
            180,
            scrollable: detailListScrollable,
          );
          expect(find.text('Lưu ý an toàn'), findsOneWidget);
          expect(find.text('Ghi chú của Coach'), findsOneWidget);
          final externalLinkFinder = find.byKey(
            const Key('plan-exercise-external-link-ex-ohp-0'),
          );
          await tester.scrollUntilVisible(
            externalLinkFinder,
            180,
            scrollable: detailListScrollable,
          );
          expect(externalLinkFinder, findsOneWidget);
          final guideFinder = find.byKey(
            const Key('plan-exercise-guide-ex-ohp'),
          );
          await tester.scrollUntilVisible(
            guideFinder,
            180,
            scrollable: detailListScrollable,
          );
          expect(guideFinder, findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'suggests Thêm buổi sáng (06:30) when day currently has only 1 session and CoachPlanFormPage pre-adds Morning session',
      (tester) async {
        final singleAfternoonDay = TrainingDay(
          dayNumber: DateTime.now().weekday,
          title: '[TEST] Training 4',
          exercises: const [
            TrainingExercise(
              exerciseId: 'ex-ohp',
              exerciseName: 'Đẩy tạ đòn đứng qua đầu',
              displayOrder: 1,
              sets: 3,
              reps: '10',
            ),
          ],
        );
        final plan = TrainingPlan(
          id: 'plan-1',
          title: '[TEST] Training 4',
          status: 'ACTIVE',
          version: 1,
          days: [singleAfternoonDay],
        );

        DateTime? selectedDate;
        TrainingSessionPeriod? suggestedPeriod;

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: TrainingPlanContent(
                  plan: plan,
                  catalogById: catalog,
                  useSolidGlassFallback: true,
                  onAddSessionForDate: (date, period) {
                    selectedDate = date;
                    suggestedPeriod = period;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Thêm buổi sáng (06:30)'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('plan-detail-add-session-btn')),
        );
        await tester.tap(find.byKey(const Key('plan-detail-add-session-btn')));
        await tester.pumpAndSettle();

        expect(selectedDate, isNotNull);
        expect(suggestedPeriod, equals(TrainingSessionPeriod.morning));

        // Open CoachPlanFormPage with addSessionWithPeriod: morning and verify pre-created Morning tab
        final service = _FakeCoachTrainingService(catalog.values.toList());
        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: CoachPlanFormPage(
              memberId: 'member-1',
              service: service,
              plan: plan,
              useSolidGlassFallback: true,
              initialWeekday: singleAfternoonDay.recurringWeekday,
              addSessionWithPeriod: TrainingSessionPeriod.morning,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Session tab 1 is pre-configured with Sáng · 06:30 and period chip 'Sáng' is active!
        expect(find.text('Sáng · 06:30'), findsOneWidget);
        expect(find.text('06:30'), findsOneWidget);
        expect(find.text('THÔNG TIN BUỔI TẬP'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PlanExerciseDetailPage omits sessionTitle header, embeds inline ExerciseVideoPlayer for library & custom exercises, and renders long custom instructions without overflow at 375x812 @ 1.3x',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const libraryExercise = TrainingExercise(
          exerciseId: 'ex-bench',
          exerciseName: 'Hít đất cơ bản',
          displayOrder: 2,
          sets: 3,
          reps: '10-12',
          durationSeconds: 40,
          restSeconds: 30,
          weightGuidance: '0',
        );
        const libraryCatalog = CatalogItem(
          id: 'ex-bench',
          name: 'Hít đất cơ bản',
          targetMuscles: ['Ngực', 'Vai', 'Tay', 'Bụng'],
          instructions: 'Bước 1: Chống tay.\nBước 2: Hạ ngực.',
          videoUrl: 'https://youtu.be/dQw4w9WgXcQ',
        );
        const customExercise = TrainingExercise(
          exerciseId: 'custom-1-1',
          exerciseName: 'Hít đất kim cương chậm',
          displayOrder: 2,
          sets: 3,
          reps: '15',
          instructions:
              'Bước 1: Đặt hai bàn tay sát nhau tạo hình kim cương.\nBước 2: Hạ ngực chậm trong 3 giây.\nBước 3: Đẩy mạnh lên và siết tay sau.',
          videoUrl: 'https://www.youtube.com/shorts/dQw4w9WgXcQ',
          notes: 'Giữ thân người thẳng từ đầu tới gót chân.',
          isCustom: true,
        );
        const customTikTokExercise = TrainingExercise(
          exerciseId: 'custom-1-2',
          exerciseName: 'Plank kéo tạ ngoài thư viện',
          displayOrder: 3,
          sets: 3,
          durationSeconds: 45,
          videoUrl: 'https://www.tiktok.com/@metagym/video/123456',
          isCustom: true,
        );

        for (final theme in [MetaGymTheme.dark, MetaGymTheme.light]) {
          // 1. Library exercise with sessionTitle = 'Ngực'
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('detail-lib-${theme.brightness}'),
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(375, 812),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: const PlanExerciseDetailPage(
                  exercise: libraryExercise,
                  orderNumber: 1,
                  catalogItem: libraryCatalog,
                  sessionTitle: 'Ngực',
                  sessionScheduleBadge: 'Buổi chiều · 17:30',
                  useSolidGlassFallback: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Ngực'), findsNothing);
          expect(find.text('Buổi chiều · 17:30'), findsOneWidget);
          // Redesigned KHỐI LƯỢNG 2-tier Bento tokens render cleanly at large size (no FittedBox squeezing).
          expect(find.text('KHỐI LƯỢNG'), findsOneWidget);
          expect(find.text('hiệp'), findsOneWidget);
          expect(find.text('10-12'), findsOneWidget);
          expect(find.text('lần'), findsOneWidget);
          expect(find.text('40'), findsOneWidget);
          expect(find.text('giây'), findsOneWidget);
          expect(find.text('30 giây'), findsOneWidget);
          expect(find.text('0'), findsOneWidget);
          expect(
            find.byKey(const Key('plan-exercise-video-ex-bench')),
            findsOneWidget,
          );
          expect(find.byType(ExerciseVideoPlayer), findsOneWidget);
          final detailScroll = find.byType(Scrollable).first;
          final guideBtn = find.byKey(
            const Key('plan-exercise-guide-ex-bench'),
          );
          await tester.scrollUntilVisible(
            guideBtn,
            200,
            scrollable: detailScroll,
          );
          expect(guideBtn, findsOneWidget);
          expect(
            find.text('Mở chi tiết trong thư viện bài tập'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // 2. Custom exercise with dedicated videoUrl + long multi-line instructions
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('detail-custom-${theme.brightness}'),
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(375, 812),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: const PlanExerciseDetailPage(
                  exercise: customExercise,
                  orderNumber: 2,
                  sessionTitle: 'Ngực',
                  sessionScheduleBadge: 'Buổi sáng · 06:30',
                  useSolidGlassFallback: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Ngực'), findsNothing);
          expect(find.text('Buổi sáng · 06:30'), findsOneWidget);
          expect(find.text('Ngoài thư viện'), findsOneWidget);
          expect(
            find.byKey(const Key('plan-exercise-video-custom-1-1')),
            findsOneWidget,
          );
          expect(find.byType(ExerciseVideoPlayer), findsOneWidget);
          expect(
            find.byKey(const Key('plan-exercise-video-external-custom-1-1')),
            findsOneWidget,
          );
          expect(find.text('Mở video ngoài'), findsOneWidget);
          final customScroll = find.byType(Scrollable).first;
          await tester.scrollUntilVisible(
            find.text('3 bước'),
            180,
            scrollable: customScroll,
          );
          expect(find.text('Hướng dẫn thực hiện'), findsOneWidget);
          expect(find.text('3 bước'), findsOneWidget);
          expect(
            find.byKey(const Key('plan-exercise-guide-custom-1-1')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);

          // 3. Custom exercise with non-streamable external link (TikTok) renders clean external video card instead of ExerciseVideoPlayer
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('detail-tiktok-${theme.brightness}'),
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(375, 812),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: const PlanExerciseDetailPage(
                  exercise: customTikTokExercise,
                  orderNumber: 3,
                  sessionScheduleBadge: 'Buổi chiều · 17:30',
                  useSolidGlassFallback: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('plan-exercise-video-card-custom-1-2')),
            findsOneWidget,
          );
          expect(find.byType(ExerciseVideoPlayer), findsNothing);
          expect(find.text('Mở video ngoài'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'CoachPlanFormPage renders segmented period bar, modal muscle picker, clean exercise section, and custom video URL above long instructions at 375x812 @ 1.3x',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final theme in [MetaGymTheme.dark, MetaGymTheme.light]) {
          final service = _FakeCoachTrainingService(catalog.values.toList());
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('form-${theme.brightness}'),
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(375, 812),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: CoachPlanFormPage(
                  memberId: 'member-1',
                  memberName: 'Nguyễn Minh Quân',
                  service: service,
                  useSolidGlassFallback: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // (3) Plan info card completely removed
          expect(find.text('Thông tin giáo trình'), findsNothing);
          expect(find.byKey(const Key('plan-title')), findsNothing);
          expect(find.byKey(const Key('plan-goal')), findsNothing);

          // (6) No empty-state notice and no day-level notes field
          expect(find.textContaining('chưa có bài tập'), findsNothing);
          expect(find.text('Ghi chú buổi tập (tùy chọn)'), findsNothing);

          final formScroll = find
              .descendant(
                of: find.byKey(const Key('coach-plan-form-list')),
                matching: find.byType(Scrollable),
              )
              .first;

          // (4) 4 period segments sit in 1 compact horizontal row + compact time picker
          final morningSeg = find.byKey(
            const Key('plan-session-period-0-0-morning'),
          );
          await tester.scrollUntilVisible(
            morningSeg,
            160,
            scrollable: formScroll,
          );
          await tester.pumpAndSettle();
          final noonSeg = find.byKey(
            const Key('plan-session-period-0-0-noon'),
          );
          final afternoonSeg = find.byKey(
            const Key('plan-session-period-0-0-afternoon'),
          );
          final eveningSeg = find.byKey(
            const Key('plan-session-period-0-0-evening'),
          );
          final rowY = tester.getTopLeft(morningSeg).dy;
          expect(tester.getTopLeft(noonSeg).dy, equals(rowY));
          expect(tester.getTopLeft(afternoonSeg).dy, equals(rowY));
          expect(tester.getTopLeft(eveningSeg).dy, equals(rowY));
          expect(
            find.byKey(const Key('plan-session-time-0-0')),
            findsOneWidget,
          );

          // (5) Inline MuscleFocusPicker replaced by compact button opening modal dialog
          expect(find.byType(MuscleFocusPicker), findsNothing);
          final muscleBtn = find.byKey(
            const Key('plan-day-muscle-picker-btn-0-0'),
          );
          await tester.scrollUntilVisible(
            muscleBtn,
            160,
            scrollable: formScroll,
          );
          await tester.ensureVisible(muscleBtn);
          await tester.pumpAndSettle();
          await tester.tap(muscleBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('plan-day-muscle-picker-0-0')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const Key('plan-day-muscle-picker-done')));
          await tester.pumpAndSettle();
          expect(find.byType(MuscleFocusPicker), findsNothing);

          // (6) Delete initial empty library row -> verify NO empty-state notice and NO day-level notes field
          final deleteInitialEx = find.byTooltip('Xóa bài tập').first;
          await tester.scrollUntilVisible(
            deleteInitialEx,
            160,
            scrollable: formScroll,
          );
          await tester.ensureVisible(deleteInitialEx);
          await tester.pumpAndSettle();
          await tester.tap(deleteInitialEx);
          await tester.pumpAndSettle();
          expect(find.textContaining('chưa có bài tập'), findsNothing);
          expect(find.text('Ghi chú buổi tập (tùy chọn)'), findsNothing);

          // (7) & (8) Custom exercise has videoUrl above multi-line instructions above notes
          final customBtn = find.byKey(
            const Key('plan-add-custom-exercise-0'),
          );
          await tester.scrollUntilVisible(
            customBtn,
            180,
            scrollable: formScroll,
          );
          await tester.ensureVisible(customBtn);
          await tester.pumpAndSettle();
          await tester.tap(customBtn);
          await tester.pumpAndSettle();

          final customName = find.byKey(
            const Key('exercise-custom-name-0-0'),
          );
          final customReps = find.byKey(const Key('exercise-reps-0-0'));
          final customVideo = find.byKey(
            const Key('exercise-video-url-0-0'),
          );
          final customIns = find.byKey(
            const Key('exercise-instructions-0-0'),
          );
          final customNotes = find.byKey(
            const Key('exercise-notes-0-0'),
          );
          await tester.scrollUntilVisible(
            customNotes,
            200,
            scrollable: formScroll,
          );
          await tester.pumpAndSettle();

          expect(
            tester.getTopLeft(customVideo).dy,
            lessThan(tester.getTopLeft(customIns).dy),
          );
          expect(
            tester.getTopLeft(customIns).dy,
            lessThan(tester.getTopLeft(customNotes).dy),
          );

          await tester.enterText(customName, 'Hít đất nghiêng');
          await tester.enterText(customReps, '12');
          await tester.enterText(
            customVideo,
            'https://youtu.be/dQw4w9WgXcQ',
          );
          await tester.enterText(
            customIns,
            'Bước 1: Đặt tay lên ghế.\nBước 2: Hạ ngực sát mép ghế.',
          );
          await tester.enterText(customNotes, 'Giữ lưng thẳng');

          await tester.scrollUntilVisible(
            find.text('Lưu bản nháp'),
            240,
            scrollable: formScroll,
          );
          await tester.ensureVisible(find.text('Lưu bản nháp'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Lưu bản nháp'));
          await tester.pumpAndSettle();

          expect(service.lastCreatedPayload, isNotNull);
          expect(
            service.lastCreatedPayload?['title'],
            'Giáo trình Nguyễn Minh Quân',
          );
          final savedDay =
              (service.lastCreatedPayload?['days'] as List).first as Map;
          final decoded = decodeDayNotesMetadata(
            savedDay['notes'] as String?,
            1,
          );
          expect(decoded.customExercises, hasLength(1));
          expect(
            decoded.customExercises.first.videoUrl,
            'https://youtu.be/dQw4w9WgXcQ',
          );
          expect(
            decoded.customExercises.first.instructions,
            'Bước 1: Đặt tay lên ghế.\nBước 2: Hạ ngực sát mép ghế.',
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
