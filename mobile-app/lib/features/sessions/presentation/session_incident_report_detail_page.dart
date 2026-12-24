import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_models.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_repository.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/incident_micro_strip.dart';
import 'package:meta_gym_app/features/sessions/presentation/widgets/session_status_trio.dart';

/// Màn hình chuyên biệt **Chi tiết báo cáo sự cố** (bản gốc bất biến từ người báo cáo:
/// Hội viên hoặc Coach), mở từ thẻ "Tóm tắt lỗi đã báo cáo" trên `SessionIncidentDetailPage`.
/// Đồng bộ `MetaGymBackground` + Warm Smoked Liquid Glass (Dark) / Daylight Studio (Light).
class SessionIncidentReportDetailPage extends StatefulWidget {
  const SessionIncidentReportDetailPage({
    required this.detail,
    required this.viewerIsCoach,
    this.repository,
    super.key,
  });

  final SessionIncidentDetail detail;
  final bool viewerIsCoach;
  final SessionIncidentRepository? repository;

  @override
  State<SessionIncidentReportDetailPage> createState() =>
      _SessionIncidentReportDetailPageState();
}

class _SessionIncidentReportDetailPageState
    extends State<SessionIncidentReportDetailPage> {
  final Map<String, Uri> _evidenceUrls = {};
  final Set<String> _expiredEvidenceIds = {};
  SessionIncidentRepository? _repo;
  bool _initialized = false;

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

  Future<void> _fetchEvidenceUrl(IncidentEvidence ev) async {
    final repo = _repo;
    if (repo == null || ev.isPurged) return;
    try {
      final uri = await repo.getEvidenceAccessUrl(widget.detail.id, ev.id);
      if (!mounted) return;
      setState(() {
        _evidenceUrls[ev.id] = uri;
        _expiredEvidenceIds.remove(ev.id);
      });
      showCoachingSnackBar(context, 'Đã cấp liên kết bảo mật 15 phút.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _expiredEvidenceIds.add(ev.id));
      showCoachingError(context, 'Không cấp được liên kết bảo mật. Thử lại.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final palette = MetaGymTheme.paletteOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final reporterRoleLabel = detail.isReporterCoach ? 'Coach' : 'Hội viên';
    final isSelfReportByViewer =
        (widget.viewerIsCoach && detail.isReporterCoach) ||
        (!widget.viewerIsCoach && !detail.isReporterCoach);
    final sr = detail.selfReport;
    final selfHeading = detail.isReporterCoach
        ? (isSelfReportByViewer
              ? 'Thông tin bạn cung cấp'
              : 'Thông tin do Coach cung cấp')
        : (isSelfReportByViewer
              ? 'Thông tin bạn cung cấp'
              : 'Thông tin do Hội viên cung cấp');
    final allPurged =
        detail.evidencePurgedAt != null ||
        (detail.evidence.isNotEmpty && detail.evidence.every((e) => e.isPurged));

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
                  title: 'Chi tiết báo cáo',
                  subtitle:
                      '${detail.caseCode} · ${formatVietnamDateOnly(detail.startsAt)}',
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      6,
                      gutter,
                      MediaQuery.paddingOf(context).bottom + 40,
                    ),
                    children: [
                      // Reporter Hero Card
                      MetaGymHeroGlassCard(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                CoachingAvatar(
                                  fullName: detail.reporterName,
                                  size: 44,
                                  round: true,
                                  paletteIndex: detail.isReporterCoach ? 0 : 1,
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$reporterRoleLabel ${detail.reporterName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Gửi lúc ${formatVietnamDateTime(detail.createdAt)}',
                                        style: TextStyle(
                                          color: palette.textWarmMuted,
                                          fontSize: 12,
                                          fontFeatures:
                                              MetaGymTheme.tabularFigures,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const IncidentStatusBadge(
                                  label: 'Không sửa',
                                  tone: IncidentBadgeTone.neutral,
                                  compact: true,
                                ),
                              ],
                            ),
                            if (detail.startsAt != null) ...[
                              const SizedBox(height: 11),
                              MetaGymMetricPanel(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                child: Text(
                                  '${detail.sessionTitle} · ${formatVietnamDateOnly(detail.startsAt)} (${formatVietnamTimeRange(detail.startsAt, detail.endsAt)})',
                                  style: TextStyle(
                                    color: palette.textWarmMuted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: MetaGymTheme.tabularFigures,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Reported Issues & Progression
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Vấn đề & Diễn biến',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 7,
                              runSpacing: 6,
                              children: [
                                for (final issue in detail.issueTypes)
                                  IncidentStatusBadge(
                                    label:
                                        SessionIncidentCatalog.labelForIssueCode(
                                          issue,
                                        ),
                                    tone: IncidentBadgeTone.coral,
                                    compact: true,
                                  ),
                                if (detail.progression.isNotEmpty)
                                  IncidentStatusBadge(
                                    label:
                                        SessionIncidentCatalog.labelForProgression(
                                          detail.progression,
                                        ),
                                    tone: IncidentBadgeTone.info,
                                    compact: true,
                                  ),
                              ],
                            ),
                            if (detail.incidentTimeText != null &&
                                detail.incidentTimeText!.isNotEmpty) ...[
                              const SizedBox(height: 9),
                              Text(
                                'Thời điểm xảy ra: ${detail.incidentTimeText}',
                                style: TextStyle(
                                  color: palette.textWarmMuted,
                                  fontSize: 12,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Full Description
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Nội dung mô tả đầy đủ',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              detail.description.isEmpty
                                  ? 'Không có mô tả chi tiết.'
                                  : detail.description,
                              style: TextStyle(
                                color: palette.textWarmMuted,
                                fontSize: 13.5,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Attendance Self-Report
                      if (sr != null)
                        IncidentGraphiteCard(
                          tone: IncidentMicroTone.amber,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      selfHeading,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const IncidentStatusBadge(
                                    label: 'Thông tin tự khai',
                                    tone: IncidentBadgeTone.amber,
                                    compact: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _DetailKeyValue(
                                label: detail.isReporterCoach
                                    ? 'Giờ Coach đến'
                                    : 'Giờ Hội viên đến',
                                value: sr.myArrival?.isNotEmpty == true
                                    ? sr.myArrival!
                                    : 'Không ghi rõ',
                              ),
                              const SizedBox(height: 4),
                              _DetailKeyValue(
                                label: detail.isReporterCoach
                                    ? 'Hội viên'
                                    : 'Coach',
                                value: sr.otherUnknown
                                    ? 'Chưa có mặt / Không rõ'
                                    : (sr.otherArrival?.isNotEmpty == true
                                          ? sr.otherArrival!
                                          : 'Không ghi rõ'),
                              ),
                              if (sr.waitedOver15) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Người báo cáo khai đã chờ tối thiểu 15 phút.',
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                      // Desired Outcomes
                      if (detail.desiredOutcomes.isNotEmpty)
                        IncidentGraphiteCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Mong muốn xử lý',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 7,
                                runSpacing: 6,
                                children: [
                                  for (final o in detail.desiredOutcomes)
                                    IncidentStatusBadge(
                                      label:
                                          SessionIncidentCatalog.labelForOutcome(
                                            o,
                                          ),
                                      tone: IncidentBadgeTone.neutral,
                                      compact: true,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),

                      // Full Evidence Gallery
                      IncidentGraphiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ảnh minh chứng (${detail.evidence.length} ảnh · tối đa 5/người)',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (detail.evidence.isEmpty)
                              Text(
                                'Chưa có ảnh bằng chứng đính kèm. Không bắt buộc chụp ảnh mới được phản ánh.',
                                style: TextStyle(
                                  color: palette.textWarmMuted,
                                  fontSize: 12.5,
                                ),
                              )
                            else ...[
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 3,
                                      crossAxisSpacing: 8,
                                      mainAxisSpacing: 8,
                                    ),
                                itemCount: detail.evidence.length,
                                itemBuilder: (context, i) {
                                  final ev = detail.evidence[i];
                                  final expired = _expiredEvidenceIds.contains(
                                    ev.id,
                                  );
                                  final uri = _evidenceUrls[ev.id];
                                  if (ev.isPurged) {
                                    return Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: palette.metricPanelBg,
                                        borderRadius: BorderRadius.circular(11),
                                        border: Border.all(
                                          color: palette.metricPanelBorder,
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.schedule_rounded,
                                            size: 18,
                                            color: palette.textWarmMuted,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Bằng chứng đã hết thời hạn lưu',
                                            textAlign: TextAlign.center,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.textWarmMuted,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(11),
                                    onTap: () => _fetchEvidenceUrl(ev),
                                    child: Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: palette.metricPanelBg,
                                        borderRadius: BorderRadius.circular(11),
                                        border: Border.all(
                                          color: expired
                                              ? const Color(0xFFF39C12)
                                              : uri != null
                                              ? const Color(0xFF2ECC71)
                                              : palette.metricPanelBorder,
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            expired
                                                ? Icons.lock_clock_rounded
                                                : uri != null
                                                ? Icons.verified_outlined
                                                : Icons.image_outlined,
                                            size: 20,
                                            color: expired
                                                ? const Color(0xFFF39C12)
                                                : uri != null
                                                ? const Color(0xFF2ECC71)
                                                : palette.textPrimary,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            expired
                                                ? 'Cấp lại link'
                                                : ev.fileName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.textPrimary,
                                              fontSize: 11,
                                            ),
                                          ),
                                          Text(
                                            formatFileSizeVi(ev.fileSizeBytes),
                                            style: TextStyle(
                                              color: palette.textWarmMuted,
                                              fontSize: 10.5,
                                              fontFeatures:
                                                  MetaGymTheme.tabularFigures,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 7),
                              Text(
                                allPurged
                                    ? 'Ảnh đã xóa sau 180 ngày. Hồ sơ và kết luận giữ nguyên.'
                                    : 'Chạm ảnh để cấp link bảo mật 15 phút · Đã xóa vị trí · Chỉ 2 bên & Admin xem.',
                                style: TextStyle(
                                  color: palette.textWarmMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const IncidentMicroStrip(
                        icon: Icons.lock_outline_rounded,
                        tone: IncidentMicroTone.info,
                        text:
                            'Báo cáo gốc được khóa chống sửa sau khi gửi để đảm bảo tính minh bạch. Nếu cần thêm thông tin, dùng mục Bổ sung ở màn hồ sơ.',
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
}

class _DetailKeyValue extends StatelessWidget {
  const _DetailKeyValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: palette.textWarmMuted, fontSize: 12.5),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            fontFeatures: MetaGymTheme.tabularFigures,
          ),
        ),
      ],
    );
  }
}
