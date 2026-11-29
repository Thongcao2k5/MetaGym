import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_ui.dart';
import 'package:meta_gym_app/features/membership/presentation/widgets/membership_tier_widgets.dart';

/// Flagship Warm Smoked Glass hero card shown on Member Home when the user
/// does not have an active membership yet, synced with live active [activePlans].
class MemberHomeEmptyMembershipCard extends StatelessWidget {
  const MemberHomeEmptyMembershipCard({
    super.key,
    required this.activePlans,
    required this.onExploreTap,
    this.useSolidGlassFallback = false,
  });

  final List<MembershipPlan> activePlans;
  final VoidCallback onExploreTap;
  final bool useSolidGlassFallback;

  static const String emptySubtitle = 'Chưa có gói tập · Chạm để khám phá gói';

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final sortedPlans = sortMembershipPlansForDeck(activePlans);
    final frontIndex = defaultMembershipDeckIndex(sortedPlans);
    final MembershipPlan? frontPlan =
        sortedPlans.isNotEmpty ? sortedPlans[frontIndex] : null;
    final MembershipPlan? backPlan = sortedPlans.length >= 2
        ? sortedPlans.lastWhere(
            (plan) => plan.id != frontPlan?.id,
            orElse: () => sortedPlans.first,
          )
        : null;

    final num? minPrice = activePlans.isEmpty
        ? null
        : activePlans.map((plan) => plan.price).reduce(math.min);
    final String ctaLabel = minPrice != null
        ? 'Khám phá ${activePlans.length} gói · Từ ${formatMembershipMoney(minPrice)}'
        : 'Khám phá gói tập';

    final List<String> chips = _resolveHighlightChips(frontPlan);
    final BorderRadius cardRadius = BorderRadius.circular(
      MetaGymTheme.radiusCard,
    );

