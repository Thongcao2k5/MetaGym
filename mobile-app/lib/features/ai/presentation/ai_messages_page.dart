import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/messaging/data/messaging_service.dart';
import 'package:meta_gym_app/features/training/data/member_self_training_api.dart';
import 'package:meta_gym_app/features/training/data/nutrition_tracking_api.dart';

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

  @override
  State<AiMessagesView> createState() => _AiMessagesViewState();
}

class _AiMessagesViewState extends State<AiMessagesView> {
  static const _coachPrompts = <({String label, String prompt})>[
    (
      label: 'Bài thay thế vai yếu',
      prompt:
          'Học viên đau nhẹ khớp vai khi đẩy ngực, gợi ý bài thay thế an toàn?',
    ),
    (
      label: 'Lịch Deload tuần 5',
      prompt:
          'Gợi ý lịch Deload tuần 5 giảm tải hợp lý cho giáo án 4 buổi/tuần.',
    ),
    (
      label: 'Gợi ý thực đơn 2.200 kcal',
      prompt:
          'Gợi ý thực đơn khoảng 2.200 kcal/ngày cho học viên tập 4 buổi/tuần.',
    ),
  ];

  static const _memberPrompts = <({String label, String prompt})>[
    (
      label: 'Bài tập hôm nay',
      prompt: 'Gợi ý bài tập hôm nay phù hợp với mình.',
    ),
    (
      label: 'Người mới tập sao?',
      prompt: 'Người mới tập luyện nên bắt đầu như thế nào?',
    ),
    (
      label: 'Thực đơn mẫu',
      prompt: 'Gợi ý thực đơn dinh dưỡng phù hợp với mục tiêu của mình.',
    ),
    (
      label: 'Tính Protein/ngày',
      prompt: 'Với cân nặng của mình cần bao nhiêu gam protein mỗi ngày?',
    ),
  ];

