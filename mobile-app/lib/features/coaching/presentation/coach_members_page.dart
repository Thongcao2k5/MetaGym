import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_v2_api.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_member_detail_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_termination_requests_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:provider/provider.dart';

const int _coachMemberHardCap = 8;

enum _CoachMembersFilter { all, active, missingPlans, paused }

class CoachMembersPage extends StatefulWidget {
  const CoachMembersPage({this.service, super.key});

  final CoachMembersService? service;

  @override
  State<CoachMembersPage> createState() => _CoachMembersPageState();
}

class _MemberPlanBadges {
  const _MemberPlanBadges({
    required this.hasTrainingPlan,
    required this.hasMealPlan,
  });

  final bool hasTrainingPlan;
  final bool hasMealPlan;
}

class _CoachMembersPageState extends State<CoachMembersPage> {
  final TextEditingController _searchController = TextEditingController();
  CoachMembersService? _service;
  List<CoachMemberSummary> _members = const [];
  List<CoachTerminationRequest> _requests = const [];
  Map<String, _MemberPlanBadges> _planBadges = const {};
  String? _error;
  bool _loading = true;
  _CoachMembersFilter _filter = _CoachMembersFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service != null) return;
    _service = widget.service ?? context.read<CoachMembersService>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final apiClient = optionalProvider<ApiClient>(context);
    final trainingService =
        optionalProvider<CoachTrainingService>(context) ??
        (apiClient != null ? CoachTrainingApi(apiClient) : null);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final members = await _service!.getMembers();
      final requests = await _service!.getTerminationRequests();
      final badges = <String, _MemberPlanBadges>{};
      if (members.isNotEmpty &&
          (trainingService != null || apiClient != null)) {
        final v2Api = apiClient != null ? CoachV2Api(apiClient) : null;
        await Future.wait(
          members.map((m) async {
            var hasTraining = false;
            var hasMeal = false;
            if (trainingService != null) {
              try {
                final plans = await trainingService.getPlans(m.memberId);
                hasTraining =
                    plans.any((p) => p.status.toUpperCase() == 'ACTIVE') ||
                    plans.isNotEmpty;
              } catch (_) {}
            }
            if (v2Api != null) {
              try {
                final meal = await v2Api.get('/coach/meal-plans/${m.memberId}');
                final items = meal['items'];
                final title = (meal['title'] as String?)?.trim() ?? '';
                final id = (meal['id'] as String?)?.trim() ?? '';
                hasMeal =
                    (items is List && items.isNotEmpty) ||
                    (title.isNotEmpty && id.isNotEmpty);
              } catch (_) {}
            }
            badges[m.memberId] = _MemberPlanBadges(
              hasTrainingPlan: hasTraining,
              hasMealPlan: hasMeal,
            );
          }),
        );
      }
      if (!mounted) return;
      setState(() {
        _members = members;
        _requests = requests;
        _planBadges = badges;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được Member.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openTerminationRequests() async {
    if (_service == null) return;
    await MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachTerminationRequestsPage(
          service: _service!,
          initialRequests: _requests,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openMember(CoachMemberSummary member) async {
    await MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachMemberDetailPage(
          memberId: member.memberId,
          service: _service!,
        ),
      ),
    );
    if (mounted) await _load();
  }

  bool _isMissingPlan(CoachMemberSummary member) {
    final badges = _planBadges[member.memberId];
    return badges != null && (!badges.hasTrainingPlan || !badges.hasMealPlan);
  }

  List<CoachMemberSummary> _filteredMembers() {
    final byFilter = switch (_filter) {
      _CoachMembersFilter.all => _members,
      _CoachMembersFilter.active =>
        _members.where((m) => m.status == 'ACTIVE').toList(),
      _CoachMembersFilter.missingPlans =>
        _members.where(_isMissingPlan).toList(),
      _CoachMembersFilter.paused =>
        _members.where((m) => m.status != 'ACTIVE').toList(),
    };
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return byFilter;
    return byFilter
        .where((m) => m.memberFullName.toLowerCase().contains(query))
        .toList();
  }

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors, {
    required int pendingTerminations,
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
            _MembersCircleButton(
              svgAsset: MetaGymIcons.commonBack,
              testIcon: Icons.arrow_back_rounded,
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
                  'Hội viên của tôi',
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
                  'Quản lý học viên 1:1 & giáo án',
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
          const SizedBox(width: 8),
          _MembersCircleButton(
            key: const Key('members-termination-requests-btn'),
            svgAsset: MetaGymIcons.coachingTermination,
            testIcon: Icons.assignment_late_outlined,
            tooltip: 'Yêu cầu ngừng phụ trách',
            badgeCount: pendingTerminations,
            badgeKey: const Key('members-termination-badge'),
            onTap: _openTerminationRequests,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(MetaGymColors colors) {
    final query = _searchController.text;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: const Key('members-search-input'),
        controller: _searchController,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.search,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          hintText: 'Tìm theo tên hội viên...',
          hintStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 20,
            color: colors.textSecondary,
          ),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  tooltip: 'Xóa tìm kiếm',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {});
                  },
                )
              : null,
          filled: true,
          fillColor: colors.metricPanelBg,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            borderSide: BorderSide(color: colors.metricPanelBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            borderSide: BorderSide(color: colors.metricPanelBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            borderSide: BorderSide(color: colors.focus, width: 1.5),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterRow(
    MetaGymColors colors, {
    required int totalCount,
    required int activeCount,
    required int missingPlansCount,
    required int pausedCount,
  }) {
    final filters = <(_CoachMembersFilter, String, int, Key)>[
      (
        _CoachMembersFilter.all,
        'Tất cả',
        totalCount,
        const Key('members-filter-all'),
      ),
      (
        _CoachMembersFilter.active,
        'Đang hoạt động',
        activeCount,
        const Key('members-filter-active'),
      ),
      (
        _CoachMembersFilter.missingPlans,
        'Thiếu giáo án',
        missingPlansCount,
        const Key('members-filter-missing-plans'),
      ),
      if (pausedCount > 0)
        (
          _CoachMembersFilter.paused,
          'Tạm dừng',
          pausedCount,
          const Key('members-filter-paused'),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: [
            for (var i = 0; i < filters.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _MembersFilterPill(
                key: filters[i].$4,
                label: filters[i].$2,
                count: filters[i].$3,
                selected: _filter == filters[i].$1,
                onTap: () => setState(() => _filter = filters[i].$1),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final activeCount = _members.where((m) => m.status == 'ACTIVE').length;
    final pausedCount = _members.length - activeCount;
    final missingPlansCount = _members.where(_isMissingPlan).length;
    final pendingTerminations = _requests.where((item) => item.isOpen).length;
    final filteredMembers = _filteredMembers();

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
                _buildHeader(
                  context,
                  colors,
                  pendingTerminations: pendingTerminations,
                ),
                Expanded(
                  child: _loading && _members.isEmpty && _requests.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(
                                color: MetaGymTheme.brandOrange,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Đang tải danh sách học viên...',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ],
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
                                if (_members.isNotEmpty || _requests.isNotEmpty)
                                  const SizedBox(height: 12),
                              ],
                              if (_error == null ||
                                  _members.isNotEmpty ||
                                  _requests.isNotEmpty) ...[
                                _MembersOverviewHero(
                                  activeCount: activeCount,
                                  totalCount: _members.length,
                                ),
                                if (pendingTerminations > 0)
                                  _PendingTerminationBanner(
                                    key: const Key(
                                      'members-pending-termination-banner',
                                    ),
                                    pendingCount: pendingTerminations,
                                    onTap: _openTerminationRequests,
                                  ),
                                if (_members.isNotEmpty ||
                                    _searchController.text.isNotEmpty)
                                  _buildSearchField(colors),
                                _buildFilterRow(
                                  colors,
                                  totalCount: _members.length,
                                  activeCount: activeCount,
                                  missingPlansCount: missingPlansCount,
                                  pausedCount: pausedCount,
                                ),
                                _SectionHeader(
                                  title: 'Đang phụ trách',
                                  count: filteredMembers.length,
                                  highlight: filteredMembers.isNotEmpty,
                                ),
                                if (_members.isEmpty)
                                  const _EmptySectionCard(
                                    svgAsset: MetaGymIcons.emptyCoach,
                                    fallbackIcon: Icons.people_outline_rounded,
                                    title: 'Chưa có hội viên đang phụ trách.',
                                    subtitle: 'Khi học viên mua gói Coach, hồ sơ sẽ hiển thị tại đây.',
                                  )
                                else if (filteredMembers.isEmpty)
                                  _EmptySectionCard(
                                    svgAsset: MetaGymIcons.emptyCoach,
                                    fallbackIcon: Icons.filter_list_off_rounded,
                                    title: 'Không có hội viên trong mục đã chọn.',
                                    actionLabel: 'Xem tất cả',
                                    onAction: () => setState(() {
                                      _filter = _CoachMembersFilter.all;
                                      _searchController.clear();
                                    }),
                                  )
                                else
                                  for (
                                    var i = 0;
                                    i < filteredMembers.length;
                                    i++
                                  )
                                    _MemberRowCard(
                                      member: filteredMembers[i],
                                      paletteIndex: i,
                                      planBadges:
                                          _planBadges[filteredMembers[i]
                                              .memberId],
                                      onTap: () =>
                                          _openMember(filteredMembers[i]),
                                    ),
                              ],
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

class _PendingTerminationBanner extends StatelessWidget {
  const _PendingTerminationBanner({
    required this.pendingCount,
    required this.onTap,
    super.key,
  });

  final int pendingCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      borderColor: colors.warning.withValues(alpha: isLight ? 0.55 : 0.48),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: colors.warning.withValues(alpha: isLight ? 0.14 : 0.18),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.hourglass_top_rounded,
              size: 16,
              color: colors.warning,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Có $pendingCount yêu cầu ngừng phụ trách chờ phản hồi',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: colors.warning,
          ),
        ],
      ),
    );
  }
}

class _MembersOverviewHero extends StatelessWidget {
  const _MembersOverviewHero({
    required this.activeCount,
    required this.totalCount,
  });

  final int activeCount;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final usedSlots = totalCount.clamp(0, _coachMemberHardCap);
    final freeSlots = (_coachMemberHardCap - usedSlots).clamp(
      0,
      _coachMemberHardCap,
    );
    final ratio = (usedSlots / _coachMemberHardCap).clamp(0.0, 1.0);
    final percent = (ratio * 100).round();
    return MetaGymHeroGlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: MetaGymTheme.brandOrange.withValues(
                    alpha: isLight ? 0.12 : 0.18,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.35),
                  ),
                ),
                alignment: Alignment.center,
                child: const MetaGymIcon(
                  MetaGymIcons.actionMembers,
                  size: MetaGymIconSize.sm,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Công suất phụ trách 1:1',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: CoachingPill(
                  label: '$totalCount / $_coachMemberHardCap suất',
                  tone: freeSlots > 0
                      ? CoachingPillTone.green
                      : CoachingPillTone.amber,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Giới hạn chất lượng Meta Gym',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$percent%',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 7,
            decoration: BoxDecoration(
              color: colors.metricPanelBg,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: colors.metricPanelBorder.withValues(alpha: 0.6),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: ratio,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [MetaGymTheme.brandOrange, Color(0xFFF5B041)],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: MetaGymMetricPanel(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    child: _MetricColumn(
                      label: 'Đang dạy',
                      value: '$activeCount',
                      color: activeCount > 0
                          ? colors.success
                          : colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MetaGymMetricPanel(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    child: _MetricColumn(
                      label: 'Còn trống',
                      value: '$freeSlots',
                      color: freeSlots > 0
                          ? colors.primaryText
                          : colors.textSecondary,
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

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            height: 1.15,
            fontFeatures: MetaGymTheme.tabularFigures,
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
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.count,
    this.highlight = false,
  });

  final String title;
  final int count;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          CoachingPill(
            label: '$count',
            tone: highlight
                ? CoachingPillTone.green
                : CoachingPillTone.neutral,
          ),
        ],
      ),
    );
  }
}

class _MemberRowCard extends StatelessWidget {
  const _MemberRowCard({
    required this.member,
    required this.paletteIndex,
    this.planBadges,
    required this.onTap,
  });

  final CoachMemberSummary member;
  final int paletteIndex;
  final _MemberPlanBadges? planBadges;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final isActive = member.status == 'ACTIVE';
    final ringColor = isActive ? colors.success : colors.warning;

    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ringColor.withValues(alpha: isLight ? 0.72 : 0.78),
                    width: 2,
                  ),
                ),
                child: CoachingAvatar(
                  fullName: member.memberFullName,
                  size: 46,
                  round: true,
                  paletteIndex: paletteIndex,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.memberFullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    CoachingPill(
                      label: member.statusLabel,
                      tone: isActive
                          ? CoachingPillTone.green
                          : CoachingPillTone.amber,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.metricPanelBg,
                  border: Border.all(color: colors.metricPanelBorder),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          if (planBadges != null)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _MemberPlanStatusTile(
                      svgAsset: MetaGymIcons.actionCoachPlans,
                      label: 'Giáo án',
                      hasPlan: planBadges!.hasTrainingPlan,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MemberPlanStatusTile(
                      svgAsset: MetaGymIcons.actionNutrition,
                      label: 'Thực đơn',
                      hasPlan: planBadges!.hasMealPlan,
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: colors.metricPanelBg,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: colors.metricPanelBorder),
              ),
              child: Text(
                'Chạm để mở hồ sơ, giáo án & thực đơn',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textWarmMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MemberPlanStatusTile extends StatelessWidget {
  const _MemberPlanStatusTile({
    required this.svgAsset,
    required this.label,
    required this.hasPlan,
  });

  final String svgAsset;
  final String label;
  final bool hasPlan;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final tileColor = hasPlan
        ? colors.success.withValues(alpha: isLight ? 0.08 : 0.10)
        : colors.metricPanelBg;
    final tileBorder = hasPlan
        ? colors.success.withValues(alpha: isLight ? 0.34 : 0.36)
        : colors.metricPanelBorder;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tileColor,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: tileBorder),
      ),
      child: Row(
        children: [
          MetaGymIcon(
            svgAsset,
            size: 16,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  hasPlan ? 'Đã có' : 'Chưa có',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: hasPlan ? colors.success : colors.textWarmMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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

class _EmptySectionCard extends StatelessWidget {
  const _EmptySectionCard({
    required this.svgAsset,
    required this.fallbackIcon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String svgAsset;
  final IconData fallbackIcon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.metricPanelBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.metricPanelBorder),
                ),
                alignment: Alignment.center,
                child: MetaGymIcon(
                  svgAsset,
                  size: MetaGymIconSize.sm,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: colors.textWarmMuted,
                          fontSize: 12.5,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            CoachingSecondaryButton(
              label: actionLabel!,
              expand: true,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

class _MembersCircleButton extends StatelessWidget {
  const _MembersCircleButton({
    required this.svgAsset,
    required this.testIcon,
    required this.tooltip,
    this.badgeCount = 0,
    this.badgeKey,
    required this.onTap,
    super.key,
  });

  final String svgAsset;
  final IconData testIcon;
  final String tooltip;
  final int badgeCount;
  final Key? badgeKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: tooltip,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: MetaGymTap(
                  onTap: onTap,
                  customBorder: const CircleBorder(),
                  splashColor: MetaGymTheme.brandOrange.withValues(alpha: 0.16),
                  highlightColor: MetaGymTheme.brandOrange.withValues(
                    alpha: 0.10,
                  ),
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
                                  color: Color(0x1A0F172A),
                                  blurRadius: 10,
                                  offset: Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          MetaGymIcon(
                            svgAsset,
                            size: MetaGymIconSize.md,
                            excludeFromSemantics: true,
                          ),
                          ExcludeSemantics(
                            child: Icon(
                              testIcon,
                              size: 20,
                              color: Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (badgeCount > 0)
                Positioned(
                  top: 1,
                  right: 1,
                  child: IgnorePointer(
                    child: Container(
                      key: badgeKey,
                      constraints: const BoxConstraints(minWidth: 18),
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: MetaGymTheme.brandOrange,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: colors.canvas, width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        badgeCount > 9 ? '9+' : '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MembersFilterPill extends StatelessWidget {
  const _MembersFilterPill({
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
