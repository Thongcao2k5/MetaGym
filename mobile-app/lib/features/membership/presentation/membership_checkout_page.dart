import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/app/app_router.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/membership/domain/loyalty_models.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_settings_page.dart';
import 'package:meta_gym_app/features/membership/presentation/loyalty_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_ui.dart';
import 'package:meta_gym_app/features/membership/presentation/vietqr_bank_launcher.dart';
import 'package:meta_gym_app/features/membership/presentation/widgets/membership_tier_widgets.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_scan_page.dart';
import 'package:meta_gym_app/features/membership/data/membership_api.dart';

class _CheckoutVoucher {
  const _CheckoutVoucher({
    required this.code,
    required this.discount,
    required this.payableAmount,
  });

  final String code;
  final num discount;
  final num payableAmount;
}

class MembershipCheckoutPage extends StatefulWidget {
  const MembershipCheckoutPage({super.key, this.plan, this.quote});

  final MembershipPlan? plan;
  final MembershipQuote? quote;

  @override
  State<MembershipCheckoutPage> createState() => _MembershipCheckoutPageState();
}

class _MembershipCheckoutPageState extends State<MembershipCheckoutPage>
    with WidgetsBindingObserver {
  final _notice = NoticeAnchor();
  late bool _reviewing = widget.quote != null;
  late final Timer _statusPoll;
  final TextEditingController _voucherController = TextEditingController();
  _CheckoutVoucher? _appliedVoucher;
  MembershipQuote? _quotedWithVoucher;
  bool _quotingVoucher = false;
  int _voucherQuoteSeq = 0;
  String? _voucherMessage;
  bool _faceIdVerifying = false;
  bool _mandatoryFaceIdPending = false;
  String? _copiedFieldKey;
  Timer? _copyResetTimer;
  int _copySeq = 0;

  Future<bool> _buyWithFaceId(
    MembershipController controller,
    MembershipPlan plan,
    num? amount,
  ) async {
    _notice.clear();
    if (_faceIdVerifying) return false;
    if (!FaceIdApi.enabled) {
      return controller.buy(plan, voucherCode: _appliedVoucher?.code);
    }
    setState(() => _faceIdVerifying = true);
    try {
      final api = FaceIdApi(context.read<ApiClient>());
      final status = await api.status();
      if (!mounted) return false;
      String? authorization;
      final voucher = _appliedVoucher?.code;
      if (status.paymentEnabled) {
        if (!FaceIdApi.supported || amount == null) {
          _notice.show(
            'Hãy dùng app Android hỗ trợ camera để xác thực FaceID.',
            tone: NoticeTone.warning,
          );
          return false;
        }
        authorization = await Navigator.of(context, rootNavigator: true)
            .push<String>(
              MaterialPageRoute(
                builder: (_) => FaceIdScanPage<String>(
                  title: 'Xác nhận thanh toán',
                  subtitle: '${plan.name}\n${formatMembershipMoney(amount)}',
                  successMessage: 'Xác thực khuôn mặt thành công!',
                  onScan: (image) async {
                    final challenge = await api.paymentChallenge(
                      planId: plan.id,
                      amount: amount,
                      method: MembershipApi.checkoutMethod,
                      voucherCode: voucher,
                    );
                    return api.verifyPayment(challenge, image);
                  },
                ),
              ),
            );
        if (authorization == null || !mounted) return false;
      }
      if (!mounted) return false;
      return await controller.buy(
        plan,
        voucherCode: voucher,
        faceIdAuthorization: authorization,
      );
    } on ApiException catch (error) {
      if (mounted) {
        _notice.show(error.message);
      }
      return false;
    } catch (_) {
      if (mounted) {
        _notice.show('Không kiểm tra được FaceID. Hãy thử lại khi có kết nối.');
      }
      return false;
    } finally {
      if (mounted) setState(() => _faceIdVerifying = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applyPreselectedLoyaltyVoucher();
    });
    _statusPoll = Timer.periodic(
      const Duration(seconds: 3),
      (timer) => _refreshOnlinePaymentIfPending(
        allowZalopayQuery: timer.tick % 20 == 0,
      ),
    );
  }

  void _applyPreselectedLoyaltyVoucher() {
    if (!_reviewing || _appliedVoucher != null) return;
    final loyalty = _readLoyalty(context);
    final selected = loyalty?.selectedCheckoutVoucher;
    if (selected == null || !selected.canApplyAtCheckout) return;
    unawaited(
      _applyVoucherCode(
        selected.voucherCode,
        voucherTitle: selected.title,
        isAutoApply: true,
      ),
    );
  }

  @override
  void dispose() {
    _copyResetTimer?.cancel();
    _statusPoll.cancel();
    _voucherController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  LoyaltyController? _readLoyalty(BuildContext context) {
    try {
      return context.read<LoyaltyController>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  LoyaltyController? _watchLoyalty(BuildContext context) {
    try {
      return context.watch<LoyaltyController>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _clearVoucher({bool clearInput = true}) {
    _voucherQuoteSeq++;
    setState(() {
      _appliedVoucher = null;
      _quotedWithVoucher = null;
      _quotingVoucher = false;
      _voucherMessage = null;
      if (clearInput) {
        _voucherController.clear();
      }
    });
  }

  Future<void> _applyVoucherCode(
    String rawCode, {
    String? voucherTitle,
    bool isAutoApply = false,
  }) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) {
      _clearVoucher();
      return;
    }
    final plan = widget.plan;
    final baseQuote = widget.quote;
    if (plan == null || baseQuote == null) return;

    final vouchers = _readLoyalty(context)?.usableCheckoutVouchers ?? const [];
    final matched = vouchers
        .where((v) => v.voucherCode.toUpperCase() == code)
        .firstOrNull;
    final resolvedTitle = voucherTitle ?? matched?.title;
    final labelPrefix = isAutoApply ? 'Đã tự động áp dụng' : 'Đã áp dụng';
    final displayTarget = resolvedTitle != null
        ? '"$resolvedTitle"'
        : 'mã "$code"';

    final controller = context.read<MembershipController>();
    if (controller.supportsVoucherQuote) {
      final seq = ++_voucherQuoteSeq;
      setState(() {
        _quotingVoucher = true;
        _voucherMessage = null;
      });
      try {
        final quoted = await controller.quoteWithVoucher(
          plan,
          voucherCode: code,
        );
        if (!mounted || seq != _voucherQuoteSeq) return;
        if (quoted != null && quoted.discountAmount > 0) {
          setState(() {
            _quotingVoucher = false;
            _quotedWithVoucher = quoted;
            _appliedVoucher = _CheckoutVoucher(
              code: code,
              discount: quoted.discountAmount,
              payableAmount: quoted.price,
            );
            _voucherController.text = code;
            _voucherMessage =
                '$labelPrefix $displayTarget (-${formatMembershipMoney(quoted.discountAmount)}).';
          });
          return;
        }
        setState(() {
          _quotingVoucher = false;
          _appliedVoucher = null;
          _quotedWithVoucher = null;
          _voucherMessage =
              'Hiện chưa có mã ưu đãi "$code" khả dụng từ máy chủ cho gói này.';
        });
        return;
      } on ApiException catch (error) {
        if (!mounted || seq != _voucherQuoteSeq) return;
        setState(() {
          _quotingVoucher = false;
          _appliedVoucher = null;
          _quotedWithVoucher = null;
          _voucherMessage = error.message;
        });
        return;
      } catch (_) {
        if (!mounted || seq != _voucherQuoteSeq) return;
        setState(() {
          _quotingVoucher = false;
          _appliedVoucher = null;
          _quotedWithVoucher = null;
          _voucherMessage =
              'Không kiểm tra được mã ưu đãi từ máy chủ. Vui lòng thử lại.';
        });
        return;
      }
    }

    if (matched != null) {
      final maxDiscount = baseQuote.price > 1000 ? baseQuote.price - 1000 : 0;
      final appliedDiscount = matched.discountAmount > maxDiscount
          ? maxDiscount
          : matched.discountAmount;
      final payable = baseQuote.price - appliedDiscount;
      setState(() {
        _quotedWithVoucher = null;
        _appliedVoucher = _CheckoutVoucher(
          code: matched.voucherCode,
          discount: appliedDiscount,
          payableAmount: payable,
        );
        _voucherController.text = matched.voucherCode;
        _voucherMessage =
            '$labelPrefix "${matched.title}" (-${formatMembershipMoney(appliedDiscount)}).';
      });
      return;
    }

    setState(() {
      _appliedVoucher = null;
      _quotedWithVoucher = null;
      _voucherMessage =
          'Hiện chưa có mã ưu đãi "$code" khả dụng từ máy chủ cho gói này.';
    });
  }

  Future<void> _applyVoucherInput() async {
    FocusScope.of(context).unfocus();
    await _applyVoucherCode(_voucherController.text);
  }

  void _selectVoucher(LoyaltyRedemption? voucher) {
    if (voucher == null) {
      _clearVoucher();
      return;
    }
    FocusScope.of(context).unfocus();
    unawaited(
      _applyVoucherCode(voucher.voucherCode, voucherTitle: voucher.title),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshOnlinePaymentIfPending(reconcile: true);
    }
  }

  void _refreshOnlinePaymentIfPending({
    bool reconcile = false,
    bool allowZalopayQuery = false,
  }) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final controller = context.read<MembershipController>();
    final method = controller.pendingPayment?.method;
    if (['VIETQR', 'ZALOPAY', 'MOMO', 'VNPAY'].contains(method)) {
      unawaited(
        controller.refreshPayment(
          reconcile:
              reconcile ||
              method == 'VIETQR' ||
              (allowZalopayQuery && method == 'ZALOPAY'),
        ),
      );
    }
  }

  Uri? _paymentCheckoutUri(Payment payment) {
    final url = Uri.tryParse(payment.paymentUrl ?? '');
    if (url == null ||
        url.scheme != 'https' ||
        url.port != 443 ||
        url.userInfo.isNotEmpty) {
      return null;
    }
    final validCheckout = switch (payment.method) {
      'ZALOPAY' => [
        'qcgateway.zalopay.vn',
        'sbgateway.zalopay.vn',
      ].contains(url.host),
      'MOMO' =>
        url.host == 'test-payment.momo.vn' &&
            (url.path == '/v2/gateway/pay' ||
                url.path == '/gateway/pay' ||
                url.path.startsWith('/gw_payment/')),
      'VNPAY' =>
        url.host == 'sandbox.vnpayment.vn' &&
            url.path == '/paymentv2/vpcpay.html',
      _ => false,
    };
    return validCheckout ? url : null;
  }

  Future<void> _openOnlinePayment(Payment payment) async {
    _notice.clear();
    if (payment.method == 'ZALOPAY') return;
    final url = _paymentCheckoutUri(payment);
    if (url != null) {
      try {
        if (await launchUrl(
          url,
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
          webOnlyWindowName: payment.method == 'ZALOPAY' ? '_blank' : '_self',
        )) {
          return;
        }
      } catch (_) {
        // Keep the order recoverable and let the member try opening it again.
      }
    }
    if (!mounted) return;
    _notice.show(
      'Chưa mở được ${formatPaymentMethodLabel(payment.method)}. Bạn có thể thử mở lại từ màn thanh toán.',
    );
  }

  Future<void> _openVietQrBankApp(
    Payment payment,
    VietQrBankOption bank,
  ) async {
    _notice.clear();
    final transfer = payment.bankTransfer;
    final content =
        transfer?.transferContent.isNotEmpty == true
            ? transfer!.transferContent
            : _resolvedTransferContent(payment);
    var copied = false;
    try {
      await Clipboard.setData(ClipboardData(text: content));
      copied = true;
    } catch (_) {
      copied = false;
    }
    final uri = buildVietQrBankDeeplinkUri(
      bank: bank,
      transfer: transfer,
      amount: payment.amount,
      transferContent: content,
    );
    var launched = false;
    try {
      launched = await launchUrl(
        uri,
        mode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (!mounted || launched) return;
    _notice.show(
      copied
          ? 'Đã sao chép nội dung chuyển khoản ($content). Mở ${bank.name} trên máy để quét mã QR hoặc dán nội dung.'
          : 'Không mở được ${bank.name}. Hãy mở ứng dụng ngân hàng và nhập nội dung: $content.',
      tone: NoticeTone.warning,
    );
  }

  Future<void> _leavePendingCheckout(MembershipController controller) async {
    final payment = controller.pendingPayment;
    if (payment == null || controller.isLoading || controller.isConfirming) {
      return;
    }
    final canCancel =
        payment.method == 'VIETQR' && controller.checkoutService != null;
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final confirmed = await MetaGymNavigation.showDialogOnce<bool>(
      context: context,
      builder: (context) {
        final accent = canCancel ? palette.error : MetaGymTheme.brandOrange;
        final orderTitle =
            payment.planName ??
            widget.plan?.name ??
            _resolvedTransactionCode(payment);
        final orderAmount = payment.amount;

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: isLight
                        ? [
                            Colors.white.withValues(alpha: 0.96),
                            const Color(0xFFFFF8F2),
                          ]
                        : const [Color(0xF2271D19), Color(0xF516110F)],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: isLight
                        ? palette.borderSolid
                        : const Color(0x47FFE8D6),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isLight ? 0.14 : 0.56,
                      ),
                      blurRadius: 34,
                      offset: const Offset(0, 18),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    // Ánh sáng tỏa dịu phía đỉnh dialog
                    Positioned(
                      top: -46,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          width: 180,
                          height: 110,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                accent.withValues(alpha: isLight ? 0.14 : 0.24),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Huy hiệu cảnh báo 2 tầng halo đồng tâm
                          Center(
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: accent.withValues(
                                  alpha: isLight ? 0.08 : 0.10,
                                ),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.18),
                                ),
                              ),
                              child: Center(
                                child: Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        accent.withValues(
                                          alpha: isLight ? 0.20 : 0.30,
                                        ),
                                        accent.withValues(
                                          alpha: isLight ? 0.10 : 0.14,
                                        ),
                                      ],
                                    ),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.48),
                                      width: 1.2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: accent.withValues(alpha: 0.24),
                                        blurRadius: 14,
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    canCancel
                                        ? Icons.warning_amber_rounded
                                        : Icons.logout_rounded,
                                    color: accent,
                                    size: 24,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            canCancel
                                ? 'Hủy giao dịch này?'
                                : 'Rời màn thanh toán?',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            canCancel
                                ? 'Giao dịch đang chờ sẽ bị hủy. Bạn có thể mua lại gói tập bất cứ lúc nào.'
                                : 'Bạn có thể mở lại giao dịch từ trang Gói tập.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 13.5,
                              height: 1.45,
                            ),
                          ),
                          if (orderAmount != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color: palette.metricPanelBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: palette.metricPanelBorder,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.receipt_long_rounded,
                                    size: 16,
                                    color: palette.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      orderTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    formatMembershipMoney(orderAmount),
                                    style: TextStyle(
                                      color: palette.primaryText,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: MetaGymTheme.tabularFigures,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          // Nút chính an toàn nổi bật (Tiếp tục thanh toán)
                          Container(
                            height: 50,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              boxShadow: [
                                BoxShadow(
                                  color: MetaGymTheme.brandOrange.withValues(
                                    alpha: isLight ? 0.24 : 0.30,
                                  ),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: OutlinedButton(
                              key: const Key('cancel-dialog-continue-btn'),
                              onPressed: () => Navigator.pop(context, false),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: MetaGymTheme.brandOrange,
                                foregroundColor: Colors.white,
                                side: const BorderSide(
                                  color: Color(0xFFFF8E53),
                                  width: 1,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                              child: const Text(
                                'Tiếp tục thanh toán',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Nút phụ đóng khung đỏ sắc nét (Hủy giao dịch)
                          SizedBox(
                            height: 48,
                            child: FilledButton(
                              key: const Key('cancel-dialog-confirm-btn'),
                              onPressed: () => Navigator.pop(context, true),
                              style: FilledButton.styleFrom(
                                backgroundColor: canCancel
                                    ? palette.error.withValues(
                                        alpha: isLight ? 0.10 : 0.14,
                                      )
                                    : palette.metricPanelBg,
                                foregroundColor: canCancel
                                    ? palette.error
                                    : palette.textPrimary,
                                elevation: 0,
                                side: BorderSide(
                                  color: canCancel
                                      ? palette.error.withValues(alpha: 0.48)
                                      : palette.metricPanelBorder,
                                  width: 1.2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                              child: Text(
                                canCancel ? 'Hủy giao dịch' : 'Rời màn hình',
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (!mounted ||
        confirmed != true ||
        controller.pendingPayment?.id != payment.id) {
      return;
    }
    if (canCancel) {
      await controller.cancelPayment();
      if (!mounted ||
          controller.checkoutPayment?.id != payment.id ||
          controller.checkoutPayment?.status != 'CANCELLED') {
        return;
      }
    }
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  String _resolvedTransactionCode(Payment payment) {
    final code = payment.transactionCode?.trim();
    if (code != null && code.isNotEmpty) {
      return code;
    }
    final cleaned = payment.id.replaceAll('-', '').toUpperCase();
    final shortId = cleaned.length > 8 ? cleaned.substring(0, 8) : cleaned;
    return 'MG-$shortId';
  }

  String _resolvedTransferContent(Payment payment) {
    final raw = _resolvedTransactionCode(payment)
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9-]'), '');
    if (raw.startsWith('METAGYM')) {
      return raw;
    }
    return 'METAGYM $raw';
  }

  Future<void> _copyToClipboard(
    String value,
    String label, {
    String? fieldKey,
  }) async {
    final resolvedKey = fieldKey ?? label;
    final seq = ++_copySeq;
    _copyResetTimer?.cancel();
    try {
      await Clipboard.setData(ClipboardData(text: value));
    } catch (_) {
      return;
    }
    if (!mounted || seq != _copySeq) return;
    setState(() => _copiedFieldKey = resolvedKey);
    _copyResetTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || seq != _copySeq) return;
      setState(() => _copiedFieldKey = null);
    });
  }

  Widget _info(
    String label,
    String value, {
    String? copyLabel,
    String? copyValue,
  }) {
    final palette = MetaGymTheme.paletteOf(context);
    final colors = MetaGymColors.of(context);
    final copied = copyLabel != null && _copiedFieldKey == copyLabel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: palette.textSecondary, fontSize: 13.5),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            flex: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ),
                if (copyLabel != null) ...[
                  const SizedBox(width: 6),
                  Semantics(
                    liveRegion: copied,
                    button: true,
                    label: copied ? 'Đã chép $copyLabel' : 'Sao chép $copyLabel',
                    child: InkWell(
                      onTap: () => _copyToClipboard(
                        copyValue ?? value,
                        copyLabel,
                        fieldKey: copyLabel,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: palette.metricPanelBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: copied
                                ? colors.success
                                : palette.metricPanelBorder,
                          ),
                        ),
                        child: copied
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: colors.success,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Đã chép',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      color: colors.success,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              )
                            : Icon(
                                Icons.content_copy_rounded,
                                size: 14,
                                color: palette.primaryText,
                              ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MembershipController>();
    final payment = controller.pendingPayment ?? controller.checkoutPayment;
    final membership = controller.purchaseResult;
    final busy =
        controller.isLoading || controller.isConfirming || _faceIdVerifying;
    final quote = widget.quote;
    final plan = widget.plan;
    final reviewing = _reviewing && quote != null && plan != null;
    final pending = payment?.status == 'PENDING';
    final succeeded = !reviewing && payment?.status == 'SUCCESS';
    final checkoutUri = payment == null ? null : _paymentCheckoutUri(payment);
    final vietQr = payment?.method == 'VIETQR';
    final online =
        !vietQr && ['ZALOPAY', 'MOMO', 'VNPAY'].contains(payment?.method);
    final waiting = !reviewing && pending;
    final qrCheckout =
        waiting &&
        (vietQr || (payment?.method == 'ZALOPAY' && checkoutUri != null));
    final title = reviewing
        ? 'Thanh toán gói tập'
        : waiting
        ? (vietQr ? 'Chuyển khoản VietQR' : 'Thanh toán')
        : 'Kết quả giao dịch';
    final step = reviewing
        ? 1
        : pending
        ? 2
        : 3;
    final effectiveQuote = _quotedWithVoucher ?? quote;
    final originalAmount = reviewing
        ? (effectiveQuote?.originalPrice ?? quote.price)
        : payment?.amount;
    final discount = reviewing && _appliedVoucher != null
        ? _appliedVoucher!.discount
        : 0;
    final payableAmount = reviewing
        ? (_appliedVoucher?.payableAmount ?? originalAmount)
        : payment?.amount;
    final tierInfo = plan != null
        ? resolveMembershipTierInfo(
            cardTier: plan.cardTier,
            planName: plan.name,
            durationDays: plan.durationDays,
          )
        : null;

    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final lockForFaceId =
        succeeded && FaceIdApi.supported && _mandatoryFaceIdPending;

    return PopScope(
      canPop: !waiting && !lockForFaceId,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && lockForFaceId) {
          _notice.show(
            'Vui lòng hoàn tất đăng ký khuôn mặt để tiếp tục.',
            tone: NoticeTone.warning,
          );
          return;
        }
        if (!didPop && waiting && !busy) {
          unawaited(_leavePendingCheckout(controller));
        }
      },
      child: Scaffold(
        backgroundColor: palette.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const MetaGymBackground(),
            SafeArea(
              child: Column(
                children: [
                  MembershipTopBar(
                    title: title,
                    showBack: !lockForFaceId,
                    onBack: lockForFaceId
                        ? null
                        : () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        reviewing || waiting ? 16 : 36,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!reviewing && !waiting) ...[
                            _CheckoutStepper(step: step),
                            const SizedBox(height: 12),
                          ],
                          if (controller.errorMessage case final message?)
                            MembershipErrorCard(message: message),

                          // KẾT QUẢ BƯỚC 3
                          if (!reviewing && !pending && payment != null)
                            _CheckoutOutcomeHero(payment: payment),

                          if (waiting && payment != null) ...[
                            if (qrCheckout) ...[
                              _CheckoutFintechTicket(
                                data: vietQr
                                    ? payment.qrPayload
                                    : payment.paymentUrl,
                                amount: payableAmount,
                                vietQr: vietQr,
                                bankTransfer: payment.bankTransfer,
                                planName: payment.planName ?? plan?.name,
                                methodLabel: formatPaymentMethodLabel(
                                  payment.method,
                                ),
                                statusLabel: payment.statusLabel,
                                statusColor: membershipStatusColor(
                                  payment.status,
                                ),
                                transactionCode: _resolvedTransactionCode(
                                  payment,
                                ),
                                transferContent:
                                    payment.bankTransfer?.transferContent
                                            .isNotEmpty ==
                                        true
                                    ? payment.bankTransfer!.transferContent
                                    : _resolvedTransferContent(payment),
                                copiedFieldKey: _copiedFieldKey,
                                onCopy: (value, label) => _copyToClipboard(
                                  value,
                                  label,
                                  fieldKey: label,
                                ),
                              ),
                              if (vietQr) ...[
                                const SizedBox(height: 12),
                                VietQrBankLauncherCard(
                                  onSelectBank: (bank) =>
                                      _openVietQrBankApp(payment, bank),
                                ),
                              ],
                            ] else if (online) ...[
                              MetaGymGlassCard(
                                solid: false,
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  checkoutUri == null
                                      ? 'Đang chờ liên kết thanh toán. Màn hình sẽ tự cập nhật.'
                                      : 'Đang chờ ${formatPaymentMethodLabel(payment.method)} xác nhận. Sau khi thanh toán, quay lại Meta Gym để xem kết quả.',
                                  style: TextStyle(color: palette.textPrimary),
                                ),
                              ),
                              if (checkoutUri != null) ...[
                                const SizedBox(height: 12),
                                MembershipPrimaryButton(
                                  label:
                                      'Mở lại ${formatPaymentMethodLabel(payment.method)}',
                                  icon: Icons.open_in_new_rounded,
                                  onPressed: () => _openOnlinePayment(payment),
                                ),
                              ],
                            ],
                            const SizedBox(height: 12),
                          ],

                          // === BƯỚC 1: 1.2c THANH TOÁN GÓI TẬP ===
                          if (reviewing) ...[
                            // 1. Tóm tắt gói đã chọn + thẻ NFC thu nhỏ
                            MetaGymGlassCard(
                              solid: false,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(11),
                              child: Row(
                                children: [
                                  Container(
                                    width: 80,
                                    height: 50,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x73000000),
                                          blurRadius: 12,
                                          offset: Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Image.asset(
                                      tierInfo!.horizontalCardAsset,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => Container(
                                        color: const Color(0xFF1F232C),
                                        alignment: Alignment.center,
                                        child: const MetaGymSvgIcon(
                                          MetaGymIcons.premiumPaymentCard,
                                          size: 20,
                                          fallbackIcon:
                                              Icons.credit_card_rounded,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                plan.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: palette.textPrimary,
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: MetaGymTheme.brandOrange
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                border: Border.all(
                                                  color: MetaGymTheme
                                                      .brandOrange
                                                      .withValues(alpha: 0.45),
                                                ),
                                              ),
                                              child: Text(
                                                'NFC',
                                                style: TextStyle(
                                                  color: palette.primaryText,
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Hiệu lực: ${formatMembershipDate(quote.startDate)} → ${formatMembershipDate(quote.endDate)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: palette.textSecondary,
                                            fontSize: 11.5,
                                            fontFeatures:
                                                MetaGymTheme.tabularFigures,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 1.5,
                                              ),
                                              child: MetaGymSvgIcon(
                                                MetaGymIcons.stateSuccess,
                                                size: 13,
                                                fallbackIcon:
                                                    Icons.check_rounded,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                '${tierInfo.inBodyLabel} · Coach 1:1 ${tierInfo.coachDiscountLabel}',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: palette.success,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // 2. Card Mã ưu đãi (Voucher) thiết kế lại dạng vé cao cấp
                            _LuxuryPromoCodeCard(
                              controller: _voucherController,
                              appliedVoucher: _appliedVoucher,
                              message: _voucherMessage,
                              availableVouchers:
                                  _watchLoyalty(context)
                                      ?.usableCheckoutVouchers ??
                                  const [],
                              onApplyInput: _applyVoucherInput,
                              onSelectVoucher: _selectVoucher,
                            ),

                            // 3. Phương thức thanh toán (tạm thời chỉ hiển thị VNPay)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8, top: 2),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Phương thức thanh toán',
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '1 cổng hỗ trợ',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isLight
                                    ? palette.surfaceSolid
                                    : const Color(0xD0322722),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: MetaGymTheme.brandOrange.withValues(
                                    alpha: 0.72,
                                  ),
                                  width: 1.2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: MetaGymTheme.brandOrange.withValues(
                                      alpha: 0.12,
                                    ),
                                    blurRadius: 18,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(0xFF005BAA),
                                          Color(0xFFE11D48),
                                        ],
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      MembershipApi.checkoutMethod == 'VIETQR'
                                          ? 'VietQR'
                                          : 'VNPay',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          MembershipApi.checkoutMethod ==
                                                  'VIETQR'
                                              ? 'VietQR · Chuyển khoản 24/7'
                                              : 'VNPay QR / Thẻ nội địa',
                                          style: TextStyle(
                                            color: palette.textPrimary,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          MembershipApi.checkoutMethod ==
                                                  'VIETQR'
                                              ? 'Quét QR hoặc bấm mở thẳng app ngân hàng ngay trong app'
                                              : 'Hỗ trợ 35+ ứng dụng ngân hàng Việt Nam',
                                          style: TextStyle(
                                            color: palette.textSecondary,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white,
                                      border: Border.all(
                                        color: MetaGymTheme.brandOrange,
                                        width: 5.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // 4. Chi tiết thanh toán (phong cách Shopee: thẳng hàng trái-phải sắc nét)
                            MetaGymGlassCard(
                              solid: false,
                              padding: const EdgeInsets.fromLTRB(
                                13,
                                11,
                                13,
                                11,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Chi tiết thanh toán',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  _SummaryPriceRow(
                                    label: 'Tổng tiền gói tập',
                                    value: formatMembershipMoney(
                                      originalAmount ?? quote.price,
                                    ),
                                  ),
                                  if (!quote.isRenewal)
                                    _SummaryPriceRow(
                                      label: 'Bắt đầu dự kiến',
                                      value: formatMembershipDate(
                                        quote.startDate,
                                      ),
                                    ),
                                  _SummaryPriceRow(
                                    label: quote.isRenewal
                                        ? 'Hạn mới dự kiến'
                                        : 'Hết hạn dự kiến',
                                    value: formatMembershipDate(quote.endDate),
                                  ),
                                  _SummaryPriceRow(
                                    label: 'Meta Points thưởng',
                                    value:
                                        '+${formatLoyaltyPoints(bonusPointsForPlanDuration(plan.durationDays))} điểm',
                                    valueColor: MetaGymTheme.progressGreen,
                                  ),
                                  if (_appliedVoucher != null && discount > 0)
                                    _SummaryPriceRow(
                                      label:
                                          'Ưu đãi mã ${_appliedVoucher!.code}',
                                      value:
                                          '-${formatMembershipMoney(discount)}',
                                      valueColor: palette.primaryText,
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Divider(
                                      height: 1,
                                      color: isLight
                                          ? palette.borderSolid
                                          : const Color(0x2EFFF6EA),
                                    ),
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Tổng thanh toán',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: palette.textPrimary,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            formatMembershipMoney(
                                              payableAmount ?? 0,
                                            ),
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              fontFeatures:
                                                  MetaGymTheme.tabularFigures,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                              child: Text(
                                'Nhấn "Thanh toán" đồng nghĩa với việc bạn đồng ý tuân theo Điều khoản sử dụng của Meta Gym.',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 11.5,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ] else if (!qrCheckout) ...[
                            // KHỐI THÔNG TIN GIAO DỊCH (BƯỚC 2 ONLINE KHÔNG QR & BƯỚC 3)
                            MetaGymGlassCard(
                              solid: false,
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (payment != null) ...[
                                    Row(
                                      children: [
                                        Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            color: palette.chipActiveBg,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: MetaGymTheme.brandOrange
                                                  .withValues(
                                                    alpha: isLight
                                                        ? 0.30
                                                        : 0.42,
                                                  ),
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.receipt_long_rounded,
                                            size: 17,
                                            color: palette.primaryText,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Thông tin giao dịch',
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        MembershipStatusPill(
                                          label: payment.statusLabel,
                                          color: membershipStatusColor(
                                            payment.status,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Divider(
                                      height: 1,
                                      color: isLight
                                          ? palette.borderSolid
                                          : const Color(0x28FFF6EA),
                                    ),
                                    const SizedBox(height: 6),
                                    _info('Người nhận', 'META GYM FITNESS'),
                                    if (payment.planName ?? plan?.name
                                        case final name?)
                                      _info('Gói tập', name),
                                    if (payment.method case final method?)
                                      _info(
                                        'Phương thức',
                                        formatPaymentMethodLabel(method),
                                      ),
                                    _info(
                                      'Mã giao dịch',
                                      _resolvedTransactionCode(payment),
                                      copyLabel: 'mã giao dịch',
                                    ),
                                    if (waiting) ...[
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          11,
                                          10,
                                          11,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isLight
                                              ? const Color(0xFFFFF3EC)
                                              : const Color(0x1FFF6B35),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          border: Border.all(
                                            color: MetaGymTheme.brandOrange
                                                .withValues(
                                                  alpha: isLight ? 0.36 : 0.44,
                                                ),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'MÃ CHUYỂN KHOẢN (APP TỰ NHẬN)',
                                                    style: TextStyle(
                                                      color:
                                                          palette.primaryText,
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      letterSpacing: 0.4,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    _resolvedTransferContent(
                                                      payment,
                                                    ),
                                                    style: TextStyle(
                                                      color:
                                                          palette.textPrimary,
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      letterSpacing: 0.3,
                                                      fontFeatures: MetaGymTheme
                                                          .tabularFigures,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Builder(
                                              builder: (context) {
                                                final colors = MetaGymColors.of(
                                                  context,
                                                );
                                                final copied =
                                                    _copiedFieldKey ==
                                                    'manual-transfer-code';
                                                return Semantics(
                                                  liveRegion: copied,
                                                  button: true,
                                                  label: copied
                                                      ? 'Đã chép mã chuyển khoản'
                                                      : 'Sao chép mã chuyển khoản',
                                                  child: OutlinedButton.icon(
                                                    key: const Key(
                                                      'copy-transfer-code-btn',
                                                    ),
                                                    onPressed: () =>
                                                        _copyToClipboard(
                                                          _resolvedTransferContent(
                                                            payment,
                                                          ),
                                                          'mã chuyển khoản',
                                                          fieldKey:
                                                              'manual-transfer-code',
                                                        ),
                                                    style: OutlinedButton.styleFrom(
                                                      backgroundColor: copied
                                                          ? colors.success
                                                                .withValues(
                                                                  alpha: 0.14,
                                                                )
                                                          : MetaGymTheme
                                                                .brandOrange
                                                                .withValues(
                                                                  alpha: isLight
                                                                      ? 0.14
                                                                      : 0.22,
                                                                ),
                                                      foregroundColor: copied
                                                          ? colors.success
                                                          : palette.primaryText,
                                                      side: BorderSide(
                                                        color: copied
                                                            ? colors.success
                                                            : MetaGymTheme
                                                                  .brandOrange
                                                                  .withValues(
                                                                    alpha: 0.48,
                                                                  ),
                                                      ),
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 11,
                                                            vertical: 8,
                                                          ),
                                                      minimumSize: const Size(
                                                        0,
                                                        44,
                                                      ),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              11,
                                                            ),
                                                      ),
                                                    ),
                                                    icon: Icon(
                                                      copied
                                                          ? Icons.check_rounded
                                                          : Icons
                                                                .content_copy_rounded,
                                                      size: 14,
                                                    ),
                                                    label: Text(
                                                      copied
                                                          ? 'Đã chép'
                                                          : 'Sao chép',
                                                      maxLines: 1,
                                                      softWrap: false,
                                                      style: const TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.all(11),
                                        decoration: BoxDecoration(
                                          color: palette.metricPanelBg,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: palette.metricPanelBorder,
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 1,
                                              ),
                                              child: Icon(
                                                Icons.info_outline_rounded,
                                                size: 16,
                                                color: palette.primaryText,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                'Ghi chú: Nhập chính xác mã chuyển khoản và số tiền để hệ thống tự động kích hoạt gói tập ngay sau khi thanh toán.',
                                                style: TextStyle(
                                                  color: palette.textSecondary,
                                                  fontSize: 12.5,
                                                  height: 1.4,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                    if (payment.status == 'SUCCESS' &&
                                        membership != null) ...[
                                      _info('Gói hội viên', membership.label),
                                      _info(
                                        'Bắt đầu',
                                        formatMembershipDate(
                                          membership.startDate,
                                        ),
                                      ),
                                      _info(
                                        'Hết hạn',
                                        formatMembershipDate(
                                          membership.endDate,
                                        ),
                                      ),
                                    ],
                                  ] else
                                    Text(
                                      'Không tìm thấy giao dịch.',
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                  if (payableAmount != null && !qrCheckout) ...[
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      child: Divider(
                                        height: 1,
                                        color: isLight
                                            ? palette.borderSolid
                                            : const Color(0x30FFF6EA),
                                      ),
                                    ),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            pending
                                                ? 'Tổng thanh toán'
                                                : 'Số tiền',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerRight,
                                            child: Text(
                                              formatMembershipMoney(
                                                payableAmount,
                                              ),
                                              style: TextStyle(
                                                color: palette.primaryText,
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                                fontFeatures:
                                                    MetaGymTheme.tabularFigures,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (!pending && !succeeded)
                              MembershipPrimaryButton(
                                label: 'Về Gói tập',
                                icon: Icons.check_rounded,
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  _notice.slot(),
                  // BOTTOM CHECKOUT BAR: CTA toàn chiều rộng khớp 1.2c (chỉ VNPay thật)
                  if (reviewing)
                    Container(
                      width: double.infinity,
                      color: Colors.transparent,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          key: const Key('checkout-pay-submit'),
                          style: FilledButton.styleFrom(
                            backgroundColor: MetaGymTheme.brandOrange,
                            disabledBackgroundColor: MetaGymTheme.brandOrange
                                .withValues(alpha: 0.45),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: (busy || _quotingVoucher)
                              ? null
                              : () async {
                                  if (await _buyWithFaceId(
                                        controller,
                                        plan,
                                        payableAmount,
                                      ) &&
                                      mounted) {
                                    setState(() => _reviewing = false);
                                    final order = controller.pendingPayment;
                                    if (order?.paymentUrl != null &&
                                        order?.method != 'ZALOPAY' &&
                                        order?.method != 'VIETQR') {
                                      await _openOnlinePayment(order!);
                                    }
                                  }
                                },
                          child: Text(
                            busy
                                ? 'Đang xử lý…'
                                : 'Thanh toán ${formatMembershipMoney(payableAmount ?? 0)} · ${MembershipApi.checkoutMethod == 'VIETQR' ? 'VietQR' : 'VNPay'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              fontFeatures: MetaGymTheme.tabularFigures,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (waiting && vietQr)
                    Container(
                      key: const Key('vietqr-auto-status-bar'),
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      decoration: BoxDecoration(
                        color: isLight
                            ? palette.surfaceSolid.withValues(alpha: 0.94)
                            : const Color(0xCC16110E),
                        border: Border(
                          top: BorderSide(
                            color: isLight
                                ? palette.borderSolid
                                : const Color(0x28FFF2E4),
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              value: MetaGymTheme.isFlutterTestEnvironment
                                  ? 0.72
                                  : null,
                              strokeWidth: 2.2,
                              color: MetaGymTheme.brandOrange,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              'Hệ thống tự động xác nhận ngay khi nhận được tiền…',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (succeeded)
                    if (FaceIdApi.supported)
                      _FirstPurchaseEnrollment(
                        key: ValueKey(payment!.id),
                        paymentId: payment.id,
                        onMandatoryChanged: (requiredNow) {
                          if (!mounted ||
                              _mandatoryFaceIdPending == requiredNow) {
                            return;
                          }
                          setState(() => _mandatoryFaceIdPending = requiredNow);
                        },
                      )
                    else
                      const _SuccessfulCheckoutReturn(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dòng hiển thị nhãn trái – giá trị phải gọn gàng cho Chi tiết thanh toán.
class _SummaryPriceRow extends StatelessWidget {
  const _SummaryPriceRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              color: valueColor ?? palette.textPrimary,
              fontSize: 13.5,
              fontWeight: valueColor != null
                  ? FontWeight.w700
                  : FontWeight.w600,
              fontFeatures: MetaGymTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// Card Mã ưu đãi (Voucher) tinh gọn: chỉ nhập mã & bấm Áp dụng.
class _LuxuryPromoCodeCard extends StatelessWidget {
  const _LuxuryPromoCodeCard({
    required this.controller,
    required this.appliedVoucher,
    required this.message,
    required this.onApplyInput,
    required this.onSelectVoucher,
    this.availableVouchers = const [],
  });

  final TextEditingController controller;
  final _CheckoutVoucher? appliedVoucher;
  final String? message;
  final VoidCallback onApplyInput;
  final ValueChanged<LoyaltyRedemption?> onSelectVoucher;
  final List<LoyaltyRedemption> availableVouchers;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final hasVoucher = appliedVoucher != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: isLight ? palette.surfaceSolid : null,
        gradient: isLight
            ? null
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xD6362A23), Color(0xC826211D)],
              ),
        border: Border.all(
          color: hasVoucher
              ? (isLight
                    ? MetaGymTheme.brandOrange.withValues(alpha: 0.65)
                    : const Color(0x88FF8A5B))
              : palette.warmGlassBorder,
          width: 1.15,
        ),
        boxShadow: [
          BoxShadow(
            color: isLight ? const Color(0x140F172A) : const Color(0x4D000000),
            blurRadius: isLight ? 14 : 20,
            offset: Offset(0, isLight ? 4 : 10),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0x3DFF5E36), Color(0x22F5B041)],
                    ),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0x55FF5E36)),
                  ),
                  alignment: Alignment.center,
                  child: const MetaGymSvgIcon(
                    MetaGymIcons.premiumCrown,
                    size: 15,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mã ưu đãi',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Nhập mã giảm giá để áp dụng ưu đãi',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Thanh nhập mã liền mạch + nút Áp dụng nổi bật
            Container(
              height: 42,
              padding: const EdgeInsets.only(left: 11, right: 4),
              decoration: BoxDecoration(
                color: isLight
                    ? palette.surfaceRaised
                    : const Color(0xAA14161C),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isLight
                      ? palette.borderSolid
                      : const Color(0x45FFF6EA),
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  const MetaGymSvgIcon(
                    MetaGymIcons.paymentCouponVoucher,
                    size: 16,
                    fallbackIcon: Icons.confirmation_number_outlined,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      textCapitalization: TextCapitalization.characters,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Nhập mã ưu đãi...',
                        hintStyle: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0,
                        ),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onSubmitted: (_) => onApplyInput(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 34,
                    child: FilledButton(
                      onPressed: onApplyInput,
                      style: FilledButton.styleFrom(
                        backgroundColor: MetaGymTheme.brandOrange,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Áp dụng',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (availableVouchers.isNotEmpty) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final v in availableVouchers) ...[
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          avatar: const Icon(
                            Icons.confirmation_number_outlined,
                            size: 14,
                            color: MetaGymTheme.brandOrange,
                          ),
                          label: Text(
                            '${v.voucherCode} (-${formatMembershipMoney(v.discountAmount)})',
                            style: const TextStyle(
                              color: MetaGymTheme.textPrimary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: MetaGymTheme.tabularFigures,
                            ),
                          ),
                          backgroundColor: appliedVoucher?.code == v.voucherCode
                              ? MetaGymTheme.brandOrange.withValues(alpha: 0.25)
                              : const Color(0x24FFFFFF),
                          side: BorderSide(
                            color: appliedVoucher?.code == v.voucherCode
                                ? MetaGymTheme.brandOrange
                                : const Color(0x45FFF6EA),
                          ),
                          onPressed: () => onSelectVoucher(
                            appliedVoucher?.code == v.voucherCode ? null : v,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            if (message != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      message!,
                      style: TextStyle(
                        color: hasVoucher ? palette.success : palette.warning,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (hasVoucher)
                    GestureDetector(
                      onTap: () => onSelectVoucher(null),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          'Gỡ mã',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FirstPurchaseEnrollment extends StatefulWidget {
  const _FirstPurchaseEnrollment({
    required super.key,
    required this.paymentId,
    required this.onMandatoryChanged,
  });

  final String paymentId;
  final ValueChanged<bool> onMandatoryChanged;

  @override
  State<_FirstPurchaseEnrollment> createState() =>
      _FirstPurchaseEnrollmentState();
}

class _FirstPurchaseEnrollmentState extends State<_FirstPurchaseEnrollment> {
  bool _checking = true;
  bool _requiredEnrollment = false;
  bool _completed = false;
  bool _openingEnrollment = false;
  String? _checkError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onMandatoryChanged(true);
        unawaited(_checkEligibility());
      }
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _launchEnrollment() async {
    if (_openingEnrollment || _completed || !mounted) return;
    _openingEnrollment = true;
    try {
      final registered = await openFaceIdEnrollment(
        context,
        paymentId: widget.paymentId,
      );
      if (registered == true && mounted) {
        setState(() {
          _completed = true;
          _requiredEnrollment = false;
        });
        widget.onMandatoryChanged(false);
        if (!mounted) return;
        final router = GoRouter.maybeOf(context);
        if (router != null) {
          router.go(AppRoutes.memberHome);
        } else {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      }
    } finally {
      _openingEnrollment = false;
    }
  }

  Future<void> _checkEligibility() async {
    setState(() {
      _checking = true;
      _checkError = null;
    });
    try {
      final api = FaceIdApi(context.read<ApiClient>());
      final status = await api.status();
      final canEnroll =
          !status.enrolled &&
          !status.needsAdminUpdate &&
          (await api.canEnrollAfterPayment(widget.paymentId) ||
              status.canEnroll);
      if (!mounted) return;
      setState(() {
        _checking = false;
        _requiredEnrollment = canEnroll;
      });
      widget.onMandatoryChanged(canEnroll && !_completed);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _checkError =
            'Không kiểm tra được trạng thái khuôn mặt. Vui lòng thử lại.';
      });
      widget.onMandatoryChanged(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    if (_completed ||
        (!_checking && _checkError == null && !_requiredEnrollment)) {
      return const _SuccessfulCheckoutReturn();
    }
    if (_checking) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: MetaGymGlassCard(
          solid: false,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  value: MetaGymTheme.isFlutterTestEnvironment ? 0.72 : null,
                  strokeWidth: 2.2,
                  color: MetaGymTheme.brandOrange,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Đang kiểm tra trạng thái xác thực khuôn mặt…',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_checkError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MetaGymGlassCard(
              solid: false,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _checkError!,
                    style: TextStyle(
                      color: palette.error,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _checkEligibility,
                    style: FilledButton.styleFrom(
                      backgroundColor: MetaGymTheme.brandOrange,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text(
                      'Thử lại',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const _SuccessfulCheckoutReturn(),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: MetaGymGlassCard(
        solid: false,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.chipActiveBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: MetaGymTheme.brandOrange.withValues(alpha: 0.42),
                    ),
                  ),
                  child: const MetaGymSvgIcon(
                    MetaGymIcons.authFaceId,
                    size: 20,
                    fallbackIcon: Icons.face_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: MetaGymTheme.brandOrange.withValues(
                            alpha: 0.16,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'BẮT BUỘC · LẦN ĐẦU MUA GÓI',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Đăng ký nhận diện khuôn mặt',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Bạn cần hoàn tất đăng ký khuôn mặt ở lần mua gói đầu tiên để điểm danh tại phòng gym và kích hoạt đầy đủ tính năng hội viên.',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('checkout-mandatory-face-id-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrange,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _launchEnrollment,
              icon: const Icon(Icons.face_outlined, size: 19),
              label: const Text(
                'Đăng ký khuôn mặt',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuccessfulCheckoutReturn extends StatefulWidget {
  const _SuccessfulCheckoutReturn();

  @override
  State<_SuccessfulCheckoutReturn> createState() =>
      _SuccessfulCheckoutReturnState();
}

class _SuccessfulCheckoutReturnState extends State<_SuccessfulCheckoutReturn> {
  late final Timer _timer;
  int _secondsLeft = 10;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = (10 - timer.tick).clamp(0, 10);
      if (_secondsLeft != remaining) {
        setState(() => _secondsLeft = remaining);
      }
      if (remaining == 0) _returnToHome();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _returnToHome() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _timer.cancel();
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(AppRoutes.memberHome);
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _secondsLeft > 0
              ? 'Tự động về Trang chủ sau $_secondsLeft giây'
              : 'Đang về Trang chủ…',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: MetaGymTheme.paletteOf(context).textSecondary,
            fontSize: 13,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 8),
        MembershipPrimaryButton(
          key: const Key('checkout-go-home-btn'),
          label: 'Về trang chủ',
          icon: Icons.home_rounded,
          onPressed: _returnToHome,
        ),
      ],
    ),
  );
}

class _CheckoutStepper extends StatelessWidget {
  const _CheckoutStepper({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    const labels = ['Kiểm tra đơn', 'Thanh toán', 'Kết quả'];
    return Semantics(
      label: 'Bước $step trên 3',
      child: MetaGymGlassCard(
        solid: false,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            for (var index = 0; index < labels.length; index++) ...[
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: step == index + 1
                            ? MetaGymTheme.brandOrange
                            : step > index + 1
                            ? palette.success
                            : (isLight
                                  ? const Color(0xFFDCE4EE)
                                  : const Color(0x38FFFFFF)),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: step > index + 1
                          ? const Icon(
                              Icons.check_rounded,
                              size: 15,
                              color: Colors.white,
                            )
                          : Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: step == index + 1
                                    ? Colors.white
                                    : (isLight
                                          ? palette.textSecondary
                                          : Colors.white),
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${index + 1}. ${labels[index]}',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: TextStyle(
                        color: step == index + 1
                            ? palette.primaryText
                            : step > index + 1
                            ? palette.success
                            : palette.textSecondary,
                        fontSize: 11.5,
                        fontWeight: step == index + 1
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (index < labels.length - 1)
                Container(
                  width: 18,
                  height: 2,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: step > index + 1
                        ? palette.success
                        : (isLight
                              ? const Color(0xFFDCE4EE)
                              : const Color(0x33FFFFFF)),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CheckoutFintechTicket extends StatelessWidget {
  const _CheckoutFintechTicket({
    required this.data,
    required this.amount,
    required this.planName,
    required this.methodLabel,
    required this.statusLabel,
    required this.statusColor,
    required this.transactionCode,
    required this.transferContent,
    required this.onCopy,
    this.copiedFieldKey,
    this.vietQr = false,
    this.bankTransfer,
  });

  final String? data;
  final num? amount;
  final bool vietQr;
  final VietQrTransferInfo? bankTransfer;
  final String? planName;
  final String methodLabel;
  final String statusLabel;
  final Color statusColor;
  final String transactionCode;
  final String transferContent;
  final String? copiedFieldKey;
  final Future<void> Function(String value, String label) onCopy;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final payload = data;
    final hasQr = payload != null && payload.trim().isNotEmpty;

    final ticketTopColor = isLight
        ? Colors.white.withValues(alpha: 0.96)
        : const Color(0xEB221915);
    final ticketBottomColor = isLight
        ? const Color(0xFFFFFAF5)
        : const Color(0xF0171210);
    final ticketBorderColor = isLight
        ? palette.borderSolid
        : const Color(0x3DFFE9D6);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ticketTopColor, ticketBottomColor],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: ticketBorderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isLight ? 0.08 : 0.42),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. DẢI THƯƠNG HIỆU KIỂU MOMO / VNPAY
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: isLight
                      ? const [Color(0xFFFFF1E6), Color(0xFFFFF8F2)]
                      : const [Color(0x33FF6B35), Color(0x10FF6B35)],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: isLight
                        ? const Color(0xFFF2DFD2)
                        : const Color(0x26FFE6D4),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFFF8A4C), MetaGymTheme.brandOrange],
                      ),
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: [
                        BoxShadow(
                          color: MetaGymTheme.brandOrange.withValues(
                            alpha: 0.35,
                          ),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      size: 17,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'META GYM PAY',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                        Text(
                          vietQr
                              ? 'VietQR 24/7 · Tự động kích hoạt khi nhận tiền'
                              : 'ZaloPay Sandbox · Duyệt tự động',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  MembershipStatusPill(label: statusLabel, color: statusColor),
                ],
              ),
            ),

            // 2. NỬA TRÊN: HERO AMOUNT + KHUNG QR 4 GÓC ĐỊNH VỊ
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Column(
                children: [
                  Text(
                    'Tổng thanh toán',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (amount != null) ...[
                    const SizedBox(height: 3),
                    Builder(
                      builder: (context) {
                        final colors = MetaGymColors.of(context);
                        final copied = copiedFieldKey == 'số tiền';
                        return Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              formatMembershipMoney(amount!),
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 30,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.6,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                            Semantics(
                              liveRegion: copied,
                              button: true,
                              label: copied
                                  ? 'Đã chép số tiền'
                                  : 'Sao chép số tiền',
                              child: InkWell(
                                key: const Key('copy-amount-btn'),
                                onTap: () => onCopy(
                                  amount!.toInt().toString(),
                                  'số tiền',
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.metricPanelBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: copied
                                          ? colors.success
                                          : palette.metricPanelBorder,
                                    ),
                                  ),
                                  child: copied
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.check_rounded,
                                              size: 13,
                                              color: colors.success,
                                            ),
                                            const SizedBox(width: 3),
                                            Text(
                                              'Đã chép',
                                              maxLines: 1,
                                              softWrap: false,
                                              style: TextStyle(
                                                color: colors.success,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        )
                                      : Icon(
                                          Icons.content_copy_rounded,
                                          size: 13,
                                          color: palette.primaryText,
                                        ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (hasQr)
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 196,
                          height: 196,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                MetaGymTheme.brandOrange.withValues(
                                  alpha: isLight ? 0.14 : 0.20,
                                ),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                        CustomPaint(
                          painter: _QrCornerBracketsPainter(
                            color: MetaGymTheme.brandOrange,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(9),
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isLight ? 0.10 : 0.34,
                                    ),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: QrImageView(
                                  data: payload,
                                  size: 146,
                                  padding: const EdgeInsets.all(10),
                                  backgroundColor: Colors.white,
                                  semanticsLabel: 'Mã QR thanh toán',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: palette.metricPanelBg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.metricPanelBorder),
                      ),
                      child: Icon(
                        Icons.qr_code_2_rounded,
                        size: 38,
                        color: palette.textSecondary,
                      ),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.qr_code_scanner_rounded,
                        size: 15,
                        color: palette.primaryText,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          hasQr
                              ? (vietQr
                                    ? 'Quét mã VietQR hoặc chọn ngân hàng bên dưới'
                                    : 'Mã QR ZaloPay Sandbox')
                              : 'Chưa có mã QR',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 3. ĐƯỜNG CẮT BIÊN LAI (TICKET NOTCH + NÉT ĐỨT)
            _TicketNotchDivider(
              notchColor: isLight ? palette.canvas : const Color(0xFF120E0C),
              dashColor: isLight
                  ? const Color(0xFFE3D7CC)
                  : const Color(0x38FFE8D4),
            ),

            // 4. NỬA DƯỚI: CHI TIẾT ĐƠN HÀNG & NỘI DUNG CHUYỂN KHOẢN
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'CHI TIẾT CHUYỂN KHOẢN',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _TicketDetailRow(
                    label: 'Người nhận',
                    value: bankTransfer?.accountName.isNotEmpty == true
                        ? bankTransfer!.accountName
                        : 'META GYM FITNESS',
                  ),
                  if (bankTransfer?.bankName.isNotEmpty == true)
                    _TicketDetailRow(
                      label: 'Ngân hàng',
                      value: bankTransfer!.bankName,
                    ),
                  if (bankTransfer?.accountNumber.isNotEmpty == true)
                    _TicketDetailRow(
                      label: 'Số tài khoản',
                      value: bankTransfer!.accountNumber,
                      copyKey: const Key('copy-bank-account-btn'),
                      copied: copiedFieldKey == 'số tài khoản',
                      onCopy: () =>
                          onCopy(bankTransfer!.accountNumber, 'số tài khoản'),
                    ),
                  if (planName case final name?)
                    _TicketDetailRow(label: 'Gói tập', value: name),
                  _TicketDetailRow(label: 'Phương thức', value: methodLabel),
                  _TicketDetailRow(
                    label: 'Mã giao dịch',
                    value: transactionCode,
                    copyKey: const Key('copy-ticket-tx-code-btn'),
                    copied: copiedFieldKey == 'mã giao dịch',
                    onCopy: () => onCopy(transactionCode, 'mã giao dịch'),
                  ),
                  _TicketDetailRow(
                    label: 'Nội dung chuyển khoản',
                    value: transferContent,
                    copyKey: const Key('copy-transfer-code-btn'),
                    copied: copiedFieldKey == 'nội dung chuyển khoản',
                    onCopy: () =>
                        onCopy(transferContent, 'nội dung chuyển khoản'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.verified_user_rounded,
                          size: 15,
                          color: MetaGymTheme.progressGreen,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Nhập chính xác nội dung chuyển khoản và số tiền để hệ thống tự động kích hoạt gói tập ngay.',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TicketDetailRow extends StatelessWidget {
  const _TicketDetailRow({
    required this.label,
    required this.value,
    this.onCopy,
    this.copied = false,
    this.copyKey,
  });

  final String label;
  final String value;
  final VoidCallback? onCopy;
  final bool copied;
  final Key? copyKey;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final colors = MetaGymColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            flex: 2,
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
                if (onCopy != null)
                  Semantics(
                    liveRegion: copied,
                    button: true,
                    label: copied ? 'Đã chép $label' : 'Sao chép $label',
                    child: InkWell(
                      key: copyKey,
                      onTap: onCopy,
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.metricPanelBg,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: copied
                                ? colors.success
                                : palette.metricPanelBorder,
                          ),
                        ),
                        child: copied
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.check_rounded,
                                    size: 13,
                                    color: colors.success,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Đã chép',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      color: colors.success,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              )
                            : Icon(
                                Icons.content_copy_rounded,
                                size: 13,
                                color: palette.primaryText,
                              ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TicketNotchDivider extends StatelessWidget {
  const _TicketNotchDivider({
    required this.notchColor,
    required this.dashColor,
  });

  final Color notchColor;
  final Color dashColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: CustomPaint(
        painter: _TicketNotchPainter(
          notchColor: notchColor,
          dashColor: dashColor,
        ),
        size: const Size(double.infinity, 22),
      ),
    );
  }
}

class _TicketNotchPainter extends CustomPainter {
  const _TicketNotchPainter({
    required this.notchColor,
    required this.dashColor,
  });

  final Color notchColor;
  final Color dashColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const notchRadius = 10.0;

    final notchPaint = Paint()..color = notchColor;
    canvas.drawCircle(Offset(0, cy), notchRadius, notchPaint);
    canvas.drawCircle(Offset(size.width, cy), notchRadius, notchPaint);

    final dashPaint = Paint()
      ..color = dashColor
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    const dashWidth = 6.0;
    const dashSpace = 5.0;
    double startX = notchRadius + 8;
    final endX = size.width - notchRadius - 8;
    while (startX < endX) {
      final nextX = (startX + dashWidth).clamp(startX, endX);
      canvas.drawLine(Offset(startX, cy), Offset(nextX, cy), dashPaint);
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _TicketNotchPainter oldDelegate) =>
      oldDelegate.notchColor != notchColor ||
      oldDelegate.dashColor != dashColor;
}

class _QrCornerBracketsPainter extends CustomPainter {
  const _QrCornerBracketsPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    const len = 22.0;
    const r = 16.0;
    final w = size.width;
    final h = size.height;

    // Top-left
    final tl = Path()
      ..moveTo(0, len)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(len, 0);
    canvas.drawPath(tl, paint);

    // Top-right
    final tr = Path()
      ..moveTo(w - len, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, len);
    canvas.drawPath(tr, paint);

    // Bottom-right
    final br = Path()
      ..moveTo(w, h - len)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(w - len, h);
    canvas.drawPath(br, paint);

    // Bottom-left
    final bl = Path()
      ..moveTo(len, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, h - len);
    canvas.drawPath(bl, paint);
  }

  @override
  bool shouldRepaint(covariant _QrCornerBracketsPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _CheckoutOutcomeHero extends StatelessWidget {
  const _CheckoutOutcomeHero({required this.payment});

  final Payment payment;

  @override
  Widget build(BuildContext context) {
    final isSuccess = payment.status == 'SUCCESS';
    final isCancelled = payment.status == 'CANCELLED';
    final isLight = MetaGymTheme.isLightPalette(context);
    final color = membershipStatusColor(payment.status);
    final badgeGradient = isSuccess
        ? const [Color(0xFF34D399), Color(0xFF16A34A)]
        : [
            color.withValues(alpha: 0.92),
            color,
          ];
    return MetaGymHeroGlassCard(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
      child: Column(
        children: [
          Container(
            width: 74,
            height: 74,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: isLight ? 0.12 : 0.14),
              border: Border.all(
                color: color.withValues(alpha: isLight ? 0.30 : 0.38),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: isLight ? 0.18 : 0.26),
                  blurRadius: 22,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: badgeGradient,
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.35),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.40),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: isSuccess
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CustomPaint(
                        painter: _CenteredCheckmarkPainter(),
                      ),
                    )
                  : Icon(
                      isCancelled
                          ? Icons.close_rounded
                          : Icons.priority_high_rounded,
                      size: 26,
                      color: Colors.white,
                    ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            isSuccess
                ? 'Thanh toán thành công'
                : isCancelled
                ? 'Giao dịch đã đóng'
                : 'Thanh toán không thành công',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isSuccess
                ? 'Gói tập hội viên đã được ghi nhận vào tài khoản của bạn.'
                : 'Trạng thái giao dịch hiện tại: ${payment.statusLabel}.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: MetaGymTheme.paletteOf(context).textWarmMuted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _CenteredCheckmarkPainter extends CustomPainter {
  const _CenteredCheckmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.41, size.height * 0.75)
      ..lineTo(size.width * 0.83, size.height * 0.27);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CenteredCheckmarkPainter oldDelegate) => false;
}
