import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/ai/presentation/member_ai_suggestion_detail_page.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/presentation/widgets/ai_formatted_content.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/messaging/data/messaging_service.dart';
import 'package:meta_gym_app/features/training/data/member_self_training_api.dart';
import 'package:meta_gym_app/features/training/data/nutrition_tracking_api.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/member_self_training_page.dart';
import 'package:meta_gym_app/features/training/presentation/nutrition_tracking_page.dart';

/// Màn hình **4.1 Trợ lý AI Coach** (`ai_messages_page.dart (Coach)`) & AI Member.
class AiMessagesPage extends StatelessWidget {
  const AiMessagesPage({
    required this.service,
    required this.conversation,
    this.initialPrompt,
    this.coachMode,
    this.bottomPadding,
    super.key,
  });

  final AiService service;
  final AiConversation conversation;
  final String? initialPrompt;
  final bool? coachMode;
  final double? bottomPadding;

  @override
  Widget build(BuildContext context) {
    final isLight = MetaGymTheme.isLightPalette(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: MetaGymColors.of(context).canvas,
        resizeToAvoidBottomInset: true,
        body: AiMessagesView(
          service: service,
          conversation: conversation,
          initialPrompt: initialPrompt,
          coachMode: coachMode,
          bottomPadding: bottomPadding,
        ),
      ),
    );
  }
}

/// Nội dung giao diện **Trợ lý AI Coach / Member** dùng chung giữa tab nhúng
/// (`AiConversationsPage` ở `CoachHomePage` Tab 2) và màn hình độc lập `AiMessagesPage`.
class AiMessagesView extends StatefulWidget {
  const AiMessagesView({
    required this.service,
    required this.conversation,
    this.initialPrompt,
    this.coachMode,
    this.bottomPadding,
    this.onCreateConversation,
    this.onOpenHistory,
    this.creatingConversation = false,
    this.onConversationCreated,
    this.onActivity,
    this.onRenameConversation,
    super.key,
  });

  final AiService service;
  final AiConversation conversation;
  final String? initialPrompt;
  final bool? coachMode;
  final double? bottomPadding;
  final VoidCallback? onCreateConversation;
  final VoidCallback? onOpenHistory;
  final bool creatingConversation;
  final ValueChanged<AiConversation>? onConversationCreated;
  final VoidCallback? onActivity;
  final VoidCallback? onRenameConversation;

  @override
  State<AiMessagesView> createState() => _AiMessagesViewState();
}

class _AiMessagesViewState extends State<AiMessagesView> {

  AiConversation? _createdConversation;
  AiConversation get _conversation =>
      _createdConversation ?? widget.conversation;
  final _question = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  List<AiMessage> _messages = const [];
  final _savedPlanTitles = <String, String>{};
  final _savedPlanStatuses = <String, String>{};
  final Map<String, String> _savedWorkouts = <String, String>{};
  String? _savingWorkoutMessageId;
  final Set<String> _savedMeals = <String>{};
  final Map<String, ({String date, int count})> _mealSaveProgress = {};
  String? _savingMealMessageId;
  bool _loading = true;
  bool _loadingMore = false;
  bool _sending = false;
  bool _hasMore = false;
  int _page = 1;
  String? _error;
  String? _sendError;
  String? _notice;
  Map<String, Object?>? _pendingAction;
  String? _pendingContent;
  String? _pendingRequestId;

