import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/notifications/domain/notification_models.dart';
import 'package:meta_gym_app/features/notifications/presentation/notification_router.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_models.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_repository.dart';
import 'package:meta_gym_app/features/sessions/presentation/coach_booking_detail_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/session_incident_detail_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/session_incident_report_detail_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/session_incident_report_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/session_status_trio.dart';

class _FakeIncidentRepository implements SessionIncidentRepository {
  _FakeIncidentRepository({
    this.bookingDetail,
    this.incidentDetail,
    this.shouldFailSubmit = false,
  });

  BookingDetailData? bookingDetail;
  SessionIncidentDetail? incidentDetail;
  bool shouldFailSubmit;
  int confirmCalls = 0;
  int submitCalls = 0;
  bool? lastAcceptProposal;
  bool? lastConfirmMakeup;
  bool? lastConfirmMemberNoShowAgree;
  String? lastExplanationBody;

  @override
  Future<BookingDetailData> getBookingDetail(String bookingId) async {
    return bookingDetail!;
  }

  @override
  Future<BookingDetailData> confirmBookingComplete(
    String bookingId, {
    String? idempotencyKey,
  }) async {
    confirmCalls++;
    bookingDetail = BookingDetailData(
      bookingId: bookingDetail!.bookingId,
      startsAt: bookingDetail!.startsAt,
      endsAt: bookingDetail!.endsAt,
      title: bookingDetail!.title,
      sessionStatus: SessionStatus.completed,
      cancelReason: SessionCancelReason.none,
      incidentStatus: bookingDetail!.incidentStatus,
      creditStatus: CreditStatus.charged,
      memberName: bookingDetail!.memberName,
      coachName: bookingDetail!.coachName,
      permissions: const BookingDetailPermissions(canReportIncident: true),
    );
    return bookingDetail!;
  }

  @override
  Future<SessionIncidentDetail> submitIncident(
    String bookingId, {
    required List<String> issueTypes,
    required String progression,
    required String description,
    String? incidentTimeText,
    List<String> desiredOutcomes = const [],
    AttendanceSelfReport? selfReport,
    String? idempotencyKey,
  }) async {
    submitCalls++;
    if (shouldFailSubmit) {
      throw const ApiException(
        kind: ApiExceptionKind.network,
        message: 'Mất kết nối máy chủ.',
      );
    }
    return incidentDetail!;
  }

  @override
  Future<List<SessionIncidentSummary>> listIncidents({
    String? status,
    String? bookingId,
  }) async => const [];

  @override
  Future<SessionIncidentDetail> getIncidentDetail(String incidentId) async =>
      incidentDetail!;

  @override
  Future<SessionIncidentDetail> submitExplanation(
    String incidentId, {
    required String actionLabel,
    required String body,
    bool confirmMemberNoShowAgree = false,
  }) async {
    lastConfirmMemberNoShowAgree = confirmMemberNoShowAgree;
    lastExplanationBody = body;
    return SessionIncidentDetail(
      id: incidentDetail!.id,
      caseCode: incidentDetail!.caseCode,
      bookingId: incidentDetail!.bookingId,
      sessionStatus: confirmMemberNoShowAgree
          ? SessionStatus.cancelled
          : incidentDetail!.sessionStatus,
      cancelReason: confirmMemberNoShowAgree
          ? SessionCancelReason.memberNoShow
          : incidentDetail!.cancelReason,
      incidentStatus: confirmMemberNoShowAgree
          ? IncidentStatus.resolved
          : IncidentStatus.adminReview,
      creditStatus: confirmMemberNoShowAgree
          ? CreditStatus.charged
          : CreditStatus.held,
      settlementType: confirmMemberNoShowAgree
          ? IncidentSettlementType.selfAgreed
          : IncidentSettlementType.none,
      reporterRole: incidentDetail!.reporterRole,
      reporterName: incidentDetail!.reporterName,
      memberName: incidentDetail!.memberName,
      coachName: incidentDetail!.coachName,
      sessionTitle: incidentDetail!.sessionTitle,
      issueTypes: incidentDetail!.issueTypes,
      progression: incidentDetail!.progression,
      description: incidentDetail!.description,
      createdAt: incidentDetail!.createdAt,
      startsAt: incidentDetail!.startsAt,
      endsAt: incidentDetail!.endsAt,
      explanationDeadlineAt: incidentDetail!.explanationDeadlineAt,
    );
  }

  @override
  Future<SessionIncidentDetail> submitSupplement(
    String incidentId, {
    required String body,
  }) async => incidentDetail!;

