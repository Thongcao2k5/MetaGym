import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/catalog/presentation/exercise_library_page.dart';
import 'package:meta_gym_app/features/catalog/presentation/exercise_video_player.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:url_launcher/url_launcher.dart';

bool _isPlayableVideoUrl(String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.startsWith('assets/')) return true;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return false;
  final host = uri.host.toLowerCase();
  final isYouTube =
      host == 'youtu.be' ||
      host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtube-nocookie.com' ||
      host.endsWith('.youtube-nocookie.com');
  if (isYouTube) return true;
  final path = uri.path.toLowerCase();
  if (path.contains('/media/videos/')) return true;
  return path.endsWith('.mp4') ||
      path.endsWith('.mov') ||
      path.endsWith('.m4v') ||
      path.endsWith('.webm') ||
      path.endsWith('.m3u8');
}

bool _isExternalHttpUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  return uri != null &&
      {'http', 'https'}.contains(uri.scheme) &&
      uri.host.isNotEmpty;
}

List<({String number, String body})> _parseExerciseInstructionSteps(String raw) {
  final lines = raw
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (lines.isEmpty) return const [];
  final pattern = RegExp(
    r'^(bước\s*)?(\d+)\s*[:.\-–]\s*(.+)$',
    caseSensitive: false,
  );
  final parsed = <({String number, String body})>[];
  var hasExplicitBuoc = false;
  for (final line in lines) {
    final match = pattern.firstMatch(line);
    if (match != null) {
      if (match.group(1) != null) hasExplicitBuoc = true;
      parsed.add((number: match.group(2)!, body: match.group(3)!.trim()));
    }
  }
  if (parsed.length == lines.length &&
      (parsed.length >= 2 || hasExplicitBuoc)) {
    return parsed;
  }
  return const [];
}

class PlanExerciseDetailPage extends StatelessWidget {
  const PlanExerciseDetailPage({
    required this.exercise,
    required this.orderNumber,
    this.sessionTitle,
    this.sessionScheduleBadge,
    this.catalogItem,
    this.useSolidGlassFallback = false,
    super.key,
  });

