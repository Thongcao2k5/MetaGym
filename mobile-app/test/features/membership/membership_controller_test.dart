import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';

void main() {
  test('stalled history releases loading and allows a fresh visit', () async {
    final stalled = Completer<List<Membership>>();
    final service = _FakeMembershipService(historyFuture: stalled.future);
    final controller = MembershipController(
      service,
      requestTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.isLoading, isFalse);
    expect(controller.plans, isNotEmpty);
    expect(controller.errorMessage, contains('phản hồi chậm'));
    service.historyFuture = null;
    await controller.load();
    expect(controller.errorMessage, isNull);
    expect(controller.isLoading, isFalse);
    stalled.complete(const []);
  });

  test('shows only active plans', () async {
    final service = _FakeMembershipService();
    final controller = MembershipController(service);

    await controller.load();

    expect(controller.plans.map((plan) => plan.name), ['Gói tháng']);
  });

  test('repeated confirmation creates only one membership result', () async {
    final completer = Completer<PurchaseResult>();
    final service = _FakeMembershipService(confirmFuture: completer.future);
    final controller = MembershipController(service);
    await controller.load();
    await controller.buy(controller.plans.first);

    final first = controller.confirmPayment();
    final second = await controller.confirmPayment();
    expect(second, isFalse);
    expect(service.confirmCalls, 1);

    completer.complete(
      const PurchaseResult(
        payment: Payment(id: 'payment-1', status: 'SUCCESS'),
        membership: Membership(
          id: 'membership-1',
          startDate: '2026-10-22',
          endDate: '2026-11-20',
          status: 'ACTIVE',
        ),
      ),
    );
    expect(await first, isTrue);
    expect(controller.memberships, hasLength(1));
    expect(controller.history, hasLength(1));
  });

  test('supports a consecutive purchase with a new idempotency key', () async {
    final service = _FakeMembershipService();
    final controller = MembershipController(service);
    await controller.load();

    await controller.buy(controller.plans.first);
    await controller.confirmPayment();
    await controller.buy(controller.plans.first);
    await controller.confirmPayment();

    expect(service.idempotencyKeys, hasLength(2));
    expect(service.idempotencyKeys.toSet(), hasLength(2));
    expect(controller.history, hasLength(2));
    expect(controller.memberships, hasLength(2));
  });

  test(
    'reuses the payment key when retrying after a network failure',
    () async {
      final service = _FakeMembershipService(failFirstPurchase: true);
      final controller = MembershipController(service);
      await controller.load();

      expect(await controller.buy(controller.plans.first), isFalse);
      expect(await controller.buy(controller.plans.first), isTrue);
      expect(service.idempotencyKeys, hasLength(2));
      expect(service.idempotencyKeys.toSet(), hasLength(1));
    },
  );

  test('refreshPlansSilently updates active plans without setting isLoading and notifies only when changed', () async {
    final service = _FakeMembershipService(
      plansQueue: [
        const [
          MembershipPlan(
            id: 'p-gold',
            name: 'Hạng Vàng',
            price: 4490000,
            durationDays: 180,
            status: 'ACTIVE',
            cardTier: 'GOLD',
          ),
          MembershipPlan(
            id: 'p-diamond',
            name: 'Kim Cương VIP',
            price: 8490000,
            durationDays: 365,
            status: 'ACTIVE',
            cardTier: 'DIAMOND',
          ),
        ],
        const [
          MembershipPlan(
            id: 'p-gold',
            name: 'Hạng Vàng',
            price: 4490000,
            durationDays: 180,
            status: 'ACTIVE',
            cardTier: 'GOLD',
          ),
          MembershipPlan(
            id: 'p-diamond',
            name: 'Kim Cương VIP',
            price: 8490000,
            durationDays: 365,
            status: 'ACTIVE',
            cardTier: 'DIAMOND',
          ),
        ],
        const [
          MembershipPlan(
            id: 'p-gold',
            name: 'Hạng Vàng',
            price: 4490000,
            durationDays: 180,
            status: 'ACTIVE',
            cardTier: 'GOLD',
          ),
        ],
      ],
    );
    final controller = MembershipController(service);
    var notifications = 0;
    controller.addListener(() => notifications += 1);

    await controller.load();
    expect(controller.plans.map((p) => p.id), ['p-gold', 'p-diamond']);
    notifications = 0;

    // Unchanged refresh -> should NOT notify listeners or flip isLoading.
    await controller.refreshPlansSilently();
    expect(notifications, 0);
    expect(controller.isLoading, isFalse);

    // Changed refresh (Diamond deactivated) -> notifies once and removes Diamond.
    await controller.refreshPlansSilently();
    expect(notifications, 1);
    expect(controller.isLoading, isFalse);
    expect(controller.plans.map((p) => p.id), ['p-gold']);
  });
}

class _FakeMembershipService implements MembershipService {
  @override
  Future<MembershipQuote> getQuote(String planId) async =>
      throw UnimplementedError();

  _FakeMembershipService({
    this.historyFuture,
    this.confirmFuture,
    this.failFirstPurchase = false,
    List<List<MembershipPlan>>? plansQueue,
  }) : _plansQueue = plansQueue ?? const [];

  final Future<PurchaseResult>? confirmFuture;
  Future<List<Membership>>? historyFuture;
  final bool failFirstPurchase;
  final List<List<MembershipPlan>> _plansQueue;
  int _planCalls = 0;
  int confirmCalls = 0;
  int createCalls = 0;
  final List<String> idempotencyKeys = [];

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) {
    confirmCalls += 1;
    return confirmFuture ??
        Future.value(
          PurchaseResult(
            payment: Payment(id: 'payment-$confirmCalls', status: 'SUCCESS'),
            membership: Membership(
              id: 'membership-$confirmCalls',
              startDate: '2026-10-22',
              endDate: '2026-11-20',
              status: 'ACTIVE',
            ),
          ),
        );
  }

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) async {
    createCalls += 1;
    idempotencyKeys.add(idempotencyKey);
    if (failFirstPurchase && createCalls == 1) {
      throw const ApiException(
        kind: ApiExceptionKind.network,
        message: 'Mất kết nối',
      );
    }
    return Payment(
      id: 'payment-$createCalls',
      status: 'PENDING',
      qrPayload: 'META-GYM-MOCK:MG-$createCalls',
    );
  }

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<List<Membership>> getMembershipHistory() async =>
      historyFuture != null ? await historyFuture! : const [];

  @override
  Future<List<MembershipPlan>> getPlans() async {
    if (_plansQueue.isNotEmpty) {
      final index = _planCalls < _plansQueue.length
          ? _planCalls
          : _plansQueue.length - 1;
      _planCalls += 1;
      return _plansQueue[index];
    }
    return const [
      MembershipPlan(
        id: 'plan-1',
        name: 'Gói tháng',
        price: 500000,
        durationDays: 30,
        status: 'ACTIVE',
      ),
      MembershipPlan(
        id: 'plan-2',
        name: 'Gói ẩn',
        price: 1,
        durationDays: 1,
        status: 'INACTIVE',
      ),
    ];
  }
}
