import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';

/// Target muscle-group / training focus displayed on the 1-person anatomy tile.
enum MuscleFocus {
  chest,
  shoulders,
  back,
  arms,
  core,
  legs,
  glutes,
  upper,
  full,
  cardio,
  none,
}

/// Ordered muscle regions selectable in personal training & workouts.
const List<MuscleFocus> selectableMuscleFocuses = [
  MuscleFocus.chest,
  MuscleFocus.shoulders,
  MuscleFocus.back,
  MuscleFocus.arms,
  MuscleFocus.core,
  MuscleFocus.legs,
  MuscleFocus.glutes,
  MuscleFocus.full,
  MuscleFocus.cardio,
];

/// Returns the short Vietnamese display label for [focus].
String muscleFocusLabel(MuscleFocus focus) => switch (focus) {
  MuscleFocus.chest => 'Ngực',
  MuscleFocus.shoulders => 'Vai',
  MuscleFocus.back => 'Lưng · Xô',
  MuscleFocus.arms => 'Tay',
  MuscleFocus.core => 'Bụng',
  MuscleFocus.legs => 'Chân · Đùi',
  MuscleFocus.glutes => 'Mông',
  MuscleFocus.upper => 'Thân trên',
  MuscleFocus.full => 'Toàn thân',
  MuscleFocus.cardio => 'Cardio',
  MuscleFocus.none => 'Mặc định',
};

/// Serializes [focus] into a stable storage key, or `null` for `none`.
String? muscleFocusKey(MuscleFocus focus) =>
    focus == MuscleFocus.none ? null : focus.name;

/// Serializes a set of [MuscleFocus] items into a compact storage key string.
String? serializeMuscleFocuses(Iterable<MuscleFocus> focuses) {
  final list = focuses
      .where((item) => item != MuscleFocus.none)
      .map((item) => item.name)
      .toSet()
      .toList();
  if (list.isEmpty) return null;
  return list.join(',');
}

/// Parses a single key string into [MuscleFocus].
MuscleFocus muscleFocusFromKey(String? key) {
  if (key == null || key.trim().isEmpty) return MuscleFocus.none;
  final first = key.split(',').first.trim().toLowerCase();
  for (final value in MuscleFocus.values) {
    if (value.name == first) return value;
  }
  return MuscleFocus.none;
}

/// Parses a stored comma-separated focus key string into a set of [MuscleFocus].
Set<MuscleFocus> parseMuscleFocusSet(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  final result = <MuscleFocus>{};
  for (final token in raw.split(',')) {
    final normalized = token.trim().toLowerCase();
    for (final value in MuscleFocus.values) {
      if (value != MuscleFocus.none && value.name == normalized) {
        result.add(value);
      }
    }
  }
  return result;
}

