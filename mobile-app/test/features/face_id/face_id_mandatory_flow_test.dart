import 'dart:convert';
import 'dart:typed_data';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_required_prompt.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_scan_page.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_checkout_page.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:provider/provider.dart';

class _NoCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async => const [];
}

class _FaceIdStubAdapter implements HttpClientAdapter {
  _FaceIdStubAdapter({required this.statusPayload});

  Map<String, dynamic> statusPayload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({'data': statusPayload}),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _CheckoutFixture implements MembershipService, MembershipCheckoutService {
  @override
  Future<Payment?> getPendingPayment() async => null;

  @override
  Future<Payment> getPayment(String id) async => const Payment(
    id: 'payment-1',
    status: 'SUCCESS',
    method: 'MOCK_QR',
    planName: 'Gói tập thử 30 ngày',
    amount: 100000,
  );

  @override
  Future<Payment> cancelPayment(String id) async =>
      Payment(id: id, status: 'CANCELLED', method: 'MOCK_QR');

  @override
  Future<MembershipQuote> getQuote(String planId) async =>
      const MembershipQuote(
        price: 100000,
        durationDays: 30,
        startDate: '2026-12-08',
        endDate: '2027-01-07',
      );

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) async =>
      const PurchaseResult(
        payment: Payment(
          id: 'payment-1',
          status: 'SUCCESS',
          method: 'MOCK_QR',
          planName: 'Gói tập thử 30 ngày',
          amount: 100000,
        ),
        membership: Membership(
          id: 'membership-1',
          startDate: '2026-12-08',
          endDate: '2027-01-07',
          status: 'ACTIVE',
          planName: 'Gói tập thử 30 ngày',
          sourcePaymentId: 'payment-1',
        ),
      );

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) async => const Payment(
    id: 'payment-1',
    status: 'PENDING',
    method: 'MOCK_QR',
    planName: 'Gói tập thử 30 ngày',
    amount: 100000,
    qrPayload: 'META-GYM-MOCK:MG-1',
  );

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<List<Membership>> getMembershipHistory() async => const [];

  @override
  Future<List<MembershipPlan>> getPlans() async => const [
    MembershipPlan(
      id: 'plan-1',
      name: 'Gói tập thử 30 ngày',
      price: 100000,
      durationDays: 30,
      status: 'ACTIVE',
    ),
  ];
}

void main() {
  tearDown(() {
    FaceIdApi.supportedOverride = null;
  });

  testWidgets(
    'first successful purchase shows success screen with mandatory Face ID CTA and opens camera on tap',
    (tester) async {
      final previousCamera = CameraPlatform.instance;
      CameraPlatform.instance = _NoCamera();
      addTearDown(() => CameraPlatform.instance = previousCamera);
      FlutterSecureStorage.setMockInitialValues({});
      const user = AuthUser(
        id: 'member-1',
        email: 'member@example.test',
        fullName: 'Hội viên mới',
        role: UserRole.member,
        status: 'ACTIVE',
      );
      final session = SessionController(
        const SecureTokenStorage(),
        (_) async => user,
      );
      addTearDown(session.dispose);
      await session.authenticate(
        const AuthSession(accessToken: 'test-token', user: user),
      );

      FaceIdApi.supportedOverride = true;
      final adapter = _FaceIdStubAdapter(
        statusPayload: {
          'enrolled': false,
          'loginEnabled': false,
          'paymentEnabled': false,
          'canEnroll': true,
          'hasMembership': true,
          'enrollmentPaymentId': 'payment-1',
        },
      );
      final apiClient = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
        logger: (_) {},
      );
      final controller = MembershipController(_CheckoutFixture());
      await controller.load();
      await controller.buy(controller.plans.single);
      await controller.confirmPayment();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<ApiClient>.value(value: apiClient),
            ChangeNotifierProvider<MembershipController>.value(
              value: controller,
            ),
          ],
          child: const MaterialApp(home: MembershipCheckoutPage()),
        ),
      );
      await tester.pumpAndSettle();

      // Lands cleanly on Thanh toán thành công WITHOUT auto-opening camera
      expect(find.text('Thanh toán thành công'), findsOneWidget);
      expect(find.byType(FaceIdScanPage<bool>), findsNothing);
      expect(
        find.byKey(const Key('checkout-mandatory-face-id-btn')),
        findsOneWidget,
      );
      expect(find.text('Đăng ký khuôn mặt'), findsOneWidget);
      expect(find.text('Về Gói tập'), findsNothing);
      expect(find.text('Về trang chủ'), findsNothing);
      expect(find.byTooltip('Quay lại'), findsNothing);

      // Tapping Đăng ký khuôn mặt opens FaceIdScanPage
      await tester.tap(find.byKey(const Key('checkout-mandatory-face-id-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(FaceIdScanPage<bool>), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'subsequent successful purchase (already enrolled) shows Về trang chủ and omits Về Gói tập',
    (tester) async {
      FaceIdApi.supportedOverride = true;
      final adapter = _FaceIdStubAdapter(
        statusPayload: {
          'enrolled': true,
          'loginEnabled': true,
          'paymentEnabled': false,
          'canEnroll': false,
          'hasMembership': true,
        },
      );
      final apiClient = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
        logger: (_) {},
      );
      final controller = MembershipController(_CheckoutFixture());
      await controller.load();
      await controller.buy(controller.plans.single);
      await controller.confirmPayment();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ApiClient>.value(value: apiClient),
            ChangeNotifierProvider<MembershipController>.value(
              value: controller,
            ),
          ],
          child: const MaterialApp(home: MembershipCheckoutPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('checkout-go-home-btn')), findsOneWidget);
      expect(find.text('Về trang chủ'), findsOneWidget);
      expect(find.text('Về Gói tập'), findsNothing);
      expect(
        find.byKey(const Key('checkout-mandatory-face-id-btn')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'mandatory Face ID required popup renders active package pill and blocks back dismissal',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showFaceIdRequiredDialog(
                    context,
                    paymentId: 'payment-1',
                    planName: 'Gói tập thử 30 ngày',
                  ),
                  child: const Text('Mở popup'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Mở popup'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('face-id-required-dialog')), findsOneWidget);
      expect(find.text('Đăng ký Face ID ngay'), findsOneWidget);
      expect(find.text('Gói tập thử 30 ngày'), findsOneWidget);
      expect(
        find.byKey(const Key('face-id-required-enroll-btn')),
        findsOneWidget,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('face-id-required-dialog')), findsOneWidget);
    },
  );
}
