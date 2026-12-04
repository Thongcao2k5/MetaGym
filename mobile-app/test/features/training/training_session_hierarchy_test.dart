import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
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
              isCustom: true,
            ),
          ],
        );

        expect(encoded, isNotNull);
        expect(encoded, contains(kSessionMetaMarker));
        expect(encoded, contains(kCustomExercisesMarker));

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

          // Overview exercise card shows only number, name, and sets/reps (no inline details or muscle text).
          expect(find.text('01'), findsNWidgets(2));
          expect(find.text('Đẩy tạ đòn đứng qua đầu'), findsOneWidget);
          expect(find.text('3 hiệp · 10 lần'), findsOneWidget);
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
          expect(find.text('Hướng dẫn thực hiện'), findsOneWidget);
          expect(find.text('2 bước'), findsOneWidget);
          expect(find.text('Lưu ý an toàn'), findsOneWidget);
          expect(find.text('Ghi chú của Coach'), findsOneWidget);
          final detailListScrollable = find.byType(Scrollable).last;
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
  });
}
