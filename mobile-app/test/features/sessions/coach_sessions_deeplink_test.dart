import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/sessions/data/coach_sessions_service.dart';
import 'package:meta_gym_app/features/sessions/domain/training_session.dart';
import 'package:meta_gym_app/features/sessions/presentation/coach_sessions_page.dart';

void main() {
  testWidgets(
    'CoachSessionsPage focuses and opens detail sheet when initialBookingId matches a session',
    (tester) async {
      final nowUtc = DateTime.utc(2026, 11, 30, 8, 0);
      final sessionsService = _DeepLinkSessionsFixture([
        const TrainingSession(
          id: 'booking-today-1',
          memberId: 'member-1',
          title: 'Buổi hôm nay',
          scheduledStartAt: '2026-11-30T11:00:00Z',
          scheduledEndAt: '2026-11-30T12:30:00Z',
          status: 'SCHEDULED',
        ),
        const TrainingSession(
          id: 'booking-target-99',
          memberId: 'member-2',
          title: 'Buổi target từ thông báo',
          scheduledStartAt: '2026-12-03T11:00:00Z',
          scheduledEndAt: '2026-12-03T12:30:00Z',
          status: 'SCHEDULED',
          notes: 'Kiểm tra kỹ thuật Squat',
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachSessionsPage(
            coachId: 'coach-1',
            initialBookingId: 'booking-target-99',
            now: () => nowUtc,
            service: sessionsService,
            membersService: _DeepLinkMembersFixture(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Opens detail bottom sheet for the deep-linked booking automatically.
      expect(find.text('Buổi target từ thông báo'), findsWidgets);
      expect(find.text('Trần Thảo Vy'), findsWidgets);
      expect(find.text('Kiểm tra kỹ thuật Squat'), findsWidgets);
    },
  );
}

class _DeepLinkMembersFixture implements CoachMembersService {
  @override
  Future<List<CoachMemberSummary>> getMembers() async => const [
    CoachMemberSummary(
      relationshipId: 'rel-1',
      memberId: 'member-1',
      memberFullName: 'Nguyễn Minh Quân',
      status: 'ACTIVE',
    ),
    CoachMemberSummary(
      relationshipId: 'rel-2',
      memberId: 'member-2',
      memberFullName: 'Trần Thảo Vy',
      status: 'ACTIVE',
    ),
  ];

  @override
  Future<CoachMemberDetail> getMember(String id) => throw UnimplementedError();

  @override
  Future<List<CoachTerminationRequest>> getTerminationRequests() =>
      throw UnimplementedError();

  @override
  Future<void> requestTermination(String id, String reason) =>
      throw UnimplementedError();

  @override
  Future<CoachTerminationRequest> respondTermination(
    String requestId, {
    required String decision,
    String? reason,
  }) => throw UnimplementedError();
}

class _DeepLinkSessionsFixture implements CoachSessionsService {
  _DeepLinkSessionsFixture(this._items);

  final List<TrainingSession> _items;

  @override
  Future<List<TrainingSession>> getAll() async => _items;

  @override
  Future<TrainingSession> create(Map<String, Object?> payload) =>
      throw UnimplementedError();

  @override
  Future<TrainingSession> update(String id, Map<String, Object?> payload) =>
      throw UnimplementedError();
}