/// Infers all active [MuscleFocus] targets from an explicit key, title, exercises, or muscles.
Set<MuscleFocus> resolveMuscleFocusSet(
  String? title, {
  List<String> exerciseNames = const [],
  List<String> targetMuscles = const [],
  String? explicitKey,
}) {
  final explicit = parseMuscleFocusSet(explicitKey);
  if (explicit.isNotEmpty) return explicit;

  final combined = [
    if (title != null && title.trim().isNotEmpty) title.trim(),
    ...targetMuscles,
    ...exerciseNames,
  ].join(' ').toLowerCase();
  if (combined.isEmpty) return const {};

  final matched = <MuscleFocus>{};
  if (combined.contains('toàn thân') || combined.contains('full body')) {
    matched.add(MuscleFocus.full);
  }
  if (combined.contains('cardio') ||
      combined.contains('hiit') ||
      combined.contains('tim mạch') ||
      combined.contains('chạy bộ') ||
      combined.contains('đạp xe') ||
      combined.contains('nhảy dây') ||
      combined.contains('burpee') ||
      combined.contains('jumping') ||
      combined.contains('elliptical') ||
      combined.contains('treadmill') ||
      combined.contains('máy chạy') ||
      combined.contains('mountain climber')) {
    matched.add(MuscleFocus.cardio);
  }
  if (combined.contains('thân trên') || combined.contains('upper')) {
    matched.add(MuscleFocus.upper);
  }
  if (combined.contains('ngực') ||
      combined.contains('chest') ||
      combined.contains('bench') ||
      combined.contains('ép ngực') ||
      combined.contains('đẩy ngực') ||
      combined.contains('chống đẩy') ||
      combined.contains('hít đất') ||
      combined.contains('pec') ||
      combined.contains('chest fly') ||
      combined.contains('cable fly') ||
      combined.contains('push up') ||
      combined.contains('push-up') ||
      combined.contains('xà kép') ||
      combined.contains('dips')) {
    matched.add(MuscleFocus.chest);
  }
  if (combined.contains('vai') ||
      combined.contains('shoulder') ||
      combined.contains('delt') ||
      combined.contains('qua đầu') ||
      combined.contains('overhead') ||
      combined.contains('ohp') ||
      combined.contains('nâng vai') ||
      combined.contains('nâng tạ ngang') ||
      combined.contains('nâng tạ trước') ||
      combined.contains('mở vai') ||
      combined.contains('bay vai') ||
      combined.contains('lateral raise') ||
      combined.contains('front raise') ||
      combined.contains('face pull') ||
      combined.contains('arnold') ||
      combined.contains('military press') ||
      combined.contains('cầu vai') ||
      combined.contains('reverse fly') ||
      combined.contains('reverse machine fly')) {
    matched.add(MuscleFocus.shoulders);
  }
  if (combined.contains('lưng') ||
      combined.contains('xô') ||
      combined.contains('back') ||
      combined.contains('lat') ||
      combined.contains('pull') ||
      combined.contains('row') ||
      combined.contains('kéo xà') ||
      combined.contains('kéo cáp') ||
      combined.contains('kéo xô') ||
      combined.contains('chèo tạ') ||
      combined.contains('deadlift') ||
      combined.contains('pulldown') ||
      combined.contains('pull up') ||
      combined.contains('pull-up') ||
      combined.contains('chin up') ||
      combined.contains('hyperextension')) {
    matched.add(MuscleFocus.back);
  }
  final isLegCurl =
      combined.contains('leg curl') || combined.contains('cuốn đùi');
  if (combined.contains('tay') ||
      combined.contains('bicep') ||
      combined.contains('tricep') ||
      combined.contains('arm') ||
      combined.contains('cuốn tạ') ||
      combined.contains('cuốn tay') ||
      combined.contains('duỗi tay') ||
      (!isLegCurl && combined.contains('curl')) ||
      combined.contains('hammer') ||
      combined.contains('preacher') ||
      combined.contains('skull') ||
      combined.contains('pushdown') ||
      combined.contains('cẳng tay') ||
      combined.contains('nhị đầu') ||
      combined.contains('tam đầu')) {
    matched.add(MuscleFocus.arms);
  }
  if (combined.contains('bụng') ||
      combined.contains('core') ||
      combined.contains('abs') ||
      combined.contains('plank') ||
      combined.contains('gập bụng') ||
      combined.contains('cơ lõi') ||
      combined.contains('cơ trọng tâm') ||
      combined.contains('trọng tâm') ||
      combined.contains('crunch') ||
      combined.contains('sit up') ||
      combined.contains('sit-up') ||
      combined.contains('russian twist') ||
      combined.contains('xoay eo') ||
      combined.contains('liên sườn') ||
      combined.contains('ab wheel')) {
    matched.add(MuscleFocus.core);
  }
  if (combined.contains('mông') ||
      combined.contains('glute') ||
      combined.contains('hip thrust') ||
      combined.contains('đẩy hông') ||
      combined.contains('cầu mông') ||
      combined.contains('kickback') ||
      combined.contains('abduction') ||
      combined.contains('romanian') ||
      combined.contains('rdl')) {
    matched.add(MuscleFocus.glutes);
  }
  if (combined.contains('chân') ||
      combined.contains('đùi') ||
      combined.contains('leg') ||
      combined.contains('squat') ||
      combined.contains('quad') ||
      combined.contains('bắp chân') ||
      combined.contains('gánh tạ') ||
      combined.contains('đạp đùi') ||
      combined.contains('đá đùi') ||
      combined.contains('cuốn đùi') ||
      combined.contains('bước chùng') ||
      combined.contains('nhón bắp') ||
      combined.contains('lunge') ||
      combined.contains('calf') ||
      combined.contains('hamstring') ||
      combined.contains('tứ đầu') ||
      combined.contains('bắp chuối')) {
    matched.add(MuscleFocus.legs);
  }
  return matched;
}

