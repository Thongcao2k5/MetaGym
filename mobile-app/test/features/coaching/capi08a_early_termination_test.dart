import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/data/member_coaching_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/member_coaching_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_member_detail_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/member_coaching_page.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'CAPI-08a Coach: gates PAUSED (COACH_LOCKED/MEMBER_LOCKED/null), allows MEMBERSHIP_EXPIRED, withdraws pending request, and preserves data on 503',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1. PAUSED with pauseReason=null / MEMBER_LOCKED / COACH_LOCKED must hide CTA
      for (final pauseReason in <String?>[null, 'MEMBER_LOCKED', 'COACH_LOCKED']) {
        final service = _CoachDetailFixture(
          status: 'PAUSED',
          pauseReason: pauseReason,
        );
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('paused-$pauseReason'),
            theme: MetaGymTheme.dark,
            home: CoachMemberDetailPage(memberId: 'm-paused', service: service),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Xin ngừng phụ trách'), findsNothing);
      }

      // 2. PAUSED (MEMBERSHIP_EXPIRED) keeps termination CTA visible
      final expiredService = _CoachDetailFixture(
        status: 'PAUSED',
        pauseReason: 'MEMBERSHIP_EXPIRED',
      );
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('paused-expired'),
          theme: MetaGymTheme.dark,
          home: CoachMemberDetailPage(
            memberId: 'm-expired',
            service: expiredService,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Xin ngừng phụ trách'), findsOneWidget);

      // 3. ACTIVE: create -> shows Rút yêu cầu (no Accept/Reject) -> 503 preserves open card without showing CTA -> withdraw clears card
      final activeService = _CoachDetailFixture(status: 'ACTIVE');
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('active-lifecycle'),
          theme: MetaGymTheme.dark,
          home: CoachMemberDetailPage(
            memberId: 'm-active',
            service: activeService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Xin ngừng phụ trách'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('termination-request-reason')),
        'Đổi lịch công tác',
      );
      await tester.tap(find.text('Gửi yêu cầu'));
      await tester.pumpAndSettle();

      expect(find.text('Đổi lịch công tác'), findsOneWidget);
      expect(find.text('Chờ đối tác phản hồi (72h)'), findsOneWidget);
      expect(find.byKey(const Key('termination-withdraw-req-1')), findsOneWidget);
      expect(find.byKey(const Key('termination-accept-req-1')), findsNothing);
      expect(find.byKey(const Key('termination-reject-req-1')), findsNothing);

      // Partial refresh failure on getTerminationRequests preserves existing card and hides CTA
      activeService.failTerminationFetch = true;
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(find.text('Đổi lịch công tác'), findsOneWidget);
      expect(find.text('Lỗi tải yêu cầu kết thúc sớm'), findsOneWidget);
      expect(find.text('Xin ngừng phụ trách'), findsNothing);

      // Member getMember() 503 error preserves previously loaded member detail and shows Thử lại
      activeService.failTerminationFetch = false;
      activeService.failMemberFetch503 = true;
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(find.text('Học viên Test'), findsAtLeastNWidgets(1));
      expect(find.text('Dịch vụ tạm gián đoạn'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      // Retry clears 503 -> Coach withdraws request cleanly
      activeService.failMemberFetch503 = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('termination-withdraw-req-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('termination-respond-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Đổi lịch công tác'), findsNothing);
      expect(find.text('Xin ngừng phụ trách'), findsOneWidget);
    },
  );

  testWidgets(
    'CAPI-08a Member: responds REJECT -> DISPUTED with validation, and partial termination 503 preserves open request without duplicate CTA',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: _EmptyV2Adapter(),
      );
      final service = _MemberTerminationFixture();

      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: MemberCoachingPage(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Partial 503 on getEarlyTerminationRequests keeps empty state safe and hides create CTA
      expect(find.text('Lỗi tải danh sách kết thúc sớm'), findsOneWidget);
      expect(find.byKey(const Key('member-early-termination-btn')), findsNothing);

      // Recover via pull-to-refresh -> shows Coach-initiated PENDING_COUNTERPARTY card
      service.failTerminationFetch = false;
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();

      expect(find.text('Coach bận lịch thi đấu'), findsOneWidget);
      expect(find.byKey(const Key('termination-accept-req-coach-1')), findsOneWidget);
      expect(find.byKey(const Key('termination-reject-req-coach-1')), findsOneWidget);
      expect(find.byKey(const Key('member-early-termination-btn')), findsNothing);

      // Tap Reject -> requires non-empty reason -> transitions to DISPUTED
      await tester.tap(find.byKey(const Key('termination-reject-req-coach-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('termination-respond-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập lý do từ chối.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('termination-respond-reason')),
        'Cần học tiếp đủ giáo trình',
      );
      await tester.tap(find.byKey(const Key('termination-respond-confirm')));
      await tester.pumpAndSettle();

      expect(service.lastDecision, 'REJECT');
      expect(service.lastReason, 'Cần học tiếp đủ giáo trình');
      expect(find.text('Đang tranh chấp · Chờ Admin'), findsOneWidget);
      expect(find.text('Phản hồi đối tác: Cần học tiếp đủ giáo trình'), findsOneWidget);

      // Subsequent partial 503 preserves existing DISPUTED card
      service.failTerminationFetch = true;
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(find.text('Đang tranh chấp · Chờ Admin'), findsOneWidget);
      expect(find.text('Lỗi tải danh sách kết thúc sớm'), findsOneWidget);
    },
  );
}

class _CoachDetailFixture implements CoachMembersService {
  _CoachDetailFixture({required this.status, this.pauseReason});

  final String status;
  final String? pauseReason;
  bool failTerminationFetch = false;
  bool failMemberFetch503 = false;
  List<CoachTerminationRequest> requests = const [];

  @override
  Future<List<CoachMemberSummary>> getMembers() async => const [];

  @override
  Future<CoachMemberDetail> getMember(String memberId) async {
    if (failMemberFetch503) {
      throw const ApiException(
        kind: ApiExceptionKind.server,
        statusCode: 503,
        code: 'SERVICE_UNAVAILABLE',
        message: 'Dịch vụ tạm gián đoạn',
      );
    }
    return CoachMemberDetail(
      relationshipId: 'rel-1',
      memberId: memberId,
      status: status,
      pauseReason: pauseReason,
      memberFullName: 'Học viên Test',
      email: 'test@example.com',
    );
  }

  @override
  Future<List<CoachTerminationRequest>> getTerminationRequests() async {
    if (failTerminationFetch) {
      throw const ApiException(
        kind: ApiExceptionKind.server,
        statusCode: 503,
        code: 'SERVICE_UNAVAILABLE',
        message: 'Lỗi tải yêu cầu kết thúc sớm',
      );
    }
    return List.of(requests);
  }

  @override
  Future<void> requestTermination(String relationshipId, String reason) async {
    requests = [
      CoachTerminationRequest(
        id: 'req-1',
        relationshipId: relationshipId,
        requestedByRole: 'COACH',
        requestedByName: 'Coach Test',
        reason: reason,
        status: 'PENDING_COUNTERPARTY',
        responseDeadlineAt: '2026-12-03T10:00:00.000Z',
      ),
    ];
  }

  @override
  Future<CoachTerminationRequest> respondTermination(
    String requestId, {
    required String decision,
    String? reason,
  }) async {
    final updated = CoachTerminationRequest(
      id: requestId,
      relationshipId: 'rel-1',
      requestedByRole: 'COACH',
      requestedByName: 'Coach Test',
      reason: 'Đổi lịch công tác',
      status: decision == 'WITHDRAW'
          ? 'CANCELLED'
          : decision == 'REJECT'
          ? 'DISPUTED'
          : 'ACCEPTED',
      counterpartyReason: reason,
    );
    requests = [updated];
    return updated;
  }
}

class _MemberTerminationFixture implements MemberCoachingService {
  bool failTerminationFetch = true;
  String? lastDecision;
  String? lastReason;
  List<CoachTerminationRequest> requests = [
    const CoachTerminationRequest(
      id: 'req-coach-1',
      relationshipId: 'rel-1',
      requestedByRole: 'COACH',
      requestedByName: 'Coach A',
      reason: 'Coach bận lịch thi đấu',
      status: 'PENDING_COUNTERPARTY',
      responseDeadlineAt: '2026-12-03T10:00:00.000Z',
    ),
  ];

  @override
  Future<MemberCoachRelationship?> getCurrentRelationship() async =>
      const MemberCoachRelationship(
        id: 'rel-1',
        coachId: 'coach-a',
        coachName: 'Coach A',
        status: 'ACTIVE',
      );

  @override
  Future<List<MemberCoachRelationship>> getRelationshipHistory() async =>
      const [];

  @override
  Future<List<MemberCoachRequest>> getRequests() async => const [];

  @override
  Future<Map<String, String>> getCoachNames() async => {'coach-a': 'Coach A'};

  @override
  Future<void> cancelRequest(String id) async {}

  @override
  Future<CoachLockChoiceResult> submitCoachLockChoice({
    required String choice,
    String? note,
  }) => throw UnimplementedError();

  @override
  Future<List<CoachTerminationRequest>> getEarlyTerminationRequests() async {
    if (failTerminationFetch) {
      throw const ApiException(
        kind: ApiExceptionKind.server,
        statusCode: 503,
        code: 'SERVICE_UNAVAILABLE',
        message: 'Lỗi tải danh sách kết thúc sớm',
      );
    }
    return List.of(requests);
  }

  @override
  Future<CoachTerminationRequest> requestEarlyTermination(
    String relationshipId,
    String reason,
  ) => throw UnimplementedError();

  @override
  Future<CoachTerminationRequest> respondEarlyTermination(
    String requestId, {
    required String decision,
    String? reason,
  }) async {
    lastDecision = decision;
    lastReason = reason;
    final updated = CoachTerminationRequest(
      id: requestId,
      relationshipId: 'rel-1',
      requestedByRole: 'COACH',
      requestedByName: 'Coach A',
      reason: 'Coach bận lịch thi đấu',
      status: decision == 'REJECT' ? 'DISPUTED' : 'ACCEPTED',
      escalationReason: decision == 'REJECT' ? 'COUNTERPARTY_REJECTED' : null,
      counterpartyReason: reason,
    );
    requests = [updated];
    return updated;
  }
}

class _EmptyV2Adapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({'data': const <Object>[]}),
    200,
    headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
  );

  @override
  void close({bool force = false}) {}
}
