import 'package:flutter/material.dart';

/// Shared surface preference, also available to routes and modal overlays.
///
/// Managed by `ThemeModeController` in `MetaGymApp`.
class MetaGymSurfacePreferences extends InheritedWidget {
  const MetaGymSurfacePreferences({
    required this.reduceBlur,
    required super.child,
    super.key,
  });

  final bool reduceBlur;

  static bool reduceBlurOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MetaGymSurfacePreferences>()
          ?.reduceBlur ??
      false;

  @override
  bool updateShouldNotify(MetaGymSurfacePreferences oldWidget) =>
      reduceBlur != oldWidget.reduceBlur;
}
