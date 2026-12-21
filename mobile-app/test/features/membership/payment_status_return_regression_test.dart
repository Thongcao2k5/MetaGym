import 'dart:async';
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/app/app_router.dart';
import 'package:meta_gym_app/app/meta_gym_app.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/login_page.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coach/presentation/coach_home_page.dart';
import 'package:meta_gym_app/features/member/presentation/member_home_page.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/data/payment_history_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_checkout_page.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_page.dart';
import 'package:meta_gym_app/features/membership/presentation/payment_detail_page.dart';
import 'package:meta_gym_app/features/membership/presentation/payment_history_page.dart';
import 'package:provider/provider.dart';

const _defaultPlan = MembershipPlan(
  id: 'plan-month-1',
  name: 'Gói tháng',
  price: 500000,
  durationDays: 30,
  status: 'ACTIVE',
);

const _defaultQuote = MembershipQuote(
  price: 500000,
  durationDays: 30,
  startDate: '2026-10-22',
  endDate: '2026-11-20',
);

const _memberUser = AuthUser(
  id: 'member-pay-1',
  email: 'member-pay@metagym.local',
  fullName: 'Member Payment',
  role: UserRole.member,
  status: 'ACTIVE',
);

const _coachUser = AuthUser(
  id: 'coach-pay-1',
  email: 'coach-pay@metagym.local',
  fullName: 'Coach Payment',
  role: UserRole.coach,
  status: 'ACTIVE',
);

Payment _vietQrPending(String id, String code) => Payment(
  id: id,
  status: 'PENDING',
  method: 'VIETQR',
  planName: 'Gói tháng',
  amount: 500000,
  transactionCode: code,
  qrPayload:
      '00020101021238540010A00000072701240006970422011003454599070208QRIBFTTA530370454065000005802VN62070803$code'
      '6304ABCD',
  bankTransfer: VietQrTransferInfo(
    bankBin: '970422',
    bankCode: 'MB',
    bankName: 'MB Bank',
    accountNumber: '0345459907',
    accountName: 'META GYM FITNESS',
    transferContent: code,
  ),
);

class _FakePaymentMembershipService
    implements
        MembershipService,
        MembershipCheckoutService,
        MembershipOnlinePaymentService {
  _FakePaymentMembershipService({
    this.createPaymentHandler,
    this.reconcileHandler,
  });

  final Future<Payment> Function(String planId, String idempotencyKey, int seq)?
  createPaymentHandler;
  final Future<Payment> Function(String id, String method, int seq)?
  reconcileHandler;
  Future<List<MembershipPlan>> Function()? getPlansHandler;

  final List<String> idempotencyKeys = <String>[];
  final List<({String id, String method})> reconcileRequests =
      <({String id, String method})>[];
  int createCalls = 0;
  int reconcileCalls = 0;
  int getCurrentMembershipsCalls = 0;
  int getMembershipHistoryCalls = 0;

  Payment? pendingPayment;
  List<Membership> currentMemberships = const <Membership>[];
  List<Membership> membershipHistory = const <Membership>[];

  @override
  Future<List<MembershipPlan>> getPlans() async =>
      getPlansHandler != null
      ? await getPlansHandler!()
      : const <MembershipPlan>[_defaultPlan];

  @override
  Future<MembershipQuote> getQuote(String planId) async => _defaultQuote;

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) async {
    createCalls += 1;
    idempotencyKeys.add(idempotencyKey);
    final handler = createPaymentHandler;
    if (handler != null) {
      final created = await handler(planId, idempotencyKey, createCalls);
      pendingPayment = created.status == 'PENDING' ? created : null;
      return created;
    }
    final created = _vietQrPending('pay-vqr-$createCalls', 'MGVQR$createCalls');
    pendingPayment = created;
    return created;
  }

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) =>
      throw UnsupportedError('Mock payment mode is disabled');

  @override
  Future<Payment?> getPendingPayment() async => pendingPayment;

  @override
  Future<Payment> getPayment(String id) async => pendingPayment!;

  @override
  Future<Payment> cancelPayment(String id) async {
    pendingPayment = null;
    return Payment(id: id, status: 'CANCELLED', method: 'VIETQR');
  }

  @override
  Future<Payment> reconcileOnlinePayment(
    String id, {
    required String method,
  }) async {
    reconcileCalls += 1;
    reconcileRequests.add((id: id, method: method));
    final handler = reconcileHandler;
    if (handler != null) {
      return handler(id, method, reconcileCalls);
    }
    return pendingPayment ?? _vietQrPending(id, 'MGPEND');
  }

  @override
  Future<List<Membership>> getCurrentMemberships() async {
    getCurrentMembershipsCalls += 1;
    return currentMemberships;
  }

  @override
  Future<List<Membership>> getMembershipHistory() async {
    getMembershipHistoryCalls += 1;
    return membershipHistory;
  }
}

