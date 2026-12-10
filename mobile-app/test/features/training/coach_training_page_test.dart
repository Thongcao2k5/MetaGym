import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_training_page.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';

void main() {
  testWidgets('creates and edits a draft with a day and catalog exercise', (
    tester,
  ) async {
    final service = _CoachTrainingFixture();
    await tester.pumpWidget(
      MaterialApp(home: CoachTrainingPage(service: service)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nguyễn An'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo giáo trình'));
    await tester.pumpAndSettle();
    expect(find.text('Thông tin giáo trình'), findsNothing);
    expect(find.byKey(const Key('plan-title')), findsNothing);
    expect(find.byKey(const Key('plan-goal')), findsNothing);
    expect(find.text('Ghi chú buổi tập (tùy chọn)'), findsNothing);
    final formScroll = find
        .descendant(
          of: find.byKey(const Key('coach-plan-form-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('day-title-0')),
      250,
      scrollable: formScroll,
    );
    await tester.enterText(find.byKey(const Key('day-title-0')), 'Toàn thân');
    await tester.scrollUntilVisible(
      find.byKey(const Key('exercise-choice-0-0')),
      250,
      scrollable: formScroll,
    );
    await tester.tap(find.byKey(const Key('exercise-choice-0-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Squat').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('exercise-reps-0-0')), '12');
    await tester.scrollUntilVisible(
      find.text('Xem trước'),
      250,
      scrollable: formScroll,
    );
    await tester.tap(find.text('Xem trước'));
    await tester.pumpAndSettle();
    expect(find.text('Xem trước giáo trình'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Toàn thân'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Đóng'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Lưu bản nháp'),
      250,
      scrollable: formScroll,
    );
    await tester.ensureVisible(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    expect(service.lastPayload?['title'], 'Giáo trình Nguyễn An');
    final savedDay = (service.lastPayload!['days'] as List).first as Map;
    expect(savedDay['dayNumber'], 1);
    expect(savedDay['scheduledDate'], isNull);
    expect(savedDay['meals'], isNull);
    expect(find.text('Toàn thân'), findsOneWidget);
    await tester.tap(find.text('Sửa bản nháp'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('plan-title')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('day-title-0')),
      250,
      scrollable: formScroll,
    );
    await tester.enterText(
      find.byKey(const Key('day-title-0')),
      'Toàn thân đã sửa',
    );
    await tester.scrollUntilVisible(
      find.text('Lưu bản nháp'),
      250,
      scrollable: formScroll,
    );
    await tester.ensureVisible(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    expect(service.updated, true);
    expect(service.lastPayload?['title'], 'Giáo trình Nguyễn An');
    expect(find.text('Toàn thân đã sửa'), findsOneWidget);
  });

  testWidgets('requires replacement for an exercise removed from catalog', (
    tester,
  ) async {
    final service = _CoachTrainingFixture();
    const plan = TrainingPlan(
      id: 'plan-old',
      title: 'Bản nháp cũ',
      status: 'DRAFT',
      version: 1,
      days: [
        TrainingDay(
          dayNumber: 1,
          scheduledDate: '2026-11-16',
          title: 'Ngày một',
          exercises: [
            TrainingExercise(
              exerciseId: 'removed-id',
              exerciseName: 'Bài cũ',
              displayOrder: 1,
              reps: '10',
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CoachPlanFormPage(
          memberId: 'member-1',
          service: service,
          plan: plan,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final formScroll = find
        .descendant(
          of: find.byKey(const Key('coach-plan-form-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Lưu bản nháp'),
      250,
      scrollable: formScroll,
    );
    await tester.ensureVisible(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Bài tập không còn trong danh mục.'),
      -250,
      scrollable: formScroll,
    );
    expect(find.text('Bài tập không còn trong danh mục.'), findsOneWidget);
    expect(service.updated, false);
  });

  testWidgets(
    'renders muscle preview & status pills without overflow at 375x812',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _MultiStatusTrainingFixture();
      await tester.pumpWidget(
        MaterialApp(home: CoachTrainingPage(service: service)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Nguyễn An'));
      await tester.pumpAndSettle();

      expect(find.byType(MuscleAnatomyTile), findsNWidgets(3));
      expect(find.text('Bản nháp · Phiên bản 3'), findsOneWidget);
      expect(find.text('Đã công bố · Phiên bản 2'), findsOneWidget);
      expect(find.text('Đã lưu trữ · Phiên bản 1'), findsOneWidget);

      await tester.tap(find.text('Giáo trình nháp'));
      await tester.pumpAndSettle();
      expect(find.text('Sửa bản nháp'), findsOneWidget);
      expect(find.text('Công bố'), findsOneWidget);

      await tester.tap(find.text('Sửa bản nháp'));
      await tester.pumpAndSettle();
      expect(find.byType(MuscleFocusPicker), findsNothing);
      final muscleBtn = find.byKey(const Key('plan-day-muscle-picker-btn-2-0'));
      expect(muscleBtn, findsOneWidget);
      expect(find.byType(MuscleAnatomyTile), findsAtLeastNWidgets(2));

      await tester.ensureVisible(muscleBtn);
      await tester.pumpAndSettle();
      await tester.tap(muscleBtn);
      await tester.pumpAndSettle();
      expect(find.byType(MuscleFocusPicker), findsOneWidget);
      await tester.tap(find.byKey(const Key('plan-day-muscle-picker-done')));
      await tester.pumpAndSettle();
      expect(find.byType(MuscleFocusPicker), findsNothing);

      await tester.enterText(
        find.byKey(const Key('day-title-2')),
        'Ngực · Vai',
      );
      await tester.pump();
      expect(find.textContaining('Ngực · Vai'), findsWidgets);
    },
  );

  test('resolves Vietnamese exercise names, multi-session days, custom exercises, and video URLs', () {
    expect(
      resolveMuscleFocusSet('Đẩy tạ đòn đứng qua đầu'),
      contains(MuscleFocus.shoulders),
    );
    expect(
      resolveMuscleFocusSet('Ép ngực cáp'),
      contains(MuscleFocus.chest),
    );
    expect(
      resolveMuscleFocusSet('Kéo xà rộng tay'),
      contains(MuscleFocus.back),
    );
    expect(
      resolveMuscleFocusSet('Đẩy hông tạ đòn'),
      contains(MuscleFocus.glutes),
    );

    final encoded = encodeDayNotesWithCustomExercises(
      'Tập buổi sáng lúc 6h',
      const [
        TrainingExercise(
          exerciseId: 'custom-1-1',
          exerciseName: 'Chạy bộ ngoài trời',
          displayOrder: 1,
          sets: 1,
          reps: '30 phút',
          notes: 'Video https://youtu.be/abc123 hướng dẫn hít thở',
          isCustom: true,
        ),
      ],
    );
    final decoded = decodeDayNotesAndCustomExercises(encoded, 1);
    expect(decoded.displayNotes, 'Tập buổi sáng lúc 6h');
    expect(decoded.customExercises.length, 1);
    expect(decoded.customExercises.first.exerciseName, 'Chạy bộ ngoài trời');
    expect(
      extractExternalUrls(decoded.customExercises.first.notes),
      ['https://youtu.be/abc123'],
    );

    const plan = TrainingPlan(
      id: 'multi-1',
      title: 'Split 2 buổi/ngày',
      status: 'ACTIVE',
      version: 1,
      days: [
        TrainingDay(
          dayNumber: 1,
          title: 'Sáng · Cardio',
          notes: null,
          exercises: [
            TrainingExercise(
              exerciseId: 'e1',
              exerciseName: 'Treadmill',
              displayOrder: 1,
              durationSeconds: 1200,
            ),
          ],
        ),
        TrainingDay(
          dayNumber: 8,
          title: 'Chiều · Ngực & Vai',
          exercises: [
            TrainingExercise(
              exerciseId: 'e2',
              exerciseName: 'Bench Press',
              displayOrder: 1,
              sets: 4,
              reps: '10',
            ),
          ],
        ),
      ],
    );
    final monday = DateTime(2026, 11, 30); // Monday
    final mondaySessions = plan.daysForDate(monday);
    expect(mondaySessions.length, 2);
    expect(mondaySessions.first.title, 'Sáng · Cardio');
    expect(mondaySessions.last.title, 'Chiều · Ngực & Vai');
  });
}

class _CoachTrainingFixture implements CoachTrainingService {
  TrainingPlan? plan;
  Map<String, Object?>? lastPayload;
  bool updated = false;

  @override
  Future<List<CoachMemberSummary>> getMembers() async => const [
    CoachMemberSummary(
      relationshipId: 'rel-1',
      memberId: 'member-1',
      memberFullName: 'Nguyễn An',
      status: 'ACTIVE',
    ),
  ];

  @override
  Future<List<CatalogItem>> getExercises() async => const [
    CatalogItem(id: 'exercise-1', name: 'Squat'),
  ];

  @override
  Future<List<TrainingPlan>> getPlans(String memberId) async =>
      plan == null ? const [] : [plan!];

  @override
  Future<TrainingPlan> getPlan(String id) async => plan!;

  @override
  Future<TrainingPlan> create(
    String memberId,
    Map<String, Object?> payload,
  ) async {
    lastPayload = payload;
    plan = _fromPayload(payload);
    return plan!;
  }

  @override
  Future<TrainingPlan> update(String id, Map<String, Object?> payload) async {
    updated = true;
    lastPayload = payload;
    plan = _fromPayload(payload);
    return plan!;
  }

  @override
  Future<TrainingPlan> publish(String id) =>
      throw UnimplementedError('Publication is tested separately');

  TrainingPlan _fromPayload(Map<String, Object?> payload) {
    final day = (payload['days'] as List).first as Map;
    final exercise = (day['exercises'] as List).first as Map;
    final rawMeals = (day['meals'] as List?) ?? const [];
    return TrainingPlan(
      id: 'plan-1',
      title: payload['title'] as String,
      goal: payload['goal'] as String?,
      status: 'DRAFT',
      version: 1,
      days: [
        TrainingDay(
          dayNumber: (day['dayNumber'] as int?) ?? 1,
          scheduledDate: day['scheduledDate'] as String?,
          title: day['title'] as String,
          exercises: [
            TrainingExercise(
              exerciseId: exercise['exerciseId'] as String,
              exerciseName: 'Squat',
              displayOrder: 1,
              reps: exercise['reps'] as String?,
            ),
          ],
          meals: [
            for (final rawMeal in rawMeals)
              PlannedMeal(
                displayOrder: 1,
                mealType: (rawMeal as Map)['mealType'] as String,
                title: rawMeal['title'] as String,
              ),
          ],
        ),
      ],
    );
  }
}

class _MultiStatusTrainingFixture extends _CoachTrainingFixture {
  static const List<TrainingPlan> _plans = [
    TrainingPlan(
      id: 'draft-1',
      title: 'Giáo trình nháp',
      goal: 'Tăng sức mạnh toàn thân',
      status: 'DRAFT',
      version: 3,
      days: [
        TrainingDay(
          dayNumber: 1,
          scheduledDate: '2026-11-18',
          title: 'Chân · Mông',
          exercises: [
            TrainingExercise(
              exerciseId: 'exercise-1',
              exerciseName: 'Squat',
              displayOrder: 1,
              sets: 4,
              reps: '10',
            ),
          ],
        ),
      ],
    ),
    TrainingPlan(
      id: 'active-1',
      title: 'Giáo trình hiện hành',
      goal: 'Ổn định kỹ thuật cơ bản',
      status: 'ACTIVE',
      version: 2,
      days: [
        TrainingDay(
          dayNumber: 1,
          scheduledDate: '2026-11-15',
          title: 'Lưng · Xô',
        ),
      ],
    ),
    TrainingPlan(
      id: 'archived-1',
      title: 'Giáo trình lưu trữ',
      status: 'ARCHIVED',
      version: 1,
    ),
  ];

  @override
  Future<List<TrainingPlan>> getPlans(String memberId) async => _plans;

  @override
  Future<TrainingPlan> getPlan(String id) async =>
      _plans.firstWhere((item) => item.id == id);
}
