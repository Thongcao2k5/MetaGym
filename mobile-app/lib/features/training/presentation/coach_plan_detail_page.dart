import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/training_plan_content.dart';
import 'package:meta_gym_app/features/training/presentation/widgets/weekly_plan_widgets.dart';

class CoachPlanDetailPage extends StatefulWidget {
  const CoachPlanDetailPage({
    required this.service,
    this.id,
    this.memberId,
    this.memberName,
    this.readOnly = false,
    this.useSolidGlassFallback = false,
    this.initialWeekStart,
    this.apiClient,
    super.key,
  }) : assert(
         id != null || memberId != null,
         'Either id or memberId must be provided.',
       );

  final String? id;
  final CoachTrainingService service;
  final String? memberId;
  final String? memberName;
  final bool readOnly;
  final bool useSolidGlassFallback;
  final String? initialWeekStart;
  final ApiClient? apiClient;

  @override
  State<CoachPlanDetailPage> createState() => _CoachPlanDetailPageState();
}

class _CoachPlanDetailPageState extends State<CoachPlanDetailPage> {
  TrainingPlan? _plan;
  WeeklyPlanBundle? _weeklyBundle;
  late String _weekStart;
  MetaGymCalendarMode _emptyMode = MetaGymCalendarMode.week;
  DateTime? _emptySelectedDate;
  bool _viewingPublished = false;
  List<TrainingPlan> _archivedPlans = const [];
  Map<String, CatalogItem> _catalogById = const {};
  bool _loading = true;
  String? _error;
  String? _actionError;
  bool _busy = false;
  String? _publishKeyDraftToken;
  String? _publishIdempotencyKey;

  ApiClient? get _resolvedApiClient {
    if (widget.apiClient != null) return widget.apiClient;
    final service = widget.service;
    if (service is CoachTrainingApi) return service.client;
    return null;
  }

  bool get _isWeeklyMode =>
      widget.id == null &&
      widget.memberId != null &&
      _resolvedApiClient != null;

  WeeklyPlanApi? get _weeklyApi {
    final client = _resolvedApiClient;
    return client == null ? null : WeeklyPlanApi(client);
  }

  String get _cacheUserId =>
      optionalProvider<SessionController>(context)?.user?.id ?? 'coach';

  @override
  void initState() {
    super.initState();
    _weekStart =
        widget.initialWeekStart ?? WeeklyPlanDates.resolveCurrentWeekStart();
    _load();
  }

