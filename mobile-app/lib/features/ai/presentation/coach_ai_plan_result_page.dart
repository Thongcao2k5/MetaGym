import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/ai/data/coach_ai_workspace_api.dart';
import 'package:meta_gym_app/features/ai/domain/ai_source_uri.dart';
import 'package:meta_gym_app/features/ai/presentation/widgets/ai_formatted_content.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';
import 'package:meta_gym_app/features/training/presentation/training_plan_content.dart';
import 'package:meta_gym_app/features/training/presentation/widgets/weekly_plan_widgets.dart';

class CoachAiPlanResultPage extends StatefulWidget {
  const CoachAiPlanResultPage({
    required this.client,
    required this.resultId,
    this.onTitleSaved,
    this.onDraftUpdated,
    super.key,
  });

  final ApiClient client;
  final String resultId;
  final ValueChanged<String>? onTitleSaved;
  final void Function(String title, String status)? onDraftUpdated;

  @override
  State<CoachAiPlanResultPage> createState() => _CoachAiPlanResultPageState();
}

class _CoachAiPlanResultPageState extends State<CoachAiPlanResultPage> {
  final _notice = NoticeAnchor();
  Map<String, dynamic>? _data;
  bool _loading = true, _busy = false, _justSavedDraft = false;
  String? _error;
  String? _publishIdempotencyKey;
  String? _publishKeyToken;

  CoachAiWorkspaceApi get _api => CoachAiWorkspaceApi(widget.client);
  WeeklyPlanApi get _weeklyApi => WeeklyPlanApi(widget.client);

  String get _cacheUserId =>
      optionalProvider<SessionController>(context)?.user?.id ?? 'anonymous';

  String get _normalizedStatus =>
      (_data?['status'] as String? ?? 'OPEN').toUpperCase();
  bool get _isLegacyReadOnly => _data?['legacyReadOnly'] == true;
  bool get _isSent =>
      _normalizedStatus == 'PUBLISHED' || _normalizedStatus == 'SENT';
  bool get _isSuperseded => _normalizedStatus == 'SUPERSEDED';
  bool get _isProposal => _normalizedStatus == 'PROPOSED';
  bool get _canEditOrPublish =>
      !_isProposal && !_isLegacyReadOnly && !_isSent && !_isSuperseded;
  String? get _weekStart {
    final raw = (_data?['weekStart'] as String? ?? '').trim();
    return raw.isEmpty ? null : raw;
  }