  bool get _isCoachView {
    if (widget.coachMode != null) return widget.coachMode!;
    return optionalProvider<SessionController>(context)?.user?.role ==
        UserRole.coach;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialPrompt != null &&
        widget.initialPrompt!.trim().isNotEmpty) {
      _question.text = widget.initialPrompt!.trim();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void didUpdateWidget(covariant AiMessagesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.conversation.id != widget.conversation.id &&
            _createdConversation?.id != widget.conversation.id) ||
        !identical(oldWidget.service, widget.service)) {
      _createdConversation = null;
      _question.clear();
      _messages = const [];
      _savedPlanTitles.clear();
      _savedPlanStatuses.clear();
      _page = 1;
      _hasMore = false;
      _error = null;
      _sendError = null;
      _notice = null;
      _pendingContent = null;
      _pendingRequestId = null;
      _pendingAction = null;
      _sending = false;
      _load();
    }
  }

  @override
  void dispose() {
    _question.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_conversation.id.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    final targetId = _conversation.id;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final messages = await widget.service.getMessages(targetId, 1);
      if (!mounted || _conversation.id != targetId) return;
      setState(() {
        _messages = messages;
        _page = 1;
        _hasMore = messages.length == 20;
      });
      _scrollToBottom();
    } on ApiException catch (error) {
      if (mounted && _conversation.id == targetId) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted && _conversation.id == targetId) {
        setState(() => _error = 'Không tải được lịch sử AI.');
      }
    } finally {
      if (mounted && _conversation.id == targetId) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadMore() async {
    final targetId = _conversation.id;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final messages = await widget.service.getMessages(targetId, _page + 1);
      if (!mounted || _conversation.id != targetId) return;
      setState(() {
        _messages = [...messages, ..._messages];
        _page++;
        _hasMore = messages.length == 20;
      });
    } on ApiException catch (error) {
      if (mounted && _conversation.id == targetId) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted && _conversation.id == targetId) {
        setState(() => _error = 'Không tải thêm được lịch sử AI.');
      }
    } finally {
      if (mounted && _conversation.id == targetId) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _send([
    String? overrideContent,
    Map<String, Object?>? coachAction,
  ]) async {
    if (_sending) return;
    final content = (overrideContent ?? _question.text).trim();
    if (content.isEmpty || content.length > 10000) {
      setState(() => _sendError = 'Câu hỏi phải dài từ 1 đến 10000 ký tự.');
      return;
    }
    _focusNode.unfocus();
    if (_conversation.id.isEmpty) {
      setState(() {
        _sending = true;
        _sendError = null;
      });
      try {
        final conversation = await widget.service.create();
        if (!mounted) return;
        _createdConversation = conversation;
        widget.onConversationCreated?.call(conversation);
      } on ApiException catch (error) {
        if (mounted) setState(() => _sendError = error.message);
        return;
      } catch (_) {
        if (mounted) {
          setState(() => _sendError = 'Không tạo được hội thoại. Hãy thử lại.');
        }
        return;
      } finally {
        if (mounted) setState(() => _sending = false);
      }
    }
    if (_pendingContent != content ||
        (coachAction != null &&
            jsonEncode(coachAction) != jsonEncode(_pendingAction))) {
      _pendingAction = coachAction;
      _pendingContent = content;
      _pendingRequestId = newClientMessageId();
    }
    final optimisticId = _pendingRequestId!;
    final targetConvId = _conversation.id;
    setState(() {
      _sending = true;
      _sendError = null;
      _notice = null;
      if (_messages.every((m) => m.id != optimisticId)) {
        _messages = [
          ..._messages,
          AiMessage(
            id: optimisticId,
            role: 'USER',
            content: content,
            status: 'PROCESSING',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
        ];
      }
      _question.clear();
    });
    _scrollToBottom();
    try {
      final service = widget.service;
      final answer = _pendingAction != null && service is AiApi
          ? await service.sendCoachAction(
              targetConvId,
              content,
              optimisticId,
              _pendingAction!,
            )
          : await service.sendQuestion(targetConvId, content, optimisticId);
      if (!mounted || _conversation.id != targetConvId) return;
      if (answer.status == 'PROCESSING') {
        setState(() => _notice = 'Yêu cầu đang xử lý. Hãy thử lại sau.');
        return;
      }
      if (!answer.isComplete) {
        setState(() {
          _messages = _messages.where((m) => m.id != optimisticId).toList();
          _question.text = content;
          _pendingContent = content;
          _pendingRequestId = newClientMessageId();
          _sendError = 'Yêu cầu AI đã thất bại. Thử lại sẽ gửi yêu cầu mới.';
        });
        return;
      }
      final reply = answer.reply!;
      setState(() {
        final withoutOptimistic = _messages
            .where((m) => m.id != optimisticId && m.id != answer.requestId)
            .toList();
        _messages = [
          ...withoutOptimistic,
          AiMessage(
            id: answer.requestId,
            role: 'USER',
            content: content,
            status: 'COMPLETED',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          if (withoutOptimistic.every((m) => m.id != reply.id))
            AiMessage(
              id: reply.id,
              role: 'ASSISTANT',
              content: reply.content,
              status: 'COMPLETED',
              createdAt: reply.createdAt,
              workoutSuggestion: reply.workoutSuggestion,
              mealSuggestion: reply.mealSuggestion,
              coachAction: reply.coachAction,
            ),
        ];
        _pendingContent = null;
        _pendingRequestId = null;
        _pendingAction = null;
      });
      _scrollToBottom();
      widget.onActivity?.call();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _messages = _messages.where((m) => m.id != optimisticId).toList();
          _question.text = content;
          if (error.code == 'AI_PROVIDER_ERROR') {
            _pendingRequestId = newClientMessageId();
          }
          _sendError = (error.statusCode == 409 ||
                  error.code == 'DRAFT_CONFLICT' ||
                  error.code == 'REVISION_CONFLICT')
              ? (error.message.isNotEmpty
                  ? error.message
                  : 'Bản nháp tuần này đã được chỉnh sửa hoặc gửi ở nơi khác. Hãy tải lại để tránh ghi đè.')
              : error.code == 'AI_TEMPORARILY_UNAVAILABLE'
              ? 'AI đang quá tải hoặc phản hồi chậm sau các lần thử tự động. Vui lòng thử lại câu hỏi.'
              : error.statusCode == 503
              ? 'Dịch vụ AI chưa sẵn sàng. Vui lòng thử lại sau.'
              : error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _messages = _messages.where((m) => m.id != optimisticId).toList();
          _question.text = content;
          _sendError = 'Không nhận được câu trả lời AI.';
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final reduced = MediaQuery.disableAnimationsOf(context);
      final target = _scrollController.position.maxScrollExtent;
      if (reduced) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: MetaGymTheme.localStateDuration,
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  String _isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  void _prefillRevisionPrompt(String title) {
    final prefix = 'Chỉnh giúp mình "$title": ';
    setState(() {
      _question.text = prefix;
      _question.selection = TextSelection.collapsed(offset: prefix.length);
      _sendError = null;
    });
    _focusNode.requestFocus();
  }

  Future<void> _openWorkoutSuggestionDetail(
    AiMessage message,
    AiWorkoutSuggestion suggestion,
  ) async {
    _focusNode.unfocus();
    final action =
        await MetaGymNavigation.pushOnce<MemberAiSuggestionAction>(
          context,
          MetaGymPageRoute<MemberAiSuggestionAction>(
            builder: (_) => MemberAiSuggestionDetailPage(
              workoutSuggestion: suggestion,
              initialSavedWorkoutDate: _savedWorkouts[message.id],
              onSaveWorkout: (detailCtx) => _addWorkoutToSelfTraining(
                message,
                suggestion,
                hostContext: detailCtx,
              ),
            ),
          ),
        );
    if (!mounted) return;
    if (action == MemberAiSuggestionAction.requestEdit) {
      _prefillRevisionPrompt(suggestion.title);
    }
  }

  Future<void> _openMealSuggestionDetail(
    AiMessage message,
    AiMealSuggestion suggestion,
  ) async {
    _focusNode.unfocus();
    final action =
        await MetaGymNavigation.pushOnce<MemberAiSuggestionAction>(
          context,
          MetaGymPageRoute<MemberAiSuggestionAction>(
            builder: (_) => MemberAiSuggestionDetailPage(
              mealSuggestion: suggestion,
              initialMealSaved: _savedMeals.contains(message.id),
              onSaveMeal: (detailCtx) => _addMealToNutrition(
                message,
                suggestion,
                hostContext: detailCtx,
              ),
            ),
          ),
        );
    if (!mounted) return;
    if (action == MemberAiSuggestionAction.requestEdit) {
      _prefillRevisionPrompt(suggestion.title);
    }
  }

  Future<String?> _addWorkoutToSelfTraining(
    AiMessage message,
    AiWorkoutSuggestion suggestion, {
    BuildContext? hostContext,
  }) async {
    if (_savingWorkoutMessageId != null) return null;
    final apiClient = optionalProvider<ApiClient>(context);
    if (apiClient == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Không tìm thấy kết nối để lưu lịch tập.'),
          ),
        );
      return null;
    }

    final sheetParentContext =
        (hostContext != null && hostContext.mounted) ? hostContext : context;
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final todayIso = _isoDate(now);
    final tomorrowIso = _isoDate(now.add(const Duration(days: 1)));
    final isLight = MetaGymTheme.isLightPalette(context);
    final colors = _resolveColors(context);

    final selectedDate = await MetaGymNavigation.showSheetOnce<String>(
      context: sheetParentContext,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
          child: Material(
            color: isLight ? colors.surface : colors.overlayGlass,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
              side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.borderStrong,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: colors.chipActiveBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: MetaGymTheme.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.fitness_center_rounded,
                          color: MetaGymTheme.primary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Đưa vào lịch tự tập',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Chọn ngày bạn muốn thêm "${suggestion.title}" (${suggestion.exercises.length} bài tập):',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _WorkoutDateOptionTile(
                    key: const Key('ai-workout-pick-today'),
                    colors: colors,
                    icon: Icons.today_rounded,
                    accent: MetaGymTheme.primary,
                    label: 'Hôm nay ($todayIso)',
                    onTap: () => Navigator.of(sheetCtx).pop(todayIso),
                  ),
                  const SizedBox(height: 8),
                  _WorkoutDateOptionTile(
                    key: const Key('ai-workout-pick-tomorrow'),
                    colors: colors,
                    icon: Icons.event_rounded,
                    accent: MetaGymTheme.primary,
                    label: 'Ngày mai ($tomorrowIso)',
                    onTap: () => Navigator.of(sheetCtx).pop(tomorrowIso),
                  ),
                  const SizedBox(height: 8),
                  _WorkoutDateOptionTile(
                    colors: colors,
                    icon: Icons.calendar_month_rounded,
                    accent: colors.reflection,
                    label: 'Chọn ngày khác…',
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: sheetCtx,
                        initialDate: now,
                        firstDate: now.subtract(const Duration(days: 1)),
                        lastDate: now.add(const Duration(days: 90)),
                      );
                      if (sheetCtx.mounted) {
                        Navigator.of(sheetCtx)
                            .pop(picked == null ? null : _isoDate(picked));
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!mounted || selectedDate == null) return null;
    setState(() => _savingWorkoutMessageId = message.id);
    try {
      final saved = await MemberSelfTrainingApi(apiClient).createSession(
        day: selectedDate,
        title: suggestion.title,
        startTime: '18:00',
        notes: suggestion.notes,
        deduplicate: true,
        exercises: suggestion.exercises
            .map((e) => e.toSelfTrainingExercise())
            .toList(),
      );
      if (!mounted) return selectedDate;
      setState(() {
        _savedWorkouts[message.id] = selectedDate;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              saved.alreadyExists
                  ? 'Buổi tập đã có trong lịch ngày $selectedDate. Không thêm bản trùng.'
                  : 'Đã thêm "${suggestion.title}" vào lịch tập ngày $selectedDate.',
            ),
            action: SnackBarAction(
              label: 'Xem lịch tập',
              onPressed: () {
                final page = MetaGymPageRoute<void>(
                  builder: (_) => MemberSelfTrainingPage(
                    api: MemberSelfTrainingApi(apiClient),
                    initialDate: DateTime.parse(selectedDate),
                  ),
                );
                if (hostContext != null && hostContext.mounted) {
                  Navigator.of(hostContext).pushReplacement(page);
                } else {
                  MetaGymNavigation.pushOnce(context, page);
                }
              },
            ),
          ),
        );
      return selectedDate;
    } on ApiException catch (error) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
      return null;
    } catch (_) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Không lưu được buổi tập lúc này.')),
        );
      return null;
    } finally {
      if (mounted) setState(() => _savingWorkoutMessageId = null);
    }
  }

  Future<bool> _addMealToNutrition(
    AiMessage message,
    AiMealSuggestion suggestion, {
    BuildContext? hostContext,
  }) async {
    if (_savingMealMessageId != null) return false;
    final apiClient = optionalProvider<ApiClient>(context);
    if (apiClient == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Không tìm thấy kết nối để lưu thực đơn dinh dưỡng.'),
          ),
        );
      return false;
    }

    setState(() => _savingMealMessageId = message.id);
    try {
      final trackingApi = NutritionTrackingApi(apiClient);
      final now = DateTime.now().toUtc().add(const Duration(hours: 7));
      final progress = _mealSaveProgress[message.id];
      final datePrefix = progress?.date ?? _isoDate(now);
      var savedCount = progress?.count ?? 0;
      var reusedCount = 0;
      String timeForMeal(String mealType) => switch (mealType) {
        'BREAKFAST' => '07:30:00+07:00',
        'LUNCH' => '12:00:00+07:00',
        'SNACK' => '16:30:00+07:00',
        'DINNER' => '19:30:00+07:00',
        _ => '12:00:00+07:00',
      };
      // Resume a partially saved menu without resending confirmed entries.
      for (var index = savedCount; index < suggestion.meals.length; index++) {
        final meal = suggestion.meals[index];
        final alreadyExists = await trackingApi.add({
          'aiImport': {'messageId': message.id, 'mealIndex': index},
          'eatenAt': '${datePrefix}T${timeForMeal(meal.mealType)}',
          'mealType': meal.mealType,
          'mealName': meal.mealName,
          'quantity': 1,
          'unit': 'phần',
          'estimatedCalories': meal.estimatedCalories,
          if (meal.notes.isNotEmpty) 'notes': meal.notes,
        });
        if (alreadyExists) reusedCount++;
        savedCount++;
        _mealSaveProgress[message.id] = (date: datePrefix, count: savedCount);
      }
      if (!mounted) return true;
      setState(() => _savedMeals.add(message.id));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              reusedCount == suggestion.meals.length
                  ? 'Các bữa ăn từ thẻ này đã có trong nhật ký hôm nay. Không thêm bản trùng.'
                  : 'Đã lưu ${suggestion.meals.length} bữa ăn vào nhật ký Dinh dưỡng hôm nay.',
            ),
            action: SnackBarAction(
              label: 'Xem dinh dưỡng',
              onPressed: () {
                final page = MetaGymPageRoute<void>(
                  builder: (_) => NutritionTrackingPage(
                    api: trackingApi,
                    initialDate: DateTime.parse(datePrefix),
                  ),
                );
                if (hostContext != null && hostContext.mounted) {
                  Navigator.of(hostContext).pushReplacement(page);
                } else {
                  MetaGymNavigation.pushOnce(context, page);
                }
              },
            ),
          ),
        );
      return true;
    } on ApiException catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
      return false;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Không lưu được thực đơn vào dinh dưỡng lúc này.'),
          ),
        );
      return false;
    } finally {
      if (mounted) setState(() => _savingMealMessageId = null);
    }
  }

  String _formatTimeLabel(String raw) {
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return '';
    final local = parsed.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  MetaGymColors _resolveColors(BuildContext context) {
    final isLight = MetaGymTheme.isLightPalette(context);
    return Theme.of(context).extension<MetaGymColors>() ??
        (isLight ? MetaGymColors.light : MetaGymColors.dark);
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MetaGymTheme.isLightPalette(context);
    final colors = _resolveColors(context);
    final isCoach = _isCoachView;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    final isEmptyIntro = !_loading && _messages.isEmpty && _error == null;
    final chatChildren = <Widget>[
      if (isEmptyIntro)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildCompanionCard(colors, isLight: isLight, isCoach: isCoach),
            const SizedBox(height: 10),
            _buildEmptyChatCard(colors, isLight: isLight, isCoach: isCoach),
          ],
        )
      else ...[
        _buildCompanionCard(colors, isLight: isLight, isCoach: isCoach),
        const SizedBox(height: 10),
        if (_loading)
          MetaGymGlassCard(
            solid: false,
            padding: const EdgeInsets.all(16),
            child: const MetaGymCardStackSkeleton(lineCount: 3),
          )
        else ...[
          if (_error != null) ...[
            _buildErrorBanner(colors, isLight: isLight),
            const SizedBox(height: 12),
          ],
          if (_hasMore)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Center(
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _loadingMore ? null : _loadMore,
                  child: Text(
                    _loadingMore ? 'Đang tải…' : 'Tải thêm',
                    style: TextStyle(
                      color: colors.primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          for (final message in _messages)
            _buildMessageItem(
              context,
              colors: colors,
              isLight: isLight,
              isCoach: isCoach,
              message: message,
            ),
          if (_sending)
            _buildThinkingIndicator(colors: colors, isLight: isLight),
        ],
      ],
    ];

    return Stack(
      fit: StackFit.expand,
      children: [
        const MetaGymBackground(),
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(context, colors, isLight: isLight),
              Expanded(
                child: RefreshIndicator(
                  color: MetaGymTheme.primary,
                  backgroundColor: isLight ? colors.surface : colors.overlayGlass,
                  onRefresh: _load,
                  child: ListView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 16),
                    children: chatChildren,
                  ),
                ),
              ),
              _buildComposerDock(
                context,
                colors: colors,
                isLight: isLight,
                isCoach: isCoach,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyChatCard(
    MetaGymColors colors, {
    required bool isLight,
    required bool isCoach,
  }) {
    return MetaGymHeroGlassCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.chipActiveBg,
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              border: Border.all(
                color: MetaGymTheme.primary.withValues(alpha: 0.35),
              ),
            ),
            alignment: Alignment.center,
            child: MetaGymIcon(
              MetaGymIcons.emptyAiChat,
              size: 24,
              color: isLight ? colors.primaryText : MetaGymTheme.primary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Chưa có câu hỏi nào.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isCoach
                ? 'Bạn có thể mô tả yêu cầu tự nhiên để lập hoặc chỉnh giáo án tập luyện và thực đơn theo hồ sơ học viên.'
                : 'Hỏi về lịch tập, kỹ thuật động tác hoặc thực đơn phù hợp với mục tiêu của bạn.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoachAction(
    AiMessage message, {
    required MetaGymColors colors,
    required bool isLight,
  }) {
    final action = message.coachAction!;
    final actionType = action['type'] as String?;
    final latest = _messages
        .where((m) => m.role == 'ASSISTANT' && m.coachAction != null)
        .lastOrNull;
    final enabled = !_sending && latest?.id == message.id;
    final client = widget.service is AiApi
        ? (widget.service as AiApi).client
        : optionalProvider<ApiClient>(context);
    final members = (action['members'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final results = (action['results'] as List? ?? const [])
        .whereType<Map>()
        .map((r) => Map<String, dynamic>.from(r))
        .toList();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (action['memberName'] != null) ...[
            _CoachContextBar(
              memberName: action['memberName'] as String,
              actionType: actionType,
              colors: colors,
            ),
            const SizedBox(height: 8),
          ],
          if (actionType == 'SELECT_KIND')
            MetaGymGlassCard(
              solid: false,
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CHỌN LOẠI GIÁO ÁN',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final kinds = [
                        (
                          key: 'TRAINING',
                          label: 'Tập luyện',
                          icon: Icons.fitness_center_rounded,
                          accent: MetaGymTheme.primary,
                        ),
                        (
                          key: 'NUTRITION',
                          label: 'Dinh dưỡng',
                          icon: Icons.restaurant_menu_rounded,
                          accent: colors.success,
                        ),
                        (
                          key: 'BOTH',
                          label: 'Cả hai',
                          icon: Icons.layers_rounded,
                          accent: colors.info,
                        ),
                      ];
                      final scaledFont = MediaQuery.textScalerOf(
                        context,
                      ).scale(13);
                      if (constraints.maxWidth >= 270 && scaledFont <= 15.5) {
                        return Row(
                          children: [
                            for (var i = 0; i < kinds.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              Expanded(
                                child: Material(
                                  color: colors.metricPanelBg,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      MetaGymTheme.radiusInput,
                                    ),
                                    side: BorderSide(
                                      color: enabled
                                          ? kinds[i].accent.withValues(
                                              alpha: 0.55,
                                            )
                                          : colors.border,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: MetaGymTap(
                                    onTap: enabled
                                        ? () => _send(
                                            'Tạo giáo án ${kinds[i].label.toLowerCase()}',
                                            {
                                              'type': 'SET_KIND',
                                              'kind': kinds[i].key,
                                            },
                                          )
                                        : null,
                                    borderRadius: BorderRadius.circular(
                                      MetaGymTheme.radiusInput,
                                    ),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 60,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 8,
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              kinds[i].icon,
                                              size: 18,
                                              color: enabled
                                                  ? kinds[i].accent
                                                  : colors.textSecondary,
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              kinds[i].label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: enabled
                                                    ? colors.textPrimary
                                                    : colors.textSecondary,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      }
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final kind in kinds)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: enabled
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                                backgroundColor: colors.metricPanelBg,
                                minimumSize: const Size(0, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                side: BorderSide(
                                  color: enabled
                                      ? kind.accent.withValues(alpha: 0.55)
                                      : colors.border,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    MetaGymTheme.radiusInput,
                                  ),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: enabled
                                  ? () => _send(
                                      'Tạo giáo án ${kind.label.toLowerCase()}',
                                      {'type': 'SET_KIND', 'kind': kind.key},
                                    )
                                  : null,
                              icon: Icon(
                                kind.icon,
                                size: 18,
                                color: enabled
                                    ? kind.accent
                                    : colors.textSecondary,
                              ),
                              label: Text(kind.label),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          if (actionType == 'SELECT_STUDENT')
            _CoachStudentPickerCard(
              members: members,
              enabled: enabled,
              colors: colors,
              onSelect: (member) => _send(
                'Chọn học viên: ${member['memberName']}',
                {
                  'type': 'SELECT_STUDENT',
                  'memberId': member['memberId'],
                },
              ),
            ),
          if (actionType == 'SELECT_WEEK')
            Builder(
              builder: (context) {
                final weekOptions =
                    ((action['weekOptions'] ?? action['options']) as List? ??
                            const [])
                        .whereType<Map>()
                        .map((o) => Map<String, dynamic>.from(o))
                        .toList();
                return MetaGymGlassCard(
                  key: const Key('coach-ai-select-week-card'),
                  solid: false,
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CHỌN TUẦN ÁP DỤNG',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (weekOptions.isEmpty)
                        Text(
                          'Không có tuần khả dụng.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final opt in weekOptions)
                              Builder(
                                builder: (context) {
                                  final weekStart =
                                      (opt['weekStart'] as String? ?? '').trim();
                                  final rawLabel =
                                      (opt['label'] as String? ?? '').trim();
                                  final label = rawLabel.isNotEmpty
                                      ? rawLabel
                                      : (weekStart.isNotEmpty
                                          ? 'Tuần ${WeeklyPlanDates.formatRangeVi(weekStart)}'
                                          : 'Chọn tuần');
                                  return OutlinedButton.icon(
                                    key: Key(
                                      'coach-ai-week-option-$weekStart',
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: enabled
                                          ? colors.textPrimary
                                          : colors.textSecondary,
                                      backgroundColor: colors.metricPanelBg,
                                      minimumSize: const Size(0, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      side: BorderSide(
                                        color: enabled
                                            ? MetaGymTheme.primary.withValues(
                                                alpha: 0.5,
                                              )
                                            : colors.border,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          MetaGymTheme.radiusInput,
                                        ),
                                      ),
                                    ),
                                    onPressed: enabled && weekStart.isNotEmpty
                                        ? () => _send(label, {
                                            'type': 'SELECT_WEEK',
                                            'weekStart': weekStart,
                                          })
                                        : null,
                                    icon: Icon(
                                      Icons.date_range_rounded,
                                      size: 16,
                                      color: enabled
                                          ? MetaGymTheme.primary
                                          : colors.textSecondary,
                                    ),
                                    label: Text(
                                      label,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          if (actionType == 'PLAN_RESULTS') ...[
            for (var i = 0; i < results.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _CoachPlanResultCard(
                key: ValueKey('coach-ai-result-${results[i]['id']}'),
                result: {
                  ...results[i],
                  if (results[i]['memberName'] == null &&
                      action['memberName'] != null)
                    'memberName': action['memberName'],
                  if (results[i]['weekStart'] == null &&
                      action['weekStart'] != null)
                    'weekStart': action['weekStart'],
                  if (_savedPlanTitles.containsKey(results[i]['id']))
                    'title': _savedPlanTitles[results[i]['id']],
                  if (_savedPlanStatuses.containsKey(results[i]['id']))
                    'status': _savedPlanStatuses[results[i]['id']],
                },
                colors: colors,
                isLight: isLight,
                onTap: client == null
                    ? null
                    : () async {
                        _focusNode.unfocus();
                        final id = results[i]['id'] as String;
                        await MetaGymNavigation.pushOnce<void>(
                          context,
                          MetaGymPageRoute<void>(
                            builder: (_) => CoachAiPlanResultPage(
                              client: client,
                              resultId: id,
                              onTitleSaved: (title) {
                                if (!mounted) return;
                                setState(() {
                                  _savedPlanTitles[id] = title;
                                });
                              },
                              onDraftUpdated: (title, status) {
                                if (!mounted) return;
                                setState(() {
                                  _savedPlanTitles[id] = title;
                                  _savedPlanStatuses[id] = status;
                                });
                              },
                            ),
                          ),
                        );
                        if (mounted) widget.onActivity?.call();
                      },
              ),
            ],
          ],
          if (enabled) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: colors.textSecondary,
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                onPressed: () =>
                    _send('Kết thúc tác vụ giáo án', {'type': 'STOP'}),
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text(
                  'Hỏi nội dung khác',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors, {
    required bool isLight,
  }) {
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    final titleRow = Text(
      widget.conversation.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
      child: Row(
        children: [
          if (widget.onOpenHistory != null) ...[
            MetaGymCircleIconButton(
              key: const Key('ai-open-history'),
              svgAsset: MetaGymIcons.commonMenu,
              icon: Icons.menu_rounded,
              tooltip: 'Lịch sử hội thoại',
              onTap: widget.onOpenHistory,
            ),
            const SizedBox(width: 8),
          ] else if (canPop) ...[
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonBack,
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Quay lại',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 8),
          ] else ...[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: isLight ? colors.surface : colors.liquidGlass,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isLight
                      ? colors.border
                      : MetaGymTheme.primary.withValues(alpha: 0.35),
                ),
                boxShadow: [
                  BoxShadow(
                    color: MetaGymTheme.primary.withValues(alpha: 0.16),
                    blurRadius: 12,
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: const MetaGymIcon(MetaGymIcons.appIconMark, size: 40),
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: widget.onRenameConversation == null
                ? titleRow
                : InkWell(
                    key: const Key('ai-rename-current'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: widget.onRenameConversation,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: titleRow),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.edit_outlined,
                              size: 15,
                              color: colors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          if (widget.onCreateConversation != null) ...[
            const SizedBox(width: 8),
            MetaGymCircleIconButton(
              svgAsset: MetaGymIcons.commonAdd,
              icon: Icons.add_rounded,
              tooltip: 'Hội thoại AI mới',
              onTap: widget.creatingConversation
                  ? null
                  : widget.onCreateConversation,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompanionCard(
    MetaGymColors colors, {
    required bool isLight,
    required bool isCoach,
  }) {
    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: colors.metricPanelBg,
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
              border: Border.all(
                color: isLight
                    ? colors.metricPanelBorder
                    : MetaGymTheme.primary.withValues(alpha: 0.28),
              ),
            ),
            child: Image.asset(
              'assets/images/mascot/meta_kong_hero.webp',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Icon(
                Icons.auto_awesome_rounded,
                color: colors.primaryText,
                size: 24,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isCoach
                      ? 'Meta Kong · Trợ lý Huấn luyện AI'
                      : 'Meta Kong · Trợ lý AI Meta Gym',
                  style: TextStyle(
                    color: colors.primaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isCoach
                      ? 'Hỗ trợ gợi ý bài tập thay thế an toàn chấn thương và gợi ý định lượng món ăn theo kcal cho học viên.'
                      : 'Nội dung AI chỉ để tham khảo; không thay thế tư vấn y tế hoặc huấn luyện cá nhân.',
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
    );
  }

  Widget _buildErrorBanner(MetaGymColors colors, {required bool isLight}) {
    final bg = isLight
        ? colors.error.withValues(alpha: 0.08)
        : Color.alphaBlend(colors.error.withValues(alpha: 0.14), colors.surface);
    final border = colors.error.withValues(alpha: isLight ? 0.35 : 0.45);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: colors.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                height: 1.35,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _messages.isEmpty ? _load : _loadMore,
            child: Text(
              'Thử lại',
              style: TextStyle(
                color: colors.primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageItem(
    BuildContext context, {
    required MetaGymColors colors,
    required bool isLight,
    required bool isCoach,
    required AiMessage message,
  }) {
    final isAssistant = message.role == 'ASSISTANT';
    final timeLabel = _formatTimeLabel(message.createdAt);

    if (!isAssistant) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.80,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  color: MetaGymTheme.brandOrangeAccessible,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(4),
                  ),
                ),
                child: Text(
                  message.content,
                  style: const TextStyle(
                    color: MetaGymTheme.onPrimary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ),
            ),
            if (timeLabel.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                timeLabel,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ],
          ],
        ),
      );
    }

    final displayBody = message.status != 'COMPLETED'
        ? 'Phản hồi chưa hoàn tất.'
        : message.content;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _buildAiAvatar(isLight),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.82,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isLight ? colors.surface : colors.liquidGlass,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(18),
                        topRight: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                        bottomLeft: Radius.circular(4),
                      ),
                      border: Border.all(
                        color: isLight
                            ? colors.border
                            : colors.liquidGlassBorder,
                      ),
                      boxShadow: isLight
                          ? const [
                              BoxShadow(
                                color: Color(0x0D0F172A),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isCoach ? 'Trợ lý AI Coach' : 'Trợ lý AI Meta Gym',
                          style: TextStyle(
                            color: colors.primaryText,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        AiFormattedContent(
                          text: displayBody,
                          textColor: colors.textPrimary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!isCoach &&
                    message.status == 'COMPLETED' &&
                    message.workoutSuggestion != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _WorkoutSuggestionCard(
                      key: const Key('ai-open-workout-detail'),
                      suggestion: message.workoutSuggestion!,
                      colors: colors,
                      isLight: isLight,
                      savedDate: _savedWorkouts[message.id],
                      onOpenDetail: () => _openWorkoutSuggestionDetail(
                        message,
                        message.workoutSuggestion!,
                      ),
                    ),
                  ),
                if (!isCoach &&
                    message.status == 'COMPLETED' &&
                    message.mealSuggestion != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _MealSuggestionCard(
                      key: const Key('ai-open-meal-detail'),
                      suggestion: message.mealSuggestion!,
                      colors: colors,
                      isLight: isLight,
                      isSaved: _savedMeals.contains(message.id),
                      onOpenDetail: () => _openMealSuggestionDetail(
                        message,
                        message.mealSuggestion!,
                      ),
                    ),
                  ),
                if (isCoach &&
                    message.status == 'COMPLETED' &&
                    message.coachAction != null)
                  _buildCoachAction(message, colors: colors, isLight: isLight),
                if (timeLabel.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    timeLabel,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiAvatar(bool isLight) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        gradient: isLight
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFEBE3), Color(0xFFFFDED2)],
              )
            : null,
        color: isLight ? null : const Color(0xFF261E1A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: MetaGymTheme.primary.withValues(alpha: isLight ? 0.42 : 0.45),
        ),
      ),
      alignment: Alignment.center,
      child: const MetaGymIcon(MetaGymIcons.navAiEmblem, size: 18),
    );
  }

  Widget _buildThinkingIndicator({
    required MetaGymColors colors,
    required bool isLight,
  }) {
    final reducedMotion =
        MetaGymTheme.isFlutterTestEnvironment ||
        MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildAiAvatar(isLight),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isLight ? colors.surface : colors.liquidGlass,
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                border: Border.all(
                  color: isLight ? colors.border : colors.liquidGlassBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (reducedMotion)
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 14,
                      color: colors.primaryText,
                    )
                  else
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: MetaGymTheme.primary,
                      ),
                    ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Meta Kong đang phân tích…',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComposerBanner({
    required MetaGymColors colors,
    required bool isLight,
    required bool isError,
    required String message,
    required bool canRetry,
  }) {
    final accent = isError ? colors.error : colors.info;
    final bg = isLight
        ? accent.withValues(alpha: 0.09)
        : Color.alphaBlend(accent.withValues(alpha: 0.14), colors.surface);
    final border = accent.withValues(alpha: isLight ? 0.35 : 0.45);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  isError
                      ? Icons.error_outline_rounded
                      : Icons.hourglass_top_rounded,
                  size: 16,
                  color: accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: isError ? colors.error : colors.textPrimary,
                    fontSize: 13.5,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          if (canRetry) ...[
            const SizedBox(height: 4),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              onPressed: _sending ? null : _send,
              child: Text(
                'Thử lại câu hỏi',
                style: TextStyle(
                  color: colors.primaryText,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComposerDock(
    BuildContext context, {
    required MetaGymColors colors,
    required bool isLight,
    required bool isCoach,
  }) {
    final media = MediaQuery.of(context);
    final navPadding = widget.bottomPadding;
    final viewInsetBottom = media.viewInsets.bottom;
    final resolvedBottomPadding = navPadding != null
        ? math.max(0.0, navPadding - viewInsetBottom)
        : media.padding.bottom + 12.0;
    final gutter = media.size.width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.canvas.withValues(alpha: 0.0),
            colors.canvas.withValues(alpha: 0.90),
            colors.canvas.withValues(alpha: 0.98),
          ],
          stops: const [0.0, 0.25, 1.0],
        ),
      ),
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, resolvedBottomPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_sendError != null)
            _buildComposerBanner(
              colors: colors,
              isLight: isLight,
              isError: true,
              message: _sendError!,
              canRetry: _question.text.trim().isNotEmpty,
            ),
          if (_notice != null)
            _buildComposerBanner(
              colors: colors,
              isLight: isLight,
              isError: false,
              message: _notice!,
              canRetry: _question.text.trim().isNotEmpty,
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            decoration: BoxDecoration(
              color: isLight
                  ? colors.surface
                  : MetaGymTheme.isBlurReducedOf(context)
                  ? MetaGymTheme.paletteOf(context).surfaceSolid
                  : const Color(0xCC1E1A17),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: isLight ? colors.border : colors.liquidGlassBorder,
                width: 1.0,
              ),
              boxShadow: isLight
                  ? const [
                      BoxShadow(
                        color: Color(0x0F0F172A),
                        blurRadius: 10,
                        offset: Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _question,
                    focusNode: _focusNode,
                    maxLength: 10000,
                    minLines: 1,
                    maxLines: 3,
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: isCoach
                          ? 'Hỏi AI về giáo trình, kỹ thuật...'
                          : 'Nhập câu hỏi cho Trợ lý AI...',
                      hintStyle: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                      ),
                      counterText: '',
                      filled: false,
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 8,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Hỏi AI',
                  child: Semantics(
                    button: true,
                    label: 'Hỏi AI',
                    child: Material(
                      color: _sending
                          ? MetaGymTheme.primary.withValues(alpha: 0.5)
                          : MetaGymTheme.brandOrangeAccessible,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      child: MetaGymTap(
                        onTap: _sending ? null : _send,
                        borderRadius: BorderRadius.circular(20),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 64,
                            minHeight: 40,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Center(
                              child: Text(
                                _sending ? 'Đang hỏi…' : 'Hỏi AI',
                                maxLines: 1,
                                style: const TextStyle(
                                  color: MetaGymTheme.onPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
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

class _WorkoutDateOptionTile extends StatelessWidget {
  const _WorkoutDateOptionTile({
    required this.colors,
    required this.icon,
    required this.accent,
    required this.label,
    required this.onTap,
    super.key,
  });

  final MetaGymColors colors;
  final IconData icon;
  final Color accent;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(MetaGymTheme.radiusInput);
    return Material(
      color: colors.metricPanelBg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.metricPanelBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: MetaGymTap(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(icon, color: accent, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CoachContextBar extends StatelessWidget {
  const _CoachContextBar({
    required this.memberName,
    required this.actionType,
    required this.colors,
  });

  final String memberName;
  final String? actionType;
  final MetaGymColors colors;

  @override
  Widget build(BuildContext context) {
    final badge = switch (actionType) {
      'AWAIT_INFORMATION' => (
        label: 'Cần bổ sung',
        tone: CoachingPillTone.amber,
      ),
      'PLAN_RESULTS' => (label: 'Đề xuất AI', tone: CoachingPillTone.info),
      _ => null,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.metricPanelBg,
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
        border: Border.all(color: colors.metricPanelBorder),
      ),
      child: Row(
        children: [
          CoachingAvatar(fullName: memberName, size: 26, round: true),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Học viên: $memberName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (badge != null) ...[
            const SizedBox(width: 8),
            CoachingPill(label: badge.label, tone: badge.tone),
          ],
        ],
      ),
    );
  }
}

class _CoachStudentPickerCard extends StatefulWidget {
  const _CoachStudentPickerCard({
    required this.members,
    required this.enabled,
    required this.colors,
    required this.onSelect,
  });

  final List<Map<String, dynamic>> members;
  final bool enabled;
  final MetaGymColors colors;
  final ValueChanged<Map<String, dynamic>> onSelect;

  @override
  State<_CoachStudentPickerCard> createState() =>
      _CoachStudentPickerCardState();
}

class _CoachStudentPickerCardState extends State<_CoachStudentPickerCard> {
  final TextEditingController _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    if (widget.members.isEmpty) {
      return MetaGymGlassCard(
        solid: false,
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
        padding: const EdgeInsets.all(16),
        child: Column(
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
                MetaGymIcons.emptyCoach,
                size: 22,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Chưa có học viên đang hoạt động',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Chỉ học viên có quan hệ phụ trách đang hoạt động mới xuất hiện tại đây.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ),
      );
    }

    final query = _filter.text.trim().toLowerCase();
    final filtered = widget.members.where((m) {
      if (query.isEmpty) return true;
      final name = (m['memberName'] as String? ?? '').toLowerCase();
      return name.contains(query);
    }).toList();
    final showSearch = widget.enabled && widget.members.length > 5;

    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'CHỌN HỌC VIÊN PHỤ TRÁCH',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CoachingPill(
                label: '${widget.members.length} học viên',
                tone: CoachingPillTone.neutral,
              ),
            ],
          ),
          if (showSearch) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _filter,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: colors.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Tìm tên học viên…',
                hintStyle: TextStyle(color: colors.textSecondary, fontSize: 14),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: colors.textSecondary,
                  size: 18,
                ),
                filled: true,
                fillColor: colors.metricPanelBg,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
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
                  borderSide: BorderSide(color: colors.focus, width: 2),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Không tìm thấy học viên phù hợp.',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            )
          else
            for (var i = 0; i < filtered.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              Material(
                color: colors.metricPanelBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                  side: BorderSide(
                    color: widget.enabled
                        ? colors.metricPanelBorder
                        : colors.border,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: MetaGymTap(
                  onTap: widget.enabled
                      ? () => widget.onSelect(filtered[i])
                      : null,
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          CoachingAvatar(
                            fullName: filtered[i]['memberName'] as String,
                            size: 34,
                            round: true,
                            paletteIndex: i % 3,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              filtered[i]['memberName'] as String,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.enabled
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: widget.enabled
                                ? colors.primaryText
                                : colors.textSecondary,
                          ),
                        ],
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
}

class _CoachPlanResultCard extends StatelessWidget {
  const _CoachPlanResultCard({
    required this.result,
    required this.colors,
    required this.isLight,
    required this.onTap,
    super.key,
  });

  final Map<String, dynamic> result;
  final MetaGymColors colors;
  final bool isLight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isTraining = result['kind'] == 'TRAINING';
    final accent = isTraining
        ? (isLight ? colors.primaryText : MetaGymTheme.primary)
        : colors.success;
    final kindLabel = isTraining
        ? 'Giáo án tập luyện'
        : 'Giáo án dinh dưỡng';
    final rawStatus = (result['status'] as String? ?? 'OPEN').toUpperCase();
    final (statusLabel, statusTone) = switch (rawStatus) {
      'PUBLISHED' || 'SENT' => ('Đã gửi', CoachingPillTone.green),
      'PROPOSED' => ('Đề xuất AI', CoachingPillTone.neutral),
      'SUPERSEDED' => ('Đã cũ', CoachingPillTone.neutral),
      _ => ('Bản nháp', CoachingPillTone.amber),
    };
    final weekStart = (result['weekStart'] as String? ?? '').trim();
    final weekRange =
        weekStart.isNotEmpty ? WeeklyPlanDates.formatRangeVi(weekStart) : '';
    final memberName = (result['memberName'] as String? ?? '').trim();
    final sources = (result['sources'] as List? ?? const []);
    final footerText = switch (rawStatus) {
      'PUBLISHED' || 'SENT' => 'Đã gửi cho học viên • Xem lại',
      'PROPOSED' => 'Chưa lưu vào bản nháp',
      'SUPERSEDED' => 'Bản nháp đã cũ • Mở để xem',
      _ => 'Mở bản nháp tuần • Chỉnh sửa & gửi',
    };

    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
      borderColor: accent.withValues(alpha: isLight ? 0.35 : 0.42),
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isLight ? 0.12 : 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.36),
                  ),
                ),
                alignment: Alignment.center,
                child: MetaGymIcon(
                  isTraining
                      ? MetaGymIcons.actionCoachPlans
                      : MetaGymIcons.actionNutrition,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          kindLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        CoachingPill(
                          label: statusLabel,
                          tone: statusTone,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      result['title'] as String? ?? kindLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (memberName.isNotEmpty ||
              weekRange.isNotEmpty ||
              sources.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (memberName.isNotEmpty)
                  Text(
                    memberName,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (weekRange.isNotEmpty)
                  Text(
                    'Tuần $weekRange',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                if (sources.isNotEmpty)
                  Text(
                    '${sources.length} nguồn tham khảo',
                    style: TextStyle(
                      color: colors.info,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Divider(color: colors.border.withValues(alpha: 0.7), height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  footerText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Xem chi tiết',
                style: TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 18, color: accent),
            ],
          ),
        ],
      ),
    );
  }
}

class _WorkoutSuggestionCard extends StatelessWidget {
  const _WorkoutSuggestionCard({
    required this.suggestion,
    required this.colors,
    required this.isLight,
    required this.onOpenDetail,
    this.savedDate,
    super.key,
  });

  final AiWorkoutSuggestion suggestion;
  final MetaGymColors colors;
  final bool isLight;
  final String? savedDate;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final isSaved = savedDate != null;
    final accent = isSaved
        ? colors.success
        : (isLight ? colors.primaryText : MetaGymTheme.primary);
    final summary = suggestion.exercises
        .take(3)
        .map((e) => e.name)
        .join(' · ');

    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
      borderColor: accent.withValues(alpha: isLight ? 0.35 : 0.42),
      padding: const EdgeInsets.all(14),
      onTap: onOpenDetail,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isLight ? 0.12 : 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.36),
                  ),
                ),
                alignment: Alignment.center,
                child: const MetaGymIcon(
                  MetaGymIcons.actionCoachPlans,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gợi ý tập luyện',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      suggestion.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              CoachingPill(
                label: isSaved
                    ? 'Đã thêm'
                    : '${suggestion.exercises.length} bài',
                tone: isSaved ? CoachingPillTone.green : CoachingPillTone.amber,
              ),
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textWarmMuted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Divider(color: colors.border.withValues(alpha: 0.7), height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  isSaved
                      ? 'Đã lưu vào lịch ($savedDate)'
                      : 'Xem chi tiết & quyết định',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Xem chi tiết',
                style: TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 18, color: accent),
            ],
          ),
        ],
      ),
    );
  }
}

class _MealSuggestionCard extends StatelessWidget {
  const _MealSuggestionCard({
    required this.suggestion,
    required this.colors,
    required this.isLight,
    required this.isSaved,
    required this.onOpenDetail,
    super.key,
  });

  final AiMealSuggestion suggestion;
  final MetaGymColors colors;
  final bool isLight;
  final bool isSaved;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final accent = colors.success;
    final summary = suggestion.meals
        .take(3)
        .map((m) => m.mealTypeLabel)
        .join(' · ');

    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
      borderColor: accent.withValues(alpha: isLight ? 0.35 : 0.42),
      padding: const EdgeInsets.all(14),
      onTap: onOpenDetail,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isLight ? 0.12 : 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.36),
                  ),
                ),
                alignment: Alignment.center,
                child: const MetaGymIcon(
                  MetaGymIcons.actionNutrition,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gợi ý dinh dưỡng',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      suggestion.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              CoachingPill(
                label: isSaved ? 'Đã thêm' : '${suggestion.totalCalories} kcal',
                tone: CoachingPillTone.green,
              ),
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textWarmMuted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Divider(color: colors.border.withValues(alpha: 0.7), height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  isSaved
                      ? 'Đã lưu vào nhật ký hôm nay'
                      : 'Xem chi tiết & quyết định',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Xem chi tiết',
                style: TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 18, color: accent),
            ],
          ),
        ],
      ),
    );
  }
}
