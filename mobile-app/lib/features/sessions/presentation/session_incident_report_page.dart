import 'dart:typed_data';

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
import 'package:meta_gym_app/features/sessions/presentation/session_incident_detail_page.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/incident_micro_strip.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/session_status_trio.dart';

/// Màn hình **M3 / C3 — Gửi phản ánh / Báo sự cố buổi tập** theo 5 bước đánh số (`1 → 5`),
/// đồng bộ `MetaGymBackground` + Warm Smoked Liquid Glass (Dark) / Daylight Studio (Light).
/// Bảo toàn 100% nội dung và ảnh đã chọn khi gửi thất bại.
class SessionIncidentReportPage extends StatefulWidget {
  const SessionIncidentReportPage({
    required this.bookingId,
    required this.sessionTitle,
    required this.memberName,
    required this.coachName,
    required this.startsAt,
    this.endsAt,
    this.isCoach,
    this.isExpired = false,
    this.initialIssueCodes = const [],
    this.repository,
    this.imagePickerOverride,
    super.key,
  });

  final String bookingId;
  final String sessionTitle;
  final String memberName;
  final String coachName;
  final String startsAt;
  final String? endsAt;
  final bool? isCoach;
  final bool isExpired;
  final List<String> initialIssueCodes;
  final SessionIncidentRepository? repository;

  /// Hook để unit/widget test giả lập chọn ảnh mà không cần platform channel.
  final Future<({List<SelectedIncidentImage> images, List<String> errors})>
  Function(int remaining)?
  imagePickerOverride;

  @override
  State<SessionIncidentReportPage> createState() =>
      _SessionIncidentReportPageState();
}

class _SessionIncidentReportPageState extends State<SessionIncidentReportPage> {
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _timeCtrl = TextEditingController();
  final TextEditingController _myArrivalCtrl = TextEditingController();
  final TextEditingController _otherArrivalCtrl = TextEditingController();

  late Set<String> _selectedIssues;
  String _progression = 'CONTINUED';
  final Set<String> _selectedOutcomes = {'EXPLANATION'};
  bool _otherUnknown = false;
  final List<SelectedIncidentImage> _images = [];

  SessionIncidentRepository? _repo;
  bool _initialized = false;
  bool _submitting = false;
  String? _submitError;

  bool get _isCoach {
    if (widget.isCoach != null) return widget.isCoach!;
    return optionalProvider<SessionController>(context)?.user?.role ==
        UserRole.coach;
  }

  List<IncidentOption> get _issueOptions => _isCoach
      ? SessionIncidentCatalog.coachIssueTypes
      : SessionIncidentCatalog.memberIssueTypes;

  bool get _showAttendanceBlock =>
      _selectedIssues.contains('LATE') || _selectedIssues.contains('NO_SHOW');

  @override
  void initState() {
    super.initState();
    _selectedIssues = widget.initialIssueCodes.isNotEmpty
        ? Set<String>.from(widget.initialIssueCodes)
        : <String>{};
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
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _timeCtrl.dispose();
    _myArrivalCtrl.dispose();
    _otherArrivalCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    if (widget.isExpired || _submitting) return;
    final remaining = kMaxIncidentEvidenceCount - _images.length;
    if (remaining <= 0) {
      showCoachingWarning(context, 'Đã đạt giới hạn tối đa 5 ảnh/người/hồ sơ.');
      return;
    }
    try {
      final result = widget.imagePickerOverride != null
          ? await widget.imagePickerOverride!(remaining)
          : await pickIncidentImages(remaining: remaining);
      if (!mounted) return;
      if (result.images.isNotEmpty) {
        setState(() => _images.addAll(result.images));
      }
      if (result.errors.isNotEmpty) {
        showCoachingWarning(context, result.errors.first);
      }
    } catch (_) {
      if (mounted) {
        showCoachingError(context, 'Không chọn được ảnh. Vui lòng thử lại.');
      }
    }
  }