/// Primary [MuscleFocus] resolved from [title] and optional exercise/muscle metadata.
MuscleFocus resolveMuscleFocus(
  String? title, {
  List<String> exerciseNames = const [],
  List<String> targetMuscles = const [],
  String? explicitKey,
}) {
  final set = resolveMuscleFocusSet(
    title,
    exerciseNames: exerciseNames,
    targetMuscles: targetMuscles,
    explicitKey: explicitKey,
  );
  if (set.isEmpty) return MuscleFocus.none;
  return set.first;
}

/// Returns `true` when [targets] should face the posterior (back) side.
///
/// Front muscles (chest, core, front shoulders) keep the front facing view;
/// posterior muscles (back/lats, glutes) flip to the back facing view unless
/// chest is explicitly highlighted.
bool isPosteriorMuscleView(Set<MuscleFocus> targets) {
  if (targets.isEmpty) return false;
  if (targets.contains(MuscleFocus.chest) ||
      targets.contains(MuscleFocus.core) ||
      targets.contains(MuscleFocus.full) ||
      targets.contains(MuscleFocus.cardio) ||
      targets.contains(MuscleFocus.upper)) {
    return false;
  }
  return targets.contains(MuscleFocus.back) ||
      targets.contains(MuscleFocus.glutes);
}

/// Returns `true` when [targets] includes at least one anterior muscle focus.
bool hasFrontMuscleTargets(Set<MuscleFocus> targets) {
  final active = targets.where((item) => item != MuscleFocus.none);
  return active.any(
    (item) =>
        item == MuscleFocus.chest ||
        item == MuscleFocus.shoulders ||
        item == MuscleFocus.arms ||
        item == MuscleFocus.core ||
        item == MuscleFocus.legs ||
        item == MuscleFocus.upper ||
        item == MuscleFocus.full ||
        item == MuscleFocus.cardio,
  );
}

/// Returns `true` when [targets] includes a posterior muscle focus (`back` or `glutes`)
/// without selecting `full`.
bool hasBackMuscleTargets(Set<MuscleFocus> targets) {
  final active = targets.where((item) => item != MuscleFocus.none).toSet();
  if (active.contains(MuscleFocus.full)) return false;
  return active.contains(MuscleFocus.back) ||
      active.contains(MuscleFocus.glutes);
}

/// Returns `true` when both anterior and posterior muscle views are needed to
/// display all selected [targets].
bool hasDualMuscleView(Set<MuscleFocus> targets) =>
    hasFrontMuscleTargets(targets) && hasBackMuscleTargets(targets);

/// Display orientation label for [targets]: `'Mặt trước'`, `'Mặt sau'`, or
/// `'Mặt trước & Mặt sau'` when both sides are targeted.
String muscleViewOrientationLabel(Set<MuscleFocus> targets) {
  if (hasDualMuscleView(targets)) return 'Mặt trước & Mặt sau';
  return isPosteriorMuscleView(targets) ? 'Mặt sau' : 'Mặt trước';
}

