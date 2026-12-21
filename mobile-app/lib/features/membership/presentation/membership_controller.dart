import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/network/metagym_realtime.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/membership/data/membership_api.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';

class MembershipController extends ChangeNotifier {
  MembershipController(
    this._service, {
    SessionController? session,
    MetaGymRealtime? realtime,
    this.requestTimeout = const Duration(seconds: 12),
  }) : _session = session,
       _userId = session?.user?.id {
    if (_service is MembershipApi && _service.lastLoadedPlans != null) {
      plans = _normalizePlans(_service.lastLoadedPlans!);
    }
    _session?.addListener(_syncAccount);
    _realtimeSub = realtime?.membershipPlansUpdated.listen((_) {
      unawaited(refreshPlansSilently());
    });
  }

  final MembershipService _service;
  final Duration requestTimeout;
  final SessionController? _session;

  Future<T> _bounded<T>(Future<T> request) => request.timeout(
    requestTimeout,
    onTimeout: () => throw const ApiException(
      kind: ApiExceptionKind.network,
      message: 'Kết nối phản hồi chậm. Vui lòng thử lại.',
    ),
  );
  StreamSubscription<Map<String, dynamic>>? _realtimeSub;
  String? _userId;
  int _generation = 0;
  List<MembershipPlan> plans = const [];
  List<Membership> memberships = const [];
  List<Membership> history = const [];
  Payment? pendingPayment;
  Payment? checkoutPayment;
  Membership? purchaseResult;
  bool isLoading = false;
  bool isConfirming = false;
  String? errorMessage;
  String? paymentReturnError;
  String? failedPaymentReturnId;
  String? failedPaymentReturnMethod;
  int _purchaseSequence = 0;
  final Map<String, String> _purchaseKeys = {};
  Future<void>? _loadInFlight;
  Future<void>? _plansRefreshInFlight;

  static List<MembershipPlan> _normalizePlans(List<MembershipPlan> raw) =>
      raw.where((plan) => plan.isCurrentlyAvailable).toList()
        ..sort((a, b) => a.durationDays.compareTo(b.durationDays));

