import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';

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
