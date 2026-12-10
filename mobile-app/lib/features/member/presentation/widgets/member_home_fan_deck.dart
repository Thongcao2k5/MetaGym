import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_ui.dart';
import 'package:meta_gym_app/features/membership/presentation/widgets/membership_tier_widgets.dart';

/// Khu vực "Đặc quyền Hội viên" dạng bộ thẻ quạt đồng bộ theo danh sách gói đang mở bán,
/// sử dụng thẻ đứng chuẩn CR80, hỗ trợ vuốt ngang mượt và chạm thẻ giữa để lật 3D xem mặt sau.
class MemberHomeFanDeck extends StatefulWidget {
  const MemberHomeFanDeck({
    required this.plans,
    required this.onOpenMembership,
    this.isLoading = false,
    super.key,
  });

  /// Danh sách gói mẫu dùng riêng cho chế độ preview và test widget độc lập.
  static const List<MembershipPlan> previewPlans = [
    MembershipPlan(
      id: 'preview-bronze',
      name: 'Thẻ Đồng — Starter',
      price: 890000,
      durationDays: 30,
      status: 'ACTIVE',
      cardTier: 'BRONZE',
      cardHighlights: ['Quẹt thẻ NFC vào phòng tập', 'Tủ khóa cá nhân'],
    ),
    MembershipPlan(
      id: 'preview-silver',
      name: 'Thẻ Bạc — Plus',
      price: 2490000,
      durationDays: 90,
      status: 'ACTIVE',
      cardTier: 'SILVER',
      cardHighlights: ['Quẹt thẻ NFC', 'Tặng 1 lần InBody', 'Giảm 3% PT'],
    ),
    MembershipPlan(
      id: 'preview-gold',
      name: 'Thẻ Vàng — Pro VIP',
      price: 4490000,
      durationDays: 180,
      status: 'ACTIVE',
      cardTier: 'GOLD',
      cardHighlights: [
        'Quẹt thẻ NFC',
        'InBody hàng tháng',
        'Tặng 2 buổi PT 1:1',
      ],
    ),
    MembershipPlan(
      id: 'preview-diamond',
      name: 'Thẻ Kim Cương — Elite',
      price: 8490000,
      durationDays: 365,
      status: 'ACTIVE',
      cardTier: 'DIAMOND',
      cardHighlights: [
        'Thẻ kim loại VIP',
        'InBody không giới hạn',
        'Ưu tiên Coach',
      ],
    ),
  ];

  final List<MembershipPlan> plans;
  final VoidCallback onOpenMembership;
  final bool isLoading;

  @override
  State<MemberHomeFanDeck> createState() => _MemberHomeFanDeckState();
}

