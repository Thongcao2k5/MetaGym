import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';

enum MemberAiSuggestionAction { requestEdit }

class AiWorkoutSaveResult {
  const AiWorkoutSaveResult({
    required this.date,
    this.alreadyExists = false,
  });

  final String date;
  final bool alreadyExists;
}

class AiMealSaveResult {
  const AiMealSaveResult({
    required this.date,
    this.alreadyExists = false,
    this.mealCount = 0,
  });

  final String date;
  final bool alreadyExists;
  final int mealCount;
}

class MemberAiSuggestionDetailPage extends StatefulWidget {
  const MemberAiSuggestionDetailPage({
    this.notice,
    this.workoutSuggestion,
    this.mealSuggestion,
    this.initialSavedWorkoutDate,
    this.initialWorkoutSave,
    this.initialMealSaved = false,
    this.initialMealSave,
    this.onSaveWorkout,
    this.onSaveMeal,
    this.onViewWorkout,
    this.onViewMeal,
    super.key,
  }) : assert(workoutSuggestion != null || mealSuggestion != null);

  final NoticeAnchor? notice;
  final AiWorkoutSuggestion? workoutSuggestion;
  final AiMealSuggestion? mealSuggestion;
  final String? initialSavedWorkoutDate;
  final AiWorkoutSaveResult? initialWorkoutSave;
  final bool initialMealSaved;
  final AiMealSaveResult? initialMealSave;
  final Future<AiWorkoutSaveResult?> Function(BuildContext context)?
  onSaveWorkout;
  final Future<AiMealSaveResult?> Function(BuildContext context)? onSaveMeal;
  final void Function(BuildContext context, String dateIso)? onViewWorkout;
  final void Function(BuildContext context, String dateIso)? onViewMeal;

  @override
  State<MemberAiSuggestionDetailPage> createState() =>
      _MemberAiSuggestionDetailPageState();
}

