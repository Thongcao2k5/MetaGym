import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart'
    hide SessionStatus;
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_models.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_repository.dart';
import 'package:meta_gym_app/features/sessions/presentation/session_incident_detail_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/session_incident_report_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/incident_micro_strip.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/session_status_trio.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/presentation/member_day_plan_page.dart';

/// Màn hình **M2 / C2 — Chi tiết buổi tập / buổi dạy** dùng chung với phân quyền theo vai trò,
/// đồng bộ `MetaGymBackground` + Warm Smoked Liquid Glass (Dark) / Daylight Studio (Light).
class CoachBookingDetailPage extends StatefulWidget {
  const CoachBookingDetailPage({
    required this.bookingId,
    this.isCoach,
    this.repository,
    this.initialDetail,
    this.matchedDay,
    this.planTitle,
    this.onChanged,
    super.key,
  });

  final String bookingId;
  final bool? isCoach;
  final SessionIncidentRepository? repository;
  final BookingDetailData? initialDetail;
  final TrainingDay? matchedDay;
  final String? planTitle;
  final VoidCallback? onChanged;

  @override
  State<CoachBookingDetailPage> createState() => _CoachBookingDetailPageState();
}

class _CoachBookingDetailPageState extends State<CoachBookingDetailPage> {
  SessionIncidentRepository? _repo;
  BookingDetailData? _detail;
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  bool _initialized = false;

  bool get _isCoach {
    if (widget.isCoach != null) return widget.isCoach!;
    return optionalProvider<SessionController>(context)?.user?.role ==
        UserRole.coach;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MetaGymBackground.precache(context);
    if (_initialized) return;
    _initialized = true;
    final client = optionalProvider<ApiClient>(context);
    _repo =
        widget.repository ??
        (client != null ? ApiSessionIncidentRepository(client) : null);
    if (widget.initialDetail != null) {
      _detail = widget.initialDetail;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant CoachBookingDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId ||
        oldWidget.repository != widget.repository) {
      if (widget.repository != null) {
        _repo = widget.repository;
      }
      if (widget.initialDetail != null) {
        _detail = widget.initialDetail;
        _loading = false;
        _error = null;
      } else {
        _load();
      }
    }
  }

  Future<void> _load() async {
    final repo = _repo;
    if (repo == null) {
      setState(() {
        _loading = false;
        _error = 'Chưa kết nối máy chủ.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await repo.getBookingDetail(widget.bookingId);
      if (!mounted) return;
      setState(() {
        _detail = data;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Không tải được chi tiết buổi tập. Vui lòng thử lại.';
        _loading = false;
      });
    }
  }

  Future<void> _handleConfirmComplete(BookingDetailData detail) async {
    final repo = _repo;
    if (repo == null || _submitting || !detail.canCoachConfirmComplete) return;
    final dateLabel =
        '${formatVietnamDateOnly(detail.startsAt)} (${formatVietnamTimeRange(detail.startsAt, detail.endsAt)})';
    final confirmed = await showCoachConfirmCompleteDialog(
      context,
      title: detail.title,
      dateTimeLabel: dateLabel,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      final updated = await repo.confirmBookingComplete(detail.bookingId);
      if (!mounted) return;
      setState(() {
        _detail = updated;
        _submitting = false;
      });
      widget.onChanged?.call();
      showCoachingSnackBar(
        context,
        'Đã xác nhận hoàn thành · Trừ 1 lượt và đã thông báo Hội viên.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showCoachingError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showCoachingError(context, 'Chưa thể xác nhận buổi tập. Vui lòng thử lại.');
    }
  }

  Future<void> _openReport(BookingDetailData detail) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SessionIncidentReportPage(
          bookingId: detail.bookingId,
          sessionTitle: detail.title,
          memberName: detail.memberName,
          coachName: detail.coachName,
          startsAt: detail.startsAt,
          endsAt: detail.endsAt,
          isCoach: _isCoach,
          isExpired: !detail.within48hReport && detail.activeIncident == null,
          repository: _repo,
        ),
      ),
    );
    if (changed == true && mounted) {
      widget.onChanged?.call();
      await _load();
    }
  }

