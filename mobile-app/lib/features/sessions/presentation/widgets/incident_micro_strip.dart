import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';

enum IncidentMicroTone { neutral, info, amber, danger, green }

/// Dải thông tin 1 dòng + tùy chọn mở rộng `Xem quy định`, đồng bộ Warm Smoked
/// Liquid Glass (Dark) & Daylight Studio (Light).
class IncidentMicroStrip extends StatefulWidget {
  const IncidentMicroStrip({
    required this.icon,
    required this.text,
    this.tone = IncidentMicroTone.neutral,
    this.ruleTitle = 'Xem quy định',
    this.ruleBody,
    this.margin = EdgeInsets.zero,
    super.key,
  });

  final IconData icon;
  final String text;
  final IncidentMicroTone tone;
  final String ruleTitle;
  final String? ruleBody;
  final EdgeInsetsGeometry margin;

  @override
  State<IncidentMicroStrip> createState() => _IncidentMicroStripState();
}

class _IncidentMicroStripState extends State<IncidentMicroStrip> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final (fg, bg, border) = switch (widget.tone) {
      IncidentMicroTone.info =>
        isLight
            ? (
                colors.info,
                colors.info.withValues(alpha: 0.10),
                colors.info.withValues(alpha: 0.34),
              )
            : (
                const Color(0xFFB6D8F8),
                const Color(0xB8182838),
                const Color(0x993E6F9E),
              ),
      IncidentMicroTone.amber =>
        isLight
            ? (
                colors.warning,
                colors.warning.withValues(alpha: 0.11),
                colors.warning.withValues(alpha: 0.36),
              )
            : (
                const Color(0xFFFFCF86),
                const Color(0xC23B2B1B),
                const Color(0xA699672E),
              ),
      IncidentMicroTone.danger =>
        isLight
            ? (
                colors.error,
                colors.error.withValues(alpha: 0.10),
                colors.error.withValues(alpha: 0.36),
              )
            : (
                const Color(0xFFFFB2B6),
                const Color(0xC2361B20),
                const Color(0xA68A3842),
              ),
      IncidentMicroTone.green =>
        isLight
            ? (
                colors.success,
                colors.success.withValues(alpha: 0.10),
                colors.success.withValues(alpha: 0.36),
              )
            : (
                const Color(0xFF7BEAB0),
                const Color(0xB8163326),
                const Color(0x99287853),
              ),
      IncidentMicroTone.neutral =>
        isLight
            ? (palette.textWarmMuted, palette.metricPanelBg, palette.borderSolid)
            : (
                palette.textWarmMuted,
                palette.metricPanelBg,
                palette.metricPanelBorder,
              ),
    };

    final rule = widget.ruleBody?.trim();
    final hasRule = rule != null && rule.isNotEmpty;
    final linkColor = isLight ? colors.info : const Color(0xFF9ACBF5);

    return Padding(
      padding: widget.margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: border, width: 1),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(widget.icon, size: 15, color: fg),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.text,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasRule) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.ruleTitle,
                        style: TextStyle(
                          color: linkColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.chevron_right_rounded,
                        size: 16,
                        color: linkColor,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: Text(
                  rule,
                  style: TextStyle(
                    color: palette.textWarmMuted,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Thẻ đồng bộ hoàn toàn với `MetaGymGlassCard` (Warm Smoked Liquid Glass trên Dark,
/// Daylight Studio trắng sắc nét trên Light). Hỗ trợ tông ngữ nghĩa (`amber`, `info`, `danger`, `green`).
class IncidentGraphiteCard extends StatelessWidget {
  const IncidentGraphiteCard({
    required this.child,
    this.padding = const EdgeInsets.all(15),
    this.margin = const EdgeInsets.only(bottom: 11),
    this.tone = IncidentMicroTone.neutral,
    this.highlight = false,
    this.raised = false,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final IncidentMicroTone tone;
  final bool highlight;
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);

    if (tone == IncidentMicroTone.neutral && !raised) {
      return MetaGymGlassCard(
        solid: false,
        margin: margin,
        padding: padding,
        borderColor: highlight
            ? MetaGymTheme.brandOrange.withValues(alpha: isLight ? 0.58 : 0.65)
            : null,
        child: child,
      );
    }

    if (tone == IncidentMicroTone.neutral && raised) {
      return Padding(
        padding: margin,
        child: MetaGymMetricPanel(padding: padding, child: child),
      );
    }

    final (bg, border) = switch (tone) {
      IncidentMicroTone.amber =>
        isLight
            ? (
                Color.alphaBlend(
                  colors.warning.withValues(alpha: 0.08),
                  palette.surfaceSolid,
                ),
                colors.warning.withValues(alpha: 0.42),
              )
            : (const Color(0xCC3B2B1C), const Color(0xA69D6B32)),
      IncidentMicroTone.info =>
        isLight
            ? (
                Color.alphaBlend(
                  colors.info.withValues(alpha: 0.08),
                  palette.surfaceSolid,
                ),
                colors.info.withValues(alpha: 0.40),
              )
            : (const Color(0xC41C2B3B), const Color(0x9E4878A8)),
      IncidentMicroTone.danger =>
        isLight
            ? (
                Color.alphaBlend(
                  colors.error.withValues(alpha: 0.08),
                  palette.surfaceSolid,
                ),
                colors.error.withValues(alpha: 0.42),
              )
            : (const Color(0xCC361D22), const Color(0xA68F3C46)),
      IncidentMicroTone.green =>
        isLight
            ? (
                Color.alphaBlend(
                  colors.success.withValues(alpha: 0.08),
                  palette.surfaceSolid,
                ),
                colors.success.withValues(alpha: 0.40),
              )
            : (const Color(0xC41A3327), const Color(0x9E2E805A)),
      IncidentMicroTone.neutral => (palette.surfaceSolid, palette.borderSolid),
    };

    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
        border: Border.all(color: border, width: 1.05),
        boxShadow: isLight
            ? const [
                BoxShadow(
                  color: Color(0x0F0F172A),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

/// Thanh tiêu đề dùng đúng `MetaGymCircleIconButton` & kiểu chữ chuẩn app Meta Gym.
class IncidentHeaderBar extends StatelessWidget {
  const IncidentHeaderBar({
    required this.title,
    this.subtitle,
    this.onBack,
    this.trailing,
    super.key,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
      child: Row(
        children: [
          MetaGymCircleIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Quay lại',
            onTap: onBack ?? () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    height: 1.2,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textWarmMuted,
                      fontSize: 11.5,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 6), trailing!],
        ],
      ),
    );
  }
}

/// Hộp thoại xác nhận hoàn thành ca dạy đồng bộ Overlay Glass của `coach_booking_page.dart`
/// / `coach_sessions_page.dart`, nêu rõ `-1 lượt` và KHÔNG có form báo cáo buổi tập.
Future<bool?> showCoachConfirmCompleteDialog(
  BuildContext context, {
  required String title,
  required String dateTimeLabel,
}) {
  final palette = MetaGymTheme.paletteOf(context);
  final isLight = MetaGymTheme.isLightPalette(context);
  final bg = isLight ? palette.surfaceSolid : const Color(0xF0241F1B);
  final border = isLight ? palette.borderSolid : const Color(0xA3A79D92);

  return showDialog<bool>(
    context: context,
    barrierColor: MetaGymTheme.scrim,
    builder: (dialogCtx) => Dialog(
      backgroundColor: bg,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
        side: BorderSide(color: border, width: 1.1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Xác nhận hoàn thành buổi tập?',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 17.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '$title · $dateTimeLabel',
              style: TextStyle(
                color: palette.textWarmMuted,
                fontSize: 13,
                height: 1.4,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
            const SizedBox(height: 12),
            const IncidentMicroStrip(
              icon: Icons.account_balance_wallet_outlined,
              tone: IncidentMicroTone.amber,
              text:
                  '-1 lượt và gửi thông báo cho Hội viên. Không cần nhập báo cáo buổi tập.',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.textPrimary,
                        backgroundColor: palette.metricPanelBg,
                        side: BorderSide(color: palette.metricPanelBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            MetaGymTheme.radiusInput,
                          ),
                        ),
                      ),
                      onPressed: () => Navigator.of(dialogCtx).pop(false),
                      child: const Text(
                        'Hủy',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton(
                      key: const Key('confirm-complete-submit-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: MetaGymTheme.brandOrangeAccessible,
                        foregroundColor: MetaGymTheme.onPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            MetaGymTheme.radiusInput,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => Navigator.of(dialogCtx).pop(true),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Xác nhận (−1 lượt)',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
