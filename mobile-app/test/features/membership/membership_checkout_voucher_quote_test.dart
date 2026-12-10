import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/membership/data/loyalty_service.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/domain/loyalty_models.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/loyalty_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_checkout_page.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_ui.dart';
import 'package:provider/provider.dart';

class _FakeQuoteMembershipService
    implements
        MembershipService,
        MembershipVoucherQuoteService,
        MembershipVoucherPaymentService {
  _FakeQuoteMembershipService({this.planPrice = 50000});

  final int planPrice;
  final List<String?> quotedVoucherCodes = <String?>[];
  final List<String?> createdPaymentVoucherCodes = <String?>[];
  int lastPaymentAmount = 0;

  @override
  Future<MembershipQuote> getQuote(String planId) async => MembershipQuote(
    price: planPrice,
    durationDays: 30,
    startDate: '2026-12-01',
    endDate: '2026-12-30',
  );

  @override
  Future<MembershipQuote> getQuoteWithVoucher(
    String planId, {
    String? voucherCode,
  }) async {
    quotedVoucherCodes.add(voucherCode);
    final code = voucherCode?.trim().toUpperCase() ?? '';
    if (code == 'EXPIRED') {
      throw const ApiException(
        kind: ApiExceptionKind.validation,
        statusCode: 422,
        code: 'INVALID_VOUCHER',
        message: 'Mã ưu đãi đã hết hạn.',
      );
    }
    if (code == 'PENDINGLOCK') {
      throw const ApiException(
        kind: ApiExceptionKind.request,
        statusCode: 409,
        code: 'VOUCHER_IN_USE',
        message: 'Mã ưu đãi đang được giữ cho một giao dịch chờ thanh toán.',
      );
    }
    final faceDiscount = switch (code) {
      'MG-VCH-100K' => 100000,
      'MG-VCH-EXACT' => planPrice,
      _ => 0,
    };
    final maxDiscount = planPrice > 1000 ? planPrice - 1000 : 0;
    final discount = faceDiscount > maxDiscount ? maxDiscount : faceDiscount;
    return MembershipQuote(
      price: planPrice - discount,
      originalPrice: planPrice,
      discountAmount: discount,
      durationDays: 30,
      startDate: '2026-12-01',
      endDate: '2026-12-30',
    );
  }

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) => createPaymentWithVoucher(planId: planId, idempotencyKey: idempotencyKey);

  @override
  Future<Payment> createPaymentWithVoucher({
    required String planId,
    required String idempotencyKey,
    String? voucherCode,
  }) async {
    createdPaymentVoucherCodes.add(voucherCode);
    final quote = await getQuoteWithVoucher(planId, voucherCode: voucherCode);
    lastPaymentAmount = quote.price.toInt();
    return Payment(
      id: 'pay-quoted-1',
      status: 'PENDING',
      amount: quote.price,
      discountAmount: quote.discountAmount.toInt(),
      method: 'VNPAY',
      planName: 'Gói Gym test',
    );
  }

  @override
  Future<List<MembershipPlan>> getPlans() async => const [];

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<List<Membership>> getMembershipHistory() async => const [];

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) =>
      throw UnimplementedError();
}

class _FakeCheckoutLoyaltyService implements LoyaltyService {
  _FakeCheckoutLoyaltyService(this.redemptions);

  final List<LoyaltyRedemption> redemptions;

  @override
  Future<LoyaltySummary> getSummary() async => LoyaltySummary(
    availablePoints: 1000,
    tierPoints: 2000,
    tier: 'GOLD',
    tierName: 'Vàng',
    tierLabel: 'Hạng Vàng',
    nextTier: 'DIAMOND',
    nextTierName: 'Kim Cương',
    nextTierLabel: 'Hạng Kim Cương',
    nextTierMinPoints: 6000,
    remainingToNextTier: 4000,
    progressFraction: 0.0,
    coachDiscountPercent: 5,
    pointsMultiplier: 1.5,
    inBodyLabel: 'Miễn phí / tháng',
    perks: LoyaltyTierSpec.defaults[2].perks,
    unusedRedemptionsCount: redemptions.length,
    tiers: LoyaltyTierSpec.defaults,
  );

