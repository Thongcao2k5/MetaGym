import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/features/catalog/domain/catalog_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/training_plan_content.dart';

class CoachPlanDetailPage extends StatefulWidget {
  const CoachPlanDetailPage({
    required this.service,
    this.id,
    this.memberId,
    this.memberName,
    this.readOnly = false,
    this.useSolidGlassFallback = false,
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

  @override
  State<CoachPlanDetailPage> createState() => _CoachPlanDetailPageState();
}

class _CoachPlanDetailPageState extends State<CoachPlanDetailPage> {
  TrainingPlan? _plan;
  List<TrainingPlan> _archivedPlans = const [];
  Map<String, CatalogItem> _catalogById = const {};
  bool _loading = true;
  String? _error;
  String? _actionError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _actionError = null;
    });
    try {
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
      final visible = plans
          .where(
            (p) => widget.service is! CoachTrainingApi || p.status != 'DRAFT',
          )
          .toList();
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

  Future<void> _create() async {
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
    final plan = _plan;
    if (widget.readOnly ||
        plan == null ||
        (widget.service is CoachTrainingApi
            ? plan.status != 'ACTIVE'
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
    final confirmed = await MetaGymNavigation.showDialogOnce<bool>(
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
            color: colors.textWarmMuted,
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
              backgroundColor: MetaGymTheme.primary,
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
            child: Text(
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
          ),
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
        !widget.readOnly &&
        plan != null &&
        widget.service is! CoachTrainingApi &&
        plan.status == 'DRAFT';
    final showBottomBar =
        canCreate || canEditActive || canEditOrPublishDraft || _actionError != null;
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
                                      showBottomBar ? 18 : media.bottom + 36,
                                    ),
                                    children: [
                                      if (_error != null) ...[
                                        CoachingErrorBanner(message: _error!),
                                        CoachingSecondaryButton(
                                          label: 'Thử lại',
                                          onPressed: _load,
                                          expand: true,
                                        ),
                                        if (plan != null)
                                          const SizedBox(height: 12),
                                      ],
                                      if (plan != null)
                                        TrainingPlanContent(
                                          plan: plan,
                                          memberName: widget.memberName,
                                          catalogById: _catalogById,
                                          useSolidGlassFallback:
                                              widget.useSolidGlassFallback,
                                          onAddSessionForDate:
                                              (canEditActive ||
                                                  canEditOrPublishDraft)
                                              ? (date, suggestedPeriod) => _edit(
                                                  initialWeekday: date.weekday,
                                                  addSessionWithPeriod:
                                                      suggestedPeriod,
                                                )
                                              : null,
                                        )
                                      else if (_error == null)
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
                                                    color:
                                                        colors.metricPanelBorder,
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