  Future<void> _submit() async {
    if (widget.isExpired || _submitting) return;
    final desc = _descCtrl.text.trim();
    if (_selectedIssues.isEmpty) {
      setState(() => _submitError = 'Vui lòng chọn ít nhất một loại vấn đề.');
      return;
    }
    if (desc.isEmpty) {
      setState(() => _submitError = 'Vui lòng nhập mô tả ngắn gọn sự việc.');
      return;
    }
    if (desc.length < 5) {
      setState(() => _submitError = 'Mô tả sự việc cần tối thiểu 5 ký tự.');
      return;
    }
    final repo = _repo;
    if (repo == null) {
      setState(
        () => _submitError =
            'Chưa kết nối máy chủ. Nội dung bạn nhập vẫn được giữ nguyên.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      final selfReport = _showAttendanceBlock
          ? AttendanceSelfReport(
              myArrival: _myArrivalCtrl.text.trim(),
              otherArrival: _otherUnknown ? null : _otherArrivalCtrl.text.trim(),
              otherUnknown: _otherUnknown,
              waitedOver15:
                  _progression == 'NOT_HAPPENED' || _progression == 'STOPPED',
            )
          : null;

      final incident = await repo.submitIncident(
        widget.bookingId,
        issueTypes: _selectedIssues.toList(),
        progression: _progression,
        description: desc,
        incidentTimeText: _timeCtrl.text.trim(),
        desiredOutcomes: _selectedOutcomes.toList(),
        selfReport: selfReport,
      );

      final uploadFailures = <String>[];
      for (final img in _images) {
        try {
          await repo.uploadEvidence(incident.id, img);
        } on ApiException catch (e) {
          uploadFailures.add('${img.name}: ${e.message}');
        } catch (_) {
          uploadFailures.add(img.name);
        }
      }

      if (!mounted) return;
      setState(() => _submitting = false);

      if (uploadFailures.isNotEmpty) {
        showCoachingWarning(
          context,
          'Đã tạo hồ sơ ${incident.caseCode}, nhưng một số ảnh chưa tải lên được.',
        );
      } else {
        showCoachingSnackBar(
          context,
          'Đã gửi phản ánh ${incident.caseCode} thành công.',
        );
      }

      await Navigator.of(context).pushReplacement<bool, bool>(
        MaterialPageRoute(
          builder: (_) => SessionIncidentDetailPage(
            incidentId: incident.id,
            isCoach: _isCoach,
            repository: repo,
            initialDetail: incident,
          ),
        ),
        result: true,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError =
            '${e.message} Toàn bộ nội dung và ảnh bạn chọn vẫn được giữ nguyên.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError =
            'Mất kết nối tạm thời. Toàn bộ nội dung và ảnh bạn chọn vẫn được giữ nguyên.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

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
                  title: _isCoach
                      ? 'Báo sự cố buổi tập'
                      : 'Gửi phản ánh buổi tập',
                  subtitle:
                      '${formatVietnamDateOnly(widget.startsAt)} · ${formatVietnamTimeRange(widget.startsAt, widget.endsAt)}',
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      6,
                      gutter,
                      MediaQuery.paddingOf(context).bottom + 38,
                    ),
                    children: [
                      if (widget.isExpired)
                        const IncidentMicroStrip(
                          icon: Icons.lock_outline_rounded,
                          tone: IncidentMicroTone.amber,
                          text:
                              'Đã hết hạn 48 giờ gửi phản ánh mới cho buổi này. Biểu mẫu đang ở chế độ chỉ đọc.',
                          margin: EdgeInsets.only(bottom: 10),
                        ),

                      // Session snapshot hero card
                      MetaGymHeroGlassCard(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.sessionTitle,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${widget.memberName} · Coach ${widget.coachName} · ${formatVietnamDateOnly(widget.startsAt)}',
                              style: TextStyle(
                                color: palette.textWarmMuted,
                                fontSize: 12,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Step 1: Issue types
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _StepHeader(
                              number: '1',
                              title: 'Vấn đề gặp phải',
                              trailing: 'Chọn ≥1',
                            ),
                            _TwoColChipGrid(
                              options: _issueOptions,
                              isSelected: (code) =>
                                  _selectedIssues.contains(code),
                              enabled: !widget.isExpired && !_submitting,
                              onTap: (code) {
                                setState(() {
                                  if (!_selectedIssues.remove(code)) {
                                    _selectedIssues.add(code);
                                  }
                                  if (code == 'NO_SHOW' &&
                                      _selectedIssues.contains('NO_SHOW')) {
                                    _progression = 'NOT_HAPPENED';
                                  }
                                });
                              },
                            ),
                          ],
                        ),
                      ),

                      // Conditional attendance self-report block
                      if (_showAttendanceBlock)
                        IncidentGraphiteCard(
                          tone: IncidentMicroTone.amber,
                          padding: const EdgeInsets.all(13),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Ghi nhận hiện diện (chờ đủ 15p)',
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const IncidentStatusBadge(
                                    label: 'Bạn tự khai',
                                    tone: IncidentBadgeTone.amber,
                                    compact: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 9),
                              Row(
                                children: [
                                  Expanded(
                                    child: _CompactField(
                                      label: 'Giờ bạn đến',
                                      controller: _myArrivalCtrl,
                                      hint: 'VD: 19:15',
                                      enabled: !widget.isExpired && !_submitting,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _CompactField(
                                      label: 'Giờ bên kia đến',
                                      controller: _otherArrivalCtrl,
                                      hint: _otherUnknown
                                          ? 'Không rõ'
                                          : 'VD: 19:32',
                                      enabled:
                                          !widget.isExpired &&
                                          !_submitting &&
                                          !_otherUnknown,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: widget.isExpired || _submitting
                                    ? null
                                    : () => setState(
                                        () => _otherUnknown = !_otherUnknown,
                                      ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: Checkbox(
                                          value: _otherUnknown,
                                          activeColor: MetaGymTheme.brandOrange,
                                          onChanged:
                                              widget.isExpired || _submitting
                                              ? null
                                              : (v) => setState(
                                                  () =>
                                                      _otherUnknown = v ?? false,
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Chưa có mặt / Không rõ',
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (_isCoach &&
                                  _selectedIssues.contains('NO_SHOW')) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Đề xuất tính 1 lượt vắng mặt · Lượt giữ chờ để Hội viên xác nhận trong 24g.',
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                      // Step 2: Progression
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _StepHeader(
                              number: '2',
                              title: 'Diễn biến buổi tập',
                            ),
                            _TwoColChipGrid(
                              options: SessionIncidentCatalog.progressions,
                              isSelected: (code) => _progression == code,
                              enabled: !widget.isExpired && !_submitting,
                              onTap: (code) =>
                                  setState(() => _progression = code),
                            ),
                          ],
                        ),
                      ),

                      // Step 3: Description
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _StepHeader(
                              number: '3',
                              title: 'Mô tả ngắn gọn',
                              trailing: 'Bắt buộc',
                            ),
                            TextField(
                              key: const Key('report-description-input'),
                              controller: _descCtrl,
                              enabled: !widget.isExpired && !_submitting,
                              minLines: 3,
                              maxLines: 5,
                              maxLength: 2000,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 13.5,
                              ),
                              decoration: _inputDecoration(
                                context,
                                hint:
                                    'VD: 19:20 Coach báo kẹt xe, buổi tập dừng lúc 19:45...',
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              key: const Key('report-time-input'),
                              controller: _timeCtrl,
                              enabled: !widget.isExpired && !_submitting,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 13,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                              decoration: _inputDecoration(
                                context,
                                hint:
                                    'Thời điểm xảy ra (tùy chọn) · VD: 19:20 – 19:45',
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Step 4: Evidence photos
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _StepHeader(
                              number: '4',
                              title: 'Ảnh minh chứng',
                              trailing:
                                  '${_images.length}/$kMaxIncidentEvidenceCount ảnh · tùy chọn',
                            ),
                            SizedBox(
                              height: 46,
                              child: OutlinedButton.icon(
                                key: const Key('report-pick-photo-btn'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.textPrimary,
                                  backgroundColor: palette.metricPanelBg,
                                  side: BorderSide(
                                    color: palette.metricPanelBorder,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                                onPressed: widget.isExpired || _submitting
                                    ? null
                                    : _pickImages,
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  _images.length >= kMaxIncidentEvidenceCount
                                      ? 'Đã đủ tối đa 5 ảnh'
                                      : 'Chọn ảnh (JPEG, PNG, WebP)',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Tối đa 5 ảnh (JPG/PNG/WebP · ≤10 MB) · Không sửa sau khi gửi · Lưu 180 ngày.',
                              style: TextStyle(
                                color: palette.textWarmMuted,
                                fontSize: 11.5,
                                height: 1.35,
                              ),
                            ),
                            if (_images.isNotEmpty) ...[
                              const SizedBox(height: 9),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 3,
                                      crossAxisSpacing: 8,
                                      mainAxisSpacing: 8,
                                    ),
                                itemCount: _images.length,
                                itemBuilder: (context, idx) {
                                  final img = _images[idx];
                                  return _DraftImageThumb(
                                    image: img,
                                    onRemove: _submitting
                                        ? null
                                        : () => setState(
                                            () => _images.removeAt(idx),
                                          ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Step 5: Desired outcome
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _StepHeader(
                              number: '5',
                              title: 'Mong muốn xử lý',
                            ),
                            _TwoColChipGrid(
                              options: SessionIncidentCatalog.desiredOutcomes,
                              isSelected: (code) =>
                                  _selectedOutcomes.contains(code),
                              enabled: !widget.isExpired && !_submitting,
                              onTap: (code) {
                                setState(() {
                                  if (!_selectedOutcomes.remove(code)) {
                                    _selectedOutcomes.add(code);
                                  }
                                });
                              },
                            ),
                          ],
                        ),
                      ),

                      IncidentMicroStrip(
                        icon: Icons.info_outline_rounded,
                        tone: IncidentMicroTone.info,
                        text:
                            '${_isCoach ? 'Hội viên' : 'Coach'} & Admin phụ trách sẽ xem báo cáo này để xử lý.',
                        margin: const EdgeInsets.only(bottom: 12),
                      ),

                      if (_submitError != null)
                        IncidentMicroStrip(
                          key: const Key('report-submit-error-inline'),
                          icon: Icons.error_outline_rounded,
                          tone: IncidentMicroTone.danger,
                          text: _submitError!,
                          margin: const EdgeInsets.only(bottom: 10),
                        ),

                      CoachingPrimaryButton(
                        key: const Key('report-submit-btn'),
                        loading: _submitting,
                        label: _submitError != null
                            ? 'Thử gửi lại'
                            : 'Gửi phản ánh buổi tập',
                        onPressed: widget.isExpired || _submitting
                            ? null
                            : _submit,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String hint,
  }) {
    final palette = MetaGymTheme.paletteOf(context);
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: palette.textSecondary, fontSize: 12.5),
      counterText: '',
      filled: true,
      fillColor: palette.metricPanelBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.metricPanelBorder),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: palette.metricPanelBorder.withValues(alpha: 0.5),
        ),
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

class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.number,
    required this.title,
    this.trailing,
  });

  final String number;
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.chipActiveBg,
              border: Border.all(
                color: MetaGymTheme.brandOrange.withValues(alpha: 0.55),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              number,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                color: palette.textWarmMuted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
        ],
      ),
    );
  }
}

class _TwoColChipGrid extends StatelessWidget {
  const _TwoColChipGrid({
    required this.options,
    required this.isSelected,
    required this.onTap,
    this.enabled = true,
  });

  final List<IncidentOption> options;
  final bool Function(String code) isSelected;
  final ValueChanged<String> onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final rows = (options.length + 1) ~/ 2;

    return Column(
      children: [
        for (var r = 0; r < rows; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < 2; c++) ...[
                  if (c > 0) const SizedBox(width: 8),
                  if (r * 2 + c < options.length)
                    Expanded(
                      child: _chipTile(palette, options[r * 2 + c]),
                    )
                  else
                    const Expanded(child: SizedBox.shrink()),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _chipTile(MetaGymPalette palette, IncidentOption opt) {
    final selected = isSelected(opt.code);
    final bg = selected ? palette.chipActiveBg : palette.metricPanelBg;
    final border = selected
        ? MetaGymTheme.brandOrange
        : palette.metricPanelBorder;
    final fg = selected ? palette.chipActiveText : palette.textWarmMuted;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: Key('chip-${opt.code}'),
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? () => onTap(opt.code) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border, width: selected ? 1.3 : 1),
          ),
          alignment: Alignment.center,
          child: Text(
            opt.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: enabled ? fg : fg.withValues(alpha: 0.5),
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              height: 1.25,
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactField extends StatelessWidget {
  const _CompactField({
    required this.label,
    required this.controller,
    required this.hint,
    required this.enabled,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          enabled: enabled,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 12.5,
            fontFeatures: MetaGymTheme.tabularFigures,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: palette.textSecondary, fontSize: 12),
            filled: true,
            fillColor: palette.metricPanelBg,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: palette.metricPanelBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: palette.metricPanelBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: const BorderSide(
                color: MetaGymTheme.brandOrange,
                width: 1.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DraftImageThumb extends StatelessWidget {
  const _DraftImageThumb({required this.image, this.onRemove});

  final SelectedIncidentImage image;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            Uint8List.fromList(image.bytes),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              color: palette.metricPanelBg,
              alignment: Alignment.center,
              child: Icon(
                Icons.image_outlined,
                size: 22,
                color: palette.textWarmMuted,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              color: const Color(0xB8181412),
              child: Text(
                formatFileSizeVi(image.sizeBytes),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: 3,
              right: 3,
              child: InkWell(
                onTap: onRemove,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xD6181412),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