  @override
  Future<SessionIncidentDetail> createProposal(
    String incidentId, {
    required IncidentProposalType proposalType,
    int? extraMinutes,
    String? makeupEndsAt,
    String? note,
  }) async => incidentDetail!;

  @override
  Future<SessionIncidentDetail> respondProposal(
    String incidentId,
    String proposalId, {
    required bool accept,
    String? note,
  }) async {
    lastAcceptProposal = accept;
    return SessionIncidentDetail(
      id: incidentDetail!.id,
      caseCode: incidentDetail!.caseCode,
      bookingId: incidentDetail!.bookingId,
      sessionStatus: accept
          ? SessionStatus.cancelled
          : incidentDetail!.sessionStatus,
      cancelReason: accept
          ? SessionCancelReason.incidentRefund
          : incidentDetail!.cancelReason,
      incidentStatus: accept
          ? IncidentStatus.resolved
          : IncidentStatus.adminReview,
      creditStatus: accept
          ? CreditStatus.refunded
          : incidentDetail!.creditStatus,
      settlementType: accept
          ? IncidentSettlementType.selfAgreed
          : IncidentSettlementType.none,
      reporterRole: incidentDetail!.reporterRole,
      reporterName: incidentDetail!.reporterName,
      memberName: incidentDetail!.memberName,
      coachName: incidentDetail!.coachName,
      sessionTitle: incidentDetail!.sessionTitle,
      issueTypes: incidentDetail!.issueTypes,
      progression: incidentDetail!.progression,
      description: incidentDetail!.description,
      createdAt: incidentDetail!.createdAt,
      startsAt: incidentDetail!.startsAt,
      endsAt: incidentDetail!.endsAt,
      explanationDeadlineAt: incidentDetail!.explanationDeadlineAt,
    );
  }

  @override
  Future<SessionIncidentDetail> confirmMakeupDone(
    String incidentId,
    String proposalId, {
    required bool executedSuccessfully,
    String? note,
  }) async {
    lastConfirmMakeup = executedSuccessfully;
    return SessionIncidentDetail(
      id: incidentDetail!.id,
      caseCode: incidentDetail!.caseCode,
      bookingId: incidentDetail!.bookingId,
      sessionStatus: executedSuccessfully
          ? SessionStatus.completed
          : incidentDetail!.sessionStatus,
      cancelReason: SessionCancelReason.none,
      incidentStatus: executedSuccessfully
          ? IncidentStatus.resolved
          : IncidentStatus.adminReview,
      creditStatus: executedSuccessfully
          ? CreditStatus.charged
          : CreditStatus.held,
      settlementType: executedSuccessfully
          ? IncidentSettlementType.selfAgreed
          : IncidentSettlementType.none,
      reporterRole: incidentDetail!.reporterRole,
      reporterName: incidentDetail!.reporterName,
      memberName: incidentDetail!.memberName,
      coachName: incidentDetail!.coachName,
      sessionTitle: incidentDetail!.sessionTitle,
      issueTypes: incidentDetail!.issueTypes,
      progression: incidentDetail!.progression,
      description: incidentDetail!.description,
      createdAt: incidentDetail!.createdAt,
      startsAt: incidentDetail!.startsAt,
      endsAt: incidentDetail!.endsAt,
      explanationDeadlineAt: incidentDetail!.explanationDeadlineAt,
    );
  }

  @override
  Future<SessionIncidentDetail> escalateIncident(
    String incidentId, {
    String? reason,
  }) async => incidentDetail!;

  @override
  Future<SessionIncidentDetail> requestReconsideration(
    String incidentId, {
    required String reason,
  }) async => incidentDetail!;

  @override
  Future<IncidentEvidence> uploadEvidence(
    String incidentId,
    SelectedIncidentImage image, {
    String? entryId,
  }) async => IncidentEvidence(
    id: 'ev-1',
    fileName: image.name,
    mimeType: image.mimeType,
    fileSizeBytes: image.sizeBytes,
    uploaderRole: 'MEMBER',
    status: IncidentEvidenceStatus.attached,
  );

  @override
  Future<Uri> getEvidenceAccessUrl(
    String incidentId,
    String evidenceId,
  ) async => Uri.parse('https://example.com/signed-15m');
}

Widget _wrap375(Widget child, {ThemeMode mode = ThemeMode.dark}) {
  return MaterialApp(
    theme: MetaGymTheme.light,
    darkTheme: MetaGymTheme.dark,
    themeMode: mode,
    home: MediaQuery(
      data: const MediaQueryData(size: Size(375, 812)),
      child: child,
    ),
  );
}