    return MetaGymGlassCard(
      featured: true,
      solid: useSolidGlassFallback,
      borderRadius: cardRadius,
      child: Material(
        color: Colors.transparent,
        child: MetaGymTap(
          onTap: onExploreTap,
          borderRadius: cardRadius,
          child: Stack(
            children: [
              // Subtle warm coral + cool ice edge glow matching Warm Smoked Glass
              Positioned(
                top: -36,
                right: -24,
                child: IgnorePointer(
                  child: Container(
                    width: 156,
                    height: 156,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          MetaGymTheme.brandOrange.withValues(
                            alpha: isLight ? 0.14 : 0.22,
                          ),
                          MetaGymTheme.brandOrange.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -42,
                left: -28,
                child: IgnorePointer(
                  child: Container(
                    width: 140,
                    height: 140,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          palette.reflection.withValues(
                            alpha: isLight ? 0.14 : 0.10,
                          ),
                          palette.reflection.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _TierEyebrowPill(isLight: isLight),
                              const SizedBox(height: 10),
                              Text(
                                'Mở khóa đặc quyền tập luyện',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  height: 1.25,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                emptySubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        _MiniStackedDeckPreview(
                          frontPlan: frontPlan,
                          backPlan: backPlan,
                          isLight: isLight,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final chip in chips)
                          _FeatureChip(
                            label: chip,
                            palette: palette,
                            isLight: isLight,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _ExploreCtaButton(label: ctaLabel),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<String> _resolveHighlightChips(MembershipPlan? frontPlan) {
    final highlights = frontPlan?.cardHighlights
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList(growable: false) ??
        const <String>[];
    if (highlights.length >= 2) {
      return highlights.take(2).toList(growable: false);
    }
    if (highlights.length == 1) {
      return <String>[highlights.first, 'Check-in QR không chạm'];
    }
    return const <String>['Check-in QR không chạm', 'Đặt lịch PT & Lớp'];
  }
}

class _TierEyebrowPill extends StatelessWidget {
  const _TierEyebrowPill({required this.isLight});

  final bool isLight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: MetaGymTheme.brandOrange.withValues(alpha: isLight ? 0.12 : 0.18),
        border: Border.all(
          color: MetaGymTheme.brandOrange.withValues(
            alpha: isLight ? 0.28 : 0.42,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MetaGymSvgIcon(
            MetaGymIcons.premiumCrown,
            size: 13,
            color: MetaGymTheme.brandOrange,
            fallbackIcon: Icons.workspace_premium_rounded,
          ),
          const SizedBox(width: 5),
          Text(
            'GÓI HỘI VIÊN',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isLight
                  ? const Color(0xFFD94420)
                  : const Color(0xFFFF8A6B),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStackedDeckPreview extends StatelessWidget {
  const _MiniStackedDeckPreview({
    required this.frontPlan,
    required this.backPlan,
    required this.isLight,
  });

  final MembershipPlan? frontPlan;
  final MembershipPlan? backPlan;
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    if (frontPlan == null) {
      return Container(
        width: 78,
        height: 54,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isLight
                ? const [Color(0xFFFFFFFF), Color(0xFFF3F6FA)]
                : const [Color(0xFF232833), Color(0xFF151820)],
          ),
          border: Border.all(
            color: MetaGymTheme.brandOrange.withValues(alpha: 0.42),
          ),
        ),
        child: const Center(
          child: MetaGymSvgIcon(
            MetaGymIcons.premiumCrown,
            size: 22,
            color: MetaGymTheme.brandOrange,
            fallbackIcon: Icons.workspace_premium_rounded,
          ),
        ),
      );
    }

    return SizedBox(
      width: 84,
      height: 58,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (backPlan != null)
            Positioned(
              left: 0,
              top: 6,
              child: Transform.rotate(
                angle: -0.14,
                child: _MiniPlanTile(
                  plan: backPlan!,
                  width: 66,
                  height: 42,
                  dimmed: true,
                  palette: palette,
                ),
              ),
            ),
          Positioned(
            right: 0,
            top: 8,
            child: Transform.rotate(
              angle: backPlan != null ? 0.09 : 0.05,
              child: _MiniPlanTile(
                plan: frontPlan!,
                width: 70,
                height: 44,
                dimmed: false,
                palette: palette,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniPlanTile extends StatelessWidget {
  const _MiniPlanTile({
    required this.plan,
    required this.width,
    required this.height,
    required this.dimmed,
    required this.palette,
  });

  final MembershipPlan plan;
  final double width;
  final double height;
  final bool dimmed;
  final MetaGymPalette palette;

  @override
  Widget build(BuildContext context) {
    final tier = resolveMembershipTierInfo(
      cardTier: plan.cardTier,
      planName: plan.name,
      durationDays: plan.durationDays,
    );
    final String? cardImageUrl =
        plan.backImageUrl?.trim().isNotEmpty == true
            ? plan.backImageUrl
            : plan.frontImageUrl;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: dimmed
              ? tier.borderColor.withValues(alpha: 0.45)
              : tier.accentColor.withValues(alpha: 0.72),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dimmed ? 0.18 : 0.30),
            blurRadius: dimmed ? 6 : 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Opacity(
        opacity: dimmed ? 0.80 : 1.0,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MembershipPlanCardImage(
              fallbackAsset: tier.horizontalCardAsset,
              imageUrl: cardImageUrl,
              cacheWidth: 180,
              fit: BoxFit.cover,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    palette.reflection.withValues(alpha: dimmed ? 0.04 : 0.14),
                    Colors.transparent,
                    Colors.black.withValues(alpha: dimmed ? 0.25 : 0.12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({
    required this.label,
    required this.palette,
    required this.isLight,
  });

  final String label;
  final MetaGymPalette palette;
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 170),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: isLight ? const Color(0xFFF3F6FA) : palette.metricPanelBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.metricPanelBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: palette.success,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExploreCtaButton extends StatelessWidget {
  const _ExploreCtaButton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [MetaGymTheme.brandOrange, Color(0xFFFF7A55)],
        ),
        boxShadow: [
          BoxShadow(
            color: MetaGymTheme.brandOrange.withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.arrow_forward_rounded,
            color: Colors.white,
            size: 18,
          ),
        ],
      ),
    );
  }
}