  static bool arePlansEqual(List<MembershipPlan> a, List<MembershipPlan> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final p1 = a[i];
      final p2 = b[i];
      if (p1.id != p2.id ||
          p1.name != p2.name ||
          p1.price != p2.price ||
          p1.durationDays != p2.durationDays ||
          p1.status != p2.status ||
          p1.cardTier != p2.cardTier ||
          p1.frontImageUrl != p2.frontImageUrl ||
          p1.backImageUrl != p2.backImageUrl ||
          p1.isOnSale != p2.isOnSale ||
          p1.salePhase != p2.salePhase ||
          !listEquals(p1.cardHighlights, p2.cardHighlights)) {
        return false;
      }
    }
    return true;
  }

  MembershipCheckoutService? get checkoutService => switch (_service) {
    final MembershipCheckoutService service => service,
    _ => null,
  };

  void _syncAccount() {
    final userId = _session?.user?.id;
    if (_userId == userId) return;
    _userId = userId;
    _generation++;
    plans = const [];
    memberships = const [];
    history = const [];
    pendingPayment = null;
    checkoutPayment = null;
    purchaseResult = null;
    errorMessage = null;
    _clearPaymentReturnError();
    isLoading = false;
    isConfirming = false;
    _loadInFlight = null;
    _plansRefreshInFlight = null;
    _purchaseKeys.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    unawaited(_realtimeSub?.cancel());
    _session?.removeListener(_syncAccount);
    super.dispose();
  }

  void _clearPaymentReturnError() {
    paymentReturnError = null;
    failedPaymentReturnId = null;
    failedPaymentReturnMethod = null;
  }

  /// Đồng bộ danh sách gói tập từ luồng khác (Splash/Trang chủ) mà không bật loading spinner.
  void syncPlansFromExternal(List<MembershipPlan> nextPlans) {
    final normalized = _normalizePlans(nextPlans);
    if (arePlansEqual(plans, normalized)) return;
    plans = normalized;
    notifyListeners();
  }

  /// Làm mới âm thầm danh sách gói đang mở bán và chỉ cập nhật UI nếu có thay đổi thật.
  Future<void> refreshPlansSilently() {
    if (isConfirming) return Future<void>.value();
    if (_plansRefreshInFlight case final inFlight?) return inFlight;

    final generation = _generation;
    late final Future<void> future;
    future = () async {
      try {
        final fetched = await _service.getPlans();
        if (generation != _generation) return;
        final normalized = _normalizePlans(fetched);
        if (!arePlansEqual(plans, normalized)) {
          plans = normalized;
          notifyListeners();
        }
      } catch (_) {
        // Silent refresh never surfaces transient errors or clears existing plans.
      } finally {
        if (identical(_plansRefreshInFlight, future)) {
          _plansRefreshInFlight = null;
        }
      }
    }();
    _plansRefreshInFlight = future;
    return future;
  }

  Future<MembershipQuote?> quote(MembershipPlan plan) async {
    if (isLoading || pendingPayment != null) return null;
    final generation = _generation;
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      final result = await _service.getQuote(plan.id);
      return generation == _generation ? result : null;
    } on ApiException catch (error) {
      if (generation == _generation) errorMessage = error.message;
      return null;
    } finally {
      if (generation == _generation) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  bool get supportsVoucherQuote => _service is MembershipVoucherQuoteService;

  /// Tra cứu báo giá áp dụng voucher (hỗ trợ cả promo 0040 và voucher Loyalty).
  Future<MembershipQuote?> quoteWithVoucher(
    MembershipPlan plan, {
    required String voucherCode,
  }) async {
    final quoteSvc = switch (_service) {
      final MembershipVoucherQuoteService s => s,
      _ => null,
    };
    if (quoteSvc == null) return null;
    final trimmed = voucherCode.trim().toUpperCase();
    if (trimmed.isEmpty) return null;
    return quoteSvc.getQuoteWithVoucher(plan.id, voucherCode: trimmed);
  }

  Future<void> load() {
    if (isConfirming) return Future<void>.value();
    if (_loadInFlight case final inFlight?) return inFlight;
    if (isLoading) return Future<void>.value();

    late final Future<void> future;
    future = _performLoad().whenComplete(() {
      if (identical(_loadInFlight, future)) {
        _loadInFlight = null;
      }
    });
    _loadInFlight = future;
    return future;
  }

  Future<void> _performLoad() async {
    final generation = _generation;
    if (plans.isEmpty &&
        _service is MembershipApi &&
        _service.lastLoadedPlans != null) {
      plans =
          _service.lastLoadedPlans!
              .where((plan) => plan.isCurrentlyAvailable)
              .toList()
            ..sort((a, b) => a.durationDays.compareTo(b.durationDays));
    }
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      final result = await Future.wait<Object?>([
        _bounded(_service.getPlans()).then((value) {
          if (generation == _generation) {
            plans = _normalizePlans(value);
            notifyListeners();
          }
          return value;
        }),
        _bounded(_service.getCurrentMemberships()),
        _bounded(_service.getMembershipHistory()),
        _bounded(
          checkoutService?.getPendingPayment() ?? Future<Payment?>.value(null),
        ),
      ]);
      if (generation != _generation) return;
      plans =
          (result[0] as List<MembershipPlan>)
              .where((plan) => plan.isCurrentlyAvailable)
              .toList()
            ..sort((a, b) => a.durationDays.compareTo(b.durationDays));
      memberships = result[1] as List<Membership>;
      history = result[2] as List<Membership>;
      final recovered = result[3] as Payment?;
      pendingPayment =
          recovered ?? (checkoutService == null ? pendingPayment : null);
      final failedId = failedPaymentReturnId;
      if (failedId != null) {
        final confirmedInBackend =
            memberships.any((item) => item.sourcePaymentId == failedId) ||
            history.any((item) => item.sourcePaymentId == failedId);
        if (confirmedInBackend) {
          _clearPaymentReturnError();
        }
      }
    } on ApiException catch (error) {
      if (generation == _generation) errorMessage = error.message;
    } finally {
      if (generation == _generation) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> buy(
    MembershipPlan plan, {
    String? voucherCode,
    String? faceIdAuthorization,
  }) async {
    if (isLoading || pendingPayment != null) return false;
    final generation = _generation;
    isLoading = true;
    errorMessage = null;
    purchaseResult = null;
    checkoutPayment = null;
    notifyListeners();
    try {
      final normalizedVoucher = voucherCode?.trim().toUpperCase();
      final keyBucket =
          (normalizedVoucher != null && normalizedVoucher.isNotEmpty)
          ? '${plan.id}:$normalizedVoucher'
          : plan.id;
      final idempotencyKey = _purchaseKeys.putIfAbsent(
        keyBucket,
        () =>
            'flutter-${plan.id}-${DateTime.now().microsecondsSinceEpoch}-${_purchaseSequence++}',
      );
      final voucherSvc = switch (_service) {
        final MembershipVoucherPaymentService s => s,
        _ => null,
      };
      final faceSvc = switch (_service) {
        final MembershipFaceIdPaymentService service => service,
        _ => null,
      };
      if (faceIdAuthorization != null && faceSvc == null) {
        errorMessage = 'Dịch vụ thanh toán chưa hỗ trợ xác thực FaceID.';
        return false;
      }
      final payment = faceIdAuthorization != null
          ? await faceSvc!.createPaymentWithFaceId(
              planId: plan.id,
              idempotencyKey: idempotencyKey,
              authorization: faceIdAuthorization,
              voucherCode: normalizedVoucher,
            )
          : voucherSvc != null &&
                normalizedVoucher != null &&
                normalizedVoucher.isNotEmpty
          ? await voucherSvc.createPaymentWithVoucher(
              planId: plan.id,
              idempotencyKey: idempotencyKey,
              voucherCode: normalizedVoucher,
            )
          : await _service.createPayment(
              planId: plan.id,
              idempotencyKey: idempotencyKey,
            );
      if (generation != _generation) return false;
      pendingPayment = payment.status == 'PENDING' ? payment : null;
      checkoutPayment = payment;
      _purchaseKeys.remove(keyBucket);
      return true;
    } on ApiException catch (error) {
      if (generation == _generation) errorMessage = error.message;
      return false;
    } finally {
      if (generation == _generation) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> confirmPayment() async {
    final payment = pendingPayment;
    if (payment == null || isConfirming || isLoading) return false;
    final generation = _generation;
    isConfirming = true;
    errorMessage = null;
    notifyListeners();
    try {
      final result = await _service.confirmMockPayment(payment.id);
      if (generation != _generation) return false;
      pendingPayment = null;
      checkoutPayment = result.payment;
      final membership = result.membership;
      purchaseResult = membership;
      memberships = [
        ...memberships.where((item) => item.id != membership.id),
        membership,
      ]..sort((a, b) => a.startDate.compareTo(b.startDate));
      history = [
        membership,
        ...history.where((item) => item.id != membership.id),
      ];
      return true;
    } on ApiException catch (error) {
      if (generation == _generation) errorMessage = error.message;
      return false;
    } finally {
      if (generation == _generation) {
        isConfirming = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshPayment({bool reconcile = false}) async {
    final service = _onlinePaymentService;
    final method = pendingPayment?.method;
    if (reconcile &&
        service != null &&
        ['VIETQR', 'ZALOPAY', 'MOMO', 'VNPAY'].contains(method)) {
      await _updatePayment(
        (id) => service.reconcileOnlinePayment(id, method: method!),
      );
      return;
    }
    final checkout = checkoutService;
    if (checkout != null) await _updatePayment(checkout.getPayment);
  }

  Future<bool> resumeOnlinePayment(String id, {required String method}) async {
    final service = _onlinePaymentService;
    if (service == null) {
      const msg = 'Dịch vụ xác minh thanh toán hiện chưa sẵn sàng.';
      paymentReturnError = msg;
      failedPaymentReturnId = id;
      failedPaymentReturnMethod = method;
      errorMessage = msg;
      notifyListeners();
      return false;
    }
    return _updatePayment(
      (id) => service.reconcileOnlinePayment(id, method: method),
      paymentId: id,
      returnMethod: method,
    );
  }

  MembershipOnlinePaymentService? get _onlinePaymentService =>
      switch (_service) {
        final MembershipOnlinePaymentService service => service,
        _ => null,
      };

  Future<void> cancelPayment() async {
    final service = checkoutService;
    final method = pendingPayment?.method;
    if ((method == 'VIETQR' || method == 'MOCK_QR') && service != null) {
      await _updatePayment(service.cancelPayment);
    }
  }

  Future<bool> _updatePayment(
    Future<Payment> Function(String) update, {
    String? paymentId,
    String? returnMethod,
  }) async {
    final id = paymentId ?? pendingPayment?.id;
    if (id == null || isLoading || isConfirming) return false;
    final generation = _generation;
    isConfirming = true;
    errorMessage = null;
    if (returnMethod != null) {
      _clearPaymentReturnError();
    }
    notifyListeners();
    try {
      final latest = await update(id);
      if (generation != _generation) return false;
      purchaseResult = null;
      if (latest.status == 'SUCCESS') {
        final current = await _service.getCurrentMemberships();
        final all = await _service.getMembershipHistory();
        if (generation != _generation) return false;
        memberships = current;
        history = all;
        purchaseResult = all
            .where(
              (item) =>
                  item.id == latest.membershipId ||
                  item.sourcePaymentId == latest.id,
            )
            .firstOrNull;
      }
      checkoutPayment = latest;
      pendingPayment = latest.status == 'PENDING' ? latest : null;
      return true;
    } on ApiException catch (error) {
      if (generation == _generation) {
        errorMessage = error.message;
        if (returnMethod != null) {
          paymentReturnError = error.message;
          failedPaymentReturnId = id;
          failedPaymentReturnMethod = returnMethod;
        }
      }
      return false;
    } catch (_) {
      if (returnMethod == null) rethrow;
      if (generation == _generation) {
        const fallback =
            'Không thể xác minh trạng thái thanh toán lúc này. Vui lòng thử lại.';
        errorMessage = fallback;
        paymentReturnError = fallback;
        failedPaymentReturnId = id;
        failedPaymentReturnMethod = returnMethod;
      }
      return false;
    } finally {
      if (generation == _generation) {
        isConfirming = false;
        notifyListeners();
      }
    }
  }
}