/// Exact 0-based `<path>` indices in `assets/svg/muscles/default.svg`
/// corresponding to each anterior [MuscleFocus].
const Map<MuscleFocus, Set<int>> _frontMuscleHotPathIndices = {
  MuscleFocus.chest: {11, 12, 17},
  MuscleFocus.shoulders: {5, 6, 9, 10},
  MuscleFocus.arms: {13, 14, 15, 16, 31, 32, 35, 38, 41, 42, 47, 48},
  MuscleFocus.core: {
    18,
    19,
    20,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    33,
    34,
    36,
    37,
    39,
    40,
    45,
    46,
    49,
    50,
  },
  MuscleFocus.legs: {
    43,
    44,
    51,
    52,
    53,
    54,
    67,
    68,
    69,
    70,
    71,
    72,
    73,
    74,
    75,
    76,
    77,
    78,
    79,
    80,
    81,
    82,
    83,
    84,
    85,
    86,
  },
  MuscleFocus.upper: {
    5,
    6,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    31,
    32,
    35,
    38,
    41,
    42,
    47,
    48,
  },
  MuscleFocus.full: {
    5,
    6,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    31,
    32,
    33,
    34,
    35,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    43,
    44,
    45,
    46,
    47,
    48,
    49,
    50,
    51,
    52,
    53,
    54,
    67,
    68,
    69,
    70,
    71,
    72,
    73,
    74,
    75,
    76,
    77,
    78,
    79,
    80,
    81,
    82,
    83,
    84,
    85,
    86,
  },
  MuscleFocus.cardio: {11, 12, 17},
};

/// Exact 0-based `<path>` indices in `assets/svg/muscles/default_back.svg`
/// for primary posterior muscle groups (`back`, `glutes`).
const Map<MuscleFocus, Set<int>> _primaryBackHotPathIndices = {
  MuscleFocus.back: {
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    20,
    21,
    30,
    31,
    32,
    33,
  },
  MuscleFocus.glutes: {34, 35, 40, 41, 49, 50, 52, 53, 54, 55},
};

/// Secondary rear `<path>` indices highlighted on `default_back.svg` when the
/// posterior view is shown alongside front muscle groups.
const Map<MuscleFocus, Set<int>> _secondaryBackHotPathIndices = {
  MuscleFocus.shoulders: {6, 7, 10, 11, 12, 13},
  MuscleFocus.arms: {16, 17, 18, 19},
  MuscleFocus.legs: {
    40,
    41,
    49,
    50,
    52,
    53,
    54,
    55,
    56,
    57,
    58,
    59,
    60,
    61,
    62,
    63,
    64,
    65,
  },
};

const List<String> _cardioOverlayPaths = [
  '  <path d="M48 92H73L80 72L89 110L97 80L103 92H132" stroke="#FF5E36" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"/>',
  '  <path d="M48 92H73L80 72L89 110L97 80L103 92H132" stroke="#FFF6F2" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>',
];

final RegExp _svgPathTagPattern = RegExp(r'<path\b[^>]*>');

/// Returns the union of anterior hot `<path>` indices for [targets].
Set<int> frontHotPathIndicesFor(Set<MuscleFocus> targets) {
  final result = <int>{};
  for (final target in targets) {
    final indices = _frontMuscleHotPathIndices[target];
    if (indices != null) result.addAll(indices);
  }
  return result;
}

/// Returns the union of posterior hot `<path>` indices for [targets].
Set<int> backHotPathIndicesFor(Set<MuscleFocus> targets) {
  final active = targets.where((item) => item != MuscleFocus.none).toSet();
  final result = <int>{};
  for (final target in active) {
    final primary = _primaryBackHotPathIndices[target];
    if (primary != null) result.addAll(primary);
  }
  if (hasBackMuscleTargets(active)) {
    for (final target in active) {
      final secondary = _secondaryBackHotPathIndices[target];
      if (secondary != null) result.addAll(secondary);
    }
  }
  return result;
}

