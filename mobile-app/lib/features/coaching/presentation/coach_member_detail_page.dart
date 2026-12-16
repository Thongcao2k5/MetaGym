import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_outcome_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_outcome_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/coaching/presentation/early_termination_widgets.dart';
import 'package:meta_gym_app/features/messaging/data/messaging_service.dart';
import 'package:meta_gym_app/features/messaging/presentation/conversations_page.dart';
import 'package:meta_gym_app/features/progress/data/member_photo_service.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/sessions/presentation/coach_sessions_page.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_api.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';

class _MemberTrainingSummary {
  const _MemberTrainingSummary({
    required this.planCount,
    this.activeTitle,
    this.status,
    this.dayCount = 0,
    this.exerciseCount = 0,
  });

  final int planCount;
  final String? activeTitle;
  final String? status;
  final int dayCount;
  final int exerciseCount;
}

class _MemberNutritionSummary {
  const _MemberNutritionSummary({
    required this.hasPlan,
    this.title,
    this.status,
    this.avgKcalPerDay = 0,
    this.dayCount = 0,
    this.itemCount = 0,
  });

  final bool hasPlan;
  final String? title;
  final String? status;
  final int avgKcalPerDay;
  final int dayCount;
  final int itemCount;
}

class CoachMemberDetailPage extends StatefulWidget {
  const CoachMemberDetailPage({
    required this.memberId,
    required this.service,
    super.key,
  });

  final String memberId;
  final CoachMembersService service;

  @override
  State<CoachMemberDetailPage> createState() => _CoachMemberDetailPageState();
}

