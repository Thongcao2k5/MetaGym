import 'dart:convert';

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
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/catalog/presentation/exercise_library_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/ai/presentation/widgets/ai_formatted_content.dart';
import 'package:meta_gym_app/features/training/presentation/training_plan_content.dart';
import 'package:meta_gym_app/features/training/presentation/widgets/weekly_plan_widgets.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';

String _weekdayShort(int dayNumber) =>
    dayNumber == 7 ? 'CN' : 'T${dayNumber + 1}';

String _weekdayFull(int dayNumber) =>
    dayNumber == 7 ? 'Chủ nhật' : 'Thứ ${dayNumber + 1}';

class CoachPlanFormPage extends StatefulWidget {
  const CoachPlanFormPage({
    required this.memberId,
    required this.service,
    this.plan,
    this.memberName,
    this.useSolidGlassFallback = false,
    this.initialWeekday,
    this.addSessionWithPeriod,
    this.aiDraft = false,
    this.draftSummary,
    this.onSavePayload,
    this.saveButtonLabel,
    this.titleOverride,
    this.weekStart,
    this.editingCurrent = false,
    this.draftId,
    this.draftRevision,
    this.baselinePublishedId,
    this.weeklyPlanApi,
    this.readOnly = false,
    super.key,
  });

  final String memberId;
  final CoachTrainingService service;
  final TrainingPlan? plan;
  final String? memberName;
  final bool useSolidGlassFallback;
  final int? initialWeekday;
  final TrainingSessionPeriod? addSessionWithPeriod;
  final bool aiDraft;
  final String? draftSummary;
  final Future<void> Function(Map<String, Object?> payload)? onSavePayload;
  final String? saveButtonLabel;
  final String? titleOverride;
  final String? weekStart;
  final bool editingCurrent;
  final String? draftId;
  final int? draftRevision;
  final String? baselinePublishedId;
  final WeeklyPlanApi? weeklyPlanApi;
  final bool readOnly;

  @override
  State<CoachPlanFormPage> createState() => _CoachPlanFormPageState();
}

class _CoachPlanFormPageState extends State<CoachPlanFormPage> {
  late final TextEditingController _title;
  late final TextEditingController _goal;
  late final List<List<_DayDraft>> _weekSessions;
  int _selectedDayIndex = 0;
  int _selectedSessionIndex = 0;
  List<CatalogItem> _catalog = const [];
  Set<String> _activeExerciseIds = const {};
  String? _error;
  bool _loading = true;
  bool _busy = false;
  late String? _draftId;
  late int? _draftRevision;
  late String? _baselinePublishedId;
  late String _initialSnapshotJson;
  bool _savedAtLeastOnce = false;
  bool _allowImmediatePop = false;
  String? _publishKeyDraftToken;
  String? _publishIdempotencyKey;
  String? _currentUpdateFingerprint;
  String? _currentUpdateIdempotencyKey;
  int _currentUpdateKeySeq = 0;

  WeeklyPlanApi? get _resolvedWeeklyApi {
    if (widget.weeklyPlanApi != null) return widget.weeklyPlanApi;
    final service = widget.service;
    if (service is CoachTrainingApi) return WeeklyPlanApi(service.client);
    return null;
  }

  String get _cacheUserId =>
      optionalProvider<SessionController>(context)?.user?.id ?? 'coach';

  bool get _isWeeklyMode =>
      widget.onSavePayload == null &&
      (widget.weekStart != null || _resolvedWeeklyApi != null);

  String get _effectiveWeekStart =>
      widget.weekStart ??
      widget.plan?.weekStart ??
      WeeklyPlanDates.resolveCurrentWeekStart();

  bool get _isDirty => jsonEncode(_payload()) != _initialSnapshotJson;

