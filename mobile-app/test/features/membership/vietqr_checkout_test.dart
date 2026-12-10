import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_checkout_page.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/vietqr_bank_launcher.dart';
import 'package:provider/provider.dart';

class _VietQrMembershipService
    implements MembershipService, MembershipCheckoutService, MembershipOnlinePaymentService {
  int reconcileCalls = 0;
  String? lastReconciledMethod;
  bool settleOnReconcile = false;

  static const _pendingPayment = Payment(
    id: 'pay-vqr-1',
    status: 'PENDING',
    method: 'VIETQR',
    planName: 'Gói trải nghiệm 2K',
    amount: 2000,
    transactionCode: 'MG1A2B3C4D5E',
    qrPayload:
        '00020101021238540010A00000072701240006970422011003891234560208QRIBFTTA5303704540420005802VN62160812MG1A2B3C4D5E6304ABCD',
    bankTransfer: VietQrTransferInfo(
      bankBin: '970422',
      bankCode: 'MB',
      bankName: 'MB Bank',
      accountNumber: '0389123456',
      accountName: 'CONG TY TNHH META GYM',
      transferContent: 'MG1A2B3C4D5E',
    ),
  );

  @override
  Future<List<MembershipPlan>> getPlans() async => const [];

  @override
  Future<MembershipQuote> getQuote(String planId) async => const MembershipQuote(
    price: 2000,
    durationDays: 30,
    startDate: '2026-12-09',
    endDate: '2027-01-07',
  );

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) async => _pendingPayment;

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) =>
      throw UnimplementedError();

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<List<Membership>> getMembershipHistory() async => const [];

  @override
  Future<Payment?> getPendingPayment() async => _pendingPayment;

  @override
  Future<Payment> getPayment(String id) async => _pendingPayment;

  @override
  Future<Payment> cancelPayment(String id) async => const Payment(
    id: 'pay-vqr-1',
    status: 'CANCELLED',
    method: 'VIETQR',
  );

  @override
  Future<Payment> reconcileOnlinePayment(
    String id, {
    required String method,
  }) async {
    reconcileCalls += 1;
    lastReconciledMethod = method;
    if (settleOnReconcile) {
      return const Payment(
        id: 'pay-vqr-1',
        status: 'SUCCESS',
        method: 'VIETQR',
        planName: 'Gói trải nghiệm 2K',
        amount: 2000,
        transactionCode: 'MG1A2B3C4D5E',
      );
    }
    return _pendingPayment;
  }
}

void main() {
  test('buildVietQrBankDeeplinkUri encodes bank app, account, amount and memo', () {
    const transfer = VietQrTransferInfo(
      bankBin: '970422',
      bankCode: 'MB',
      bankName: 'MB Bank',
      accountNumber: '0389123456',
      accountName: 'CONG TY TNHH META GYM',
      transferContent: 'MG1A2B3C4D5E',
    );
    final uri = buildVietQrBankDeeplinkUri(
      bank: kVietQrPopularBanks.first,
      transfer: transfer,
      amount: 2000,
    );
    expect(uri.scheme, 'https');
    expect(uri.host, 'dl.vietqr.io');
    expect(uri.path, '/pay');
    expect(uri.queryParameters['app'], 'mb');
    expect(uri.queryParameters['ba'], '0389123456@mb');
    expect(uri.queryParameters['am'], '2000');
    expect(uri.queryParameters['tn'], 'MG1A2B3C4D5E');
    expect(uri.queryParameters['bn'], 'CONG TY TNHH META GYM');
  });

  testWidgets(
    'renders in-app VietQR ticket, bank deeplink grid, expand toggle, copy, and status check in Dark & Light at 375x812 @ 1.3x',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map?)?['text'] as String?;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      for (final theme in [AppTheme.dark, AppTheme.light]) {
        final service = _VietQrMembershipService();
        final controller = MembershipController(service);
        await controller.load();

        await tester.pumpWidget(
          ChangeNotifierProvider<MembershipController>.value(
            value: controller,
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
              home: const MembershipCheckoutPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Chuyển khoản VietQR'), findsOneWidget);
        expect(find.text('MB Bank'), findsWidgets);
        expect(find.text('0389123456'), findsOneWidget);
        expect(find.text('CONG TY TNHH META GYM'), findsOneWidget);
        expect(find.text('MG1A2B3C4D5E'), findsWidgets);
        expect(
          find.byKey(const Key('vietqr-bank-launcher-card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('vietqr-bank-mb')), findsOneWidget);
        expect(find.byKey(const Key('vietqr-bank-momo')), findsNothing);

        // Expand to see remaining 4 banks including MoMo
        await tester.ensureVisible(
          find.byKey(const Key('vietqr-bank-toggle-more')),
        );
        await tester.tap(find.byKey(const Key('vietqr-bank-toggle-more')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('vietqr-bank-momo')), findsOneWidget);

        // Tap a bank -> copies transfer content to clipboard
        copiedText = null;
        await tester.ensureVisible(find.byKey(const Key('vietqr-bank-mb')));
        await tester.tap(find.byKey(const Key('vietqr-bank-mb')));
        await tester.pumpAndSettle();
        expect(copiedText, 'MG1A2B3C4D5E');

        // Verify no manual "Tôi đã chuyển khoản" button; auto status bar is shown
        expect(find.byKey(const Key('vietqr-check-status-btn')), findsNothing);
        expect(
          find.byKey(const Key('vietqr-auto-status-bar')),
          findsOneWidget,
        );

        // Auto-polling detects server settlement without manual button tap
        service.settleOnReconcile = true;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(service.reconcileCalls, greaterThanOrEqualTo(1));
        expect(service.lastReconciledMethod, 'VIETQR');
        expect(find.text('Thanh toán thành công'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
