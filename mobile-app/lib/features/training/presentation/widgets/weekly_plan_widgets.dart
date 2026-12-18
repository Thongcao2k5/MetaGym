import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';

class WeeklyPlanWeekSelector extends StatelessWidget {
  const WeeklyPlanWeekSelector({
    required this.weekStart,
    required this.onWeekChanged,
    this.busy = false,
    super.key,
  });

  final String weekStart;
  final ValueChanged<String> onWeekChanged;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final rangeLabel = WeeklyPlanDates.formatRangeVi(weekStart);
    final relLabel = WeeklyPlanDates.relativeLabelVi(weekStart);
    final isCurrent = WeeklyPlanDates.isCurrentWeek(weekStart);
    final isFuture = WeeklyPlanDates.isFutureWeek(weekStart);

    final badgeColor = isCurrent
        ? colors.primaryText
        : isFuture
        ? colors.info
        : colors.textSecondary;
    final tintAlpha = isLight ? 0.05 : 0.06;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isLight ? colors.surface : colors.warmGlassSolidTop,
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
        border: Border.all(
          color: isLight ? colors.border : colors.warmGlassBorder,
        ),
      ),
      child: Row(
        children: [
          _WeekCircleNavButton(
            key: const Key('weekly-prev-week-btn'),
            tooltip: 'Tuần trước',
            svgAsset: MetaGymIcons.commonChevronLeft,
            fallbackIcon: Icons.chevron_left_rounded,
            onPressed: busy
                ? null
                : () => onWeekChanged(
                    WeeklyPlanDates.adjacentWeekStart(weekStart, -1),
                  ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  rangeLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: tintAlpha),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: badgeColor.withValues(
                            alpha: isLight ? 0.35 : 0.45,
                          ),
                        ),
                      ),
                      child: Text(
                        relLabel,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!isCurrent)
                      InkWell(
                        key: const Key('weekly-jump-current-btn'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: busy
                            ? null
                            : () => onWeekChanged(
                                WeeklyPlanDates.resolveCurrentWeekStart(),
                              ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Text(
                            'Về tuần này',
                            style: TextStyle(
                              color: colors.primaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          _WeekCircleNavButton(
            key: const Key('weekly-next-week-btn'),
            tooltip: 'Tuần sau',
            svgAsset: MetaGymIcons.commonChevronRight,
            fallbackIcon: Icons.chevron_right_rounded,
            onPressed: busy
                ? null
                : () => onWeekChanged(
                    WeeklyPlanDates.adjacentWeekStart(weekStart, 1),
                  ),
          ),
        ],
      ),
    );
  }
}

class _WeekCircleNavButton extends StatelessWidget {
  const _WeekCircleNavButton({
    required this.tooltip,
    required this.svgAsset,
    required this.fallbackIcon,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final String svgAsset;
  final IconData fallbackIcon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.38,
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.metricPanelBg,
                      border: Border.all(color: colors.metricPanelBorder),
                    ),
                    child: Center(
                      child: MetaGymSvgIcon(
                        svgAsset,
                        size: 16,
                        fallbackIcon: fallbackIcon,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WeeklyPlanOverviewSection extends StatelessWidget {
  const WeeklyPlanOverviewSection({
    required this.bundle,
    required this.onCreateManual,
    required this.onCopyPreviousWeek,
    required this.onOpenDraft,
    required this.onEditPublished,
    required this.onPreviewAndSend,
    this.busy = false,
    this.showPublishedCard = true,
    super.key,
  });

  final bool showPublishedCard;
  final WeeklyPlanBundle bundle;
  final VoidCallback onCreateManual;
  final VoidCallback onCopyPreviousWeek;
  final VoidCallback onOpenDraft;
  final VoidCallback onEditPublished;
  final VoidCallback onPreviewAndSend;
  final bool busy;

  String _publishedSummary() {
    final pub = bundle.publishedRaw;
    if (pub == null) return '';
    if (bundle.kind == WeeklyPlanKind.training) {
      final days = (pub['days'] as List? ?? const []).length;
      final exCount = (pub['days'] as List? ?? const []).fold<int>(
        0,
        (sum, d) =>
            sum + ((d is Map ? d['exercises'] as List? : null)?.length ?? 0),
      );
      return '$days buổi tập · $exCount bài tập';
    }
    final items = (pub['items'] as List? ?? const []);
    final totalKcal = items.fold<double>(0, (sum, item) {
      if (item is! Map) return sum;
      final kcal = (item['kcal'] as num?)?.toDouble();
      if (kcal != null) return sum + kcal;
      final g = (item['grams'] as num?)?.toDouble() ?? 0;
      final per100 = (item['kcalPer100g'] as num?)?.toDouble() ?? 0;
      return sum + (g * per100 / 100);
    });
    return '${items.length} món · Tổng tuần ${totalKcal.round()} kcal';
  }

  String _draftSummary() {
    final draft = bundle.draft;
    if (draft == null) return '';
    if (bundle.kind == WeeklyPlanKind.training) {
      final days = (draft.payload['days'] as List? ?? const []).length;
      return '$days buổi tập · ${draft.source.labelVi}';
    }
    final items = draft.nutritionItems;
    return '${items.length} món ăn · ${draft.source.labelVi}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final pub = bundle.publishedRaw;
    final draft = bundle.draft;
    final startLabel = WeeklyPlanDates.formatDateVi(bundle.weekStart);

    final publishedHeader = bundle.isFutureWeek
        ? 'Đã gửi • Bắt đầu $startLabel'
        : 'Đang áp dụng';
    final publishedTintColor = bundle.isFutureWeek
        ? colors.info
        : colors.success;
    final draftBadgeColor = draft != null
        ? colors.warning
        : colors.textSecondary;
    final pillTintAlpha = isLight ? 0.05 : 0.06;
    final cardBg = isLight ? colors.surface : colors.warmGlassSolidTop;
    final cardBorder = isLight ? colors.border : colors.warmGlassBorder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Published Card (neutral border, status signaled via badge + icon)
        if (showPublishedCard && pub != null) ...[
          Container(
            key: const Key('weekly-published-section'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
              border: Border.all(color: cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: publishedTintColor.withValues(
                            alpha: pillTintAlpha,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: publishedTintColor.withValues(
                              alpha: isLight ? 0.30 : 0.38,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              bundle.isFutureWeek
                                  ? Icons.event_available_rounded
                                  : Icons.check_circle_outline_rounded,
                              size: 13,
                              color: publishedTintColor,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                publishedHeader,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: publishedTintColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (pub['version'] != null)
                      Text(
                        'v${pub['version']}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  pub['title']?.toString() ?? 'Giáo án tuần',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _publishedSummary(),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
                if (bundle.isEditable && draft == null) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: CoachingSecondaryButton(
                      key: const Key('weekly-edit-published-btn'),
                      label: bundle.kind == WeeklyPlanKind.training
                          ? 'Chỉnh sửa giáo án'
                          : 'Chỉnh sửa thực đơn',
                      onPressed: busy ? null : onEditPublished,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (draft == null &&
            (pub != null || bundle.kind == WeeklyPlanKind.training)) ...[
          if (bundle.isEditable && (pub == null || bundle.canCopyPreviousWeek))
            Row(
              children: [
                if (bundle.canCopyPreviousWeek)
                  Expanded(
                    child: CoachingSecondaryButton(
                      key: const Key('weekly-copy-previous-btn'),
                      label: 'Sao chép tuần trước',
                      onPressed: busy ? null : onCopyPreviousWeek,
                    ),
                  ),
                if (pub == null) ...[
                  if (bundle.canCopyPreviousWeek) const SizedBox(width: 10),
                  Expanded(
                    child: CoachingPrimaryButton(
                      key: const Key('weekly-create-manual-btn'),
                      label: 'Tạo bản nháp',
                      onPressed: busy ? null : onCreateManual,
                    ),
                  ),
                ],
              ],
            ),
        ] else
          Container(
            key: const Key('weekly-draft-section'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
              border: Border.all(color: cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: draftBadgeColor.withValues(
                            alpha: pillTintAlpha,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: draftBadgeColor.withValues(
                              alpha: isLight ? 0.30 : 0.38,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              draft != null
                                  ? Icons.edit_note_rounded
                                  : Icons.description_outlined,
                              size: 14,
                              color: draftBadgeColor,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                draft != null
                                    ? 'Bản nháp riêng tư • v${draft.revision}'
                                    : 'Bản nháp',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: draftBadgeColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (draft != null && draft.healthWarnings.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color:
                              (draft.hasBlockingDanger
                                      ? colors.error
                                      : colors.warning)
                                  .withValues(alpha: pillTintAlpha),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color:
                                (draft.hasBlockingDanger
                                        ? colors.error
                                        : colors.warning)
                                    .withValues(alpha: isLight ? 0.32 : 0.42),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              draft.hasBlockingDanger
                                  ? Icons.error_outline_rounded
                                  : Icons.warning_amber_rounded,
                              size: 12,
                              color: draft.hasBlockingDanger
                                  ? colors.error
                                  : colors.warning,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${draft.healthWarnings.length} cảnh báo',
                              style: TextStyle(
                                color: draft.hasBlockingDanger
                                    ? colors.error
                                    : colors.warning,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (draft == null) ...[
                  if (bundle.isEditable) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (bundle.canCopyPreviousWeek) ...[
                          Expanded(
                            child: CoachingSecondaryButton(
                              key: const Key('weekly-copy-previous-btn'),
                              label: 'Sao chép tuần trước',
                              onPressed: (!busy && bundle.canCopyPreviousWeek)
                                  ? onCopyPreviousWeek
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: CoachingPrimaryButton(
                            key: const Key('weekly-create-manual-btn'),
                            label: 'Tạo bản nháp',
                            onPressed: busy ? null : onCreateManual,
                          ),
                        ),
                      ],
                    ),
                  ],
                ] else ...[
                  Text(
                    draft.title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _draftSummary(),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                  if (draft.hasBlockingDanger) ...[
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.error_outline_rounded,
                            size: 14,
                            color: colors.error,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            draft.healthWarnings
                                .firstWhere((w) => w.isDanger)
                                .message,
                            style: TextStyle(
                              color: colors.error,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (bundle.isEditable) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: CoachingSecondaryButton(
                            key: const Key('weekly-open-draft-btn'),
                            label: 'Chỉnh sửa nháp',
                            onPressed: busy ? null : onOpenDraft,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: CoachingPrimaryButton(
                            key: const Key('weekly-preview-send-btn'),
                            label: 'Xem trước & gửi',
                            onPressed: busy ? null : onPreviewAndSend,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
      ],
    );
  }
}

Future<bool?> showWeeklyPlanPreviewSheet(
  BuildContext context, {
  required WeeklyPlanPreview preview,
  bool updating = false,
  bool useSolidGlassFallback = false,
}) {
  final colors = MetaGymColors.of(context);
  final isLight = Theme.of(context).brightness == Brightness.light;
  final reduceBlur = MetaGymTheme.isBlurReducedOf(context);
  final enableBlur =
      !useSolidGlassFallback &&
      !isLight &&
      !reduceBlur &&
      !MetaGymTheme.isFlutterTestEnvironment;
  final sheetRadius = BorderRadius.circular(MetaGymTheme.radiusGlassDock);
  final kindLabel = preview.kind == WeeklyPlanKind.training
      ? 'Giáo án tập luyện'
      : 'Thực đơn dinh dưỡng';

  final Color shellBg;
  final Color shellBorder;
  final Color panelBg;
  final Color panelBorder;
  if (isLight) {
    shellBg = colors.surface;
    shellBorder = colors.border;
    panelBg = colors.surfaceRaised;
    panelBorder = colors.border;
  } else if (enableBlur) {
    shellBg = colors.overlayGlass;
    shellBorder = colors.overlayGlassBorder;
    panelBg = colors.metricPanelBg;
    panelBorder = colors.metricPanelBorder;
  } else {
    shellBg = colors.warmGlassSolidTop;
    shellBorder = colors.warmGlassBorder;
    panelBg = colors.metricPanelBg;
    panelBorder = colors.metricPanelBorder;
  }

  final dangerWarnings = preview.healthWarnings
      .where((w) => w.isDanger)
      .toList();
  final cautionWarnings = preview.healthWarnings
      .where((w) => !w.isDanger)
      .toList();

  final content = Material(
    color: shellBg,
    shape: RoundedRectangleBorder(
      borderRadius: sheetRadius,
      side: BorderSide(color: shellBorder, width: 1.1),
    ),
    clipBehavior: Clip.antiAlias,
    child: SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          updating ? 'Xem trước thay đổi' : 'Xem trước khi gửi',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          updating
                              ? 'Học viên sẽ thấy thay đổi sau khi bạn xác nhận cập nhật.'
                              : 'Chỉ sau khi bấm Xác nhận gửi, học viên mới nhìn thấy bản này. Giáo án AI mang tính tham khảo. Coach cần kiểm tra sức khỏe, chấn thương và dị ứng của học viên trước khi gửi.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => Navigator.pop(context, false),
                    icon: MetaGymIcon(
                      MetaGymIcons.commonClose,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: panelBorder),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Metadata summary using cohesive inner panel tokens
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: panelBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: panelBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _PreviewMetaRow(
                            label: 'Học viên',
                            value: preview.member?.fullName ?? 'Học viên',
                          ),
                          const SizedBox(height: 6),
                          _PreviewMetaRow(
                            label: 'Tuần áp dụng',
                            value: preview.weekLabel,
                          ),
                          const SizedBox(height: 6),
                          _PreviewMetaRow(label: 'Loại', value: kindLabel),
                          const SizedBox(height: 6),
                          _PreviewMetaRow(
                            label: 'Tiêu đề',
                            value: updating
                                ? preview.draft.title
                                : '${preview.draft.title} (v${preview.draft.revision})',
                          ),
                        ],
                      ),
                    ),
                    if (WeeklyPlanDates.pastDaysNotice(preview.draft.weekStart)
                        case final notice?) ...[
                      const SizedBox(height: 12),
                      Text(notice, style: TextStyle(color: colors.textPrimary)),
                    ],
                    if (preview.healthWarnings.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Column(
                        key: const Key('weekly-preview-health-warnings'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (dangerWarnings.isNotEmpty)
                            _PreviewAlertGroup(
                              key: const Key('weekly-preview-danger-group'),
                              title: 'Cảnh báo sức khỏe — Coach cần xem xét',
                              badgeLabel: 'Cảnh báo',
                              icon: Icons.error_outline_rounded,
                              accent: colors.error,
                              isLight: isLight,
                              items: dangerWarnings,
                            ),
                          if (dangerWarnings.isNotEmpty &&
                              cautionWarnings.isNotEmpty)
                            const SizedBox(height: 8),
                          if (cautionWarnings.isNotEmpty)
                            _PreviewAlertGroup(
                              key: const Key('weekly-preview-caution-group'),
                              title: 'Lưu ý sức khỏe cần kiểm tra',
                              badgeLabel: 'Lưu ý',
                              icon: Icons.warning_amber_rounded,
                              accent: colors.warning,
                              isLight: isLight,
                              items: cautionWarnings,
                            ),
                        ],
                      ),
                    ],
                    if (preview.isEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.error.withValues(
                            alpha: isLight ? 0.10 : 0.14,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: colors.error.withValues(
                              alpha: isLight ? 0.35 : 0.48,
                            ),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 16,
                              color: colors.error,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Bản nháp hiện đang trống. Hãy thêm ít nhất 1 bài tập (hoặc bài tự nhập) hoặc món ăn trước khi gửi.',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _PreviewBodySummary(
                      preview: preview,
                      panelBg: panelBg,
                      panelBorder: panelBorder,
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: panelBorder),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 34),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: CoachingSecondaryButton(
                      key: const Key('weekly-preview-cancel-btn'),
                      label: 'Hủy',
                      onPressed: () => Navigator.pop(context, false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: CoachingPrimaryButton(
                      key: const Key('weekly-preview-confirm-btn'),
                      label: updating ? 'Xác nhận cập nhật' : 'Xác nhận gửi',
                      onPressed: preview.canPublish
                          ? () => Navigator.pop(context, true)
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  return MetaGymNavigation.showSheetOnce<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (_) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 8),
      child: enableBlur
          ? ClipRRect(
              borderRadius: sheetRadius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: content,
              ),
            )
          : content,
    ),
  );
}

class _PreviewMetaRow extends StatelessWidget {
  const _PreviewMetaRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 108,
          child: Text(
            label,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _PreviewAlertGroup extends StatelessWidget {
  const _PreviewAlertGroup({
    required this.title,
    required this.badgeLabel,
    required this.icon,
    required this.accent,
    required this.isLight,
    required this.items,
    super.key,
  });

  final String title;
  final String badgeLabel;
  final IconData icon;
  final Color accent;
  final bool isLight;
  final List<WeeklyPlanHealthWarning> items;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final cardBg = isLight ? colors.surface : colors.warmGlassSolidTop;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: isLight ? 0.04 : 0.06),
          cardBg,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: isLight ? 0.35 : 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: accent,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: accent.withValues(alpha: isLight ? 0.35 : 0.45),
                  ),
                ),
                child: Text(
                  badgeLabel,
                  style: TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final w in items) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(icon, size: 13, color: accent),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    w.message,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }
}

class _PreviewBodySummary extends StatelessWidget {
  const _PreviewBodySummary({
    required this.preview,
    required this.panelBg,
    required this.panelBorder,
  });

  final WeeklyPlanPreview preview;
  final Color panelBg;
  final Color panelBorder;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    if (preview.kind == WeeklyPlanKind.training) {
      final plan = preview.draft.toTrainingPlan();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final day in plan.days) ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: panelBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: panelBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${day.title} (${day.scheduledDate != null ? WeeklyPlanDates.formatDateVi(day.scheduledDate!) : 'Ngày ${day.dayNumber}'})',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final ex in day.effectiveExercises)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '• ${ex.exerciseName}: ${ex.durationSeconds != null ? '${ex.sets ?? 1} × ${ex.durationSeconds}s' : '${ex.sets ?? 3} × ${ex.reps ?? '10'}'}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      );
    }

    final items = preview.draft.nutritionItems;
    final notes = preview.draft.nutritionNotes;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notes.isNotEmpty) ...[
            Text(
              'Ghi chú: $notes',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
          ],
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                _formatNutritionItemLine(item),
                style: TextStyle(color: colors.textPrimary, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }

  static double? _parseNum(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static int? _resolveNutritionItemKcal(Map<String, dynamic> item) {
    final explicitKcal = _parseNum(item['kcal']);
    if (explicitKcal != null && explicitKcal.isFinite && explicitKcal >= 0) {
      return explicitKcal.round();
    }
    final grams = _parseNum(item['grams']);
    final per100 = _parseNum(item['kcalPer100g']);
    if (grams != null &&
        grams.isFinite &&
        grams >= 0 &&
        per100 != null &&
        per100.isFinite &&
        per100 >= 0) {
      return (grams * per100 / 100).round();
    }
    return null;
  }

  static String _formatNutritionItemLine(Map<String, dynamic> item) {
    final base =
        '• Ngày ${item['day']} (${_mealTypeLabel((item['meal'] ?? '').toString())}): ${item['foodName'] ?? item['foodId']}';
    final rawGrams = item['grams'];
    final gramsPart = rawGrams != null ? ' · ${rawGrams}g' : '';
    final kcal = _resolveNutritionItemKcal(item);
    final kcalPart = kcal != null ? ' ($kcal kcal)' : '';
    return '$base$gramsPart$kcalPart';
  }

  static String _mealTypeLabel(String meal) => switch (meal.toUpperCase()) {
    'BREAKFAST' => 'Bữa sáng',
    'LUNCH' => 'Bữa trưa',
    'DINNER' => 'Bữa tối',
    'SNACK' => 'Bữa phụ',
    _ => meal,
  };
}