  final TrainingExercise exercise;
  final int orderNumber;
  final String? sessionTitle;
  final String? sessionScheduleBadge;
  final CatalogItem? catalogItem;
  final bool useSolidGlassFallback;

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _openExerciseLibraryDetail(BuildContext context) {
    final item = catalogItem;
    final resolved = item == null
        ? CatalogItem(
            id: exercise.exerciseId,
            name: exercise.exerciseName,
            instructions: exercise.instructions,
            safetyNotes: exercise.safetyNotes,
            videoUrl: exercise.videoUrl,
          )
        : CatalogItem(
            id: item.id,
            name: item.name,
            status: item.status,
            description: item.description,
            category: item.category,
            instructions: item.instructions?.trim().isNotEmpty == true
                ? item.instructions
                : exercise.instructions,
            usageSteps: item.usageSteps,
            safetyNotes: item.safetyNotes?.trim().isNotEmpty == true
                ? item.safetyNotes
                : exercise.safetyNotes,
            targetMuscles: item.targetMuscles,
            videoUrl: item.videoUrl?.trim().isNotEmpty == true
                ? item.videoUrl
                : exercise.videoUrl,
          );
    MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(builder: (_) => ExerciseDetailPage(item: resolved)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    final resolvedInstructions = exercise.instructions?.trim().isNotEmpty == true
        ? exercise.instructions!.trim()
        : catalogItem?.instructions?.trim();
    final resolvedSafetyNotes = exercise.safetyNotes?.trim().isNotEmpty == true
        ? exercise.safetyNotes!.trim()
        : catalogItem?.safetyNotes?.trim();
    final exerciseFocuses = resolveMuscleFocusSet(
      exercise.exerciseName,
      targetMuscles: catalogItem?.targetMuscles ?? const [],
    );
    final externalUrls = extractExternalUrls(exercise.notes);
    String? effectiveVideoUrl;
    var videoFromExplicitField = false;
    if (!exercise.isCustom) {
      final catalogVideo = catalogItem?.videoUrl?.trim();
      final exerciseVideo = exercise.videoUrl?.trim();
      if (catalogVideo != null && catalogVideo.isNotEmpty) {
        effectiveVideoUrl = catalogVideo;
        videoFromExplicitField = true;
      } else if (exerciseVideo != null && exerciseVideo.isNotEmpty) {
        effectiveVideoUrl = exerciseVideo;
        videoFromExplicitField = true;
      } else {
        for (final candidate in externalUrls) {
          if (_isPlayableVideoUrl(candidate)) {
            effectiveVideoUrl = candidate;
            break;
          }
        }
      }
    } else {
      final customVideo = exercise.videoUrl?.trim();
      if (customVideo != null && customVideo.isNotEmpty) {
        effectiveVideoUrl = customVideo;
        videoFromExplicitField = true;
      } else {
        for (final candidate in externalUrls) {
          if (_isPlayableVideoUrl(candidate)) {
            effectiveVideoUrl = candidate;
            break;
          }
        }
      }
    }
    final isPlayableInlineVideo =
        effectiveVideoUrl != null && _isPlayableVideoUrl(effectiveVideoUrl);
    final showCustomExternalVideoButton =
        exercise.isCustom &&
        effectiveVideoUrl != null &&
        isPlayableInlineVideo &&
        _isExternalHttpUrl(effectiveVideoUrl);
    final hideResolvedVideoFromNotes =
        exercise.isCustom &&
        effectiveVideoUrl != null &&
        videoFromExplicitField;
    final noteExternalUrls = externalUrls
        .where((url) => !hideResolvedVideoFromNotes || url != effectiveVideoUrl)
        .toList();
    final hasLibraryGuide =
        !exercise.isCustom &&
        (catalogItem != null ||
            resolvedInstructions?.isNotEmpty == true ||
            resolvedSafetyNotes?.isNotEmpty == true);
    final hasMetrics =
        exercise.prescription.isNotEmpty ||
        exercise.restSeconds != null ||
        exercise.weightGuidance?.trim().isNotEmpty == true;
    final scheduleBadge = sessionScheduleBadge?.trim();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            MetaGymBackground(useSolidFallback: useSolidGlassFallback),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 8),
                    child: Row(
                      children: [
                        MetaGymCircleIconButton(
                          svgAsset: MetaGymIcons.commonBack,
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Quay lại',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Chi tiết bài tập',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        4,
                        gutter,
                        MediaQuery.paddingOf(context).bottom + 32,
                      ),
                      children: [
                        MetaGymGlassCard(
                          solid: useSolidGlassFallback,
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  MuscleAnatomyTile(
                                    focuses: exerciseFocuses,
                                    width: hasDualMuscleView(exerciseFocuses)
                                        ? 74
                                        : 62,
                                    height: 74,
                                    selected: exerciseFocuses.isNotEmpty,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 9,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: colors.chipActiveBg,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: MetaGymTheme
                                                      .brandOrange
                                                      .withValues(alpha: 0.42),
                                                ),
                                              ),
                                              child: Text(
                                                'Bài ${orderNumber.toString().padLeft(2, '0')}',
                                                style: TextStyle(
                                                  color: colors.primaryText,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  fontFeatures: MetaGymTheme
                                                      .tabularFigures,
                                                ),
                                              ),
                                            ),
                                            if (scheduleBadge != null &&
                                                scheduleBadge.isNotEmpty)
                                              _pill(colors, scheduleBadge),
                                            if (exercise.isCustom)
                                              _pill(colors, 'Ngoài thư viện'),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          exercise.exerciseName,
                                          style: TextStyle(
                                            color: colors.textPrimary,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            height: 1.25,
                                          ),
                                        ),
                                        if (exerciseFocuses.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.metricPanelBg,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: colors.metricPanelBorder,
                                              ),
                                            ),
                                            child: Text(
                                              '${summarizeMuscleFocuses(exerciseFocuses)} · ${muscleViewOrientationLabel(exerciseFocuses)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: colors.textSecondary,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (hasMetrics) ...[
                                const SizedBox(height: 14),
                                _buildMetricsStrip(colors, isLight: isLight),
                              ],
                            ],
                          ),
                        ),
                        if (effectiveVideoUrl != null) ...[
                          const SizedBox(height: 12),
                          if (isPlayableInlineVideo)
                            KeyedSubtree(
                              key: Key(
                                'plan-exercise-video-${exercise.exerciseId}',
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ExerciseVideoPlayer(
                                    url: effectiveVideoUrl,
                                    loop: true,
                                    autoPlay: true,
                                  ),
                                  if (showCustomExternalVideoButton) ...[
                                    const SizedBox(height: 8),
                                    _buildExternalLinkButton(
                                      colors,
                                      key: Key(
                                        'plan-exercise-video-external-${exercise.exerciseId}',
                                      ),
                                      url: effectiveVideoUrl,
                                      label: 'Mở video ngoài',
                                      fullWidth: true,
                                    ),
                                  ],
                                ],
                              ),
                            )
                          else if (_isExternalHttpUrl(effectiveVideoUrl))
                            _buildExternalVideoCard(
                              colors,
                              url: effectiveVideoUrl,
                            ),
                        ],
                        const SizedBox(height: 12),
                        _buildInstructionsCard(colors, resolvedInstructions),
                        if (resolvedSafetyNotes?.isNotEmpty == true) ...[
                          const SizedBox(height: 12),
                          MetaGymGlassCard(
                            solid: useSolidGlassFallback,
                            borderColor: colors.warning.withValues(alpha: 0.42),
                            padding: const EdgeInsets.all(15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    MetaGymIcon(
                                      MetaGymIcons.exerciseSafetyShield,
                                      size: 17,
                                      color: colors.warning,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        'Lưu ý an toàn',
                                        style: TextStyle(
                                          color: colors.warning,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  resolvedSafetyNotes!,
                                  style: TextStyle(
                                    color: colors.textPrimary.withValues(
                                      alpha: 0.90,
                                    ),
                                    fontSize: 13,
                                    height: 1.48,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (exercise.notes?.trim().isNotEmpty == true) ...[
                          const SizedBox(height: 12),
                          MetaGymGlassCard(
                            solid: useSolidGlassFallback,
                            padding: const EdgeInsets.all(15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.edit_note_rounded,
                                      size: 18,
                                      color: colors.primaryText,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        'Ghi chú của Coach',
                                        style: TextStyle(
                                          color: colors.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  exercise.notes!.trim(),
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 13,
                                    height: 1.48,
                                  ),
                                ),
                                if (noteExternalUrls.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      for (
                                        var idx = 0;
                                        idx < noteExternalUrls.length;
                                        idx++
                                      )
                                        _buildExternalLinkButton(
                                          colors,
                                          key: Key(
                                            'plan-exercise-external-link-${exercise.exerciseId}-$idx',
                                          ),
                                          url: noteExternalUrls[idx],
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                        if (hasLibraryGuide) ...[
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            key: Key(
                              'plan-exercise-guide-${exercise.exerciseId}',
                            ),
                            onPressed: () =>
                                _openExerciseLibraryDetail(context),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.primaryText,
                              backgroundColor: colors.metricPanelBg,
                              side: BorderSide(
                                color: MetaGymTheme.brandOrange.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                              minimumSize: const Size(double.infinity, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                            icon: const Icon(
                              Icons.menu_book_outlined,
                              size: 19,
                            ),
                            label: const Text(
                              'Mở chi tiết trong thư viện bài tập',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExternalVideoCard(MetaGymColors colors, {required String url}) {
    final host = Uri.tryParse(url)?.host ?? 'Liên kết video';
    return MetaGymGlassCard(
      key: Key('plan-exercise-video-card-${exercise.exerciseId}'),
      solid: useSolidGlassFallback,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.chipActiveBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.42),
                  ),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  size: 20,
                  color: MetaGymTheme.brandOrange,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Video hướng dẫn',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textWarmMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            url,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: Key('plan-exercise-video-external-${exercise.exerciseId}'),
            onPressed: () => _openExternalUrl(url),
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.primaryText,
              backgroundColor: colors.chipActiveBg,
              side: BorderSide(
                color: MetaGymTheme.brandOrange.withValues(alpha: 0.45),
              ),
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text(
              'Mở video ngoài',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsStrip(MetaGymColors colors, {required bool isLight}) {
    final hasPrescription = exercise.prescription.isNotEmpty;
    final hasRest = exercise.restSeconds != null;
    final weightText = exercise.weightGuidance?.trim();
    final hasWeight = weightText != null && weightText.isNotEmpty;

    final tokens = <({String value, String unit})>[
      if (exercise.sets != null) (value: '${exercise.sets}', unit: 'hiệp'),
      if (exercise.reps?.trim().isNotEmpty == true)
        (value: exercise.reps!.trim(), unit: 'lần'),
      if (exercise.durationSeconds != null)
        (value: '${exercise.durationSeconds}', unit: 'giây'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasPrescription)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
            decoration: BoxDecoration(
              color: MetaGymTheme.brandOrange.withValues(
                alpha: isLight ? 0.08 : 0.11,
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: MetaGymTheme.brandOrange.withValues(alpha: 0.36),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.local_fire_department_rounded,
                      size: 14,
                      color: MetaGymTheme.brandOrange,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'KHỐI LƯỢNG',
                      style: TextStyle(
                        color: colors.textWarmMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (tokens.isEmpty)
                  Text(
                    exercise.prescription,
                    style: TextStyle(
                      color: colors.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  )
                else
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (var i = 0; i < tokens.length; i++) ...[
                        if (i > 0)
                          Container(
                            width: 1,
                            height: 16,
                            color: MetaGymTheme.brandOrange.withValues(
                              alpha: 0.28,
                            ),
                          ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              tokens[i].value,
                              style: TextStyle(
                                color: colors.primaryText,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                fontFeatures: MetaGymTheme.tabularFigures,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              tokens[i].unit,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        if (hasRest || hasWeight) ...[
          if (hasPrescription) const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasRest)
                Expanded(
                  child: _secondaryMetricTile(
                    colors,
                    icon: Icons.timer_outlined,
                    label: 'NGHỈ',
                    value: '${exercise.restSeconds} giây',
                  ),
                ),
              if (hasRest && hasWeight) const SizedBox(width: 8),
              if (hasWeight)
                Expanded(
                  child: _secondaryMetricTile(
                    colors,
                    icon: Icons.fitness_center_rounded,
                    label: 'MỨC TẠ',
                    value: weightText,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _secondaryMetricTile(
    MetaGymColors colors, {
    required IconData icon,
    required String label,
    required String value,
  }) => Container(
    padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
    decoration: BoxDecoration(
      color: colors.metricPanelBg,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: colors.metricPanelBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 13.5, color: colors.textWarmMuted),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textWarmMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
            fontFeatures: MetaGymTheme.tabularFigures,
            height: 1.2,
          ),
        ),
      ],
    ),
  );

  Widget _buildInstructionsCard(MetaGymColors colors, String? instructions) {
    final steps = instructions != null && instructions.isNotEmpty
        ? _parseExerciseInstructionSteps(instructions)
        : const <({String number, String body})>[];

    return MetaGymGlassCard(
      solid: useSolidGlassFallback,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.format_list_numbered_rounded,
                size: 17,
                color: MetaGymTheme.brandOrange,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Hướng dẫn thực hiện',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (steps.length >= 2) _pill(colors, '${steps.length} bước'),
            ],
          ),
          const SizedBox(height: 10),
          if (instructions == null || instructions.isEmpty)
            Text(
              'Chưa có hướng dẫn chi tiết cho bài tập này.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            )
          else if (steps.isEmpty)
            Text(
              instructions,
              style: TextStyle(
                color: colors.textPrimary.withValues(alpha: 0.90),
                fontSize: 13,
                height: 1.48,
              ),
            )
          else
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: colors.metricPanelBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: colors.metricPanelBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.chipActiveBg,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: MetaGymTheme.brandOrange.withValues(
                            alpha: 0.42,
                          ),
                        ),
                      ),
                      child: Text(
                        steps[i].number,
                        style: TextStyle(
                          color: colors.primaryText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        steps[i].body,
                        style: TextStyle(
                          color: colors.textPrimary.withValues(alpha: 0.92),
                          fontSize: 13,
                          height: 1.48,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildExternalLinkButton(
    MetaGymColors colors, {
    required String url,
    Key? key,
    String? label,
    bool fullWidth = false,
  }) {
    final host = Uri.tryParse(url)?.host ?? 'Link';
    return OutlinedButton.icon(
      key: key,
      onPressed: () => _openExternalUrl(url),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.reflection,
        backgroundColor: colors.metricPanelBg,
        side: BorderSide(color: colors.metricPanelBorder),
        minimumSize: Size(fullWidth ? double.infinity : 0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      icon: const Icon(Icons.open_in_new_rounded, size: 17),
      label: Text(
        label ?? 'Mở video tham khảo ($host)',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _pill(MetaGymColors colors, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: colors.metricPanelBg,
      border: Border.all(color: colors.metricPanelBorder),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        fontFeatures: MetaGymTheme.tabularFigures,
      ),
    ),
  );
}
