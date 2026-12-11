import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';

typedef EarlyTerminationRespondCallback = Future<void> Function(
  String decision,
  String? reason,
);

class EarlyTerminationCard extends StatefulWidget {
  const EarlyTerminationCard({
    required this.request,
    required this.viewerRole,
    this.busy = false,
    this.onRespond,
    this.title,
    this.collapseSecondaryDetails = false,
    super.key,
  });

  final CoachTerminationRequest request;
  final String viewerRole;
  final bool busy;
  final EarlyTerminationRespondCallback? onRespond;
  final String? title;
  final bool collapseSecondaryDetails;

  @override
  State<EarlyTerminationCard> createState() => _EarlyTerminationCardState();
}

class _EarlyTerminationCardState extends State<EarlyTerminationCard> {
  bool _expanded = false;

  Future<void> _confirmAndRespond(
    BuildContext context, {
    required String decision,
  }) async {
    final handler = widget.onRespond;
    if (handler == null || widget.busy) return;
    final result = await MetaGymNavigation.showDialogOnce<_RespondResult>(
      context: context,
      builder: (_) => EarlyTerminationRespondDialog(decision: decision),
    );
    if (result == null) return;
    await handler(decision, result.reason);
  }

  String? _formatDateShort(String? iso) {
    if (iso == null || iso.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(iso.trim());
    if (parsed == null) return null;
    final vn = parsed.isUtc ? parsed.add(const Duration(hours: 7)) : parsed;
    final dd = vn.day.toString().padLeft(2, '0');
    final mm = vn.month.toString().padLeft(2, '0');
    final yyyy = vn.year.toString();
    return '$dd/$mm/$yyyy';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final request = widget.request;
    final busy = widget.busy;
    final tone = switch (request.status) {
      'PENDING_COUNTERPARTY' || 'PENDING' => CoachingPillTone.amber,
      'DISPUTED' => CoachingPillTone.coral,
      'ACCEPTED' || 'ADMIN_APPROVED' || 'APPROVED' => CoachingPillTone.green,
      'ADMIN_REJECTED' || 'REJECTED' => CoachingPillTone.coral,
      _ => CoachingPillTone.neutral,
    };
    final accentColor = switch (tone) {
      CoachingPillTone.green => colors.success,
      CoachingPillTone.amber => colors.warning,
      CoachingPillTone.coral => colors.error,
      CoachingPillTone.info => colors.info,
      CoachingPillTone.neutral => colors.textSecondary,
    };
    final canRespond =
        request.canRespondAsRole(widget.viewerRole) && widget.onRespond != null;
    final canWithdraw =
        request.canWithdrawAsRole(widget.viewerRole) &&
        widget.onRespond != null;

    final rawTitle = widget.title?.trim();
    final rawRequesterName = request.requestedByName?.trim();
    final displayTitle = (rawTitle != null && rawTitle.isNotEmpty)
        ? rawTitle
        : (rawRequesterName != null && rawRequesterName.isNotEmpty)
        ? rawRequesterName
        : request.requesterRoleLabel;

    final senderRole = request.requestedByRole == 'COACH'
        ? 'Coach gửi'
        : request.requestedByRole == 'MEMBER'
        ? 'Hội viên gửi'
        : 'Đối tác gửi';
    final dateText = _formatDateShort(request.createdAt);

    final hasCounterpartyReason =
        request.counterpartyReason?.trim().isNotEmpty == true;
    final hasAdminNote = request.adminNote?.trim().isNotEmpty == true;
    final hasSecondaryDetails =
        request.isDisputed || hasCounterpartyReason || hasAdminNote;
    final showExpandedDetails = !widget.collapseSecondaryDetails || _expanded;
    final escalationLabel = request.escalationLabel;

    return CoachingGraphiteCard(
      key: Key('early-termination-card-${request.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      borderColor: request.isDisputed
          ? colors.error.withValues(alpha: 0.55)
          : request.isPendingCounterparty
          ? colors.warning.withValues(alpha: 0.50)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              CoachingPill(
                label: request.statusLabel,
                tone: tone,
                icon: request.isDisputed
                    ? Icons.gavel_rounded
                    : request.isPendingCounterparty
                    ? Icons.hourglass_top_rounded
                    : null,
              ),
              if (dateText != null)
                Text(
                  dateText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              CoachingAvatar(fullName: displayTitle, size: 38, round: true),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      senderRole,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: colors.metricPanelBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.metricPanelBorder),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LÝ DO',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          request.reason,
                          maxLines: showExpandedDetails ? null : 2,
                          overflow: showExpandedDetails
                              ? null
                              : TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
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
          if (request.isPendingCounterparty &&
              request.responseDeadlineAt != null) ...[
            const SizedBox(height: 9),
            Row(
              children: [
                MetaGymSvgIcon(
                  MetaGymIcons.timeClock,
                  size: 15,
                  fallbackIcon: Icons.schedule_rounded,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Hạn phản hồi 72h: ${formatVietnamTime(request.responseDeadlineAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.warning,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (hasSecondaryDetails) ...[
            if (showExpandedDetails) ...[
              if (request.isDisputed) ...[
                const SizedBox(height: 9),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.error.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colors.error.withValues(alpha: 0.32),
                    ),
                  ),
                  child: Text(
                    escalationLabel != null
                        ? '$escalationLabel. Yêu cầu đã chuyển Admin phân xử.'
                        : 'Yêu cầu đang ở trạng thái tranh chấp và chờ Admin phân xử.',
                    style: TextStyle(
                      color: colors.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
              if (hasCounterpartyReason) ...[
                const SizedBox(height: 8),
                Text(
                  'Phản hồi đối tác: ${request.counterpartyReason!.trim()}',
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
              if (hasAdminNote) ...[
                const SizedBox(height: 6),
                Text(
                  'Ghi chú quản trị: ${request.adminNote!.trim()}',
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ],
            if (widget.collapseSecondaryDetails) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: Key('termination-toggle-details-${request.id}'),
                  onPressed: () => setState(() => _expanded = !_expanded),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.primaryText,
                    minimumSize: const Size(48, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                  ),
                  label: Text(_expanded ? 'Thu gọn' : 'Xem chi tiết'),
                ),
              ),
            ],
          ],
          if (canRespond) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: Key('termination-accept-${request.id}'),
                    onPressed: busy
                        ? null
                        : () => _confirmAndRespond(context, decision: 'ACCEPT'),
                    style: FilledButton.styleFrom(
                      backgroundColor: MetaGymTheme.primary,
                      foregroundColor: MetaGymTheme.onPrimary,
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          MetaGymTheme.radiusInput,
                        ),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Chấp nhận'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    key: Key('termination-reject-${request.id}'),
                    onPressed: busy
                        ? null
                        : () => _confirmAndRespond(context, decision: 'REJECT'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.error,
                      side: BorderSide(
                        color: colors.error.withValues(alpha: 0.55),
                      ),
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          MetaGymTheme.radiusInput,
                        ),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Từ chối'),
                  ),
                ),
              ],
            ),
          ] else if (canWithdraw) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: Key('termination-withdraw-${request.id}'),
                onPressed: busy
                    ? null
                    : () => _confirmAndRespond(context, decision: 'WITHDRAW'),
                style: TextButton.styleFrom(
                  foregroundColor: colors.textWarmMuted,
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('Rút yêu cầu'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RespondResult {
  const _RespondResult({this.reason});

  final String? reason;
}

class EarlyTerminationRespondDialog extends StatefulWidget {
  const EarlyTerminationRespondDialog({required this.decision, super.key});

  final String decision;

  @override
  State<EarlyTerminationRespondDialog> createState() =>
      _EarlyTerminationRespondDialogState();
}

class _EarlyTerminationRespondDialogState
    extends State<EarlyTerminationRespondDialog> {
  final _reasonController = TextEditingController();
  bool _showValidation = false;

  bool get _isAccept => widget.decision == 'ACCEPT';
  bool get _isReject => widget.decision == 'REJECT';

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final title = _isAccept
        ? 'Chấp nhận kết thúc sớm?'
        : _isReject
        ? 'Từ chối & chuyển Admin phân xử?'
        : 'Rút yêu cầu kết thúc sớm?';
    final description = _isAccept
        ? 'Quan hệ Coach sẽ kết thúc ngay lập tức. Toàn bộ buổi chưa dùng của gói hiện tại và gói chờ (nếu có) sẽ mất hiệu lực và không được hoàn tiền.'
        : _isReject
        ? 'Yêu cầu sẽ chuyển sang trạng thái tranh chấp (DISPUTED) để Admin xem xét và phán quyết. Vui lòng nhập lý do từ chối.'
        : 'Yêu cầu kết thúc sớm đang chờ sẽ bị hủy và quan hệ tiếp tục bình thường.';
    final confirmLabel = _isAccept
        ? 'Xác nhận chấp nhận'
        : _isReject
        ? 'Từ chối (Chuyển Admin)'
        : 'Xác nhận rút';

    return AlertDialog(
      backgroundColor: colors.overlayGlass,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
        side: BorderSide(color: colors.liquidGlassBorder, width: 1.1),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            description,
            style: TextStyle(
              color: colors.textWarmMuted,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          if (_isAccept || _isReject) ...[
            const SizedBox(height: 14),
            TextField(
              key: const Key('termination-respond-reason'),
              controller: _reasonController,
              cursorColor: MetaGymTheme.brandOrange,
              maxLength: 1000,
              maxLines: 3,
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: _isReject
                    ? 'Lý do từ chối (bắt buộc)'
                    : 'Ghi chú phản hồi (không bắt buộc)',
                labelStyle: TextStyle(color: colors.textSecondary),
                counterStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                ),
                errorText: _showValidation
                    ? 'Vui lòng nhập lý do từ chối.'
                    : null,
                filled: true,
                fillColor: colors.metricPanelBg,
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
                  borderSide: const BorderSide(
                    color: MetaGymTheme.primary,
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            foregroundColor: colors.textSecondary,
            minimumSize: const Size(48, 48),
          ),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          key: const Key('termination-respond-confirm'),
          onPressed: () {
            final reason = _reasonController.text.trim();
            if (_isReject && reason.isEmpty) {
              setState(() => _showValidation = true);
              return;
            }
            Navigator.pop(
              context,
              _RespondResult(reason: reason.isEmpty ? null : reason),
            );
          },
          style: FilledButton.styleFrom(
            backgroundColor: _isReject ? colors.error : MetaGymTheme.primary,
            foregroundColor: MetaGymTheme.onPrimary,
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            ),
          ),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
