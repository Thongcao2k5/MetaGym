import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/plan_exercise_detail_page.dart';
import 'package:url_launcher/url_launcher.dart';

String _mealAssetFor(String mealType) => switch (mealType) {
  'BREAKFAST' => MetaGymIcons.mealBreakfast,
  'LUNCH' => MetaGymIcons.mealLunch,
  'DINNER' => MetaGymIcons.mealDinner,
  _ => MetaGymIcons.mealSnack,
};

IconData trainingSessionPeriodIcon(TrainingSessionPeriod? period) =>
    switch (period) {
      TrainingSessionPeriod.morning => Icons.wb_sunny_outlined,
      TrainingSessionPeriod.noon => Icons.light_mode_rounded,
      TrainingSessionPeriod.afternoon => Icons.wb_twilight_rounded,
      TrainingSessionPeriod.evening => Icons.nights_stay_outlined,
      null => Icons.schedule_rounded,
    };

class TrainingPlanContent extends StatefulWidget {
  const TrainingPlanContent({
    required this.plan,
    this.memberName,
    this.catalogById = const {},
    this.showMeals = false,
    this.useSolidGlassFallback = false,
    this.onAddSessionForDate,
    this.onSelectDate,
    this.weekStart,
    this.afterCalendar = const [],
    super.key,
  });

  final TrainingPlan plan;
  final ValueChanged<DateTime>? onSelectDate;
  final String? weekStart;
  final List<Widget> afterCalendar;
  final String? memberName;
  final Map<String, CatalogItem> catalogById;
  final bool showMeals;
  final bool useSolidGlassFallback;
  final void Function(DateTime date, TrainingSessionPeriod suggestedPeriod)?
  onAddSessionForDate;

  @override
  State<TrainingPlanContent> createState() => _TrainingPlanContentState();
}

class _TrainingPlanContentState extends State<TrainingPlanContent> {
  late DateTime _selectedDate = _resolveInitialSelectedDate(widget.plan);
  MetaGymCalendarMode _calendarMode = MetaGymCalendarMode.week;

