import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';

class MembershipApi
    implements
        MembershipService,
        MembershipCheckoutService,
        MembershipOnlinePaymentService,
        MembershipVoucherPaymentService,
        MembershipVoucherQuoteService,
        MembershipFaceIdPaymentService {
  MembershipApi(this._client);

  final ApiClient _client;
  static const _rawCheckoutMethod = String.fromEnvironment(
    'PAYMENT_GATEWAY',
    defaultValue: 'VIETQR',
  );
  static String get checkoutMethod {
    final normalized = _rawCheckoutMethod.trim().toUpperCase();
    if (normalized.isEmpty || normalized == 'MOCK_QR') return 'VIETQR';
    return normalized;
  }
  Future<List<MembershipPlan>>? _plansInFlight;
  List<MembershipPlan>? _lastLoadedPlans;

  List<MembershipPlan>? get lastLoadedPlans => _lastLoadedPlans;

  /// Đọc danh sách gói tập đã lưu trong cache cục bộ để hiển thị ngay lập tức.
  Future<List<MembershipPlan>?> readCachedPlans() async {
    if (_lastLoadedPlans != null) return _lastLoadedPlans;
    final cached = await _client.readCachedGet<List<MembershipPlan>>(
      '/membership-plans',
      queryParameters: const {'pageSize': 100},
      decode: (value) => (value as List).map(MembershipPlan.fromJson).toList(),
    );
    if (cached != null) {
      _lastLoadedPlans ??= List<MembershipPlan>.unmodifiable(cached);
    }
    return _lastLoadedPlans;
  }

  @override
  Future<List<MembershipPlan>> getPlans() {
    final existing = _plansInFlight;
    if (existing != null) return existing;
    final future =
        _list(
              '/membership-plans',
              MembershipPlan.fromJson,
              handleSessionExpiry: false,
            )
            .then((plans) {
              final snapshot = List<MembershipPlan>.unmodifiable(plans);
              _lastLoadedPlans = snapshot;
              return snapshot;
            })
            .whenComplete(() {
              _plansInFlight = null;
            });
    _plansInFlight = future;
    return future;
  }

  @override
  Future<MembershipQuote> getQuoteWithVoucher(
    String planId, {
    String? voucherCode,
  }) => getQuote(planId, voucherCode: voucherCode);

  @override
  Future<MembershipQuote> getQuote(String planId, {String? voucherCode}) async {
    final trimmedVoucher = voucherCode?.trim().toUpperCase();
    return (await _client.get<MembershipQuote>(
      '/membership-plans/$planId/quote',
      queryParameters: (trimmedVoucher != null && trimmedVoucher.isNotEmpty)
          ? {'voucherCode': trimmedVoucher}
          : null,
      decode: MembershipQuote.fromJson,
    )).data;
  }

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) =>
      createPaymentWithVoucher(planId: planId, idempotencyKey: idempotencyKey);

  @override
  Future<Payment> createPaymentWithVoucher({
    required String planId,
    required String idempotencyKey,
    String? voucherCode,
    String? faceIdAuthorization,
  }) async {
    final trimmedVoucher = voucherCode?.trim().toUpperCase();
    return (await _client.post<Payment>(
      '/payments',
      headers: {
        'idempotency-key': idempotencyKey,
        'x-face-id-authorization': ?faceIdAuthorization,
      },
      body: {
        'planId': planId,
        'method': checkoutMethod,
        if (trimmedVoucher != null && trimmedVoucher.isNotEmpty)
          'voucherCode': trimmedVoucher,
      },
      receiveTimeout: const Duration(seconds: 40),
      decode: Payment.fromJson,
    )).data;
  }

  @override
  Future<Payment> createPaymentWithFaceId({
    required String planId,
    required String idempotencyKey,
    required String authorization,
    String? voucherCode,
  }) => createPaymentWithVoucher(
    planId: planId,
    idempotencyKey: idempotencyKey,
    voucherCode: voucherCode,
    faceIdAuthorization: authorization,
  );

  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) async =>
      (await _client.post<PurchaseResult>(
        '/payments/$paymentId/mock-confirmations',
        decode: PurchaseResult.fromJson,
      )).data;

  @override
  Future<Payment?> getPendingPayment() async {
    final payments = await _list('/payments/me', Payment.fromJson);
    return payments
        .where(
          (payment) =>
              (payment.method == 'VIETQR' || payment.method == 'ZALOPAY') &&
              payment.status == 'PENDING',
        )
        .firstOrNull;
  }

  @override
  Future<Payment> getPayment(String id) async => (await _client.get<Payment>(
    '/payments/${Uri.encodeComponent(id)}',
    decode: Payment.fromJson,
  )).data;

  @override
  Future<Payment> reconcileOnlinePayment(
    String id, {
    required String method,
  }) async => (await _client.post<Payment>(
    '/payments/${Uri.encodeComponent(id)}/${method.toLowerCase()}-status',
    receiveTimeout: method == 'MOMO' || method == 'ZALOPAY'
        ? const Duration(seconds: 70)
        : null,
    decode: Payment.fromJson,
  )).data;

  @override
  Future<Payment> cancelPayment(String id) async =>
      (await _client.post<Payment>(
        '/payments/${Uri.encodeComponent(id)}/cancellations',
        decode: Payment.fromJson,
      )).data;

  @override
  Future<List<Membership>> getCurrentMemberships() =>
      _list('/memberships/me', Membership.fromJson);

  @override
  Future<List<Membership>> getMembershipHistory() =>
      _list('/memberships/me/history', Membership.fromJson);

  Future<List<T>> _list<T>(
    String path,
    T Function(Object?) decode, {
    bool handleSessionExpiry = true,
  }) async => (await _client.get<List<T>>(
    path,
    queryParameters: path == '/membership-plans' ? {'pageSize': 100} : null,
    decode: (value) => (value as List).map(decode).toList(),
    handleSessionExpiry: handleSessionExpiry,
  )).data;
}
