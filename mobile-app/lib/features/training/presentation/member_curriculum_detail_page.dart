import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';
import 'package:meta_gym_app/features/catalog/data/catalog_service.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/coaching/data/member_coaching_service.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_page.dart';
import 'package:meta_gym_app/features/training/data/member_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/member_coach_nutrition_page.dart';
import 'package:meta_gym_app/features/training/presentation/plan_exercise_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/training_plan_content.dart'
    show trainingSessionPeriodIcon;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Read-only Member view of the Coach's weekly workout curriculum using the
/// shared compact Week/Month Hero Calendar without legacy "Ngày 1/2" chips.
class MemberCurriculumDetailPage extends StatefulWidget {
  const MemberCurriculumDetailPage({
    this.id,
    required this.service,
    this.initialWeekStart,
    this.initialPlanId,
    super.key,
  });

  final String? id;
  final MemberTrainingService service;
  final String? initialWeekStart;
  final String? initialPlanId;

  @override
  State<MemberCurriculumDetailPage> createState() =>
      _MemberCurriculumDetailPageState();
}

class _MemberCurriculumDetailPageState
    extends State<MemberCurriculumDetailPage> {
  TrainingPlan? _plan;
  List<TrainingPlan> _history = const [];
  Map<String, CatalogItem> _catalogById = const {};
  String? _error;
  bool _loading = true;
  bool _paused = false;

  DateTime _selectedDate = metaGymDateOnly(DateTime.now());
  MetaGymCalendarMode _calendarMode = MetaGymCalendarMode.week;
  late String _weekStart;
  DateTime? _pendingSelectedDate;
  int _loadSeq = 0;

  String? _normalizeWeekParam(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final parsed = WeeklyPlanDates.parseIsoDate(trimmed);
    if (parsed == null) return null;
    return WeeklyPlanDates.weekStartForDate(parsed);
  }

  @override
  void initState() {
    super.initState();
    final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
    _weekStart =
        _normalizeWeekParam(widget.initialWeekStart) ?? currentWeek;
    _selectedDate = _weekStart == currentWeek
        ? metaGymDateOnly(DateTime.now())
        : DateTime.parse('${_weekStart}T00:00:00');
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant MemberCurriculumDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextWeek = _normalizeWeekParam(widget.initialWeekStart);
    if (nextWeek != null && nextWeek != _weekStart) {
      _onWeekChanged(nextWeek);
    } else if (widget.initialPlanId != oldWidget.initialPlanId ||
        widget.id != oldWidget.id) {
      _load();
    }
  }

  void _onWeekChanged(String nextWeekStart, {DateTime? selectedDate}) {
    if (nextWeekStart == _weekStart) {
      if (selectedDate != null) {
        _pendingSelectedDate = metaGymDateOnly(selectedDate);
        setState(() => _selectedDate = _pendingSelectedDate!);
      }
      return;
    }
    final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
    final nextDate = selectedDate != null
        ? metaGymDateOnly(selectedDate)
        : nextWeekStart == currentWeek
        ? metaGymDateOnly(DateTime.now())
        : DateTime.parse('${nextWeekStart}T00:00:00');
    _pendingSelectedDate = selectedDate != null ? nextDate : null;
    setState(() {
      _weekStart = nextWeekStart;
      _plan = null;
      _history = const [];
      _error = null;
      _selectedDate = nextDate;
    });
    _load();
  }

  T? _optional<T>() {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final requestSeq = ++_loadSeq;
    final targetWeek = _weekStart;
    setState(() {
      _loading = true;
      _error = null;
      _paused = false;
      if (widget.id == null) _history = const [];
    });
    try {
      final plan = widget.id == null
          ? await widget.service.getActive(weekStart: targetWeek)
          : await widget.service.getPlan(widget.id!);
      if (!mounted || requestSeq != _loadSeq) return;
      if (widget.id == null) {
        final history = await widget.service.getHistory(weekStart: targetWeek);
        if (!mounted || requestSeq != _loadSeq) return;
        setState(
          () => _history = history
              .where((item) => item.status == 'ARCHIVED' && item.id != plan?.id)
              .toList(),
        );
      }
      if (plan == null) {
        _pendingSelectedDate = null;
        setState(() => _plan = null);
        return;
      }
      if (plan.status != 'ACTIVE' && plan.status != 'ARCHIVED') {
        _pendingSelectedDate = null;
        setState(() => _error = 'Không tìm thấy giáo trình của bạn.');
        return;
      }
      final explicitDate = _pendingSelectedDate;
      _pendingSelectedDate = null;
      final initialDate = explicitDate ?? _resolveInitialSelectedDate(plan);
      setState(() {
        _plan = plan;
        _selectedDate = initialDate;
      });

      if (!mounted) return;
      final catalogService = _optional<CatalogService>();
      if (catalogService != null) {
        try {
          final catalog = await catalogService.getExercises();
          if (mounted) {
            setState(() {
              _catalogById = {for (final item in catalog) item.id: item};
            });
          }
        } catch (_) {}
      }

      if (!mounted) return;
      final coaching = _optional<MemberCoachingService>();
      if (coaching != null) {
        try {
          final relationship = await coaching.getCurrentRelationship();
          if (mounted) {
            setState(() {
              _paused =
                  plan.status == 'ACTIVE' &&
                  relationship?.coachId == plan.coachId &&
                  relationship?.status == 'PAUSED';
            });
          }
        } catch (_) {
          // Curriculum remains readable when Coach metadata is unavailable.
        }
      }
    } on ApiException catch (error) {
      if (mounted && requestSeq == _loadSeq) setState(() => _error = error.message);
    } catch (_) {
      if (mounted && requestSeq == _loadSeq) {
        setState(() => _error = 'Không tải được giáo trình.');
      }
    } finally {
      if (mounted && requestSeq == _loadSeq) setState(() => _loading = false);
    }
  }

  DateTime _resolveInitialSelectedDate(TrainingPlan plan) {
    final anchorWeek = widget.id == null
        ? DateTime.parse('${plan.weekStart ?? _weekStart}T00:00:00')
        : null;
    final today = metaGymDateOnly(DateTime.now());
    final reference = anchorWeek != null
        ? ((today.isAtSameMomentAs(anchorWeek) ||
                (today.isAfter(anchorWeek) &&
                    today.isBefore(anchorWeek.add(const Duration(days: 7)))))
            ? today
            : anchorWeek)
        : today;
    final hasRef = plan.daysForDate(reference).isNotEmpty;
    if (hasRef || plan.days.isEmpty) {
      return reference;
    }
    final firstWorkout =
        plan.days.where((day) => day.hasWorkoutExercises).firstOrNull ??
        plan.days.first;
    return _anchorDateForDay(firstWorkout, reference: reference);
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
    final weekdayOffset = (day.dayNumber - 1) % DateTime.daysPerWeek;
    return monday.add(Duration(days: weekdayOffset));
  }

  int _weekdayOf(TrainingDay day) => day.recurringWeekday;

  MetaGymPalette get _palette => MetaGymTheme.paletteOf(context);
  MetaGymColors get _colors => MetaGymColors.of(context);

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: _palette.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const MetaGymBackground(),
            SafeArea(
              bottom: false,
              child: RefreshIndicator(
                color: MetaGymTheme.brandOrange,
                backgroundColor: _colors.surface,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    MediaQuery.paddingOf(context).bottom + 36,
                  ),
                  children: [
                    _header(context),
                    if (widget.id == null) ...[
                      const SizedBox(height: 12),
                      _buildCalendar(plan),
                    ],
                    const SizedBox(height: 12),
                    if (_loading && plan == null)
                      widget.id == null
                          ? MetaGymGlassCard(
                              solid: false,
                              padding: const EdgeInsets.all(16),
                              child: const MetaGymCardStackSkeleton(
                                lineCount: 3,
                              ),
                            )
                          : const MetaGymCalendarPageSkeleton()
                    else if (_error != null)
                      _message(
                        icon: Icons.error_outline_rounded,
                        title: 'Chưa tải được giáo trình',
                        body: _error!,
                        action: FilledButton.icon(
                          onPressed: _load,
                          style: FilledButton.styleFrom(
                            backgroundColor: MetaGymTheme.brandOrange,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(120, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const MetaGymSvgIcon(
                            MetaGymIcons.commonRefresh,
                            size: 18,
                            fallbackIcon: Icons.refresh_rounded,
                          ),
                          label: const Text(
                            'Thử lại',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      )
                    else if (plan == null) ...[
                      _emptyHero(),
                      const SizedBox(height: 12),
                      _message(
                        icon: Icons.fitness_center_outlined,
                        title: 'Chưa có kế hoạch tập luyện',
                        body: widget.id == null
                            ? 'Tuần ${WeeklyPlanDates.formatRangeVi(_weekStart)} chưa có giáo trình được Coach công bố. Khi Coach gửi, nội dung sẽ xuất hiện tại đây.'
                            : 'Coach chưa gửi giáo trình tập luyện cho bạn. Khi Coach công bố, nội dung sẽ xuất hiện tại đây.',
                      ),
                    ] else ...[
                      if (_paused) ...[
                        _pausedNotice(),
                        const SizedBox(height: 10),
                      ],
                      _training(plan),
                    ],
                    if (!_loading && _error == null && _history.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _archivedPlans(),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final hasApi = _optional<ApiClient>() != null;
    return Row(
      children: [
        if (canPop) ...[
          MetaGymCircleIconButton(
            svgAsset: MetaGymIcons.commonBack,
            icon: Icons.arrow_back_rounded,
            tooltip: 'Quay lại',
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Text(
            'Giáo trình tập luyện',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _palette.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              height: 1.2,
            ),
          ),
        ),
        if (widget.id == null && hasApi) ...[
          const SizedBox(width: 8),
          MetaGymCircleIconButton(
            svgAsset: MetaGymIcons.actionNutrition,
            icon: Icons.restaurant_menu_rounded,
            tooltip: 'Thực đơn Coach',
            onTap: () => MetaGymNavigation.pushOnce<void>(
              context,
              MetaGymPageRoute(
                builder: (_) =>
                    MemberCoachNutritionPage(initialWeekStart: _weekStart),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _emptyHero() => MetaGymHeroGlassCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _status('Chờ Coach', _palette.warning),
        const SizedBox(height: 12),
        Text(
          'Chưa có giáo trình',
          style: TextStyle(
            color: _palette.textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Coach sẽ công bố lịch tập và hệ thống bài tập hằng tuần phù hợp với mục tiêu của bạn.',
          style: TextStyle(
            color: _palette.textSecondary,
            fontSize: 13.5,
            height: 1.45,
          ),
        ),
      ],
    ),
  );

  Widget _pausedNotice() => MetaGymGlassCard(
    solid: false,
    padding: const EdgeInsets.all(16),
    borderColor: _palette.warning.withValues(alpha: 0.55),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const MetaGymSvgIcon(
              MetaGymIcons.settingPrivacyLock,
              fallbackIcon: Icons.lock_clock_outlined,
            ),
            const SizedBox(width: 8),
            Text(
              'Giáo trình đang tạm khóa',
              style: TextStyle(
                color: _palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Kế hoạch Coach đã tạo được giữ lại. Gia hạn gói Gym để tiếp tục sử dụng khi quan hệ Coach có hiệu lực.',
          style: TextStyle(
            color: _palette.textSecondary,
            fontSize: 13,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => MetaGymNavigation.pushOnce<void>(
            context,
            MetaGymPageRoute(builder: (_) => const MembershipPage()),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: MetaGymTheme.brandOrange,
            foregroundColor: Colors.white,
            minimumSize: const Size(150, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: const Text(
            'Gia hạn gói tập',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  Widget _buildCalendar(TrainingPlan? plan) {
    final days = plan?.days ?? const <TrainingDay>[];
    final visibleDays = metaGymVisibleCalendarDays(_selectedDate, _calendarMode);
    var activeDaysInPeriod = 0;
    if (plan != null) {
      for (final day in visibleDays) {
        if (_calendarMode == MetaGymCalendarMode.month &&
            day.month != _selectedDate.month) {
          continue;
        }
        if (plan.daysForDate(day).isNotEmpty) activeDaysInPeriod++;
      }
    }

    final weeklyDaysCount = days.map(_weekdayOf).toSet().length;
    final selectedDays = plan?.daysForDate(_selectedDate) ?? const <TrainingDay>[];
    final selectedExercises = selectedDays.fold<int>(
      0,
      (sum, day) => sum + day.effectiveExercises.length,
    );
    final today = metaGymDateOnly(DateTime.now());
    final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
    final isAtToday = _weekStart == currentWeek && _selectedDate == today;

    return MetaGymScheduleCalendar(
      prevButtonKey: const Key('weekly-prev-week-btn'),
      nextButtonKey: const Key('weekly-next-week-btn'),
      selectedDate: _selectedDate,
      mode: _calendarMode,
      onSelectDate: (date) {
        final clean = metaGymDateOnly(date);
        final targetWeek = WeeklyPlanDates.weekStartForDate(clean);
        if (widget.id == null && targetWeek != _weekStart) {
          _onWeekChanged(targetWeek, selectedDate: clean);
        } else {
          setState(() => _selectedDate = clean);
        }
      },
      onModeChanged: (mode) => setState(() => _calendarMode = mode),
      badgeCountForDay: (day) => plan == null
          ? 0
          : plan
                .daysForDate(day)
                .fold<int>(0, (sum, item) => sum + item.effectiveExercises.length)
                .clamp(0, 3),
      badgeColorForDay: (_) => _palette.success,
      stats: [
        MetaGymCalendarStat(
          label: WeeklyPlanDates.statPeriodLabelVi(
            _selectedDate,
            isWeekMode: _calendarMode == MetaGymCalendarMode.week,
          ),
          value: '$activeDaysInPeriod buổi',
          accent: _palette.primaryText,
        ),
        MetaGymCalendarStat(
          label: 'Lịch tuần',
          value: '$weeklyDaysCount/7',
          accent: _palette.success,
        ),
        MetaGymCalendarStat(
          label: 'Bài tập',
          value: '$selectedExercises bài',
          accent: _palette.reflection,
        ),
      ],
      footer: widget.id == null && !isAtToday
          ? Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('weekly-jump-current-btn'),
                style: TextButton.styleFrom(
                  foregroundColor: _palette.primaryText,
                  minimumSize: const Size(110, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: () =>
                    _onWeekChanged(currentWeek, selectedDate: today),
                icon: const Icon(Icons.today_rounded, size: 16),
                label: const Text(
                  'Về hôm nay',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            )
          : null,
    );
  }

  Widget _training(TrainingPlan plan) {
    final days = plan.days;
    if (days.isEmpty) {
      return _message(
        icon: Icons.calendar_today_outlined,
        title: 'Chưa có lịch tập',
        body: 'Coach chưa thêm bài tập vào giáo trình.',
      );
    }

    final selectedDays = plan.daysForDate(_selectedDate);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.id != null) ...[
          _buildCalendar(plan),
          const SizedBox(height: 12),
        ],
        if (!_paused) ...[
          if (widget.id == null) const SizedBox(height: 2),
          if (selectedDays.isEmpty)
            _restDayCard(plan)
          else
            for (var s = 0; s < selectedDays.length; s++) ...[
              if (s > 0) const SizedBox(height: 16),
              _sessionGroupCard(
                selectedDays[s],
                sessionNumber: selectedDays.length > 1 ? s + 1 : null,
              ),
            ],
        ],
      ],
    );
  }

  Widget _restDayCard(TrainingPlan plan) => MetaGymGlassCard(
    solid: false,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.self_improvement_rounded,
              size: 24,
              color: _palette.reflection,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Ngày nghỉ phục hồi',
                style: TextStyle(
                  color: _palette.textPrimary,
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
            color: _palette.textSecondary,
            fontSize: 13,
            height: 1.45,
          ),
        ),
        if (plan.days.isNotEmpty) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => setState(
              () => _selectedDate = _anchorDateForDay(plan.days.first),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: _palette.primaryText,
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
              'Tới buổi tập gần nhất: ${plan.days.first.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _sessionGroupCard(TrainingDay day, {int? sessionNumber}) {
    final exercises = day.effectiveExercises;
    final targetMuscles = exercises
        .expand(
          (e) =>
              (e.isCustom ? null : _catalogById[e.exerciseId]?.targetMuscles) ??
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
      solid: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _palette.chipActiveBg,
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
                        color: _palette.primaryText,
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
                    color: _palette.textWarmMuted,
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
                        color: _palette.textPrimary,
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      day.isRestOrRecovery
                          ? 'Ngày nghỉ ngơi · hồi phục (không đặt lịch PT)'
                          : '${exercises.length} bài tập${totalSets > 0 ? ' · $totalSets hiệp/buổi' : ' theo giáo án Coach'}',
                      style: TextStyle(
                        color: day.isRestOrRecovery
                            ? _palette.reflection
                            : _palette.textWarmMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                    if (dayFocuses.isNotEmpty && !day.isRestOrRecovery) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _palette.metricPanelBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _palette.metricPanelBorder,
                          ),
                        ),
                        child: Text(
                          '${summarizeMuscleFocuses(dayFocuses)} · ${muscleViewOrientationLabel(dayFocuses)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _palette.textSecondary,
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
            _note(visibleNotes),
          ],
          if (dayLinks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final url in dayLinks) _externalLinkButton(url: url),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Divider(
            color: _palette.metricPanelBorder.withValues(alpha: 0.7),
            height: 1,
          ),
          const SizedBox(height: 12),
          if (!day.hasWorkoutExercises)
            _message(
              icon: Icons.fitness_center_outlined,
              title: 'Chưa có bài tập',
              body: 'Coach chưa xếp bài tập cho ngày này.',
            )
          else ...[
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
                      color: _palette.textWarmMuted,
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
                    _exercise(day, exercises[i], i + 1),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _exercise(TrainingDay day, TrainingExercise exercise, int number) {
    final catalogItem = exercise.isCustom
        ? null
        : _catalogById[exercise.exerciseId];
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
        key: Key('member-exercise-card-${exercise.exerciseId}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openExerciseDetail(day, exercise, number, catalogItem),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: _palette.metricPanelBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _palette.metricPanelBorder),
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
                            color: _palette.chipActiveBg,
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
                              color: _palette.primaryText,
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
                              color: _palette.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (exercise.isCustom) ...[
                          const SizedBox(width: 6),
                          _smallChip('Tự nhập'),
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
                                  color: _palette.primaryText,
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
                                color: _palette.chipActiveBg,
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
                                    color: _palette.primaryText,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Video',
                                    style: TextStyle(
                                      color: _palette.primaryText,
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
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: _palette.textWarmMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _externalLinkButton({required String url, Key? key}) {
    final host = Uri.tryParse(url)?.host ?? 'Link';
    return OutlinedButton.icon(
      key: key,
      onPressed: () => _openExternalUrl(url),
      style: OutlinedButton.styleFrom(
        foregroundColor: _palette.reflection,
        backgroundColor: _palette.metricPanelBg,
        side: BorderSide(color: _palette.metricPanelBorder),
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

  Widget _archivedPlans() => MetaGymGlassCard(
    solid: false,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const MetaGymSvgIcon(
              MetaGymIcons.workoutHistory,
              size: 18,
              fallbackIcon: Icons.history_rounded,
            ),
            const SizedBox(width: 8),
            Text(
              'Giáo trình đã lưu trữ',
              style: TextStyle(
                color: _palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final old in _history)
          Material(
            color: Colors.transparent,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                old.title,
                style: TextStyle(
                  color: _palette.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              trailing: const MetaGymSvgIcon(
                MetaGymIcons.commonChevronRight,
                fallbackIcon: Icons.chevron_right_rounded,
              ),
              onTap: () => MetaGymNavigation.pushOnce<void>(
                context,
                MetaGymPageRoute(
                  builder: (_) => MemberCurriculumDetailPage(
                    id: old.id,
                    service: widget.service,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _message({
    required IconData icon,
    required String title,
    required String body,
    Widget? action,
  }) => MetaGymGlassCard(
    solid: false,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MetaGymResolvedIcon(icon, size: 24, fallbackColor: _palette.reflection),
        const SizedBox(height: 10),
        Text(
          title,
          style: TextStyle(
            color: _palette.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          body,
          style: TextStyle(
            color: _palette.textSecondary,
            fontSize: 13.5,
            height: 1.45,
          ),
        ),
        if (action != null) ...[const SizedBox(height: 12), action],
      ],
    ),
  );

  Widget _note(String value) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: _palette.metricPanelBg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _palette.metricPanelBorder),
    ),
    child: Text(
      value,
      style: TextStyle(
        color: _palette.textSecondary,
        fontSize: 12,
        height: 1.45,
      ),
    ),
  );

  Widget _status(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      border: Border.all(color: color.withValues(alpha: 0.42)),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        fontFeatures: MetaGymTheme.tabularFigures,
      ),
    ),
  );

  Widget _smallChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: _palette.metricPanelBg,
      border: Border.all(color: _palette.metricPanelBorder),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: _palette.textPrimary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        fontFeatures: MetaGymTheme.tabularFigures,
      ),
    ),
  );

  String _dateHeading(DateTime date) {
    final today = metaGymDateOnly(DateTime.now());
    final weekday = date.weekday == 7 ? 'Chủ nhật' : 'Thứ ${date.weekday + 1}';
    final dmy = _dateObjLabel(date);
    return metaGymIsoDate(date) == metaGymIsoDate(today)
        ? 'Hôm nay · $weekday, $dmy'
        : '$weekday · $dmy';
  }

  String _dateObjLabel(DateTime parsed) =>
      '${parsed.day.toString().padLeft(2, '0')}/'
      '${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}
