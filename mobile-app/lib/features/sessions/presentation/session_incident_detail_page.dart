import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_models.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_repository.dart';
import 'package:meta_gym_app/features/sessions/presentation/session_incident_report_detail_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/incident_micro_strip.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/session_status_trio.dart';

/// Màn hình **M4 / C4 — Chi tiết phản ánh / Giải trình / Tự thỏa thuận 2 bên**.
/// Thiết kế tiến trình (Progressive UX):
///   1. Tóm tắt lỗi đã báo cáo → mở `SessionIncidentReportDetailPage` khi cần xem đầy đủ.
///   2. Bước 1 — Giải trình / Phản hồi (chỉ hiển thị khi đến lượt và chưa gửi).
///   3. Bước 2 — Thỏa thuận 2 bên (chỉ mở gửi đề xuất sau khi đã giải trình, khóa chống trùng).
///   4. Chống spam `Nhờ Admin hỗ trợ` (`Đã chuyển Admin xem xét` không bấm lại được).
///   5. Mục `Bổ sung thông tin` & `Tiến trình hồ sơ` thu gọn phía dưới.
class SessionIncidentDetailPage extends StatefulWidget {
  const SessionIncidentDetailPage({
    required this.incidentId,
    this.isCoach,
    this.repository,
    this.initialDetail,
    this.imagePickerOverride,
    super.key,
  });

  final String incidentId;
  final bool? isCoach;
  final SessionIncidentRepository? repository;
  final SessionIncidentDetail? initialDetail;
  final Future<({List<SelectedIncidentImage> images, List<String> errors})>
  Function(int remaining)?
  imagePickerOverride;

  @override
  State<SessionIncidentDetailPage> createState() =>
      _SessionIncidentDetailPageState();
}

class _SessionIncidentDetailPageState extends State<SessionIncidentDetailPage> {
  final TextEditingController _explainCtrl = TextEditingController();
  final TextEditingController _noShowDisputeCtrl = TextEditingController();
  final TextEditingController _proposalNoteCtrl = TextEditingController();
  final TextEditingController _makeupMinutesCtrl = TextEditingController(
    text: '15',
  );
  final TextEditingController _makeupEndTimeCtrl = TextEditingController(
    text: '09:45',
  );
  final TextEditingController _addendumCtrl = TextEditingController();

  IncidentProposalType _selectedOffer = IncidentProposalType.refundAndCancel;
  final List<SelectedIncidentImage> _pendingExplainImages = [];

  SessionIncidentRepository? _repo;
  SessionIncidentDetail? _detail;
  bool _initialized = false;
  bool _loading = true;
  bool _busy = false;
  bool _dirty = false;
  bool _supplementsExpanded = false;
  bool _timelineExpanded = false;
  String? _error;

  bool get _isCoach {
    if (widget.isCoach != null) return widget.isCoach!;
    return optionalProvider<SessionController>(context)?.user?.role ==
        UserRole.coach;
  }

  String get _viewerRole => _isCoach ? 'COACH' : 'MEMBER';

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
      final d = widget.initialDetail!;
      if (_repo != null &&
          (d.entries.isEmpty ||
              d.permissions == null ||
              d.description.trim().isEmpty)) {
        _load(silent: true);
      }
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant SessionIncidentDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.incidentId != widget.incidentId ||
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

  @override
  void dispose() {
    _explainCtrl.dispose();
    _noShowDisputeCtrl.dispose();
    _proposalNoteCtrl.dispose();
    _makeupMinutesCtrl.dispose();
    _makeupEndTimeCtrl.dispose();
    _addendumCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final repo = _repo;
    if (repo == null) {
      if (!silent) {
        setState(() {
          _loading = false;
          _error = 'Chưa kết nối máy chủ.';
        });
      }
      return;
    }
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await repo.getIncidentDetail(widget.incidentId);
      if (!mounted) return;
      setState(() {
        _detail = data;
        _loading = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || silent) return;
      setState(() {
        _error = 'Không tải được hồ sơ phản ánh. Vui lòng thử lại.';
        _loading = false;
      });
    }
  }

  Future<void> _runMutation(
    Future<SessionIncidentDetail> Function(SessionIncidentRepository repo) action, {
    required String successMessage,
    VoidCallback? onSuccess,
  }) async {
    final repo = _repo;
    if (repo == null || _busy) return;
    setState(() => _busy = true);
    try {
      final updated = await action(repo);
      if (!mounted) return;
      onSuccess?.call();
      setState(() {
        _detail = updated;
        _busy = false;
        _dirty = true;
      });
      showCoachingSnackBar(context, successMessage);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showCoachingError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showCoachingError(context, 'Không thể xử lý yêu cầu. Vui lòng thử lại.');
    }
  }

  Future<void> _submitExplanation(String actionLabel) async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final perms = detail.effectivePermissions(viewerIsCoach: _isCoach);
    if (!perms.canSubmitExplanation) return;

    final raw = _explainCtrl.text.trim();
    final body = raw.isNotEmpty
        ? raw
        : (actionLabel == 'Xác nhận sự việc'
              ? (_isCoach
                    ? 'Tôi xác nhận sự việc theo phản ánh của hội viên.'
                    : 'Tôi xác nhận sự việc theo phản ánh của Coach.')
              : '');
    if (body.isEmpty) {
      showCoachingWarning(context, 'Vui lòng nhập nội dung giải trình.');
      return;
    }

    final repo = _repo;
    if (repo == null) return;
    setState(() => _busy = true);
    try {
      var updated = await repo.submitExplanation(
        detail.id,
        actionLabel: actionLabel,
        body: body,
      );
      for (final img in _pendingExplainImages) {
        try {
          await repo.uploadEvidence(detail.id, img);
        } catch (_) {
          // Keep text explanation succeeded even if an optional photo failed.
        }
      }
      if (_pendingExplainImages.isNotEmpty) {
        try {
          updated = await repo.getIncidentDetail(detail.id);
        } catch (_) {}
      }
      if (!mounted) return;
      _explainCtrl.clear();
      _pendingExplainImages.clear();
      setState(() {
        _detail = updated;
        _busy = false;
        _dirty = true;
      });
      showCoachingSnackBar(
        context,
        detail.isExplanationOverdue
            ? 'Đã gửi ${actionLabel.toLowerCase()} (gắn nhãn Gửi muộn).'
            : 'Đã gửi ${actionLabel.toLowerCase()}.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showCoachingError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showCoachingError(context, 'Chưa thể gửi giải trình. Vui lòng thử lại.');
    }
  }

