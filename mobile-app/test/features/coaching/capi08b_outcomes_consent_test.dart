import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_selection_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_detail_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_member_detail_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/member_outcome_consent_page.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'CAPI-08b MemberOutcomeConsentPage: load 503/retry, APPROVED toggle 503 does not stay optimistic or show load retry, toggle 200 & withdraw removePhotos work',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi08bAdapter()..failGetMemberOutcomes = true;
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const MemberOutcomeConsentPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Initial load failure shows error banner & 'Thử lại'
      expect(find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      // 2. Retry loads pending outcome cleanly
      adapter.failGetMemberOutcomes = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsNothing);
      expect(find.text('Mục tiêu: Tăng cơ 10 tuần'), findsOneWidget);

      // 3. Approve anonymously
      await tester.ensureVisible(find.text('Duyệt công khai'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duyệt công khai'));
      await tester.pumpAndSettle();
      expect(adapter.outcome['status'], 'APPROVED');
      expect(adapter.outcome['allowRealName'], isFalse);

      // 4. Toggle real name when PATCH fails with 503 -> switch must stay false and NO load-retry button shown
      adapter.failPatchConsent = true;
      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      // 5. Retry toggle with PATCH 200 -> switch becomes true
      adapter.failPatchConsent = false;
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(adapter.outcome['allowRealName'], isTrue);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      // 6. Withdraw consent -> sends WITHDRAWN + removePhotos: true and clears photos
      await tester.ensureVisible(find.text('Thu hồi công khai và gỡ ảnh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thu hồi công khai và gỡ ảnh'));
      await tester.pumpAndSettle();
      expect(adapter.outcome['status'], 'WITHDRAWN');
      expect(adapter.lastPatchBody?['removePhotos'], isTrue);
      expect(find.text('Đã thu hồi công khai'), findsOneWidget);
    },
  );

  testWidgets(
    'CAPI-08b Public & Coach: CoachDetailPage respects anonymous/real-name/withdrawn states and CoachMemberDetailPage deletes outcome cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi08bAdapter()
        ..outcome['status'] = 'APPROVED'
        ..outcome['allowRealName'] = false;
      final api = apiClientWith(adapter);

      // Public CoachDetailPage: anonymous -> real name -> withdrawn hidden
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(
            key: const ValueKey('public-anon'),
            theme: AppTheme.dark,
            home: CoachDetailPage(
              coachId: 'coach-1',
              service: _StaticCoachService(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Học viên ẩn danh'), findsOneWidget);
      expect(find.text('Mục tiêu: Tăng cơ 10 tuần'), findsOneWidget);

      adapter.outcome['allowRealName'] = true;
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(
            key: const ValueKey('public-named'),
            theme: AppTheme.dark,
            home: CoachDetailPage(
              coachId: 'coach-1',
              service: _StaticCoachService(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Trần Gia Huy'), findsOneWidget);

      adapter.outcome['status'] = 'WITHDRAWN';
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(
            key: const ValueKey('public-withdrawn'),
            theme: AppTheme.dark,
            home: CoachDetailPage(
              coachId: 'coach-1',
              service: _StaticCoachService(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mục tiêu: Tăng cơ 10 tuần'), findsNothing);

      // CoachMemberDetailPage deletes outcome
      adapter.outcome['status'] = 'PENDING_MEMBER';
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(
            key: const ValueKey('coach-delete-outcome'),
            theme: AppTheme.dark,
            home: CoachMemberDetailPage(
              memberId: 'member-1',
              service: _StaticCoachMembersService(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Xóa thành quả'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa thành quả'));
      await tester.pumpAndSettle();
      expect(adapter.deletedOutcomeIds, ['outcome-1']);
      expect(
        find.text('Chưa có thành quả nào được gửi cho học viên này.'),
        findsOneWidget,
      );
    },
  );
}

ApiClient apiClientWith(HttpClientAdapter adapter) => ApiClient.withAdapter(
  config: ApiConfig.fromValues(environment: 'local'),
  adapter: adapter,
);

class _Capi08bAdapter implements HttpClientAdapter {
  bool failGetMemberOutcomes = false;
  bool failPatchConsent = false;
  bool deleted = false;
  Map<String, dynamic>? lastPatchBody;
  final List<String> deletedOutcomeIds = [];

  Map<String, dynamic> outcome = {
    'id': 'outcome-1',
    'coachId': 'coach-1',
    'coachName': 'Coach Demo',
    'memberId': 'member-1',
    'memberName': 'Trần Gia Huy',
    'relationshipId': 'rel-1',
    'goal': 'Tăng cơ 10 tuần',
    'durationWeeks': 10,
    'beforeWeightKg': 68,
    'afterWeightKg': 72,
    'status': 'PENDING_MEMBER',
    'allowRealName': false,
    'beforePhotoUrl': null,
    'afterPhotoUrl': null,
  };

  ResponseBody _json(Object? data, {int status = 200}) => ResponseBody.fromString(
    jsonEncode(status >= 400 ? data : {'data': data}),
    status,
    headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final method = options.method;

    Object? body;
    if (options.data is Map) {
      body = Map<String, dynamic>.from(options.data as Map);
    } else if (requestStream != null) {
      final raw = await requestStream.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      if (raw.isNotEmpty) body = jsonDecode(utf8.decode(raw));
    }

    if (method == 'GET' && path == '/member/coach-outcomes') {
      if (failGetMemberOutcomes) {
        return _json({
          'error': {'code': 'SERVICE_UNAVAILABLE', 'message': 'Không tải được thành quả'},
        }, status: 503);
      }
      return _json(deleted ? const <Object>[] : [outcome]);
    }
    if (method == 'PATCH' && path == '/member/coach-outcomes/outcome-1') {
      if (failPatchConsent) {
        return _json({
          'error': {'code': 'SERVICE_UNAVAILABLE', 'message': 'Lỗi cập nhật quyền hiển thị'},
        }, status: 503);
      }
      final map = Map<String, dynamic>.from(body as Map);
      lastPatchBody = map;
      if (map.containsKey('decision')) outcome['status'] = map['decision'];
      if (outcome['status'] == 'APPROVED' && map.containsKey('allowRealName')) {
        outcome['allowRealName'] = map['allowRealName'];
      } else if (outcome['status'] != 'APPROVED') {
        outcome['allowRealName'] = false;
      }
      return _json(outcome);
    }
    if (method == 'GET' && path == '/coaches/coach-1/outcomes') {
      if (deleted || outcome['status'] != 'APPROVED') {
        return _json(const <Object>[]);
      }
      final showName = outcome['allowRealName'] == true;
      return _json([
        {
          ...outcome,
          'studentName': showName ? 'Trần Gia Huy' : 'Học viên ẩn danh',
          'studentInitials': showName ? 'TH' : 'HV',
        },
      ]);
    }
    if (method == 'GET' && path == '/coach/members/member-1/outcomes') {
      return _json(deleted ? const <Object>[] : [outcome]);
    }
    if (method == 'DELETE' && path == '/coach/outcomes/outcome-1') {
      deleted = true;
      deletedOutcomeIds.add('outcome-1');
      return _json({'deleted': true, 'id': 'outcome-1'});
    }
    if (path == '/coaches/coach-1/work-slots') {
      return _json({'days': const <Object>[]});
    }
    return _json(const <Object>[]);
  }

  @override
  void close({bool force = false}) {}
}

class _StaticCoachService implements CoachSelectionService {
  @override
  Future<CoachProfile> getCoach(String id) async => const CoachProfile(
    id: 'coach-1',
    fullName: 'Coach Demo',
    specialties: ['Tăng cơ'],
    memberLimit: 8,
    usedSlots: 4,
    availableSlots: 4,
  );

  @override
  Future<List<CoachProfile>> getCoaches() async => const [];

  @override
  Future<CoachRequest> sendRequest(String coachId, String? message) async =>
      throw UnimplementedError();
}

class _StaticCoachMembersService implements CoachMembersService {
  @override
  Future<CoachMemberDetail> getMember(String memberId) async =>
      const CoachMemberDetail(
        relationshipId: 'rel-1',
        memberId: 'member-1',
        status: 'ACTIVE',
        memberFullName: 'Trần Gia Huy',
        email: 'huy@example.com',
      );

  @override
  Future<List<CoachMemberSummary>> getMembers() async => const [];

  @override
  Future<List<CoachTerminationRequest>> getTerminationRequests() async =>
      const [];

  @override
  Future<void> requestTermination(String relationshipId, String reason) async {}

  @override
  Future<CoachTerminationRequest> respondTermination(
    String requestId, {
    required String decision,
    String? reason,
  }) => throw UnimplementedError();
}