  Future<void> _openIncidentDetail(String incidentId) async {
    final detail = _detail;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SessionIncidentDetailPage(
          incidentId: incidentId,
          isCoach: _isCoach,
          repository: _repo,
          initialDetail: detail?.activeIncident?.id == incidentId
              ? detail?.activeIncident
              : null,
        ),
      ),
    );
    if (changed == true && mounted) {
      widget.onChanged?.call();
      await _load();
    }
  }

  void _openCurriculum() {
    final day = widget.matchedDay;
    if (day == null) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MemberDayPlanPage(day: day, planTitle: widget.planTitle),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final colors = MetaGymColors.of(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    final detail = _detail;
    final subtitle = detail == null
        ? null
        : '${formatVietnamDateOnly(detail.startsAt)} · ${formatVietnamTimeRange(detail.startsAt, detail.endsAt)}';

    return Scaffold(
      backgroundColor: palette.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MetaGymBackground(),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                IncidentHeaderBar(
                  title: _isCoach ? 'Chi tiết buổi dạy' : 'Chi tiết buổi tập',
                  subtitle: subtitle,
                ),
                Expanded(
                  child: _loading
                      ? _buildSkeleton(palette)
                      : _error != null && detail == null
                      ? _buildError(palette, colors)
                      : detail == null
                      ? _buildEmpty(palette)
                      : RefreshIndicator(
                          color: MetaGymTheme.brandOrange,
                          backgroundColor: colors.overlayGlass,
                          onRefresh: _load,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              6,
                              gutter,
                              MediaQuery.paddingOf(context).bottom + 40,
                            ),
                            children: [
                              if (_error != null)
                                CoachingErrorBanner(message: _error!),
                              _buildSessionSummaryCard(
                                detail,
                                palette: palette,
                                isLight: isLight,
                              ),
                              const SizedBox(height: 11),
                              SessionStatusTrio(
                                sessionStatus: detail.sessionStatus,
                                incidentStatus: detail.incidentStatus,
                                creditStatus: detail.creditStatus,
                                cancelReason: detail.cancelReason,
                                settlementType: detail.settlementType,
                              ),
                              const SizedBox(height: 12),
                              if (_isCoach)
                                ..._buildCoachBody(detail, palette, isLight)
                              else
                                ..._buildMemberBody(detail, palette, isLight),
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

  Widget _buildSessionSummaryCard(
    BookingDetailData detail, {
    required MetaGymPalette palette,
    required bool isLight,
  }) {
    final avatarName = _isCoach ? detail.memberName : detail.coachName;
    final displayTitle = _isCoach
        ? detail.memberName
        : 'Coach ${detail.coachName}';
    final dividerColor = isLight
        ? palette.borderSolid
        : const Color(0x28FFF5E9);

    return MetaGymHeroGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CoachingAvatar(
                fullName: avatarName,
                size: 46,
                round: true,
                paletteIndex: _isCoach ? 1 : 0,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${detail.title} · 90 phút',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textWarmMuted,
                        fontSize: 12.5,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_isCoach && detail.confirmDeadlineAt != null) ...[
            const SizedBox(height: 12),
            MetaGymMetricPanel(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    size: 15,
                    color: palette.textWarmMuted,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Hạn Coach tự xác nhận: ${formatVietnamDateTime(detail.confirmDeadlineAt)}',
                      style: TextStyle(
                        color: palette.textWarmMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!_isCoach && widget.matchedDay != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Divider(color: dividerColor, height: 1),
            ),
            SizedBox(
              height: 46,
              child: OutlinedButton.icon(
                key: const Key('booking-detail-curriculum-btn'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: palette.metricPanelBg,
                  foregroundColor: palette.textPrimary,
                  side: BorderSide(color: palette.metricPanelBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: _openCurriculum,
                icon: const Icon(Icons.menu_book_rounded, size: 17),
                label: Flexible(
                  child: Text(
                    'Xem giáo án · ${widget.matchedDay!.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildMemberBody(
    BookingDetailData detail,
    MetaGymPalette palette,
    bool isLight,
  ) {
    final inc = detail.activeIncident;
    final hasActionableProposal =
        inc != null &&
        !inc.isResolved &&
        (inc.activeProposal?.status == IncidentProposalStatus.pending ||
            inc.activeProposal?.status ==
                IncidentProposalStatus.acceptedAwaitingExecution ||
            inc.isCoachNoShowReport);
    final expired = !detail.within48hReport;

    return [
      if (hasActionableProposal)
        IncidentGraphiteCard(
          tone: IncidentMicroTone.amber,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      inc.isCoachNoShowReport
                          ? 'Cần phản hồi · Coach báo vắng mặt'
                          : 'Cần phản hồi · Đề xuất thỏa thuận mới',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const IncidentStatusBadge(
                    label: 'Hạn 24g',
                    tone: IncidentBadgeTone.amber,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                inc.isCoachNoShowReport
                    ? 'Lượt đang được giữ chờ xử lý (chưa trừ). Vui lòng xác nhận hoặc giải trình trong 24 giờ.'
                    : 'Mở hồ sơ để xem chi tiết đề xuất hai bên và xác nhận.',
                style: TextStyle(
                  color: palette.textWarmMuted,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              CoachingPrimaryButton(
                key: const Key('booking-detail-open-action-btn'),
                label: 'Mở hồ sơ & Phản hồi ngay',
                onPressed: () => _openIncidentDetail(inc.id),
              ),
            ],
          ),
        ),
      if (inc != null)
        IncidentGraphiteCard(
          highlight: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Hồ sơ phản ánh ${inc.caseCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IncidentStatusBadge.fromPillTone(
                    label: inc.incidentStatus.label,
                    pillTone: inc.incidentStatus.tone,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '${inc.issueTypes.map(SessionIncidentCatalog.labelForIssueCode).join(', ')} · Một buổi chỉ có một hồ sơ chung.',
                style: TextStyle(
                  color: palette.textWarmMuted,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              CoachingSecondaryButton(
                key: const Key('booking-detail-open-incident-btn'),
                label: 'Xem hồ sơ phản ánh ›',
                expand: true,
                onPressed: () => _openIncidentDetail(inc.id),
              ),
            ],
          ),
        ),
      const IncidentMicroStrip(
        icon: Icons.shield_outlined,
        tone: IncidentMicroTone.info,
        text: 'Riêng tư: Không chia sẻ nhật ký, ảnh hay số đo cá nhân.',
        margin: EdgeInsets.only(bottom: 11),
      ),
      if (expired && inc == null)
        IncidentMicroStrip(
          icon: Icons.schedule_rounded,
          tone: IncidentMicroTone.amber,
          text:
              'Hết hạn phản ánh mới (${formatVietnamDateTime(detail.reportDeadlineAt)}).',
        )
      else
        IncidentGraphiteCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CoachingPrimaryButton(
                key: const Key('member-report-incident-btn'),
                icon: Icons.flag_outlined,
                label: inc != null
                    ? 'Bổ sung vào hồ sơ phản ánh'
                    : 'Phản ánh buổi tập',
                onPressed: () => _openReport(detail),
              ),
              const SizedBox(height: 7),
              Text(
                expired
                    ? 'Đã quá hạn 48 giờ · Chỉ xem / bổ sung hồ sơ đã mở.'
                    : 'Hạn gửi: ${formatVietnamDateTime(detail.reportDeadlineAt)} (kể cả sau khi hoàn thành)',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.textWarmMuted,
                  fontSize: 11.5,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _buildCoachBody(
    BookingDetailData detail,
    MetaGymPalette palette,
    bool isLight,
  ) {
    final inc = detail.activeIncident;
    final canConfirm = detail.canCoachConfirmComplete && !_submitting;

    return [
      if (detail.relationshipEnded)
        const IncidentMicroStrip(
          icon: Icons.lock_outline_rounded,
          tone: IncidentMicroTone.amber,
          text: 'Quan hệ đã kết thúc · Chỉ xem hồ sơ sự cố gốc.',
          margin: EdgeInsets.only(bottom: 9),
        ),
      if (detail.isOverdue24h)
        const IncidentMicroStrip(
          icon: Icons.error_outline_rounded,
          tone: IncidentMicroTone.danger,
          text: 'Quá 24g · Chờ Admin kiểm tra (không tự xác nhận).',
          margin: EdgeInsets.only(bottom: 9),
        ),
      if (detail.lockedByIncident)
        const IncidentMicroStrip(
          key: Key('coach-a1-lock-banner'),
          icon: Icons.lock_outline_rounded,
          tone: IncidentMicroTone.amber,
          text:
              'Tạm khóa xác nhận buổi tập đến khi sự cố được giải quyết xong.',
          margin: EdgeInsets.only(bottom: 9),
        ),
      if (detail.sessionStatus == SessionStatus.completed)
        const IncidentMicroStrip(
          icon: Icons.check_circle_outline_rounded,
          tone: IncidentMicroTone.green,
          text:
              'Buổi đã xác nhận hoàn thành (−1 lượt). Không cần nhập báo cáo buổi tập.',
          margin: EdgeInsets.only(bottom: 10),
        )
      else ...[
        SizedBox(
          height: 48,
          child: FilledButton.icon(
            key: const Key('coach-confirm-complete-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: MetaGymTheme.brandOrangeAccessible,
              foregroundColor: MetaGymTheme.onPrimary,
              disabledBackgroundColor: palette.metricPanelBg,
              disabledForegroundColor: palette.textSecondary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                side: !canConfirm
                    ? BorderSide(color: palette.metricPanelBorder)
                    : BorderSide.none,
              ),
            ),
            onPressed: canConfirm ? () => _handleConfirmComplete(detail) : null,
            icon: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline_rounded, size: 19),
            label: const Text(
              'Xác nhận hoàn thành',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 9),
      ],
      CoachingSecondaryButton(
        key: const Key('coach-report-incident-btn'),
        label: inc != null ? 'Mở hồ sơ sự cố / bổ sung' : 'Báo sự cố',
        expand: true,
        onPressed: () => _openReport(detail),
      ),
      if (inc != null) ...[
        const SizedBox(height: 12),
        IncidentGraphiteCard(
          highlight: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Hồ sơ ${inc.caseCode}',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IncidentStatusBadge.fromPillTone(
                    label: inc.incidentStatus.label,
                    pillTone: inc.incidentStatus.tone,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                inc.issueTypes
                    .map(SessionIncidentCatalog.labelForIssueCode)
                    .join(', '),
                style: TextStyle(color: palette.textWarmMuted, fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              CoachingSecondaryButton(
                key: const Key('coach-open-incident-btn'),
                label: 'Xem & Giải trình ›',
                expand: true,
                onPressed: () => _openIncidentDetail(inc.id),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  Widget _buildSkeleton(MetaGymPalette palette) {
    Widget box(double h) => Container(
      height: h,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: palette.metricPanelBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.metricPanelBorder),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [box(102), box(72), box(48), box(48)]),
    );
  }

  Widget _buildError(MetaGymPalette palette, MetaGymColors colors) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: MetaGymGlassCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 40, color: colors.error),
            const SizedBox(height: 10),
            Text(
              _error ?? 'Không tải được dữ liệu.',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.textPrimary, fontSize: 14),
            ),
            const SizedBox(height: 14),
            CoachingPrimaryButton(label: 'Thử lại', onPressed: _load),
          ],
        ),
      ),
    ),
  );

  Widget _buildEmpty(MetaGymPalette palette) => Center(
    child: Text(
      'Không tìm thấy thông tin buổi tập.',
      style: TextStyle(color: palette.textWarmMuted, fontSize: 14),
    ),
  );
}