  Future<void> _pickExplainImages() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final used = detail.evidenceCountForRole(_viewerRole) +
        _pendingExplainImages.length;
    final remaining = kMaxIncidentEvidenceCount - used;
    if (remaining <= 0) {
      showCoachingWarning(context, 'Đã đạt giới hạn tối đa 5 ảnh/người/hồ sơ.');
      return;
    }
    try {
      final res = widget.imagePickerOverride != null
          ? await widget.imagePickerOverride!(remaining)
          : await pickIncidentImages(remaining: remaining);
      if (!mounted) return;
      if (res.images.isNotEmpty) {
        setState(() => _pendingExplainImages.addAll(res.images));
      }
      if (res.errors.isNotEmpty) {
        showCoachingWarning(context, res.errors.first);
      }
    } catch (_) {
      if (mounted) {
        showCoachingError(context, 'Không chọn được ảnh.');
      }
    }
  }

  Future<void> _confirmMemberNoShowAgree() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    await _runMutation(
      (repo) => repo.submitExplanation(
        detail.id,
        actionLabel: 'Xác nhận tôi vắng & Đồng ý trừ 1 lượt',
        body: 'Tôi xác nhận vắng mặt và đồng ý trừ 1 lượt buổi tập này.',
        confirmMemberNoShowAgree: true,
      ),
      successMessage:
          'Đã xác nhận vắng mặt · Tự chốt trừ 1 lượt (không cần Admin).',
    );
  }

  Future<void> _disputeMemberNoShow() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final txt = _noShowDisputeCtrl.text.trim();
    if (txt.isEmpty) {
      showCoachingWarning(
        context,
        'Vui lòng nhập lý do bất khả kháng hoặc giải trình.',
      );
      return;
    }
    await _runMutation(
      (repo) => repo.submitExplanation(
        detail.id,
        actionLabel: 'Không đồng ý — Giải trình lý do bất khả kháng',
        body: txt,
        confirmMemberNoShowAgree: false,
      ),
      successMessage: 'Đã gửi giải trình bất khả kháng · Chuyển Admin xem xét.',
      onSuccess: _noShowDisputeCtrl.clear,
    );
  }

  Future<void> _sendCoachProposal() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final perms = detail.effectivePermissions(viewerIsCoach: _isCoach);
    if (!perms.canSendProposal) return;

    final isMakeup = _selectedOffer == IncidentProposalType.sameDayMakeup;
    final mins = isMakeup ? int.tryParse(_makeupMinutesCtrl.text.trim()) : null;
    if (isMakeup && (mins == null || mins < 5 || mins > 60)) {
      showCoachingWarning(context, 'Số phút bù hợp lệ từ 5 đến 60 phút.');
      return;
    }
    String? makeupEndsAtIso;
    if (isMakeup) {
      final hhmm = _makeupEndTimeCtrl.text.trim();
      final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(hhmm);
      if (match != null && detail.startsAt != null) {
        final base = DateTime.tryParse(detail.startsAt!)?.toUtc().add(
          const Duration(hours: 7),
        );
        if (base != null) {
          String two(int v) => v.toString().padLeft(2, '0');
          makeupEndsAtIso =
              '${base.year}-${two(base.month)}-${two(base.day)}T${match.group(1)}:${match.group(2)}:00+07:00';
        }
      }
    }
    await _runMutation(
      (repo) => repo.createProposal(
        detail.id,
        proposalType: _selectedOffer,
        extraMinutes: mins,
        makeupEndsAt: makeupEndsAtIso,
        note: _proposalNoteCtrl.text.trim(),
      ),
      successMessage: 'Đã gửi thỏa thuận 2 bên chờ Hội viên xác nhận.',
      onSuccess: _proposalNoteCtrl.clear,
    );
  }

  Future<void> _respondProposal(
    IncidentProposal proposal, {
    required bool accept,
  }) async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final isMakeup =
        proposal.proposalType == IncidentProposalType.sameDayMakeup;
    await _runMutation(
      (repo) => repo.respondProposal(detail.id, proposal.id, accept: accept),
      successMessage: !accept
          ? 'Đã ghi nhận không đồng ý · Chuyển Admin xem xét.'
          : isMakeup
          ? 'Đã đồng ý đề xuất bù · Chờ xác nhận đã thực hiện bù xong.'
          : 'Đã tự chốt thỏa thuận hai bên thành công.',
    );
  }

  Future<void> _confirmMakeupDone(
    IncidentProposal proposal, {
    required bool executed,
  }) async {
    final detail = _detail;
    if (detail == null || _busy) return;
    await _runMutation(
      (repo) => repo.confirmMakeupDone(
        detail.id,
        proposal.id,
        executedSuccessfully: executed,
      ),
      successMessage: executed
          ? 'Đã xác nhận bù xong · Buổi hoàn thành & trừ 1 lượt.'
          : 'Đã chuyển hồ sơ lên Admin xem xét.',
    );
  }

  Future<void> _escalate() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final perms = detail.effectivePermissions(viewerIsCoach: _isCoach);
    if (perms.alreadyEscalated || !perms.canEscalate) return;
    await _runMutation(
      (repo) => repo.escalateIncident(detail.id),
      successMessage: 'Đã chuyển hồ sơ ${detail.caseCode} cho Admin hỗ trợ.',
    );
  }

  Future<void> _submitSupplement() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final perms = detail.effectivePermissions(viewerIsCoach: _isCoach);
    if (perms.remainingSupplements <= 0) {
      showCoachingWarning(context, 'Bạn đã dùng hết 5 lần bổ sung cho hồ sơ này.');
      return;
    }
    final txt = _addendumCtrl.text.trim();
    if (txt.isEmpty) {
      showCoachingWarning(context, 'Vui lòng nhập nội dung bổ sung.');
      return;
    }
    await _runMutation(
      (repo) => repo.submitSupplement(detail.id, body: txt),
      successMessage: 'Đã lưu thông tin bổ sung.',
      onSuccess: _addendumCtrl.clear,
    );
  }

  Future<void> _openReportDetail(SessionIncidentDetail detail) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SessionIncidentReportDetailPage(
          detail: detail,
          viewerIsCoach: _isCoach,
          repository: _repo,
        ),
      ),
    );
  }

  Future<void> _openReconsiderationDialog() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      barrierColor: MetaGymTheme.scrim,
      builder: (ctx) {
        final palette = MetaGymTheme.paletteOf(ctx);
        final isLight = MetaGymTheme.isLightPalette(ctx);
        return AlertDialog(
          backgroundColor: isLight
              ? palette.surfaceSolid
              : const Color(0xF0241F1B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
            side: BorderSide(
              color: isLight ? palette.borderSolid : const Color(0xA3A79D92),
              width: 1.1,
            ),
          ),
          title: Text(
            'Yêu cầu xem xét lại',
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: TextField(
            controller: ctrl,
            minLines: 3,
            maxLines: 5,
            style: TextStyle(color: palette.textPrimary),
            decoration: InputDecoration(
              hintText: 'Nêu rõ căn cứ mới cần kiểm tra lại...',
              hintStyle: TextStyle(color: palette.textSecondary),
              filled: true,
              fillColor: palette.metricPanelBg,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: palette.metricPanelBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: MetaGymTheme.brandOrange,
                  width: 1.5,
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: palette.textWarmMuted,
                minimumSize: const Size(64, 44),
              ),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Hủy'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrangeAccessible,
                foregroundColor: Colors.white,
                minimumSize: const Size(96, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                final text = ctrl.text.trim();
                if (text.isNotEmpty) Navigator.of(ctx).pop(text);
              },
              child: const Text('Gửi yêu cầu'),
            ),
          ],
        );
      },
    );
    ctrl.dispose();
    if (reason == null || reason.isEmpty || !mounted) return;
    await _runMutation(
      (repo) => repo.requestReconsideration(detail.id, reason: reason),
      successMessage: 'Đã gửi yêu cầu xem xét lại trong hạn 48 giờ.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final colors = MetaGymColors.of(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final textPrimary = palette.textPrimary;
    final muted = palette.textWarmMuted;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    final detail = _detail;
    final headerTitle = _isCoach ? 'Giải trình phản ánh' : 'Chi tiết phản ánh';
    final headerSubtitle = detail == null
        ? null
        : '${detail.caseCode} · ${_isCoach ? detail.memberName : formatVietnamDateOnly(detail.startsAt)}';

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _dirty) {
          Navigator.of(context).pop(true);
        }
      },
      child: Scaffold(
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
                    title: headerTitle,
                    subtitle: headerSubtitle,
                    onBack: () => Navigator.of(context).pop(_dirty),
                  ),
                  Expanded(
                    child: _loading
                        ? _buildLoading()
                        : _error != null && detail == null
                        ? _buildError(textPrimary)
                        : detail == null
                        ? Center(
                            child: Text(
                              'Không tìm thấy hồ sơ phản ánh.',
                              style: TextStyle(color: muted, fontSize: 14),
                            ),
                          )
                        : RefreshIndicator(
                            color: MetaGymTheme.brandOrange,
                            backgroundColor: colors.overlayGlass,
                            onRefresh: _load,
                            child: _buildBody(
                              detail,
                              isLight,
                              textPrimary,
                              muted,
                              gutter,
                            ),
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

  Widget _buildBody(
    SessionIncidentDetail detail,
    bool isLight,
    Color textPrimary,
    Color muted,
    double gutter,
  ) {
    final perms = detail.effectivePermissions(viewerIsCoach: _isCoach);
    final isViewerReporter =
        (_isCoach && detail.isReporterCoach) ||
        (!_isCoach && !detail.isReporterCoach);
    final proposal = detail.activeProposal;
    final isProposalFromOther =
        proposal != null &&
        proposal.proposedByRole.trim().toUpperCase() != _viewerRole;
    final showProposalActionCard =
        proposal != null &&
        (proposal.status == IncidentProposalStatus.acceptedAwaitingExecution ||
            (proposal.status == IncidentProposalStatus.pending &&
                isProposalFromOther));

    final viewerExplanation = detail.explanations
        .where((e) => e.authorRole.trim().toUpperCase() == _viewerRole)
        .firstOrNull;
    final otherExplanations = detail.explanations
        .where((e) => e.authorRole.trim().toUpperCase() != _viewerRole)
        .toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        gutter,
        6,
        gutter,
        MediaQuery.paddingOf(context).bottom + 40,
      ),
      children: [
        SessionStatusTrio(
          sessionStatus: detail.sessionStatus,
          incidentStatus: detail.incidentStatus,
          creditStatus: detail.creditStatus,
          cancelReason: detail.cancelReason,
          settlementType: detail.settlementType,
        ),
        const SizedBox(height: 10),
        IncidentMicroStrip(
          icon: Icons.schedule_rounded,
          tone: detail.isExplanationOverdue
              ? IncidentMicroTone.amber
              : IncidentMicroTone.info,
          text:
              'Hạn giải trình: ${formatVietnamDateTime(detail.explanationDeadlineAt)} · Chưa kết luận lỗi.',
          margin: const EdgeInsets.only(bottom: 10),
        ),

        // ===== Compact Summary Card ("Tóm tắt lỗi đã báo cáo") =====
        _buildSummaryCard(detail, textPrimary, muted),

        // ===== §10.7 Previous Resolutions (preserved on reopen) =====
        if (detail.previousResolutions.isNotEmpty)
          _buildPreviousResolutionsCard(detail, isLight, textPrimary, muted),

        // ===== Current Resolution =====
        if (detail.resolution != null)
          _buildCurrentResolutionCard(
            detail,
            detail.resolution!,
            isLight,
            textPrimary,
            muted,
          ),

        // ===== STEP 1 — Giải trình / Phản hồi =====
        if (!_isCoach &&
            !detail.isResolved &&
            detail.isCoachNoShowReport &&
            perms.canSubmitExplanation)
          _buildMemberNoShowCard(detail, isLight, textPrimary)
        else if (perms.canSubmitExplanation)
          (_isCoach
              ? _buildCoachExplainCard(detail, isLight, textPrimary)
              : _buildMemberExplainCard(detail, isLight, textPrimary))
        else if (perms.hasSubmittedExplanation)
          _buildViewerExplainedStrip(viewerExplanation, isLight, textPrimary)
        else if (!detail.isResolved && isViewerReporter)
          const IncidentMicroStrip(
            key: Key('waiting-other-explanation-strip'),
            icon: Icons.hourglass_top_rounded,
            tone: IncidentMicroTone.info,
            text: 'Đang chờ bên còn lại giải trình.',
            margin: EdgeInsets.only(bottom: 10),
          ),

        // Show other party's submitted explanation compactly when available
        if (otherExplanations.isNotEmpty)
          _buildOtherPartyExplanationsCard(
            otherExplanations,
            isLight,
            textPrimary,
            muted,
          ),

        // ===== STEP 2 — Thỏa thuận 2 bên (chốt nhanh) =====
        if (showProposalActionCard)
          _buildProposalCard(
            detail,
            proposal,
            perms,
            isLight,
            textPrimary,
            muted,
          )
        else if (!detail.isResolved && perms.hasPendingProposalByMe)
          _buildPendingProposalByMeCard(proposal, textPrimary, muted)
        else if (!detail.isResolved && _isCoach) ...[
          if (perms.canSubmitExplanation)
            const IncidentMicroStrip(
              key: Key('coach-proposal-locked-hint'),
              icon: Icons.info_outline_rounded,
              tone: IncidentMicroTone.neutral,
              text:
                  'Sau khi gửi giải trình, bạn có thể gửi đề xuất thỏa thuận 2 bên.',
              margin: EdgeInsets.only(bottom: 10),
            )
          else if (perms.canSendProposal)
            _buildCoachOffersCard(detail, perms, isLight, textPrimary, muted),
        ] else if (proposal != null &&
            proposal.status != IncidentProposalStatus.pending &&
            proposal.status !=
                IncidentProposalStatus.acceptedAwaitingExecution)
          _buildReadOnlyProposalStatusCard(proposal, textPrimary, muted),

        // ===== Anti-spam Escalation Status / Action =====
        if (!detail.isResolved)
          _buildEscalationControl(perms, isLight, textPrimary),

        // ===== Collapsible Bottom Section: Bổ sung thông tin =====
        _buildCollapsibleSupplementsCard(
          detail,
          perms,
          isLight,
          textPrimary,
          muted,
        ),

        // ===== Collapsible Bottom Section: Tiến trình hồ sơ =====
        if (detail.auditLogs.isNotEmpty)
          _buildCollapsibleTimelineCard(detail, isLight, textPrimary, muted),
      ],
    );
  }

  Widget _buildSummaryCard(
    SessionIncidentDetail detail,
    Color textPrimary,
    Color muted,
  ) {
    final palette = MetaGymTheme.paletteOf(context);
    final reporterRoleLabel = detail.isReporterCoach ? 'Coach' : 'Hội viên';
    final evidenceCount = detail.evidence.length;
    return IncidentGraphiteCard(
      key: const Key('incident-summary-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tóm tắt lỗi đã báo cáo',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '$evidenceCount ảnh',
                style: TextStyle(
                  color: muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            'Người báo: $reporterRoleLabel ${detail.reporterName} · ${formatVietnamDateTime(detail.createdAt)}',
            style: TextStyle(
              color: muted,
              fontSize: 12,
              fontFeatures: MetaGymTheme.tabularFigures,
            ),
          ),
          if (detail.issueTypes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                for (final issue in detail.issueTypes)
                  IncidentStatusBadge(
                    label: SessionIncidentCatalog.labelForIssueCode(issue),
                    tone: IncidentBadgeTone.coral,
                    compact: true,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            detail.description.isEmpty
                ? 'Không có mô tả chi tiết.'
                : detail.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textWarmMuted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            key: const Key('open-report-detail-btn'),
            borderRadius: BorderRadius.circular(11),
            onTap: () => _openReportDetail(detail),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: palette.metricPanelBg,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: palette.metricPanelBorder),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Xem chi tiết báo cáo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: MetaGymTheme.brandOrange,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewerExplainedStrip(
    IncidentEntry? explanation,
    bool isLight,
    Color textPrimary,
  ) {
    final palette = MetaGymTheme.paletteOf(context);
    return IncidentGraphiteCard(
      key: const Key('already-submitted-explanation-strip'),
      tone: IncidentMicroTone.green,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 17,
                color: isLight
                    ? const Color(0xFF14743C)
                    : const Color(0xFF59E59A),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Đã gửi giải trình',
                  style: TextStyle(
                    color: isLight
                        ? const Color(0xFF14743C)
                        : const Color(0xFF59E59A),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (explanation != null && explanation.isLate)
                const IncidentStatusBadge(
                  label: 'Gửi muộn',
                  tone: IncidentBadgeTone.amber,
                  compact: true,
                ),
            ],
          ),
          if (explanation != null && explanation.body.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              explanation.body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textWarmMuted,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOtherPartyExplanationsCard(
    List<IncidentEntry> items,
    bool isLight,
    Color textPrimary,
    Color muted,
  ) {
    final textSoft = MetaGymTheme.paletteOf(context).textWarmMuted;
    return IncidentGraphiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isCoach ? 'Giải trình từ Hội viên' : 'Giải trình từ Coach',
            style: TextStyle(
              color: textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Divider(
                height: 14,
                color: isLight
                    ? MetaGymTheme.paletteOf(context).borderSolid
                    : const Color(0x28FFF5E9),
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${items[i].authorName}${items[i].actionLabel != null ? ' · ${items[i].actionLabel}' : ''}',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (items[i].isLate)
                  const IncidentStatusBadge(
                    label: 'Gửi muộn',
                    tone: IncidentBadgeTone.amber,
                    compact: true,
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              items[i].body,
              style: TextStyle(color: textSoft, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 2),
            Text(
              '${formatVietnamDateTime(items[i].createdAt)}${items[i].isOffline ? ' · Ngoại tuyến (${items[i].sourceChannel ?? 'Admin ghi nhận'})' : ''}',
              style: TextStyle(
                color: muted,
                fontSize: 11,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMemberNoShowCard(
    SessionIncidentDetail detail,
    bool isLight,
    Color textPrimary,
  ) {
    final textSoft = MetaGymTheme.paletteOf(context).textWarmMuted;
    return IncidentGraphiteCard(
      key: const Key('member-noshow-action-card'),
      tone: IncidentMicroTone.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Bước 1 · Xác nhận vắng mặt',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13.5,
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
          const SizedBox(height: 6),
          Text(
            'Coach báo vắng mặt. Lượt đang Giữ chờ xử lý (chưa trừ).',
            style: TextStyle(color: textSoft, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: FilledButton(
              key: const Key('member-noshow-agree-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrangeAccessible,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: _busy ? null : _confirmMemberNoShowAgree,
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Xác nhận tôi vắng & Đồng ý trừ 1 lượt',
                  maxLines: 1,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('member-noshow-dispute-input'),
            controller: _noShowDisputeCtrl,
            enabled: !_busy,
            minLines: 2,
            maxLines: 4,
            style: TextStyle(color: textPrimary, fontSize: 13),
            decoration: _boxDecoration(
              context,
              hint:
                  'VD: Tôi có việc cấp cứu gia đình lúc 18:40, đính kèm giấy khám...',
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: OutlinedButton(
              key: const Key('member-noshow-dispute-btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: isLight
                    ? const Color(0xFFA52430)
                    : const Color(0xFFFF858D),
                side: BorderSide(
                  color: isLight
                      ? const Color(0x5CD13844)
                      : const Color(0x6BF15B64),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: _busy ? null : _disputeMemberNoShow,
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Không đồng ý / Giải trình bất khả kháng → Chuyển Admin',
                  maxLines: 1,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberExplainCard(
    SessionIncidentDetail detail,
    bool isLight,
    Color textPrimary,
  ) {
    return IncidentGraphiteCard(
      highlight: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Bước 1 · Phản hồi của bạn',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (detail.isExplanationOverdue)
                const IncidentStatusBadge(
                  label: 'Gửi muộn',
                  tone: IncidentBadgeTone.amber,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('member-explain-input'),
            controller: _explainCtrl,
            enabled: !_busy,
            minLines: 2,
            maxLines: 4,
            style: TextStyle(color: textPrimary, fontSize: 13),
            decoration: _boxDecoration(
              context,
              hint: 'VD: Tôi có mặt đúng giờ nhưng chờ ở khu tập tầng 2...',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    style: _secondaryOutlineStyle(isLight, textPrimary),
                    onPressed: _busy
                        ? null
                        : () => _submitExplanation('Xác nhận sự việc'),
                    child: const Text(
                      'Xác nhận sự việc',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: MetaGymTheme.brandOrangeAccessible,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _submitExplanation('Gửi giải trình'),
                    child: Text(
                      _busy ? 'Đang gửi...' : 'Gửi giải trình',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCoachExplainCard(
    SessionIncidentDetail detail,
    bool isLight,
    Color textPrimary,
  ) {
    return IncidentGraphiteCard(
      highlight: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Bước 1 · Giải trình',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (detail.isExplanationOverdue)
                const IncidentStatusBadge(
                  label: 'Gửi muộn',
                  tone: IncidentBadgeTone.amber,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('coach-explain-input'),
            controller: _explainCtrl,
            enabled: !_busy,
            minLines: 2,
            maxLines: 4,
            style: TextStyle(color: textPrimary, fontSize: 13),
            decoration: _boxDecoration(
              context,
              hint:
                  'VD: Tôi bị kẹt xe đột xuất, xin nhận lỗi và đề xuất hoàn lượt...',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    style: _secondaryOutlineStyle(isLight, textPrimary),
                    onPressed: _busy
                        ? null
                        : () => _submitExplanation('Xác nhận sự việc'),
                    child: const Text(
                      'Xác nhận sự việc',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: MetaGymTheme.brandOrangeAccessible,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _submitExplanation('Gửi giải trình'),
                    child: Text(
                      _busy ? 'Đang gửi...' : 'Gửi giải trình',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _pickExplainImages,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
              label: Text(
                _pendingExplainImages.isEmpty
                    ? 'Thêm ảnh bằng chứng (≤5 ảnh/người)'
                    : 'Đã chọn ${_pendingExplainImages.length} ảnh sẵn sàng gửi',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingProposalByMeCard(
    IncidentProposal? proposal,
    Color textPrimary,
    Color muted,
  ) {
    return IncidentGraphiteCard(
      key: const Key('pending-proposal-by-me-card'),
      tone: IncidentMicroTone.info,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Đã gửi đề xuất thỏa thuận · Đang chờ xác nhận',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const IncidentStatusBadge(
                label: 'Chờ xác nhận',
                tone: IncidentBadgeTone.amber,
                compact: true,
              ),
            ],
          ),
          if (proposal != null) ...[
            const SizedBox(height: 6),
            Text(
              proposal.proposalType.label,
              style: TextStyle(
                color: textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (proposal.note != null && proposal.note!.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                proposal.note!,
                style: TextStyle(color: muted, fontSize: 12, height: 1.4),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Gửi lúc ${formatVietnamDateTime(proposal.proposedAt)} · Không thể gửi đề xuất trùng khi đang chờ.',
              style: TextStyle(
                color: muted,
                fontSize: 11.5,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReadOnlyProposalStatusCard(
    IncidentProposal proposal,
    Color textPrimary,
    Color muted,
  ) {
    return IncidentGraphiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Đề xuất trước đó (v${proposal.version})',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IncidentStatusBadge.fromPillTone(
                label: proposal.status.label,
                pillTone: proposal.status.tone,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            proposal.proposalType.label,
            style: TextStyle(
              color: muted,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoachOffersCard(
    SessionIncidentDetail detail,
    IncidentDetailPermissions perms,
    bool isLight,
    Color textPrimary,
    Color muted,
  ) {
    final blocked =
        detail.relationshipEnded || detail.refundedOnce || !detail.entitlementActive;
    final offers = [
      (
        IncidentProposalType.refundAndCancel,
        'Nhận lỗi — Hủy buổi & hoàn lại 1 lượt',
        'Trả 1 lượt',
        IncidentBadgeTone.green,
      ),
      (
        IncidentProposalType.sameDayMakeup,
        'Bù thời gian ngay trong ngày',
        'Bù hôm nay',
        IncidentBadgeTone.info,
      ),
      (
        IncidentProposalType.confirmCompleted,
        'Xác nhận buổi tập hoàn thành bình thường',
        'Trừ 1 lượt',
        IncidentBadgeTone.amber,
      ),
    ];

    return IncidentGraphiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bước 2 · Thỏa thuận 2 bên (chốt nhanh)',
            style: TextStyle(
              color: textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (blocked)
            const IncidentMicroStrip(
              icon: Icons.lock_outline_rounded,
              tone: IncidentMicroTone.danger,
              text: 'Gói hết hạn hoặc đã hoàn lượt — chuyển Admin đối soát.',
            )
          else ...[
            for (final (type, title, tag, tagTone) in offers) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: _busy
                      ? null
                      : () => setState(() => _selectedOffer = type),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _selectedOffer == type
                          ? MetaGymTheme.paletteOf(context).chipActiveBg
                          : MetaGymTheme.paletteOf(context).metricPanelBg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: _selectedOffer == type
                            ? MetaGymTheme.brandOrange
                            : MetaGymTheme.paletteOf(context).metricPanelBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IncidentStatusBadge(
                          label: tag,
                          tone: tagTone,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (_selectedOffer == IncidentProposalType.sameDayMakeup) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _makeupMinutesCtrl,
                      keyboardType: TextInputType.number,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                      decoration: _boxDecoration(
                        context,
                        hint: 'Số phút bù (5–60)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _makeupEndTimeCtrl,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                      decoration: _boxDecoration(
                        context,
                        hint: 'Kết thúc mới (VD: 09:45)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _proposalNoteCtrl,
              enabled: !_busy,
              style: TextStyle(color: textPrimary, fontSize: 13),
              decoration: _boxDecoration(
                context,
                hint: 'Ghi chú gửi Hội viên (tùy chọn)...',
              ),
            ),
            const SizedBox(height: 9),
            SizedBox(
              height: 44,
              child: FilledButton(
                key: const Key('coach-send-proposal-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: MetaGymTheme.brandOrangeAccessible,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _busy || !perms.canSendProposal
                    ? null
                    : _sendCoachProposal,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _busy ? 'Đang gửi...' : 'Gửi thỏa thuận 2 bên',
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            const IncidentMicroStrip(
              icon: Icons.info_outline_rounded,
              tone: IncidentMicroTone.neutral,
              text: 'Áp dụng trong 48g khi gói còn hiệu lực.',
              ruleBody:
                  'Hai bên tự chốt không cần Admin can thiệp lượt. Hệ thống tự ghi nhật ký & gắn cờ giám sát chống thông đồng nếu hoàn lượt tự thỏa thuận lặp nhiều lần.',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProposalCard(
    SessionIncidentDetail detail,
    IncidentProposal proposal,
    IncidentDetailPermissions perms,
    bool isLight,
    Color textPrimary,
    Color muted,
  ) {
    final textSoft = MetaGymTheme.paletteOf(context).textWarmMuted;
    final isOpen = !detail.isResolved;
    final isMakeup =
        proposal.proposalType == IncidentProposalType.sameDayMakeup;
    final selfRefundBlocked =
        detail.relationshipEnded || detail.refundedOnce || !detail.entitlementActive;

    return IncidentGraphiteCard(
      key: const Key('incident-proposal-card'),
      tone: IncidentMicroTone.info,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Bước 2 · Thỏa thuận giải quyết trực tiếp (v${proposal.version})',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IncidentStatusBadge.fromPillTone(
                label: proposal.status.label,
                pillTone: proposal.status.tone,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            proposal.proposalType.label,
            style: TextStyle(
              color: textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (isMakeup && proposal.extraMinutes != null) ...[
            const SizedBox(height: 3),
            Text(
              'Bù ${proposal.extraMinutes} phút${proposal.makeupEndsAt != null ? ' · Giờ kết thúc mới: ${proposal.makeupEndsAt}' : ''}',
              style: TextStyle(
                color: textSoft,
                fontSize: 12,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ],
          if (proposal.note != null && proposal.note!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              proposal.note!,
              style: TextStyle(color: textSoft, fontSize: 12, height: 1.4),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            '${proposal.proposedByName} · ${formatVietnamDateTime(proposal.proposedAt)} · Im lặng không là đồng ý.',
            style: TextStyle(
              color: muted,
              fontSize: 11.5,
              fontFeatures: MetaGymTheme.tabularFigures,
            ),
          ),
          if (selfRefundBlocked &&
              proposal.proposalType == IncidentProposalType.refundAndCancel)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: IncidentMicroStrip(
                icon: Icons.lock_outline_rounded,
                tone: IncidentMicroTone.danger,
                text: 'Gói hết hạn hoặc đã từng hoàn lượt — chuyển Admin đối soát.',
              ),
            )
          else if (isOpen &&
              proposal.status ==
                  IncidentProposalStatus.acceptedAwaitingExecution) ...[
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: IncidentMicroStrip(
                icon: Icons.schedule_rounded,
                tone: IncidentMicroTone.amber,
                text: 'Chỉ chốt khi hai bên đã thực hiện bù xong.',
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: FilledButton(
                key: const Key('confirm-makeup-done-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: isLight
                      ? const Color(0xFF1E9E54)
                      : const Color(0xFF173B2C),
                  foregroundColor: isLight
                      ? Colors.white
                      : const Color(0xFF59E59A),
                  side: BorderSide(
                    color: isLight
                        ? const Color(0xFF1E9E54)
                        : const Color(0x662ECC71),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _busy
                    ? null
                    : () => _confirmMakeupDone(proposal, executed: true),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Xác nhận đã thực hiện bù xong (chốt 1 lượt)',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 7),
            SizedBox(
              height: 44,
              child: OutlinedButton(
                key: const Key('fail-makeup-escalate-btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isLight
                      ? const Color(0xFFA52430)
                      : const Color(0xFFFF858D),
                  side: BorderSide(
                    color: isLight
                        ? const Color(0x5CD13844)
                        : const Color(0x6BF15B64),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _busy
                    ? null
                    : () => _confirmMakeupDone(proposal, executed: false),
                child: const Text(
                  'Bù không thành công — Chuyển Admin',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ] else if (isOpen &&
              proposal.status == IncidentProposalStatus.pending) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 44,
              child: FilledButton(
                key: const Key('member-accept-proposal-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: isLight
                      ? const Color(0xFF1E9E54)
                      : const Color(0xFF173B2C),
                  foregroundColor: isLight
                      ? Colors.white
                      : const Color(0xFF59E59A),
                  side: BorderSide(
                    color: isLight
                        ? const Color(0xFF1E9E54)
                        : const Color(0x662ECC71),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _busy
                    ? null
                    : () => _respondProposal(proposal, accept: true),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    isMakeup
                        ? 'Đồng ý phương án (chờ thực hiện bù)'
                        : 'Đồng ý & Chốt thỏa thuận',
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      key: const Key('member-decline-proposal-btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isLight
                            ? const Color(0xFFA52430)
                            : const Color(0xFFFF858D),
                        side: BorderSide(
                          color: isLight
                              ? const Color(0x5CD13844)
                              : const Color(0x6BF15B64),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _respondProposal(proposal, accept: false),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Không đồng ý',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!perms.alreadyEscalated && perms.canEscalate) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        key: const Key('member-escalate-proposal-btn'),
                        style: _secondaryOutlineStyle(isLight, textPrimary),
                        onPressed: _busy ? null : _escalate,
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Nhờ Admin',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (proposal.scheduleCheckNote != null &&
              proposal.scheduleCheckNote!.isNotEmpty)
            IncidentMicroStrip(
              icon: Icons.rule_rounded,
              tone: IncidentMicroTone.neutral,
              text: proposal.scheduleCheckNote!,
              margin: const EdgeInsets.only(top: 8),
            ),
        ],
      ),
    );
  }

  Widget _buildEscalationControl(
    IncidentDetailPermissions perms,
    bool isLight,
    Color textPrimary,
  ) {
    if (perms.alreadyEscalated) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            key: const Key('already-escalated-pill'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isLight
                  ? const Color(0xFFFFF4E0)
                  : const Color(0xFF2E2212),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isLight
                    ? const Color(0x66C77700)
                    : const Color(0x73F39C12),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 16,
                  color: isLight
                      ? const Color(0xFF945800)
                      : const Color(0xFFFFC573),
                ),
                const SizedBox(width: 6),
                Text(
                  'Đã chuyển Admin xem xét',
                  style: TextStyle(
                    color: isLight
                        ? const Color(0xFF945800)
                        : const Color(0xFFFFC573),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!perms.canEscalate) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        height: 44,
        child: OutlinedButton.icon(
          key: const Key('escalate-admin-btn'),
          style: _secondaryOutlineStyle(isLight, textPrimary),
          onPressed: _busy ? null : _escalate,
          icon: const Icon(Icons.support_agent_rounded, size: 17),
          label: Text(
            _busy ? 'Đang chuyển...' : 'Nhờ Admin hỗ trợ',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget _buildPreviousResolutionsCard(
    SessionIncidentDetail detail,
    bool isLight,
    Color textPrimary,
    Color muted,
  ) {
    final textSoft = MetaGymTheme.paletteOf(context).textWarmMuted;
    return IncidentGraphiteCard(
      key: const Key('previous-resolutions-card'),
      raised: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Kết luận trước đó (được giữ nguyên)',
            style: TextStyle(
              color: isLight
                  ? const Color(0xFF945800)
                  : const Color(0xFFFFC573),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < detail.previousResolutions.length; i++) ...[
            if (i > 0)
              Divider(
                height: 14,
                color: isLight
                    ? MetaGymTheme.paletteOf(context).borderSolid
                    : const Color(0x28FFF5E9),
              ),
            Text(
              'Lần ${i + 1}: ${SessionIncidentCatalog.labelForCreditAction(detail.previousResolutions[i].creditAction)}',
              style: TextStyle(
                color: textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (detail.previousResolutions[i].edgeFlag != null) ...[
              const SizedBox(height: 3),
              IncidentStatusBadge(
                label: SessionIncidentCatalog.labelForMonitoringFlag(
                  detail.previousResolutions[i].edgeFlag!,
                ),
                tone: IncidentBadgeTone.amber,
                compact: true,
              ),
            ],
            const SizedBox(height: 3),
            Text(
              detail.previousResolutions[i].reason,
              style: TextStyle(color: textSoft, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 2),
            Text(
              '${detail.previousResolutions[i].actorName ?? 'Quản trị viên'} · ${formatVietnamDateTime(detail.previousResolutions[i].resolvedAt)}',
              style: TextStyle(
                color: muted,
                fontSize: 11,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCurrentResolutionCard(
    SessionIncidentDetail detail,
    IncidentResolution res,
    bool isLight,
    Color textPrimary,
    Color muted,
  ) {
    final textSoft = MetaGymTheme.paletteOf(context).textWarmMuted;
    final heading = detail.settlementType == IncidentSettlementType.selfAgreed
        ? 'Kết luận tự thỏa thuận (2 bên)'
        : (_isCoach ? 'Kết luận của Admin' : 'Kết luận xử lý');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IncidentGraphiteCard(
          tone: IncidentMicroTone.green,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                heading,
                style: TextStyle(
                  color: isLight
                      ? const Color(0xFF14743C)
                      : const Color(0xFF59E59A),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                SessionIncidentCatalog.labelForCreditAction(res.creditAction),
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (res.edgeFlag != null) ...[
                const SizedBox(height: 4),
                IncidentStatusBadge(
                  label: SessionIncidentCatalog.labelForMonitoringFlag(
                    res.edgeFlag!,
                  ),
                  tone: IncidentBadgeTone.amber,
                  compact: true,
                ),
              ],
              if (res.reason.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  res.reason,
                  style: TextStyle(color: textSoft, fontSize: 12, height: 1.4),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                '${res.actorName ?? 'Hệ thống Meta Gym'} · ${formatVietnamDateTime(res.resolvedAt)}',
                style: TextStyle(
                  color: muted,
                  fontSize: 11.5,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ],
          ),
        ),
        if (!_isCoach || detail.creditHistory.isNotEmpty)
          IncidentGraphiteCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (detail.creditHistory.isNotEmpty) ...[
                  Text(
                    'Lịch sử lượt (Trước → Sau)',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final item in detail.creditHistory)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item.beforeStatus.label} → ${item.afterStatus.label}',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${formatVietnamDateTime(item.createdAt)} · ${item.note}',
                            style: TextStyle(
                              color: muted,
                              fontSize: 11,
                              fontFeatures: MetaGymTheme.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (!_isCoach) ...[
                  const SizedBox(height: 8),
                  if (detail.reconsiderationRequested)
                    Text(
                      'Đã gửi yêu cầu xem xét lại.',
                      style: TextStyle(
                        color: isLight
                            ? const Color(0xFF945800)
                            : const Color(0xFFFFC573),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else if (detail.isReconsiderationExpired)
                    Text(
                      'Quá 48 giờ — liên hệ kênh hỗ trợ nếu có căn cứ mới.',
                      style: TextStyle(color: muted, fontSize: 12),
                    )
                  else
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        style: _secondaryOutlineStyle(isLight, textPrimary),
                        onPressed: _busy ? null : _openReconsiderationDialog,
                        child: const Text(
                          'Yêu cầu xem xét lại (trong hạn 48 giờ)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCollapsibleSupplementsCard(
    SessionIncidentDetail detail,
    IncidentDetailPermissions perms,
    bool isLight,
    Color textPrimary,
    Color muted,
  ) {
    final palette = MetaGymTheme.paletteOf(context);
    final textSoft = palette.textWarmMuted;
    final canAdd = !detail.isResolved && perms.remainingSupplements > 0;
    final subtitleText = detail.isResolved
        ? '${detail.supplements.length} mục'
        : '${detail.supplements.length} mục · còn ${perms.remainingSupplements}/5';

    return IncidentGraphiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('supplements-section-toggle'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(
              () => _supplementsExpanded = !_supplementsExpanded,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Bổ sung thông tin',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    subtitleText,
                    style: TextStyle(
                      color: muted,
                      fontSize: 11.5,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _supplementsExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          if (_supplementsExpanded) ...[
            const SizedBox(height: 8),
            if (!detail.isResolved) ...[
              TextField(
                key: const Key('supplement-input'),
                controller: _addendumCtrl,
                enabled: !_busy && canAdd,
                minLines: 2,
                maxLines: 4,
                style: TextStyle(color: textPrimary, fontSize: 13),
                decoration: _boxDecoration(
                  context,
                  hint: canAdd
                      ? 'VD: Bổ sung thêm giờ rời phòng tập...'
                      : 'Bạn đã dùng hết 5 lần bổ sung cho hồ sơ này.',
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                child: OutlinedButton(
                  key: const Key('supplement-submit-btn'),
                  style: _secondaryOutlineStyle(isLight, textPrimary),
                  onPressed: _busy || !canAdd ? null : _submitSupplement,
                  child: Text(
                    !canAdd
                        ? 'Đã đạt giới hạn 5 lần bổ sung'
                        : (_busy ? 'Đang gửi...' : 'Gửi bổ sung'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
            if (detail.supplements.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (var i = 0; i < detail.supplements.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 12,
                    color: isLight
                        ? palette.borderSolid
                        : const Color(0x28FFF5E9),
                  ),
                Text(
                  '${detail.supplements[i].authorName} · ${formatVietnamDateTime(detail.supplements[i].createdAt)}',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail.supplements[i].body,
                  style: TextStyle(color: textSoft, fontSize: 12, height: 1.4),
                ),
              ],
            ] else if (detail.isResolved) ...[
              const SizedBox(height: 4),
              Text(
                'Không có thông tin bổ sung.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildCollapsibleTimelineCard(
    SessionIncidentDetail detail,
    bool isLight,
    Color textPrimary,
    Color muted,
  ) {
    final textSoft = MetaGymTheme.paletteOf(context).textWarmMuted;
    return IncidentGraphiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const Key('timeline-section-toggle'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _timelineExpanded = !_timelineExpanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tiến trình hồ sơ',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${detail.auditLogs.length} mốc',
                    style: TextStyle(
                      color: muted,
                      fontSize: 11.5,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _timelineExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          if (_timelineExpanded) ...[
            const SizedBox(height: 8),
            for (final log in detail.auditLogs)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 5),
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: MetaGymTheme.brandOrange,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatVietnamDateTime(log.createdAt),
                            style: TextStyle(
                              color: muted,
                              fontSize: 11,
                              fontFeatures: MetaGymTheme.tabularFigures,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            log.actorName != null
                                ? '${log.actorName}: ${log.action}'
                                : log.action,
                            style: TextStyle(
                              color: textSoft,
                              fontSize: 12,
                              height: 1.38,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildLoading() => const Center(
    child: CircularProgressIndicator(color: MetaGymTheme.brandOrange),
  );

  Widget _buildError(Color textPrimary) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 40,
            color: Color(0xFFF15B64),
          ),
          const SizedBox(height: 10),
          Text(
            _error ?? 'Không tải được dữ liệu.',
            textAlign: TextAlign.center,
            style: TextStyle(color: textPrimary, fontSize: 14),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 44,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrangeAccessible,
                foregroundColor: Colors.white,
              ),
              onPressed: _load,
              child: const Text('Thử lại'),
            ),
          ),
        ],
      ),
    ),
  );

  ButtonStyle _secondaryOutlineStyle(bool isLight, Color textPrimary) {
    final palette = MetaGymTheme.paletteOf(context);
    return OutlinedButton.styleFrom(
      foregroundColor: textPrimary,
      backgroundColor: palette.metricPanelBg,
      side: BorderSide(color: palette.metricPanelBorder),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    );
  }

  InputDecoration _boxDecoration(
    BuildContext context, {
    required String hint,
  }) {
    final palette = MetaGymTheme.paletteOf(context);
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: palette.textSecondary, fontSize: 12.5),
      filled: true,
      fillColor: palette.metricPanelBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.metricPanelBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: MetaGymTheme.brandOrange,
          width: 1.5,
        ),
      ),
    );
  }
}