  @override
  Future<List<LoyaltyRedemption>> getMyRedemptions({
    String status = 'ALL',
  }) async => redemptions;

  @override
  Future<List<LoyaltyReward>> getRewards({String category = 'ALL'}) async =>
      const [];

  @override
  Future<LoyaltyRedeemResult> redeemReward({
    required String rewardId,
    required String idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<LoyaltyRedemption> markRedemptionUsed(String redemptionId) =>
      throw UnimplementedError();

  @override
  Future<List<LoyaltyPointTransaction>> getTransactions({
    String type = 'ALL',
  }) async => const [];
}

Future<void> _pumpCheckout(
  WidgetTester tester, {
  required _FakeQuoteMembershipService service,
  required LoyaltyController loyaltyCtrl,
  int planPrice = 50000,
}) async {
  final plan = MembershipPlan(
    id: 'plan-small',
    name: 'Gói cơ bản',
    price: planPrice,
    durationDays: 30,
    status: 'ACTIVE',
  );
  final quote = MembershipQuote(
    price: planPrice,
    durationDays: 30,
    startDate: '2026-12-01',
    endDate: '2026-12-30',
  );
  final membershipCtrl = MembershipController(service);
  addTearDown(membershipCtrl.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<MembershipController>.value(
          value: membershipCtrl,
        ),
        ChangeNotifierProvider<LoyaltyController>.value(value: loyaltyCtrl),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        home: MembershipCheckoutPage(
          key: UniqueKey(),
          plan: plan,
          quote: quote,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

LoyaltyRedemption _redemption(
  String id,
  String code,
  String title,
  int discount,
) => LoyaltyRedemption(
  id: id,
  rewardId: 'rw-1',
  rewardCode: 'rw-voucher',
  category: 'VOUCHER',
  title: title,
  pointsSpent: 300,
  discountAmount: discount,
  voucherCode: code,
  requiresStaffConfirm: false,
  conditionText: 'Dùng khi thanh toán gói',
  status: 'UNUSED',
  redeemedAt: '2026-11-30T00:00:00Z',
  expiresAt: '2026-12-30T00:00:00Z',
);

void main() {
  testWidgets(
    'R3: all 3 voucher selection paths (preselected, chip, manual) use server quote and never show 0đ when server payable is 1.000đ',
    (tester) async {
      final v100 = _redemption(
        'r-100',
        'MG-VCH-100K',
        'Voucher giảm 100.000đ',
        100000,
      );
      final service = _FakeQuoteMembershipService(planPrice: 50000);
      final loyaltyCtrl = LoyaltyController(_FakeCheckoutLoyaltyService([v100]));
      await loyaltyCtrl.loadAll();
      loyaltyCtrl.selectVoucherForCheckout(v100);
      addTearDown(loyaltyCtrl.dispose);

      // Path 1: Preselected voucher
      await _pumpCheckout(
        tester,
        service: service,
        loyaltyCtrl: loyaltyCtrl,
        planPrice: 50000,
      );
      expect(service.quotedVoucherCodes, contains('MG-VCH-100K'));
      expect(
        find.text('Thanh toán ${formatMembershipMoney(1000)} · VietQR'),
        findsOneWidget,
      );
      expect(
        find.text('Thanh toán ${formatMembershipMoney(0)} · VietQR'),
        findsNothing,
      );
      expect(find.text('-${formatMembershipMoney(49000)}'), findsOneWidget);

      // Clear selection and test Path 2: chip tap
      await tester.tap(find.text('Gỡ mã'));
      await tester.pumpAndSettle();
      expect(
        find.text('Thanh toán ${formatMembershipMoney(50000)} · VietQR'),
        findsOneWidget,
      );

      await tester.tap(find.byType(ActionChip).first);
      await tester.pumpAndSettle();
      expect(
        find.text('Thanh toán ${formatMembershipMoney(1000)} · VietQR'),
        findsOneWidget,
      );
      expect(
        find.text('Thanh toán ${formatMembershipMoney(0)} · VietQR'),
        findsNothing,
      );

      // Clear and test Path 3: manual input + submit payment matches server amount (1000)
      await tester.tap(find.text('Gỡ mã'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'mg-vch-100k');
      await tester.tap(find.widgetWithText(FilledButton, 'Áp dụng'));
      await tester.pumpAndSettle();
      expect(
        find.text('Thanh toán ${formatMembershipMoney(1000)} · VietQR'),
        findsOneWidget,
      );
      expect(
        find.text('Thanh toán ${formatMembershipMoney(0)} · VietQR'),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('checkout-pay-submit')));
      await tester.pumpAndSettle();
      expect(service.createdPaymentVoucherCodes.last, 'MG-VCH-100K');
      expect(service.lastPaymentAmount, 1000);
    },
  );

  testWidgets(
    'R3: voucher < plan, voucher == plan, expired error, and pending lock error match server contract',
    (tester) async {
      final v100 = _redemption(
        'r-100',
        'MG-VCH-100K',
        'Voucher giảm 100.000đ',
        100000,
      );
      final vExact = _redemption(
        'r-exact',
        'MG-VCH-EXACT',
        'Voucher bằng giá gói',
        100000,
      );
      final vExpired = _redemption(
        'r-exp',
        'EXPIRED',
        'Voucher hết hạn',
        50000,
      );
      final vPending = _redemption(
        'r-pend',
        'PENDINGLOCK',
        'Voucher đang giữ',
        50000,
      );

      // Case A: voucher < plan (590.000đ - 100.000đ = 490.000đ)
      final serviceLarge = _FakeQuoteMembershipService(planPrice: 590000);
      final loyaltyA = LoyaltyController(
        _FakeCheckoutLoyaltyService([v100, vExpired, vPending]),
      );
      await loyaltyA.loadAll();
      addTearDown(loyaltyA.dispose);
      await _pumpCheckout(
        tester,
        service: serviceLarge,
        loyaltyCtrl: loyaltyA,
        planPrice: 590000,
      );

      await tester.tap(find.textContaining('MG-VCH-100K'));
      await tester.pumpAndSettle();
      expect(
        find.text('Thanh toán ${formatMembershipMoney(490000)} · VietQR'),
        findsOneWidget,
      );

      // Expired chip shows server message and clears discount
      await tester.tap(find.textContaining('EXPIRED'));
      await tester.pumpAndSettle();
      expect(find.text('Mã ưu đãi đã hết hạn.'), findsOneWidget);
      expect(
        find.text('Thanh toán ${formatMembershipMoney(590000)} · VietQR'),
        findsOneWidget,
      );

      // Pending lock chip shows 409 message and keeps full price
      await tester.ensureVisible(find.textContaining('PENDINGLOCK'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('PENDINGLOCK'));
      await tester.pumpAndSettle();
      expect(
        find.text('Mã ưu đãi đang được giữ cho một giao dịch chờ thanh toán.'),
        findsOneWidget,
      );
      expect(
        find.text('Thanh toán ${formatMembershipMoney(590000)} · VietQR'),
        findsOneWidget,
      );

      // Case B: voucher == plan (100.000đ - 99.000đ = 1.000đ minimum payable)
      final serviceExact = _FakeQuoteMembershipService(planPrice: 100000);
      final loyaltyB = LoyaltyController(_FakeCheckoutLoyaltyService([vExact]));
      await loyaltyB.loadAll();
      loyaltyB.selectVoucherForCheckout(vExact);
      addTearDown(loyaltyB.dispose);
      await _pumpCheckout(
        tester,
        service: serviceExact,
        loyaltyCtrl: loyaltyB,
        planPrice: 100000,
      );
      expect(
        find.text('Thanh toán ${formatMembershipMoney(1000)} · VietQR'),
        findsOneWidget,
      );
      expect(find.text('-${formatMembershipMoney(99000)}'), findsOneWidget);
    },
  );
}
