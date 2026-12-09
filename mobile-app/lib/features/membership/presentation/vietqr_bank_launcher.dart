import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';

class VietQrBankOption {
  const VietQrBankOption({
    required this.appId,
    required this.code,
    required this.name,
    required this.shortLabel,
    required this.accentColor,
  });

  final String appId;
  final String code;
  final String name;
  final String shortLabel;
  final Color accentColor;
}

const List<VietQrBankOption> kVietQrPopularBanks = [
  VietQrBankOption(
    appId: 'mb',
    code: 'MB',
    name: 'MB Bank',
    shortLabel: 'MB',
    accentColor: Color(0xFF141ED2),
  ),
  VietQrBankOption(
    appId: 'vcb',
    code: 'VCB',
    name: 'Vietcombank',
    shortLabel: 'VCB',
    accentColor: Color(0xFF007B40),
  ),
  VietQrBankOption(
    appId: 'tcb',
    code: 'TCB',
    name: 'Techcombank',
    shortLabel: 'TCB',
    accentColor: Color(0xFFE31837),
  ),
  VietQrBankOption(
    appId: 'bidv',
    code: 'BIDV',
    name: 'BIDV',
    shortLabel: 'BIDV',
    accentColor: Color(0xFF005BAA),
  ),
  VietQrBankOption(
    appId: 'acb',
    code: 'ACB',
    name: 'ACB',
    shortLabel: 'ACB',
    accentColor: Color(0xFF0066CC),
  ),
  VietQrBankOption(
    appId: 'tpb',
    code: 'TPB',
    name: 'TPBank',
    shortLabel: 'TPB',
    accentColor: Color(0xFF7B2CBF),
  ),
  VietQrBankOption(
    appId: 'vpb',
    code: 'VPB',
    name: 'VPBank',
    shortLabel: 'VPB',
    accentColor: Color(0xFF009B4D),
  ),
  VietQrBankOption(
    appId: 'icb',
    code: 'ICB',
    name: 'VietinBank',
    shortLabel: 'ICB',
    accentColor: Color(0xFF005596),
  ),
  VietQrBankOption(
    appId: 'vba',
    code: 'VBA',
    name: 'Agribank',
    shortLabel: 'VBA',
    accentColor: Color(0xFFAE1C3F),
  ),
  VietQrBankOption(
    appId: 'stb',
    code: 'STB',
    name: 'Sacombank',
    shortLabel: 'STB',
    accentColor: Color(0xFF0065B3),
  ),
  VietQrBankOption(
    appId: 'vib',
    code: 'VIB',
    name: 'VIB',
    shortLabel: 'VIB',
    accentColor: Color(0xFFF37021),
  ),
  VietQrBankOption(
    appId: 'momo',
    code: 'MOMO',
    name: 'MoMo',
    shortLabel: 'MoMo',
    accentColor: Color(0xFFA50064),
  ),
];

/// Builds an official VietQR universal deeplink URI to launch the selected Vietnamese banking app.
Uri buildVietQrBankDeeplinkUri({
  required VietQrBankOption bank,
  VietQrTransferInfo? transfer,
  num? amount,
  String? transferContent,
}) {
  final params = <String, String>{'app': bank.appId};
  final account = transfer?.accountNumber.trim() ?? '';
  final bankTarget = (transfer?.bankCode.trim().isNotEmpty == true)
      ? transfer!.bankCode.trim().toLowerCase()
      : (transfer?.bankBin.trim() ?? '');
  if (account.isNotEmpty && bankTarget.isNotEmpty) {
    params['ba'] = '$account@$bankTarget';
  }
  final normalizedAmount = amount != null && amount > 0 ? amount.round() : null;
  if (normalizedAmount != null) {
    params['am'] = normalizedAmount.toString();
  }
  final memo = (transfer?.transferContent.trim().isNotEmpty == true)
      ? transfer!.transferContent.trim()
      : (transferContent?.trim() ?? '');
  if (memo.isNotEmpty) {
    params['tn'] = memo;
  }
  final accountName = transfer?.accountName.trim() ?? '';
  if (accountName.isNotEmpty) {
    params['bn'] = accountName;
  }
  return Uri.https('dl.vietqr.io', '/pay', params);
}

class VietQrBankLauncherCard extends StatefulWidget {
  const VietQrBankLauncherCard({
    required this.onSelectBank,
    this.mock = false,
    super.key,
  });

  final Future<void> Function(VietQrBankOption bank) onSelectBank;
  final bool mock;

  @override
  State<VietQrBankLauncherCard> createState() => _VietQrBankLauncherCardState();
}

class _VietQrBankLauncherCardState extends State<VietQrBankLauncherCard> {
  static const int _collapsedCount = 8;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final visibleBanks = _expanded
        ? kVietQrPopularBanks
        : kVietQrPopularBanks.take(_collapsedCount).toList(growable: false);
    final remaining = kVietQrPopularBanks.length - _collapsedCount;

    return MetaGymGlassCard(
      key: const Key('vietqr-bank-launcher-card'),
      solid: false,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: MetaGymTheme.brandOrange.withValues(
                    alpha: isLight ? 0.12 : 0.18,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.35),
                  ),
                ),
                child: const Icon(
                  Icons.account_balance_rounded,
                  size: 16,
                  color: MetaGymTheme.brandOrange,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mở nhanh app ngân hàng',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      widget.mock
                          ? 'Chọn ngân hàng để mở nhanh (tự chép nội dung CK)'
                          : 'Bấm ngân hàng để chuyển khoản ngay không cần nhập tay',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 8.0;
              final columns = constraints.maxWidth < 310 ? 3 : 4;
              final itemWidth =
                  (constraints.maxWidth - (spacing * (columns - 1))) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final bank in visibleBanks)
                    SizedBox(
                      width: itemWidth,
                      child: _BankAppTile(
                        bank: bank,
                        onTap: () => widget.onSelectBank(bank),
                      ),
                    ),
                ],
              );
            },
          ),
          if (remaining > 0) ...[
            const SizedBox(height: 10),
            Center(
              child: TextButton.icon(
                key: const Key('vietqr-bank-toggle-more'),
                onPressed: () => setState(() => _expanded = !_expanded),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  foregroundColor: palette.primaryText,
                ),
                icon: Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                ),
                label: Text(
                  _expanded ? 'Thu gọn' : 'Xem thêm $remaining ngân hàng',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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

class _BankAppTile extends StatelessWidget {
  const _BankAppTile({required this.bank, required this.onTap});

  final VietQrBankOption bank;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('vietqr-bank-${bank.appId}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: isLight
                ? palette.surfaceSolid
                : palette.metricPanelBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isLight
                  ? palette.borderSolid
                  : palette.metricPanelBorder,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bank.accentColor.withValues(
                    alpha: isLight ? 0.12 : 0.22,
                  ),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: bank.accentColor.withValues(
                      alpha: isLight ? 0.35 : 0.55,
                    ),
                  ),
                ),
                child: Text(
                  bank.shortLabel,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(
                    color: isLight ? bank.accentColor : Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                bank.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
