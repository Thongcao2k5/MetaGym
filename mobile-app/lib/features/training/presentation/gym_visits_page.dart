import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_motion.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/training/data/gym_visits_service.dart';
import 'package:provider/provider.dart';

class GymVisitsPage extends StatefulWidget {
  const GymVisitsPage({this.api, this.todayOverride, super.key});

  final GymVisitsApi? api;
  final DateTime? todayOverride;

  @override
  State<GymVisitsPage> createState() => _GymVisitsPageState();
}

class _GymVisitsPageState extends State<GymVisitsPage> {
  GymVisitsApi? _api;
  late DateTime _month;
  GymVisitMonth? _data;
  bool _loading = true;
  String? _error;

  DateTime get _today {
    final now = widget.todayOverride ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    final t = _today;
    _month = DateTime(t.year, t.month);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_api != null) return;
    _api = widget.api ?? GymVisitsApi(context.read<ApiClient>());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api!.getMonth(_month);
      if (mounted) setState(() => _data = data);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được lịch sử đến gym.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _moveMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    final now = _today;
    if (next.isAfter(DateTime(now.year, now.month))) return;
    setState(() {
      _month = next;
      _data = null;
    });
    _load();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final colors = MetaGymColors.of(context);
    final now = _today;
    final canGoForward = _month.isBefore(DateTime(now.year, now.month));
    final data = _data;
    return Scaffold(
      backgroundColor: palette.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MetaGymBackground(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Row(
                    children: [
                      if (Navigator.of(context).canPop()) ...[
                        MetaGymCircleIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Quay lại',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          'Lịch sử đến gym',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      MetaGymCircleIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: 'Tải lại',
                        onTap: _loading ? null : _load,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    color: MetaGymTheme.brandOrange,
                    backgroundColor: colors.overlayGlass,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        MetaGymHeroGlassCard(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const MetaGymSvgIcon(
                                    MetaGymIcons.workoutPlanCalendar,
                                    size: 18,
                                    fallbackIcon: Icons.calendar_month_rounded,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Lịch đến gym',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.metricPanelBg,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: palette.metricPanelBorder,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                            minWidth: 44,
                                            minHeight: 44,
                                          ),
                                          padding: EdgeInsets.zero,
                                          onPressed: () => _moveMonth(-1),
                                          tooltip: 'Tháng trước',
                                          icon: const MetaGymSvgIcon(
                                            MetaGymIcons.commonChevronLeft,
                                            size: 20,
                                            fallbackIcon:
                                                Icons.chevron_left_rounded,
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child: Text(
                                            DateFormat('MM/yyyy')
                                                .format(_month),
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              fontFeatures:
                                                  MetaGymTheme.tabularFigures,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                            minWidth: 44,
                                            minHeight: 44,
                                          ),
                                          padding: EdgeInsets.zero,
                                          onPressed: canGoForward
                                              ? () => _moveMonth(1)
                                              : null,
                                          tooltip: 'Tháng sau',
                                          icon: Opacity(
                                            opacity: canGoForward ? 1.0 : 0.35,
                                            child: const MetaGymSvgIcon(
                                              MetaGymIcons.commonChevronRight,
                                              size: 20,
                                              fallbackIcon:
                                                  Icons.chevron_right_rounded,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (_loading)
                                const MetaGymCardStackSkeleton(lineCount: 3)
                              else if (_error != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: MetaGymMetricPanel(
                                    onTap: _load,
                                    child: Row(
                                      children: [
                                        const MetaGymSvgIcon(
                                          MetaGymIcons.commonRefresh,
                                          size: 20,
                                          fallbackIcon: Icons.refresh_rounded,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            '$_error · Chạm để thử lại',
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              else if (data != null) ...[
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _stat(
                                        'Đã đến gym',
                                        data.visitedDays,
                                        palette.primaryText,
                                        MetaGymIcons.checkinBadge,
                                        Icons.bolt_rounded,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: _stat(
                                        'Ngày chưa đến',
                                        (data.eligibleDays - data.visitedDays)
                                            .clamp(0, 31),
                                        palette.textPrimary,
                                        MetaGymIcons.workoutPlanCalendar,
                                        Icons.event_busy_outlined,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                _calendar(data),
                                const SizedBox(height: 10),
                                _calendarLegend(),
                                const SizedBox(height: 6),
                                Text(
                                  'Ngày chưa đến chỉ tính khi gói tập có hiệu lực.',
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            const MetaGymSvgIcon(
                              MetaGymIcons.workoutHistory,
                              size: 18,
                              fallbackIcon: Icons.history_rounded,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Các lần đến gym',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (data != null && !_loading && _error == null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.success.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: palette.success.withValues(
                                      alpha: 0.42,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '${data.entryCount} lượt đến',
                                  style: TextStyle(
                                    color: palette.success,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: MetaGymTheme.tabularFigures,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (!_loading &&
                            _error == null &&
                            data != null &&
                            data.visits.isEmpty)
                          MetaGymGlassCard(
                            solid: false,
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: palette.metricPanelBg,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: palette.metricPanelBorder,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: const MetaGymSvgIcon(
                                    MetaGymIcons.emptyVisits,
                                    size: 20,
                                    fallbackIcon: Icons.info_outline_rounded,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Chưa có lượt đến gym trong tháng này.',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_loading && data == null)
                          const MetaGymListSkeleton(itemCount: 3)
                        else if (data != null && !_loading && _error == null)
                          for (var i = 0; i < data.visits.length; i++)
                            MetaGymFadeSlideIn(
                              delay: Duration(
                                milliseconds: (i * 40).clamp(0, 200),
                              ),
                              child: _buildVisitCard(data.visits[i], now),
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

  Widget _buildVisitCard(GymVisit visit, DateTime now) {
    final palette = MetaGymTheme.paletteOf(context);
    final isToday = _isSameDay(visit.day, now);
    final formattedDate = DateFormat('dd/MM/yyyy').format(visit.day);
    final formattedTime = DateFormat('HH:mm')
        .format(visit.checkedInAt.toLocal());

    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      borderColor: isToday ? palette.success.withValues(alpha: 0.38) : null,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isToday
                  ? palette.success.withValues(alpha: 0.14)
                  : palette.chipActiveBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isToday
                    ? palette.success.withValues(alpha: 0.36)
                    : MetaGymTheme.primary.withValues(alpha: 0.35),
              ),
            ),
            alignment: Alignment.center,
            child: MetaGymSvgIcon(
              MetaGymIcons.checkinBadge,
              size: 20,
              color: isToday ? palette.success : palette.primaryText,
              adaptForLightMode: false,
              fallbackIcon: Icons.place_outlined,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        visit.gymName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (isToday)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: palette.success.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: palette.success.withValues(alpha: 0.42),
                          ),
                        ),
                        child: Text(
                          'Hôm nay',
                          style: TextStyle(
                            color: palette.success,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    else
                      Text(
                        DateFormat('dd/MM').format(visit.day),
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '$formattedDate · $formattedTime · ${visit.gymAddress}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _calendarLegend() {
    final palette = MetaGymTheme.paletteOf(context);
    Widget dot(Color fill, Color border, String label) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: border),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(color: palette.textSecondary, fontSize: 11),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        dot(MetaGymTheme.brandOrange, MetaGymTheme.brandOrange, 'Đã đến'),
        dot(palette.metricPanelBg, palette.reflection, 'Hôm nay'),
        dot(
          palette.metricPanelBg.withValues(alpha: 0.55),
          palette.metricPanelBorder,
          'Chưa đến',
        ),
      ],
    );
  }

  Widget _calendar(GymVisitMonth data) {
    final palette = MetaGymTheme.paletteOf(context);
    final first = DateTime(_month.year, _month.month);
    final leading = first.weekday - 1;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final visits = data.visits.map((v) => v.day.day).toSet();
    final now = _today;
    final isCurrentMonth = _month.year == now.year && _month.month == now.month;
    return Column(
      children: [
        Row(
          children: ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']
              .map(
                (label) => Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        ...List.generate(
          ((leading + days) / 7).ceil(),
          (week) => Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: List.generate(7, (weekday) {
                final day = week * 7 + weekday - leading + 1;
                if (day < 1 || day > days) {
                  return const Expanded(child: SizedBox(height: 42));
                }
                final visited = visits.contains(day);
                final future = isCurrentMonth && day > now.day;
                final today = isCurrentMonth && day == now.day;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Container(
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: visited
                            ? const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFFF6D3F), Color(0xFFFF4F2B)],
                              )
                            : null,
                        color: visited
                            ? null
                            : future
                            ? palette.metricPanelBg.withValues(alpha: 0.55)
                            : palette.metricPanelBg,
                        border: Border.all(
                          color: today
                              ? palette.reflection
                              : visited
                              ? const Color(0xFFFF8566)
                              : palette.metricPanelBorder,
                          width: today ? 1.4 : 1.0,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$day',
                        style: TextStyle(
                          color: visited
                              ? Colors.white
                              : future
                              ? palette.textSecondary.withValues(alpha: 0.55)
                              : palette.textPrimary,
                          fontWeight: visited || today
                              ? FontWeight.w800
                              : FontWeight.w500,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ],
    );
  }

  Widget _stat(
    String label,
    int value,
    Color accent,
    String svgAsset,
    IconData fallbackIcon,
  ) {
    final palette = MetaGymTheme.paletteOf(context);
    return MetaGymMetricPanel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MetaGymSvgIcon(
                svgAsset,
                size: 15,
                color: accent,
                adaptForLightMode: false,
                fallbackIcon: fallbackIcon,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$value',
                style: TextStyle(
                  color: accent,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                'ngày',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