  @override
  void didUpdateWidget(covariant TrainingPlanContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.weekStart != widget.weekStart ||
        oldWidget.plan.id != widget.plan.id ||
        oldWidget.plan.days.length != widget.plan.days.length) {
      _selectedDate = _resolveInitialSelectedDate(widget.plan);
    }
  }

  DateTime _resolveInitialSelectedDate(TrainingPlan plan) {
    final today = metaGymDateOnly(DateTime.now());
    if (widget.weekStart != null &&
        WeeklyPlanDates.weekStartForDate(today) != widget.weekStart) {
      return DateTime.parse(widget.weekStart!);
    }
    final activeToday = plan
        .daysForDate(today)
        .any((day) => day.hasWorkoutExercises);
    if (activeToday || plan.days.isEmpty) {
      return today;
    }
    final firstWorkout =
        plan.days.where((day) => day.hasWorkoutExercises).firstOrNull ??
        plan.days.first;
    return _anchorDateForDay(firstWorkout, reference: today);
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _openExerciseDetail(
    TrainingDay day,
    TrainingExercise exercise,
    int orderNumber,
    CatalogItem? catalogItem,
  ) {
    MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(
        builder: (_) => PlanExerciseDetailPage(
          exercise: exercise,
          orderNumber: orderNumber,
          sessionTitle: day.title,
          sessionScheduleBadge: day.sessionScheduleBadge,
          catalogItem: catalogItem,
          useSolidGlassFallback: widget.useSolidGlassFallback,
        ),
      ),
    );
  }

  DateTime _anchorDateForDay(TrainingDay day, {DateTime? reference}) {
    final raw = day.scheduledDate;
    if (raw != null && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return metaGymDateOnly(parsed);
    }
    final base = metaGymDateOnly(reference ?? _selectedDate);
    final monday = base.subtract(Duration(days: base.weekday - 1));
    final weekdayOffset = (day.recurringWeekday - 1) % DateTime.daysPerWeek;
    return monday.add(Duration(days: weekdayOffset));
  }

  String _dateHeading(DateTime date) {
    final today = metaGymDateOnly(DateTime.now());
    final weekday = date.weekday == 7 ? 'Chủ nhật' : 'Thứ ${date.weekday + 1}';
    final dmy =
        '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
    return metaGymIsoDate(date) == metaGymIsoDate(today)
        ? 'Hôm nay · $weekday, $dmy'
        : '$weekday · $dmy';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final plan = widget.plan;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plan.days.isEmpty)
          _message(
            colors,
            icon: Icons.calendar_today_outlined,
            title: 'Chưa có lịch tập',
            body: 'Giáo trình chưa có ngày tập nào.',
          )
        else
          _buildTrainingSection(colors, plan),
      ],
    );
  }

  Widget _buildTrainingSection(MetaGymColors colors, TrainingPlan plan) {
    final visibleDays = metaGymVisibleCalendarDays(
      _selectedDate,
      _calendarMode,
    );
    var activeDaysInPeriod = 0;
    for (final day in visibleDays) {
      if (_calendarMode == MetaGymCalendarMode.month &&
          day.month != _selectedDate.month) {
        continue;
      }
      if (plan.daysForDate(day).any((item) => item.hasWorkoutExercises)) {
        activeDaysInPeriod++;
      }
    }

    final weeklyDaysCount = plan.days
        .where((day) => day.hasWorkoutExercises)
        .map((day) => day.recurringWeekday)
        .toSet()
        .length;
    final selectedDays = plan
        .daysForDate(_selectedDate)
        .where((day) => day.hasWorkoutExercises)
        .toList();
    final selectedExercises = selectedDays.fold<int>(
      0,
      (sum, day) => sum + day.effectiveExercises.length,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetaGymScheduleCalendar(
          selectedDate: _selectedDate,
          mode: _calendarMode,
          onSelectDate: (date) {
            widget.onSelectDate?.call(date);
            if (widget.weekStart == null ||
                WeeklyPlanDates.weekStartForDate(date) == widget.weekStart) {
              setState(() => _selectedDate = date);
            }
          },
          onModeChanged: (mode) => setState(() => _calendarMode = mode),
          badgeCountForDay: (day) => plan
              .daysForDate(day)
              .fold<int>(0, (sum, item) => sum + item.effectiveExercises.length)
              .clamp(0, 3),
          badgeColorForDay: (_) => colors.success,
          stats: [
            MetaGymCalendarStat(
              label: WeeklyPlanDates.statPeriodLabelVi(
                _selectedDate,
                isWeekMode: _calendarMode == MetaGymCalendarMode.week,
              ),
              value: '$activeDaysInPeriod ngày',
              accent: colors.primaryText,
            ),
            MetaGymCalendarStat(
              label: 'Lịch tuần',
              value: '$weeklyDaysCount/7',
              accent: colors.success,
            ),
            MetaGymCalendarStat(
              label: 'Bài tập',
              value: '$selectedExercises bài',
              accent: colors.reflection,
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...widget.afterCalendar,
        if (selectedDays.isEmpty) ...[
          _buildRestDayCard(colors, plan),
          if (widget.onAddSessionForDate != null) ...[
            const SizedBox(height: 10),
            _buildAddSessionCta(
              colors,
              selectedDays,
              overridePeriod: TrainingSessionPeriod.morning,
            ),
          ],
        ] else ...[
          for (var s = 0; s < selectedDays.length; s++) ...[
            if (s > 0) const SizedBox(height: 16),
            _buildSessionGroupCard(
              colors,
              selectedDays[s],
              sessionNumber: selectedDays.length > 1 ? s + 1 : null,
            ),
          ],
          if (widget.onAddSessionForDate != null &&
              selectedDays.length < 4) ...[
            const SizedBox(height: 12),
            _buildAddSessionCta(colors, selectedDays),
          ],
        ],
      ],
    );
  }

  Widget _buildAddSessionCta(
    MetaGymColors colors,
    List<TrainingDay> existingSessions, {
    TrainingSessionPeriod? overridePeriod,
  }) {
    final suggested =
        overridePeriod ??
        TrainingSessionPeriod.suggestNext(
          existingSessions.map((day) => day.effectiveSessionPeriod),
        );
    return OutlinedButton.icon(
      key: const Key('plan-detail-add-session-btn'),
      onPressed: () =>
          widget.onAddSessionForDate?.call(_selectedDate, suggested),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.primaryText,
        backgroundColor: colors.metricPanelBg,
        side: BorderSide(
          color: MetaGymTheme.brandOrange.withValues(alpha: 0.48),
        ),
        minimumSize: const Size(double.infinity, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      icon: MetaGymIcon(
        MetaGymIcons.commonAdd,
        size: 16,
        color: colors.primaryText,
      ),
      label: Text(
        'Thêm ${suggested.label.toLowerCase()} (${suggested.defaultTime})',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildRestDayCard(MetaGymColors colors, TrainingPlan plan) {
    final firstTrainingDay = plan.days
        .where((day) => day.hasWorkoutExercises)
        .firstOrNull;
    return MetaGymGlassCard(
      solid: widget.useSolidGlassFallback,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.self_improvement_rounded,
                size: 24,
                color: colors.reflection,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Ngày nghỉ phục hồi',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Không có buổi tập trong giáo án vào ${_dateHeading(_selectedDate).toLowerCase()}. Nghỉ ngơi đủ giấc hoặc chuyển tới buổi tập trong tuần.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          if (firstTrainingDay != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => setState(
                () => _selectedDate = _anchorDateForDay(firstTrainingDay),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.primaryText,
                side: BorderSide(
                  color: MetaGymTheme.brandOrange.withValues(alpha: 0.45),
                ),
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.event_available_rounded, size: 18),
              label: Text(
                'Tới buổi tập gần nhất: ${firstTrainingDay.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSessionGroupCard(
    MetaGymColors colors,
    TrainingDay day, {
    int? sessionNumber,
  }) {
    final exercises = day.effectiveExercises;
    final targetMuscles = exercises
        .expand(
          (e) =>
              (e.isCustom
                  ? null
                  : widget.catalogById[e.exerciseId]?.targetMuscles) ??
              const <String>[],
        )
        .toList();
    final dayFocuses = resolveMuscleFocusSet(
      day.title,
      exerciseNames: exercises.map((e) => e.exerciseName).toList(),
      targetMuscles: targetMuscles,
      explicitKey: day.explicitFocusKey,
    );
    final totalSets = exercises.fold<int>(0, (sum, e) => sum + (e.sets ?? 0));
    final visibleNotes = day.displayNotes;
    final dayLinks = extractExternalUrls(visibleNotes);
    final scheduleBadge =
        day.sessionScheduleBadge ??
        (sessionNumber != null ? 'Buổi $sessionNumber' : 'Buổi tập');
    final period = day.effectiveSessionPeriod;

    return MetaGymGlassCard(
      solid: widget.useSolidGlassFallback,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.chipActiveBg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.42),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      trainingSessionPeriodIcon(period),
                      size: 14,
                      color: MetaGymTheme.brandOrange,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      scheduleBadge,
                      style: TextStyle(
                        color: colors.primaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _dateHeading(_selectedDate).toUpperCase(),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              MuscleAnatomyTile(
                focuses: dayFocuses,
                width: hasDualMuscleView(dayFocuses) ? 70 : 56,
                height: 68,
                selected: dayFocuses.isNotEmpty,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      day.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${exercises.length} bài tập${totalSets > 0 ? ' · $totalSets hiệp/buổi' : ' trong giáo án'}',
                      style: TextStyle(
                        color: colors.textWarmMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                    if (dayFocuses.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.metricPanelBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: colors.metricPanelBorder),
                        ),
                        child: Text(
                          '${summarizeMuscleFocuses(dayFocuses)} · ${muscleViewOrientationLabel(dayFocuses)}',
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
          if (visibleNotes != null) ...[
            const SizedBox(height: 12),
            _buildNote(colors, visibleNotes),
          ],
          if (dayLinks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final url in dayLinks)
                  _buildExternalLinkButton(colors, url: url),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Divider(color: colors.border.withValues(alpha: 0.7), height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: MetaGymTheme.brandOrange,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'DANH SÁCH BÀI TẬP (${exercises.length})',
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: MetaGymTheme.brandOrange.withValues(alpha: 0.34),
                  width: 2,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < exercises.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _buildExerciseCard(colors, day, exercises[i], i + 1),
                ],
              ],
            ),
          ),
          if (widget.showMeals) ..._buildMealsSection(colors, day),
        ],
      ),
    );
  }

  Widget _buildExerciseCard(
    MetaGymColors colors,
    TrainingDay day,
    TrainingExercise exercise,
    int number,
  ) {
    final catalogItem = exercise.isCustom
        ? null
        : widget.catalogById[exercise.exerciseId];
    final exerciseFocuses = resolveMuscleFocusSet(
      exercise.exerciseName,
      targetMuscles: catalogItem?.targetMuscles ?? const [],
    );
    final hasVideo =
        (!exercise.isCustom &&
            catalogItem?.videoUrl?.trim().isNotEmpty == true) ||
        exercise.videoUrl?.trim().isNotEmpty == true ||
        extractExternalUrls(exercise.notes).isNotEmpty;

    return Material(
      color: Colors.transparent,
      child: MetaGymTap(
        key: Key('plan-exercise-card-${exercise.exerciseId}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openExerciseDetail(day, exercise, number, catalogItem),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: colors.metricPanelBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.metricPanelBorder),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              MuscleAnatomyTile(
                focuses: exerciseFocuses,
                width: 42,
                height: 50,
                selected: exerciseFocuses.isNotEmpty,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.chipActiveBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: MetaGymTheme.brandOrange.withValues(
                                alpha: 0.36,
                              ),
                            ),
                          ),
                          child: Text(
                            number.toString().padLeft(2, '0'),
                            style: TextStyle(
                              color: colors.primaryText,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFeatures: MetaGymTheme.tabularFigures,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            exercise.exerciseName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (exercise.isCustom) ...[
                          const SizedBox(width: 6),
                          _smallChip(colors, 'Tự nhập'),
                        ],
                      ],
                    ),
                    if (exercise.prescription.isNotEmpty || hasVideo) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          if (exercise.prescription.isNotEmpty)
                            Flexible(
                              child: Text(
                                exercise.prescription,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.primaryText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ),
                          if (hasVideo) ...[
                            if (exercise.prescription.isNotEmpty)
                              const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.chipActiveBg,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: MetaGymTheme.brandOrange.withValues(
                                    alpha: 0.36,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_circle_outline_rounded,
                                    size: 12,
                                    color: colors.primaryText,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Video',
                                    style: TextStyle(
                                      color: colors.primaryText,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              MetaGymIcon(
                MetaGymIcons.commonChevronRight,
                size: 18,
                color: colors.textWarmMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExternalLinkButton(
    MetaGymColors colors, {
    required String url,
    Key? key,
  }) {
    final host = Uri.tryParse(url)?.host ?? 'Link';
    return OutlinedButton.icon(
      key: key,
      onPressed: () => _openExternalUrl(url),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.reflection,
        backgroundColor: colors.metricPanelBg,
        side: BorderSide(color: colors.metricPanelBorder),
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      icon: const Icon(Icons.open_in_new_rounded, size: 17),
      label: Text(
        'Mở video tham khảo ($host)',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  List<Widget> _buildMealsSection(MetaGymColors colors, TrainingDay day) => [
    const SizedBox(height: 4),
    Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Lịch ăn',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            '${day.meals.length} bữa',
            style: TextStyle(
              color: colors.success,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: MetaGymTheme.tabularFigures,
            ),
          ),
        ],
      ),
    ),
    if (day.meals.isEmpty)
      MetaGymGlassCard(
        solid: widget.useSolidGlassFallback,
        padding: const EdgeInsets.all(14),
        child: Text(
          'Coach chưa xếp lịch ăn cho ngày này.',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      )
    else
      MetaGymGlassCard(
        solid: widget.useSolidGlassFallback,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var m = 0; m < day.meals.length; m++) ...[
              if (m > 0)
                Divider(
                  color: colors.border.withValues(alpha: 0.6),
                  height: 16,
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.success.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: MetaGymIcon(
                      _mealAssetFor(day.meals[m].mealType),
                      size: 18,
                      color: colors.success,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${day.meals[m].typeLabel}${day.meals[m].scheduledTime == null ? '' : ' · ${day.meals[m].scheduledTime}'}',
                          style: TextStyle(
                            color: colors.textWarmMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: MetaGymTheme.tabularFigures,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          day.meals[m].title,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (day.meals[m].notes?.trim().isNotEmpty == true) ...[
                          const SizedBox(height: 2),
                          Text(
                            day.meals[m].notes!.trim(),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
  ];

  Widget _message(
    MetaGymColors colors, {
    required IconData icon,
    required String title,
    required String body,
  }) => MetaGymGlassCard(
    solid: widget.useSolidGlassFallback,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MetaGymResolvedIcon(icon, size: 24, fallbackColor: colors.reflection),
        const SizedBox(height: 10),
        Text(
          title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          body,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 13,
            height: 1.45,
          ),
        ),
      ],
    ),
  );

  Widget _buildNote(MetaGymColors colors, String value) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: colors.metricPanelBg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: colors.metricPanelBorder),
    ),
    child: Text(
      value,
      style: TextStyle(color: colors.textSecondary, fontSize: 12, height: 1.45),
    ),
  );

  Widget _smallChip(MetaGymColors colors, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: colors.metricPanelBg,
      border: Border.all(color: colors.metricPanelBorder),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        fontFeatures: MetaGymTheme.tabularFigures,
      ),
    ),
  );
}