class _MemberAiSuggestionDetailPageState
    extends State<MemberAiSuggestionDetailPage> {
  late AiWorkoutSaveResult? _workoutSave =
      widget.initialWorkoutSave ??
      (widget.initialSavedWorkoutDate != null
          ? AiWorkoutSaveResult(date: widget.initialSavedWorkoutDate!)
          : null);
  late AiMealSaveResult? _mealSave =
      widget.initialMealSave ??
      (widget.initialMealSaved
          ? AiMealSaveResult(
              date: '',
              mealCount: widget.mealSuggestion?.meals.length ?? 0,
            )
          : null);
  bool _saving = false;

  bool get _isWorkout => widget.workoutSuggestion != null;
  String? get _savedWorkoutDate => _workoutSave?.date;
  bool get _mealSaved => _mealSave != null;

  bool get _isSaved => _isWorkout ? _workoutSave != null : _mealSave != null;

  String get _title => _isWorkout
      ? widget.workoutSuggestion!.title
      : widget.mealSuggestion!.title;

  String _mealAsset(String mealType) => switch (mealType.toUpperCase()) {
    'BREAKFAST' => MetaGymIcons.mealBreakfast,
    'LUNCH' => MetaGymIcons.mealLunch,
    'DINNER' => MetaGymIcons.mealDinner,
    _ => MetaGymIcons.mealSnack,
  };

  Future<void> _handleSave() async {
    if (_saving || _isSaved) return;
    setState(() => _saving = true);
    try {
      if (_isWorkout) {
        final saved = await widget.onSaveWorkout?.call(context);
        if (mounted && saved != null) {
          setState(() => _workoutSave = saved);
        }
      } else {
        final saved = await widget.onSaveMeal?.call(context);
        if (mounted && saved != null) {
          setState(() => _mealSave = saved);
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final media = MediaQuery.paddingOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        extendBody: true,
        backgroundColor: colors.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const MetaGymBackground(),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _buildHeader(context, colors, gutter: gutter),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        4,
                        gutter,
                        108 + media.bottom,
                      ),
                      children: [
                        _buildHeroCard(colors, isLight: isLight),
                        const SizedBox(height: 10),
                        if (_isWorkout)
                          _buildWorkoutExercisesCard(
                            colors,
                            widget.workoutSuggestion!,
                          )
                        else
                          _buildMealsCard(colors, widget.mealSuggestion!),
                        if (_isWorkout &&
                            widget.workoutSuggestion!.notes.trim().isNotEmpty)
                          _buildNotesCard(
                            colors,
                            widget.workoutSuggestion!.notes.trim(),
                          ),
                        const SizedBox(height: 12),
                        Text(
                          'Kiểm tra chi tiết trước khi lưu vào lịch, hoặc quay lại hội thoại để nhờ AI điều chỉnh.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [if (widget.notice != null) widget.notice!.slot(), _buildBottomDock(colors, gutter: gutter)]),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors, {
    required double gutter,
  }) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 6),
      child: Row(
        children: [
          if (canPop) ...[
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonBack,
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Quay lại',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              _isWorkout ? 'Chi tiết buổi tập AI' : 'Chi tiết thực đơn AI',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroCard(MetaGymColors colors, {required bool isLight}) {
    final workout = widget.workoutSuggestion;
    final meal = widget.mealSuggestion;
    final accent = _isWorkout
        ? (isLight ? colors.primaryText : MetaGymTheme.primary)
        : colors.success;
    final pillLabel = _isWorkout
        ? (_workoutSave != null
              ? (_workoutSave!.alreadyExists
                    ? 'Đã có trong lịch'
                    : 'Đã thêm vào lịch')
              : 'Đề xuất AI cá nhân')
        : (_mealSave != null
              ? (_mealSave!.alreadyExists
                    ? 'Đã có trong nhật ký'
                    : 'Đã lưu hôm nay')
              : 'Đề xuất AI cá nhân');
    final savedBannerText = _isWorkout
        ? (_workoutSave == null
              ? null
              : _workoutSave!.alreadyExists
              ? 'Buổi tập đã có trong lịch ngày ${_workoutSave!.date}. Không thêm bản trùng.'
              : 'Đã thêm "$_title" vào lịch tập ngày ${_workoutSave!.date}.')
        : (_mealSave == null
              ? null
              : _mealSave!.alreadyExists
              ? 'Các bữa ăn từ thẻ này đã có trong nhật ký hôm nay. Không thêm bản trùng.'
              : 'Đã lưu ${_mealSave!.mealCount} bữa ăn vào nhật ký dinh dưỡng hôm nay.');
    final totalSets = workout?.exercises.fold<int>(0, (s, e) => s + e.sets) ?? 0;

    return MetaGymHeroGlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isLight ? 0.12 : 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.36)),
                ),
                alignment: Alignment.center,
                child: MetaGymIcon(
                  _isWorkout
                      ? MetaGymIcons.actionCoachPlans
                      : MetaGymIcons.actionNutrition,
                  size: 18,
                ),
              ),
              CoachingPill(
                label: pillLabel,
                tone: _isSaved ? CoachingPillTone.green : CoachingPillTone.info,
                icon: _isSaved
                    ? Icons.check_circle_outline_rounded
                    : Icons.auto_awesome_rounded,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 12),
          if (savedBannerText != null) ...[
            Semantics(
              liveRegion: true,
              child: Container(
                key: const Key('ai-suggestion-saved-banner'),
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.success.withValues(alpha: isLight ? 0.12 : 0.16),
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                  border: Border.all(
                    color: colors.success.withValues(alpha: 0.42),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.check_circle_rounded,
                            size: 18,
                            color: colors.success,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            savedBannerText,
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
                    if ((_isWorkout && widget.onViewWorkout != null) ||
                        (!_isWorkout &&
                            widget.onViewMeal != null &&
                            _mealSave!.date.isNotEmpty)) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: Key(
                          _isWorkout
                              ? 'ai-view-workout-schedule-btn'
                              : 'ai-view-nutrition-btn',
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          foregroundColor: colors.success,
                          side: BorderSide(
                            color: colors.success.withValues(alpha: 0.55),
                          ),
                          backgroundColor: colors.metricPanelBg,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              MetaGymTheme.radiusInput,
                            ),
                          ),
                        ),
                        onPressed: () {
                          if (_isWorkout) {
                            widget.onViewWorkout?.call(
                              context,
                              _workoutSave!.date,
                            );
                          } else {
                            widget.onViewMeal?.call(context, _mealSave!.date);
                          }
                        },
                        icon: Icon(
                          _isWorkout
                              ? Icons.calendar_today_rounded
                              : Icons.restaurant_menu_rounded,
                          size: 16,
                        ),
                        label: Text(
                          _isWorkout ? 'Xem lịch tập' : 'Xem dinh dưỡng',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (_isWorkout)
            Row(
              children: [
                Expanded(
                  child: _HeroMetricTile(
                    value: '${workout!.exercises.length} bài',
                    label: 'Bài tập',
                    valueColor: colors.primaryText,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HeroMetricTile(
                    value: '$totalSets hiệp',
                    label: 'Tổng hiệp',
                    valueColor: colors.success,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HeroMetricTile(
                    value: 'Tự tập',
                    label: 'Phân loại',
                    valueColor: colors.reflection,
                  ),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: _HeroMetricTile(
                    value: '${meal!.totalCalories} kcal',
                    label: 'Tổng kcal',
                    valueColor: colors.success,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HeroMetricTile(
                    value: '${meal.meals.length} bữa',
                    label: 'Số bữa',
                    valueColor: colors.primaryText,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HeroMetricTile(
                    value: meal.proteinGrams > 0
                        ? '${meal.proteinGrams} g'
                        : 'Theo mục tiêu',
                    label: 'Đạm mục tiêu',
                    valueColor: colors.reflection,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildWorkoutExercisesCard(
    MetaGymColors colors,
    AiWorkoutSuggestion suggestion,
  ) {
    return MetaGymGlassCard(
      solid: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: MetaGymTheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'DANH SÁCH BÀI TẬP (${suggestion.exercises.length})',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < suggestion.exercises.length; i++) ...[
            Builder(
              builder: (context) {
                final ex = suggestion.exercises[i];
                final order = (i + 1).toString().padLeft(2, '0');
                return Container(
                  margin: EdgeInsets.only(
                    bottom: i == suggestion.exercises.length - 1 ? 0 : 8,
                  ),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.metricPanelBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.metricPanelBorder),
                  ),
                  child: Row(
                    children: [
                      CoachingPill(
                        label: order,
                        tone: CoachingPillTone.amber,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ex.name,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${ex.sets} hiệp · ${ex.reps}',
                              style: TextStyle(
                                color: colors.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMealsCard(MetaGymColors colors, AiMealSuggestion suggestion) {
    return MetaGymGlassCard(
      solid: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'CHI TIẾT CÁC BỮA ĂN',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < suggestion.meals.length; i++) ...[
            Builder(
              builder: (context) {
                final item = suggestion.meals[i];
                return Container(
                  margin: EdgeInsets.only(
                    bottom: i == suggestion.meals.length - 1 ? 0 : 8,
                  ),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.metricPanelBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.metricPanelBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: MetaGymIcon(
                          _mealAsset(item.mealType),
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.mealTypeLabel,
                              style: TextStyle(
                                color: colors.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.mealName,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (item.notes.trim().isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                item.notes.trim(),
                                style: TextStyle(
                                  color: colors.textWarmMuted,
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${item.estimatedCalories} kcal',
                        style: TextStyle(
                          color: colors.success,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNotesCard(MetaGymColors colors, String notes) {
    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.sticky_note_2_outlined,
              size: 16,
              color: colors.info,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ghi chú buổi tập',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  notes,
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomDock(MetaGymColors colors, {required double gutter}) {
    final saveLabel = _isWorkout
        ? (_saving
              ? 'Đang thêm…'
              : _savedWorkoutDate != null
              ? 'Đã thêm vào lịch ($_savedWorkoutDate)'
              : 'Đưa vào tập luyện')
        : (_saving
              ? 'Đang lưu…'
              : _mealSaved
              ? 'Đã thêm vào dinh dưỡng hôm nay'
              : 'Đưa vào dinh dưỡng hôm nay');

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.canvas.withValues(alpha: 0.0),
            colors.canvas.withValues(alpha: 0.90),
            colors.canvas,
          ],
          stops: const [0.0, 0.30, 1.0],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final requestEditButton = OutlinedButton(
                key: const Key('ai-request-edit-btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  backgroundColor: colors.metricPanelBg,
                  side: BorderSide(color: colors.metricPanelBorder),
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      MetaGymTheme.radiusInput,
                    ),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: _saving
                    ? null
                    : () => Navigator.of(
                        context,
                      ).pop(MemberAiSuggestionAction.requestEdit),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Nhờ AI chỉnh sửa',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              );
              final saveButton = FilledButton(
                key: Key(
                  _isWorkout
                      ? 'ai-add-workout-to-training-btn'
                      : 'ai-add-meal-to-nutrition-btn',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _isSaved
                      ? colors.success
                      : MetaGymTheme.brandOrangeAccessible,
                  disabledBackgroundColor: _isSaved
                      ? colors.success.withValues(alpha: 0.18)
                      : MetaGymTheme.primary.withValues(alpha: 0.45),
                  foregroundColor: MetaGymTheme.onPrimary,
                  disabledForegroundColor: _isSaved
                      ? colors.success
                      : Colors.white70,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      MetaGymTheme.radiusInput,
                    ),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: (_saving || _isSaved) ? null : _handleSave,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(saveLabel, maxLines: 1, softWrap: false),
                ),
              );
              if (constraints.maxWidth < 300) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    requestEditButton,
                    const SizedBox(height: 8),
                    saveButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: requestEditButton),
                  const SizedBox(width: 10),
                  Expanded(child: saveButton),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HeroMetricTile extends StatelessWidget {
  const _HeroMetricTile({
    required this.value,
    required this.label,
    required this.valueColor,
  });

  final String value;
  final String label;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return MetaGymMetricPanel(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: valueColor,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