SelectedIncidentImage _samplePng(String name) => SelectedIncidentImage(
  name: name,
  mimeType: 'image/png',
  bytes: Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x01,
  ]),
);

void main() {
  test('SessionIncidentModels map enums to pure Vietnamese labels', () {
    expect(SessionStatus.awaitingConfirmation.label, 'Chờ xác nhận kết quả');
    expect(SessionStatus.completed.label, 'Hoàn thành');
    expect(SessionStatus.cancelled.label, 'Đã hủy');
    expect(SessionCancelReason.memberNoShow.label, 'Hội viên vắng mặt');
    expect(IncidentStatus.awaitingExplanation.label, 'Chờ giải trình');
    expect(IncidentStatus.adminReview.label, 'Admin xem xét');
    expect(CreditStatus.held.label, 'Giữ chờ xử lý');
    expect(CreditStatus.refunded.label, 'Đã trả');
    expect(
      IncidentSettlementType.selfAgreed.label,
      'Hai bên tự thỏa thuận',
    );
  });

  test('validateIncidentImage accepts JPEG/PNG/WebP and rejects invalid/oversize', () {
    expect(validateIncidentImage(_samplePng('proof.png')), isNull);
    final jpeg = SelectedIncidentImage(
      name: 'proof.jpg',
      mimeType: 'image/jpeg',
      bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
    );
    expect(validateIncidentImage(jpeg), isNull);
    final bad = SelectedIncidentImage(
      name: 'bad.txt',
      mimeType: 'text/plain',
      bytes: Uint8List.fromList([1, 2, 3, 4]),
    );
    expect(validateIncidentImage(bad), contains('JPEG, PNG hoặc WebP'));
    final tooBig = SelectedIncidentImage(
      name: 'big.png',
      mimeType: 'image/png',
      bytes: Uint8List(kMaxIncidentEvidenceBytes + 1),
    );
    expect(validateIncidentImage(tooBig), contains('10 MB'));
  });

  test('BookingDetailData parses locked backend contract envelope', () {
    final parsed = BookingDetailData.fromJson({
      'booking': {
        'id': 'bk-1',
        'startsAt': '2026-12-24T01:00:00.000Z',
        'endsAt': '2026-12-24T02:30:00.000Z',
        'focusTitle': 'Thân trên & Sức mạnh',
        'status': 'AWAITING_CONFIRMATION',
        'memberName': 'Nguyễn Minh Quân',
        'coachName': 'Lê Nam',
      },
      'incident': {
        'id': 'inc-1',
        'caseCode': 'PA-2026-001',
        'openedByRole': 'MEMBER',
        'incidentStatus': 'AWAITING_EXPLANATION',
        'creditStatus': 'HELD',
        'issueTypes': ['LATE'],
        'sessionOutcome': 'CONTINUED',
        'description': 'Coach đến trễ 20 phút.',
      },
      'windows': {
        'confirmDeadlineAt': '2026-12-25T02:30:00.000Z',
        'reportDeadlineAt': '2026-12-26T02:30:00.000Z',
        'isOverdueForAdmin': false,
      },
      'permissions': {
        'canConfirmComplete': false,
        'lockedByIncident': true,
        'canReport': true,
        'isHistoricalAccess': false,
      },
    });
    expect(parsed.bookingId, 'bk-1');
    expect(parsed.lockedByIncident, isTrue);
    expect(parsed.canCoachConfirmComplete, isFalse);
    expect(parsed.activeIncident?.caseCode, 'PA-2026-001');
    expect(parsed.activeIncident?.creditStatus, CreditStatus.held);
  });

  test('Verbatim #34 backend JSON parses permissions, INITIAL_REPORT, selfReport, resolution, audit summary & catalog', () {
    expect(IncidentStatus.submitted.label, 'Đã gửi');
    expect(
      SessionIncidentCatalog.labelForCreditAction('RELEASE_HOLD_CANCEL'),
      'Giải phóng tạm giữ & hủy buổi',
    );
    expect(
      SessionIncidentCatalog.labelForCreditAction('MEMBER_NO_SHOW_CHARGE'),
      'Tính 1 lượt do Hội viên vắng mặt',
    );
    expect(
      SessionIncidentCatalog.labelForCreditAction('CHARGE_HELD'),
      'Khấu trừ lượt đang tạm giữ',
    );
    expect(
      SessionIncidentCatalog.labelForCreditAction('ALLOW_REBOOK'),
      'Cho phép đặt lại buổi',
    );
    expect(
      SessionIncidentCatalog.labelForCreditAction('PARTIAL_CHARGE'),
      'Tính lượt một phần',
    );
    expect(
      SessionIncidentCatalog.labelForCreditAction('PARTIAL_REFUND'),
      'Hoàn lượt một phần',
    );
    expect(
      SessionIncidentCatalog.labelForCreditAction('NO_CREDIT_CHANGE'),
      'Không thay đổi lượt',
    );

    final bookingDetail = BookingDetailData.fromJson({
      'booking': {
        'id': 'bk-34',
        'startsAt': '2026-12-24T01:00:00.000Z',
        'endsAt': '2026-12-24T02:30:00.000Z',
        'planName': 'Gói PT Tăng cơ',
        'status': 'AWAITING_CONFIRMATION',
      },
      'permissions': {
        'canReport': true,
        'canOpenExistingIncident': true,
        'canCancelOrReschedule': true,
        'canConfirmComplete': false,
      },
    });
    expect(bookingDetail.title, 'Gói PT Tăng cơ');
    expect(bookingDetail.permissions.canReportIncident, isTrue);
    expect(bookingDetail.permissions.canSupplementIncident, isTrue);
    expect(bookingDetail.permissions.canCancel, isTrue);
    expect(bookingDetail.permissions.canReschedule, isTrue);

    final incident = SessionIncidentDetail.fromJson({
      'id': 'inc-34',
      'caseCode': 'PA-2026-034',
      'bookingId': 'bk-34',
      'openedByRole': 'COACH',
      'incidentStatus': 'SUBMITTED',
      'creditStatus': 'HELD',
      'hasCompletedSelfRefund': true,
      'reconsiderationRequestedAt': '2026-12-24T05:00:00.000Z',
      'packageSummary': {'status': 'ENDED'},
      'permissions': {'isHistoricalAccess': true},
      'entries': [
        {
          'id': 'e-1',
          'entryType': 'INITIAL_REPORT',
          'authorRole': 'COACH',
          'authorName': 'Lê Nam',
          'content': 'Đã chờ đủ 15 phút nhưng hội viên chưa đến.',
          'attendanceSelfReport': {
            'reporterPresentAt': '07:55',
            'otherPartyPresentAt': null,
            'otherPartyStatus': 'NOT_PRESENT',
            'waitedMinutes': 15,
          },
          'createdAt': '2026-12-24T01:20:00.000Z',
        },
      ],
      'currentResolution': {
        'decisionCode': 'MEMBER_NO_SHOW_CHARGE',
        'reason': 'Đã xác minh hội viên vắng không báo trước.',
        'decidedByName': 'Quản trị viên B',
        'reconciliationException': 'UNRECOVERABLE_USED_CREDIT',
        'resolvedAt': '2026-12-24T06:00:00.000Z',
      },
      'auditLogs': [
        {
          'action': 'ADMIN_RESOLVED',
          'summary': 'Admin đã chốt hồ sơ PA-2026-034.',
          'actorName': 'Quản trị viên B',
          'createdAt': '2026-12-24T06:00:00.000Z',
        },
      ],
    });
    expect(incident.description, 'Đã chờ đủ 15 phút nhưng hội viên chưa đến.');
    expect(incident.selfReport?.myArrival, '07:55');
    expect(incident.selfReport?.otherUnknown, isTrue);
    expect(incident.selfReport?.waitedOver15, isTrue);
    expect(incident.refundedOnce, isTrue);
    expect(incident.entitlementActive, isFalse);
    expect(incident.relationshipEnded, isTrue);
    expect(incident.reconsiderationRequested, isTrue);
    expect(incident.resolution?.actorName, 'Quản trị viên B');
    expect(incident.resolution?.edgeFlag, 'UNRECOVERABLE_USED_CREDIT');
    expect(incident.auditLogs.first.action, 'Admin đã chốt hồ sơ PA-2026-034.');
  });

  test('notification router routes SESSION_* and INCIDENT_* to detail pages', () {
    final incidentNotif = AppNotification(
      id: 'n1',
      kind: 'INCIDENT_PROPOSAL_RECEIVED',
      category: NotificationCategory.coach,
      metadata: const {'incidentId': 'inc-99'},
    );
    expect(
      resolveNotificationRoute(incidentNotif, UserRole.member),
      '/member/features/incidents/inc-99',
    );
    expect(
      resolveNotificationRoute(incidentNotif, UserRole.coach),
      '/coach/features/incidents/inc-99',
    );

    final completedNotif = AppNotification(
      id: 'n2',
      kind: 'SESSION_COMPLETED',
      category: NotificationCategory.coach,
      metadata: const {'bookingId': 'bk-77'},
    );
    expect(
      resolveNotificationRoute(completedNotif, UserRole.member),
      '/member/features/sessions/detail?bookingId=bk-77',
    );
  });

  testWidgets('SessionStatusTrio renders crisply at 375px with zero overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrap375(
        const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: SessionStatusTrio(
              sessionStatus: SessionStatus.cancelled,
              cancelReason: SessionCancelReason.memberNoShow,
              incidentStatus: IncidentStatus.resolved,
              settlementType: IncidentSettlementType.selfAgreed,
              creditStatus: CreditStatus.charged,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Buổi tập'), findsOneWidget);
    expect(find.text('Phản ánh'), findsOneWidget);
    expect(find.text('Lượt'), findsOneWidget);
    expect(find.text('Hội viên vắng mặt'), findsOneWidget);
    expect(find.text('Hai bên tự thỏa thuận'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Coach C2 confirm dialog states -1 lượt with no report form and calls API', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = _FakeIncidentRepository(
      bookingDetail: const BookingDetailData(
        bookingId: 'bk-101',
        startsAt: '2026-12-24T01:00:00.000Z',
        endsAt: '2026-12-24T02:30:00.000Z',
        title: 'Thân trên & Sức mạnh',
        sessionStatus: SessionStatus.awaitingConfirmation,
        cancelReason: SessionCancelReason.none,
        incidentStatus: IncidentStatus.none,
        creditStatus: CreditStatus.uncharged,
        memberName: 'Nguyễn Minh Quân',
        coachName: 'Lê Nam',
        withinConfirmWindow: true,
        permissions: BookingDetailPermissions(
          canConfirmComplete: true,
          canReportIncident: true,
        ),
      ),
    );

    await tester.pumpWidget(
      _wrap375(
        CoachBookingDetailPage(
          bookingId: 'bk-101',
          isCoach: true,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('coach-confirm-complete-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('-1 lượt'), findsWidgets);
    expect(
      find.textContaining('Không cần nhập báo cáo buổi tập'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.byKey(const Key('confirm-complete-submit-btn')));
    await tester.pumpAndSettle();

    expect(repo.confirmCalls, 1);
    expect(find.text('Hoàn thành'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Coach C2 A1 lock banner disables confirm CTA', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = _FakeIncidentRepository(
      bookingDetail: const BookingDetailData(
        bookingId: 'bk-103',
        startsAt: '2026-12-24T01:00:00.000Z',
        endsAt: '2026-12-24T02:30:00.000Z',
        title: 'Lower Body',
        sessionStatus: SessionStatus.awaitingConfirmation,
        cancelReason: SessionCancelReason.none,
        incidentStatus: IncidentStatus.awaitingExplanation,
        creditStatus: CreditStatus.held,
        memberName: 'Nguyễn Minh Quân',
        coachName: 'Lê Nam',
        lockedByIncident: true,
        withinConfirmWindow: true,
        permissions: BookingDetailPermissions(
          canConfirmComplete: false,
          canReportIncident: true,
        ),
      ),
    );

    await tester.pumpWidget(
      _wrap375(
        CoachBookingDetailPage(
          bookingId: 'bk-103',
          isCoach: true,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-a1-lock-banner')), findsOneWidget);
    final btn = tester.widget<FilledButton>(
      find.byKey(const Key('coach-confirm-complete-btn')),
    );
    expect(btn.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M3 report form preserves typed input & respects 5-photo limit on error', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = _FakeIncidentRepository(shouldFailSubmit: true);
    await tester.pumpWidget(
      _wrap375(
        SessionIncidentReportPage(
          bookingId: 'bk-101',
          sessionTitle: 'Thân trên',
          memberName: 'Minh Quân',
          coachName: 'Lê Nam',
          startsAt: '2026-12-24T01:00:00.000Z',
          isCoach: false,
          repository: repo,
          imagePickerOverride: (remaining) async => (
            images: [
              for (var i = 0; i < remaining; i++) _samplePng('img-$i.png'),
            ],
            errors: const <String>[],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chip-LATE')));
    await tester.pumpAndSettle();

    final descFinder = find.byKey(const Key('report-description-input'));
    await tester.scrollUntilVisible(
      descFinder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(descFinder, 'Coach đến trễ 25 phút lúc 19:25.');

    final pickFinder = find.byKey(const Key('report-pick-photo-btn'));
    await tester.scrollUntilVisible(
      pickFinder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(pickFinder);
    await tester.pumpAndSettle();
    expect(find.text('Đã đủ tối đa 5 ảnh'), findsOneWidget);

    final submitFinder = find.byKey(const Key('report-submit-btn'));
    await tester.scrollUntilVisible(
      submitFinder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(submitFinder);
    await tester.pumpAndSettle();

    expect(repo.submitCalls, 1);
    expect(find.textContaining('vẫn được giữ nguyên'), findsWidgets);
    await tester.scrollUntilVisible(
      descFinder,
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    final field = tester.widget<TextField>(descFinder);
    expect(field.controller?.text, 'Coach đến trễ 25 phút lúc 19:25.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('M4 2-party agreement & no-show 2-path actions + §10.3 makeup UI', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Path 1: Coach no-show report → Member sees 2 paths
    final noShowDetail = SessionIncidentDetail(
      id: 'inc-ns',
      caseCode: 'PA-2026-016',
      bookingId: 'bk-108',
      sessionStatus: SessionStatus.awaitingConfirmation,
      cancelReason: SessionCancelReason.none,
      incidentStatus: IncidentStatus.awaitingExplanation,
      creditStatus: CreditStatus.held,
      reporterRole: 'COACH',
      reporterName: 'Lê Nam',
      memberName: 'Nguyễn Minh Quân',
      coachName: 'Lê Nam',
      sessionTitle: 'Buổi PT 1:1',
      issueTypes: const ['NO_SHOW'],
      progression: 'NOT_HAPPENED',
      description: 'Đã chờ đủ 15 phút nhưng không thấy Hội viên.',
      createdAt: '2026-12-24T03:00:00.000Z',
      startsAt: '2026-12-24T01:00:00.000Z',
      explanationDeadlineAt: '2026-12-25T03:00:00.000Z',
      selfReport: const AttendanceSelfReport(
        myArrival: '07:55',
        otherUnknown: true,
        waitedOver15: true,
      ),
    );
    final nsRepo = _FakeIncidentRepository(incidentDetail: noShowDetail);

    await tester.pumpWidget(
      _wrap375(
        SessionIncidentDetailPage(
          incidentId: 'inc-ns',
          isCoach: false,
          repository: nsRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('member-noshow-action-card')), findsOneWidget);
    expect(find.byKey(const Key('member-noshow-agree-btn')), findsOneWidget);
    expect(find.byKey(const Key('member-noshow-dispute-btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('member-noshow-agree-btn')));
    await tester.pumpAndSettle();
    expect(nsRepo.lastConfirmMemberNoShowAgree, isTrue);
    expect(find.text('Hai bên tự thỏa thuận'), findsOneWidget);

    // Path 2: §10.3 2-step same-day makeup UI + §10.7 previous resolution preserved
    final makeupDetail = SessionIncidentDetail(
      id: 'inc-mk',
      caseCode: 'PA-2026-019',
      bookingId: 'bk-109',
      sessionStatus: SessionStatus.awaitingConfirmation,
      cancelReason: SessionCancelReason.none,
      incidentStatus: IncidentStatus.awaitingExplanation,
      creditStatus: CreditStatus.held,
      reporterRole: 'MEMBER',
      reporterName: 'Nguyễn Minh Quân',
      memberName: 'Nguyễn Minh Quân',
      coachName: 'Lê Nam',
      sessionTitle: 'Buổi PT 1:1',
      issueTypes: const ['LATE'],
      progression: 'CONTINUED',
      description: 'Coach trễ 15 phút.',
      createdAt: '2026-12-24T03:00:00.000Z',
      startsAt: '2026-12-24T01:00:00.000Z',
      explanationDeadlineAt: '2026-12-25T03:00:00.000Z',
      proposals: const [
        IncidentProposal(
          id: 'prop-1',
          version: 1,
          proposalType: IncidentProposalType.sameDayMakeup,
          status: IncidentProposalStatus.acceptedAwaitingExecution,
          proposedByRole: 'COACH',
          proposedByName: 'Lê Nam',
          proposedAt: '2026-12-24T03:10:00.000Z',
          extraMinutes: 15,
          makeupEndsAt: '09:45',
        ),
      ],
      previousResolutions: const [
        IncidentResolution(
          creditAction: 'REFUND_CREDIT',
          reason: 'Kết luận cũ được giữ nguyên khi mở lại.',
          resolvedAt: '2026-12-23T10:00:00.000Z',
          actorName: 'Quản trị viên A',
        ),
      ],
    );
    final mkRepo = _FakeIncidentRepository(incidentDetail: makeupDetail);

    await tester.pumpWidget(
      _wrap375(
        SessionIncidentDetailPage(
          key: const ValueKey('inc-mk'),
          incidentId: 'inc-mk',
          isCoach: false,
          repository: mkRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('confirm-makeup-done-btn')), findsOneWidget);
    expect(find.byKey(const Key('fail-makeup-escalate-btn')), findsOneWidget);
    final prevCard = find.byKey(const Key('previous-resolutions-card'));
    await tester.scrollUntilVisible(
      prevCard,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(prevCard, findsOneWidget);
    final confirmBtn = find.byKey(const Key('confirm-makeup-done-btn'));
    await tester.scrollUntilVisible(
      confirmBtn,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(confirmBtn);
    await tester.pumpAndSettle();
    await tester.tap(confirmBtn);
    await tester.pumpAndSettle();
    expect(mkRepo.lastConfirmMakeup, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('IncidentDetailPermissions parses #71 server flags accurately', () {
    final parsed = SessionIncidentDetail.fromJson({
      'id': 'inc-p1',
      'caseCode': 'PA-2026-902',
      'bookingId': 'bk-p1',
      'openedByRole': 'COACH',
      'incidentStatus': 'ADMIN_REVIEW',
      'creditStatus': 'HELD',
      'description': 'Hội viên chưa có mặt sau 15 phút chờ.',
      'permissions': {
        'canEscalate': false,
        'alreadyEscalated': true,
        'hasSubmittedExplanation': true,
        'canSubmitExplanation': false,
        'hasPendingProposalByMe': true,
        'canSendProposal': false,
        'remainingSupplements': 0,
      },
    });
    final perms = parsed.effectivePermissions(viewerIsCoach: true);
    expect(perms.canEscalate, isFalse);
    expect(perms.alreadyEscalated, isTrue);
    expect(perms.hasSubmittedExplanation, isTrue);
    expect(perms.canSubmitExplanation, isFalse);
    expect(perms.hasPendingProposalByMe, isTrue);
    expect(perms.canSendProposal, isFalse);
    expect(perms.remainingSupplements, 0);
  });

  testWidgets('Progressive M4/C4 summary card opens SessionIncidentReportDetailPage & enforces anti-spam guards', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Case A: Coach viewing OWN report in ADMIN_REVIEW with 0 supplements left
    final ownReportDetail = SessionIncidentDetail(
      id: 'inc-own',
      caseCode: 'PA-2026-902',
      bookingId: 'bk-902',
      sessionStatus: SessionStatus.awaitingConfirmation,
      cancelReason: SessionCancelReason.none,
      incidentStatus: IncidentStatus.adminReview,
      creditStatus: CreditStatus.held,
      reporterRole: 'COACH',
      reporterName: 'Lê Nam',
      memberName: 'Nguyễn Minh Quân',
      coachName: 'Lê Nam',
      sessionTitle: 'Buổi PT 1:1',
      issueTypes: const ['NO_SHOW'],
      progression: 'NOT_HAPPENED',
      description:
          'Đã chờ đủ 15 phút tại sảnh tầng 2 nhưng hội viên không đến và không báo trước.',
      createdAt: '2026-12-24T03:00:00.000Z',
      startsAt: '2026-12-24T01:00:00.000Z',
      explanationDeadlineAt: '2026-12-25T03:00:00.000Z',
      expectedExplanationByRole: 'MEMBER',
      desiredOutcomes: const ['EXPLANATION'],
      selfReport: const AttendanceSelfReport(
        myArrival: '07:55',
        otherUnknown: true,
        waitedOver15: true,
      ),
      evidence: const [
        IncidentEvidence(
          id: 'ev-1',
          fileName: 'lobby.webp',
          mimeType: 'image/webp',
          fileSizeBytes: 120000,
          uploaderRole: 'COACH',
          status: IncidentEvidenceStatus.attached,
        ),
      ],
      proposals: const [
        IncidentProposal(
          id: 'p-1',
          version: 1,
          proposalType: IncidentProposalType.refundAndCancel,
          status: IncidentProposalStatus.pending,
          proposedByRole: 'COACH',
          proposedByName: 'Lê Nam',
          proposedAt: '2026-12-24T03:20:00.000Z',
          note: 'Đề xuất hoàn 1 lượt.',
        ),
      ],
      permissions: const IncidentDetailPermissions(
        canEscalate: false,
        alreadyEscalated: true,
        hasSubmittedExplanation: false,
        canSubmitExplanation: false,
        hasPendingProposalByMe: true,
        canSendProposal: false,
        remainingSupplements: 0,
      ),
    );
    final repo = _FakeIncidentRepository(incidentDetail: ownReportDetail);

    await tester.pumpWidget(
      _wrap375(
        SessionIncidentDetailPage(
          key: const ValueKey('inc-own'),
          incidentId: 'inc-own',
          isCoach: true,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Summary card present; explain input hidden; waiting strip shown
    expect(find.byKey(const Key('incident-summary-card')), findsOneWidget);
    expect(find.byKey(const Key('coach-explain-input')), findsNothing);
    expect(
      find.byKey(const Key('waiting-other-explanation-strip')),
      findsOneWidget,
    );

    // Pending proposal by me → calm read-only status card, no duplicate offer form
    expect(
      find.byKey(const Key('pending-proposal-by-me-card')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('coach-send-proposal-btn')), findsNothing);

    // Escalated → non-clickable pill replaces Nhờ Admin hỗ trợ button
    final escalatedPill = find.byKey(const Key('already-escalated-pill'));
    await tester.scrollUntilVisible(
      escalatedPill,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(escalatedPill, findsOneWidget);
    expect(find.byKey(const Key('escalate-admin-btn')), findsNothing);
    expect(find.text('Đã chuyển Admin xem xét'), findsOneWidget);

    // Expand collapsible supplements → button disabled when remainingSupplements == 0
    final suppToggle = find.byKey(const Key('supplements-section-toggle'));
    await tester.scrollUntilVisible(
      suppToggle,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(suppToggle);
    await tester.pumpAndSettle();
    final suppBtn = tester.widget<OutlinedButton>(
      find.byKey(const Key('supplement-submit-btn')),
    );
    expect(suppBtn.onPressed, isNull);

    // Tap summary card CTA → opens dedicated SessionIncidentReportDetailPage
    final openReportBtn = find.byKey(const Key('open-report-detail-btn'));
    await tester.scrollUntilVisible(
      openReportBtn,
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(openReportBtn);
    await tester.pumpAndSettle();

    expect(find.byType(SessionIncidentReportDetailPage), findsOneWidget);
    expect(find.text('Chi tiết báo cáo'), findsOneWidget);
    expect(find.text('Nội dung mô tả đầy đủ'), findsOneWidget);
    final evidenceFinder = find.text('lobby.webp');
    await tester.scrollUntilVisible(
      evidenceFinder,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(evidenceFinder, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Coach C4 gates 2-party offer creator until explanation is submitted', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final detail = SessionIncidentDetail(
      id: 'inc-gate',
      caseCode: 'PA-2026-001',
      bookingId: 'bk-001',
      sessionStatus: SessionStatus.awaitingConfirmation,
      cancelReason: SessionCancelReason.none,
      incidentStatus: IncidentStatus.awaitingExplanation,
      creditStatus: CreditStatus.held,
      reporterRole: 'MEMBER',
      reporterName: 'Nguyễn Minh Quân',
      memberName: 'Nguyễn Minh Quân',
      coachName: 'Lê Nam',
      sessionTitle: 'Buổi PT 1:1',
      issueTypes: const ['LATE'],
      progression: 'CONTINUED',
      description: 'Coach đến trễ 20 phút.',
      createdAt: '2026-12-24T03:00:00.000Z',
      startsAt: '2026-12-24T01:00:00.000Z',
      explanationDeadlineAt: '2026-12-25T03:00:00.000Z',
      expectedExplanationByRole: 'COACH',
      permissions: const IncidentDetailPermissions(
        canEscalate: true,
        alreadyEscalated: false,
        hasSubmittedExplanation: false,
        canSubmitExplanation: true,
        hasPendingProposalByMe: false,
        canSendProposal: false,
        remainingSupplements: 5,
      ),
    );
    final repo = _FakeIncidentRepository(incidentDetail: detail);

    await tester.pumpWidget(
      _wrap375(
        SessionIncidentDetailPage(
          key: const ValueKey('inc-gate'),
          incidentId: 'inc-gate',
          isCoach: true,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-explain-input')), findsOneWidget);
    expect(find.byKey(const Key('coach-proposal-locked-hint')), findsOneWidget);
    expect(find.byKey(const Key('coach-send-proposal-btn')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
