import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/sessions/data/coach_sessions_service.dart';
import 'package:meta_gym_app/features/sessions/domain/training_session.dart';
import 'package:meta_gym_app/features/sessions/presentation/coach_sessions_page.dart';

void main() {
  testWidgets(
    'CAPI-05b: V2 mode hides legacy FAB, routes COMPLETE/NO_SHOW/CANCEL to /coach-bookings/:id, omits RESCHEDULE, and isolates V1 sessions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi05bMockAdapter();
      final v1Sessions = _FakeV1SessionsService();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachSessionsPage(
            coachId: 'coach-a-id',
            apiClient: api,
            service: v1Sessions,
            membersService: _FakeMembersService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // V2 live mode must hide legacy '+ Tạo buổi tập' FAB and omit Coach RESCHEDULE
      expect(find.text('Tạo buổi tập'), findsNothing);
      expect(find.textContaining('Đổi lịch'), findsNothing);

      // Primary V2 card action: COMPLETE -> POST /coach-bookings/v2-1/confirm-complete
      await tester.tap(find.byKey(const Key('session-action-complete')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận (−1 lượt)'));
      await tester.pumpAndSettle();
      expect(adapter.confirmCalls.last, '/coach-bookings/v2-1/confirm-complete');

      // Second V2 card (now first featured): CANCEL -> requires reason -> PATCH /coach-bookings/v2-2
      await tester.tap(find.byKey(const Key('session-action-cancel')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận hủy ca'));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập lý do hủy.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('session-cancellation-reason')),
        'Bận đột xuất',
      );
      await tester.tap(find.text('Xác nhận hủy ca'));
      await tester.pumpAndSettle();
      expect(adapter.patchCalls.last['path'], '/coach-bookings/v2-2');
      expect(adapter.patchCalls.last['body']['action'], 'CANCEL');
      expect(adapter.patchCalls.last['body']['reason'], 'Bận đột xuất');

      // Remaining active card replaces unilateral HV vắng shortcut with Báo sự cố
      expect(find.byKey(const Key('session-action-report-incident')), findsOneWidget);
      expect(find.byKey(const Key('session-action-absent')), findsNothing);
    },
  );

  testWidgets(
    'CAPI-05b: partial refresh 503 on /coach-bookings preserves loaded bookings, shows retry banner, recovers on retry, and 200 [] clears list',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi05bMockAdapter(seedSingleFutureV2: true);
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachSessionsPage(
            coachId: 'coach-a-id',
            apiClient: api,
            service: _FakeV1SessionsService(empty: true),
            membersService: _FakeMembersService(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Buổi V2 Cố Định'), findsOneWidget);

      // Refresh with 503 on /coach-bookings -> prior item preserved AND retry banner shown
      adapter.failBookingsGet = true;
      await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Buổi V2 Cố Định'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      // Recover with 200 [] -> clears prior V2 list and clears error banner
      adapter.failBookingsGet = false;
      adapter.bookings = [];
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsNothing);
      expect(find.text('Buổi V2 Cố Định'), findsNothing);
      expect(find.text('Chưa có buổi tập nào.'), findsOneWidget);
    },
  );
}

class _FakeMembersService implements CoachMembersService {
  @override
  Future<List<CoachMemberSummary>> getMembers() async => const [
    CoachMemberSummary(
      relationshipId: 'rel-1',
      memberId: 'member-1',
      memberFullName: 'Học Viên Test',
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

class _FakeV1SessionsService implements CoachSessionsService {
  _FakeV1SessionsService({this.empty = false});
  final bool empty;
  String? updatedId;
  Map<String, Object?>? updatedBody;
  bool completed = false;

  @override
  Future<List<TrainingSession>> getAll() async {
    if (empty || completed) return const [];
    final nowVn = DateTime.now().toUtc().add(const Duration(hours: 7));
    final startIso = DateTime.utc(nowVn.year, nowVn.month, nowVn.day, 15, 0)
        .subtract(const Duration(hours: 7))
        .toIso8601String();
    final endIso = DateTime.utc(nowVn.year, nowVn.month, nowVn.day, 16, 0)
        .subtract(const Duration(hours: 7))
        .toIso8601String();
    return [
      TrainingSession(
        id: 'v1-legacy-1',
        memberId: 'member-1',
        title: 'Buổi V1 Cũ',
        scheduledStartAt: startIso,
        scheduledEndAt: endIso,
        status: 'SCHEDULED',
      ),
    ];
  }

  @override
  Future<TrainingSession> create(Map<String, Object?> payload) =>
      throw UnimplementedError();

  @override
  Future<TrainingSession> update(
    String id,
    Map<String, Object?> payload,
  ) async {
    updatedId = id;
    updatedBody = payload;
    completed = true;
    return const TrainingSession(
      id: 'v1-legacy-1',
      memberId: 'member-1',
      title: 'Buổi V1 Cũ',
      scheduledStartAt: '2026-11-30T08:00:00Z',
      scheduledEndAt: '2026-11-30T09:00:00Z',
      status: 'MEMBER_ABSENT',
    );
  }
}

class _Capi05bMockAdapter implements HttpClientAdapter {
  _Capi05bMockAdapter({bool seedSingleFutureV2 = false}) {
    final nowVn = DateTime.now().toUtc().add(const Duration(hours: 7));
    String vnIso(int h, int m, {int dayOffset = 0}) => DateTime.utc(
      nowVn.year,
      nowVn.month,
      nowVn.day + dayOffset,
      h,
      m,
    ).subtract(const Duration(hours: 7)).toIso8601String();

    if (seedSingleFutureV2) {
      bookings = [
        {
          'id': 'v2-single',
          'memberId': 'member-1',
          'memberName': 'Học Viên Test',
          'focusTitle': 'Buổi V2 Cố Định',
          'startsAt': vnIso(10, 0),
          'status': 'BOOKED',
        },
      ];
    } else {
      bookings = [
        {
          'id': 'v2-1',
          'memberId': 'member-1',
          'memberName': 'Học Viên Test',
          'focusTitle': 'Ca 1 Sáng',
          'startsAt': vnIso(7, 30),
          'status': 'BOOKED',
        },
        {
          'id': 'v2-2',
          'memberId': 'member-1',
          'memberName': 'Học Viên Test',
          'focusTitle': 'Ca 2 Trưa',
          'startsAt': vnIso(9, 0),
          'status': 'BOOKED',
        },
      ];
    }
  }

  bool failBookingsGet = false;
  late List<Map<String, Object?>> bookings;
  final List<Map<String, dynamic>> patchCalls = [];
  final List<String> confirmCalls = [];

  ResponseBody _ok(Object? data) => ResponseBody.fromString(
    jsonEncode({'data': data}),
    200,
    headers: {Headers.contentTypeHeader: ['application/json']},
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/coach-bookings' && options.method == 'GET') {
      if (failBookingsGet) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {'code': 'SERVICE_UNAVAILABLE', 'message': 'Lỗi tải booking'},
          }),
          503,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      return _ok(bookings);
    }
    if (options.path.endsWith('/confirm-complete') &&
        options.method == 'POST') {
      confirmCalls.add(options.path);
      final parts = options.path.split('/');
      final id = parts.length >= 3 ? parts[parts.length - 2] : '';
      bookings = [
        for (final row in bookings)
          if (row['id'] == id) {...row, 'status': 'COMPLETED'} else row,
      ];
      return _ok({'id': id, 'status': 'COMPLETED', 'creditStatus': 'CHARGED'});
    }
    if (options.path.startsWith('/coach-bookings/') && options.method == 'PATCH') {
      final body = Map<String, dynamic>.from(options.data as Map);
      patchCalls.add({'path': options.path, 'body': body});
      final id = options.path.split('/').last;
      final action = body['action'];
      bookings = [
        for (final row in bookings)
          if (row['id'] == id)
            {
              ...row,
              'status': action == 'COMPLETE' ? 'COMPLETED' : 'CANCELLED',
              if (body['reason'] != null) 'reason': body['reason'],
            }
          else
            row,
      ];
      return _ok({'id': id, 'status': action == 'COMPLETE' ? 'COMPLETED' : 'CANCELLED'});
    }
    if (options.path.endsWith('/work-slots') && options.method == 'GET') {
      return _ok({'days': <Object>[], 'configured': false});
    }
    return _ok(<Object>[]);
  }

  @override
  void close({bool force = false}) {}
}