  final _question = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  List<AiMessage> _messages = const [];
  final Map<String, String> _savedWorkouts = <String, String>{};
  String? _savingWorkoutMessageId;
  final Set<String> _savedMeals = <String>{};
  String? _savingMealMessageId;
  bool _loading = true;
  bool _loadingMore = false;
  bool _sending = false;
  bool _hasMore = false;
  int _page = 1;
  String? _error;
  String? _sendError;
  String? _notice;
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
    if (widget.initialPrompt != null && widget.initialPrompt!.trim().isNotEmpty) {
      _question.text = widget.initialPrompt!.trim();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void didUpdateWidget(covariant AiMessagesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversation.id != widget.conversation.id ||
        !identical(oldWidget.service, widget.service)) {
      _messages = const [];
      _page = 1;
      _hasMore = false;
      _error = null;
      _sendError = null;
      _notice = null;
      _pendingContent = null;
      _pendingRequestId = null;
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
    final targetId = widget.conversation.id;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final messages = await widget.service.getMessages(targetId, 1);
      if (!mounted || widget.conversation.id != targetId) return;
      setState(() {
        _messages = messages;
        _page = 1;
        _hasMore = messages.length == 20;
      });
    } on ApiException catch (error) {
      if (mounted && widget.conversation.id == targetId) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted && widget.conversation.id == targetId) {
        setState(() => _error = 'Không tải được lịch sử AI.');
      }
    } finally {
      if (mounted && widget.conversation.id == targetId) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadMore() async {
    final targetId = widget.conversation.id;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final messages = await widget.service.getMessages(targetId, _page + 1);
      if (!mounted || widget.conversation.id != targetId) return;
      setState(() {
        _messages = [..._messages, ...messages];
        _page++;
        _hasMore = messages.length == 20;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải thêm được lịch sử AI.');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _send([String? overrideContent]) async {
    if (_sending) return;
    final content = (overrideContent ?? _question.text).trim();
    if (content.isEmpty || content.length > 10000) {
      setState(() => _sendError = 'Câu hỏi phải dài từ 1 đến 10000 ký tự.');
      return;
    }
    if (_pendingContent != content) {
      _pendingContent = content;
      _pendingRequestId = newClientMessageId();
    }
    final optimisticId = _pendingRequestId!;
    final targetConvId = widget.conversation.id;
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
      final answer = await widget.service.sendQuestion(
        targetConvId,
        content,
        optimisticId,
      );
      if (!mounted || widget.conversation.id != targetConvId) return;
      if (answer.status == 'PROCESSING') {
        setState(() => _notice = 'Yêu cầu đang xử lý. Hãy thử lại sau.');
        return;
      }
      if (!answer.isComplete) {
        setState(() {
          _messages = _messages.where((m) => m.id != optimisticId).toList();
          _question.text = content;
          _pendingContent = null;
          _pendingRequestId = null;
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
            ),
        ];
        _pendingContent = null;
        _pendingRequestId = null;
      });
      _scrollToBottom();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _messages = _messages.where((m) => m.id != optimisticId).toList();
          _question.text = content;
          if (error.code == 'AI_PROVIDER_ERROR') {
            _pendingContent = null;
            _pendingRequestId = null;
          }
          _sendError = error.statusCode == 503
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

  Future<void> _addWorkoutToSelfTraining(
    AiMessage message,
    AiWorkoutSuggestion suggestion,
  ) async {
    if (_savingWorkoutMessageId != null) return;
    final apiClient = optionalProvider<ApiClient>(context);
    if (apiClient == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Không tìm thấy kết nối để lưu lịch tập.'),
          ),
        );
      return;
    }

    final now = DateTime.now();
    final todayIso = _isoDate(now);
    final tomorrowIso = _isoDate(now.add(const Duration(days: 1)));
    final colors = MetaGymColors.of(context);

    final selectedDate = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
          child: Material(
            color: MetaGymTheme.isLightPalette(context)
                ? colors.surface
                : const Color(0xFF1F1C1A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Đưa vào lịch tự tập',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Chọn ngày bạn muốn thêm "${suggestion.title}" (${suggestion.exercises.length} bài tập):',
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    key: const Key('ai-workout-pick-today'),
                    leading: const Icon(
                      Icons.today_rounded,
                      color: MetaGymTheme.primary,
                    ),
                    title: Text(
                      'Hôm nay ($todayIso)',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => Navigator.of(sheetCtx).pop(todayIso),
                  ),
                  ListTile(
                    key: const Key('ai-workout-pick-tomorrow'),
                    leading: const Icon(
                      Icons.event_rounded,
                      color: MetaGymTheme.primary,
                    ),
                    title: Text(
                      'Ngày mai ($tomorrowIso)',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => Navigator.of(sheetCtx).pop(tomorrowIso),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.calendar_month_rounded,
                      color: colors.textSecondary,
                    ),
                    title: Text(
                      'Chọn ngày khác…',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: sheetCtx,
                        initialDate: now,
                        firstDate: now.subtract(const Duration(days: 1)),
                        lastDate: now.add(const Duration(days: 90)),
                      );
                      if (sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop(
                          picked == null ? null : _isoDate(picked),
                        );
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

    if (!mounted || selectedDate == null) return;
    setState(() => _savingWorkoutMessageId = message.id);
    try {
      await MemberSelfTrainingApi(apiClient).createSession(
        day: selectedDate,
        title: suggestion.title,
        startTime: '18:00',
        notes: suggestion.notes,
        exercises: suggestion.exercises
            .map((e) => e.toSelfTrainingExercise())
            .toList(),
      );
      if (!mounted) return;
      setState(() {
        _savedWorkouts[message.id] = selectedDate;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Đã thêm "${suggestion.title}" vào lịch tập ngày $selectedDate.',
            ),
            action: GoRouter.maybeOf(context) != null
                ? SnackBarAction(
                    label: 'Xem lịch tập',
                    onPressed: () => context.go('/member/features/training'),
                  )
                : null,
          ),
        );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Không lưu được buổi tập lúc này.')),
        );
    } finally {
      if (mounted) setState(() => _savingWorkoutMessageId = null);
    }
  }

  Future<void> _addMealToNutrition(
    AiMessage message,
    AiMealSuggestion suggestion,
  ) async {
    if (_savingMealMessageId != null) return;
    final apiClient = optionalProvider<ApiClient>(context);
    if (apiClient == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Không tìm thấy kết nối để lưu thực đơn dinh dưỡng.'),
          ),
        );
      return;
    }

    setState(() => _savingMealMessageId = message.id);
    try {
      final trackingApi = NutritionTrackingApi(apiClient);
      final now = DateTime.now().toUtc().add(const Duration(hours: 7));
      final datePrefix = _isoDate(now);
      String timeForMeal(String mealType) => switch (mealType) {
        'BREAKFAST' => '07:30:00+07:00',
        'LUNCH' => '12:00:00+07:00',
        'SNACK' => '16:30:00+07:00',
        'DINNER' => '19:30:00+07:00',
        _ => '12:00:00+07:00',
      };
      for (final meal in suggestion.meals) {
        await trackingApi.add({
          'eatenAt': '${datePrefix}T${timeForMeal(meal.mealType)}',
          'mealType': meal.mealType,
          'mealName': meal.mealName,
          'quantity': 1,
          'unit': 'phần',
          'estimatedCalories': meal.estimatedCalories,
          if (meal.notes.isNotEmpty) 'notes': meal.notes,
        });
      }
      if (!mounted) return;
      setState(() => _savedMeals.add(message.id));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Đã lưu ${suggestion.meals.length} bữa ăn vào nhật ký Dinh dưỡng hôm nay.',
            ),
            action: GoRouter.maybeOf(context) != null
                ? SnackBarAction(
                    label: 'Xem dinh dưỡng',
                    onPressed: () => context.go('/member/features/nutrition'),
                  )
                : null,
          ),
        );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Không lưu được thực đơn vào dinh dưỡng lúc này.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _savingMealMessageId = null);
    }
  }

  void _insertSuggestion(String prompt) {
    if (_isCoachView) {
      _question
        ..text = prompt
        ..selection = TextSelection.collapsed(offset: prompt.length);
      _focusNode.requestFocus();
      return;
    }
    _send(prompt);
  }

  String _formatTimeLabel(String raw) {
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return '';
    final local = parsed.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final isCoach = _isCoachView;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return Stack(
      fit: StackFit.expand,
      children: [
        const MetaGymBackground(),
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(context, colors, isLight: isLight, isCoach: isCoach),
              Expanded(
                child: RefreshIndicator(
                  color: MetaGymTheme.primary,
                  backgroundColor: colors.overlayGlass,
                  onRefresh: _load,
                  child: ListView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 16),
                    children: [
                      _buildCompanionCard(colors, isCoach: isCoach),
                      const SizedBox(height: 14),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: MetaGymTheme.primary,
                            ),
                          ),
                        )
                      else ...[
                        if (_error != null) ...[
                          _buildErrorBanner(colors),
                          const SizedBox(height: 12),
                        ],
                        if (_messages.isEmpty && _error == null)
                          MetaGymGlassCard(
                            solid: !isCoach,
                            padding: const EdgeInsets.all(22),
                            child: Center(
                              child: Text(
                                isCoach
                                    ? 'Chưa có câu hỏi nào. Chọn gợi ý bên dưới để hỏi Meta Kong!'
                                    : 'Chưa có câu hỏi nào.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: colors.textWarmMuted,
                                  fontSize: 13.5,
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
                          _buildThinkingIndicator(
                            colors: colors,
                            isLight: isLight,
                          ),
                        if (_hasMore)
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: _loadingMore ? null : _loadMore,
                            child: Text(
                              _loadingMore ? 'Đang tải…' : 'Tải thêm',
                              style: TextStyle(
                                color: colors.primaryText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ],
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

  Widget _buildHeader(
    BuildContext context,
    MetaGymColors colors, {
    required bool isLight,
    required bool isCoach,
  }) {
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    final titleColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isCoach ? 'META GYM · COACH' : 'META GYM · AI',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.primaryText,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                widget.conversation.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            if (widget.onOpenHistory != null) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ],
        ),
        if (!isCoach) ...[
          const SizedBox(height: 1),
          Text(
            'Trợ lý AI Meta Gym',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.textWarmMuted, fontSize: 11.5),
          ),
        ],
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
      child: Row(
        children: [
          if (canPop) ...[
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
                color: isLight ? colors.surface : const Color(0xFF141821),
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
            child: widget.onOpenHistory != null
                ? Semantics(
                    button: true,
                    label: 'Danh sách hội thoại AI',
                    child: MetaGymTap(
                      onTap: widget.onOpenHistory,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
                        child: titleColumn,
                      ),
                    ),
                  )
                : titleColumn,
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

  Widget _buildCompanionCard(MetaGymColors colors, {required bool isCoach}) {
    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Image.asset(
            'assets/images/mascot/meta_kong_hero.webp',
            width: 52,
            height: 52,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: colors.chipActiveBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: colors.primaryText,
                size: 24,
              ),
            ),
          ),
          const SizedBox(width: 10),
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
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isCoach
                      ? 'Hỗ trợ gợi ý bài tập thay thế an toàn chấn thương và gợi ý định lượng món ăn theo kcal cho học viên.'
                      : 'Nội dung AI chỉ để tham khảo; không thay thế tư vấn y tế hoặc huấn luyện cá nhân.',
                  style: TextStyle(
                    color: colors.textWarmMuted,
                    fontSize: 12,
                    height: 1.38,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(MetaGymColors colors) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.error.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.error.withValues(alpha: 0.45)),
      ),
        child: Row(
        children: [
          MetaGymSvgIcon(
            MetaGymIcons.stateError,
            size: 18,
            fallbackIcon: Icons.error_outline_rounded,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(color: colors.error, fontSize: 13),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _messages.isEmpty ? _load : _loadMore,
            child: Text(
              'Thử lại',
              style: TextStyle(
                color: colors.primaryText,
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
                  horizontal: 13,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  color: MetaGymTheme.primary,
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
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _buildAiAvatar(isLight),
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
                      horizontal: 13,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(18),
                        topRight: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                        bottomLeft: Radius.circular(4),
                      ),
                      border: Border.all(
                        color: MetaGymTheme.primary.withValues(alpha: 0.34),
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
                        const SizedBox(height: 5),
                        _FormattedAiContent(
                          text: displayBody,
                          textColor: colors.textPrimary,
                        ),
                        if (!isCoach &&
                            message.status == 'COMPLETED' &&
                            message.workoutSuggestion != null) ...[
                          const SizedBox(height: 10),
                          _WorkoutSuggestionCard(
                            suggestion: message.workoutSuggestion!,
                            colors: colors,
                            isLight: isLight,
                            savedDate: _savedWorkouts[message.id],
                            isSaving: _savingWorkoutMessageId == message.id,
                            onAddTap: () => _addWorkoutToSelfTraining(
                              message,
                              message.workoutSuggestion!,
                            ),
                          ),
                        ],
                        if (!isCoach &&
                            message.status == 'COMPLETED' &&
                            message.mealSuggestion != null) ...[
                          const SizedBox(height: 10),
                          _MealSuggestionCard(
                            suggestion: message.mealSuggestion!,
                            colors: colors,
                            isLight: isLight,
                            isSaved: _savedMeals.contains(message.id),
                            isSaving: _savingMealMessageId == message.id,
                            onAddTap: () => _addMealToNutrition(
                              message,
                              message.mealSuggestion!,
                            ),
                          ),
                        ],
                      ],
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
        color: isLight ? null : const Color(0xFF222834),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildAiAvatar(isLight),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.border),
            ),
            child: Text(
              'Meta Kong đang phân tích…',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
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
        ? math.max(0.0, navPadding - viewInsetBottom - 8.0)
        : media.padding.bottom + 12.0;
    final suggestions = isCoach ? _coachPrompts : _memberPrompts;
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
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                _sendError!,
                style: TextStyle(color: colors.error, fontSize: 12.5),
              ),
            ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                _notice!,
                style: TextStyle(color: colors.textWarmMuted, fontSize: 12.5),
              ),
            ),
          if ((_sendError != null || _notice != null) &&
              _question.text.trim().isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
                onPressed: _sending ? null : _send,
                child: Text(
                  'Thử lại câu hỏi',
                  style: TextStyle(
                    color: colors.primaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < suggestions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _SuggestionPill(
                    label: suggestions[i].label,
                    colors: colors,
                    isLight: isLight,
                    onTap: () => _insertSuggestion(suggestions[i].prompt),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 46),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.border),
                  ),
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
                        fontSize: 13.5,
                      ),
                      counterText: '',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (isCoach)
                Tooltip(
                  message: 'Hỏi AI',
                  child: Semantics(
                    button: true,
                    label: 'Hỏi AI',
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Material(
                        color: _sending
                            ? MetaGymTheme.primary.withValues(alpha: 0.5)
                            : MetaGymTheme.primary,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: MetaGymTap(
                          onTap: _sending ? null : _send,
                          borderRadius: BorderRadius.circular(14),
                          child: const Center(
                            child: Icon(
                              Icons.arrow_upward_rounded,
                              color: MetaGymTheme.onPrimary,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MetaGymTheme.primary,
                    foregroundColor: MetaGymTheme.onPrimary,
                    minimumSize: const Size(80, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _sending ? null : _send,
                  child: Text(_sending ? 'Đang hỏi…' : 'Hỏi AI'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SuggestionPill extends StatelessWidget {
  const _SuggestionPill({
    required this.label,
    required this.colors,
    required this.isLight,
    required this.onTap,
  });

  final String label;
  final MetaGymColors colors;
  final bool isLight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isLight ? colors.surface : colors.liquidGlass,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isLight ? colors.border : colors.liquidGlassBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: MetaGymTap(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: colors.textWarmMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutSuggestionCard extends StatelessWidget {
  const _WorkoutSuggestionCard({
    required this.suggestion,
    required this.colors,
    required this.isLight,
    required this.isSaving,
    required this.onAddTap,
    this.savedDate,
  });

  final AiWorkoutSuggestion suggestion;
  final MetaGymColors colors;
  final bool isLight;
  final String? savedDate;
  final bool isSaving;
  final VoidCallback onAddTap;

  @override
  Widget build(BuildContext context) {
    final isSaved = savedDate != null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isLight
            ? const Color(0xFFF6F8FB)
            : MetaGymWarmGlassTokens.metricPanelFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSaved
              ? colors.success.withValues(alpha: 0.45)
              : MetaGymTheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fitness_center_rounded,
                size: 16,
                color: MetaGymTheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  suggestion.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${suggestion.exercises.length} bài',
                style: TextStyle(
                  color: colors.primaryText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final ex in suggestion.exercises.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '• ${ex.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${ex.sets} × ${ex.reps}',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: FilledButton.icon(
              key: const Key('ai-add-workout-to-training-btn'),
              onPressed: (isSaving || isSaved) ? null : onAddTap,
              style: FilledButton.styleFrom(
                backgroundColor:
                    isSaved ? colors.success : MetaGymTheme.primary,
                disabledBackgroundColor: isSaved
                    ? colors.success.withValues(alpha: 0.18)
                    : MetaGymTheme.primary.withValues(alpha: 0.45),
                foregroundColor: Colors.white,
                disabledForegroundColor:
                    isSaved ? colors.success : Colors.white70,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: Icon(
                isSaved
                    ? Icons.check_circle_rounded
                    : Icons.playlist_add_rounded,
                size: 18,
              ),
              label: Text(
                isSaving
                    ? 'Đang thêm vào lịch…'
                    : isSaved
                    ? 'Đã thêm vào lịch ($savedDate)'
                    : 'Đưa vào tập luyện',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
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
    required this.isSaving,
    required this.onAddTap,
  });

  final AiMealSuggestion suggestion;
  final MetaGymColors colors;
  final bool isLight;
  final bool isSaved;
  final bool isSaving;
  final VoidCallback onAddTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isLight
            ? const Color(0xFFF6F8FB)
            : MetaGymWarmGlassTokens.metricPanelFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSaved
              ? colors.success.withValues(alpha: 0.45)
              : MetaGymTheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.restaurant_menu_rounded,
                size: 16,
                color: MetaGymTheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  suggestion.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${suggestion.totalCalories} kcal',
                style: TextStyle(
                  color: colors.primaryText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final meal in suggestion.meals)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${meal.mealTypeLabel}: ',
                    style: TextStyle(
                      color: colors.primaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      meal.mealName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${meal.estimatedCalories} kcal',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11.5,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: FilledButton.icon(
              key: const Key('ai-add-meal-to-nutrition-btn'),
              onPressed: (isSaving || isSaved) ? null : onAddTap,
              style: FilledButton.styleFrom(
                backgroundColor:
                    isSaved ? colors.success : MetaGymTheme.primary,
                disabledBackgroundColor: isSaved
                    ? colors.success.withValues(alpha: 0.18)
                    : MetaGymTheme.primary.withValues(alpha: 0.45),
                foregroundColor: Colors.white,
                disabledForegroundColor:
                    isSaved ? colors.success : Colors.white70,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: Icon(
                isSaved
                    ? Icons.check_circle_rounded
                    : Icons.add_task_rounded,
                size: 18,
              ),
              label: Text(
                isSaving
                    ? 'Đang lưu thực đơn…'
                    : isSaved
                    ? 'Đã thêm vào dinh dưỡng hôm nay'
                    : 'Đưa vào dinh dưỡng hôm nay',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FormattedAiContent extends StatelessWidget {
  const _FormattedAiContent({required this.text, required this.textColor});

  final String text;
  final Color textColor;

  List<InlineSpan> _buildBoldSpans(String line) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*');
    var start = 0;
    for (final match in pattern.allMatches(line)) {
      if (match.start > start) {
        spans.add(TextSpan(text: line.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      );
      start = match.end;
    }
    if (start < line.length) {
      spans.add(TextSpan(text: line.substring(start)));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: line));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    final widgets = <Widget>[];
    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i];
      final trimmed = raw.trimLeft();
      final isLast = i == lines.length - 1;
      if (trimmed.isEmpty) {
        if (!isLast) widgets.add(const SizedBox(height: 6));
        continue;
      }
      final headingMatch = RegExp(r'^#{1,3}\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        widgets.add(
          Padding(
            padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 4, bottom: 4),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  color: textColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
                children: _buildBoldSpans(headingMatch.group(1)!),
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('> ')) {
        final quoteText = trimmed.substring(2).trim();
        widgets.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            decoration: BoxDecoration(
              color: MetaGymTheme.primary.withValues(alpha: 0.10),
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(8),
              ),
              border: const Border(
                left: BorderSide(color: MetaGymTheme.primary, width: 3),
              ),
            ),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  color: textColor,
                  fontSize: 13.5,
                  height: 1.42,
                ),
                children: _buildBoldSpans(quoteText),
              ),
            ),
          ),
        );
        continue;
      }
      widgets.add(
        Padding(
          padding: EdgeInsets.only(bottom: isLast ? 0 : 3),
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                color: textColor,
                fontSize: 14,
                height: 1.48,
              ),
              children: _buildBoldSpans(raw),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: widgets,
    );
  }
}