  bool get _reviewDraft => widget.aiDraft;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.plan?.title);
    _goal = TextEditingController(text: widget.plan?.goal);
    _weekSessions = List.generate(7, (_) => <_DayDraft>[]);
    final sourceDays = [...(widget.plan?.days ?? const <TrainingDay>[])]
      ..sort(TrainingPlan.compareSessionsChronologically);
    if (sourceDays.isNotEmpty) {
      for (final day in sourceDays) {
        final slot = (day.recurringWeekday - 1).clamp(0, 6);
        _weekSessions[slot].add(_DayDraft.fromPlan(day));
      }
      for (var i = 0; i < 7; i++) {
        if (_weekSessions[i].isEmpty) {
          _weekSessions[i].add(_DayDraft());
        }
      }
      final firstActive = _weekSessions.indexWhere(
        (sessions) => sessions.any((s) => s.exercises.isNotEmpty),
      );
      _selectedDayIndex = firstActive >= 0 ? firstActive : 0;
    } else {
      for (var i = 0; i < 7; i++) {
        _weekSessions[i].add(_DayDraft());
      }
      _weekSessions[0][0].exercises.add(_ExerciseDraft());
    }
    if (widget.initialWeekday != null) {
      _selectedDayIndex = (widget.initialWeekday! - 1).clamp(0, 6);
    }
    if (widget.addSessionWithPeriod != null) {
      final targetPeriod = widget.addSessionWithPeriod!;
      final sessions = _weekSessions[_selectedDayIndex];
      if (sessions.length == 1 &&
          sessions.first.exercises.isEmpty &&
          sessions.first.title.text.trim().isEmpty) {
        sessions.first.sessionPeriod = targetPeriod;
        sessions.first.scheduledTime = targetPeriod.defaultTime;
        _selectedSessionIndex = 0;
      } else if (sessions.length < 4) {
        sessions.add(
          _DayDraft(
            sessionPeriod: targetPeriod,
            scheduledTime: targetPeriod.defaultTime,
          ),
        );
        _selectedSessionIndex = sessions.length - 1;
      }
    }
    _draftId = widget.draftId;
    _draftRevision = widget.draftRevision;
    _baselinePublishedId =
        widget.baselinePublishedId ??
        (widget.plan?.status == 'ACTIVE' ? widget.plan?.id : null);
    _initialSnapshotJson = jsonEncode(_payload());
    _loadExercises();
  }

  @override
  void dispose() {
    _title.dispose();
    _goal.dispose();
    for (final sessions in _weekSessions) {
      for (final day in sessions) {
        day.dispose();
      }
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

  String _effectivePlanTitle() {
    final typed = _title.text.trim();
    if (typed.isNotEmpty) return typed;
    final existing = widget.plan?.title.trim();
    if (existing != null && existing.isNotEmpty) return existing;
    final member = widget.memberName?.trim();
    if (member != null && member.isNotEmpty) {
      return 'Giáo trình $member';
    }
    return 'Giáo trình tập luyện';
  }

  (int? dayIndex, int? sessionIndex, String? message) _validateWithDay() {
    final activeSessions = <(int dayIndex, int sessionIndex, _DayDraft draft)>[
      for (var d = 0; d < _weekSessions.length; d++)
        for (var s = 0; s < _weekSessions[d].length; s++)
          if (_weekSessions[d][s].exercises.isNotEmpty)
            (d, s, _weekSessions[d][s]),
    ];
    if (activeSessions.isEmpty) {
      return (null, null, 'Cần ít nhất một ngày có bài tập trong tuần.');
    }
    if (activeSessions.length > 30) {
      return (null, null, 'Giáo trình tối đa 30 buổi tập.');
    }
    for (final (d, s, day) in activeSessions) {
      for (final exercise in day.exercises) {
        if (exercise.isCustom) {
          if (exercise.customName.text.trim().isEmpty) {
            return (d, s, 'Vui lòng nhập tên bài tập.');
          }
        } else {
          if (_catalog.isEmpty) {
            return (d, s, 'Chưa có bài tập để chọn.');
          }
          if (exercise.exerciseId == null) {
            return (d, s, 'Vui lòng chọn bài tập.');
          }
          if (!_activeExerciseIds.contains(exercise.exerciseId)) {
            return (d, s, 'Bài tập không còn trong danh mục.');
          }
        }
        final reps = exercise.reps.text.trim();
        final duration = int.tryParse(exercise.duration.text.trim());
        if (reps.isEmpty && duration == null) {
          return (d, s, 'Cần số lần lặp hoặc thời lượng.');
        }
        if (exercise.duration.text.trim().isNotEmpty &&
            (duration == null || duration <= 0)) {
          return (d, s, 'Thời lượng phải là số dương.');
        }
        if (exercise.sets.text.trim().isNotEmpty &&
            (int.tryParse(exercise.sets.text.trim()) ?? 0) <= 0) {
          return (d, s, 'Số hiệp phải là số dương.');
        }
        final restRaw = exercise.rest.text.trim();
        final restVal = int.tryParse(restRaw);
        if (restRaw.isNotEmpty && (restVal == null || restVal < 0)) {
          return (d, s, 'Thời gian nghỉ phải là số nguyên không âm.');
        }
      }
      final encodedNotes = _encodeSessionNotes(day);
      if (encodedNotes != null && encodedNotes.length > 2000) {
        return (
          d,
          s,
          'Ghi chú & bài tự nhập trong buổi tập vượt quá 2000 ký tự.',
        );
      }
    }
    return (null, null, null);
  }

  String? _encodeSessionNotes(_DayDraft session) {
    final customExercises = <TrainingExercise>[
      for (var i = 0; i < session.exercises.length; i++)
        if (session.exercises[i].isCustom)
          TrainingExercise(
            exerciseId: 'custom-session-${i + 1}',
            exerciseName: session.exercises[i].customName.text.trim(),
            displayOrder: i + 1,
            sets: int.tryParse(session.exercises[i].sets.text.trim()),
            reps: session.exercises[i].reps.text.trim().isEmpty
                ? null
                : session.exercises[i].reps.text.trim(),
            durationSeconds: int.tryParse(
              session.exercises[i].duration.text.trim(),
            ),
            restSeconds: int.tryParse(session.exercises[i].rest.text.trim()),
            weightGuidance: session.exercises[i].weight.text.trim().isEmpty
                ? null
                : session.exercises[i].weight.text.trim(),
            notes: session.exercises[i].notes.text.trim().isEmpty
                ? null
                : session.exercises[i].notes.text.trim(),
            instructions: session.exercises[i].instructions.text.trim().isEmpty
                ? null
                : session.exercises[i].instructions.text.trim(),
            videoUrl: session.exercises[i].videoUrl.text.trim().isEmpty
                ? null
                : session.exercises[i].videoUrl.text.trim(),
            isCustom: true,
          ),
    ];
    return encodeDayNotesWithMetadata(
      session.notes.text,
      sessionMeta: TrainingSessionMeta(
        period: session.sessionPeriod,
        scheduledTime: session.scheduledTime,
        focusKey: session.selectedFocusKey,
      ),
      customExercises: customExercises,
    );
  }

  Map<String, Object?> _payload() => {
    'title': _effectivePlanTitle(),
    'goal': _goal.text.trim().isEmpty ? null : _goal.text.trim(),
    if (widget.plan?.aiReviewNotes != null)
      'aiReviewNotes': widget.plan!.aiReviewNotes,
    if (!_isWeeklyMode) ...{'startDate': null, 'endDate': null},
    'days': [
      for (var dayIndex = 0; dayIndex < _weekSessions.length; dayIndex++)
        for (
          var sessionIndex = 0;
          sessionIndex < _weekSessions[dayIndex].length;
          sessionIndex++
        )
          if (_weekSessions[dayIndex][sessionIndex].exercises.isNotEmpty)
            {
              'dayNumber': sessionIndex * DateTime.daysPerWeek + (dayIndex + 1),
              'scheduledDate': _isWeeklyMode
                  ? WeeklyPlanDates.dateForWeekday(
                      _effectiveWeekStart,
                      dayIndex + 1,
                    )
                  : null,
              'title': _effectiveDayTitle(
                dayIndex,
                sessionIndex,
                _weekSessions[dayIndex].length,
                _weekSessions[dayIndex][sessionIndex],
              ),
              'notes': _encodeSessionNotes(
                _weekSessions[dayIndex][sessionIndex],
              ),
              'exercises': [
                for (
                  var exerciseIndex = 0;
                  exerciseIndex <
                      _weekSessions[dayIndex][sessionIndex].exercises.length;
                  exerciseIndex++
                )
                  if (!_weekSessions[dayIndex][sessionIndex]
                      .exercises[exerciseIndex]
                      .isCustom)
                    {
                      'exerciseId': _weekSessions[dayIndex][sessionIndex]
                          .exercises[exerciseIndex]
                          .exerciseId,
                      'displayOrder': exerciseIndex + 1,
                      'sets': int.tryParse(
                        _weekSessions[dayIndex][sessionIndex]
                            .exercises[exerciseIndex]
                            .sets
                            .text
                            .trim(),
                      ),
                      'reps':
                          _weekSessions[dayIndex][sessionIndex]
                              .exercises[exerciseIndex]
                              .reps
                              .text
                              .trim()
                              .isEmpty
                          ? null
                          : _weekSessions[dayIndex][sessionIndex]
                                .exercises[exerciseIndex]
                                .reps
                                .text
                                .trim(),
                      'durationSeconds': int.tryParse(
                        _weekSessions[dayIndex][sessionIndex]
                            .exercises[exerciseIndex]
                            .duration
                            .text
                            .trim(),
                      ),
                      'restSeconds': int.tryParse(
                        _weekSessions[dayIndex][sessionIndex]
                            .exercises[exerciseIndex]
                            .rest
                            .text
                            .trim(),
                      ),
                      'weightGuidance':
                          _weekSessions[dayIndex][sessionIndex]
                              .exercises[exerciseIndex]
                              .weight
                              .text
                              .trim()
                              .isEmpty
                          ? null
                          : _weekSessions[dayIndex][sessionIndex]
                                .exercises[exerciseIndex]
                                .weight
                                .text
                                .trim(),
                      'notes':
                          _weekSessions[dayIndex][sessionIndex]
                              .exercises[exerciseIndex]
                              .notes
                              .text
                              .trim()
                              .isEmpty
                          ? null
                          : _weekSessions[dayIndex][sessionIndex]
                                .exercises[exerciseIndex]
                                .notes
                                .text
                                .trim(),
                    },
              ],
            },
    ],
  };

  Future<void> _save() => _saveDraftInternal(popOnSuccess: true);

  Future<bool> _saveDraftInternal({required bool popOnSuccess}) async {
    if (_busy || widget.readOnly) return false;
    final (errorDay, errorSession, validation) = _validateWithDay();
    if (validation != null) {
      setState(() {
        _error = validation;
        if (errorDay != null) {
          _selectedDayIndex = errorDay;
          _selectedSessionIndex = errorSession ?? 0;
        }
      });
      return false;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payload = _payload();
      if (widget.onSavePayload != null) {
        await widget.onSavePayload!(payload);
        _initialSnapshotJson = jsonEncode(payload);
        _savedAtLeastOnce = true;
        if (popOnSuccess && mounted) {
          _allowImmediatePop = true;
          Navigator.pop(context, 'saved');
        }
        return true;
      }
      final weeklyApi = _resolvedWeeklyApi;
      if (_isWeeklyMode && weeklyApi != null) {
        final result = await weeklyApi.saveDraft(
          memberId: widget.memberId,
          kind: WeeklyPlanKind.training,
          weekStart: _effectiveWeekStart,
          payload: payload,
          expectedDraftId: _draftId,
          expectedRevision: _draftRevision,
          baselinePublishedId: _baselinePublishedId,
        );
        _draftId = result.draft.id;
        _draftRevision = result.draft.revision;
        _initialSnapshotJson = jsonEncode(payload);
        _savedAtLeastOnce = true;
        WeeklyPlanCache.instance.invalidateMemberKind(
          userId: _cacheUserId,
          memberId: widget.memberId,
          kind: WeeklyPlanKind.training,
        );
        if (popOnSuccess && mounted) {
          _allowImmediatePop = true;
          Navigator.pop(context, result.draft.id);
        }
        return true;
      }
      final saved = widget.plan == null
          ? await widget.service.create(widget.memberId, payload)
          : await widget.service.update(widget.plan!.id, payload);
      _initialSnapshotJson = jsonEncode(payload);
      _savedAtLeastOnce = true;
      if (popOnSuccess && mounted) {
        _allowImmediatePop = true;
        Navigator.pop(context, saved.id);
      }
      return true;
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _error =
              (error.statusCode == 409 ||
                  error.code == 'DRAFT_CONFLICT' ||
                  error.code == 'DRAFT_ALREADY_EXISTS')
              ? 'Bản nháp vừa thay đổi ở nơi khác hoặc đã chuyển trạng thái. Vui lòng quay lại tải lại tuần mới nhất.'
              : error.message,
        );
      }
      return false;
    } catch (_) {
      if (mounted) setState(() => _error = 'Không lưu được giáo trình.');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewAndSendWeekly() async {
    final weeklyApi = _resolvedWeeklyApi;
    if (_busy || widget.readOnly || weeklyApi == null) return;
    if (widget.editingCurrent) {
      final (_, _, validation) = _validateWithDay();
      if (validation != null) {
        setState(() => _error = validation);
        return;
      }
      final changes = {
        'kind': WeeklyPlanKind.training.wire,
        'weekStart': _effectiveWeekStart,
        'baselinePublishedId':
            _baselinePublishedId ?? widget.baselinePublishedId,
        'payload': _payload(),
      };
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final preview = await weeklyApi.previewCurrent(
          widget.memberId,
          changes,
        );
        if (!mounted) return;
        setState(() => _busy = false);
        final confirmed = await showWeeklyPlanPreviewSheet(
          context,
          preview: preview,
          updating: true,
          useSolidGlassFallback: widget.useSolidGlassFallback,
        );
        if (confirmed != true || !mounted) return;
        final fingerprint = jsonEncode(changes);
        if (_currentUpdateFingerprint != fingerprint ||
            _currentUpdateIdempotencyKey == null) {
          _currentUpdateFingerprint = fingerprint;
          _currentUpdateIdempotencyKey =
              'update-${DateTime.now().microsecondsSinceEpoch}-${++_currentUpdateKeySeq}';
        }
        setState(() => _busy = true);
        await weeklyApi.updateCurrent(
          widget.memberId,
          changes,
          idempotencyKey: _currentUpdateIdempotencyKey,
        );
        _currentUpdateFingerprint = null;
        _currentUpdateIdempotencyKey = null;
        if (!mounted) return;
        WeeklyPlanCache.instance.invalidateMemberKind(
          userId: _cacheUserId,
          memberId: widget.memberId,
          kind: WeeklyPlanKind.training,
        );
        _allowImmediatePop = true;
        Navigator.pop(context, 'published');
      } on ApiException catch (e) {
        if (e.statusCode == 409 && e.code == 'IDEMPOTENCY_KEY_CONFLICT') {
          _currentUpdateFingerprint = null;
          _currentUpdateIdempotencyKey = null;
        }
        if (mounted) setState(() => _error = e.message);
      } catch (_) {
        if (mounted) {
          setState(() => _error = 'Không cập nhật được giáo án.');
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    if (_draftId == null || _isDirty) {
      final savedOk = await _saveDraftInternal(popOnSuccess: false);
      if (!savedOk || !mounted || _draftId == null) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final draftId = _draftId!;
      final preview = await weeklyApi.previewDraft(draftId);
      if (!mounted) return;
      setState(() => _busy = false);
      final confirmed = await showWeeklyPlanPreviewSheet(
        context,
        preview: preview,
        useSolidGlassFallback: widget.useSolidGlassFallback,
      );
      if (confirmed != true || !mounted) {
        if (mounted) {
          showCoachingSnackBar(
            context,
            'Đã giữ bản nháp, học viên chưa nhìn thấy bản này.',
          );
        }
        return;
      }
      final token = '$draftId:${_draftRevision ?? 0}';
      if (_publishKeyDraftToken != token || _publishIdempotencyKey == null) {
        _publishKeyDraftToken = token;
        _publishIdempotencyKey =
            'pub-$draftId-${_draftRevision ?? 0}-${DateTime.now().microsecondsSinceEpoch}';
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      await weeklyApi.publishDraft(
        draftId: draftId,
        expectedRevision: _draftRevision,
        idempotencyKey: _publishIdempotencyKey!,
      );
      WeeklyPlanCache.instance.invalidateMemberKind(
        userId: _cacheUserId,
        memberId: widget.memberId,
        kind: WeeklyPlanKind.training,
      );
      if (!mounted) return;
      _allowImmediatePop = true;
      Navigator.pop(context, 'published');
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không gửi được giáo trình.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handlePopAttempt(bool didPop) async {
    if (didPop || _busy) return;
    if (widget.readOnly || !_isDirty) {
      _allowImmediatePop = true;
      if (mounted) {
        Navigator.of(context).pop(_savedAtLeastOnce ? 'saved' : null);
      }
      return;
    }
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final useSolid =
        isLight ||
        widget.useSolidGlassFallback ||
        MetaGymTheme.isBlurReducedOf(context);
    final leave = await MetaGymNavigation.showDialogOnce<bool>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: useSolid ? colors.surface : colors.overlayGlass,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
          side: BorderSide(
            color: useSolid ? colors.border : colors.overlayGlassBorder,
            width: 1.1,
          ),
        ),
        title: Text(
          'Chưa lưu thay đổi?',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          widget.editingCurrent
              ? 'Rời đi sẽ bỏ thay đổi. Giáo án đã gửi vẫn giữ nguyên.'
              : 'Bạn có chỉnh sửa chưa lưu vào bản nháp. Rời đi sẽ bỏ các thay đổi mới vừa nhập.',
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(48, 48),
            ),
            child: const Text('Ở lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              ),
            ),
            child: const Text('Rời đi'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      _allowImmediatePop = true;
      Navigator.of(context).pop(_savedAtLeastOnce ? 'saved' : null);
    }
  }

  Future<void> _preview() async {
    final (errorDay, errorSession, validation) = _validateWithDay();
    if (validation != null) {
      setState(() {
        _error = validation;
        if (errorDay != null) {
          _selectedDayIndex = errorDay;
          _selectedSessionIndex = errorSession ?? 0;
        }
      });
      return;
    }
    setState(() => _error = null);
    final plan = TrainingPlan(
      id: widget.plan?.id ?? 'preview',
      title: _effectivePlanTitle(),
      goal: _goal.text.trim(),
      status: 'DRAFT',
      version: widget.plan?.version ?? 1,
      days: [
        for (var dayIndex = 0; dayIndex < _weekSessions.length; dayIndex++)
          for (
            var sessionIndex = 0;
            sessionIndex < _weekSessions[dayIndex].length;
            sessionIndex++
          )
            if (_weekSessions[dayIndex][sessionIndex].exercises.isNotEmpty)
              TrainingDay(
                dayNumber: sessionIndex * DateTime.daysPerWeek + (dayIndex + 1),
                title: _effectiveDayTitle(
                  dayIndex,
                  sessionIndex,
                  _weekSessions[dayIndex].length,
                  _weekSessions[dayIndex][sessionIndex],
                ),
                notes: _encodeSessionNotes(
                  _weekSessions[dayIndex][sessionIndex],
                ),
                exercises: [
                  for (
                    var exerciseIndex = 0;
                    exerciseIndex <
                        _weekSessions[dayIndex][sessionIndex].exercises.length;
                    exerciseIndex++
                  )
                    if (!_weekSessions[dayIndex][sessionIndex]
                        .exercises[exerciseIndex]
                        .isCustom)
                      () {
                        final draft = _weekSessions[dayIndex][sessionIndex]
                            .exercises[exerciseIndex];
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
              catalogById: {for (final item in _catalog) item.id: item},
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

  Future<void> _openCatalogPickerSheet(int dayIndex, int sessionIndex) async {
    final activeCatalog = _catalog
        .where((item) => _activeExerciseIds.contains(item.id))
        .toList();
    if (activeCatalog.isEmpty) return;

    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    var query = '';
    MuscleFocus? selectedFocusFilter;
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
          final matches = activeCatalog.where((item) {
            final matchesQuery =
                q.isEmpty ||
                item.name.toLowerCase().contains(q) ||
                (item.category?.toLowerCase().contains(q) ?? false) ||
                item.targetMuscles.any((m) => m.toLowerCase().contains(q));
            if (!matchesQuery) return false;
            if (selectedFocusFilter == null) return true;
            final focuses = resolveMuscleFocusSet(
              item.name,
              targetMuscles: item.targetMuscles,
            );
            return focuses.contains(selectedFocusFilter);
          }).toList();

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
                  maxHeight: MediaQuery.sizeOf(context).height * 0.78,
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
                        labelText: 'Tìm bài tập trong thư viện',
                        hintText: 'VD: Squat, Đẩy ngực, Vai...',
                      ),
                      style: _fieldTextStyle(colors),
                      onChanged: (val) => update(() => query = val),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _PickerMuscleFilterChip(
                            label: 'Tất cả',
                            selected: selectedFocusFilter == null,
                            onTap: () =>
                                update(() => selectedFocusFilter = null),
                          ),
                          for (final focus in selectableMuscleFocuses) ...[
                            const SizedBox(width: 6),
                            _PickerMuscleFilterChip(
                              label: muscleFocusLabel(focus),
                              selected: selectedFocusFilter == focus,
                              onTap: () => update(
                                () => selectedFocusFilter =
                                    selectedFocusFilter == focus ? null : focus,
                              ),
                            ),
                          ],
                        ],
                      ),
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
                              labelText: 'Số set mặc định',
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
                              labelText: 'Số rep mặc định',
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
                                final hasVideo =
                                    item.videoUrl?.trim().isNotEmpty == true;
                                return MetaGymMetricPanel(
                                  onTap: () => Navigator.pop(sheetCtx, item),
                                  padding: const EdgeInsets.all(10),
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
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: colors.textPrimary,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            if (item.category != null ||
                                                item.targetMuscles.isNotEmpty ||
                                                hasVideo) ...[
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
                                                  if (hasVideo) 'Có video',
                                                ].join(' · '),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: colors.textWarmMuted,
                                                  fontSize: 11,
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
                                      IconButton(
                                        tooltip: 'Xem hướng dẫn',
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                        onPressed: () =>
                                            MetaGymNavigation.pushOnce<void>(
                                              context,
                                              MetaGymPageRoute(
                                                builder: (_) =>
                                                    ExerciseDetailPage(
                                                      item: item,
                                                    ),
                                              ),
                                            ),
                                        icon: Icon(
                                          hasVideo
                                              ? Icons
                                                    .play_circle_outline_rounded
                                              : Icons.menu_book_outlined,
                                          size: 20,
                                          color: colors.textSecondary,
                                        ),
                                      ),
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
        final day = _weekSessions[dayIndex][sessionIndex];
        final emptyIndex = day.exercises.indexWhere(
          (e) => !e.isCustom && e.exerciseId == null,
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
    final exerciseNames = <String>[];
    final targetMuscles = <String>[];
    for (final draft in day.exercises) {
      if (draft.isCustom) {
        final name = draft.customName.text.trim();
        if (name.isNotEmpty) exerciseNames.add(name);
      } else {
        final item = _catalog
            .where((element) => element.id == draft.exerciseId)
            .firstOrNull;
        if (item != null) {
          exerciseNames.add(item.name);
          targetMuscles.addAll(item.targetMuscles);
        }
      }
    }
    return resolveMuscleFocusSet(
      day.title.text,
      exerciseNames: exerciseNames,
      targetMuscles: targetMuscles,
      explicitKey: includeExplicit ? day.selectedFocusKey : null,
    );
  }

  String _effectiveDayTitle(
    int dayIndex,
    int sessionIndex,
    int totalSessions,
    _DayDraft day,
  ) {
    final raw = day.title.text.trim();
    if (raw.isNotEmpty) return raw;
    final periodLabel = day.sessionPeriod?.label;
    final prefix = periodLabel != null
        ? '$periodLabel · ${_weekdayFull(dayIndex + 1)}'
        : totalSessions > 1
        ? '${_weekdayFull(dayIndex + 1)} (Buổi ${sessionIndex + 1})'
        : _weekdayFull(dayIndex + 1);
    if (day.selectedFocusKey != null) {
      final explicit = parseMuscleFocusSet(day.selectedFocusKey);
      if (explicit.isNotEmpty) {
        return '$prefix · ${summarizeMuscleFocuses(explicit)}';
      }
    }
    return prefix;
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
            child: Row(
              children: [
                MetaGymIcon(
                  MetaGymIcons.actionCoachPlans,
                  size: 20,
                  color: MetaGymTheme.brandOrange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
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
    final pageTitle =
        widget.titleOverride ??
        (widget.editingCurrent ? "Chỉnh sửa giáo án" : null) ??
        (_isWeeklyMode
            ? (_draftId != null
                  ? 'Sửa bản nháp · ${WeeklyPlanDates.formatRangeVi(_effectiveWeekStart)}'
                  : 'Soạn giáo án · ${WeeklyPlanDates.formatRangeVi(_effectiveWeekStart)}')
            : _reviewDraft
            ? 'Xem và sửa giáo án AI'
            : widget.plan == null
            ? 'Tạo giáo trình'
            : 'Sửa bản nháp');

    final activeDayIndex = _selectedDayIndex.clamp(0, _weekSessions.length - 1);
    final daySessions = _weekSessions[activeDayIndex];
    final activeSessionIndex = _selectedSessionIndex.clamp(
      0,
      daySessions.length - 1,
    );
    final activeDaysCount = _weekSessions
        .where((sessions) => sessions.any((d) => d.exercises.isNotEmpty))
        .length;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: PopScope<Object?>(
        canPop: _allowImmediatePop,
        onPopInvokedWithResult: (didPop, _) => _handlePopAttempt(didPop),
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
                                if (_reviewDraft ||
                                    widget.onSavePayload != null ||
                                    _isWeeklyMode) ...[
                                  MetaGymGlassCard(
                                    solid: widget.useSolidGlassFallback,
                                    margin: const EdgeInsets.only(bottom: 14),
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          children: [
                                            CoachingAvatar(
                                              fullName:
                                                  widget.memberName ??
                                                  'Học viên',
                                              size: 36,
                                              round: true,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Học viên: ${widget.memberName ?? 'đã chọn'} • ${widget.editingCurrent
                                                        ? 'Giáo án đã gửi'
                                                        : _isWeeklyMode
                                                        ? 'Bản nháp tuần'
                                                        : (widget.onSavePayload != null ? 'Chưa gửi' : 'Chưa áp dụng')}',
                                                    style: TextStyle(
                                                      color: colors.textPrimary,
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    widget.editingCurrent
                                                        ? 'Học viên chỉ thấy thay đổi sau khi bạn xác nhận cập nhật.'
                                                        : (_isWeeklyMode ||
                                                              widget.onSavePayload !=
                                                                  null)
                                                        ? 'Thay đổi chỉ lưu trong bản nháp riêng của Coach cho tới khi bạn bấm Xem trước & gửi.'
                                                        : 'Kiểm tra nội dung trước khi áp dụng cho học viên.',
                                                    style: TextStyle(
                                                      color:
                                                          colors.textSecondary,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        if ((widget.plan?.aiReviewNotes ??
                                                    widget.draftSummary)
                                                ?.isNotEmpty ==
                                            true) ...[
                                          const SizedBox(height: 12),
                                          Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: colors.metricPanelBg,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    MetaGymTheme.radiusInput,
                                                  ),
                                              border: Border.all(
                                                color: colors.metricPanelBorder,
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'GHI CHÚ & NGUỒN AI',
                                                  style: TextStyle(
                                                    color: colors.textSecondary,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: 0.6,
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                AiFormattedContent(
                                                  text:
                                                      widget
                                                          .plan
                                                          ?.aiReviewNotes ??
                                                      widget.draftSummary!,
                                                  textColor: colors.textPrimary,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 12),
                                        TextField(
                                          key: const Key('ai-plan-title'),
                                          controller: _title,
                                          maxLength: 150,
                                          style: _fieldTextStyle(colors),
                                          decoration: _inputDecoration(
                                            colors,
                                            labelText: 'Tên giáo án',
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        TextField(
                                          key: const Key('ai-plan-goal'),
                                          controller: _goal,
                                          maxLength: 1000,
                                          maxLines: 3,
                                          style: _fieldTextStyle(colors),
                                          decoration: _inputDecoration(
                                            colors,
                                            labelText: 'Mục tiêu giáo án',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                Row(
                                  children: [
                                    Expanded(
                                      child: _FormSectionHeader(
                                        svgAsset: MetaGymIcons.mediaDocument,
                                        icon: Icons.calendar_view_week_rounded,
                                        title: 'Cấu trúc ngày & bài tập',
                                        textColor: colors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '$activeDaysCount/7 ngày tập',
                                      style: TextStyle(
                                        color: colors.textWarmMuted,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures:
                                            MetaGymTheme.tabularFigures,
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
                                          hasDot: _weekSessions[i].any(
                                            (s) => s.exercises.isNotEmpty,
                                          ),
                                          onTap: () => setState(() {
                                            _selectedDayIndex = i;
                                            _selectedSessionIndex = 0;
                                          }),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                _buildDayCard(
                                  colors,
                                  isLight,
                                  activeDayIndex,
                                  activeSessionIndex,
                                ),
                                const SizedBox(height: 14),
                                if (!widget.readOnly)
                                  Row(
                                    children: [
                                      if (!widget.editingCurrent) ...[
                                        Expanded(
                                          child: CoachingSecondaryButton(
                                            key: Key(
                                              _isWeeklyMode
                                                  ? 'plan-form-save-draft-btn'
                                                  : 'plan-form-preview-btn',
                                            ),
                                            label: _isWeeklyMode
                                                ? 'Lưu bản nháp'
                                                : 'Xem trước',
                                            onPressed: _busy
                                                ? null
                                                : (_isWeeklyMode
                                                      ? _save
                                                      : _preview),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                      ],
                                      Expanded(
                                        child: CoachingPrimaryButton(
                                          key: Key(
                                            _isWeeklyMode
                                                ? 'plan-form-preview-send-btn'
                                                : 'plan-form-save-btn',
                                          ),
                                          label:
                                              widget.saveButtonLabel ??
                                              (_isWeeklyMode
                                                  ? (widget.editingCurrent
                                                        ? 'Xem trước & cập nhật'
                                                        : 'Xem trước & gửi')
                                                  : 'Lưu bản nháp'),
                                          loading: _busy,
                                          onPressed: _busy
                                              ? null
                                              : (_isWeeklyMode
                                                    ? _previewAndSendWeekly
                                                    : _save),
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
      ),
    );
  }

  Future<void> _pickSessionTime(int dayIndex, int sessionIndex) async {
    final day = _weekSessions[dayIndex][sessionIndex];
    final initial = _parseTimeOfDay(
      day.scheduledTime ?? day.sessionPeriod?.defaultTime ?? '06:30',
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      setState(() => day.scheduledTime = '$hh:$mm');
    }
  }

  TimeOfDay _parseTimeOfDay(String raw) {
    final parts = raw.split(':');
    final h = int.tryParse(parts.first) ?? 6;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 30) : 30;
    return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
  }

  String _sessionTabLabel(int sessionIndex, _DayDraft draft) {
    final base = draft.sessionPeriod?.shortLabel ?? 'Buổi ${sessionIndex + 1}';
    final time = draft.scheduledTime?.trim();
    return time != null && time.isNotEmpty ? '$base · $time' : base;
  }

  void _selectSessionPeriod(_DayDraft day, TrainingSessionPeriod period) {
    setState(() {
      if (day.sessionPeriod == period) {
        day.sessionPeriod = null;
        return;
      }
      final prevDefault = day.sessionPeriod?.defaultTime;
      day.sessionPeriod = period;
      if (day.scheduledTime == null ||
          day.scheduledTime!.trim().isEmpty ||
          day.scheduledTime == prevDefault) {
        day.scheduledTime = period.defaultTime;
      }
    });
  }

  Future<void> _openMusclePickerDialog(int dayIndex, int sessionIndex) async {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final day = _weekSessions[dayIndex][sessionIndex];
    await showDialog<void>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: isLight ? colors.surface : colors.overlayGlass,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
            side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
          ),
          contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: SingleChildScrollView(
              child: MuscleFocusPicker(
                key: Key('plan-day-muscle-picker-$dayIndex-$sessionIndex'),
                title: 'Chọn nhóm cơ sẽ tập',
                selectedKey: day.selectedFocusKey,
                inferredTargets: _resolveDayFocuses(
                  day,
                  includeExplicit: false,
                ),
                onSelected: (value) {
                  setState(() => day.selectedFocusKey = value);
                  setDialogState(() {});
                },
              ),
            ),
          ),
          actions: [
            FilledButton(
              key: const Key('plan-day-muscle-picker-done'),
              onPressed: () => Navigator.pop(dialogContext),
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrange,
                foregroundColor: MetaGymTheme.onBrandOrange,
                minimumSize: const Size(84, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                ),
              ),
              child: const Text(
                'Xong',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDayCard(
    MetaGymColors colors,
    bool isLight,
    int dayIndex,
    int sessionIndex,
  ) {
    final sessions = _weekSessions[dayIndex];
    final day = sessions[sessionIndex];
    final hasExercises = day.exercises.isNotEmpty;
    final dayTotalSets = day.exercises.fold<int>(
      0,
      (sum, e) => sum + (int.tryParse(e.sets.text.trim()) ?? 0),
    );
    final summaryText = !hasExercises
        ? 'Ngày nghỉ phục hồi'
        : dayTotalSets > 0
        ? '${day.exercises.length} bài · $dayTotalSets hiệp/buổi'
        : '${day.exercises.length} bài tập/buổi';
    final dayTitleKey = sessionIndex == 0
        ? Key('day-title-$dayIndex')
        : Key('day-title-$dayIndex-$sessionIndex');
    final dayFocuses = _resolveDayFocuses(day);
    final hasDualDayFocus = hasDualMuscleView(dayFocuses);
    final dayFocusSummary = dayFocuses.isEmpty
        ? 'Chạm để chọn nhóm cơ sẽ tập'
        : summarizeMuscleFocuses(dayFocuses);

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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var s = 0; s < sessions.length; s++) ...[
                  if (s > 0) const SizedBox(width: 6),
                  _PickerMuscleFilterChip(
                    key: Key('plan-session-tab-$dayIndex-$s'),
                    label: _sessionTabLabel(s, sessions[s]),
                    selected: s == sessionIndex,
                    onTap: () => setState(() => _selectedSessionIndex = s),
                  ),
                ],
                if (sessions.length < 4) ...[
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    key: Key('plan-add-session-$dayIndex'),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            final nextPeriod =
                                TrainingSessionPeriod.suggestNext(
                                  sessions.map((item) => item.sessionPeriod),
                                );
                            sessions.add(
                              _DayDraft(
                                sessionPeriod: nextPeriod,
                                scheduledTime: nextPeriod.defaultTime,
                              ),
                            );
                            _selectedSessionIndex = sessions.length - 1;
                          }),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MetaGymTheme.brandOrange,
                      backgroundColor: colors.metricPanelBg,
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: BorderSide(
                        color: MetaGymTheme.brandOrange.withValues(alpha: 0.45),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(
                      'Thêm buổi',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                if (sessions.length > 1) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    key: Key('plan-remove-session-$dayIndex-$sessionIndex'),
                    tooltip: 'Xóa buổi này',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            sessions.removeAt(sessionIndex).dispose();
                            _selectedSessionIndex = _selectedSessionIndex.clamp(
                              0,
                              sessions.length - 1,
                            );
                          }),
                    icon: MetaGymSvgIcon(
                      MetaGymIcons.commonDelete,
                      size: 18,
                      color: colors.error,
                      fallbackIcon: Icons.delete_outline_rounded,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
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
                  'THÔNG TIN BUỔI TẬP',
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: isLight
                        ? colors.canvas.withValues(alpha: 0.65)
                        : colors.canvas.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.metricPanelBorder),
                  ),
                  child: Row(
                    children: [
                      for (final period in TrainingSessionPeriod.values)
                        Expanded(
                          child: _SessionPeriodSegment(
                            key: Key(
                              'plan-session-period-$dayIndex-$sessionIndex-${period.key}',
                            ),
                            label: period.shortLabel,
                            selected: day.sessionPeriod == period,
                            onTap: _busy
                                ? null
                                : () => _selectSessionPeriod(day, period),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Giờ tập',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: Key('plan-session-time-$dayIndex-$sessionIndex'),
                      onPressed: _busy
                          ? null
                          : () => _pickSessionTime(dayIndex, sessionIndex),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: day.scheduledTime != null
                            ? colors.primaryText
                            : colors.textSecondary,
                        backgroundColor: colors.metricPanelBg,
                        minimumSize: const Size(44, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        side: BorderSide(
                          color: day.scheduledTime != null
                              ? MetaGymTheme.brandOrange.withValues(alpha: 0.45)
                              : colors.metricPanelBorder,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      icon: const Icon(Icons.schedule_rounded, size: 16),
                      label: Text(
                        day.scheduledTime ?? 'Chọn giờ',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                    ),
                    if (day.scheduledTime != null)
                      IconButton(
                        tooltip: 'Xóa giờ tập',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        onPressed: _busy
                            ? null
                            : () => setState(() => day.scheduledTime = null),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                MetaGymTap(
                  key: Key(
                    'plan-day-muscle-picker-btn-$dayIndex-$sessionIndex',
                  ),
                  borderRadius: BorderRadius.circular(12),
                  onTap: _busy
                      ? null
                      : () => _openMusclePickerDialog(dayIndex, sessionIndex),
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.metricPanelBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.metricPanelBorder),
                    ),
                    child: Row(
                      children: [
                        MuscleAnatomyTile(
                          focuses: dayFocuses,
                          width: hasDualDayFocus ? 44 : 36,
                          height: 46,
                          selected: true,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Nhóm cơ minh họa',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                dayFocusSummary,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: dayFocuses.isNotEmpty
                                      ? colors.primaryText
                                      : colors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.chipActiveBg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: MetaGymTheme.brandOrange.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                          child: Text(
                            'Chọn',
                            style: TextStyle(
                              color: colors.primaryText,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: dayTitleKey,
                  controller: day.title,
                  maxLength: 120,
                  style: _fieldTextStyle(colors),
                  onChanged: (_) => setState(() {}),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Tên buổi tập (tùy chọn)',
                    hintText:
                        'VD: Sáng · Cardio giảm mỡ hoặc Chiều · Ngực & Vai',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Divider(color: colors.border.withValues(alpha: 0.7), height: 1),
          const SizedBox(height: 10),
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
          const SizedBox(height: 8),
          for (
            var exerciseIndex = 0;
            exerciseIndex < day.exercises.length;
            exerciseIndex++
          )
            _exerciseFields(
              colors,
              isLight,
              dayIndex,
              sessionIndex,
              exerciseIndex,
            ),
          Row(
            children: [
              if (_activeExerciseIds.isNotEmpty) ...[
                Expanded(
                  flex: 3,
                  child: OutlinedButton.icon(
                    key: Key(
                      sessionIndex == 0
                          ? 'plan-open-catalog-picker-$dayIndex'
                          : 'plan-open-catalog-picker-$dayIndex-$sessionIndex',
                    ),
                    onPressed: _busy
                        ? null
                        : () => _openCatalogPickerSheet(dayIndex, sessionIndex),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MetaGymTheme.brandOrange,
                      backgroundColor: colors.metricPanelBg,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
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
                    label: const Text(
                      'Chọn từ thư viện',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: _activeExerciseIds.isNotEmpty ? 2 : 1,
                child: OutlinedButton.icon(
                  key: Key(
                    sessionIndex == 0
                        ? 'plan-add-custom-exercise-$dayIndex'
                        : 'plan-add-custom-exercise-$dayIndex-$sessionIndex',
                  ),
                  onPressed: _busy
                      ? null
                      : () => setState(
                          () =>
                              day.exercises.add(_ExerciseDraft(isCustom: true)),
                        ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.reflection,
                    backgroundColor: colors.metricPanelBg,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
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
                  label: const Text(
                    'Tự nhập',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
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
    int sessionIndex,
    int exerciseIndex,
  ) {
    final day = _weekSessions[dayIndex][sessionIndex];
    final draft = day.exercises[exerciseIndex];
    final selectedItem = draft.isCustom
        ? null
        : _catalog.where((item) => item.id == draft.exerciseId).firstOrNull;
    final exerciseFocuses = draft.isCustom
        ? resolveMuscleFocusSet(draft.customName.text.trim())
        : selectedItem == null
        ? const <MuscleFocus>{}
        : resolveMuscleFocusSet(
            selectedItem.name,
            targetMuscles: selectedItem.targetMuscles,
          );
    final prescriptionSummary = _draftPrescriptionLabel(draft);
    final keyPrefix = sessionIndex == 0
        ? '$dayIndex-$exerciseIndex'
        : '$dayIndex-s$sessionIndex-$exerciseIndex';
    final hasVideoUrlInNotes = extractExternalUrls(draft.notes.text).isNotEmpty;
    final hasCustomVideoUrl = extractExternalUrls(draft.videoUrl.text)
        .isNotEmpty;
    final subtleWarmSurface = isLight
        ? colors.surface
        : colors.canvas.withValues(alpha: 0.30);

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
                            color: colors.chipActiveBg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: MetaGymTheme.brandOrange.withValues(
                                alpha: 0.36,
                              ),
                            ),
                          ),
                          child: Text(
                            'Bài #${exerciseIndex + 1}',
                            style: TextStyle(
                              color: colors.primaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: MetaGymTheme.tabularFigures,
                            ),
                          ),
                        ),
                        if (draft.isCustom)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: subtleWarmSurface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: colors.metricPanelBorder,
                              ),
                            ),
                            child: Text(
                              'Ngoài thư viện',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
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
                              color: subtleWarmSurface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: colors.metricPanelBorder,
                              ),
                            ),
                            child: Text(
                              prescriptionSummary,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Xóa bài tập',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        day.exercises.removeAt(exerciseIndex).dispose();
                      }),
                icon: MetaGymSvgIcon(
                  MetaGymIcons.commonDelete,
                  size: 19,
                  color: colors.error,
                  fallbackIcon: Icons.delete_outline_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!draft.isCustom) ...[
            DropdownButtonFormField<String>(
              key: Key('exercise-choice-$keyPrefix'),
              initialValue: draft.exerciseId,
              isExpanded: true,
              dropdownColor: isLight ? colors.surface : colors.overlayGlass,
              iconEnabledColor: colors.textSecondary,
              style: _fieldTextStyle(colors),
              decoration: _inputDecoration(
                colors,
                labelText: 'Bài tập từ thư viện',
              ),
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
            if (selectedItem != null) ...[
              const SizedBox(height: 8),
              MetaGymTap(
                key: Key('exercise-open-guide-$keyPrefix'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => MetaGymNavigation.pushOnce<void>(
                  context,
                  MetaGymPageRoute(
                    builder: (_) => ExerciseDetailPage(item: selectedItem),
                  ),
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: subtleWarmSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.metricPanelBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selectedItem.videoUrl?.trim().isNotEmpty == true
                            ? Icons.play_circle_outline_rounded
                            : Icons.menu_book_outlined,
                        size: 20,
                        color: MetaGymTheme.brandOrange,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Dùng hướng dẫn từ thư viện bài tập',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              selectedItem.instructions?.trim().isNotEmpty ==
                                      true
                                  ? selectedItem.instructions!.trim()
                                  : selectedItem.targetMuscles.isNotEmpty
                                  ? selectedItem.targetMuscles.join(' · ')
                                  : 'Chạm để xem kỹ thuật & lưu ý an toàn',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 11,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Xem',
                        style: TextStyle(
                          color: colors.primaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: colors.primaryText,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ] else ...[
            TextField(
              key: Key('exercise-custom-name-$keyPrefix'),
              controller: draft.customName,
              maxLength: 120,
              style: _fieldTextStyle(colors),
              onChanged: (_) => setState(() {}),
              decoration: _inputDecoration(
                colors,
                labelText: 'Tên bài tập ngoài thư viện',
                hintText: 'VD: Chạy bộ ngoài trời, Hít đất kim cương...',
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
                    labelText: 'Số set',
                    hintText: 'VD: 4',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: Key('exercise-reps-$keyPrefix'),
                  controller: draft.reps,
                  style: _fieldTextStyle(colors),
                  onChanged: (_) => setState(() {}),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Số rep',
                    hintText: 'VD: 10 hoặc 8-12',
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
                  key: Key('exercise-rest-$keyPrefix'),
                  controller: draft.rest,
                  keyboardType: TextInputType.number,
                  style: _fieldTextStyle(colors),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Nghỉ (giây)',
                    hintText: 'VD: 90',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: Key('exercise-weight-$keyPrefix'),
                  controller: draft.weight,
                  maxLength: 100,
                  style: _fieldTextStyle(colors),
                  decoration: _inputDecoration(
                    colors,
                    labelText: 'Mức tạ gợi ý',
                    hintText: 'VD: 60kg',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: draft.duration,
            keyboardType: TextInputType.number,
            style: _fieldTextStyle(colors),
            onChanged: (_) => setState(() {}),
            decoration: _inputDecoration(
              colors,
              labelText: 'Thời lượng (giây)',
              hintText: 'VD: 45 (tùy chọn)',
            ),
          ),
          const SizedBox(height: 10),
          if (draft.isCustom) ...[
            TextField(
              key: Key('exercise-video-url-$keyPrefix'),
              controller: draft.videoUrl,
              keyboardType: TextInputType.url,
              maxLength: 300,
              style: _fieldTextStyle(colors),
              onChanged: (_) => setState(() {}),
              decoration: _inputDecoration(
                colors,
                labelText: 'Link video hướng dẫn (tùy chọn)',
                hintText: 'https://youtube.com/... hoặc link video MP4',
              ),
            ),
            if (hasCustomVideoUrl) ...[
              const SizedBox(height: 2),
              Text(
                '✓ Đã gắn link video hướng dẫn',
                style: TextStyle(
                  color: colors.success,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key: Key('exercise-instructions-$keyPrefix'),
              controller: draft.instructions,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              style: _fieldTextStyle(colors),
              decoration: _inputDecoration(
                colors,
                labelText: 'Hướng dẫn thực hiện (tùy chọn)',
                hintText: 'Bước 1: ...\nBước 2: ...',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: Key('exercise-notes-$keyPrefix'),
              controller: draft.notes,
              keyboardType: TextInputType.multiline,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              style: _fieldTextStyle(colors),
              onChanged: (_) => setState(() {}),
              decoration: _inputDecoration(
                colors,
                labelText: 'Ghi chú cho học viên (tùy chọn)',
                hintText: 'VD: Giữ nhịp thở đều, tăng tạ nhẹ ở hiệp cuối...',
              ),
            ),
          ] else ...[
            TextField(
              key: Key('exercise-notes-$keyPrefix'),
              controller: draft.notes,
              maxLines: 2,
              maxLength: 500,
              style: _fieldTextStyle(colors),
              onChanged: (_) => setState(() {}),
              decoration: _inputDecoration(
                colors,
                labelText: 'Ghi chú & link video ngoài (tùy chọn)',
                hintText: 'Ghi chú kỹ thuật hoặc dán link video (YouTube, Drive...) cho học viên xem',
              ),
            ),
            if (hasVideoUrlInNotes) ...[
              const SizedBox(height: 2),
              Text(
                '✓ Đã gắn link video tham khảo trong ghi chú',
                style: TextStyle(
                  color: colors.success,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SessionPeriodSegment extends StatelessWidget {
  const _SessionPeriodSegment({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final radius = BorderRadius.circular(9);
    return Material(
      color: selected ? colors.chipActiveBg : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: selected
              ? MetaGymTheme.brandOrange.withValues(alpha: 0.45)
              : Colors.transparent,
          width: 1.0,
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
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    color: selected ? colors.primaryText : colors.textSecondary,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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

class _PickerMuscleFilterChip extends StatelessWidget {
  const _PickerMuscleFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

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
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected
                      ? (isLight ? colors.primaryText : colors.chipActiveText)
                      : colors.textSecondary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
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
  _DayDraft({this.sessionPeriod, this.scheduledTime})
    : title = TextEditingController(),
      notes = TextEditingController(),
      exercises = [];

  _DayDraft.fromPlan(TrainingDay day)
    : title = TextEditingController(text: day.title),
      notes = TextEditingController(text: day.displayNotes),
      exercises = day.effectiveExercises.map(_ExerciseDraft.fromPlan).toList(),
      sessionPeriod = day.effectiveSessionPeriod,
      scheduledTime = day.sessionTime,
      selectedFocusKey = day.explicitFocusKey;

  final TextEditingController title;
  final TextEditingController notes;
  final List<_ExerciseDraft> exercises;
  TrainingSessionPeriod? sessionPeriod;
  String? scheduledTime;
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
  _ExerciseDraft({this.isCustom = false})
    : customName = TextEditingController(),
      sets = TextEditingController(),
      reps = TextEditingController(),
      duration = TextEditingController(),
      rest = TextEditingController(),
      weight = TextEditingController(),
      videoUrl = TextEditingController(),
      instructions = TextEditingController(),
      notes = TextEditingController();

  _ExerciseDraft.fromPlan(TrainingExercise exercise)
    : isCustom = exercise.isCustom,
      exerciseId = exercise.isCustom ? null : exercise.exerciseId,
      customName = TextEditingController(
        text: exercise.isCustom ? exercise.exerciseName : '',
      ),
      sets = TextEditingController(text: exercise.sets?.toString()),
      reps = TextEditingController(text: exercise.reps),
      duration = TextEditingController(
        text: exercise.durationSeconds?.toString(),
      ),
      rest = TextEditingController(text: exercise.restSeconds?.toString()),
      weight = TextEditingController(text: exercise.weightGuidance),
      videoUrl = TextEditingController(text: exercise.videoUrl),
      instructions = TextEditingController(text: exercise.instructions),
      notes = TextEditingController(text: exercise.notes);

  final bool isCustom;
  String? exerciseId;
  final TextEditingController customName;
  final TextEditingController sets;
  final TextEditingController reps;
  final TextEditingController duration;
  final TextEditingController rest;
  final TextEditingController weight;
  final TextEditingController videoUrl;
  final TextEditingController instructions;
  final TextEditingController notes;

  void dispose() {
    customName.dispose();
    sets.dispose();
    reps.dispose();
    duration.dispose();
    rest.dispose();
    weight.dispose();
    videoUrl.dispose();
    instructions.dispose();
    notes.dispose();
  }
}
