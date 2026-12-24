import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_models.dart';

/// Thanh 3 trạng thái tách biệt (`Buổi tập | Phản ánh | Lượt`), đồng bộ Warm Smoked
/// Liquid Glass (Dark) & Daylight Studio (Light) cùng các màn `Lịch Coach` / `Lịch dạy`.
class SessionStatusTrio extends StatelessWidget {
  const SessionStatusTrio({
    required this.sessionStatus,
    required this.incidentStatus,
    required this.creditStatus,
    this.cancelReason = SessionCancelReason.none,
    this.settlementType = IncidentSettlementType.none,
    super.key,
  });

  final SessionStatus sessionStatus;
  final IncidentStatus incidentStatus;
  final CreditStatus creditStatus;
  final SessionCancelReason cancelReason;
  final IncidentSettlementType settlementType;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final dividerColor = isLight
        ? palette.borderSolid
        : const Color(0x33FFF5E9);

    final cancelLabel = cancelReason.label;
    final showCancelSub =
        sessionStatus == SessionStatus.cancelled && cancelLabel != null;
    final showSelfAgreed =
        incidentStatus == IncidentStatus.resolved &&
        settlementType == IncidentSettlementType.selfAgreed;

    return Semantics(
      label:
          'Buổi tập: ${sessionStatus.label}. Phản ánh: ${incidentStatus.label}. Lượt: ${creditStatus.label}.',
      child: MetaGymGlassCard(
        key: const Key('session-status-trio'),
        solid: false,
        borderRadius: BorderRadius.circular(18),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _StatusColumn(
                  caption: 'Buổi tập',
                  pillLabel: sessionStatus.label,
                  tone: sessionStatus.tone,
                  subLabel: showCancelSub ? cancelLabel : null,
                  subTone: IncidentBadgeTone.danger,
                  dividerColor: dividerColor,
                  showDivider: true,
                ),
              ),
              Expanded(
                child: _StatusColumn(
                  caption: 'Phản ánh',
                  pillLabel: incidentStatus.label,
                  tone: incidentStatus.tone,
                  subLabel: showSelfAgreed ? 'Hai bên tự thỏa thuận' : null,
                  subTone: IncidentBadgeTone.green,
                  dividerColor: dividerColor,
                  showDivider: true,
                ),
              ),
              Expanded(
                child: _StatusColumn(
                  caption: 'Lượt',
                  pillLabel: creditStatus.label,
                  tone: creditStatus.tone,
                  dividerColor: dividerColor,
                  showDivider: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum IncidentBadgeTone { neutral, green, amber, coral, danger, info }

/// Nhãn trạng thái đồng bộ màu với `CoachingPill` (Dark + Light, tương phản >= 4.5:1).
class IncidentStatusBadge extends StatelessWidget {
  const IncidentStatusBadge({
    required this.label,
    required this.tone,
    this.icon,
    this.compact = false,
    this.centered = false,
    super.key,
  });

  final String label;
  final IncidentBadgeTone tone;
  final IconData? icon;
  final bool compact;
  final bool centered;

  factory IncidentStatusBadge.fromPillTone({
    required String label,
    required CoachingPillTone pillTone,
    IconData? icon,
    bool compact = false,
    bool centered = false,
    Key? key,
  }) => IncidentStatusBadge(
    key: key,
    label: label,
    tone: switch (pillTone) {
      CoachingPillTone.green => IncidentBadgeTone.green,
      CoachingPillTone.amber => IncidentBadgeTone.amber,
      CoachingPillTone.coral => IncidentBadgeTone.coral,
      CoachingPillTone.info => IncidentBadgeTone.info,
      CoachingPillTone.neutral => IncidentBadgeTone.neutral,
    },
    icon: icon,
    compact: compact,
    centered: centered,
  );

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final (fg, bg, border) = switch (tone) {
      IncidentBadgeTone.green =>
        isLight
            ? (
                colors.success,
                colors.success.withValues(alpha: 0.14),
                colors.success.withValues(alpha: 0.36),
              )
            : (
                const Color(0xFF59E59A),
                const Color(0xFF173B2C),
                const Color(0xFF216F4B),
              ),
      IncidentBadgeTone.amber =>
        isLight
            ? (
                colors.warning,
                colors.warning.withValues(alpha: 0.14),
                colors.warning.withValues(alpha: 0.36),
              )
            : (
                const Color(0xFFFFC573),
                const Color(0xFF45311D),
                const Color(0xFF815423),
              ),
      IncidentBadgeTone.danger =>
        isLight
            ? (
                colors.error,
                colors.error.withValues(alpha: 0.12),
                colors.error.withValues(alpha: 0.36),
              )
            : (
                const Color(0xFFFF9A94),
                const Color(0xFF3E1C21),
                const Color(0xFF8A343E),
              ),
      IncidentBadgeTone.info =>
        isLight
            ? (
                colors.info,
                colors.info.withValues(alpha: 0.14),
                colors.info.withValues(alpha: 0.36),
              )
            : (
                const Color(0xFF9ACBF5),
                const Color(0xFF14283B),
                const Color(0xFF2D5D8A),
              ),
      IncidentBadgeTone.coral =>
        isLight
            ? (
                colors.primaryText,
                MetaGymTheme.brandOrange.withValues(alpha: 0.14),
                MetaGymTheme.brandOrange.withValues(alpha: 0.38),
              )
            : (
                const Color(0xFFFF987E),
                const Color(0xFF3D241D),
                const Color(0xFFA54E36),
              ),
      IncidentBadgeTone.neutral =>
        isLight
            ? (colors.textSecondary, colors.metricPanelBg, colors.border)
            : (
                const Color(0xFFE6E0DA),
                const Color(0xB82A2521),
                const Color(0x9A8C8176),
              ),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 3 : 3.5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border.withValues(alpha: 0.8), width: 0.9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: centered
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 11 : 12.5, color: fg),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              label,
              textAlign: centered ? TextAlign.center : TextAlign.start,
              maxLines: compact ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.2,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusColumn extends StatelessWidget {
  const _StatusColumn({
    required this.caption,
    required this.pillLabel,
    required this.tone,
    required this.dividerColor,
    required this.showDivider,
    this.subLabel,
    this.subTone = IncidentBadgeTone.neutral,
  });

  final String caption;
  final String pillLabel;
  final CoachingPillTone tone;
  final Color dividerColor;
  final bool showDivider;
  final String? subLabel;
  final IncidentBadgeTone subTone;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: showDivider
          ? BoxDecoration(
              border: Border(right: BorderSide(color: dividerColor, width: 1)),
            )
          : null,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textWarmMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          IncidentStatusBadge.fromPillTone(
            label: pillLabel,
            pillTone: tone,
            compact: true,
            centered: true,
          ),
          if (subLabel != null && subLabel!.isNotEmpty) ...[
            const SizedBox(height: 4),
            IncidentStatusBadge(
              label: subLabel!,
              tone: subTone,
              compact: true,
              centered: true,
            ),
          ],
        ],
      ),
    );
  }
}