class _MemberHomeFanDeckState extends State<MemberHomeFanDeck> {
  late List<MembershipPlan> _sortedPlans;
  String? _selectedPlanId;
  int _activeIndex = 0;
  bool _centerFlipped = false;
  double _dragAccumX = 0.0;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _syncPlans(resetDefault: true);
  }

  @override
  void didUpdateWidget(covariant MemberHomeFanDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.plans, widget.plans) ||
        oldWidget.plans.length != widget.plans.length) {
      _syncPlans(resetDefault: false);
    }
  }

  void _syncPlans({required bool resetDefault}) {
    _sortedPlans = sortMembershipPlansForDeck(widget.plans);
    if (_sortedPlans.isEmpty) {
      _selectedPlanId = null;
      _activeIndex = 0;
      _centerFlipped = false;
      _dragAccumX = 0.0;
      _isDragging = false;
      return;
    }

    if (!resetDefault && _selectedPlanId != null) {
      final preserved = _sortedPlans.indexWhere((p) => p.id == _selectedPlanId);
      if (preserved >= 0) {
        _activeIndex = preserved;
        return;
      }
    }

    _activeIndex = defaultMembershipDeckIndex(_sortedPlans);
    _selectedPlanId = _sortedPlans[_activeIndex].id;
    _centerFlipped = false;
    _dragAccumX = 0.0;
    _isDragging = false;
  }

  void _selectIndex(int index, {bool toggleIfActive = false}) {
    if (_sortedPlans.isEmpty) return;
    if (!MetaGymTheme.isFlutterTestEnvironment) {
      HapticFeedback.lightImpact();
    }
    final len = _sortedPlans.length;
    final normalized = (index % len + len) % len;
    setState(() {
      if (normalized == _activeIndex && toggleIfActive) {
        _centerFlipped = !_centerFlipped;
      } else if (normalized != _activeIndex) {
        _activeIndex = normalized;
        _selectedPlanId = _sortedPlans[normalized].id;
        _centerFlipped = false;
      }
      _dragAccumX = 0.0;
      _isDragging = false;
    });
  }

  int _relativePosition(int index, int len) {
    if (len <= 1) return 0;
    final diff = (index - _activeIndex + len) % len;
    if (diff == 0) return 0; // Center
    if (len == 2) return 1; // Right only
    if (len == 3) return diff == 1 ? 1 : -1; // Left & Right
    if (diff == 1) return 1; // Right
    if (diff == len - 1) return -1; // Left
    if (diff == 2) return 2; // Back
    return 3; // Hidden extra cards beyond 4
  }

  Widget _buildSectionHeader(MetaGymPalette palette) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const MetaGymSvgIcon(
          MetaGymIcons.premiumCrown,
          size: 18,
          fallbackIcon: Icons.workspace_premium_outlined,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Đặc quyền Hội viên',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        InkWell(
          onTap: widget.onOpenMembership,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Text(
              'Xem tất cả ›',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final reducedMotion =
        MetaGymTheme.isFlutterTestEnvironment ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 300);

    if (_sortedPlans.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(palette),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              color: palette.surfaceSolid,
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
              border: Border.all(color: palette.borderSolid),
            ),
            child: widget.isLoading
                ? Column(
                    children: [
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: MetaGymTheme.brandOrange,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Đang cập nhật các gói hội viên...',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Text(
                        'Hiện chưa có gói tập đang mở bán.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: widget.onOpenMembership,
                          borderRadius: BorderRadius.circular(999),
                          child: Ink(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: MetaGymTheme.brandOrange.withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: MetaGymTheme.brandOrange.withValues(
                                  alpha: 0.55,
                                ),
                                width: 1.0,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                'Xem gói tập ›',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      );
    }

    final safeIndex = _activeIndex.clamp(0, _sortedPlans.length - 1);
    final activePlan = _sortedPlans[safeIndex];
    final activeTier = resolveMembershipTierInfo(
      cardTier: activePlan.cardTier,
      planName: activePlan.name,
      durationDays: activePlan.durationDays,
    );
    final durationTag = formatMembershipDurationTag(activePlan.durationDays);
    final badgeText = activeTier.kind == MembershipTierKind.gold
        ? 'Phổ biến nhất · $durationTag'
        : '${activeTier.tierLabel} · $durationTag';
    final priceText =
        '${formatMembershipMoney(activePlan.price)} ${formatMembershipPeriodSuffix(activePlan.durationDays)}';
    final subtitleText = resolveMembershipPlanSubtitle(activePlan, activeTier);

    final len = _sortedPlans.length;
    // Vẽ từ sau ra trước: pos 3 (ẩn) -> pos 2 -> pos -1 & 1 -> pos 0 (nổi trên cùng)
    final drawOrder = List<int>.generate(len, (i) => i)
      ..sort((a, b) {
        int priority(int pos) => switch (pos) {
          3 => 0,
          2 => 1,
          -1 => 2,
          1 => 3,
          _ => 4,
        };
        return priority(_relativePosition(a, len))
            .compareTo(priority(_relativePosition(b, len)));
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionHeader(palette),
        const SizedBox(height: 10),
        // Sân khấu thẻ quạt ngang CR80 full-bleed tràn sát 2 mép màn hình + lật 3D
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: len <= 1
              ? null
              : (_) {
                  setState(() {
                    _isDragging = true;
                    _dragAccumX = 0.0;
                  });
                },
          onHorizontalDragUpdate: len <= 1
              ? null
              : (details) {
                  setState(() => _dragAccumX += details.delta.dx);
                },
          onHorizontalDragEnd: len <= 1
              ? null
              : (details) {
                  final vx = details.primaryVelocity ?? 0;
                  if (vx < -140 || _dragAccumX < -44) {
                    _selectIndex(safeIndex + 1);
                  } else if (vx > 140 || _dragAccumX > 44) {
                    _selectIndex(safeIndex - 1);
                  } else {
                    setState(() {
                      _isDragging = false;
                      _dragAccumX = 0.0;
                    });
                  }
                },
          onHorizontalDragCancel: len <= 1
              ? null
              : () {
                  setState(() {
                    _isDragging = false;
                    _dragAccumX = 0.0;
                  });
                },
          child: Builder(
            builder: (context) {
              final screenW = MediaQuery.sizeOf(context).width;
              final cardW = (screenW * 0.51).clamp(174.0, 224.0);
              final cardH = (cardW * 1.44).clamp(250.0, 322.0);
              final sideOffset = (screenW * 0.345).clamp(118.0, 165.0);
              final stageH = cardH + 22.0;
              final dragOffset = (_dragAccumX * 0.28).clamp(-38.0, 38.0);
              return SizedBox(
                height: stageH,
                width: double.infinity,
                child: OverflowBox(
                  maxWidth: screenW,
                  minWidth: screenW,
                  maxHeight: stageH,
                  minHeight: stageH,
                  child: ClipRect(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final idx in drawOrder)
                          _buildFanCard(
                            idx: idx,
                            pos: _relativePosition(idx, len),
                            centerX: screenW / 2,
                            cardW: cardW,
                            cardH: cardH,
                            sideOffset: sideOffset,
                            dragOffset: dragOffset,
                            reducedMotion: reducedMotion,
                            duration: duration,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        // Khối thông tin trong suốt hoàn toàn ngay dưới bộ thẻ (không khung hộp)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            children: [
              AnimatedSwitcher(
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                child: Column(
                  key: ValueKey<String>(activePlan.id),
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const MetaGymSvgIcon(
                          MetaGymIcons.socialStarRating,
                          size: 13,
                          fallbackIcon: Icons.star_rounded,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            badgeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      activePlan.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      priceText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitleText,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 14,
                runSpacing: 8,
                children: [
                  if (len > 1) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(len, (i) {
                        final active = i == safeIndex;
                        return GestureDetector(
                          onTap: () => _selectIndex(i),
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3.5,
                              vertical: 8,
                            ),
                            child: AnimatedContainer(
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              width: active ? 20 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: active
                                    ? MetaGymTheme.brandOrange
                                    : palette.textSecondary.withValues(
                                        alpha: 0.38,
                                      ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: widget.onOpenMembership,
                      borderRadius: BorderRadius.circular(999),
                      child: Ink(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: MetaGymTheme.brandOrange.withValues(
                            alpha: 0.14,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: MetaGymTheme.brandOrange.withValues(
                              alpha: 0.55,
                            ),
                            width: 1.0,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            'Xem gói tập ›',
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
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
      ],
    );
  }

  Widget _buildCardFrame({
    required MembershipPlan plan,
    required String? imageUrl,
    required String fallbackAsset,
    required bool isCenter,
    int quarterTurns = 0,
    double extraShadow = 0.0,
  }) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: isCenter ? const Color(0x70FFE2BE) : const Color(0x2EFFFFFF),
        width: isCenter ? 1.2 : 0.9,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isCenter ? 0.56 : 0.30),
          blurRadius: (isCenter ? 24 : 12) + extraShadow * 10,
          offset: Offset(0, 10 + extraShadow * 6),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: RotatedBox(
      quarterTurns: quarterTurns,
      child: MembershipPlanCardImage(
        imageUrl: imageUrl,
        fallbackAsset: fallbackAsset,
        errorBuilder: (_) => Container(
          color: MetaGymTheme.elevatedSurface,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(8),
          child: Text(
            plan.name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: MetaGymTheme.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildFanCard({
    required int idx,
    required int pos,
    required double centerX,
    required double cardW,
    required double cardH,
    required double sideOffset,
    required double dragOffset,
    required bool reducedMotion,
    required Duration duration,
  }) {
    final plan = _sortedPlans[idx];
    final tier = resolveMembershipTierInfo(
      cardTier: plan.cardTier,
      planName: plan.name,
      durationDays: plan.durationDays,
    );
    final (dx, dy, angleDeg, scale, opacity) = switch (pos) {
      0 => (dragOffset, 4.0, 0.0, 1.0, 1.0),
      -1 => (
        -sideOffset + dragOffset * 0.35,
        18.0,
        -7.5,
        0.86,
        _centerFlipped ? 0.25 : 0.88,
      ),
      1 => (
        sideOffset + dragOffset * 0.35,
        18.0,
        7.5,
        0.86,
        _centerFlipped ? 0.25 : 0.88,
      ),
      2 => (0.0, 26.0, 0.0, 0.76, _centerFlipped ? 0.15 : 0.32),
      _ => (0.0, 26.0, 0.0, 0.72, 0.0),
    };

    final frontCard = _buildCardFrame(
      plan: plan,
      imageUrl: plan.frontImageUrl,
      fallbackAsset: tier.verticalCardAsset,
      isCenter: pos == 0,
    );

    final faceContent = pos == 0
        ? TweenAnimationBuilder<double>(
            tween: Tween<double>(end: _centerFlipped ? math.pi : 0.0),
            duration: reducedMotion
                ? Duration.zero
                : const Duration(milliseconds: 560),
            curve: Curves.easeInOutCubic,
            builder: (context, flipAngle, _) {
              final showBack = flipAngle > math.pi / 2;
              final edgeSin = math.sin(flipAngle).abs();
              final liftScale = 1.0 + edgeSin * 0.03;
              final face = showBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.rotationY(math.pi),
                      child: _buildCardFrame(
                        plan: plan,
                        imageUrl: plan.backImageUrl,
                        fallbackAsset: tier.horizontalCardAsset,
                        isCenter: true,
                        quarterTurns: 1,
                        extraShadow: edgeSin,
                      ),
                    )
                  : _buildCardFrame(
                      plan: plan,
                      imageUrl: plan.frontImageUrl,
                      fallbackAsset: tier.verticalCardAsset,
                      isCenter: true,
                      extraShadow: edgeSin,
                    );

              return Transform.scale(
                scale: liftScale,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.00145)
                    ..rotateY(flipAngle),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        face,
                        if (edgeSin > 0.03)
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment(
                                    -0.85 + math.sin(flipAngle) * 1.1,
                                    -0.8,
                                  ),
                                  end: Alignment(
                                    0.85 + math.sin(flipAngle) * 1.1,
                                    0.8,
                                  ),
                                  colors: [
                                    Colors.transparent,
                                    Colors.white.withValues(
                                      alpha: (edgeSin * 0.24).clamp(0.0, 0.24),
                                    ),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          )
        : frontCard;

    return AnimatedPositioned(
      key: ValueKey<String>('fan-card-$idx'),
      duration: _isDragging ? Duration.zero : duration,
      curve: Curves.easeOutCubic,
      left: centerX - (cardW / 2) + dx,
      top: dy,
      width: cardW,
      height: cardH,
      child: IgnorePointer(
        ignoring: pos == 3,
        child: GestureDetector(
          onTap: () => _selectIndex(idx, toggleIfActive: true),
          child: AnimatedOpacity(
            duration: duration,
            opacity: opacity,
            child: AnimatedRotation(
              duration: duration,
              curve: Curves.easeOutCubic,
              turns: angleDeg / 360.0,
              child: AnimatedScale(
                duration: duration,
                curve: Curves.easeOutCubic,
                scale: scale,
                child: faceContent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