  String get _draftId => (_data?['draftId'] ?? widget.resultId) as String;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await _api.get(widget.resultId);
      if (mounted) {
        final nextStatus = (data['status'] as String? ?? 'OPEN').toUpperCase();
        setState(() {
          _data = data;
          _error = null;
          if (nextStatus != 'OPEN' && nextStatus != 'DRAFT') {
            _justSavedDraft = false;
          }
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được giáo án.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  TrainingPlan _plan() {
    final data = Map<String, dynamic>.from(_data!['payload'] as Map);
    final rawDays = (data['days'] as List? ?? const []);
    return TrainingPlan.fromJson({
      ...data,
      'id': _draftId,
      if (_weekStart != null) 'weekStart': _weekStart,
      'status': _isSent ? 'ACTIVE' : 'DRAFT',
      'version': _data!['revision'] ?? 1,
      'days': rawDays.map((raw) {
        final day = Map<String, dynamic>.from(raw as Map);
        return {
          ...day,
          'exercises': (day['exercises'] as List? ?? const [])
              .map(
                (e) => {
                  ...Map<String, dynamic>.from(e as Map),
                  'exerciseName': e['exerciseName'] ?? 'Bài tập trong danh mục',
                },
              )
              .toList(),
        };
      }).toList(),
    });
  }

  void _notifyParentDraftState() {
    final data = _data;
    if (data == null) return;
    final payload = data['payload'];
    final title =
        (payload is Map ? payload['title'] as String? : null) ??
        data['title'] as String? ??
        '';
    final status = (data['status'] as String? ?? 'OPEN').toUpperCase();
    if (title.isNotEmpty) {
      widget.onTitleSaved?.call(title);
      widget.onDraftUpdated?.call(title, status);
    }
  }

  void _invalidateWeeklyCache() {
    final data = _data;
    final memberId = data?['memberId'] as String?;
    if (data == null || memberId == null) return;
    WeeklyPlanCache.instance.invalidateMemberKind(
      userId: _cacheUserId,
      memberId: memberId,
      kind: data['kind'] == 'TRAINING'
          ? WeeklyPlanKind.training
          : WeeklyPlanKind.nutrition,
    );
  }

  Future<void> _saveProposal() async {
    _notice.clear();
    if (_busy || !_isProposal) return;
    final data = _data!;
    final replace = data['hasExistingDraft'] == true;
    if (replace) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('Thay thế bản nháp?'),
          content: Text(
            '${data["memberName"]} · ${WeeklyPlanDates.formatRangeVi(_weekStart!)}\n\n'
            '“${data["payload"]["title"]}” sẽ thay bản nháp ${data["kind"] == "TRAINING" ? "tập luyện" : "dinh dưỡng"} của tuần này. Giáo án đã gửi vẫn giữ nguyên.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Thay thế'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    setState(() => _busy = true);
    try {
      final saved = await _api.act(
        widget.resultId,
        'save-draft',
        data['revision'] as int,
        replaceExisting: replace,
      );
      if (!mounted) return;
      setState(() {
        _data = saved;
        _justSavedDraft = true;
      });
      _invalidateWeeklyCache();
      _notifyParentDraftState();
    } catch (e) {
      if (mounted) {
        _notice.show(
          e is ApiException
              ? e.message
              : 'Chưa lưu được bản nháp. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit() async {
    if (_busy || !_canEditOrPublish) return;
    final data = _data!;
    final memberId = data['memberId'] as String;
    final memberName = data['memberName'] as String?;
    final weekStart = _weekStart;
    final revision = (data['revision'] as num?)?.toInt() ?? 1;

    Future<void> saveLegacy(Map<String, Object?> payload) async {
      final updated = await _api.act(
        widget.resultId,
        'edits',
        revision,
        payload: payload,
      );
      if (mounted) {
        setState(() => _data = updated);
        _notifyParentDraftState();
      }
    }

    if (data['kind'] == 'TRAINING') {
      await MetaGymNavigation.pushOnce<String>(
        context,
        MetaGymPageRoute<String>(
          builder: (_) => CoachPlanFormPage(
            memberId: memberId,
            memberName: memberName,
            service: CoachTrainingApi(widget.client),
            plan: _plan(),
            aiDraft: true,
            draftSummary: data['summary'] as String?,
            weekStart: weekStart,
            draftId: weekStart != null ? _draftId : null,
            draftRevision: weekStart != null ? revision : null,
            baselinePublishedId: data['publishedId'] as String?,
            weeklyPlanApi: weekStart != null ? _weeklyApi : null,
            onSavePayload: weekStart == null ? saveLegacy : null,
            titleOverride: weekStart != null
                ? 'Chỉnh bản nháp tuần • Chưa gửi'
                : 'Chỉnh giáo án • Chưa gửi',
            saveButtonLabel: weekStart != null ? null : 'Lưu thay đổi',
          ),
        ),
      );
    } else {
      await MetaGymNavigation.pushOnce<void>(
        context,
        MetaGymPageRoute<void>(
          builder: (_) => MealPlansPage(
            memberId: memberId,
            memberName: memberName,
            editable: true,
            apiClient: widget.client,
            initialWeekStart:
                weekStart ?? WeeklyPlanDates.resolveCurrentWeekStart(),
            initialDraftId: _draftId,
            onDraftSaved: (draft) {
              widget.onTitleSaved?.call(draft.title);
              widget.onDraftUpdated?.call(draft.title, draft.status.wire);
            },
          ),
        ),
      );
    }
    if (!mounted) return;
    _invalidateWeeklyCache();
    await _load();
    if (mounted) _notifyParentDraftState();
  }

  Future<void> _send() async {
    if (_busy || _data == null || !_canEditOrPublish) return;
    final weekStart = _weekStart;
    final revision = (_data!['revision'] as num?)?.toInt() ?? 1;

    if (weekStart != null) {
      WeeklyPlanPreview? preview;
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        preview = await _weeklyApi.previewDraft(_draftId);
      } on ApiException catch (e) {
        if (mounted) setState(() => _error = e.message);
      } catch (_) {
        if (mounted) {
          setState(() => _error = 'Chưa tải được xem trước giáo án.');
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      if (!mounted || preview == null) return;

      final confirmed = await showWeeklyPlanPreviewSheet(
        context,
        preview: preview,
      );
      if (confirmed != true || !mounted) return;

      final token = '$_draftId:$revision';
      if (_publishKeyToken != token || _publishIdempotencyKey == null) {
        _publishKeyToken = token;
        _publishIdempotencyKey =
            'ai-pub-$_draftId-r$revision-${DateTime.now().microsecondsSinceEpoch}';
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await _weeklyApi.publishDraft(
          draftId: _draftId,
          expectedRevision: revision,
          idempotencyKey: _publishIdempotencyKey!,
        );
        _publishKeyToken = null;
        _publishIdempotencyKey = null;
        _invalidateWeeklyCache();
        if (!mounted) return;
        await _load();
        if (mounted) {
          _notifyParentDraftState();
        }
      } on ApiException catch (e) {
        if (e.statusCode == 409) {
          _publishKeyToken = null;
          _publishIdempotencyKey = null;
        }
        if (mounted) setState(() => _error = e.message);
      } catch (_) {
        if (mounted) {
          setState(() => _error = 'Chưa gửi được giáo án. Hãy thử lại.');
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }

    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final training = _data!['kind'] == 'TRAINING';
    final planTitle = (_data!['payload'] as Map)['title'] as String? ?? '';
    final memberName = _data!['memberName'] as String? ?? 'học viên đã chọn';
    final accent = training
        ? (isLight ? colors.primaryText : MetaGymTheme.primary)
        : colors.success;

    final confirmed = await MetaGymNavigation.showDialogOnce<bool>(
      context: context,
      barrierColor: colors.scrim,
      builder: (dialog) => AlertDialog(
        backgroundColor: isLight ? colors.surface : colors.overlayGlass,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
          side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
        ),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusSm),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              alignment: Alignment.center,
              child: Icon(
                training
                    ? Icons.fitness_center_rounded
                    : Icons.restaurant_menu_rounded,
                size: 18,
                color: accent,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Gửi giáo án cho học viên?',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.metricPanelBg,
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                border: Border.all(color: colors.metricPanelBorder),
              ),
              child: Row(
                children: [
                  CoachingAvatar(fullName: memberName, size: 32, round: true),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          memberName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          training ? 'Giáo án tập luyện' : 'Giáo án dinh dưỡng',
                          style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Gửi ${training ? 'giáo án tập luyện' : 'giáo án dinh dưỡng'} “$planTitle” cho $memberName. Phiên bản đã gửi trước đó sẽ chuyển vào lịch sử.',
              style: TextStyle(
                color: colors.textWarmMuted,
                fontSize: 14,
                height: 1.45,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Xem lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: MetaGymTheme.brandOrangeAccessible,
              foregroundColor: MetaGymTheme.onPrimary,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              ),
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Gửi cho học viên'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await _api.act(widget.resultId, 'send', revision);
      if (mounted) {
        setState(() => _data = data);
        _notifyParentDraftState();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa gửi được giáo án. Hãy thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors, {
    required bool training,
    required double gutter,
  }) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 6),
      child: Row(
        children: [
          if (canPop) ...[
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonBack,
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Quay lại',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              training ? 'Giáo án tập luyện AI' : 'Giáo án dinh dưỡng AI',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          MetaGymCircleIconButton(
            svgAsset: MetaGymIcons.commonRefresh,
            icon: Icons.refresh_rounded,
            tooltip: 'Tải lại',
            onTap: _busy || _loading ? null : _load,
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSummary(
    MetaGymColors colors,
    Map<String, dynamic> data, {
    required bool training,
  }) {
    final payload = Map<String, dynamic>.from(data['payload'] as Map);
    final memberName = data['memberName'] as String? ?? 'Học viên';
    final status = (data['status'] as String? ?? 'OPEN').toUpperCase();
    final weekStart = (data['weekStart'] as String? ?? '').trim();
    final supersededBy = data['supersededByDraftId'] as String?;
    final revision = (data['revision'] as num?)?.toInt();
    final title = payload['title'] as String? ?? '';
    final goal = (payload['goal'] as String? ?? '').trim();

    final (statusLabel, statusTone, statusIcon) = switch (status) {
      'PUBLISHED' || 'SENT' => (
        'Đã gửi cho học viên',
        CoachingPillTone.green,
        Icons.check_circle_outline_rounded,
      ),
      'PROPOSED' => (
        'Đề xuất AI • Chưa lưu',
        CoachingPillTone.neutral,
        Icons.auto_awesome,
      ),
      'EDITING' => (
        'Đã chỉnh • Chưa lưu',
        CoachingPillTone.amber,
        Icons.edit_outlined,
      ),
      'SUPERSEDED' => (
        'Bản nháp cũ • Đã thay thế',
        CoachingPillTone.neutral,
        Icons.history_rounded,
      ),
      _ => (
        'Đã lưu nháp · Chưa gửi học viên',
        CoachingPillTone.amber,
        Icons.check_circle_outline_rounded,
      ),
    };

    return MetaGymHeroGlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CoachingAvatar(fullName: memberName, size: 28, round: true),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      memberName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textWarmMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              Semantics(
                liveRegion: _justSavedDraft,
                child: KeyedSubtree(
                  key: const Key('coach-ai-draft-status-pill'),
                  child: CoachingPill(
                    label: statusLabel,
                    tone: statusTone,
                    icon: statusIcon,
                  ),
                ),
              ),
              if (weekStart.isNotEmpty)
                CoachingPill(
                  label: 'Tuần ${WeeklyPlanDates.formatRangeVi(weekStart)}',
                  tone: CoachingPillTone.info,
                  icon: Icons.date_range_rounded,
                ),
              if (!_isProposal && revision != null)
                CoachingPill(
                  label: 'Rev $revision',
                  tone: CoachingPillTone.neutral,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          if (_isProposal)
            if (WeeklyPlanDates.pastDaysNotice(weekStart)
                case final notice?) ...[
              const SizedBox(height: 8),
              Text(notice, style: TextStyle(color: colors.textSecondary)),
            ],
          if (training && goal.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              goal,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          if (status == 'SUPERSEDED' &&
              supersededBy != null &&
              supersededBy.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('coach-ai-open-newer-draft'),
              onPressed: () {
                MetaGymNavigation.pushOnce<void>(
                  context,
                  MetaGymPageRoute<void>(
                    builder: (_) => CoachAiPlanResultPage(
                      client: widget.client,
                      resultId: supersededBy,
                      onTitleSaved: widget.onTitleSaved,
                      onDraftUpdated: widget.onDraftUpdated,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Mở bản nháp mới nhất'),
            ),
          ],
        ],
      ),
    );
  }

  List<({Uri uri, String title, String? publishedAt})> _normalizeCitedSources(
    List<Map<String, dynamic>> rawSources,
  ) {
    final seen = <String>{};
    final normalized = <({Uri uri, String title, String? publishedAt})>[];
    for (final src in rawSources) {
      final rawUrl = (src['url'] as String? ?? '').trim();
      final uri = safeAiSourceUri(rawUrl);
      if (uri == null) continue;
      final key = uri.toString();
      if (!seen.add(key)) continue;
      final rawTitle = (src['title'] as String? ?? '').trim();
      final rawDate = (src['publishedAt'] as String? ?? '').trim();
      normalized.add((
        uri: uri,
        title: rawTitle.isNotEmpty ? rawTitle : key,
        publishedAt: rawDate.isNotEmpty ? rawDate : null,
      ));
    }
    return normalized;
  }

  String _stripLegacySummarySourceFooter(
    String summary,
    bool hasStructuredSources,
  ) {
    if (!hasStructuredSources) return summary;
    return summary
        .replaceFirst(
          RegExp(r'\n{1,2}Nguồn web \(tra cứu [^)\n]*\):[\s\S]*$'),
          '',
        )
        .trimRight();
  }

  Future<void> _openSourceUrl(BuildContext context, Uri uri) async {
    _notice.clear();
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Keep UI stable if launching external browser fails.
    }
    if (context.mounted) {
      _notice.show('Không mở được nguồn tham khảo.');
    }
  }

  Widget _buildExplanationCard(
    BuildContext context,
    MetaGymColors colors,
    String summary, {
    List<Map<String, dynamic>> sources = const [],
  }) {
    final citedSources = _normalizeCitedSources(sources);
    final cleanSummary = _stripLegacySummarySourceFooter(
      summary,
      citedSources.isNotEmpty,
    );
    final allowedUrls = citedSources.map((s) => s.uri.toString()).toSet();

    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(top: 10),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          iconColor: colors.primaryText,
          collapsedIconColor: colors.textSecondary,
          leading: Icon(
            Icons.auto_awesome_outlined,
            size: 20,
            color: colors.info,
          ),
          title: Text(
            'Giải thích AI và nguồn tham khảo',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          children: [
            if (cleanSummary.trim().isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.metricPanelBg,
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                  border: Border.all(color: colors.metricPanelBorder),
                ),
                child: AiFormattedContent(
                  text: cleanSummary,
                  notice: _notice,
                  textColor: colors.textPrimary,
                  allowedSourceUrls: allowedUrls,
                ),
              ),
            if (citedSources.isNotEmpty) ...[
              if (cleanSummary.trim().isNotEmpty) const SizedBox(height: 10),
              Column(
                key: const Key('coach-plan-cited-sources'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nguồn tham khảo đã dẫn',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < citedSources.length; i++)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _openSourceUrl(context, citedSources[i].uri),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.link_rounded,
                                size: 16,
                                color: MetaGymTheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${i + 1}. ${citedSources[i].title}${citedSources[i].publishedAt != null ? ' — ${citedSources[i].publishedAt}' : ''}',
                                  style: const TextStyle(
                                    color: MetaGymTheme.primary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.open_in_new_rounded,
                                size: 14,
                                color: colors.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    MetaGymColors colors,
    Map<String, dynamic> data, {
    required double gutter,
  }) {
    if (_isProposal) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 12),
          child: SizedBox(
            width: double.infinity,
            child: CoachingPrimaryButton(
              key: const Key('coach-ai-save-proposal'),
              label: _busy ? 'Đang lưu…' : 'Lưu vào bản nháp',
              onPressed: _busy ? null : _saveProposal,
            ),
          ),
        ),
      );
    }
    if (!_canEditOrPublish) return const SizedBox.shrink();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.canvas.withValues(alpha: 0.0),
            colors.canvas.withValues(alpha: 0.90),
            colors.canvas,
          ],
          stops: const [0.0, 0.30, 1.0],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final editButton = OutlinedButton(
                key: const Key('coach-ai-edit-draft'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  backgroundColor: colors.metricPanelBg,
                  side: BorderSide(color: colors.metricPanelBorder),
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      MetaGymTheme.radiusInput,
                    ),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: MetaGymTheme.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: _busy ? null : _edit,
                child: const Text(
                  'Chỉnh sửa',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              );
              final sendButton = FilledButton(
                key: const Key('coach-ai-review-send'),
                style: FilledButton.styleFrom(
                  backgroundColor: MetaGymTheme.brandOrangeAccessible,
                  foregroundColor: MetaGymTheme.onPrimary,
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      MetaGymTheme.radiusInput,
                    ),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: MetaGymTheme.fontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: _busy ? null : _send,
                child: Text(
                  _busy ? 'Đang xử lý…' : 'Xem trước & gửi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              );
              if (constraints.maxWidth < 300) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [editButton, const SizedBox(height: 8), sendButton],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 2, child: editButton),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: sendButton),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final data = _data;
    final training = data?['kind'] == 'TRAINING';
    final showBottomBar = data != null && (_canEditOrPublish || _isProposal);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final media = MediaQuery.paddingOf(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: colors.canvas,
        // Keep the background behind the actions, but reserve their height for inline feedback.
        extendBody: true,
        bottomNavigationBar: showBottomBar
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _notice.slot(),
                  _buildBottomBar(colors, data, gutter: gutter),
                ],
              )
            : null,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const MetaGymBackground(),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _buildHeader(
                    context,
                    colors,
                    training: training,
                    gutter: gutter,
                  ),
                  if (!showBottomBar) _notice.slot(),
                  Expanded(
                    child: _loading && data == null
                        ? ListView(
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              4,
                              gutter,
                              media.bottom + 36,
                            ),
                            children: const [MetaGymCalendarPageSkeleton()],
                          )
                        : data == null
                        ? Center(
                            child: Padding(
                              padding: EdgeInsets.all(gutter),
                              child: MetaGymGlassCard(
                                solid: false,
                                padding: const EdgeInsets.all(22),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MetaGymIcon(
                                      MetaGymIcons.stateError,
                                      size: 32,
                                      color: colors.error,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      _error ?? 'Không có giáo án',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    CoachingSecondaryButton(
                                      label: 'Thử lại',
                                      onPressed: _load,
                                      expand: true,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : ListView(
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              4,
                              gutter,
                              showBottomBar
                                  ? 104 + media.bottom
                                  : media.bottom + 24,
                            ),
                            children: [
                              if (_loading)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: LinearProgressIndicator(
                                    minHeight: 2,
                                    color: MetaGymTheme.primary,
                                    backgroundColor: colors.metricPanelBg,
                                  ),
                                ),
                              if (_error != null) ...[
                                CoachingErrorBanner(message: _error!),
                                CoachingSecondaryButton(
                                  label: 'Tải lại',
                                  onPressed: _busy ? null : _load,
                                  expand: true,
                                ),
                                const SizedBox(height: 10),
                              ],
                              _buildHeroSummary(
                                colors,
                                data,
                                training: training,
                              ),
                              if (training)
                                TrainingPlanContent(
                                  plan: _plan(),
                                  memberName: data['memberName'] as String?,
                                  showMeals: false,
                                )
                              else
                                CoachAiNutritionContent(
                                  weekStart: _weekStart,
                                  payload: Map<String, dynamic>.from(
                                    data['payload'] as Map,
                                  ),
                                ),
                              if ((data['summary'] as String? ?? '')
                                      .trim()
                                      .isNotEmpty ||
                                  (data['sources'] as List? ?? const [])
                                      .isNotEmpty)
                                _buildExplanationCard(
                                  context,
                                  colors,
                                  data['summary'] as String? ?? '',
                                  sources:
                                      (data['sources'] as List? ?? const [])
                                          .whereType<Map>()
                                          .map(
                                            (s) => Map<String, dynamic>.from(s),
                                          )
                                          .toList(),
                                ),
                              if (_isSent)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 15,
                                        color: colors.success,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Đã gửi · Quay lại hội thoại nếu muốn AI điều chỉnh.',
                                          style: TextStyle(
                                            color: colors.textSecondary,
                                            fontSize: 12,
                                            height: 1.35,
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
          ],
        ),
      ),
    );
  }
}

class CoachAiNutritionContent extends StatefulWidget {
  const CoachAiNutritionContent({
    required this.payload,
    this.weekStart,
    super.key,
  });

  final Map<String, dynamic> payload;
  final String? weekStart;

  @override
  State<CoachAiNutritionContent> createState() =>
      _CoachAiNutritionContentState();
}

class _CoachAiNutritionContentState extends State<CoachAiNutritionContent> {
  static const _mealOrder = ['BREAKFAST', 'LUNCH', 'DINNER', 'SNACK'];
  static const _meals = {
    'BREAKFAST': 'Bữa sáng',
    'LUNCH': 'Bữa trưa',
    'DINNER': 'Bữa tối',
    'SNACK': 'Bữa phụ',
  };
  static const _mealShortLabels = {
    'BREAKFAST': 'Sáng',
    'LUNCH': 'Trưa',
    'DINNER': 'Tối',
    'SNACK': 'Phụ',
  };
  static const _dayFullLabels = {
    1: 'Thứ 2',
    2: 'Thứ 3',
    3: 'Thứ 4',
    4: 'Thứ 5',
    5: 'Thứ 6',
    6: 'Thứ 7',
    7: 'Chủ nhật',
  };

  late DateTime _selectedDate;
  MetaGymCalendarMode _calendarMode = MetaGymCalendarMode.week;
  late String _selectedMeal;

  int get _day => _selectedDate.weekday;

  DateTime _proposalMonday(CoachAiNutritionContent content) {
    final date =
        WeeklyPlanDates.parseIsoDate(
          content.weekStart ?? content.payload['weekStart'] as String?,
        ) ??
        WeeklyPlanDates.vietnamToday();
    return metaGymDateOnly(date.subtract(Duration(days: date.weekday - 1)));
  }

  @override
  void initState() {
    super.initState();
    _selectedDate = _proposalMonday(widget);
    _selectedMeal = _firstMealWithItems(_day);
  }

  @override
  void didUpdateWidget(covariant CoachAiNutritionContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_proposalMonday(oldWidget) != _proposalMonday(widget)) {
      _selectedDate = _proposalMonday(widget);
      _selectedMeal = _firstMealWithItems(_day);
    }
    if (!identical(oldWidget.payload, widget.payload)) {
      final items = _allItems;
      final currentHasItems = items.any(
        (i) => i['day'] == _day && i['meal'] == _selectedMeal,
      );
      if (!currentHasItems) {
        _selectedMeal = _firstMealWithItems(_day);
      }
    }
  }

  List<Map> get _allItems =>
      (widget.payload['items'] as List? ?? const []).cast<Map>();

  String _firstMealWithItems(int day) {
    final dayItems = _allItems.where((i) => i['day'] == day).toList();
    for (final key in _mealOrder) {
      if (dayItems.any((i) => i['meal'] == key)) return key;
    }
    return 'BREAKFAST';
  }

  String _mealAsset(String key) => switch (key) {
    'BREAKFAST' => MetaGymIcons.mealBreakfast,
    'LUNCH' => MetaGymIcons.mealLunch,
    'DINNER' => MetaGymIcons.mealDinner,
    _ => MetaGymIcons.mealSnack,
  };

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final items = _allItems;
    final selected = items.where((i) => i['day'] == _day).toList();
    final activeDays = {for (final item in items) item['day'] as int?}
        .whereType<int>()
        .toSet();
    final known =
        selected.isNotEmpty && selected.every((i) => i['kcalPer100g'] is num);
    final kcal = selected.fold<double>(
      0,
      (total, i) =>
          total +
          (i['grams'] as num).toDouble() *
              (i['kcalPer100g'] as num? ?? 0) /
              100,
    );
    final allKnown =
        items.isNotEmpty && items.every((i) => i['kcalPer100g'] is num);
    final totalAllKcal = items.fold<double>(
      0,
      (total, i) =>
          total +
          (i['grams'] as num).toDouble() *
              (i['kcalPer100g'] as num? ?? 0) /
              100,
    );
    final notes = (widget.payload['notes'] as String? ?? '').trim();
    final mentionsAllergy = notes.toLowerCase().contains('dị ứng');
    final dayLabel = _dayFullLabels[_day] ?? 'Thứ ${_day + 1}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetaGymScheduleCalendar(
          selectedDate: _selectedDate,
          mode: _calendarMode,
          onSelectDate: (date) => setState(() {
            _selectedDate = metaGymDateOnly(date);
            _selectedMeal = _firstMealWithItems(_day);
          }),
          onModeChanged: (mode) => setState(() => _calendarMode = mode),
          badgeCountForDay: (day) => {
            for (final item in items)
              if (item['day'] == day.weekday) item['meal'],
          }.length.clamp(0, 3),
          badgeColorForDay: (_) => colors.success,
          stats: [
            MetaGymCalendarStat(
              label: 'TB kcal/ngày',
              value: allKnown && activeDays.isNotEmpty
                  ? '~${(totalAllKcal / activeDays.length).round()}'
                  : '—',
              accent: allKnown ? colors.primaryText : colors.textSecondary,
            ),
            MetaGymCalendarStat(
              label: 'Lịch tuần',
              value: '${activeDays.length}/7',
              accent: colors.success,
            ),
            MetaGymCalendarStat(
              label: 'Ngày chọn',
              value: known ? '${kcal.round()} kcal' : '${selected.length} món',
              accent: colors.reflection,
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                dayLabel,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              CoachingPill(
                label: known
                    ? '${kcal.round()} kcal/ngày'
                    : 'Chưa có dữ liệu kcal cho ngày này',
                tone: known ? CoachingPillTone.green : CoachingPillTone.neutral,
                icon: known ? Icons.local_fire_department_rounded : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _buildMealTabs(colors, selected),
        const SizedBox(height: 10),
        _buildActiveMealPanel(
          colors,
          mealKey: _selectedMeal,
          mealTitle: _meals[_selectedMeal] ?? _selectedMeal,
          mealItems: selected.where((i) => i['meal'] == _selectedMeal).toList(),
        ),
        if (notes.isNotEmpty)
          MetaGymGlassCard(
            solid: false,
            margin: const EdgeInsets.only(top: 10),
            borderColor: mentionsAllergy
                ? colors.warning.withValues(alpha: 0.45)
                : null,
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: mentionsAllergy
                      ? Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: colors.warning,
                        )
                      : MetaGymIcon(
                          MetaGymIcons.nutritionWater,
                          size: 16,
                          color: colors.info,
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lưu ý dinh dưỡng',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        notes,
                        style: TextStyle(
                          color: colors.textWarmMuted,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildMealTabs(MetaGymColors colors, List<Map> dayItems) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.metricPanelBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.metricPanelBorder),
      ),
      child: Row(
        children: [
          for (final meal in _mealOrder) ...[
            if (meal != _mealOrder.first) const SizedBox(width: 4),
            Expanded(
              child: Builder(
                builder: (context) {
                  final selected = _selectedMeal == meal;
                  final mealItems = dayItems
                      .where((i) => i['meal'] == meal)
                      .toList();
                  final mealKcalKnown =
                      mealItems.isNotEmpty &&
                      mealItems.every((i) => i['kcalPer100g'] is num);
                  final mealKcal = mealItems.fold<double>(
                    0,
                    (total, i) =>
                        total +
                        (i['grams'] as num).toDouble() *
                            (i['kcalPer100g'] as num? ?? 0) /
                            100,
                  );
                  final radius = BorderRadius.circular(12);
                  return Material(
                    color: selected
                        ? (isLight
                              ? MetaGymTheme.brandOrange.withValues(alpha: 0.14)
                              : colors.chipActiveBg)
                        : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: radius,
                      side: BorderSide(
                        color: selected
                            ? MetaGymTheme.brandOrange.withValues(alpha: 0.7)
                            : Colors.transparent,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: MetaGymTap(
                      onTap: () => setState(() => _selectedMeal = meal),
                      borderRadius: radius,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 7,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  MetaGymIcon(_mealAsset(meal), size: 15),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      _mealShortLabels[meal] ?? meal,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: selected
                                            ? colors.primaryText
                                            : colors.textSecondary,
                                        fontSize: 12.5,
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                mealItems.isEmpty
                                    ? '—'
                                    : (mealKcalKnown
                                          ? '${mealKcal.round()} kcal'
                                          : '${mealItems.length} món'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: mealItems.isEmpty
                                      ? colors.textWarmMuted
                                      : colors.success,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveMealPanel(
    MetaGymColors colors, {
    required String mealKey,
    required String mealTitle,
    required List<Map> mealItems,
  }) {
    final mealKcalKnown =
        mealItems.isNotEmpty && mealItems.every((i) => i['kcalPer100g'] is num);
    final mealKcal = mealItems.fold<double>(
      0,
      (total, i) =>
          total +
          (i['grams'] as num).toDouble() *
              (i['kcalPer100g'] as num? ?? 0) /
              100,
    );

    return MetaGymGlassCard(
      solid: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MetaGymIcon(_mealAsset(mealKey), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  mealTitle,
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
                label: mealKcalKnown
                    ? '${mealKcal.round()} kcal'
                    : '${mealItems.length} món',
                tone: mealItems.isEmpty
                    ? CoachingPillTone.neutral
                    : CoachingPillTone.green,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (mealItems.isEmpty)
            Text(
              'Chưa có món ăn cho bữa này.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            )
          else
            for (var idx = 0; idx < mealItems.length; idx++) ...[
              Builder(
                builder: (context) {
                  final item = mealItems[idx];
                  final grams = item['grams'];
                  final kcalPer100 = item['kcalPer100g'];
                  final hasKcal = kcalPer100 is num && grams is num;
                  return Container(
                    margin: EdgeInsets.only(
                      bottom: idx == mealItems.length - 1 ? 0 : 8,
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: colors.metricPanelBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.metricPanelBorder),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['foodName'] as String? ??
                                    'Thực phẩm trong danh mục',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                kcalPer100 is num
                                    ? '$grams g · $kcalPer100 kcal/100g'
                                    : '$grams g',
                                style: TextStyle(
                                  color: colors.textWarmMuted,
                                  fontSize: 12,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          hasKcal
                              ? '${(grams * kcalPer100 / 100).round()} kcal'
                              : 'Chưa có kcal',
                          style: TextStyle(
                            color: hasKcal
                                ? colors.success
                                : colors.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: MetaGymTheme.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
        ],
      ),
    );
  }
}