/// Applies orange hot highlight styling to [hotPathIndices] inside [baseSvg].
String composeMuscleAnatomySvg({
  required String baseSvg,
  required Set<int> hotPathIndices,
  required String muscleGradientId,
  required String hotGradientId,
  List<String> extraOverlayPaths = const [],
}) {
  if (hotPathIndices.isEmpty && extraOverlayPaths.isEmpty) return baseSvg;

  var pathIndex = 0;
  final neutralFill = 'fill="url(#$muscleGradientId)"';
  final hotFill =
      'fill="url(#$hotGradientId)" stroke="#FFA88E" stroke-width="0.65"';

  var composed = baseSvg.replaceAllMapped(_svgPathTagPattern, (match) {
    final currentIndex = pathIndex++;
    final tag = match.group(0)!;
    if (!hotPathIndices.contains(currentIndex)) return tag;
    return tag.replaceFirst(neutralFill, hotFill);
  });

  if (extraOverlayPaths.isNotEmpty) {
    final overlayMarkup = '${extraOverlayPaths.join('\n')}\n</svg>';
    composed = composed.replaceFirst('</svg>', overlayMarkup);
  }
  return composed;
}

/// Composes the anterior full-body SVG highlighting all front targets in [targets].
String composeFrontMuscleSvg(String defaultFrontSvg, Set<MuscleFocus> targets) {
  final active = targets.where((item) => item != MuscleFocus.none).toSet();
  return composeMuscleAnatomySvg(
    baseSvg: defaultFrontSvg,
    hotPathIndices: frontHotPathIndicesFor(active),
    muscleGradientId: 'mus-default-muscle',
    hotGradientId: 'mus-default-hot',
    extraOverlayPaths: active.contains(MuscleFocus.cardio)
        ? _cardioOverlayPaths
        : const [],
  );
}

/// Composes the posterior full-body SVG highlighting all back targets in [targets].
String composeBackMuscleSvg(String defaultBackSvg, Set<MuscleFocus> targets) {
  final active = targets.where((item) => item != MuscleFocus.none).toSet();
  return composeMuscleAnatomySvg(
    baseSvg: defaultBackSvg,
    hotPathIndices: backHotPathIndicesFor(active),
    muscleGradientId: 'mus-default-back-muscle',
    hotGradientId: 'mus-default-back-hot',
  );
}

/// Human-readable label summarizing one or more selected [targets].
String summarizeMuscleFocuses(Set<MuscleFocus> targets) {
  final valid = targets.where((item) => item != MuscleFocus.none).toList();
  if (valid.isEmpty) return muscleFocusLabel(MuscleFocus.none);
  return valid.map(muscleFocusLabel).join(' · ');
}

/// Resolves the corresponding anatomical human-body SVG asset in
/// `assets/svg/muscles/` for one or more selected [targets].
String resolveMuscleSvgAsset(Set<MuscleFocus> targets) {
  final active = targets.where((item) => item != MuscleFocus.none).toSet();
  if (active.isEmpty) return MetaGymIcons.musclesDefault;

  if (active.length == 1) {
    return switch (active.first) {
      MuscleFocus.chest => MetaGymIcons.muscleChest,
      MuscleFocus.shoulders => MetaGymIcons.muscleShoulders,
      MuscleFocus.back => MetaGymIcons.muscleBack,
      MuscleFocus.arms => MetaGymIcons.muscleArms,
      MuscleFocus.core => MetaGymIcons.muscleCore,
      MuscleFocus.legs => MetaGymIcons.muscleLegs,
      MuscleFocus.glutes => MetaGymIcons.muscleGlutes,
      MuscleFocus.upper => MetaGymIcons.muscleUpper,
      MuscleFocus.full => MetaGymIcons.muscleFullBody,
      MuscleFocus.cardio => MetaGymIcons.muscleCardio,
      MuscleFocus.none => MetaGymIcons.musclesDefault,
    };
  }

  if (active.contains(MuscleFocus.full)) return MetaGymIcons.muscleFullBody;

  const lowerTargets = {MuscleFocus.legs, MuscleFocus.glutes};
  const upperTargets = {
    MuscleFocus.chest,
    MuscleFocus.shoulders,
    MuscleFocus.arms,
    MuscleFocus.back,
    MuscleFocus.upper,
  };

  if (active.every(lowerTargets.contains)) return MetaGymIcons.muscleLower;
  if (active.every(upperTargets.contains)) {
    return isPosteriorMuscleView(active)
        ? MetaGymIcons.muscleBack
        : MetaGymIcons.muscleUpper;
  }

  final hasUpper = active.any(upperTargets.contains);
  final hasLower = active.any(lowerTargets.contains);
  if (hasUpper && hasLower) return MetaGymIcons.muscleFullBody;

  return resolveMuscleSvgAsset({active.first});
}

