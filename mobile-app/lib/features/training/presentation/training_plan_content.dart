import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';

String _mealAssetFor(String mealType) => switch (mealType) {
  'BREAKFAST' => MetaGymIcons.mealBreakfast,
  'LUNCH' => MetaGymIcons.mealLunch,
  'DINNER' => MetaGymIcons.mealDinner,
  _ => MetaGymIcons.mealSnack,
};

class TrainingPlanContent extends StatefulWidget {
  const TrainingPlanContent({
    required this.plan,
    this.memberName,
    this.showMeals = false,
    this.useSolidGlassFallback = false,
    super.key,
  });

  final TrainingPlan plan;
  final String? memberName;
  final bool showMeals;
  final bool useSolidGlassFallback;

  @override
  State<TrainingPlanContent> createState() => _TrainingPlanContentState();
}

class _TrainingPlanContentState extends State<TrainingPlanContent> {
  bool _heroExpanded = false;
  late DateTime _selectedDate = _resolveInitialSelectedDate(widget.plan);
  MetaGymCalendarMode _calendarMode = MetaGymCalendarMode.week;

  @override
  void didUpdateWidget(covariant TrainingPlanContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan.id != widget.plan.id ||
        oldWidget.plan.days.length != widget.plan.days.length) {
      _selectedDate = _resolveInitialSelectedDate(widget.plan);
    }
  }

  DateTime _resolveInitialSelectedDate(TrainingPlan plan) {
    final today = metaGymDateOnly(DateTime.now());
    if (plan.dayForDate(today) != null || plan.days.isEmpty) {
      return today;
    }
    return _anchorDateForDay(plan.days.first, reference: today);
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

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return 'HV';
    return parts.length > 1
        ? '${parts.first[0]}${parts.last[0]}'.toUpperCase()
        : name.substring(0, name.length.clamp(0, 2)).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final plan = widget.plan;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeroCard(colors, plan),
        const SizedBox(height: 10),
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

  Widget _buildHeroCard(MetaGymColors colors, TrainingPlan plan) {
    final statusColor = switch (plan.status) {
      'ACTIVE' => colors.success,
      'DRAFT' => colors.warning,
      'ARCHIVED' => colors.reflection,
      _ => colors.textSecondary,
    };
    final totalExercises = plan.days.fold<int>(
      0,
      (sum, day) => sum + day.exercises.length,
    );
    final weeklyDaysCount = plan.days
        .where((day) => day.exercises.isNotEmpty)
        .map((day) => day.recurringWeekday)
        .toSet()
        .length;
    final memberName = widget.memberName?.trim();

    return MetaGymHeroGlassCard(
      useSolidFallback: widget.useSolidGlassFallback,
      padding: const EdgeInsets.all(14),
      child: Material(
        color: Colors.transparent,
        child: Semantics(
          button: true,
          expanded: _heroExpanded,
          label:
              '${_heroExpanded ? 'Thu gọn' : 'Mở rộng'} thông tin giáo trình',
          child: MetaGymTap(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _heroExpanded = !_heroExpanded),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: MetaGymTheme.brandOrange.withValues(
                            alpha: 0.16,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: MetaGymTheme.brandOrange.withValues(
                              alpha: 0.42,
                            ),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const MetaGymSvgIcon(
                          MetaGymIcons.actionCurriculum,
                          size: 20,
                          fallbackIcon: Icons.menu_book_rounded,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              plan.title,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 16,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${plan.statusLabel} · Phiên bản ${plan.version}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      MetaGymResolvedIcon(
                        _heroExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 24,
                        fallbackColor: colors.textPrimary,
                      ),
                    ],
                  ),
                ),
                if (_heroExpanded) ...[
                  if (plan.goal?.trim().isNotEmpty == true) ...[
                    const SizedBox(height: 10),
                    Text(
                      plan.goal!.trim(),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Divider(
                    color: colors.border.withValues(alpha: 0.7),
                    height: 1,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (memberName != null && memberName.isNotEmpty) ...[
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: MetaGymTheme.coachAvatarBackground,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            _initials(memberName),
                            style: const TextStyle(
                              color: MetaGymTheme.coachAvatarForeground,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            memberName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      const SizedBox(width: 8),
                      _smallChip(
                        colors,
                        '$weeklyDaysCount/7 ngày tập · $totalExercises bài',
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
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
      final mapped = plan.dayForDate(day);
      if (mapped != null && mapped.exercises.isNotEmpty) {
        activeDaysInPeriod++;
      }
    }

    final weeklyDaysCount = plan.days
        .where((day) => day.exercises.isNotEmpty)
        .map((day) => day.recurringWeekday)
        .toSet()
        .length;
    final selectedDay = plan.dayForDate(_selectedDate);
    final selectedExercises = selectedDay?.exercises.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetaGymScheduleCalendar(
          selectedDate: _selectedDate,
          mode: _calendarMode,
          onSelectDate: (date) => setState(() => _selectedDate = date),
          onModeChanged: (mode) => setState(() => _calendarMode = mode),
          badgeCountForDay: (day) =>
              (plan.dayForDate(day)?.exercises.length ?? 0).clamp(0, 3),
          badgeColorForDay: (_) => colors.success,
          stats: [
            MetaGymCalendarStat(
              label: _calendarMode == MetaGymCalendarMode.week
                  ? 'Tuần này'
                  : 'Tháng này',
              value: '$activeDaysInPeriod buổi',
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
        if (selectedDay == null || selectedDay.exercises.isEmpty)
          _buildRestDayCard(colors, plan)
        else ...[
          _buildDayFocusCard(colors, selectedDay),
          const SizedBox(height: 10),
          for (final (index, exercise) in selectedDay.exercises.indexed)
            _buildExerciseCard(colors, exercise, index + 1),
          if (widget.showMeals) ..._buildMealsSection(colors, selectedDay),
        ],
      ],
    );
  }

  Widget _buildRestDayCard(MetaGymColors colors, TrainingPlan plan) {
    final firstTrainingDay = plan.days
        .where((day) => day.exercises.isNotEmpty)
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

  Widget _buildDayFocusCard(MetaGymColors colors, TrainingDay day) {
    final dayFocuses = resolveMuscleFocusSet(
      day.title,
      exerciseNames: day.exercises.map((e) => e.exerciseName).toList(),
    );
    final totalSets = day.exercises.fold<int>(
      0,
      (sum, e) => sum + (e.sets ?? 0),
    );
    return MetaGymGlassCard(
      solid: widget.useSolidGlassFallback,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              MuscleAnatomyTile(
                focuses: dayFocuses,
                width: 56,
                height: 68,
                selected: dayFocuses.isNotEmpty,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _dateHeading(_selectedDate).toUpperCase(),
                      style: TextStyle(
                        color: colors.primaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      day.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${day.exercises.length} bài tập${totalSets > 0 ? ' · $totalSets hiệp/ngày' : ' trong giáo án'}',
                      style: TextStyle(
                        color: colors.textWarmMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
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
                          '${summarizeMuscleFocuses(dayFocuses)} · ${isPosteriorMuscleView(dayFocuses) ? 'Mặt sau' : 'Mặt trước'}',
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
          if (day.notes?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 12),
            _buildNote(colors, day.notes!.trim()),
          ],
        ],
      ),
    );
  }

  Widget _buildExerciseCard(
    MetaGymColors colors,
    TrainingExercise exercise,
    int number,
  ) {
    final exerciseFocuses = resolveMuscleFocusSet(exercise.exerciseName);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MetaGymGlassCard(
        solid: widget.useSolidGlassFallback,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                MuscleAnatomyTile(
                  focuses: exerciseFocuses,
                  width: 48,
                  height: 58,
                  selected: exerciseFocuses.isNotEmpty,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _smallChip(colors, number.toString().padLeft(2, '0')),
                          if (exerciseFocuses.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceRaised,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: colors.metricPanelBorder,
                                ),
                              ),
                              child: Text(
                                summarizeMuscleFocuses(exerciseFocuses),
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        exercise.exerciseName,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (exercise.prescription.isNotEmpty ||
                exercise.restSeconds != null ||
                exercise.weightGuidance?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (exercise.prescription.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.chipActiveBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: MetaGymTheme.brandOrange.withValues(
                            alpha: 0.35,
                          ),
                        ),
                      ),
                      child: Text(
                        exercise.prescription,
                        style: TextStyle(
                          color: colors.primaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                    ),
                  if (exercise.restSeconds != null)
                    _smallChip(colors, 'Nghỉ ${exercise.restSeconds} giây'),
                  if (exercise.weightGuidance?.trim().isNotEmpty == true)
                    _smallChip(
                      colors,
                      'Mức tạ ${exercise.weightGuidance!.trim()}',
                    ),
                ],
              ),
            ],
            if (exercise.instructions?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 10),
              _buildLabeledNote(
                colors,
                label: 'Hướng dẫn thực hiện',
                value: exercise.instructions!.trim(),
              ),
            ],
            if (exercise.safetyNotes?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.warning.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MetaGymIcon(
                      MetaGymIcons.exerciseSafetyShield,
                      size: 16,
                      color: colors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Lưu ý an toàn: ${exercise.safetyNotes!.trim()}',
                        style: TextStyle(
                          color: colors.warning,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (exercise.notes?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 10),
              _buildLabeledNote(
                colors,
                label: 'Ghi chú chi tiết từ Coach',
                value: exercise.notes!.trim(),
              ),
            ],
          ],
        ),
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
      style: TextStyle(
        color: colors.textSecondary,
        fontSize: 12,
        height: 1.45,
      ),
    ),
  );

  Widget _buildLabeledNote(
    MetaGymColors colors, {
    required String label,
    required String value,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: colors.metricPanelBg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: colors.metricPanelBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 12,
            height: 1.45,
          ),
        ),
      ],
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
