import 'dart:async';

import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';

/// Shared page transition builder following DESIGN.md:
/// - 280ms enter / 240ms reverse
/// - Transform + opacity only (no animated blur or shadows)
/// - Instant fallback when Reduce Motion or Flutter test environment is active
class MetaGymPageTransitionsBuilder extends PageTransitionsBuilder {
  const MetaGymPageTransitionsBuilder();

  static Widget buildTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MetaGymTheme.isFlutterTestEnvironment ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    final primary = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final secondary = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final enterSlide = Tween<Offset>(
      begin: const Offset(0.05, 0.014),
      end: Offset.zero,
    ).animate(primary);
    final enterScale = Tween<double>(begin: 0.986, end: 1.0).animate(primary);

    final exitSlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.025, 0),
    ).animate(secondary);
    final exitScale = Tween<double>(begin: 1.0, end: 0.988).animate(secondary);

    return SlideTransition(
      position: exitSlide,
      child: ScaleTransition(
        scale: exitScale,
        child: FadeTransition(
          opacity: primary,
          child: SlideTransition(
            position: enterSlide,
            child: ScaleTransition(scale: enterScale, child: child),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => buildTransition(context, animation, secondaryAnimation, child);
}

/// Subtle staggered entrance (opacity + slight upward glide) for cards/sections.
/// Automatically skips animation in widget tests or when Reduce Motion is enabled.
class MetaGymFadeSlideIn extends StatefulWidget {
  const MetaGymFadeSlideIn({
    required this.child,
    this.delay = Duration.zero,
    this.duration = MetaGymTheme.localStateDuration,
    this.offsetY = 0.035,
    super.key,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;

  @override
  State<MetaGymFadeSlideIn> createState() => _MetaGymFadeSlideInState();
}

class _MetaGymFadeSlideInState extends State<MetaGymFadeSlideIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final skip =
        MetaGymTheme.isFlutterTestEnvironment ||
        MediaQuery.disableAnimationsOf(context);
    if (skip) return;

    final controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _controller = controller;
    if (widget.delay <= Duration.zero) {
      unawaited(controller.forward());
    } else {
      final capped = widget.delay > const Duration(milliseconds: 240)
          ? const Duration(milliseconds: 240)
          : widget.delay;
      _delayTimer = Timer(capped, () {
        if (mounted) unawaited(controller.forward());
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;

    final curved = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );
    final slide = Tween<Offset>(
      begin: Offset(0, widget.offsetY),
      end: Offset.zero,
    ).animate(curved);

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(position: slide, child: widget.child),
    );
  }
}

/// Smooth crossfade + subtle scale transition between loading skeleton and content.
class MetaGymContentSwitcher extends StatelessWidget {
  const MetaGymContentSwitcher({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skip =
        MetaGymTheme.isFlutterTestEnvironment ||
        MediaQuery.disableAnimationsOf(context);
    if (skip) return child;

    return AnimatedSwitcher(
      duration: MetaGymTheme.localStateDuration,
      reverseDuration: const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topCenter,
        children: [...previousChildren, ?currentChild],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.99, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