/// Compact 1-person full-body SVG thumbnail highlighting target muscles.
class MuscleAnatomyTile extends StatelessWidget {
  const MuscleAnatomyTile({
    this.focus = MuscleFocus.none,
    this.focuses,
    this.width = 58,
    this.height = 68,
    this.isUpcoming = true,
    this.selected = false,
    super.key,
  });

  final MuscleFocus focus;
  final Set<MuscleFocus>? focuses;
  final double width;
  final double height;
  final bool isUpcoming;
  final bool selected;

  Set<MuscleFocus> get _resolvedTargets {
    if (focuses != null && focuses!.isNotEmpty) {
      return focuses!.where((item) => item != MuscleFocus.none).toSet();
    }
    if (focus != MuscleFocus.none) return {focus};
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MetaGymTheme.isLightPalette(context);
    final palette = MetaGymTheme.paletteOf(context);
    final targets = _resolvedTargets;
    final hasFocus = targets.isNotEmpty;
    final radius = width <= 48 ? 11.0 : 14.0;
    final colors = MetaGymColors.of(context);
    return Opacity(
      opacity: isUpcoming ? 1.0 : 0.72,
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isLight
                ? [colors.surfaceRaised, colors.surface]
                : const [Color(0xFF1B2230), Color(0xFF12161F)],
          ),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            width: selected ? 1.6 : 1.0,
            color: selected
                ? MetaGymTheme.brandOrange
                : hasFocus && isUpcoming
                ? MetaGymTheme.brandOrange.withValues(alpha: 0.45)
                : isLight
                ? palette.metricPanelBorder
                : const Color(0xFF2B3547),
          ),
          boxShadow: (selected || isUpcoming)
              ? [
                  BoxShadow(
                    color: selected
                        ? MetaGymTheme.brandOrange.withValues(
                            alpha: isLight ? 0.20 : 0.24,
                          )
                        : isLight
                        ? const Color(0x140F172A)
                        : const Color(0x59000000),
                    blurRadius: selected ? 14 : (isLight ? 10 : 12),
                    offset: Offset(0, isLight && !selected ? 3 : 5),
                  ),
                ]
              : null,
        ),
        child: Center(
          child: targets.length > 1 && !targets.contains(MuscleFocus.full)
              ? _CompositeMuscleAnatomyGraphic(
                  targets: targets,
                  width: width - 6,
                  height: height - 6,
                )
              : MetaGymSvgIcon(
                  resolveMuscleSvgAsset(targets),
                  width: width - 6,
                  height: height - 6,
                  fit: BoxFit.contain,
                  adaptForLightMode: false,
                ),
        ),
      ),
    );
  }
}

/// Interactive multi-group muscle selector with live 1-person preview card.
class MuscleFocusPicker extends StatelessWidget {
  const MuscleFocusPicker({
    required this.selectedKey,
    required this.onSelected,
    this.inferredTargets = const {},
    this.title = 'Biểu tượng card tập',
    super.key,
  });