  Future<void> _loadCatalog() async {
    try {
      final catalog = await widget.service.getExercises();
      if (!mounted) return;
      setState(() {
        _catalogById = {for (final item in catalog) item.id: item};
      });
    } catch (_) {
      // Catalog lookup enriches anatomy & guide links without blocking the plan.
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      _actionError = null;
    });
    try {
      if (_isWeeklyMode) {
        await _loadWeekly(forceRefresh: forceRefresh);
        return;
      }
      if (widget.id != null) {
        final plan = await widget.service.getPlan(widget.id!);
        if (mounted) {
          setState(() {
            _plan = plan;
            _archivedPlans = const [];
          });
          await _loadCatalog();
        }
        return;
      }

      final plans = await widget.service.getPlans(widget.memberId!);
      final visible = plans;
      final archived = visible.where((p) => p.status == 'ARCHIVED').toList();
      TrainingPlan? current =
          visible.where((p) => p.status == 'ACTIVE').firstOrNull ??
          (widget.service is! CoachTrainingApi
              ? visible.where((p) => p.status == 'DRAFT').firstOrNull
              : null);
      if (current != null) {
        final baseCurrent = current;
        try {
          current = await widget.service.getPlan(baseCurrent.id);
        } catch (_) {
          if (baseCurrent.days.isEmpty) rethrow;
        }
      }
      if (mounted) {
        setState(() {
          _plan = current;
          _archivedPlans = archived;
        });
        if (current != null) {
          await _loadCatalog();
        }
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được giáo trình.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadWeekly({bool forceRefresh = false}) async {
    final weeklyApi = _weeklyApi;
    final memberId = widget.memberId;
    if (weeklyApi == null || memberId == null) return;
    final userId = _cacheUserId;
    final cacheKey = WeeklyPlanCacheKey(
      userId: userId,
      memberId: memberId,
      kind: WeeklyPlanKind.training,
      weekStart: _weekStart,
    );
    final requestToken = WeeklyPlanCache.instance.beginRequest(
      cacheKey.scopeKey,
    );
    if (!forceRefresh) {
      final cached = WeeklyPlanCache.instance.getBundle(cacheKey);
      if (cached != null && mounted) {
        setState(() {
          _weeklyBundle = cached;
          _plan = _pickPlanFromBundle(cached);
        });
      }
    }
    final bundle = await weeklyApi.getBundle(
      memberId: memberId,
      kind: WeeklyPlanKind.training,
      weekStart: _weekStart,
    );
    if (!WeeklyPlanCache.instance.isLatestRequest(
      cacheKey.scopeKey,
      requestToken,
    )) {
      return;
    }
    WeeklyPlanCache.instance.putBundleIfLatest(cacheKey, requestToken, bundle);
    List<TrainingPlan> archived = _archivedPlans;
    try {
      final allPlans = await widget.service.getPlans(memberId);
      archived = allPlans.where((p) => p.status == 'ARCHIVED').toList();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _weeklyBundle = bundle;
      if (bundle.draft == null || bundle.publishedTrainingPlan == null)
        _viewingPublished = false;
      _plan = _pickPlanFromBundle(bundle);
      _archivedPlans = archived;
    });
    if (_plan != null) {
      await _loadCatalog();
    }
  }

  TrainingPlan? _pickPlanFromBundle(WeeklyPlanBundle bundle) {
    if (_viewingPublished && bundle.publishedTrainingPlan != null) {
      return bundle.publishedTrainingPlan;
    }
    if (bundle.draft != null) {
      return bundle.draft!.toTrainingPlan();
    }
    return bundle.publishedTrainingPlan;
  }

  void _onWeekChanged(String nextWeekStart) {
    if (nextWeekStart == _weekStart) return;
    setState(() {
      _weekStart = nextWeekStart;
      _emptySelectedDate = null;
      _viewingPublished = false;
      _weeklyBundle = null;
      _plan = null;
      _actionError = null;
    });
    _load();
  }

  Future<void> _createManualWeekly() async {
    if (widget.readOnly || _busy || widget.memberId == null) return;
    final bundle = _weeklyBundle;
    if (bundle?.draft != null) {
      await _openWeeklyDraftForm(bundle!.draft!);
      return;
    }
    final saved = await MetaGymNavigation.pushOnce<String>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachPlanFormPage(
          memberId: widget.memberId!,
          memberName: widget.memberName,
          useSolidGlassFallback: widget.useSolidGlassFallback,
          service: widget.service,
          weekStart: _weekStart,
          baselinePublishedId: bundle?.publishedRaw?['id']?.toString(),
          weeklyPlanApi: _weeklyApi,
        ),
      ),
    );
    if (saved != null && mounted) {
      WeeklyPlanCache.instance.invalidateMemberKind(
        userId: _cacheUserId,
        memberId: widget.memberId!,
        kind: WeeklyPlanKind.training,
      );
      await _load(forceRefresh: true);
    }
  }

  Future<void> _copyPreviousWeek() async {
    final weeklyApi = _weeklyApi;
    final memberId = widget.memberId;
    if (widget.readOnly || _busy || weeklyApi == null || memberId == null) {
      return;
    }
    final bundle = _weeklyBundle;
    if (bundle?.canCopyPreviousWeek == false) return;
    if (bundle?.draft != null) {
      final colors = MetaGymColors.of(context);
      final isLight = Theme.of(context).brightness == Brightness.light;
      final useSolid =
          isLight ||
          widget.useSolidGlassFallback ||
          MetaGymTheme.isBlurReducedOf(context);
      final confirmed = await MetaGymNavigation.showDialogOnce<bool>(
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
            'Thay bản nháp tuần này?',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'Tuần này đã có bản nháp đang soạn. Sao chép tuần trước sẽ ghi đè bản nháp hiện tại.',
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
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrangeAccessible,
                foregroundColor: MetaGymTheme.onPrimary,
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                ),
              ),
              child: const Text('Sao chép thay thế'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      final draft = bundle?.draft;
      final publishedId = bundle?.publishedRaw?['id']?.toString();
      final result = await weeklyApi.copyPreviousWeek(
        memberId: memberId,
        kind: WeeklyPlanKind.training,
        weekStart: _weekStart,
        expectedDraftId: draft?.id,
        expectedRevision: draft?.revision,
        baselinePublishedId: publishedId,
        replaceExisting: draft != null,
      );
      WeeklyPlanCache.instance.invalidateMemberKind(
        userId: _cacheUserId,
        memberId: memberId,
        kind: WeeklyPlanKind.training,
      );
      if (!mounted) return;
      showCoachingSnackBar(
        context,
        'Đã sao chép giáo án tuần trước vào bản nháp.',
      );
      await _load(forceRefresh: true);
      if (mounted) {
        await _openWeeklyDraftForm(result.draft);
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _actionError = 'Không sao chép được giáo án tuần trước.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openWeeklyDraftForm(
    WeeklyPlanDraft draft, {
    int? initialWeekday,
    TrainingSessionPeriod? addSessionWithPeriod,
  }) async {
    if (widget.readOnly || widget.memberId == null) return;
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    final saved = await MetaGymNavigation.pushOnce<String>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachPlanFormPage(
          memberId: widget.memberId!,
          memberName: widget.memberName,
          useSolidGlassFallback: widget.useSolidGlassFallback,
          plan: draft.toTrainingPlan(),
          service: widget.service,
          initialWeekday: initialWeekday,
          addSessionWithPeriod: addSessionWithPeriod,
          weekStart: draft.weekStart,
          draftId: draft.id,
          draftRevision: draft.revision,
          baselinePublishedId: draft.publishedPlanId,
          weeklyPlanApi: _weeklyApi,
        ),
      ),
    );
    if (saved != null && mounted) {
      WeeklyPlanCache.instance.invalidateMemberKind(
        userId: _cacheUserId,
        memberId: widget.memberId!,
        kind: WeeklyPlanKind.training,
      );
      await _load(forceRefresh: true);
    }
  }

  Future<void> _editPublishedWeekly({
    int? initialWeekday,
    TrainingSessionPeriod? addSessionWithPeriod,
  }) async {
    final current = _weeklyBundle?.publishedTrainingPlan;
    final memberId = widget.memberId;
    if (widget.readOnly || _busy || current == null || memberId == null) return;
    final saved = await MetaGymNavigation.pushOnce<String>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachPlanFormPage(
          memberId: memberId,
          memberName: widget.memberName,
          plan: current,
          service: widget.service,
          weeklyPlanApi: _weeklyApi,
          weekStart: _weekStart,
          baselinePublishedId: current.id,
          editingCurrent: true,
          initialWeekday: initialWeekday,
          addSessionWithPeriod: addSessionWithPeriod,
          useSolidGlassFallback: widget.useSolidGlassFallback,
        ),
      ),
    );
    if (mounted && saved != null) await _load(forceRefresh: true);
  }

  Future<void> _previewAndSendWeeklyDraft(WeeklyPlanDraft draft) async {
    final weeklyApi = _weeklyApi;
    final memberId = widget.memberId;
    if (widget.readOnly || _busy || weeklyApi == null || memberId == null) {
      return;
    }
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      final preview = await weeklyApi.previewDraft(draft.id);
      if (!mounted) return;
      setState(() => _busy = false);
      final confirmed = await showWeeklyPlanPreviewSheet(
        context,
        preview: preview,
        useSolidGlassFallback: widget.useSolidGlassFallback,
      );
      if (confirmed != true || !mounted) return;

      final token = '${draft.id}:${draft.revision}';
      if (_publishKeyDraftToken != token || _publishIdempotencyKey == null) {
        _publishKeyDraftToken = token;
        _publishIdempotencyKey =
            'pub-${draft.id}-${draft.revision}-${DateTime.now().microsecondsSinceEpoch}';
      }
      setState(() {
        _busy = true;
        _actionError = null;
      });
      await weeklyApi.publishDraft(
        draftId: draft.id,
        expectedRevision: draft.revision,
        idempotencyKey: _publishIdempotencyKey!,
      );
      _publishKeyDraftToken = null;
      _publishIdempotencyKey = null;
      WeeklyPlanCache.instance.invalidateMemberKind(
        userId: _cacheUserId,
        memberId: memberId,
        kind: WeeklyPlanKind.training,
      );
      if (!mounted) return;
      showCoachingSnackBar(
        context,
        'Đã gửi giáo án tuần ${WeeklyPlanDates.formatRangeVi(_weekStart)} cho học viên.',
      );
      await _load(forceRefresh: true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'Không gửi được giáo trình tuần.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    if (_isWeeklyMode) {
      await _createManualWeekly();
      return;
    }
    if (widget.readOnly || _plan != null || widget.memberId == null) return;
    final saved = await MetaGymNavigation.pushOnce<String>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachPlanFormPage(
          memberId: widget.memberId!,
          memberName: widget.memberName,
          useSolidGlassFallback: widget.useSolidGlassFallback,
          service: widget.service,
        ),
      ),
    );
    if (saved != null && mounted) await _load();
  }

  Future<void> _edit({
    int? initialWeekday,
    TrainingSessionPeriod? addSessionWithPeriod,
  }) async {
    if (_isWeeklyMode) {
      final bundle = _weeklyBundle;
      if (bundle?.draft != null) {
        await _openWeeklyDraftForm(
          bundle!.draft!,
          initialWeekday: initialWeekday,
          addSessionWithPeriod: addSessionWithPeriod,
        );
      } else if (bundle?.publishedRaw != null) {
        await _editPublishedWeekly(
          initialWeekday: initialWeekday,
          addSessionWithPeriod: addSessionWithPeriod,
        );
      }
      return;
    }
    final plan = _plan;
    if (widget.readOnly ||
        plan == null ||
        (widget.service is CoachTrainingApi
            ? !['ACTIVE', 'DRAFT'].contains(plan.status)
            : plan.status != 'DRAFT')) {
      return;
    }
    final saved = await MetaGymNavigation.pushOnce<String>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachPlanFormPage(
          memberId: widget.memberId ?? '',
          memberName: widget.memberName,
          useSolidGlassFallback: widget.useSolidGlassFallback,
          plan: plan,
          service: widget.service,
          initialWeekday: initialWeekday,
          addSessionWithPeriod: addSessionWithPeriod,
        ),
      ),
    );
    if (saved != null && mounted) await _load();
  }

  Future<void> _publish() async {
    final planId = _plan?.id ?? widget.id;
    if (widget.readOnly ||
        _busy ||
        planId == null ||
        _plan?.status != 'DRAFT') {
      return;
    }
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final useSolid =
        isLight ||
        widget.useSolidGlassFallback ||
        MetaGymTheme.isBlurReducedOf(context);
    final confirmed = await MetaGymNavigation.showDialogOnce<bool>(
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
          'Công bố giáo trình?',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          'Member sẽ thấy bản này; bản đang dùng chuyển vào lịch sử.',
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
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: MetaGymTheme.brandOrangeAccessible,
              foregroundColor: MetaGymTheme.onPrimary,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              ),
            ),
            child: const Text('Xác nhận công bố'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _plan?.status != 'DRAFT') return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.service.publish(planId);
      if (mounted) await _load();
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _actionError = error.code == 'PUBLICATION_NOT_ALLOWED'
              ? 'Không thể công bố: bản nháp đã thay đổi hoặc quan hệ Coach–Member không còn hoạt động.'
              : error.message,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'Không công bố được giáo trình.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatIsoShort(String raw) {
    final parts = raw.trim().split('T').first.split('-');
    if (parts.length == 3) return '${parts[2]}/${parts[1]}/${parts[0]}';
    return raw;
  }

  String _formatPlanRange(TrainingPlan plan) {
    if (plan.startDate != null && plan.endDate != null) {
      return '${_formatIsoShort(plan.startDate!)} – ${_formatIsoShort(plan.endDate!)}';
    }
    if (plan.startDate != null) {
      return 'Bắt đầu: ${_formatIsoShort(plan.startDate!)}';
    }
    return '';
  }

  Future<void> _openArchivedSheet() async {
    if (_archivedPlans.isEmpty) return;
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final selected = await MetaGymNavigation.showSheetOnce<TrainingPlan>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        decoration: BoxDecoration(
          color: isLight ? colors.surface : colors.overlayGlass,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(MetaGymTheme.radiusGlassDock),
          ),
          border: Border(
            top: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lịch sử giáo trình',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Chọn bản lưu trữ để xem lại (chỉ đọc)',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                    itemCount: _archivedPlans.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final archived = _archivedPlans[index];
                      final range = _formatPlanRange(archived);
                      return MetaGymGlassCard(
                        solid: widget.useSolidGlassFallback,
                        padding: const EdgeInsets.all(14),
                        onTap: () => Navigator.of(sheetContext).pop(archived),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    archived.title.trim().isNotEmpty
                                        ? archived.title.trim()
                                        : 'Giáo trình phiên bản ${archived.version}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    range.isNotEmpty
                                        ? 'Lưu trữ · Phiên bản ${archived.version} · $range'
                                        : 'Lưu trữ · Phiên bản ${archived.version}',
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12,
                                      fontFeatures: MetaGymTheme.tabularFigures,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: colors.textSecondary,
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
      ),
    );
    if (selected == null || !mounted) return;
    await MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachPlanDetailPage(
          id: selected.id,
          service: widget.service,
          memberId: widget.memberId,
          memberName: widget.memberName,
          readOnly: true,
          useSolidGlassFallback: widget.useSolidGlassFallback,
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors, {
    required bool showHistory,
  }) {
    final canPop = Navigator.of(context).canPop();
    final bundle = _isWeeklyMode ? _weeklyBundle : null;
    final published = bundle?.publishedRaw;
    final draft = _viewingPublished ? null : bundle?.draft;
    final viewingCurrent =
        published != null && (bundle?.draft == null || _viewingPublished);
    final allowEdit =
        viewingCurrent &&
        !widget.readOnly &&
        bundle!.isEditable &&
        bundle.draft == null;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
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
              children: [
                Text(
                  'Giáo án tập luyện',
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
                if (draft != null || viewingCurrent) ...[
                  const SizedBox(height: 4),
                  Text(
                    draft?.title ??
                        published?['title']?.toString() ??
                        'Giáo án tuần',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    draft != null
                        ? 'Bản nháp · Chưa gửi'
                        : bundle!.isFutureWeek
                        ? 'Đã gửi · từ ${WeeklyPlanDates.formatDateVi(bundle.weekStart)}'
                        : bundle.isCurrentWeek
                        ? 'Đang áp dụng'
                        : 'Đã gửi',
                    style: TextStyle(
                      color: draft != null
                          ? colors.warning
                          : bundle!.isCurrentWeek
                          ? colors.success
                          : colors.info,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (draft != null && !widget.readOnly && bundle!.isEditable) ...[
            const SizedBox(width: 8),
            MetaGymCircleIconButton(
              key: const Key('weekly-open-draft-btn'),
              svgAsset: MetaGymIcons.commonEdit,
              icon: Icons.edit_outlined,
              tooltip: 'Chỉnh sửa nháp',
              onTap: _busy || _loading
                  ? null
                  : () => _openWeeklyDraftForm(draft),
            ),
          ],
          if (allowEdit) ...[
            const SizedBox(width: 8),
            MetaGymCircleIconButton(
              key: const Key('weekly-edit-published-btn'),
              svgAsset: MetaGymIcons.commonEdit,
              icon: Icons.edit_outlined,
              tooltip: 'Chỉnh sửa giáo án',
              onTap: _busy || _loading ? null : () => _editPublishedWeekly(),
            ),
          ],
          if (showHistory) ...[
            const SizedBox(width: 8),
            MetaGymCircleIconButton(
              key: const Key('plan-detail-header-history'),
              svgAsset: MetaGymIcons.workoutHistory,
              icon: Icons.history_rounded,
              tooltip: 'Lịch sử giáo trình (${_archivedPlans.length})',
              onTap: _busy ? null : _openArchivedSheet,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final plan = _plan;
    final showHistory = widget.id == null && _archivedPlans.isNotEmpty;
    final canCreate =
        !_loading &&
        !widget.readOnly &&
        _error == null &&
        plan == null &&
        widget.memberId != null;
    final canEditActive =
        !widget.readOnly &&
        plan != null &&
        widget.service is CoachTrainingApi &&
        plan.status == 'ACTIVE';
    final canEditOrPublishDraft =
        !widget.readOnly && plan != null && plan.status == 'DRAFT';
    final isWeekly = _isWeeklyMode;
    final bundle = _weeklyBundle;
    final visibleDraft =
        isWeekly &&
            !_viewingPublished &&
            !widget.readOnly &&
            !_loading &&
            _error == null &&
            bundle?.isEditable == true
        ? bundle?.draft
        : null;
    final weeklyOverview = <Widget>[
      if (isWeekly) ...[
        if (_actionError != null) ...[
          CoachingErrorBanner(message: _actionError!),
          const SizedBox(height: 8),
        ],
        if (bundle != null) ...[
          if (bundle.draft == null)
            WeeklyPlanOverviewSection(
              showPublishedCard: false,
              bundle: bundle,
              busy: _busy || widget.readOnly,
              onCreateManual: widget.readOnly ? () {} : _createManualWeekly,
              onCopyPreviousWeek: widget.readOnly ? () {} : _copyPreviousWeek,
              onOpenDraft: () {
                if (!widget.readOnly && bundle.draft != null) {
                  _openWeeklyDraftForm(bundle.draft!);
                }
              },
              onEditPublished: () {
                if (!widget.readOnly && bundle.publishedRaw != null) {
                  _editPublishedWeekly();
                }
              },
              onPreviewAndSend: () {
                if (!widget.readOnly && bundle.draft != null) {
                  _previewAndSendWeeklyDraft(bundle.draft!);
                }
              },
            ),
          if (bundle.draft != null && bundle.publishedRaw != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: CoachingSecondaryButton(
                    label: _viewingPublished
                        ? 'Xem bản nháp đang sửa'
                        : 'Xem bản đã gửi cho học viên',
                    onPressed: () => setState(() {
                      _viewingPublished = !_viewingPublished;
                      _plan = _pickPlanFromBundle(bundle);
                    }),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
        ],
      ],
    ];
    final showBottomBar =
        !isWeekly &&
        (canCreate ||
            canEditActive ||
            canEditOrPublishDraft ||
            _actionError != null);
    final media = MediaQuery.paddingOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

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
                  _buildHeader(context, colors, showHistory: showHistory),
                  Expanded(
                    child: _loading && plan == null && _error == null
                        ? ListView(
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              4,
                              gutter,
                              media.bottom + 36,
                            ),
                            children: [
                              MetaGymCalendarPageSkeleton(
                                solid: widget.useSolidGlassFallback,
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              Expanded(
                                child: RefreshIndicator(
                                  color: MetaGymTheme.primary,
                                  backgroundColor: colors.overlayGlass,
                                  onRefresh: _load,
                                  child: ListView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    padding: EdgeInsets.fromLTRB(
                                      gutter,
                                      4,
                                      gutter,
                                      showBottomBar || visibleDraft != null
                                          ? 18
                                          : media.bottom + 36,
                                    ),
                                    children: [
                                      if (isWeekly && plan == null) ...[
                                        MetaGymScheduleCalendar(
                                          selectedDate:
                                              _emptySelectedDate ??
                                              DateTime.parse(_weekStart),
                                          mode: _emptyMode,
                                          onModeChanged: (mode) =>
                                              setState(() => _emptyMode = mode),
                                          onSelectDate: (date) {
                                            if (_busy || _loading) return;
                                            final target =
                                                WeeklyPlanDates.weekStartForDate(
                                                  date,
                                                );
                                            if (target == _weekStart) {
                                              setState(
                                                () => _emptySelectedDate = date,
                                              );
                                            } else {
                                              _onWeekChanged(target);
                                            }
                                          },
                                        ),
                                        const SizedBox(height: 12),
                                        ...weeklyOverview,
                                      ],
                                      if (_error != null) ...[
                                        CoachingErrorBanner(message: _error!),
                                        CoachingSecondaryButton(
                                          label: 'Thử lại',
                                          onPressed: () =>
                                              _load(forceRefresh: true),
                                          expand: true,
                                        ),
                                        if (plan != null)
                                          const SizedBox(height: 12),
                                      ],
                                      if (plan != null)
                                        TrainingPlanContent(
                                          afterCalendar: weeklyOverview,
                                          weekStart: isWeekly
                                              ? _weekStart
                                              : null,
                                          onSelectDate: !isWeekly
                                              ? null
                                              : (date) {
                                                  if (!_busy && !_loading) {
                                                    _onWeekChanged(
                                                      WeeklyPlanDates.weekStartForDate(
                                                        date,
                                                      ),
                                                    );
                                                  }
                                                },
                                          plan: plan,
                                          memberName: widget.memberName,
                                          catalogById: _catalogById,
                                          useSolidGlassFallback:
                                              widget.useSolidGlassFallback,
                                          onAddSessionForDate:
                                              (!widget.readOnly &&
                                                  !_viewingPublished &&
                                                  (isWeekly ||
                                                      canEditActive ||
                                                      canEditOrPublishDraft))
                                              ? (date, suggestedPeriod) =>
                                                    _edit(
                                                      initialWeekday:
                                                          date.weekday,
                                                      addSessionWithPeriod:
                                                          suggestedPeriod,
                                                    )
                                              : null,
                                        )
                                      else if (!isWeekly && _error == null)
                                        MetaGymGlassCard(
                                          solid: widget.useSolidGlassFallback,
                                          padding: const EdgeInsets.all(22),
                                          child: Column(
                                            children: [
                                              Container(
                                                width: 52,
                                                height: 52,
                                                decoration: BoxDecoration(
                                                  color: colors.metricPanelBg,
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                  border: Border.all(
                                                    color: colors
                                                        .metricPanelBorder,
                                                  ),
                                                ),
                                                alignment: Alignment.center,
                                                child: MetaGymIcon(
                                                  MetaGymIcons.emptyWorkout,
                                                  size: 26,
                                                  color: colors.textSecondary,
                                                ),
                                              ),
                                              const SizedBox(height: 12),
                                              Text(
                                                'Chưa có giáo trình tập luyện',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color: colors.textPrimary,
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                widget.readOnly
                                                    ? 'Hội viên này hiện chưa có giáo trình đang áp dụng.'
                                                    : 'Nhấn "Tạo giáo trình" bên dưới để thiết lập lịch tập và bài tập chi tiết cho hội viên.',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color: colors.textSecondary,
                                                  fontSize: 13,
                                                  height: 1.4,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              if (visibleDraft != null)
                                SafeArea(
                                  top: false,
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      gutter,
                                      10,
                                      gutter,
                                      12,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (visibleDraft
                                            .healthWarnings
                                            .isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 6,
                                            ),
                                            child: Text(
                                              '${visibleDraft.healthWarnings.length} cảnh báo',
                                              style: TextStyle(
                                                color: colors.warning,
                                              ),
                                            ),
                                          ),
                                        SizedBox(
                                          width: double.infinity,
                                          child: CoachingPrimaryButton(
                                            key: const Key(
                                              'weekly-preview-send-btn',
                                            ),
                                            label: 'Xem trước & gửi',
                                            onPressed: _busy
                                                ? null
                                                : () =>
                                                      _previewAndSendWeeklyDraft(
                                                        visibleDraft,
                                                      ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (showBottomBar)
                                Container(
                                  width: double.infinity,
                                  color: Colors.transparent,
                                  child: SafeArea(
                                    top: false,
                                    child: Padding(
                                      padding: EdgeInsets.fromLTRB(
                                        gutter,
                                        12,
                                        gutter,
                                        16,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (_actionError != null)
                                            CoachingErrorBanner(
                                              message: _actionError!,
                                            ),
                                          if (canCreate)
                                            CoachingPrimaryButton(
                                              key: const Key(
                                                'plan-detail-create-btn',
                                              ),
                                              label: 'Tạo giáo trình',
                                              icon: Icons.add_rounded,
                                              onPressed: _busy ? null : _create,
                                            ),
                                          if (canEditActive)
                                            CoachingPrimaryButton(
                                              key: const Key(
                                                'plan-detail-edit-active-btn',
                                              ),
                                              label: 'Chỉnh sửa giáo trình',
                                              icon: Icons.edit_outlined,
                                              onPressed: _busy ? null : _edit,
                                            ),
                                          if (canEditOrPublishDraft)
                                            Row(
                                              children: [
                                                Expanded(
                                                  child:
                                                      CoachingSecondaryButton(
                                                        label: 'Sửa bản nháp',
                                                        onPressed: _busy
                                                            ? null
                                                            : _edit,
                                                      ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: CoachingPrimaryButton(
                                                    label: 'Công bố',
                                                    loading: _busy,
                                                    onPressed: _busy
                                                        ? null
                                                        : _publish,
                                                  ),
                                                ),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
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
      ),
    );
  }
}
