import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:meta_gym_app/app/meta_gym_app.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_member_detail_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_members_page.dart';
import 'package:meta_gym_app/features/messaging/presentation/chat_detail_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/coach_sessions_page.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';
import 'package:provider/provider.dart';

const _coachUser = AuthUser(
  id: 'coach-a-id',
  email: 'coach@metagym.local',
  fullName: 'Coach Demo',
  role: UserRole.coach,
  status: 'ACTIVE',
);

void main() {
  testWidgets(
    'CAPI-04: CoachHomePage distinguishes 5/8 slots vs 4 ACTIVE, surfaces 503 on notifications/work-slots/offers, preserves prior data on refresh error, and recovers on retry',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi04MockAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _InMemoryTokenStorage('coach-token'),
        (_) async => _coachUser,
      );

      await tester.pumpWidget(
        MetaGymApp(sessionController: controller, apiClient: api),
      );
      await tester.pumpAndSettle();

      // Contract distinction: 5/8 occupied seats (including 1 PAUSED) vs 2 weekly sessions today
      expect(find.text('5/8'), findsOneWidget);
      expect(find.text('Còn 3 suất'), findsOneWidget);
      expect(find.text('Còn 3 suất trống'), findsOneWidget);
      expect(find.text('Ca dạy tuần này'), findsOneWidget);
      expect(find.text('2 ca'), findsOneWidget);

      // Fail secondary endpoints on refresh (work-slots & notifications return 503)
      adapter.failWorkSlots = true;
      adapter.failNotifications = true;
      await tester.drag(find.byType(ListView).first, const Offset(0, 350));
      await tester.pumpAndSettle();

      // Error banner + retry must appear AND previous loaded 5/8 + schedule data must stay preserved
      expect(find.byTooltip('Thử lại'), findsOneWidget);
      expect(find.text('5/8'), findsOneWidget);
      expect(find.text('TEST Coach · Bình'), findsWidgets);

      // Recover on retry
      adapter.failWorkSlots = false;
      adapter.failNotifications = false;
      await tester.tap(find.byTooltip('Thử lại'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Thử lại'), findsNothing);
      expect(find.text('5/8'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CAPI-04: Booking detail sheet CTAs on CoachHomePage preserve memberId and bookingId',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi04MockAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _InMemoryTokenStorage('coach-token'),
        (_) async => _coachUser,
      );

      await tester.pumpWidget(
        MetaGymApp(sessionController: controller, apiClient: api),
      );
      await tester.pumpAndSettle();

      // Open booking detail sheet from "Ca dạy tiếp theo"
      await tester.tap(find.text('Ca dạy tiếp theo'));
      await tester.pumpAndSettle();

      // 1. Open student detail with exact memberId
      expect(find.text('Xem hồ sơ học viên'), findsOneWidget);
      await tester.tap(find.text('Xem hồ sơ học viên'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachMemberDetailPage), findsOneWidget);
      final detailWidget = tester.widget<CoachMemberDetailPage>(
        find.byType(CoachMemberDetailPage),
      );
      expect(detailWidget.memberId, 'member-active-1');
      await _popTopPage(tester, CoachMemberDetailPage);

      // 2. Open direct chat for exact memberId
      await tester.tap(find.text('Ca dạy tiếp theo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhắn tin'));
      await tester.pumpAndSettle();
      expect(find.byType(ConversationDetailPage), findsOneWidget);
      final chatWidget = tester.widget<ConversationDetailPage>(
        find.byType(ConversationDetailPage),
      );
      expect(chatWidget.conversation.memberId, 'member-active-1');
      await _popTopPage(tester, ConversationDetailPage);

      // 3. Open CoachSessionsPage with initialBookingId preserved
      await tester.tap(find.text('Ca dạy tiếp theo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở trang Lịch dạy'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachSessionsPage), findsOneWidget);
      final sessionsWidget = tester.widget<CoachSessionsPage>(
        find.byType(CoachSessionsPage),
      );
      expect(sessionsWidget.initialBookingId, 'bk-active-1');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CAPI-04: CoachMembersPage preserves roster on refresh error and CoachMemberDetailPage CTAs preserve memberId, filter sessions, and show outcomes error instead of false empty',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi04MockAdapter()..failOutcomes = true;
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _InMemoryTokenStorage('coach-token'),
        (_) async => _coachUser,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: controller),
            Provider<ApiClient>.value(value: api),
            Provider<CoachMembersService>(
              create: (_) => CoachMembersApi(api),
            ),
          ],
          child: const MaterialApp(home: CoachMembersPage()),
        ),
      );
      await tester.pumpAndSettle();

      // Roster loaded 5 members (4 ACTIVE, 1 PAUSED)
      expect(find.text('5 / 8 suất'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('members-filter-active')),
          matching: find.text('4'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('members-filter-paused')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );

      // Refresh failure on roster keeps existing 5 members visible alongside error + retry
      adapter.failMembers = true;
      await tester.drag(find.byType(ListView).first, const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(find.text('5 / 8 suất'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      // Retry recovers roster
      adapter.failMembers = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsNothing);

      // Tap ACTIVE member -> outcomes API fails with 503 -> must show error instead of "Chưa có thành quả"
      await tester.tap(find.text('TEST Coach · Bình'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachMemberDetailPage), findsOneWidget);
      expect(find.text('Chưa có thành quả nào được gửi cho học viên này.'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        250,
      );
      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );

      // Scroll all the way back to top so row 1 (Giáo trình / Thực đơn) & row 2 (Lịch dạy) sit below header
      await tester.drag(find.byType(ListView).first, const Offset(0, 900));
      await tester.pumpAndSettle();

      // Open Lịch dạy -> filtered specifically to member-active-1 (shows 1 session, hides member-active-2's session)
      await tester.tap(find.text('Lịch dạy'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachSessionsPage), findsOneWidget);
      final filteredSessions = tester.widget<CoachSessionsPage>(
        find.byType(CoachSessionsPage),
      );
      expect(filteredSessions.filterMemberId, 'member-active-1');
      expect(find.text('Học viên: TEST Coach · Bình'), findsOneWidget);
      expect(find.text('TEST Coach · Mai Anh'), findsNothing);
      await _popTopPage(tester, CoachSessionsPage);

      // Open Giáo trình -> CoachPlanDetailPage directly with exact memberId
      await tester.tap(find.text('Giáo án tập luyện'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachPlanDetailPage), findsOneWidget);
      final planDetailPage = tester.widget<CoachPlanDetailPage>(
        find.byType(CoachPlanDetailPage),
      );
      expect(planDetailPage.memberId, 'member-active-1');
      expect(planDetailPage.readOnly, isFalse);
      await _popTopPage(tester, CoachPlanDetailPage);

      // Open Thực đơn -> MealPlansPage with exact memberId & editable=true
      await tester.tap(find.text('Thực đơn dinh dưỡng'));
      await tester.pumpAndSettle();
      expect(find.byType(MealPlansPage), findsOneWidget);
      final mealPage = tester.widget<MealPlansPage>(find.byType(MealPlansPage));
      expect(mealPage.memberId, 'member-active-1');
      expect(mealPage.editable, isTrue);
      await _popTopPage(tester, MealPlansPage);

      // If startConversation fails, do NOT silently fallback to empty conversations list; show error snackbar
      adapter.failStartConversation = true;
      await tester.tap(find.text('Nhắn tin').first);
      await tester.pumpAndSettle();
      expect(find.byType(ConversationDetailPage), findsNothing);
      expect(find.byType(MetaNotice), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'B04-R1: partial refresh keeps failing source entries (V1 fail/V2 ok, V2 fail/V1 ok, both fail) and 200 [] clears only its own source',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi04MockAdapter()..includeV1Session = true;
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final controller = SessionController(
        _InMemoryTokenStorage('coach-token'),
        (_) async => _coachUser,
      );

      await tester.pumpWidget(
        MetaGymApp(sessionController: controller, apiClient: api),
      );
      await tester.pumpAndSettle();

      // Initial load: 1 V1 ("Review V1 ca", earliest -> nextBooking) + 2 V2 = 3 ca hôm nay · 3 sắp tới
      expect(find.textContaining('Review V1 ca'), findsWidgets);
      expect(find.text('Hôm nay: 3 ca · 3 sắp tới'), findsOneWidget);

      // Case 1: V1 fails (503), V2 succeeds (200) -> V1 survives + V2 refreshed + error banner shown
      adapter.failTrainingSessions = true;
      await tester.drag(find.byType(ListView).first, const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Review V1 ca'),
        findsWidgets,
        reason: 'V1 entry must survive when training-sessions fails while coach-bookings succeeds',
      );
      expect(find.text('Hôm nay: 3 ca · 3 sắp tới'), findsOneWidget);
      expect(find.byTooltip('Thử lại'), findsOneWidget);

      // Case 2: V2 fails (503), V1 succeeds (200) -> V1 stays + V2 entries preserved (no JSON re-parse loss)
      adapter.failTrainingSessions = false;
      adapter.failBookings = true;
      await tester.tap(find.byTooltip('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Review V1 ca'), findsWidgets);
      expect(
        find.text('Hôm nay: 3 ca · 3 sắp tới'),
        findsOneWidget,
        reason: 'V2 entries must survive when coach-bookings fails while training-sessions succeeds',
      );
      expect(find.byTooltip('Thử lại'), findsOneWidget);

      // Case 3: Both V1 and V2 fail (503 + 503) -> all 3 entries remain preserved with retry banner
      adapter.failTrainingSessions = true;
      await tester.tap(find.byTooltip('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Review V1 ca'), findsWidgets);
      expect(find.text('Hôm nay: 3 ca · 3 sắp tới'), findsOneWidget);
      expect(find.byTooltip('Thử lại'), findsOneWidget);

      // Case 4: V1 returns 200 [], V2 succeeds (200 with bk-active-1/2) -> V1 cleared, V2 remains (2 ca), CTA context intact
      adapter.failTrainingSessions = false;
      adapter.failBookings = false;
      adapter.emptyTrainingSessions = true;
      await tester.tap(find.byTooltip('Thử lại'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Review V1 ca'),
        findsNothing,
        reason: '200 [] from V1 must clear stale V1 entries',
      );
      expect(find.text('Hôm nay: 2 ca · 2 sắp tới'), findsOneWidget);
      expect(find.byTooltip('Thử lại'), findsNothing);
      expect(find.text('TEST Coach · Bình'), findsWidgets);

      // Verify booking detail CTA still preserves V2 bk-active-1 & member-active-1 context
      await tester.tap(find.text('Ca dạy tiếp theo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở trang Lịch dạy'));
      await tester.pumpAndSettle();
      final sessionsWidget = tester.widget<CoachSessionsPage>(
        find.byType(CoachSessionsPage),
      );
      expect(sessionsWidget.initialBookingId, 'bk-active-1');
      while (find.byType(CoachSessionsPage).evaluate().isNotEmpty) {
        await _popTopPage(tester, CoachSessionsPage);
      }

      // Case 5: V1 reloads (200), then V2 returns 200 [] while V1 fails 503 -> ONLY V2 cleared, V1 survives (1 ca)
      adapter.emptyTrainingSessions = false;
      await tester.drag(find.byType(ListView).first, const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(find.text('Hôm nay: 3 ca · 3 sắp tới'), findsOneWidget);

      adapter.failTrainingSessions = true;
      adapter.emptyBookings = true;
      await tester.drag(find.byType(ListView).first, const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(find.textContaining('Review V1 ca'), findsWidgets);
      expect(
        find.text('Hôm nay: 1 ca · 1 sắp tới'),
        findsOneWidget,
        reason: '200 [] from V2 must clear only V2 entries while preserving V1 on 503',
      );
      expect(find.byTooltip('Thử lại'), findsOneWidget);

      // Case 6: Both return 200 [] -> hides Ca dạy tiếp theo card completely
      adapter.failTrainingSessions = false;
      adapter.emptyTrainingSessions = true;
      await tester.tap(find.byTooltip('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Hôm nay trống · 0 sắp tới'), findsOneWidget);
      expect(find.text('Ca dạy tiếp theo'), findsNothing);
      expect(find.text('Chưa có ca dạy nào sắp tới'), findsNothing);
      expect(find.byTooltip('Thử lại'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _popTopPage(WidgetTester tester, Type pageType) async {
  Navigator.of(tester.element(find.byType(pageType))).pop();
  await tester.pumpAndSettle();
}

class _InMemoryTokenStorage implements TokenStorage {
  _InMemoryTokenStorage(this.token);
  String? token;
  @override
  Future<void> delete() async => token = null;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String value) async => token = value;
}

class _Capi04MockAdapter implements HttpClientAdapter {
  bool includeV1Session = false;
  bool failTrainingSessions = false;
  bool failBookings = false;
  bool emptyTrainingSessions = false;
  bool emptyBookings = false;
  bool failWorkSlots = false;
  bool failNotifications = false;
  bool failMembers = false;
  bool failOutcomes = false;
  bool failStartConversation = false;

  ResponseBody _error(int status, String code, String message) => ResponseBody.fromString(
    jsonEncode({'error': {'code': code, 'message': message, 'details': {}}}),
    status,
    headers: {Headers.contentTypeHeader: ['application/json']},
  );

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
    final nowUtc = DateTime.now().toUtc();
    final gymNow = nowUtc.add(const Duration(hours: 7));
    final gymTodayV1Max = DateTime.utc(
      gymNow.year,
      gymNow.month,
      gymNow.day,
      23,
      0,
    );
    final gymTodayV2Max = DateTime.utc(
      gymNow.year,
      gymNow.month,
      gymNow.day,
      23,
      30,
    );
    final v1GymCandidate = gymNow.add(const Duration(minutes: 20));
    final v1GymStart = v1GymCandidate.isAfter(gymTodayV1Max)
        ? gymTodayV1Max
        : v1GymCandidate;
    final v1StartUtc = v1GymStart.subtract(const Duration(hours: 7));
    final v1EndUtc = v1StartUtc.add(const Duration(minutes: 90));

    final v2GymCandidate = gymNow.add(const Duration(hours: 2));
    final v2GymStart = v2GymCandidate.isAfter(gymTodayV2Max)
        ? gymTodayV2Max
        : v2GymCandidate;
    final startUtc = v2GymStart.subtract(const Duration(hours: 7));
    final endUtc = startUtc.add(const Duration(minutes: 90));

    final v2SecondGymStart = v2GymStart.add(const Duration(minutes: 15));
    final v2SecondStartUtc = (v2SecondGymStart.day == gymNow.day
            ? v2SecondGymStart
            : gymTodayV2Max)
        .subtract(const Duration(hours: 7));
    final v2SecondEndUtc = v2SecondStartUtc.add(const Duration(minutes: 90));

    if (options.path == '/coach/training-sessions' && failTrainingSessions) {
      return _error(503, 'SERVICE_UNAVAILABLE', 'V1 unavailable');
    }
    if (options.path == '/coach-bookings' && failBookings) {
      return _error(503, 'SERVICE_UNAVAILABLE', 'V2 unavailable');
    }
    if (options.path == '/coaches/coach-a-id/work-slots' && failWorkSlots) {
      return _error(503, 'SERVICE_UNAVAILABLE', 'Lỗi lịch tuần 503');
    }
    if (options.path == '/coach-notifications' && failNotifications) {
      return _error(503, 'SERVICE_UNAVAILABLE', 'Lỗi thông báo 503');
    }
    if (options.path == '/coach/members' && failMembers) {
      return _error(503, 'SERVICE_UNAVAILABLE', 'Không tải được danh sách học viên');
    }
    if (options.path == '/coach/members/member-active-1/outcomes' && failOutcomes) {
      return _error(503, 'SERVICE_UNAVAILABLE', 'Tạm thời không tải được thành quả học viên');
    }
    if (options.path == '/conversations' && options.method == 'POST' && failStartConversation) {
      return _error(503, 'SERVICE_UNAVAILABLE', 'Không mở được hội thoại với học viên');
    }

    return switch (options.path) {
      '/coaches/coach-a-id' => _ok({
        'id': 'coach-a-id',
        'fullName': 'Coach Demo',
        'memberLimit': 8,
        'usedSlots': 5,
        'availableSlots': 3,
        'specialties': ['Sức mạnh'],
      }),
      '/coach/members' => _ok([
        {'id': 'rel-1', 'memberId': 'member-active-1', 'memberFullName': 'TEST Coach · Bình', 'status': 'ACTIVE'},
        {'id': 'rel-2', 'memberId': 'member-active-2', 'memberFullName': 'TEST Coach · Mai Anh', 'status': 'ACTIVE'},
        {'id': 'rel-3', 'memberId': 'member-active-3', 'memberFullName': 'TEST Coach · Dũng', 'status': 'ACTIVE'},
        {'id': 'rel-4', 'memberId': 'member-active-4', 'memberFullName': 'TEST Coach · Linh', 'status': 'ACTIVE'},
        {'id': 'rel-5', 'memberId': 'member-paused-5', 'memberFullName': 'TEST Coach · Hạnh', 'status': 'PAUSED', 'pauseReason': 'MEMBERSHIP_EXPIRED'},
      ]),
      '/coach/members/member-active-1' => _ok({
        'id': 'rel-1',
        'status': 'ACTIVE',
        'member': {
          'id': 'member-active-1',
          'fullName': 'TEST Coach · Bình',
          'email': 'gain@coachtest.metagym.local',
          'fitnessGoal': 'Tăng cơ',
          'heightCm': 170,
          'weightKg': 65,
          'bodyFatPercent': 22,
          'healthNotes': 'Ổn định',
          'injuryNotes': 'Không',
        },
      }),
      '/early-termination-requests/me' => _ok(<Object>[]),
      '/coach/members/member-active-1/outcomes' => _ok(<Object>[]),
      '/coach/members/member-active-1/training-plans' => _ok(<Object>[]),
      '/catalog/exercises' => _ok(<Object>[]),
      '/coach/meal-plans/member-active-1' => _ok({'items': <Object>[]}),
      '/nutrition-foods' => _ok(<Object>[]),
      '/conversations' when options.method == 'POST' => _ok({
        'id': 'conv-1',
        'relationshipId': 'rel-1',
        'status': 'ACTIVE',
        'memberId': 'member-active-1',
        'coachId': 'coach-a-id',
        'memberName': 'TEST Coach · Bình',
        'coachName': 'Coach Demo',
        'unreadCount': 0,
      }),
      '/conversations/rel-1/messages' => _ok(<Object>[]),
      '/coach/training-sessions' => _ok(
        includeV1Session && !emptyTrainingSessions
            ? [
                {
                  'id': 'v1-review',
                  'memberId': 'member-active-1',
                  'title': 'Review V1 ca',
                  'scheduledStartAt': v1StartUtc.toIso8601String(),
                  'scheduledEndAt': v1EndUtc.toIso8601String(),
                  'status': 'SCHEDULED',
                },
              ]
            : <Object>[],
      ),
      '/coach-bookings' => _ok(
        emptyBookings
            ? <Object>[]
            : [
                {
                  'id': 'bk-active-1',
                  'entitlementId': 'ent-1',
                  'memberId': 'member-active-1',
                  'coachId': 'coach-a-id',
                  'startsAt': startUtc.toIso8601String(),
                  'endsAt': endUtc.toIso8601String(),
                  'status': 'BOOKED',
                  'memberName': 'TEST Coach · Bình',
                  'coachName': 'Coach Demo',
                },
                {
                  'id': 'bk-active-2',
                  'entitlementId': 'ent-2',
                  'memberId': 'member-active-2',
                  'coachId': 'coach-a-id',
                  'startsAt': v2SecondStartUtc.toIso8601String(),
                  'endsAt': v2SecondEndUtc.toIso8601String(),
                  'status': 'BOOKED',
                  'memberName': 'TEST Coach · Mai Anh',
                  'coachName': 'Coach Demo',
                },
              ],
      ),
      '/coach-notifications' => _ok([
        {'id': '1', 'kind': 'BOOKED', 'subjectId': 'bk-active-1', 'readAt': null},
      ]),
      '/coach-packages' => _ok([
        {'code': 'BASIC', 'name': 'Cơ bản', 'sessionCount': 10, 'durationDays': 30, 'price': 1500000, 'status': 'ACTIVE'},
      ]),
      '/coaches/coach-a-id/work-slots' => _ok({
        'days': [
          for (var w = 1; w <= 6; w++)
            {'weekday': w, 'starts': ['08:30', '10:00', '11:30', '13:00']},
        ],
      }),
      '/coach-bookings/blocks' => _ok(<Object>[]),
      _ => _ok(<Object>[]),
    };
  }

  @override
  void close({bool force = false}) {}
}
