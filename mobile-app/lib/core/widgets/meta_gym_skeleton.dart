import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';

/// Phạm vi điều khiển một `AnimationController` dùng chung cho toàn bộ khung xương
/// đang hiển thị, đồng thời tự tắt chuyển động trong test hoặc Reduce Motion.
class MetaGymSkeletonScope extends StatefulWidget {
  const MetaGymSkeletonScope({required this.child, super.key});

  final Widget child;

  @override
  State<MetaGymSkeletonScope> createState() => _MetaGymSkeletonScopeState();
}

class _MetaGymSkeletonScopeState extends State<MetaGymSkeletonScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  );

  bool _shouldAnimate(BuildContext context) {
    if (MetaGymTheme.isFlutterTestEnvironment) return false;
    return !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shouldAnimate(context)) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animate = _shouldAnimate(context);
    return _MetaGymSkeletonScopeData(
      animation: animate ? _controller : null,
      child: widget.child,
    );
  }
}

class _MetaGymSkeletonScopeData extends InheritedWidget {
  const _MetaGymSkeletonScopeData({
    required this.animation,
    required super.child,
  });

  final Animation<double>? animation;

  static Animation<double>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_MetaGymSkeletonScopeData>()
        ?.animation;
  }

  @override
  bool updateShouldNotify(_MetaGymSkeletonScopeData oldWidget) {
    return animation != oldWidget.animation;
  }
}

/// Khối khung xương Warm Smoked Glass (tối) / Daylight Studio (sáng).
class MetaGymSkeletonBox extends StatelessWidget {
  const MetaGymSkeletonBox({
    this.width,
    required this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    super.key,
  });

  final double? width;
  final double height;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final baseColor = isLight
        ? const Color(0xFFE2E8F0)
        : Colors.white.withValues(alpha: 0.08);
    final highlightColor = isLight
        ? const Color(0xFFF4F7FB)
        : Colors.white.withValues(alpha: 0.17);
    final animation = _MetaGymSkeletonScopeData.maybeOf(context);

    if (animation == null) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: borderRadius,
        ),
      );
    }

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final slide = -1.0 + 2.0 * animation.value;
        return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment(slide - 1.0, 0),
              end: Alignment(slide + 1.0, 0),
              colors: [baseColor, highlightColor, baseColor],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        );
      },
    );
  }
}

/// Khối khung xương hình tròn dùng cho avatar, biểu tượng và chấm lịch tuần.
class MetaGymSkeletonCircle extends StatelessWidget {
  const MetaGymSkeletonCircle({required this.size, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return MetaGymSkeletonBox(
      width: size,
      height: size,
      borderRadius: BorderRadius.circular(size / 2),
    );
  }
}

/// Khung xương dạng danh sách thẻ (Thư viện bài tập, Học viên, Tin nhắn, AI, Thanh toán).
class MetaGymListSkeleton extends StatelessWidget {
  const MetaGymListSkeleton({
    this.itemCount = 5,
    this.showHeroBanner = false,
    this.showFilterChips = false,
    this.solid = false,
    super.key,
  });

  final int itemCount;
  final bool showHeroBanner;
  final bool showFilterChips;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    return MetaGymSkeletonScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeroBanner) ...[
            MetaGymGlassCard(
              solid: solid,
              padding: const EdgeInsets.all(16),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      MetaGymSkeletonBox(width: 140, height: 16),
                      Spacer(),
                      MetaGymSkeletonBox(
                        width: 72,
                        height: 24,
                        borderRadius: BorderRadius.all(Radius.circular(999)),
                      ),
                    ],
                  ),
                  SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: MetaGymSkeletonBox(
                          height: 54,
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                        ),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: MetaGymSkeletonBox(
                          height: 54,
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                        ),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: MetaGymSkeletonBox(
                          height: 54,
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (showFilterChips) ...[
            const Row(
              children: [
                MetaGymSkeletonBox(
                  width: 68,
                  height: 34,
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                ),
                SizedBox(width: 8),
                MetaGymSkeletonBox(
                  width: 86,
                  height: 34,
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                ),
                SizedBox(width: 8),
                MetaGymSkeletonBox(
                  width: 78,
                  height: 34,
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          for (var i = 0; i < itemCount; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            MetaGymGlassCard(
              solid: solid,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  const MetaGymSkeletonBox(
                    width: 46,
                    height: 46,
                    borderRadius: BorderRadius.all(Radius.circular(13)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MetaGymSkeletonBox(
                          width: i.isEven ? 175 : 145,
                          height: 14,
                        ),
                        const SizedBox(height: 8),
                        MetaGymSkeletonBox(
                          width: i.isEven ? 120 : 160,
                          height: 11,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  const MetaGymSkeletonBox(
                    width: 24,
                    height: 24,
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Khung xương cho các trang lịch & buổi tập/bữa ăn (Giáo trình, Thực đơn, Lịch sử đến gym).
class MetaGymCalendarPageSkeleton extends StatelessWidget {
  const MetaGymCalendarPageSkeleton({
    this.cardCount = 2,
    this.solid = false,
    super.key,
  });

  final int cardCount;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    return MetaGymSkeletonScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MetaGymGlassCard(
            solid: solid,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    MetaGymSkeletonBox(width: 130, height: 15),
                    Spacer(),
                    MetaGymSkeletonBox(
                      width: 84,
                      height: 28,
                      borderRadius: BorderRadius.all(Radius.circular(999)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var d = 0; d < 7; d++)
                      const MetaGymSkeletonBox(
                        width: 36,
                        height: 48,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const Row(
                  children: [
                    Expanded(
                      child: MetaGymSkeletonBox(
                        height: 48,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: MetaGymSkeletonBox(
                        height: 48,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: MetaGymSkeletonBox(
                        height: 48,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < cardCount; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            MetaGymGlassCard(
              solid: solid,
              padding: const EdgeInsets.all(15),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      MetaGymSkeletonBox(
                        width: 48,
                        height: 54,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MetaGymSkeletonBox(
                              width: 110,
                              height: 18,
                              borderRadius: BorderRadius.all(
                                Radius.circular(8),
                              ),
                            ),
                            SizedBox(height: 8),
                            MetaGymSkeletonBox(width: 170, height: 15),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 14),
                  MetaGymSkeletonBox(
                    height: 58,
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  SizedBox(height: 8),
                  MetaGymSkeletonBox(
                    height: 58,
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Khung xương gọn dạng khối nội dung (Cài đặt Face ID, Thẻ chi tiết).
class MetaGymCardStackSkeleton extends StatelessWidget {
  const MetaGymCardStackSkeleton({this.lineCount = 3, super.key});

  final int lineCount;

  @override
  Widget build(BuildContext context) {
    return MetaGymSkeletonScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < lineCount; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            MetaGymSkeletonBox(
              height: i == 0 ? 48 : 42,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
            ),
          ],
        ],
      ),
    );
  }
}