class _FakePaymentHistoryService implements PaymentHistoryService {
  _FakePaymentHistoryService({required this.payments});

  final List<Payment> payments;
  String? loadedPaymentId;

  @override
  Future<List<Payment>> getPayments() async => payments;

  @override
  Future<Payment> getPayment(String id) async {
    loadedPaymentId = id;
    return payments.firstWhere((item) => item.id == id);
  }

  @override
  Future<List<Membership>> getCurrentMemberships() async =>
      const <Membership>[];
}

class _MemoryTokenStorage implements TokenStorage {
  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> delete() async {
    _token = null;
  }
}

class _MemoryPrefStorage implements AuthPreferenceStorage {
  bool _rememberMe = true;
  String? _rememberedEmail;

  @override
  Future<bool> readRememberMe() async => _rememberMe;

  @override
  Future<void> writeRememberMe(bool rememberMe) async {
    _rememberMe = rememberMe;
  }

  @override
  Future<String?> readRememberedEmail() async => _rememberedEmail;

  @override
  Future<void> writeRememberedEmail(String? email) async {
    _rememberedEmail = email;
  }
}

class _LocalStubHttpAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{"data":[]}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<({GoRouter router, SessionController session})> _pumpAppUnauthenticated(
  WidgetTester tester, {
  required MembershipService membershipService,
}) async {
  FlutterSecureStorage.setMockInitialValues(<String, String>{});
  tester.view.physicalSize = const Size(393, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final session = SessionController(
    _MemoryTokenStorage(),
    (_) async => throw UnimplementedError('No active session'),
    preferenceStorage: _MemoryPrefStorage(),
  );
  final apiClient = ApiClient.withAdapter(
    config: ApiConfig.fromEnvironment(),
    adapter: _LocalStubHttpAdapter(),
    accessTokenProvider: () => session.accessToken,
    onSessionExpired: session.expire,
  );

  await tester.pumpWidget(
    MetaGymApp(
      sessionController: session,
      apiClient: apiClient,
      membershipService: membershipService,
    ),
  );
  await tester.pumpAndSettle();

  final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
  return (router: materialApp.routerConfig! as GoRouter, session: session);
}

void main() {
  testWidgets(
    'pending VietQR never confirms locally, preserves pending on reconcile error, and settles only on backend SUCCESS',
    (tester) async {
      var mode = 'PENDING';
      late final _FakePaymentMembershipService service;
      service = _FakePaymentMembershipService(
        reconcileHandler: (id, method, _) async {
          if (mode == 'PENDING') {
            return _vietQrPending(id, 'MGVQR1');
          }
          if (mode == 'ERROR') {
            throw const ApiException(
              kind: ApiExceptionKind.network,
              message: 'Mất kết nối tạm thời.',
            );
          }
          const settled = Membership(
            id: 'mem-settled-1',
            startDate: '2026-10-22',
            endDate: '2026-11-20',
            status: 'ACTIVE',
            planName: 'Gói tháng',
            sourcePaymentId: 'pay-vqr-1',
          );
          service.pendingPayment = null;
          service.currentMemberships = const <Membership>[settled];
          service.membershipHistory = const <Membership>[settled];
          return Payment(
            id: id,
            status: 'SUCCESS',
            method: method,
            planName: 'Gói tháng',
            amount: 500000,
            transactionCode: 'MGVQR1',
            membershipId: 'mem-settled-1',
          );
        },
      );
      final controller = MembershipController(service);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<MembershipController>.value(
          value: controller,
          child: const MaterialApp(home: MembershipPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('empty-membership-cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('checkout-pay-submit')));
      await tester.pumpAndSettle();

      expect(find.text('Chuyển khoản VietQR'), findsOneWidget);
      expect(find.byKey(const Key('vietqr-auto-status-bar')), findsOneWidget);

      // Backend still PENDING -> never confirms locally.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(service.reconcileCalls, greaterThanOrEqualTo(1));
      expect(service.getCurrentMembershipsCalls, 1);
      expect(controller.pendingPayment?.status, 'PENDING');
      expect(controller.memberships, isEmpty);
      expect(controller.purchaseResult, isNull);
      expect(find.textContaining('Thanh toán thành công'), findsNothing);

      // Transient network error on reconcile -> surfaces error and keeps PENDING.
      mode = 'ERROR';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Mất kết nối tạm thời.'), findsOneWidget);
      expect(controller.pendingPayment?.status, 'PENDING');
      expect(controller.memberships, isEmpty);
      expect(find.textContaining('Thanh toán thành công'), findsNothing);

      // Backend confirms SUCCESS -> fetches memberships/history and renders success.
      mode = 'SUCCESS';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.textContaining('Thanh toán thành công'), findsOneWidget);
      expect(controller.pendingPayment, isNull);
      expect(controller.memberships, hasLength(1));
      expect(controller.purchaseResult?.id, 'mem-settled-1');

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'server-side CANCELLED and EXPIRED clear pending without activating membership and allow retry with new idempotency key',
    (tester) async {
      var nextStatus = 'CANCELLED';
      late final _FakePaymentMembershipService service;
      service = _FakePaymentMembershipService(
        reconcileHandler: (id, method, _) async {
          service.pendingPayment = null;
          return Payment(
            id: id,
            status: nextStatus,
            method: method,
            planName: 'Gói tháng',
            amount: 500000,
            transactionCode: 'MGTERM-$nextStatus',
          );
        },
      );
      final controller = MembershipController(service);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<MembershipController>.value(
          value: controller,
          child: const MaterialApp(home: MembershipPage()),
        ),
      );
      await tester.pumpAndSettle();

      // First purchase -> backend closes order as CANCELLED.
      await tester.tap(find.byKey(const Key('empty-membership-cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('checkout-pay-submit')));
      await tester.pumpAndSettle();
      expect(service.idempotencyKeys, hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('Kết quả giao dịch'), findsOneWidget);
      expect(find.text('Giao dịch đã đóng'), findsOneWidget);
      expect(
        find.text('Trạng thái giao dịch hiện tại: Đã hủy.'),
        findsOneWidget,
      );
      expect(find.text('Về Gói tập'), findsOneWidget);
      expect(find.textContaining('Thanh toán thành công'), findsNothing);
      expect(controller.pendingPayment, isNull);
      expect(controller.memberships, isEmpty);
      expect(controller.purchaseResult, isNull);
      expect(service.getCurrentMembershipsCalls, 1);

      // Return to MembershipPage -> no pending banner, ready to retry.
      await tester.ensureVisible(find.text('Về Gói tập'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Về Gói tập'));
      await tester.pumpAndSettle();
      expect(find.text('Giao dịch chờ thanh toán'), findsNothing);
      expect(find.byKey(const Key('empty-membership-cta')), findsOneWidget);

      // Retry purchase -> uses a NEW idempotency key; backend expires order.
      nextStatus = 'EXPIRED';
      await tester.tap(find.byKey(const Key('empty-membership-cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('checkout-pay-submit')));
      await tester.pumpAndSettle();
      expect(service.idempotencyKeys, hasLength(2));
      expect(service.idempotencyKeys.toSet(), hasLength(2));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('Thanh toán không thành công'), findsOneWidget);
      expect(
        find.text('Trạng thái giao dịch hiện tại: EXPIRED.'),
        findsOneWidget,
      );
      expect(find.text('Về Gói tập'), findsOneWidget);
      expect(find.textContaining('Thanh toán thành công'), findsNothing);
      expect(controller.pendingPayment, isNull);
      expect(controller.memberships, isEmpty);
      expect(controller.purchaseResult, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'FAILED VNPay app-return shows failure, retry after 503 reuses idempotency key, and reconcile error falls back cleanly',
    (tester) async {
      const failedReturnId = '11111111-1111-4111-8111-111111111111';
      final service = _FakePaymentMembershipService(
        createPaymentHandler: (planId, key, seq) async {
          if (seq == 1) {
            throw const ApiException(
              kind: ApiExceptionKind.server,
              statusCode: 503,
              message: 'Máy chủ đang gặp sự cố. Vui lòng thử lại sau.',
            );
          }
          return _vietQrPending('pay-retry-1', 'MGRETRY1');
        },
        reconcileHandler: (id, method, _) async {
          if (id == failedReturnId) {
            return Payment(
              id: id,
              status: 'FAILED',
              method: method,
              planName: 'Gói tháng',
              amount: 500000,
              transactionCode: 'MGFAIL1',
            );
          }
          return _vietQrPending(id, 'MGRETRY1');
        },
      );
      final controller = MembershipController(service);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<MembershipController>.value(
          value: controller,
          child: const MaterialApp(
            home: MembershipPage(
              paymentReturnId: failedReturnId,
              paymentReturnMethod: 'VNPAY',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.reconcileRequests.first.id, failedReturnId);
      expect(service.reconcileRequests.first.method, 'VNPAY');
      expect(service.getCurrentMembershipsCalls, 0);
      expect(find.text('Kết quả giao dịch'), findsOneWidget);
      expect(find.text('Thanh toán không thành công'), findsOneWidget);
      expect(
        find.text('Trạng thái giao dịch hiện tại: Thất bại.'),
        findsOneWidget,
      );
      expect(find.text('VNPay Sandbox'), findsWidgets);
      expect(find.text('Về Gói tập'), findsOneWidget);
      expect(find.textContaining('Thanh toán thành công'), findsNothing);
      expect(controller.memberships, isEmpty);

      // Go back to MembershipPage and retry purchasing; first createPayment fails with 503.
      await tester.ensureVisible(find.text('Về Gói tập'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Về Gói tập'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('empty-membership-cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('checkout-pay-submit')));
      await tester.pumpAndSettle();

      expect(find.text('Thanh toán gói tập'), findsOneWidget);
      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(controller.memberships, isEmpty);
      expect(service.idempotencyKeys, hasLength(1));

      // Retry submit reuses the exact same idempotency key and reaches PENDING VietQR.
      await tester.tap(find.byKey(const Key('checkout-pay-submit')));
      await tester.pumpAndSettle();
      expect(service.idempotencyKeys, hasLength(2));
      expect(service.idempotencyKeys.toSet(), hasLength(1));
      expect(find.text('Chuyển khoản VietQR'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());

      // Controller-level reconcile failure preserves errorMessage and does not activate membership.
      final errService = _FakePaymentMembershipService(
        reconcileHandler: (id, method, _) async {
          throw const ApiException(
            kind: ApiExceptionKind.network,
            message: 'Không xác minh được giao dịch.',
          );
        },
      );
      final errController = MembershipController(errService);
      addTearDown(errController.dispose);
      final ok = await errController.resumeOnlinePayment(
        'pay-err-1',
        method: 'VNPAY',
      );
      expect(ok, isFalse);
      expect(errController.errorMessage, 'Không xác minh được giao dịch.');
      expect(errController.memberships, isEmpty);
      expect(errController.purchaseResult, isNull);

      // MEM-010 fixed: load() succeeds without wiping paymentReturnError, checkout stays closed,
      // and retry targets the exact same paymentId & method.
      final fallbackController = MembershipController(errService);
      addTearDown(fallbackController.dispose);
      const returnId = '44444444-4444-4444-8444-444444444444';
      await tester.pumpWidget(
        ChangeNotifierProvider<MembershipController>.value(
          value: fallbackController,
          child: const MaterialApp(
            home: MembershipPage(
              paymentReturnId: returnId,
              paymentReturnMethod: 'VNPAY',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MembershipCheckoutPage), findsNothing);
      expect(find.byKey(const Key('empty-membership-cta')), findsOneWidget);
      expect(fallbackController.paymentReturnError, 'Không xác minh được giao dịch.');
      expect(fallbackController.failedPaymentReturnId, returnId);
      expect(fallbackController.failedPaymentReturnMethod, 'VNPAY');
      expect(fallbackController.memberships, isEmpty);
      expect(find.byKey(const Key('payment-return-error-card')), findsOneWidget);
      expect(find.text('Không xác minh được giao dịch.'), findsOneWidget);
      expect(find.byKey(const Key('membership-load-error-card')), findsNothing);
    },
  );

  testWidgets(
    'MEM-010: return verify error survives load(), retries exact id/method to backend SUCCESS, keeps distinct load error visible, and clears on account switch',
    (tester) async {
      const returnId = '55555555-5555-4555-8555-555555555555';
      var attempt = 0;
      late final _FakePaymentMembershipService service;
      service = _FakePaymentMembershipService(
        reconcileHandler: (id, method, _) async {
          attempt += 1;
          if (attempt == 1) {
            throw const ApiException(
              kind: ApiExceptionKind.network,
              message: 'Chưa xác minh được giao dịch VNPAY.',
            );
          }
          const membership = Membership(
            id: 'mem-retry-ok',
            startDate: '2026-12-21',
            endDate: '2027-01-20',
            status: 'ACTIVE',
            planName: 'Gói tháng',
            sourcePaymentId: returnId,
          );
          service.currentMemberships = const <Membership>[membership];
          service.membershipHistory = const <Membership>[membership];
          return Payment(
            id: id,
            status: 'SUCCESS',
            method: method,
            planName: 'Gói tháng',
            amount: 500000,
            transactionCode: 'MGVNP555',
            membershipId: 'mem-retry-ok',
          );
        },
      );
      final controller = MembershipController(service);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<MembershipController>.value(
          value: controller,
          child: const MaterialApp(
            home: MembershipPage(
              paymentReturnId: returnId,
              paymentReturnMethod: 'VNPAY',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // First attempt fails -> error stays visible after load() succeeds; no local confirmation.
      expect(find.byType(MembershipCheckoutPage), findsNothing);
      expect(controller.memberships, isEmpty);
      expect(controller.purchaseResult, isNull);
      expect(find.byKey(const Key('payment-return-error-card')), findsOneWidget);
      expect(
        find.text('Chưa xác minh được giao dịch VNPAY.'),
        findsOneWidget,
      );
      expect(service.reconcileRequests, [(id: returnId, method: 'VNPAY')]);

      // Tap retry on the verification error card -> retries exact id & method -> backend SUCCESS.
      final retryBtn = find.descendant(
        of: find.byKey(const Key('payment-return-error-card')),
        matching: find.text('Thử lại'),
      );
      await tester.tap(retryBtn);
      await tester.pumpAndSettle();

      expect(service.reconcileRequests, [
        (id: returnId, method: 'VNPAY'),
        (id: returnId, method: 'VNPAY'),
      ]);
      expect(controller.paymentReturnError, isNull);
      expect(controller.failedPaymentReturnId, isNull);
      expect(controller.failedPaymentReturnMethod, isNull);
      expect(controller.purchaseResult?.id, 'mem-retry-ok');
      expect(find.byType(MembershipCheckoutPage), findsOneWidget);
      expect(find.text('Thanh toán thành công'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());

      // Distinct load error MUST NOT be obscured by payment return error.
      final bothErrService = _FakePaymentMembershipService(
        reconcileHandler: (id, method, _) async {
          throw const ApiException(
            kind: ApiExceptionKind.network,
            message: 'Lỗi xác minh giao dịch.',
          );
        },
      )..getPlansHandler = () async => throw const ApiException(
          kind: ApiExceptionKind.server,
          message: 'Lỗi tải danh sách gói.',
        );
      final session = SessionController(
        _MemoryTokenStorage(),
        (_) async => _memberUser,
        preferenceStorage: _MemoryPrefStorage(),
      );
      await session.authenticate(
        const AuthSession(accessToken: 'tok-a', user: _memberUser),
      );
      final bothController = MembershipController(
        bothErrService,
        session: session,
      );
      addTearDown(bothController.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<MembershipController>.value(
          value: bothController,
          child: const MaterialApp(
            home: MembershipPage(
              paymentReturnId: '66666666-6666-4666-8666-666666666666',
              paymentReturnMethod: 'MOMO',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('payment-return-error-card')), findsOneWidget);
      expect(find.text('Lỗi xác minh giao dịch.'), findsOneWidget);
      expect(find.byKey(const Key('membership-load-error-card')), findsOneWidget);
      expect(find.text('Lỗi tải danh sách gói.'), findsOneWidget);

      // Session/account switch clears verification error so it never leaks to another user.
      const otherMember = AuthUser(
        id: 'member-2',
        email: 'member2@metagym.local',
        fullName: 'Hội viên 2',
        role: UserRole.member,
        status: 'ACTIVE',
      );
      await session.authenticate(
        const AuthSession(accessToken: 'tok-b', user: otherMember),
      );
      expect(bothController.paymentReturnError, isNull);
      expect(bothController.failedPaymentReturnId, isNull);
      expect(bothController.failedPaymentReturnMethod, isNull);
      expect(bothController.errorMessage, isNull);
    },
  );

  test(
    'duplicate concurrent and sequential resumeOnlinePayment confirms only backend-backed membership',
    () async {
      final firstCompleter = Completer<Payment>();
      var callIndex = 0;
      late final _FakePaymentMembershipService service;
      service = _FakePaymentMembershipService(
        reconcileHandler: (id, method, _) {
          callIndex += 1;
          if (callIndex == 1) {
            return firstCompleter.future;
          }
          return Future<Payment>.value(
            Payment(
              id: id,
              status: 'SUCCESS',
              method: method,
              membershipId: 'mem-dup-1',
            ),
          );
        },
      );
      final controller = MembershipController(service);
      addTearDown(controller.dispose);

      // Concurrent duplicate callbacks trigger only one reconcile request.
      final first = controller.resumeOnlinePayment(
        'pay-dup-1',
        method: 'VNPAY',
      );
      final second = await controller.resumeOnlinePayment(
        'pay-dup-1',
        method: 'VNPAY',
      );
      expect(second, isFalse);
      expect(service.reconcileCalls, 1);

      // Backend returns SUCCESS without a membership row -> never fabricates one locally.
      firstCompleter.complete(
        const Payment(
          id: 'pay-dup-1',
          status: 'SUCCESS',
          method: 'VNPAY',
          membershipId: 'mem-dup-1',
        ),
      );
      expect(await first, isTrue);
      expect(controller.memberships, isEmpty);
      expect(controller.purchaseResult, isNull);
      expect(controller.pendingPayment, isNull);

      // Backend now returns the real ACTIVE membership; repeated callbacks stay deduplicated.
      const realMembership = Membership(
        id: 'mem-dup-1',
        startDate: '2026-10-22',
        endDate: '2026-11-20',
        status: 'ACTIVE',
        planName: 'Gói tháng',
        sourcePaymentId: 'pay-dup-1',
      );
      service.currentMemberships = const <Membership>[realMembership];
      service.membershipHistory = const <Membership>[realMembership];

      expect(
        await controller.resumeOnlinePayment('pay-dup-1', method: 'VNPAY'),
        isTrue,
      );
      expect(
        await controller.resumeOnlinePayment('pay-dup-1', method: 'VNPAY'),
        isTrue,
      );
      expect(controller.memberships, hasLength(1));
      expect(controller.history, hasLength(1));
      expect(controller.purchaseResult?.id, 'mem-dup-1');
      expect(controller.pendingPayment, isNull);
    },
  );

  testWidgets(
    'GoRouter preserves valid payment return UUID across Member login once, ignores malformed UUID, and blocks Coach',
    (tester) async {
      // Sub-case A: Valid vnpayPaymentId preserved across login and consumed once.
      const validVnpayId = '22222222-2222-4222-8222-222222222222';
      late final _FakePaymentMembershipService memberService;
      memberService = _FakePaymentMembershipService(
        reconcileHandler: (id, method, _) async {
          const membership = Membership(
            id: 'mem-return-1',
            startDate: '2026-10-22',
            endDate: '2026-11-20',
            status: 'ACTIVE',
            planName: 'Gói tháng',
            sourcePaymentId: validVnpayId,
          );
          memberService.currentMemberships = const <Membership>[membership];
          memberService.membershipHistory = const <Membership>[membership];
          return Payment(
            id: id,
            status: 'SUCCESS',
            method: method,
            planName: 'Gói tháng',
            amount: 500000,
            transactionCode: 'MGVNP1',
            membershipId: 'mem-return-1',
          );
        },
      );
      final appA = await _pumpAppUnauthenticated(
        tester,
        membershipService: memberService,
      );
      appA.router.go('${AppRoutes.membership}?vnpayPaymentId=$validVnpayId');
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);

      await appA.session.authenticate(
        const AuthSession(accessToken: 'fake-member', user: _memberUser),
      );
      await tester.pumpAndSettle();

      expect(memberService.reconcileRequests.single.id, validVnpayId);
      expect(memberService.reconcileRequests.single.method, 'VNPAY');
      expect(find.byType(MembershipCheckoutPage), findsOneWidget);
      expect(find.text('Thanh toán thành công'), findsOneWidget);

      // Navigate to member home -> stays on /member (pendingPaymentReturn consumed once).
      appA.router.go(AppRoutes.memberHome);
      await tester.pumpAndSettle();
      expect(
        appA.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.memberHome,
      );
      expect(find.byType(MemberHomePage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      // Sub-case B: Malformed momoPaymentId is ignored for Member.
      final malformedService = _FakePaymentMembershipService();
      final appB = await _pumpAppUnauthenticated(
        tester,
        membershipService: malformedService,
      );
      appB.router.go('${AppRoutes.membership}?momoPaymentId=not-a-uuid');
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);

      await appB.session.authenticate(
        const AuthSession(accessToken: 'fake-member-2', user: _memberUser),
      );
      await tester.pumpAndSettle();
      expect(
        appB.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.memberHome,
      );
      expect(find.byType(MemberHomePage), findsOneWidget);
      expect(malformedService.reconcileCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());

      // Sub-case C: Valid Member momoPaymentId is blocked when Coach authenticates.
      final coachBlockedService = _FakePaymentMembershipService();
      final appC = await _pumpAppUnauthenticated(
        tester,
        membershipService: coachBlockedService,
      );
      appC.router.go(
        '${AppRoutes.membership}?momoPaymentId=33333333-3333-4333-8333-333333333333',
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);

      await appC.session.authenticate(
        const AuthSession(accessToken: 'fake-coach', user: _coachUser),
      );
      await tester.pumpAndSettle();
      expect(
        appC.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.coachHome,
      );
      expect(find.byType(CoachHomePage), findsOneWidget);
      expect(coachBlockedService.reconcileCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'PaymentHistoryPage renders non-success statuses cleanly, filters tabs, awards points only for SUCCESS, and opens initialPaymentId',
    (tester) async {
      final service = _FakePaymentHistoryService(
        payments: const <Payment>[
          Payment(
            id: 'pay-pend-1',
            status: 'PENDING',
            planName: 'Gói tháng',
            amount: 500000,
            method: 'VIETQR',
            transactionCode: 'MG-PEND-01',
          ),
          Payment(
            id: 'pay-failed-1',
            status: 'FAILED',
            planName: 'Gói quý',
            amount: 2490000,
            method: 'VNPAY',
            transactionCode: 'MG-FAIL-01',
          ),
          Payment(
            id: 'pay-cancel-1',
            status: 'CANCELLED',
            planName: 'Gói năm',
            amount: 4490000,
            method: 'MOMO',
            transactionCode: 'MG-CANC-01',
          ),
          Payment(
            id: 'pay-coach-ok',
            status: 'SUCCESS',
            planName: 'Gói Coach 24 buổi',
            amount: 8450000,
            method: 'VNPAY',
            transactionCode: 'MG-COACH-01',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(home: PaymentHistoryPage(service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chưa có gói'), findsOneWidget);
      expect(find.text('Chưa kích hoạt'), findsOneWidget);
      expect(find.text('4 hóa đơn'), findsOneWidget);
      expect(find.text('Đang chờ'), findsOneWidget);
      expect(find.text('Thất bại'), findsOneWidget);
      expect(find.text('Đã hủy'), findsOneWidget);
      expect(find.text('+423 điểm'), findsOneWidget);

      await tester.tap(find.text('Thẻ Hội viên').last);
      await tester.pumpAndSettle();
      expect(find.text('3 hóa đơn'), findsOneWidget);

      await tester.tap(find.text('Gói Coach'));
      await tester.pumpAndSettle();
      expect(find.text('1 hóa đơn'), findsOneWidget);
      expect(find.textContaining('MG-COACH-01'), findsOneWidget);
      expect(find.textContaining('MG-FAIL-01'), findsNothing);

      // initialPaymentId deep-link opens PaymentDetailPage directly.
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentHistoryPage(
            key: const ValueKey<String>('history-initial-payment'),
            service: service,
            initialPaymentId: 'pay-failed-1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.loadedPaymentId, 'pay-failed-1');
      expect(find.byType(PaymentDetailPage), findsOneWidget);
      expect(find.text('Chi tiết giao dịch'), findsOneWidget);
      expect(find.text('Thất bại'), findsWidgets);
      expect(find.text('VNPay Sandbox'), findsWidgets);
      expect(find.text('MG-FAIL-01'), findsOneWidget);
    },
  );
}
