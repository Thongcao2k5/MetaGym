import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/membership/data/payment_history_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_ui.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';

class PaymentDetailPage extends StatefulWidget {
  const PaymentDetailPage({
    required this.paymentId,
    required this.service,
    super.key,
  });

  final String paymentId;
  final PaymentHistoryService service;

  @override
  State<PaymentDetailPage> createState() => _PaymentDetailPageState();
}

class _PaymentDetailPageState extends State<PaymentDetailPage> {
  Payment? _payment;
  String? _error;
  bool _copiedCode = false;
  Timer? _copyResetTimer;
  int _copySeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _copyResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _payment = null;
      _error = null;
    });
    try {
      final payment = await widget.service.getPayment(widget.paymentId);
      if (mounted) setState(() => _payment = payment);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không thể tải chi tiết giao dịch.');
    }
  }

  Future<void> _copyCode(String code) async {
    final seq = ++_copySeq;
    _copyResetTimer?.cancel();
    try {
      await Clipboard.setData(ClipboardData(text: code));
    } catch (_) {
      return;
    }
    if (!mounted || seq != _copySeq) return;
    setState(() => _copiedCode = true);
    _copyResetTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || seq != _copySeq) return;
      setState(() => _copiedCode = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final payment = _payment;
    return Scaffold(
      backgroundColor: MetaGymTheme.paletteOf(context).canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MetaGymBackground(),
          SafeArea(
            child: Column(
              children: [
                MembershipTopBar(
                  title: 'Chi tiết giao dịch',
                  actions: [
                    MetaGymCircleIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'Tải lại',
                      onTap: _load,
                    ),
                  ],
                ),
                Expanded(
                  child: payment == null && _error == null
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: MetaGymTheme.brandOrange,
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                          children: [
                            if (_error != null)
                              MembershipErrorCard(
                                message: _error!,
                                onRetry: _load,
                              ),
                            if (payment != null) ...[
                              MetaGymHeroGlassCard(
                                margin: const EdgeInsets.only(bottom: 16),
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        MembershipStatusPill(
                                          label: payment.statusLabel,
                                          color: membershipStatusColor(
                                            payment.status,
                                          ),
                                        ),
                                        if (payment.method != null)
                                          Text(
                                            formatPaymentMethodLabel(
                                              payment.method!,
                                            ),
                                            style: TextStyle(
                                              color: MetaGymTheme.paletteOf(
                                                context,
                                              ).reflection,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    if (payment.amount != null)
                                      Text(
                                        formatMembershipMoney(payment.amount!),
                                        style: TextStyle(
                                          color: MetaGymTheme.paletteOf(
                                            context,
                                          ).textPrimary,
                                          fontSize: 30,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.4,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    const SizedBox(height: 4),
                                    Text(
                                      payment.planName ?? 'Không có tên gói',
                                      style: TextStyle(
                                        color: MetaGymTheme.paletteOf(
                                          context,
                                        ).textWarmMuted,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              MetaGymGlassCard(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _DetailRow(
                                      label: 'Trạng thái',
                                      value: payment.statusLabel,
                                    ),
                                    _DetailRow(
                                      label: 'Gói tập',
                                      value:
                                          payment.planName ??
                                          'Không có tên gói',
                                    ),
                                    if (payment.amount != null)
                                      _DetailRow(
                                        label: 'Số tiền',
                                        value: formatMembershipMoney(
                                          payment.amount!,
                                        ),
                                      ),
                                    if (payment.method != null)
                                      _DetailRow(
                                        label: 'Phương thức',
                                        value: formatPaymentMethodLabel(
                                          payment.method!,
                                        ),
                                      ),
                                    if (payment.transactionCode != null)
                                      _DetailRow(
                                        label: 'Mã giao dịch',
                                        value: payment.transactionCode!,
                                        copied: _copiedCode,
                                        copyKey: const Key(
                                          'payment-detail-copy-code-btn',
                                        ),
                                        onCopy: () =>
                                            _copyCode(payment.transactionCode!),
                                      ),
                                    if (payment.createdAt != null)
                                      _DetailRow(
                                        label: 'Ngày tạo',
                                        value: formatMembershipDateTime(
                                          payment.createdAt!,
                                        ),
                                      ),
                                    if (payment.confirmedAt != null)
                                      _DetailRow(
                                        label: 'Ngày xác nhận',
                                        value: formatMembershipDateTime(
                                          payment.confirmedAt!,
                                        ),
                                      ),
                                    if (payment.qrPayload != null)
                                      _DetailRow(
                                        label: 'Dữ liệu QR mô phỏng',
                                        value: payment.qrPayload!,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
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

class _DetailRow extends StatelessWidget {
  const _DetailRow({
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
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  label,
                  style: TextStyle(color: palette.textSecondary, fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: SelectableText(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (onCopy != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Semantics(
                liveRegion: copied,
                button: true,
                label: copied ? 'Đã chép $label' : 'Sao chép $label',
                child: OutlinedButton.icon(
                  key: copyKey,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    foregroundColor: copied
                        ? colors.success
                        : palette.textPrimary,
                    backgroundColor: palette.metricPanelBg,
                    side: BorderSide(
                      color: copied
                          ? colors.success
                          : palette.metricPanelBorder,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: onCopy,
                  icon: copied
                      ? Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: colors.success,
                        )
                      : MetaGymSvgIcon(
                          MetaGymIcons.commonCopy,
                          size: 16,
                          fallbackIcon: Icons.copy_rounded,
                        ),
                  label: Text(
                    copied ? 'Đã chép' : 'Sao chép',
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
