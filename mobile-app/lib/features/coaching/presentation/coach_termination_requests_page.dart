import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/coaching/presentation/early_termination_widgets.dart';

enum _TerminationPageFilter { all, pending, resolved }

class CoachTerminationRequestsPage extends StatefulWidget {
  const CoachTerminationRequestsPage({
    required this.service,
    this.initialRequests,
    super.key,
  });

  final CoachMembersService service;
  final List<CoachTerminationRequest>? initialRequests;

  @override
  State<CoachTerminationRequestsPage> createState() =>
      _CoachTerminationRequestsPageState();
}

class _CoachTerminationRequestsPageState
    extends State<CoachTerminationRequestsPage> {
  late List<CoachTerminationRequest> _requests =
      widget.initialRequests ?? const [];
  String? _error;
  String? _actionError;
  late bool _loading = widget.initialRequests == null;
  bool _busy = false;
  _TerminationPageFilter _filter = _TerminationPageFilter.all;

  @override
  void initState() {
    super.initState();
    _load(silent: widget.initialRequests != null);
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
        _actionError = null;
      });
    }
    try {
      final requests = await widget.service.getTerminationRequests();
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _error = null;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không tải được danh sách yêu cầu.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _respondTermination(
    CoachTerminationRequest request,
    String decision,
    String? reason,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.service.respondTermination(
        request.id,
        decision: decision,
        reason: reason,
      );
      if (!mounted) return;
      await _load(silent: true);
      if (!mounted) return;
      final message = switch (decision) {
        'ACCEPT' => 'Đã chấp nhận kết thúc sớm quan hệ.',
        'REJECT' => 'Đã từ chối và chuyển yêu cầu sang Admin phân xử.',
        _ => 'Đã rút yêu cầu ngừng phụ trách.',
      };
      showCoachingSnackBar(context, message);
    } on ApiException catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'Không xử lý được phản hồi yêu cầu.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<CoachTerminationRequest> _filteredRequests() => switch (_filter) {
    _TerminationPageFilter.all => _requests,
    _TerminationPageFilter.pending => _requests.where((r) => r.isOpen).toList(),
    _TerminationPageFilter.resolved =>
      _requests.where((r) => !r.isOpen).toList(),
  };

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    final pendingCount = _requests.where((r) => r.isOpen).length;
    final resolvedCount = _requests.length - pendingCount;
    final filtered = _filteredRequests();

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(child: MetaGymBackground()),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
                  child: Row(
                    children: [
                      _TerminationBackButton(
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'META GYM · COACH',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.primaryText,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Yêu cầu ngừng phụ trách',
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
                            const SizedBox(height: 1),
                            Text(
                              'Theo dõi & phản hồi yêu cầu kết thúc sớm',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                height: 1.25,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading && _requests.isEmpty
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: MetaGymTheme.brandOrange,
                          ),
                        )
                      : RefreshIndicator(
                          color: MetaGymTheme.brandOrange,
                          backgroundColor: colors.overlayGlass,
                          onRefresh: _load,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              4,
                              gutter,
                              MediaQuery.paddingOf(context).bottom + 28,
                            ),
                            children: [
                              if (_error != null) ...[
                                CoachingErrorBanner(message: _error!),
                                CoachingSecondaryButton(
                                  label: 'Thử lại',
                                  expand: true,
                                  onPressed: _load,
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (_actionError != null)
                                CoachingErrorBanner(message: _actionError!),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  child: Row(
                                    children: [
                                      _FilterPillChip(
                                        key: const Key(
                                          'termination-filter-all',
                                        ),
                                        label: 'Tất cả',
                                        count: _requests.length,
                                        selected:
                                            _filter ==
                                            _TerminationPageFilter.all,
                                        onTap: () => setState(
                                          () => _filter =
                                              _TerminationPageFilter.all,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _FilterPillChip(
                                        key: const Key(
                                          'termination-filter-pending',
                                        ),
                                        label: 'Chờ xử lý',
                                        count: pendingCount,
                                        selected:
                                            _filter ==
                                            _TerminationPageFilter.pending,
                                        onTap: () => setState(
                                          () => _filter =
                                              _TerminationPageFilter.pending,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _FilterPillChip(
                                        key: const Key(
                                          'termination-filter-resolved',
                                        ),
                                        label: 'Đã xử lý',
                                        count: resolvedCount,
                                        selected:
                                            _filter ==
                                            _TerminationPageFilter.resolved,
                                        onTap: () => setState(
                                          () => _filter =
                                              _TerminationPageFilter.resolved,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (filtered.isEmpty)
                                MetaGymGlassCard(
                                  solid: false,
                                  padding: const EdgeInsets.all(18),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: colors.metricPanelBg,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: colors.metricPanelBorder,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: const MetaGymIcon(
                                          MetaGymIcons.coachingTermination,
                                          size: MetaGymIconSize.sm,
                                          excludeFromSemantics: true,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          _filter ==
                                                  _TerminationPageFilter.pending
                                              ? 'Không có yêu cầu chờ xử lý.'
                                              : 'Chưa có yêu cầu nào.',
                                          style: TextStyle(
                                            color: colors.textWarmMuted,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                for (final request in filtered)
                                  EarlyTerminationCard(
                                    request: request,
                                    viewerRole: 'COACH',
                                    title: request.memberName,
                                    collapseSecondaryDetails: true,
                                    busy: _busy,
                                    onRespond: (decision, reason) =>
                                        _respondTermination(
                                          request,
                                          decision,
                                          reason,
                                        ),
                                  ),
                            ],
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
}

class _FilterPillChip extends StatelessWidget {
  const _FilterPillChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = selected
        ? colors.chipActiveBg
        : (isLight ? colors.surface : colors.liquidGlass);
    final border = selected
        ? MetaGymTheme.brandOrange
        : (isLight ? colors.borderStrong : colors.liquidGlassBorder);
    final fg = selected
        ? (isLight ? colors.chipActiveText : colors.textPrimary)
        : colors.textWarmMuted;
    final badgeBg = selected
        ? MetaGymTheme.brandOrange.withValues(alpha: isLight ? 0.16 : 0.24)
        : colors.metricPanelBg;
    final badgeFg = selected
        ? (isLight ? colors.chipActiveText : colors.textPrimary)
        : colors.textSecondary;

    return Semantics(
      button: true,
      selected: selected,
      label: '$label ($count)',
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusFull),
          side: BorderSide(color: border, width: selected ? 1.2 : 1.0),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusFull),
          splashColor: MetaGymTheme.brandOrange.withValues(alpha: 0.14),
          highlightColor: MetaGymTheme.brandOrange.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(MetaGymTheme.radiusFull),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$count',
                    style: TextStyle(
                      color: badgeFg,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TerminationBackButton extends StatelessWidget {
  const _TerminationBackButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    return Tooltip(
      message: 'Quay lại',
      child: Semantics(
        button: true,
        label: 'Quay lại',
        child: SizedBox(
          width: 48,
          height: 48,
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: MetaGymTap(
              onTap: onTap,
              customBorder: const CircleBorder(),
              splashColor: MetaGymTheme.brandOrange.withValues(alpha: 0.16),
              highlightColor: MetaGymTheme.brandOrange.withValues(alpha: 0.10),
              focusColor: colors.focus.withValues(alpha: 0.22),
              child: Center(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.circleButtonBg,
                    gradient: isLight
                        ? const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFFFFFFFF), Color(0xFFE5ECF5)],
                          )
                        : null,
                    border: Border.all(
                      color: colors.circleButtonBorder,
                      width: 1,
                    ),
                    boxShadow: isLight
                        ? const [
                            BoxShadow(
                              color: Color(0x160F172A),
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: MetaGymIcon(
                      MetaGymIcons.commonBack,
                      size: MetaGymIconSize.sm,
                      excludeFromSemantics: true,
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