class _CoachMemberDetailPageState extends State<CoachMemberDetailPage> {
  CoachMemberDetail? _member;
  List<CoachTerminationRequest> _requests = const [];
  List<CoachOutcomeCase> _outcomes = const [];
  _MemberTrainingSummary? _trainingSummary;
  _MemberNutritionSummary? _nutritionSummary;
  bool _plansLoaded = false;
  String? _error;
  String? _outcomesError;
  String? _actionError;
  bool _loading = true;
  bool _busy = false;
  bool _terminationLoadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final apiClient = optionalProvider<ApiClient>(context);
    final trainingService =
        optionalProvider<CoachTrainingService>(context) ??
        (apiClient != null ? CoachTrainingApi(apiClient) : null);
    setState(() {
      _loading = true;
      _error = null;
      _outcomesError = null;
      _actionError = null;
    });
    try {
      final member = await widget.service.getMember(widget.memberId);
      List<CoachTerminationRequest> requests = _requests;
      var terminationLoadFailed = false;
      String? actionError;
      try {
        requests = await widget.service.getTerminationRequests();
      } on ApiException catch (error) {
        terminationLoadFailed = true;
        actionError = error.message;
      } catch (_) {
        terminationLoadFailed = true;
        actionError = 'Không tải được trạng thái yêu cầu kết thúc sớm.';
      }
      var outcomes = const <CoachOutcomeCase>[];
      String? outcomesError;
      _MemberTrainingSummary? trainingSummary;
      _MemberNutritionSummary? nutritionSummary;
      final canFetchPlanSummaries =
          apiClient != null || trainingService != null;

      await Future.wait([
        if (apiClient != null)
          () async {
            try {
              outcomes = await CoachOutcomeApi(apiClient)
                  .getCoachMemberOutcomes(widget.memberId);
            } on ApiException catch (error) {
              outcomesError = error.message;
            } catch (_) {
              outcomesError = 'Không tải được thành quả học viên.';
            }
          }(),
        if (apiClient != null)
          () async {
            final currentWeekStart = WeeklyPlanDates.resolveCurrentWeekStart();
            final weeklyApi = WeeklyPlanApi(apiClient);
            try {
              final bundle = await weeklyApi.getBundle(
                memberId: widget.memberId,
                kind: WeeklyPlanKind.training,
                weekStart: currentWeekStart,
              );
              final draft = bundle.draft;
              final published = bundle.publishedTrainingPlan;
              if (draft == null && published == null) {
                trainingSummary = const _MemberTrainingSummary(planCount: 0);
              } else if (draft != null) {
                final parsed = draft.toTrainingPlan();
                final exerciseCount = parsed.days.fold<int>(
                  0,
                  (sum, d) => sum + d.exercises.length,
                );
                trainingSummary = _MemberTrainingSummary(
                  planCount: 1,
                  activeTitle: parsed.title.trim().isNotEmpty
                      ? parsed.title.trim()
                      : 'Giáo án tập luyện',
                  status: 'DRAFT',
                  dayCount: parsed.days.length,
                  exerciseCount: exerciseCount,
                );
              } else {
                final parsed = published!;
                final exerciseCount = parsed.days.fold<int>(
                  0,
                  (sum, d) => sum + d.exercises.length,
                );
                trainingSummary = _MemberTrainingSummary(
                  planCount: 1,
                  activeTitle: parsed.title.trim().isNotEmpty
                      ? parsed.title.trim()
                      : 'Giáo án tập luyện',
                  status: 'ACTIVE',
                  dayCount: parsed.days.length,
                  exerciseCount: exerciseCount,
                );
              }
            } catch (_) {}
            try {
              final bundle = await weeklyApi.getBundle(
                memberId: widget.memberId,
                kind: WeeklyPlanKind.nutrition,
                weekStart: currentWeekStart,
              );
              final draft = bundle.draft;
              final publishedRaw = bundle.publishedRaw;
              if (draft == null && publishedRaw == null) {
                nutritionSummary = const _MemberNutritionSummary(
                  hasPlan: false,
                );
              } else {
                final rawItems = draft != null
                    ? draft.nutritionItems
                    : ((publishedRaw!['items'] as List? ?? const [])
                          .whereType<Map>()
                          .map((e) => Map<String, dynamic>.from(e))
                          .toList());
                final title =
                    (draft != null
                            ? draft.title
                            : (publishedRaw!['title']?.toString() ?? ''))
                        .trim();
                final hasPlan = rawItems.isNotEmpty || title.isNotEmpty;
                if (!hasPlan) {
                  nutritionSummary = const _MemberNutritionSummary(
                    hasPlan: false,
                  );
                } else {
                  final daySet = <int>{};
                  var totalKcal = 0.0;
                  for (final item in rawItems) {
                    final day =
                        (item['day'] as num?)?.toInt() ??
                        (item['dayOfWeek'] as num?)?.toInt();
                    if (day != null && day >= 1 && day <= 7) {
                      daySet.add(day);
                    }
                    final directKcal = (item['kcal'] as num?)?.toDouble();
                    if (directKcal != null) {
                      totalKcal += directKcal;
                    } else {
                      final grams = (item['grams'] as num?)?.toDouble() ?? 0;
                      final kcalPer100 =
                          (item['kcalPer100g'] as num?)?.toDouble() ?? 0;
                      totalKcal += grams * kcalPer100 / 100;
                    }
                  }
                  final avgKcal = daySet.isNotEmpty
                      ? (totalKcal / daySet.length).round()
                      : totalKcal.round();
                  nutritionSummary = _MemberNutritionSummary(
                    hasPlan: true,
                    title: title.isNotEmpty ? title : 'Thực đơn 7 ngày',
                    status: draft != null ? 'DRAFT' : 'ACTIVE',
                    avgKcalPerDay: avgKcal,
                    dayCount: daySet.length,
                    itemCount: rawItems.length,
                  );
                }
              }
            } catch (_) {}
          }()
        else if (trainingService != null)
          () async {
            try {
              final plans = await trainingService.getPlans(widget.memberId);
              if (plans.isEmpty) {
                trainingSummary = const _MemberTrainingSummary(planCount: 0);
              } else {
                var selected =
                    plans
                        .where((p) => p.status.toUpperCase() == 'ACTIVE')
                        .firstOrNull ??
                    plans.first;
                if (selected.days.isEmpty) {
                  try {
                    selected = await trainingService.getPlan(selected.id);
                  } catch (_) {}
                }
                final exerciseCount = selected.days.fold<int>(
                  0,
                  (sum, d) => sum + d.exercises.length,
                );
                trainingSummary = _MemberTrainingSummary(
                  planCount: plans.length,
                  activeTitle: selected.title.trim().isNotEmpty
                      ? selected.title.trim()
                      : 'Giáo án tập luyện',
                  status: selected.status.toUpperCase(),
                  dayCount: selected.days.length,
                  exerciseCount: exerciseCount,
                );
              }
            } catch (_) {}
          }(),
      ]);
      if (!mounted) return;
      setState(() {
        _member = member;
        _requests = requests;
        _terminationLoadFailed = terminationLoadFailed;
        _actionError = actionError;
        _outcomes = outcomes;
        _outcomesError = outcomesError;
        _trainingSummary = trainingSummary;
        _nutritionSummary = nutritionSummary;
        _plansLoaded = canFetchPlanSummaries;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          if (error.statusCode == 403 || error.statusCode == 404) {
            _member = null;
            _requests = const [];
            _outcomes = const [];
            _trainingSummary = null;
            _nutritionSummary = null;
            _plansLoaded = false;
            _terminationLoadFailed = false;
          }
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được hồ sơ hội viên.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _requestTermination() async {
    final member = _member;
    if (_busy || member == null) return;
    final reason = await MetaGymNavigation.showDialogOnce<String>(
      context: context,
      builder: (_) => const _TerminationRequestDialog(),
    );
    if (reason == null ||
        !mounted ||
        _member?.relationshipId != member.relationshipId) {
      return;
    }
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.service.requestTermination(member.relationshipId, reason);
      if (mounted) await _load();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          if (error.statusCode == 404 || error.statusCode == 403) {
            _member = null;
            _requests = const [];
            _error = error.message;
          } else {
            _actionError = error.message;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _actionError = 'Không gửi được yêu cầu.');
    } finally {
      if (mounted) setState(() => _busy = false);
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
      if (decision == 'ACCEPT') {
        showCoachingSnackBar(context, 'Đã chấp nhận kết thúc sớm quan hệ.');
        await Navigator.of(context).maybePop();
        return;
      }
      await _load();
      if (!mounted) return;
      showCoachingSnackBar(
        context,
        decision == 'REJECT'
            ? 'Đã từ chối và chuyển yêu cầu sang Admin phân xử.'
            : 'Đã rút yêu cầu ngừng phụ trách.',
      );
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          if (error.statusCode == 404 || error.statusCode == 403) {
            _member = null;
            _requests = const [];
            _error = error.message;
          } else {
            _actionError = error.message;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'Không xử lý được phản hồi yêu cầu.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitOutcome() async {
    final apiClient = optionalProvider<ApiClient>(context);
    if (_busy || apiClient == null) return;
    final api = CoachOutcomeApi(apiClient);
    final created = await MetaGymNavigation.showSheetOnce<CoachOutcomeCase>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CreateOutcomeSheet(
        memberId: widget.memberId,
        api: api,
        picker: DeviceProgressPhotoPicker(),
        member: _member,
      ),
    );
    if (created != null && mounted) {
      await _load();
      if (mounted) {
        showCoachingSnackBar(
          context,
          'Đã gửi thành quả để học viên duyệt công khai',
        );
      }
    }
  }

  Future<void> _deleteOutcome(CoachOutcomeCase outcome) async {
    final apiClient = optionalProvider<ApiClient>(context);
    if (_busy || apiClient == null) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await CoachOutcomeApi(apiClient).deleteCoachOutcome(outcome.id);
      if (mounted) await _load();
    } on ApiException catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } catch (_) {
      if (mounted) setState(() => _actionError = 'Không xóa được thành quả.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openMemberTraining(CoachMemberDetail member) async {
    final trainingService = optionalProvider<CoachTrainingService>(context);
    final apiClient = optionalProvider<ApiClient>(context);
    final resolvedService =
        trainingService ??
        (apiClient != null ? CoachTrainingApi(apiClient) : null);
    if (resolvedService != null) {
      await MetaGymNavigation.pushOnce<void>(
        context,
        MetaGymPageRoute(
          builder: (_) => CoachPlanDetailPage(
            service: resolvedService,
            memberId: member.memberId,
            memberName: member.memberFullName,
            readOnly: member.status != 'ACTIVE',
          ),
        ),
      );
      if (mounted) await _load();
      return;
    }
    showCoachingSnackBar(
      context,
      'Mục Giáo án tập luyện khả dụng khi kết nối tài khoản Coach.',
    );
  }

  Future<void> _openMemberMealPlan(CoachMemberDetail member) async {
    final apiClient = optionalProvider<ApiClient>(context);
    if (apiClient != null) {
      await MetaGymNavigation.pushOnce<void>(
        context,
        MetaGymPageRoute(
          builder: (_) => MealPlansPage(
            memberId: member.memberId,
            memberName: member.memberFullName,
            editable: member.status == 'ACTIVE',
            apiClient: apiClient,
          ),
        ),
      );
      if (mounted) await _load();
      return;
    }
    showCoachingSnackBar(
      context,
      'Mục Thực đơn dinh dưỡng khả dụng khi kết nối máy chủ.',
    );
  }

  void _openMemberSessions(CoachMemberDetail member) {
    final apiClient = optionalProvider<ApiClient>(context);
    final userId = optionalProvider<SessionController>(context)?.user?.id;
    MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(
        builder: (_) => CoachSessionsPage(
          coachId: userId,
          apiClient: apiClient,
          membersService: widget.service,
          filterMemberId: member.memberId,
          filterMemberName: member.memberFullName,
        ),
      ),
    );
  }

  Future<void> _openMemberMessages(CoachMemberDetail member) async {
    final navigator = Navigator.of(context);
    final userId = optionalProvider<SessionController>(context)?.user?.id ?? '';
    final messagingService =
        optionalProvider<MessagingService>(context) ??
        (() {
          final api = optionalProvider<ApiClient>(context);
          return api != null ? MessagingApi(api) : null;
        })();
    if (userId.isNotEmpty && messagingService != null) {
      try {
        final conversation = await messagingService.startConversation(
          memberId: member.memberId,
        );
        if (!mounted) return;
        await navigator.push<void>(
          MetaGymPageRoute(
            builder: (_) => ConversationDetailPage(
              conversation: conversation,
              service: messagingService,
              currentUserId: userId,
              picker: DeviceProgressPhotoPicker(),
              coachMode: true,
            ),
          ),
        );
        return;
      } on ApiException catch (error) {
        if (!mounted) return;
        showCoachingSnackBar(context, error.message);
        return;
      } catch (_) {
        if (!mounted) return;
        showCoachingSnackBar(
          context,
          'Không mở được cuộc trò chuyện với hội viên.',
        );
        return;
      }
    }
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push<void>('/coach/features/messages');
      return;
    }
    showCoachingSnackBar(
      context,
      'Mục Tin nhắn khả dụng khi đăng nhập phiên Coach.',
    );
  }

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors,
    CoachMemberDetail? member,
  ) {
    final canPop = Navigator.of(context).canPop();
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
      child: Row(
        children: [
          if (canPop) ...[
            _MemberDetailCircleButton(
              svgAsset: MetaGymIcons.commonBack,
              testIcon: Icons.arrow_back_rounded,
              tooltip: 'Quay lại',
              onTap: _busy ? null : () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Text(
              'Hồ sơ hội viên',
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
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final member = _member;
    final hasApiClient = optionalProvider<ApiClient>(context) != null;
    final openTermination = member == null
        ? null
        : _requests
              .where(
                (request) =>
                    request.relationshipId == member.relationshipId &&
                    request.isOpen,
              )
              .firstOrNull;
    final canRequestTermination =
        member != null &&
        !_terminationLoadFailed &&
        openTermination == null &&
        (member.status == 'ACTIVE' ||
            (member.status == 'PAUSED' &&
                member.pauseReason == 'MEMBERSHIP_EXPIRED'));
    final showHealth =
        member != null &&
        member.status == 'ACTIVE' &&
        (member.healthDeclarationCompletedAt != null ||
            member.healthNotes?.isNotEmpty == true ||
            member.injuryNotes?.isNotEmpty == true ||
            member.dietaryPreferences?.isNotEmpty == true ||
            member.heightCm != null ||
            member.weightKg != null ||
            member.bodyFatPercent != null);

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
                _buildHeader(context, colors, member),
                Expanded(
                  child: _loading && member == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(
                                color: MetaGymTheme.brandOrange,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Đang tải hồ sơ hội viên...',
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
                              ],
                              if (member != null) ...[
                                _MemberHeroCard(
                                  member: member,
                                  onOpenSessions: () =>
                                      _openMemberSessions(member),
                                  onOpenChat: () => _openMemberMessages(member),
                                ),
                                _MemberPlansHubSection(
                                  isActive: member.status == 'ACTIVE',
                                  plansLoaded: _plansLoaded,
                                  trainingSummary: _trainingSummary,
                                  nutritionSummary: _nutritionSummary,
                                  onOpenTraining: () =>
                                      _openMemberTraining(member),
                                  onOpenNutrition: () =>
                                      _openMemberMealPlan(member),
                                ),
                                if (showHealth)
                                  _HealthDeclarationCard(member: member),
                                if (openTermination != null)
                                  EarlyTerminationCard(
                                    request: openTermination,
                                    viewerRole: 'COACH',
                                    busy: _busy,
                                    onRespond: (decision, reason) =>
                                        _respondTermination(
                                          openTermination,
                                          decision,
                                          reason,
                                        ),
                                  ),
                                if (_actionError != null) ...[
                                  CoachingErrorBanner(message: _actionError!),
                                ],
                                if (hasApiClient &&
                                    member.status == 'ACTIVE') ...[
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 6,
                                      bottom: 12,
                                    ),
                                    child: Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const MetaGymIcon(
                                              MetaGymIcons.outcomeConsentBadge,
                                              size: MetaGymIconSize.xs,
                                              excludeFromSemantics: true,
                                            ),
                                            const SizedBox(width: 7),
                                            Flexible(
                                              child: Text(
                                                'Thành quả học viên',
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
                                            CoachingPill(
                                              label: '${_outcomes.length}',
                                              tone: _outcomes.isNotEmpty
                                                  ? CoachingPillTone.green
                                                  : CoachingPillTone.neutral,
                                            ),
                                          ],
                                        ),
                                        FilledButton.icon(
                                          onPressed: _busy
                                              ? null
                                              : _submitOutcome,
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                MetaGymTheme.primary,
                                            foregroundColor:
                                                MetaGymTheme.onPrimary,
                                            minimumSize: const Size(48, 48),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    MetaGymTheme.radiusInput,
                                                  ),
                                            ),
                                            textStyle: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          icon: const MetaGymSvgIcon(
                                            MetaGymIcons.commonAdd,
                                            size: 18,
                                            color: MetaGymTheme.onPrimary,
                                            fallbackIcon: Icons.add_rounded,
                                          ),
                                          label: const Text('Gửi thành quả'),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_outcomesError != null) ...[
                                    CoachingErrorBanner(
                                      message: _outcomesError!,
                                    ),
                                    CoachingSecondaryButton(
                                      label: 'Thử lại',
                                      expand: true,
                                      onPressed: _load,
                                    ),
                                  ] else if (_outcomes.isEmpty)
                                    MetaGymGlassCard(
                                      solid: false,
                                      margin: const EdgeInsets.only(bottom: 12),
                                      padding: const EdgeInsets.all(16),
                                      child: Row(
                                        children: [
                                          const MetaGymIcon(
                                            MetaGymIcons.outcomeConsentBadge,
                                            size: MetaGymIconSize.sm,
                                            excludeFromSemantics: true,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              'Chưa có thành quả nào được gửi cho học viên này.',
                                              style: TextStyle(
                                                color: colors.textWarmMuted,
                                                fontSize: 13,
                                                height: 1.45,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    for (final outcome in _outcomes)
                                      CoachOutcomeCard(
                                        outcome: outcome,
                                        statusBadge: CoachingPill(
                                          label: outcome.statusLabel,
                                          tone: switch (outcome.status) {
                                            'APPROVED' =>
                                              CoachingPillTone.green,
                                            'PENDING_MEMBER' =>
                                              CoachingPillTone.amber,
                                            'DECLINED' =>
                                              CoachingPillTone.coral,
                                            _ => CoachingPillTone.neutral,
                                          },
                                        ),
                                        footer: Align(
                                          alignment: Alignment.centerRight,
                                          child: TextButton.icon(
                                            onPressed: _busy
                                                ? null
                                                : () => _deleteOutcome(outcome),
                                            style: TextButton.styleFrom(
                                              foregroundColor: colors.error,
                                              minimumSize: const Size(48, 48),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                  ),
                                            ),
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 18,
                                            ),
                                            label: const Text('Xóa thành quả'),
                                          ),
                                        ),
                                      ),
                                ],
                                if (openTermination == null &&
                                    canRequestTermination)
                                  Padding(
                                    key: const Key(
                                      'coach-member-termination-footer',
                                    ),
                                    padding: const EdgeInsets.only(
                                      top: 6,
                                      bottom: 12,
                                    ),
                                    child: OutlinedButton(
                                      onPressed: _busy
                                          ? null
                                          : _requestTermination,
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: Colors.transparent,
                                        foregroundColor: colors.error,
                                        side: BorderSide(
                                          color: colors.error.withValues(
                                            alpha: 0.48,
                                          ),
                                        ),
                                        minimumSize: const Size(
                                          double.infinity,
                                          48,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            MetaGymTheme.radiusGlassDock,
                                          ),
                                        ),
                                        textStyle: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      child: const Text('Xin ngừng phụ trách'),
                                    ),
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

class _MemberHeroCard extends StatelessWidget {
  const _MemberHeroCard({
    required this.member,
    required this.onOpenSessions,
    required this.onOpenChat,
  });

  final CoachMemberDetail member;
  final VoidCallback onOpenSessions;
  final VoidCallback onOpenChat;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isActive = member.status == 'ACTIVE';
    return MetaGymHeroGlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CoachingAvatar(
                fullName: member.memberFullName,
                size: 52,
                round: true,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          member.memberFullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        CoachingPill(
                          label: member.statusLabel,
                          tone: isActive
                              ? CoachingPillTone.green
                              : CoachingPillTone.amber,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      member.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textWarmMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (member.fitnessGoal?.isNotEmpty == true) ...[
            Divider(
              color: colors.metricPanelBorder.withValues(alpha: 0.45),
              height: 22,
            ),
            Text(
              'Mục tiêu: ${member.fitnessGoal}',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
          ],
          if (isActive) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _HeroActionButton(
                    label: 'Lịch dạy',
                    onTap: onOpenSessions,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HeroActionButton(
                    label: 'Nhắn tin',
                    primary: true,
                    onTap: onOpenChat,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MemberPlansHubSection extends StatelessWidget {
  const _MemberPlansHubSection({
    required this.isActive,
    required this.plansLoaded,
    required this.trainingSummary,
    required this.nutritionSummary,
    required this.onOpenTraining,
    required this.onOpenNutrition,
  });

  final bool isActive;
  final bool plansLoaded;
  final _MemberTrainingSummary? trainingSummary;
  final _MemberNutritionSummary? nutritionSummary;
  final VoidCallback onOpenTraining;
  final VoidCallback onOpenNutrition;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);

    final trainingHasPlan =
        trainingSummary != null && trainingSummary!.planCount > 0;
    final trainingStatusLabel = trainingHasPlan
        ? switch (trainingSummary!.status) {
            'ACTIVE' => 'Đang áp dụng',
            'ARCHIVED' => 'Lưu trữ',
            _ => 'Bản nháp',
          }
        : (!isActive ? 'Chỉ xem' : 'Chưa có');
    final CoachingPillTone trainingStatusTone = trainingHasPlan
        ? (trainingSummary!.status == 'ACTIVE'
              ? CoachingPillTone.green
              : CoachingPillTone.amber)
        : (!isActive ? CoachingPillTone.amber : CoachingPillTone.neutral);

    final String trainingSubtitle;
    if (trainingHasPlan) {
      final parts = <String>[
        trainingSummary!.activeTitle ?? 'Giáo án tập luyện',
        if (trainingSummary!.dayCount > 0) '${trainingSummary!.dayCount} ngày',
        if (trainingSummary!.exerciseCount > 0)
          '${trainingSummary!.exerciseCount} bài tập',
      ];
      trainingSubtitle = parts.join(' · ');
    } else if (plansLoaded) {
      trainingSubtitle = isActive
          ? 'Chưa có giáo án · Chạm để tạo'
          : 'Chưa có giáo án tập luyện';
    } else {
      trainingSubtitle = 'Xem & quản lý giáo án tập luyện';
    }

    final nutritionHasPlan = nutritionSummary?.hasPlan == true;
    final nutritionStatusLabel = nutritionHasPlan
        ? (nutritionSummary!.status == 'DRAFT' ? 'Bản nháp' : 'Đã thiết lập')
        : (!isActive ? 'Chỉ xem' : 'Chưa có');
    final CoachingPillTone nutritionStatusTone = nutritionHasPlan
        ? (nutritionSummary!.status == 'DRAFT'
              ? CoachingPillTone.amber
              : CoachingPillTone.green)
        : (!isActive ? CoachingPillTone.amber : CoachingPillTone.neutral);

    final String nutritionSubtitle;
    if (nutritionHasPlan) {
      if (nutritionSummary!.itemCount > 0) {
        nutritionSubtitle =
            '~${nutritionSummary!.avgKcalPerDay} kcal/ngày · ${nutritionSummary!.dayCount}/7 ngày · ${nutritionSummary!.itemCount} món';
      } else {
        nutritionSubtitle = nutritionSummary!.title ?? 'Thực đơn 7 ngày';
      }
    } else if (plansLoaded) {
      nutritionSubtitle = isActive
          ? 'Chưa có thực đơn · Chạm để tạo'
          : 'Chưa có thực đơn dinh dưỡng';
    } else {
      nutritionSubtitle = 'Xem & quản lý thực đơn 7 ngày';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                const MetaGymIcon(
                  MetaGymIcons.actionCoachPlans,
                  size: MetaGymIconSize.xs,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Giáo án & Dinh dưỡng',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!isActive) ...[
                  const SizedBox(width: 8),
                  const CoachingPill(
                    label: 'Chỉ xem',
                    tone: CoachingPillTone.amber,
                  ),
                ],
              ],
            ),
          ),
          _MemberPlanActionCard(
            key: const Key('member-detail-training-card'),
            svgAsset: MetaGymIcons.actionCoachPlans,
            title: 'Giáo án tập luyện',
            subtitle: trainingSubtitle,
            statusLabel: trainingStatusLabel,
            statusTone: trainingStatusTone,
            accentColor: MetaGymTheme.brandOrange,
            onTap: onOpenTraining,
          ),
          _MemberPlanActionCard(
            key: const Key('member-detail-nutrition-card'),
            svgAsset: MetaGymIcons.actionNutrition,
            title: 'Thực đơn dinh dưỡng',
            subtitle: nutritionSubtitle,
            statusLabel: nutritionStatusLabel,
            statusTone: nutritionStatusTone,
            accentColor: colors.success,
            onTap: onOpenNutrition,
          ),
        ],
      ),
    );
  }
}

class _MemberPlanActionCard extends StatelessWidget {
  const _MemberPlanActionCard({
    required this.svgAsset,
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    required this.statusTone,
    required this.accentColor,
    required this.onTap,
    super.key,
  });

  final String svgAsset;
  final String title;
  final String subtitle;
  final String statusLabel;
  final CoachingPillTone statusTone;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: isLight ? 0.10 : 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: accentColor.withValues(alpha: isLight ? 0.30 : 0.36),
              ),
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
                Row(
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
                    CoachingPill(label: statusLabel, tone: statusTone),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 12,
                    height: 1.38,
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
  }
}

class _HeroActionButton extends StatelessWidget {
  const _HeroActionButton({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    if (primary) {
      return FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: MetaGymTheme.brandOrange,
          foregroundColor: MetaGymTheme.onPrimary,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
    }
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.textPrimary,
        backgroundColor: colors.metricPanelBg,
        side: BorderSide(color: colors.metricPanelBorder),
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

class _HealthDeclarationCard extends StatelessWidget {
  const _HealthDeclarationCard({required this.member});

  final CoachMemberDetail member;

  double? get _computedBmi {
    final h = member.heightCm;
    final w = member.weightKg;
    if (h == null || w == null || h <= 0 || w <= 0) return null;
    final meters = h / 100;
    return w / (meters * meters);
  }

  ({String label, CoachingPillTone tone}) _bmiMeta(double bmi) {
    if (bmi < 18.5) {
      return (label: 'Thiếu cân', tone: CoachingPillTone.info);
    }
    if (bmi < 23.0) {
      return (label: 'Cân đối', tone: CoachingPillTone.green);
    }
    if (bmi < 25.0) {
      return (label: 'Thừa cân', tone: CoachingPillTone.amber);
    }
    return (label: 'Béo phì', tone: CoachingPillTone.coral);
  }

  ({double minKg, double maxKg})? get _idealWeightRange {
    final h = member.heightCm;
    if (h == null || h <= 0) return null;
    final meters = h / 100;
    final m2 = meters * meters;
    return (minKg: 18.5 * m2, maxKg: 22.9 * m2);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final bmi = _computedBmi;
    final bmiInfo = bmi != null ? _bmiMeta(bmi) : null;
    final idealRange = _idealWeightRange;
    final hasBodyMetrics =
        member.heightCm != null ||
        member.weightKg != null ||
        member.bodyFatPercent != null;
    final hasBodyComp =
        member.weightKg != null &&
        member.weightKg! > 0 &&
        member.bodyFatPercent != null &&
        member.bodyFatPercent! >= 0 &&
        member.bodyFatPercent! <= 100;
    final fatMassKg = hasBodyComp
        ? member.weightKg! * (member.bodyFatPercent! / 100)
        : null;
    final leanMassKg = hasBodyComp && fatMassKg != null
        ? member.weightKg! - fatMassKg
        : null;
    final hasHealthNote = member.healthNotes?.trim().isNotEmpty == true;
    final hasInjuryNote = member.injuryNotes?.trim().isNotEmpty == true;
    final completedAt = member.healthDeclarationCompletedAt?.trim();

    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const MetaGymIcon(
                MetaGymIcons.healthShield,
                size: MetaGymIconSize.xs,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Khai báo thể trạng & Y tế',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (bmi != null && bmiInfo != null) ...[
                const SizedBox(width: 8),
                CoachingPill(
                  label: 'BMI ${bmi.toStringAsFixed(1)}',
                  tone: bmiInfo.tone,
                ),
              ],
            ],
          ),
          if (hasBodyMetrics) ...[
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: MetaGymMetricPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 9,
                      ),
                      child: _BodyMetricCell(
                        label: 'Chiều cao',
                        value: member.heightCm != null
                            ? '${member.heightCm!.toStringAsFixed(1)} cm'
                            : '—',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: MetaGymMetricPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 9,
                      ),
                      child: _BodyMetricCell(
                        label: 'Cân nặng',
                        value: member.weightKg != null
                            ? '${member.weightKg!.toStringAsFixed(1)} kg'
                            : '—',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: MetaGymMetricPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 9,
                      ),
                      child: _BodyMetricCell(
                        label: 'Tỷ lệ mỡ',
                        value: member.bodyFatPercent != null
                            ? '${member.bodyFatPercent!.toStringAsFixed(1)}%'
                            : '—',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (bmi != null && bmiInfo != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: colors.metricPanelBg,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: colors.metricPanelBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Phân loại: ${bmiInfo.label}',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (idealRange != null)
                        Text(
                          'Mức chuẩn ${idealRange.minKg.toStringAsFixed(1)}–${idealRange.maxKg.toStringAsFixed(1)} kg',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11.5,
                            fontFeatures: MetaGymTheme.tabularFigures,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _BmiScaleBar(bmi: bmi),
                ],
              ),
            ),
          ],
          if (leanMassKg != null && fatMassKg != null) ...[
            const SizedBox(height: 8),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: MetaGymMetricPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 9,
                      ),
                      child: _BodyMetricCell(
                        label: 'Khối lượng cơ nạc',
                        value: '${leanMassKg.toStringAsFixed(1)} kg',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: MetaGymMetricPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 9,
                      ),
                      child: _BodyMetricCell(
                        label: 'Khối lượng mỡ',
                        value: '${fatMassKg.toStringAsFixed(1)} kg',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Divider(
            color: colors.metricPanelBorder.withValues(alpha: 0.45),
            height: 20,
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: colors.metricPanelBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hasHealthNote
                    ? colors.warning.withValues(alpha: 0.55)
                    : colors.metricPanelBorder,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    'Bệnh nền: ${hasHealthNote ? member.healthNotes!.trim() : 'Không'}',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CoachingPill(
                  label: hasHealthNote ? 'Cần lưu ý' : 'An toàn',
                  tone: hasHealthNote
                      ? CoachingPillTone.amber
                      : CoachingPillTone.green,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: colors.metricPanelBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hasInjuryNote
                    ? colors.warning.withValues(alpha: 0.55)
                    : colors.metricPanelBorder,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasInjuryNote) ...[
                  const MetaGymIcon(
                    MetaGymIcons.healthInjury,
                    size: MetaGymIconSize.xs,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasInjuryNote) ...[
                        Text(
                          'Lưu ý chấn thương',
                          style: TextStyle(
                            color: colors.warning,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        'Chấn thương: ${hasInjuryNote ? member.injuryNotes!.trim() : 'Không'}',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                CoachingPill(
                  label: hasInjuryNote ? 'Cần lưu ý' : 'An toàn',
                  tone: hasInjuryNote
                      ? CoachingPillTone.amber
                      : CoachingPillTone.green,
                ),
              ],
            ),
          ),
          if (member.dietaryPreferences?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 10),
            Text(
              'Dị ứng / hạn chế ăn uống: ${member.dietaryPreferences!.trim()}',
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
            ),
          ],
          if (completedAt != null && completedAt.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Khai báo ngày ${formatVietnamDate(completedAt)}',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 11.5,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BmiScaleBar extends StatelessWidget {
  const _BmiScaleBar({required this.bmi});

  final double bmi;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final progress = ((bmi - 15.0) / 20.0).clamp(0.03, 0.97).toDouble();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final markerLeft = (width * progress - 5).clamp(0.0, width - 10);
        return SizedBox(
          height: 14,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Row(
                  children: [
                    Expanded(
                      flex: 35,
                      child: Container(
                        height: 6,
                        color: colors.info.withValues(alpha: 0.72),
                      ),
                    ),
                    Expanded(
                      flex: 45,
                      child: Container(
                        height: 6,
                        color: colors.success.withValues(alpha: 0.85),
                      ),
                    ),
                    Expanded(
                      flex: 20,
                      child: Container(
                        height: 6,
                        color: colors.warning.withValues(alpha: 0.85),
                      ),
                    ),
                    Expanded(
                      flex: 50,
                      child: Container(
                        height: 6,
                        color: colors.error.withValues(alpha: 0.78),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: markerLeft,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: colors.textPrimary,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: MetaGymTheme.brandOrange,
                      width: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BodyMetricCell extends StatelessWidget {
  const _BodyMetricCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.textSecondary, fontSize: 11),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            fontFeatures: MetaGymTheme.tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _MemberDetailCircleButton extends StatelessWidget {
  const _MemberDetailCircleButton({
    required this.svgAsset,
    required this.testIcon,
    required this.tooltip,
    required this.onTap,
  });

  final String svgAsset;
  final IconData testIcon;
  final String tooltip;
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
        ),
      ),
    );
  }
}

InputDecoration _adaptiveInputDecoration(
  MetaGymColors colors, {
  required String label,
  String? errorText,
}) {
  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
    counterStyle: TextStyle(color: colors.textSecondary, fontSize: 11.5),
    filled: true,
    fillColor: colors.metricPanelBg,
    errorText: errorText,
    errorStyle: TextStyle(color: colors.error),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
      borderSide: const BorderSide(color: MetaGymTheme.brandOrange, width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
      borderSide: BorderSide(color: colors.error),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
      borderSide: BorderSide(color: colors.error, width: 1.5),
    ),
  );
}

class _CreateOutcomeSheet extends StatefulWidget {
  const _CreateOutcomeSheet({
    required this.memberId,
    required this.api,
    required this.picker,
    this.member,
  });

  final String memberId;
  final CoachOutcomeApi api;
  final ProgressPhotoPicker picker;
  final CoachMemberDetail? member;

  @override
  State<_CreateOutcomeSheet> createState() => _CreateOutcomeSheetState();
}

class _CreateOutcomeSheetState extends State<_CreateOutcomeSheet> {
  late final TextEditingController _goal = TextEditingController(
    text: widget.member?.fitnessGoal?.trim() ?? '',
  );
  late final TextEditingController _weeks = TextEditingController(text: '12');
  late final TextEditingController _beforeWeight = TextEditingController(
    text: _formatInitNum(widget.member?.weightKg),
  );
  late final TextEditingController _afterWeight = TextEditingController();
  late final TextEditingController _beforeFat = TextEditingController(
    text: _formatInitNum(widget.member?.bodyFatPercent),
  );
  late final TextEditingController _afterFat = TextEditingController();
  SelectedProgressImage? _beforePhoto;
  SelectedProgressImage? _afterPhoto;
  bool _saving = false;
  String? _error;

  static String _formatInitNum(double? val) {
    if (val == null || val <= 0) return '';
    return val == val.roundToDouble()
        ? val.round().toString()
        : val.toStringAsFixed(1);
  }

  @override
  void dispose() {
    for (final controller in [
      _goal,
      _weeks,
      _beforeWeight,
      _afterWeight,
      _beforeFat,
      _afterFat,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _parseNumber(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  Future<void> _pickPhoto(bool isBefore) async {
    try {
      final selected = await widget.picker.pick();
      if (selected == null || !mounted) return;
      final validation = validateProgressImage(selected);
      if (validation != null) {
        setState(() => _error = validation);
        return;
      }
      setState(() {
        _error = null;
        if (isBefore) {
          _beforePhoto = selected;
        } else {
          _afterPhoto = selected;
        }
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không chọn được ảnh.');
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final goal = _goal.text.trim();
    final weeks = int.tryParse(_weeks.text.trim());
    final bw = _parseNumber(_beforeWeight.text);
    final aw = _parseNumber(_afterWeight.text);
    final bf = _beforeFat.text.trim().isEmpty
        ? null
        : _parseNumber(_beforeFat.text);
    final af = _afterFat.text.trim().isEmpty
        ? null
        : _parseNumber(_afterFat.text);
    if (goal.isEmpty ||
        weeks == null ||
        weeks <= 0 ||
        bw == null ||
        bw <= 0 ||
        aw == null ||
        aw <= 0) {
      setState(
        () => _error = 'Hãy nhập đủ mục tiêu, số tuần và cân nặng trước/sau.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      String? beforeMediaId;
      String? afterMediaId;
      if (_beforePhoto != null) {
        beforeMediaId = await widget.api.uploadOutcomePhoto(_beforePhoto!);
      }
      if (_afterPhoto != null) {
        afterMediaId = await widget.api.uploadOutcomePhoto(_afterPhoto!);
      }
      final created = await widget.api.submitOutcome(
        widget.memberId,
        goal: goal,
        durationWeeks: weeks,
        beforeWeightKg: bw,
        afterWeightKg: aw,
        beforeBodyFatPercent: bf,
        afterBodyFatPercent: af,
        beforeMediaId: beforeMediaId,
        afterMediaId: afterMediaId,
      );
      if (mounted) Navigator.pop(context, created);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không gửi được thành quả.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _formatSigned(double diff, String unit) {
    final abs = diff.abs();
    final clean = abs == abs.roundToDouble()
        ? abs.round().toString()
        : abs.toStringAsFixed(1);
    final sign = diff > 0 ? '+' : (diff < 0 ? '-' : '');
    return '$sign$clean$unit';
  }

  Widget _buildTransformationStrip(MetaGymColors colors) {
    final bw = _parseNumber(_beforeWeight.text);
    final aw = _parseNumber(_afterWeight.text);
    final bf = _parseNumber(_beforeFat.text);
    final af = _parseNumber(_afterFat.text);
    final weeks = int.tryParse(_weeks.text.trim());

    final hasWeightPair = bw != null && bw > 0 && aw != null && aw > 0;
    final hasFatPair = bf != null && af != null;
    if (!hasWeightPair && !hasFatPair) {
      return const SizedBox.shrink();
    }

    final parts = <String>[];
    if (hasWeightPair) {
      final delta = aw - bw;
      parts.add(
        '${CoachOutcomeCase.formatNumber(bw)} → ${CoachOutcomeCase.formatNumber(aw)} kg (${_formatSigned(delta, ' kg')})',
      );
    }
    if (hasFatPair) {
      final delta = af - bf;
      parts.add(
        '${CoachOutcomeCase.formatNumber(bf)}% → ${CoachOutcomeCase.formatNumber(af)}% (${_formatSigned(delta, '% mỡ')})',
      );
    }
    if (weeks != null && weeks > 0) {
      parts.add('$weeks tuần');
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MetaGymTheme.brandOrange.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: MetaGymTheme.brandOrange.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          const MetaGymIcon(
            MetaGymIcons.coachAchievement,
            size: MetaGymIconSize.sm,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              parts.join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFeatures: MetaGymTheme.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionLabel(MetaGymColors colors, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.90;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Container(
          decoration: BoxDecoration(
            color: colors.overlayGlass,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(MetaGymTheme.radiusGlassDock),
            ),
            border: Border(
              top: BorderSide(color: colors.liquidGlassBorder, width: 1.1),
              left: BorderSide(color: colors.liquidGlassBorder, width: 1.1),
              right: BorderSide(color: colors.liquidGlassBorder, width: 1.1),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                child: Column(
                  children: [
                    Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: colors.metricPanelBorder,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: MetaGymTheme.brandOrange.withValues(
                              alpha: 0.16,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: MetaGymTheme.brandOrange.withValues(
                                alpha: 0.42,
                              ),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: const MetaGymIcon(
                            MetaGymIcons.outcomeConsentBadge,
                            size: MetaGymIconSize.sm,
                            excludeFromSemantics: true,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            'Gửi thành quả học viên',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: IconButton(
                            tooltip: 'Đóng',
                            onPressed: _saving
                                ? null
                                : () => Navigator.pop(context),
                            icon: Icon(
                              Icons.close_rounded,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: 1,
                color: colors.metricPanelBorder.withValues(alpha: 0.45),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTransformationStrip(colors),
                      _buildSectionLabel(colors, 'Hành trình & Mục tiêu'),
                      TextField(
                        key: const Key('outcome-goal'),
                        controller: _goal,
                        cursorColor: MetaGymTheme.brandOrange,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                        decoration: _adaptiveInputDecoration(
                          colors,
                          label: 'Mục tiêu tập luyện',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('outcome-weeks'),
                        controller: _weeks,
                        cursorColor: MetaGymTheme.brandOrange,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                        decoration: _adaptiveInputDecoration(
                          colors,
                          label: 'Số tuần đồng hành',
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildSectionLabel(colors, 'Cân nặng (kg)'),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('outcome-before-weight'),
                              controller: _beforeWeight,
                              cursorColor: MetaGymTheme.brandOrange,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                              decoration: _adaptiveInputDecoration(
                                colors,
                                label: 'Trước (kg)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const Key('outcome-after-weight'),
                              controller: _afterWeight,
                              cursorColor: MetaGymTheme.brandOrange,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                              decoration: _adaptiveInputDecoration(
                                colors,
                                label: 'Sau (kg)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _buildSectionLabel(colors, 'Tỷ lệ mỡ (%) · tùy chọn'),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('outcome-before-fat'),
                              controller: _beforeFat,
                              cursorColor: MetaGymTheme.brandOrange,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                              decoration: _adaptiveInputDecoration(
                                colors,
                                label: 'Trước (%)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const Key('outcome-after-fat'),
                              controller: _afterFat,
                              cursorColor: MetaGymTheme.brandOrange,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                              decoration: _adaptiveInputDecoration(
                                colors,
                                label: 'Sau (%)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _buildSectionLabel(
                        colors,
                        'Ảnh đối chiếu Trước / Sau · tùy chọn',
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: _OutcomePhotoSlot(
                              label: 'Ảnh trước',
                              photo: _beforePhoto,
                              disabled: _saving,
                              onPick: () => _pickPhoto(true),
                              onClear: () =>
                                  setState(() => _beforePhoto = null),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _OutcomePhotoSlot(
                              label: 'Ảnh sau',
                              photo: _afterPhoto,
                              disabled: _saving,
                              onPick: () => _pickPhoto(false),
                              onClear: () => setState(() => _afterPhoto = null),
                            ),
                          ),
                        ],
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        CoachingErrorBanner(message: _error!),
                      ],
                    ],
                  ),
                ),
              ),
              Divider(
                height: 1,
                thickness: 1,
                color: colors.metricPanelBorder.withValues(alpha: 0.45),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.textWarmMuted,
                          minimumSize: const Size(64, 48),
                        ),
                        child: const Text('Hủy'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: FilledButton(
                            onPressed: _saving ? null : _submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: MetaGymTheme.brandOrange,
                              foregroundColor: MetaGymTheme.onPrimary,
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
                            child: Text(
                              _saving ? 'Đang gửi...' : 'Gửi học viên duyệt',
                            ),
                          ),
                        ),
                      ),
                    ],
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

class _OutcomePhotoSlot extends StatelessWidget {
  const _OutcomePhotoSlot({
    required this.label,
    required this.photo,
    required this.disabled,
    required this.onPick,
    required this.onClear,
  });

  final String label;
  final SelectedProgressImage? photo;
  final bool disabled;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final selected = photo;
    return Container(
      height: 104,
      decoration: BoxDecoration(
        color: colors.metricPanelBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected != null ? colors.success : colors.metricPanelBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: selected == null
          ? MetaGymTap(
              onTap: disabled ? null : onPick,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_a_photo_outlined,
                      size: 22,
                      color: colors.primaryText,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Chạm để chọn',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                MetaGymTap(
                  onTap: disabled ? null : onPick,
                  child: Image.memory(selected.bytes, fit: BoxFit.cover),
                ),
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: MetaGymTheme.scrim,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 2,
                  top: 2,
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: 'Xóa ảnh',
                      onPressed: disabled ? null : onClear,
                      style: IconButton.styleFrom(
                        backgroundColor: MetaGymTheme.scrim,
                      ),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 16,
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

class _TerminationRequestDialog extends StatefulWidget {
  const _TerminationRequestDialog();

  @override
  State<_TerminationRequestDialog> createState() =>
      _TerminationRequestDialogState();
}

class _TerminationRequestDialogState extends State<_TerminationRequestDialog> {
  final _reason = TextEditingController();
  bool _invalid = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return AlertDialog(
      backgroundColor: colors.overlayGlass,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
        side: BorderSide(color: colors.liquidGlassBorder, width: 1.1),
      ),
      title: Text(
        'Xin ngừng phụ trách?',
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: TextField(
        key: const Key('termination-request-reason'),
        controller: _reason,
        cursorColor: MetaGymTheme.brandOrange,
        maxLength: 1000,
        maxLines: 3,
        style: TextStyle(color: colors.textPrimary),
        decoration: _adaptiveInputDecoration(
          colors,
          label: 'Lý do',
          errorText: _invalid ? 'Vui lòng nhập lý do.' : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            foregroundColor: colors.textWarmMuted,
            minimumSize: const Size(48, 48),
          ),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          onPressed: () {
            final reason = _reason.text.trim();
            if (reason.isEmpty) {
              setState(() => _invalid = true);
              return;
            }
            Navigator.pop(context, reason);
          },
          style: FilledButton.styleFrom(
            backgroundColor: MetaGymTheme.primary,
            foregroundColor: MetaGymTheme.onPrimary,
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            ),
          ),
          child: const Text('Gửi yêu cầu'),
        ),
      ],
    );
  }
}
