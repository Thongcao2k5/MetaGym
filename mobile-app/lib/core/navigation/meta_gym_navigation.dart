import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_motion.dart';

/// Prevents rapid repeated taps from pushing the same declarative route twice.
/// The source route must be current, with a short lock while the push is queued.
abstract final class MetaGymNavigation {
  static final Expando<Set<String>> _pendingPaths = Expando('MetaGym routes');
  static final Expando<bool> _openingRoutes = Expando('MetaGym detail routes');
  static final Expando<bool> _openingOverlays = Expando('MetaGym overlays');

  static Future<T?> showDialogOnce<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
    Color? barrierColor,
  }) => _overlayOnce(
    context,
    () => showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
      animationStyle: AnimationStyle(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : MetaGymTheme.pageTransitionDuration,
        reverseDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
      ),
    ),
  );

  static Future<T?> showSheetOnce<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    Color? backgroundColor,
    ShapeBorder? shape,
    bool isScrollControlled = false,
    bool useSafeArea = false,
    bool isDismissible = true,
    bool enableDrag = true,
    bool? showDragHandle,
  }) => _overlayOnce(
    context,
    () => showModalBottomSheet<T>(
      context: context,
      builder: builder,
      backgroundColor: backgroundColor,
      shape: shape,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      sheetAnimationStyle: AnimationStyle(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : MetaGymTheme.pageTransitionDuration,
        reverseDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
      ),
    ),
  );

  static Future<T?> _overlayOnce<T>(
    BuildContext context,
    Future<T?> Function() open,
  ) async {
    final source = ModalRoute.of(context);
    if (source != null &&
        (!source.isCurrent || _openingOverlays[source] == true)) {
      return null;
    }
    if (source != null) _openingOverlays[source] = true;
    try {
      return await open();
    } finally {
      if (source != null) _openingOverlays[source] = false;
    }
  }

  static Future<T?> pushOnce<T>(
    BuildContext context,
    Route<T> destination,
  ) async {
    final source = ModalRoute.of(context);
    if (source != null &&
        (!source.isCurrent || _openingRoutes[source] == true)) {
      return null;
    }
    if (source != null) _openingRoutes[source] = true;
    try {
      return await Navigator.of(context).push<T>(destination);
    } finally {
      if (source != null) _openingRoutes[source] = false;
    }
  }

  static Future<T?> pushPathOnce<T>(BuildContext context, String path) async {
    final router = GoRouter.of(context);
    final source = ModalRoute.of(context);
    if (source != null && !source.isCurrent) return null;

    final paths = _pendingPaths[router] ??= <String>{};
    if (!paths.add(path)) return null;

    try {
      final result = router.push<T>(path);
      // A route may be removed by redirect/go rather than popped. Do not retain
      // a lock for the lifetime of its result Future (or a stale router state).
      WidgetsBinding.instance.addPostFrameCallback((_) => paths.remove(path));
      return await result;
    } finally {
      paths.remove(path);
    }
  }
}

/// Keeps native back gestures and Navigator results, with bounded page motion.
class MetaGymPageRoute<T> extends MaterialPageRoute<T> {
  MetaGymPageRoute({
    required super.builder,
    super.settings,
    super.fullscreenDialog,
    super.maintainState,
  });

  @override
  Duration get transitionDuration => MetaGymTheme.pageTransitionDuration;

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 240);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => MetaGymPageTransitionsBuilder.buildTransition(
    context,
    animation,
    secondaryAnimation,
    child,
  );
}

/// Pushes the AI workspace as a stack route that springs upward from the center
/// AI dock button on entry, and uses interactive left-edge horizontal swipe-back
/// on both iOS and Android when popping.
class MetaGymAiLaunchRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  MetaGymAiLaunchRoute({
    required this.builder,
    super.settings,
    this.maintainState = true,
  });

  final WidgetBuilder builder;

  @override
  final bool maintainState;

  bool _hasEntered = false;

  @override
  String? get title => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 360);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is PageRoute && !nextRoute.fullscreenDialog;

  @override
  Animation<double> createAnimation() {
    final anim = super.createAnimation();
    anim.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _hasEntered = true;
      }
    });
    return anim;
  }

  @override
  Widget buildContent(BuildContext context) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      return CupertinoRouteTransitionMixin.buildPageTransitions<T>(
        this,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }

    final useHorizontalStack =
        _hasEntered ||
        popGestureInProgress ||
        animation.status == AnimationStatus.reverse;

    final stackedChild = CupertinoRouteTransitionMixin.buildPageTransitions<T>(
      this,
      context,
      useHorizontalStack ? animation : kAlwaysCompleteAnimation,
      secondaryAnimation,
      child,
    );

    return AnimatedBuilder(
      animation: animation,
      child: stackedChild,
      builder: (context, inner) {
        if (useHorizontalStack || animation.value >= 1.0) {
          return inner!;
        }
        final t = animation.value.clamp(0.0, 1.0);
        final springT = const Cubic(0.18, 0.92, 0.26, 1.02).transform(t);
        final easeT = Curves.easeOutCubic.transform(t);
        final scale = 0.18 + (1.0 - 0.18) * springT;
        final dy = (1.0 - easeT) * 0.08;
        final opacity = Curves.easeOut.transform((t / 0.40).clamp(0.0, 1.0));
        final radius = 36.0 * (1.0 - easeT);

        Widget current = Transform.scale(
          scale: scale,
          alignment: const Alignment(0.0, 0.90),
          child: radius > 0.5
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: inner,
                )
              : inner,
        );
        if (dy > 0.001) {
          current = FractionalTranslation(
            translation: Offset(0, dy),
            child: current,
          );
        }
        return Opacity(opacity: opacity, child: current);
      },
    );
  }
}