  final String? selectedKey;
  final ValueChanged<String?> onSelected;
  final Set<MuscleFocus> inferredTargets;
  final String title;

  void _toggleMuscle(Set<MuscleFocus> current, MuscleFocus toggled) {
    if (toggled == MuscleFocus.full || toggled == MuscleFocus.cardio) {
      if (current.length == 1 && current.contains(toggled)) {
        onSelected(null);
      } else {
        onSelected(toggled.name);
      }
      return;
    }

    final next = {...current}
      ..remove(MuscleFocus.full)
      ..remove(MuscleFocus.cardio)
      ..remove(MuscleFocus.none);

    if (next.contains(toggled)) {
      next.remove(toggled);
    } else {
      next.add(toggled);
    }
    onSelected(serializeMuscleFocuses(next));
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final explicitTargets = parseMuscleFocusSet(selectedKey);
    final previewTargets = explicitTargets.isNotEmpty
        ? explicitTargets
        : inferredTargets;
    final dualView = hasDualMuscleView(previewTargets);
    final viewLabel = previewTargets.isEmpty
        ? 'Mặc định (Toàn thân)'
        : '${summarizeMuscleFocuses(previewTargets)} · ${muscleViewOrientationLabel(previewTargets)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            MuscleAnatomyTile(
              focuses: previewTargets,
              width: dualView ? 72 : 54,
              height: 64,
              selected: previewTargets.isNotEmpty,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    viewLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: previewTargets.isNotEmpty
                          ? palette.primaryText
                          : palette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (explicitTargets.isNotEmpty)
              TextButton(
                onPressed: () => onSelected(null),
                child: Text(
                  'Mặc định',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final focus in selectableMuscleFocuses)
              _MuscleChoiceChip(
                label: muscleFocusLabel(focus),
                svgAsset: resolveMuscleSvgAsset({focus}),
                selected: explicitTargets.contains(focus),
                inferred:
                    explicitTargets.isEmpty && inferredTargets.contains(focus),
                onTap: () => _toggleMuscle(explicitTargets, focus),
              ),
          ],
        ),
      ],
    );
  }
}

/// Preloads the shared front & back SVG body templates used for exact
/// multi-muscle orange compositing so composite tiles render on first frame.
Future<void> preloadMuscleAnatomyTemplates([AssetBundle? bundle]) =>
    _CompositeMuscleAnatomyGraphicState.preloadAll(bundle);

class _CompositeMuscleAnatomyGraphic extends StatefulWidget {
  const _CompositeMuscleAnatomyGraphic({
    required this.targets,
    required this.width,
    required this.height,
  });

  final Set<MuscleFocus> targets;
  final double width;
  final double height;

  @override
  State<_CompositeMuscleAnatomyGraphic> createState() =>
      _CompositeMuscleAnatomyGraphicState();
}

