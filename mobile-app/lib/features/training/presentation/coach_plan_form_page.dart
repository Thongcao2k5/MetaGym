import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/presentation/training_plan_content.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';

String _weekdayShort(int dayNumber) => dayNumber == 7 ? 'CN' : 'T${dayNumber + 1}';

String _weekdayFull(int dayNumber) =>
    dayNumber == 7 ? 'Chủ nhật' : 'Thứ ${dayNumber + 1}';

class CoachPlanFormPage extends StatefulWidget {
  const CoachPlanFormPage({
    required this.memberId,
    required this.service,
    this.plan,
    this.memberName,
    this.useSolidGlassFallback = false,
    super.key,
  });

  final String memberId;
  final CoachTrainingService service;
  final TrainingPlan? plan;
  final String? memberName;
  final bool useSolidGlassFallback;

  @override
  State<CoachPlanFormPage> createState() => _CoachPlanFormPageState();
}

class _CoachPlanFormPageState extends State<CoachPlanFormPage> {
  late final TextEditingController _title;
  late final TextEditingController _goal;
  late final List<_DayDraft> _days;
  int _selectedDayIndex = 0;
  List<CatalogItem> _catalog = const [];
  Set<String> _activeExerciseIds = const {};
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.plan?.title);
    _goal = TextEditingController(text: widget.plan?.goal);
    _days = List.generate(7, (_) => _DayDraft());
    final sourceDays = widget.plan?.days ?? const <TrainingDay>[];
    if (sourceDays.isNotEmpty) {
      for (final day in sourceDays) {
        final slot = (day.recurringWeekday - 1).clamp(0, 6);
        _days[slot].dispose();
        _days[slot] = _DayDraft.fromPlan(day);
      }
      final firstActive = _days.indexWhere((d) => d.exercises.isNotEmpty);
      _selectedDayIndex = firstActive >= 0 ? firstActive : 0;
    } else {
      _days[0].exercises.add(_ExerciseDraft());
    }
    _loadExercises();
  }

  @override
  void dispose() {
    _title.dispose();
    _goal.dispose();
    for (final day in _days) {
      day.dispose();
    }
    super.dispose();
  }

  Future<void> _loadExercises() async {
    try {
      final catalog = await widget.service.getExercises();
      final missing = <CatalogItem>[];
      for (final day in widget.plan?.days ?? const <TrainingDay>[]) {
        for (final exercise in day.exercises) {
          if (!catalog.any((item) => item.id == exercise.exerciseId) &&
              !missing.any((item) => item.id == exercise.exerciseId)) {
            missing.add(
              CatalogItem(
                id: exercise.exerciseId,
                name: '${exercise.exerciseName} (không còn trong danh mục)',
              ),
            );
          }
        }
      }
      if (mounted) {
        setState(() {
          _catalog = [...catalog, ...missing];
          _activeExerciseIds = catalog.map((item) => item.id).toSet();
        });
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được danh mục bài tập.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  (int? dayIndex, String? message) _validateWithDay() {
    if (_title.text.trim().isEmpty) return (null, 'Vui lòng nhập tiêu đề.');
    if (_catalog.isEmpty) return (null, 'Chưa có bài tập để chọn.');
    final activeIndices = <int>[
      for (var i = 0; i < _days.length; i++)
        if (_days[i].exercises.isNotEmpty) i,
    ];
    if (activeIndices.isEmpty) {
      return (null, 'Cần ít nhất một ngày có bài tập trong tuần.');
    }
    for (final i in activeIndices) {
      final day = _days[i];
      for (final exercise in day.exercises) {
        if (exercise.exerciseId == null) return (i, 'Vui lòng chọn bài tập.');
        if (!_activeExerciseIds.contains(exercise.exerciseId)) {
          return (i, 'Bài tập không còn trong danh mục.');
        }
        final reps = exercise.reps.text.trim();
        final duration = int.tryParse(exercise.duration.text.trim());
        if (reps.isEmpty && duration == null) {
          return (i, 'Cần số lần lặp hoặc thời lượng.');
        }
        if (exercise.duration.text.trim().isNotEmpty &&
            (duration == null || duration <= 0)) {
          return (i, 'Thời lượng phải là số dương.');
        }
        if (exercise.sets.text.trim().isNotEmpty &&
            (int.tryParse(exercise.sets.text.trim()) ?? 0) <= 0) {
          return (i, 'Số hiệp phải là số dương.');
        }
        final restRaw = exercise.rest.text.trim();
        final restVal = int.tryParse(restRaw);
        if (restRaw.isNotEmpty && (restVal == null || restVal < 0)) {
          return (i, 'Thời gian nghỉ phải là số nguyên không âm.');
        }
      }
    }
    return (null, null);
  }

  Map<String, Object?> _payload() => {
    'title': _title.text.trim(),
    'goal': _goal.text.trim().isEmpty ? null : _goal.text.trim(),
    'startDate': null,
    'endDate': null,
    'days': [
      for (var dayIndex = 0; dayIndex < _days.length; dayIndex++)
        if (_days[dayIndex].exercises.isNotEmpty)
          {
            'dayNumber': dayIndex + 1,
            'scheduledDate': null,
            'title': _effectiveDayTitle(dayIndex, _days[dayIndex]),
            'notes': _days[dayIndex].notes.text.trim().isEmpty
                ? null
                : _days[dayIndex].notes.text.trim(),
            'exercises': [
              for (
                var exerciseIndex = 0;
                exerciseIndex < _days[dayIndex].exercises.length;
                exerciseIndex++
              )
                {
                  'exerciseId':
                      _days[dayIndex].exercises[exerciseIndex].exerciseId,
                  'displayOrder': exerciseIndex + 1,
                  'sets': int.tryParse(
                    _days[dayIndex].exercises[exerciseIndex].sets.text.trim(),
                  ),
                  'reps':
                      _days[dayIndex].exercises[exerciseIndex].reps.text
                          .trim()
                          .isEmpty
                      ? null
                      : _days[dayIndex].exercises[exerciseIndex].reps.text
                            .trim(),
                  'durationSeconds': int.tryParse(
                    _days[dayIndex].exercises[exerciseIndex].duration.text
                        .trim(),
                  ),
                  'restSeconds': int.tryParse(
                    _days[dayIndex].exercises[exerciseIndex].rest.text.trim(),
                  ),
                  'weightGuidance':
                      _days[dayIndex].exercises[exerciseIndex].weight.text
                          .trim()
                          .isEmpty
                      ? null
                      : _days[dayIndex].exercises[exerciseIndex].weight.text
                            .trim(),
                  'notes':
                      _days[dayIndex].exercises[exerciseIndex].notes.text
                          .trim()
                          .isEmpty
                      ? null
                      : _days[dayIndex].exercises[exerciseIndex].notes.text
                            .trim(),
                },
            ],
          },
    ],
  };

  Future<void> _save() async {
    if (_busy) return;
    final (errorDay, validation) = _validateWithDay();
    if (validation != null) {
      setState(() {
        _error = validation;
        if (errorDay != null) _selectedDayIndex = errorDay;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payload = _payload();
      final service = widget.service;
      final saved = service is CoachTrainingApi
          ? await service.saveCurrent(widget.memberId, payload)
          : widget.plan == null
          ? await widget.service.create(widget.memberId, payload)
          : await widget.service.update(widget.plan!.id, payload);
      if (mounted) Navigator.pop(context, saved.id);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không lưu được giáo trình.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() async {
    final (errorDay, validation) = _validateWithDay();
    if (validation != null) {
      setState(() {
        _error = validation;
        if (errorDay != null) _selectedDayIndex = errorDay;
      });
      return;
    }
    setState(() => _error = null);
    final plan = TrainingPlan(
      id: widget.plan?.id ?? 'preview',
      title: _title.text.trim(),
      goal: _goal.text.trim(),
      status: 'DRAFT',
      version: widget.plan?.version ?? 1,
      days: [
        for (var dayIndex = 0; dayIndex < _days.length; dayIndex++)
          if (_days[dayIndex].exercises.isNotEmpty)
            TrainingDay(
              dayNumber: dayIndex + 1,
              title: _effectiveDayTitle(dayIndex, _days[dayIndex]),
              notes: _days[dayIndex].notes.text.trim(),
              exercises: [
                for (
                  var exerciseIndex = 0;
                  exerciseIndex < _days[dayIndex].exercises.length;
                  exerciseIndex++
                )
                  () {
                    final draft = _days[dayIndex].exercises[exerciseIndex];
                    final selectedItem = _catalog
                        .where((item) => item.id == draft.exerciseId)
                        .firstOrNull;
                    return TrainingExercise(
                      exerciseId: draft.exerciseId!,
                      exerciseName: selectedItem?.name ?? '',
                      displayOrder: exerciseIndex + 1,
                      sets: int.tryParse(draft.sets.text.trim()),
                      reps: draft.reps.text.trim().isEmpty
                          ? null
                          : draft.reps.text.trim(),
                      durationSeconds: int.tryParse(
                        draft.duration.text.trim(),
                      ),
                      restSeconds: int.tryParse(draft.rest.text.trim()),
                      weightGuidance: draft.weight.text.trim().isEmpty
                          ? null
                          : draft.weight.text.trim(),
                      notes: draft.notes.text.trim().isEmpty
                          ? null
                          : draft.notes.text.trim(),
                      instructions: selectedItem?.instructions,
                      safetyNotes: selectedItem?.safetyNotes,
                    );
                  }(),
              ],
            ),
      ],
    );
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    await MetaGymNavigation.showDialogOnce<void>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isLight ? colors.surface : colors.overlayGlass,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
          side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
        ),
        title: Text(
          'Xem trước giáo trình',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: TrainingPlanContent(
              plan: plan,
              useSolidGlassFallback: widget.useSolidGlassFallback,
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            style: FilledButton.styleFrom(
              backgroundColor: colors.metricPanelBg,
              foregroundColor: colors.textPrimary,
              minimumSize: const Size(48, 48),
              side: BorderSide(color: colors.metricPanelBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              ),
            ),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> _openCatalogPickerSheet(int dayIndex) async {
    final activeCatalog = _catalog
        .where((item) => _activeExerciseIds.contains(item.id))
        .toList();
    if (activeCatalog.isEmpty) return;

    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    var query = '';
    var defaultSets = '3';
    var defaultReps = '10–12';

    final picked = await showModalBottomSheet<CatalogItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isLight ? colors.surface : colors.overlayGlass,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(MetaGymTheme.radiusGlassDock),
        ),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, update) {
          final q = query.trim().toLowerCase();
          final matches = q.isEmpty
              ? activeCatalog
              : activeCatalog
                    .where(
                      (item) =>
                          item.name.toLowerCase().contains(q) ||
                          (item.category?.toLowerCase().contains(q) ?? false) ||
                          item.targetMuscles.any(
                            (m) => m.toLowerCase().contains(q),
                          ),
                    )
                    .toList();

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                MediaQuery.viewInsetsOf(context).bottom + 16,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.72,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Thêm bài tập · ${_weekdayFull(dayIndex + 1)}',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        MetaGymCircleIconButton(
                          svgAsset: MetaGymIcons.commonClose,
                          icon: Icons.close_rounded,
                          tooltip: 'Đóng',
                          onTap: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      decoration: _inputDecoration(
                        colors,
                        labelText: 'Tìm bài tập',
                        hintText: 'VD: Squat, Bench Press, Row...',
                      ),
                      style: _fieldTextStyle(colors),
                      onChanged: (val) => update(() => query = val),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: defaultSets,
                            keyboardType: TextInputType.number,
                            style: _fieldTextStyle(colors),
                            decoration: _inputDecoration(
                              colors,
                              labelText: 'Số hiệp mặc định',
                            ),
                            onChanged: (v) => defaultSets = v,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            initialValue: defaultReps,
                            style: _fieldTextStyle(colors),
                            decoration: _inputDecoration(
                              colors,
                              labelText: 'Số lần (Reps)',
                            ),
                            onChanged: (v) => defaultReps = v,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: matches.isEmpty
                          ? Center(
                              child: Text(
                                'Không tìm thấy bài tập phù hợp.',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            )
                          : ListView.separated(
                              itemCount: matches.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, idx) {
                                final item = matches[idx];
                                final itemFocuses = resolveMuscleFocusSet(
                                  item.name,
                                  targetMuscles: item.targetMuscles,
                                );
                                return MetaGymMetricPanel(
                                  onTap: () => Navigator.pop(sheetCtx, item),
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    children: [
                                      MuscleAnatomyTile(
                                        focuses: itemFocuses,
                                        width: 42,
                                        height: 50,
                                        selected: itemFocuses.isNotEmpty,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              style: TextStyle(
                                                color: colors.textPrimary,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            if (item.category != null ||
                                                item
                                                    .targetMuscles
                                                    .isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                [
                                                  if (item.category != null)
                                                    item.category!,
                                                  if (item
                                                      .targetMuscles
                                                      .isNotEmpty)
                                                    item.targetMuscles.join(
                                                      ', ',
                                                    ),
                                                ].join(' · '),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: colors.textWarmMuted,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                            if (item.instructions
                                                    ?.trim()
                                                    .isNotEmpty ==
                                                true) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                item.instructions!.trim(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: colors.textSecondary,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const CoachingPill(
                                        label: '+ Chọn',
                                        tone: CoachingPillTone.coral,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (picked != null && mounted) {
      setState(() {
        final day = _days[dayIndex];
        final emptyIndex = day.exercises.indexWhere(
          (e) => e.exerciseId == null,
        );
        if (emptyIndex >= 0) {
          final draft = day.exercises[emptyIndex];
          draft.exerciseId = picked.id;
          if (draft.sets.text.trim().isEmpty) {
            draft.sets.text = defaultSets.trim();
          }
          if (draft.reps.text.trim().isEmpty) {
            draft.reps.text = defaultReps.trim();
          }
        } else {
          final draft = _ExerciseDraft()
            ..exerciseId = picked.id
            ..sets.text = defaultSets.trim()
            ..reps.text = defaultReps.trim();
          day.exercises.add(draft);
        }
      });
    }
  }

  Set<MuscleFocus> _resolveDayFocuses(
    _DayDraft day, {
    bool includeExplicit = true,
  }) {
    final selected = day.exercises
        .map(
          (draft) =>
              _catalog.where((item) => item.id == draft.exerciseId).firstOrNull,
        )
        .whereType<CatalogItem>()
        .toList();
    return resolveMuscleFocusSet(
      day.title.text,
      exerciseNames: selected.map((item) => item.name).toList(),
      targetMuscles: selected.expand((item) => item.targetMuscles).toList(),
      explicitKey: includeExplicit ? day.selectedFocusKey : null,
    );
  }

  String _effectiveDayTitle(int dayIndex, _DayDraft day) {
    final raw = day.title.text.trim();
    if (raw.isNotEmpty) return raw;
    if (day.selectedFocusKey != null) {
      final explicit = parseMuscleFocusSet(day.selectedFocusKey);
      if (explicit.isNotEmpty) {
        return '${_weekdayFull(dayIndex + 1)} · ${summarizeMuscleFocuses(explicit)}';
      }
    }
    return 'Buổi tập ${_weekdayFull(dayIndex + 1)}';
  }

  String _draftPrescriptionLabel(_ExerciseDraft draft) {
    final sets = int.tryParse(draft.sets.text.trim());
    final reps = draft.reps.text.trim();
    final duration = int.tryParse(draft.duration.text.trim());
    if (sets != null && reps.isNotEmpty) {
      return '$sets hiệp × $reps lần';
    }
    if (sets != null && duration != null) {
      return '$sets hiệp × ${duration}s';
    }
    return [
      if (sets != null) '$sets hiệp',
      if (reps.isNotEmpty) '$reps lần',
      if (duration != null) '$duration giây',
    ].join(' · ');
  }

  InputDecoration _inputDecoration(
    MetaGymColors colors, {
    required String labelText,
    String? hintText,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
      borderSide: BorderSide(color: colors.metricPanelBorder),
    );
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      filled: true,
      fillColor: colors.metricPanelBg,
      labelStyle: TextStyle(
        color: colors.textSecondary,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: TextStyle(
        color: colors.primaryText,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: TextStyle(color: colors.textWarmMuted, fontSize: 13),
      counterStyle: TextStyle(color: colors.textWarmMuted, fontSize: 11),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
        borderSide: BorderSide(color: colors.primaryText, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
        borderSide: BorderSide(color: colors.error),
      ),
    );
  }

  TextStyle _fieldTextStyle(MetaGymColors colors) => TextStyle(
    color: colors.textPrimary,
    fontSize: 14,
    fontWeight: FontWeight.w500,
  );

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors,
    String title,
  ) {
    final canPop = Navigator.of(context).canPop();
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final memberTag = widget.memberName?.trim();
    final eyebrow = memberTag != null && memberTag.isNotEmpty
        ? '${memberTag.toUpperCase()} · GIÁO TRÌNH TẬP'
        : 'GIÁO TRÌNH TẬP LUYỆN';

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 4),
      child: Row(
        children: [
          if (canPop) ...[
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonBack,
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Quay lại',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  eyebrow,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.primaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final media = MediaQuery.paddingOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final pageTitle = widget.plan == null
        ? 'Tạo giáo trình'
        : (widget.service is CoachTrainingApi
              ? 'Cập nhật giáo trình tập'
              : 'Sửa bản nháp');

    final activeDayIndex = _selectedDayIndex.clamp(0, _days.length - 1);
    final activeDaysCount = _days.where((d) => d.exercises.isNotEmpty).length;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            MetaGymBackground(useSolidFallback: widget.useSolidGlassFallback),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _buildHeader(context, colors, pageTitle),
                  Expanded(
                    child: _loading
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: MetaGymTheme.primary,
                            ),
                          )
                        : ListView(
                            key: const Key('coach-plan-form-list'),
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              4,
                              gutter,
                              media.bottom + 40,
                            ),
                            children: [
                              if (_error != null)
                                CoachingErrorBanner(message: _error!),
                              MetaGymGlassCard(
                                solid: widget.useSolidGlassFallback,
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  12,
                                  14,
                                  12,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _FormSectionHeader(
                                      svgAsset: MetaGymIcons.mediaDocument,
                                      icon: Icons.description_outlined,
                                      title: 'Thông tin giáo trình',
                                      textColor: colors.textPrimary,
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      key: const Key('plan-title'),
                                      controller: _title,
                                      maxLength: 150,
                                      style: _fieldTextStyle(colors),
                                      decoration: _inputDecoration(
                                        colors,
                                        labelText: 'Tiêu đề',
                                        hintText:
                                            'VD: Sức mạnh cơ bản 4 buổi/tuần',
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                     TextField(
                                      key: const Key('plan-goal'),
                                      controller: _goal,
                                      maxLength: 5000,
                                      maxLines: 2,
                                      style: _fieldTextStyle(colors),
                                      decoration: _inputDecoration(
                                        colors,
                                        labelText: 'Mục tiêu',
                                        hintText:
                                            'VD: Tăng cơ và ổn định kỹ thuật',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Cấu trúc ngày & bài tập',
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '$activeDaysCount/7 ngày tập',
                                    style: TextStyle(
                                      color: colors.textWarmMuted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: MetaGymTheme.tabularFigures,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  for (var i = 0; i < 7; i++) ...[
                                    if (i > 0) const SizedBox(width: 4),
                                    Expanded(
                                      child: _FormDayChip(
                                        key: Key('plan-form-day-tab-$i'),
                                        label: _weekdayShort(i + 1),
                                        selected: activeDayIndex == i,
                                        hasDot: _days[i].exercises.isNotEmpty,
                                        onTap: () => setState(
                                          () => _selectedDayIndex = i,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              _buildDayCard(colors, isLight, activeDayIndex),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: CoachingSecondaryButton(
                                      label: 'Xem trước',
                                      onPressed: _busy ? null : _preview,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: CoachingPrimaryButton(
                                      label: widget.service is CoachTrainingApi
                                          ? 'Lưu giáo trình'
                                          : 'Lưu bản nháp',
                                      loading: _busy,
                                      onPressed: _busy ? null : _save,
                                    ),
                                  ),
                                ],
                              ),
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

  Widget _buildDayCard(MetaGymColors colors, bool isLight, int dayIndex) {
    final day = _days[dayIndex];
    final hasExercises = day.exercises.isNotEmpty;
    final dayTotalSets = day.exercises.fold<int>(
      0,
      (sum, e) => sum + (int.tryParse(e.sets.text.trim()) ?? 0),
    );
    final summaryText = !hasExercises
        ? 'Ngày nghỉ phục hồi'
        : dayTotalSets > 0
        ? '${day.exercises.length} bài · $dayTotalSets hiệp/ngày'
        : '${day.exercises.length} bài tập/ngày';

    return MetaGymGlassCard(
      solid: widget.useSolidGlassFallback,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CoachingPill(
                label: _weekdayFull(dayIndex + 1),
                tone: hasExercises
                    ? CoachingPillTone.coral
                    : CoachingPillTone.neutral,
                icon: hasExercises
                    ? Icons.fitness_center_rounded
                    : Icons.hotel_outlined,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summaryText,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: hasExercises
                        ? colors.reflection
                        : colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.metricPanelBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.metricPanelBorder),
            ),
            child: MuscleFocusPicker(
              key: Key('plan-day-muscle-picker-$dayIndex'),
              title: 'Nhóm cơ minh họa buổi tập',
              selectedKey: day.selectedFocusKey,
              inferredTargets: _resolveDayFocuses(day, includeExplicit: false),
              onSelected: (value) =>
                  setState(() => day.selectedFocusKey = value),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: Key('day-title-$dayIndex'),
            controller: day.title,
            maxLength: 120,
            style: _fieldTextStyle(colors),
            onChanged: (_) => setState(() {}),
            decoration: _inputDecoration(
              colors,
              labelText: 'Tên buổi tập (tùy chọn)',
              hintText: 'VD: Thân trên · Ngực & Vai',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: day.notes,
            maxLength: 2000,
            style: _fieldTextStyle(colors),
            decoration: _inputDecoration(
              colors,
              labelText: 'Ghi chú buổi tập (tùy chọn)',
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _FormSectionHeader(
                  icon: Icons.sports_gymnastics_rounded,
                  title: 'Bài tập (${day.exercises.length})',
                  textColor: colors.textPrimary,
                ),
              ),
              if (hasExercises)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          for (final ex in day.exercises) {
                            ex.dispose();
                          }
                          day.exercises.clear();
                        }),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text(
                    'Nghỉ ngày này',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (!hasExercises)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.metricPanelBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.metricPanelBorder),
              ),
              child: Text(
                '${_weekdayFull(dayIndex + 1)} đang là ngày nghỉ phục hồi. Thêm bài tập bên dưới nếu muốn xếp lịch tập.',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          for (
            var exerciseIndex = 0;
            exerciseIndex < day.exercises.length;
            exerciseIndex++
          )
            _exerciseFields(colors, isLight, dayIndex, exerciseIndex),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () =>
                            setState(() => day.exercises.add(_ExerciseDraft())),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.reflection,
                    backgroundColor: colors.metricPanelBg,
                    minimumSize: const Size(48, 48),
                    side: BorderSide(color: colors.metricPanelBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        MetaGymTheme.radiusInput,
                      ),
                    ),
                  ),
                  icon: const MetaGymIcon(
                    MetaGymIcons.commonAdd,
                    size: MetaGymIconSize.sm,
                  ),
                  label: const Text('Thêm bài tập'),
                ),
              ),
              if (_activeExerciseIds.isNotEmpty) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: Key('plan-open-catalog-picker-$dayIndex'),
                  onPressed: _busy
                      ? null
                      : () => _openCatalogPickerSheet(dayIndex),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: MetaGymTheme.brandOrange,
                    backgroundColor: colors.metricPanelBg,
                    minimumSize: const Size(48, 48),
                    side: BorderSide(
                      color: MetaGymTheme.brandOrange.withValues(alpha: 0.45),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        MetaGymTheme.radiusInput,
                      ),
                    ),
                  ),
                  icon: const MetaGymIcon(
                    MetaGymIcons.workoutAddExercise,
                    size: 16,
                    color: MetaGymTheme.brandOrange,
                  ),
                  label: const Text('Thư viện'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _exerciseFields(
    MetaGymColors colors,
    bool isLight,
    int dayIndex,
    int exerciseIndex,
  ) {
    final day = _days[dayIndex];
    final draft = day.exercises[exerciseIndex];
    final selectedItem = _catalog
        .where((item) => item.id == draft.exerciseId)
        .firstOrNull;
    final exerciseFocuses = selectedItem == null
        ? const <MuscleFocus>{}
        : resolveMuscleFocusSet(
            selectedItem.name,
            targetMuscles: selectedItem.targetMuscles,
          );
    final prescriptionSummary = _draftPrescriptionLabel(draft);
    final muscleSubtitle =
        selectedItem != null && selectedItem.targetMuscles.isNotEmpty
        ? 'Nhóm cơ: ${selectedItem.targetMuscles.join(', ')}'
        : exerciseFocuses.isNotEmpty
        ? 'Nhóm cơ: ${summarizeMuscleFocuses(exerciseFocuses)}'
        : 'Chọn bài tập để minh họa nhóm cơ';
    final hasCatalogDetails =
        selectedItem != null &&
        (selectedItem.targetMuscles.isNotEmpty ||
            selectedItem.instructions?.trim().isNotEmpty == true ||
            selectedItem.safetyNotes?.trim().isNotEmpty == true);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.metricPanelBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.metricPanelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              MuscleAnatomyTile(
                focuses: exerciseFocuses,
                width: 44,
                height: 54,
                selected: exerciseFocuses.isNotEmpty,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceRaised,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.metricPanelBorder),
                          ),
                          child: Text(
                            'Bài #${exerciseIndex + 1}',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: MetaGymTheme.tabularFigures,
                            ),
                          ),
                        ),
                        if (prescriptionSummary.isNotEmpty)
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
                                  alpha: 0.38,
                                ),
                              ),
                            ),
                            child: Text(
                              prescriptionSummary,
                              style: TextStyle(
                                color: colors.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      muscleSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: exerciseFocuses.isNotEmpty
                            ? colors.reflection
                            : colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Xóa bài tập',
                constraints: const BoxConstraints(
                  minWidth: 48,
                  minHeight: 48,
                ),
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        day.exercises.removeAt(exerciseIndex).dispose();
                      }),
                icon: MetaGymSvgIcon(
                  MetaGymIcons.commonClose,
                  size: 20,
                  color: colors.textSecondary,
                  fallbackIcon: Icons.close_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: Key('exercise-choice-$dayIndex-$exerciseIndex'),
            initialValue: draft.exerciseId,
            isExpanded: true,
            dropdownColor: isLight ? colors.surface : colors.overlayGlass,
            iconEnabledColor: colors.textSecondary,
            style: _fieldTextStyle(colors),
            decoration: _inputDecoration(colors, labelText: 'Bài tập'),
            items: [
              for (final item in _catalog)
                DropdownMenuItem(
                  value: item.id,
                  child: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => draft.exerciseId = value),
          ),
          if (hasCatalogDetails) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.metricPanelBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (selectedItem.targetMuscles.isNotEmpty)
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Nhóm cơ tác động: ',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: selectedItem.targetMuscles.join(' · '),
                            style: TextStyle(color: colors.textSecondary),
                          ),
                        ],
                      ),
                      style: const TextStyle(fontSize: 12, height: 1.4),
                    ),
                  if (selectedItem.instructions?.trim().isNotEmpty == true) ...[
                    if (selectedItem.targetMuscles.isNotEmpty)
                      const SizedBox(height: 4),
                    Text(
                      'Hướng dẫn: ${selectedItem.instructions!.trim()}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (selectedItem.safetyNotes?.trim().isNotEmpty == true) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Lưu ý an toàn: ${selectedItem.safetyNotes!.trim()}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.warning,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft.sets,
                  keyboardType: TextInputType.number,
                  style: _fieldTextStyle(colors),
                  onChanged: (_) => setState(() {}),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Số hiệp / buổi',
                    hintText: 'VD: 4',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: Key('exercise-reps-$dayIndex-$exerciseIndex'),
                  controller: draft.reps,
                  style: _fieldTextStyle(colors),
                  onChanged: (_) => setState(() {}),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Số lần / hiệp',
                    hintText: 'VD: 10-12',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft.duration,
                  keyboardType: TextInputType.number,
                  style: _fieldTextStyle(colors),
                  onChanged: (_) => setState(() {}),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Thời lượng (giây)',
                    hintText: 'VD: 45',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: Key('exercise-rest-$dayIndex-$exerciseIndex'),
                  controller: draft.rest,
                  keyboardType: TextInputType.number,
                  style: _fieldTextStyle(colors),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Nghỉ giữa hiệp (s)',
                    hintText: 'VD: 90',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: Key('exercise-weight-$dayIndex-$exerciseIndex'),
            controller: draft.weight,
            maxLength: 100,
            style: _fieldTextStyle(colors),
            decoration: _inputDecoration(
              colors,
              labelText: 'Mức tạ gợi ý',
              hintText: 'VD: 60kg hoặc 20kg/tay',
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: Key('exercise-notes-$dayIndex-$exerciseIndex'),
            controller: draft.notes,
            maxLines: 2,
            maxLength: 2000,
            style: _fieldTextStyle(colors),
            decoration: _inputDecoration(
              colors,
              labelText: 'Chi tiết & ghi chú bài tập',
              hintText: 'VD: Hạ tạ chậm 3 giây, giữ lưng thẳng...',
            ),
          ),
        ],
      ),
    );
  }
}

class _FormDayChip extends StatelessWidget {
  const _FormDayChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.hasDot = false,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool hasDot;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final radius = BorderRadius.circular(999);

    return Material(
      color: selected
          ? (isLight
                ? MetaGymTheme.brandOrange.withValues(alpha: 0.14)
                : colors.chipActiveBg)
          : colors.metricPanelBg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: selected ? MetaGymTheme.brandOrange : colors.metricPanelBorder,
          width: selected ? 1.2 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: MetaGymTap(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: selected
                            ? (isLight
                                  ? colors.primaryText
                                  : colors.chipActiveText)
                            : colors.textSecondary,
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        height: 1.2,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                    if (hasDot && !selected) ...[
                      const SizedBox(width: 3),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: const BoxDecoration(
                          color: MetaGymTheme.brandOrange,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FormSectionHeader extends StatelessWidget {
  const _FormSectionHeader({
    required this.icon,
    required this.title,
    required this.textColor,
    this.svgAsset,
  });

  final IconData icon;
  final String title;
  final Color textColor;
  final String? svgAsset;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (svgAsset != null)
          MetaGymIcon(
            svgAsset!,
            size: MetaGymIconSize.sm,
            color: MetaGymTheme.brandOrange,
          )
        else
          MetaGymResolvedIcon(
            icon,
            size: 18,
            fallbackColor: MetaGymTheme.brandOrange,
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: textColor,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _DayDraft {
  _DayDraft()
    : title = TextEditingController(),
      notes = TextEditingController(),
      exercises = [];

  _DayDraft.fromPlan(TrainingDay day)
    : title = TextEditingController(text: day.title),
      notes = TextEditingController(text: day.notes),
      exercises = day.exercises.map(_ExerciseDraft.fromPlan).toList();

  final TextEditingController title;
  final TextEditingController notes;
  final List<_ExerciseDraft> exercises;
  String? selectedFocusKey;

  void dispose() {
    title.dispose();
    notes.dispose();
    for (final exercise in exercises) {
      exercise.dispose();
    }
  }
}

class _ExerciseDraft {
  _ExerciseDraft()
    : sets = TextEditingController(),
      reps = TextEditingController(),
      duration = TextEditingController(),
      rest = TextEditingController(),
      weight = TextEditingController(),
      notes = TextEditingController();

  _ExerciseDraft.fromPlan(TrainingExercise exercise)
    : exerciseId = exercise.exerciseId,
      sets = TextEditingController(text: exercise.sets?.toString()),
      reps = TextEditingController(text: exercise.reps),
      duration = TextEditingController(
        text: exercise.durationSeconds?.toString(),
      ),
      rest = TextEditingController(text: exercise.restSeconds?.toString()),
      weight = TextEditingController(text: exercise.weightGuidance),
      notes = TextEditingController(text: exercise.notes);

  String? exerciseId;
  final TextEditingController sets;
  final TextEditingController reps;
  final TextEditingController duration;
  final TextEditingController rest;
  final TextEditingController weight;
  final TextEditingController notes;

  void dispose() {
    sets.dispose();
    reps.dispose();
    duration.dispose();
    rest.dispose();
    weight.dispose();
    notes.dispose();
  }
}