class _CompositeMuscleAnatomyGraphicState
    extends State<_CompositeMuscleAnatomyGraphic> {
  static final Map<String, String> _baseSvgCache = {};
  static final Map<String, String> _composedSvgCache = {};
  static Future<void>? _preloadFuture;

  static Future<void> preloadAll([AssetBundle? bundle]) {
    final loader = bundle ?? rootBundle;
    return _preloadFuture ??= () async {
      _baseSvgCache[MetaGymIcons.musclesDefault] ??= await loader.loadString(
        MetaGymIcons.musclesDefault,
      );
      _baseSvgCache[MetaGymIcons.defaultBack] ??= await loader.loadString(
        MetaGymIcons.defaultBack,
      );
    }();
  }

  String _cacheKey(String side) {
    final sortedNames = widget.targets.map((e) => e.name).toList()..sort();
    return '$side:${sortedNames.join(',')}';
  }

  String? _buildSvgForSide(String side, String assetPath) {
    final key = _cacheKey(side);
    final cached = _composedSvgCache[key];
    if (cached != null) return cached;
    final base = _baseSvgCache[assetPath];
    if (base == null) return null;
    final composed = side == 'front'
        ? composeFrontMuscleSvg(base, widget.targets)
        : composeBackMuscleSvg(base, widget.targets);
    _composedSvgCache[key] = composed;
    return composed;
  }

  Future<void> _ensureBaseSvgsLoaded() async {
    final needFront = hasFrontMuscleTargets(widget.targets);
    final needBack = hasBackMuscleTargets(widget.targets);
    final missingFront =
        needFront && !_baseSvgCache.containsKey(MetaGymIcons.musclesDefault);
    final missingBack =
        needBack && !_baseSvgCache.containsKey(MetaGymIcons.defaultBack);
    if (!missingFront && !missingBack) return;

    try {
      await preloadAll();
      if (mounted) setState(() {});
    } catch (_) {
      // Fallback to static asset when bundle templates are unavailable.
    }
  }

  @override
  void initState() {
    super.initState();
    _ensureBaseSvgsLoaded();
  }

  @override
  void didUpdateWidget(covariant _CompositeMuscleAnatomyGraphic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targets.length != widget.targets.length ||
        !oldWidget.targets.containsAll(widget.targets)) {
      _ensureBaseSvgsLoaded();
    }
  }

  Widget _buildFallback() => MetaGymSvgIcon(
    resolveMuscleSvgAsset(widget.targets),
    width: widget.width,
    height: widget.height,
    fit: BoxFit.contain,
    adaptForLightMode: false,
  );

  @override
  Widget build(BuildContext context) {
    final needFront = hasFrontMuscleTargets(widget.targets);
    final needBack = hasBackMuscleTargets(widget.targets);
    final frontSvg = needFront
        ? _buildSvgForSide('front', MetaGymIcons.musclesDefault)
        : null;
    final backSvg = needBack
        ? _buildSvgForSide('back', MetaGymIcons.defaultBack)
        : null;

    if (needFront && frontSvg == null || needBack && backSvg == null) {
      return _buildFallback();
    }

    if (frontSvg != null && backSvg != null) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              child: SvgPicture.string(
                frontSvg,
                key: const ValueKey('muscle-composite-front'),
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: SvgPicture.string(
                backSvg,
                key: const ValueKey('muscle-composite-back'),
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ),
      );
    }

    if (frontSvg != null) {
      return SvgPicture.string(
        frontSvg,
        key: const ValueKey('muscle-composite-front'),
        width: widget.width,
        height: widget.height,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      );
    }

    if (backSvg != null) {
      return SvgPicture.string(
        backSvg,
        key: const ValueKey('muscle-composite-back'),
        width: widget.width,
        height: widget.height,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      );
    }

    return _buildFallback();
  }
}

class _MuscleChoiceChip extends StatelessWidget {
  const _MuscleChoiceChip({
    required this.label,
    required this.svgAsset,
    required this.selected,
    required this.inferred,
    required this.onTap,
  });

  final String label;
  final String svgAsset;
  final bool selected;
  final bool inferred;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isLight = MetaGymTheme.isLightPalette(context);
    final palette = MetaGymTheme.paletteOf(context);
    final active = selected || inferred;
    return Material(
      color: Colors.transparent,
      child: MetaGymTap(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? palette.chipActiveBg
                : inferred
                ? MetaGymTheme.brandOrange.withValues(
                    alpha: isLight ? 0.08 : 0.10,
                  )
                : palette.surfaceRaised,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected
                  ? MetaGymTheme.brandOrange
                  : active
                  ? MetaGymTheme.brandOrange.withValues(alpha: 0.45)
                  : palette.borderSolid,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MetaGymSvgIcon(
                svgAsset,
                width: 15,
                height: 22,
                fit: BoxFit.contain,
                adaptForLightMode: false,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected
                        ? palette.chipActiveText
                        : active
                        ? (isLight ? palette.primaryText : const Color(0xFFFFB099))
                        : palette.textSecondary,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


