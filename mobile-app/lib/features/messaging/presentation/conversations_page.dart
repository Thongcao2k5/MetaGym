import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/network/metagym_realtime.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_bottom_nav.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';

import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/messaging/data/messaging_service.dart';
import 'package:meta_gym_app/features/messaging/domain/chat_message.dart';
import 'package:meta_gym_app/features/messaging/domain/conversation.dart';
import 'package:meta_gym_app/features/messaging/presentation/chat_detail_page.dart';
import 'package:meta_gym_app/features/messaging/presentation/messaging_session_cache.dart';
import 'package:meta_gym_app/features/progress/data/member_photo_service.dart';
import 'package:provider/provider.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';

export 'package:meta_gym_app/features/messaging/presentation/chat_detail_page.dart';

enum _MessageFilter { all, coach, unread, support }

class _MockThread {
  _MockThread({
    required this.conversation,
    required this.displayName,
    required this.initials,
    required this.roleLabel,
    required this.category,
    required this.isOnline,
    required this.lastMessage,
    required this.timeLabel,
    required this.contextTitle,
    required this.messages,
  });

  Conversation conversation;
  final String displayName;
  final String initials;
  final String roleLabel;
  final _MessageFilter category;
  final bool isOnline;
  String lastMessage;
  String timeLabel;
  final String contextTitle;
  final List<ChatMessage> messages;
}

/// Màn hình **5.1 Tin nhắn học viên** (Coach) & Tin nhắn 1:1 (Member).
class ConversationsPage extends StatefulWidget {
  const ConversationsPage({
    this.service,
    required this.currentUserId,
    this.picker,
    this.bottomPadding,
    this.isActive = true,
    this.coachMode,
    this.initialConversationId,
    super.key,
  });

  final MessagingService? service;
  final String currentUserId;
  final ProgressPhotoPicker? picker;
  final double? bottomPadding;
  final bool isActive;
  final bool? coachMode;
  final String? initialConversationId;

  static void clearSessionCache() => MessagingSessionCache.clearAll();

  @override
  State<ConversationsPage> createState() => _ConversationsPageState();
}

class _ConversationsPageState extends State<ConversationsPage> {
  StreamSubscription<String>? _realtimeMessages;
  MessagingService? _service;
  SessionController? _sessionController;
  List<Conversation> _items = const [];
  bool _loading = true;
  bool _refreshing = false;
  bool _loadingMore = false;
  bool _handledInitialConversation = false;
  String? _error;
  int _page = 1;
  bool _hasMore = false;
  int _sessionEpoch = 0;
  String _activeUserId = '';

  _MessageFilter _filter = _MessageFilter.all;
  bool _showSearch = false;
  final _searchController = TextEditingController();
  String _searchQuery = '';
  bool _usingMockShowcase = false;
  late List<_MockThread> _mockThreads;
  bool? _lastShowcaseCoachMode;

  String get _effectiveUserId {
    final sessionUser = _sessionController?.user?.id;
    if (sessionUser != null && sessionUser.isNotEmpty) return sessionUser;
    return widget.currentUserId;
  }

  @override
  void initState() {
    super.initState();
    _loading = widget.isActive;
    _activeUserId = widget.currentUserId;
    if (_activeUserId.isNotEmpty) {
      MessagingSessionCache.ensureAccount(_activeUserId);
    }
    _mockThreads = _createInitialMockThreads(
      isCoach: widget.coachMode ?? false,
    );
    _lastShowcaseCoachMode = widget.coachMode ?? false;
    _realtimeMessages = optionalProvider<MetaGymRealtime>(context)?.messages
        .listen((_) {
          if (mounted && widget.isActive) unawaited(_load());
        });
  }

  @override
  void dispose() {
    unawaited(_realtimeMessages?.cancel());
    _sessionController?.removeListener(_handleSessionChanged);
    _searchController.dispose();
    super.dispose();
  }

  List<_MockThread> _createInitialMockThreads({required bool isCoach}) {
    final me = widget.currentUserId.isNotEmpty
        ? widget.currentUserId
        : (isCoach ? 'coach-demo' : 'member-demo');

    if (isCoach) {
      return [
        _MockThread(
          conversation: Conversation(
            id: 'mock-coach-conv-1',
            relationshipId: 'rel-demo-001',
            memberId: 'member-mq',
            coachId: me,
            memberName: 'Nguyễn Minh Quân',
            status: 'ACTIVE',
            unreadCount: 1,
            lastMessageAt: '14:20',
          ),
          displayName: 'Nguyễn Minh Quân',
          initials: 'NQ',
          roleLabel: 'PT 1:1 · Hypertrophy',
          category: _MessageFilter.coach,
          isOnline: true,
          lastMessage:
              'Chiều nay 18:00 mình tập Ngực & Tay sau đúng không anh?',
          timeLabel: '14:20',
          contextTitle: 'Gói PT 24 buổi · Còn 14 buổi · 18:00 hôm nay',
          messages: [
            ChatMessage(
              id: 'mc-1',
              senderId: me,
              messageType: 'TEXT',
              content: 'Chào Quân! Anh đã cập nhật giáo trình 8 tuần mới nhất cho em nhé.',
              mediaId: null,
              sentAt: '14:12',
            ),
            const ChatMessage(
              id: 'mc-2',
              senderId: 'member-mq',
              messageType: 'TEXT',
              content: 'Dạ em cảm ơn Coach Nam! Chiều nay 18:00 mình tập Ngực & Tay sau đúng không anh?',
              mediaId: null,
              sentAt: '14:20',
            ),
          ],
        ),
        _MockThread(
          conversation: Conversation(
            id: 'mock-coach-conv-2',
            relationshipId: 'rel-demo-002',
            memberId: 'member-bn',
            coachId: me,
            memberName: 'Trần Bảo Ngọc',
            status: 'ACTIVE',
            unreadCount: 2,
            lastMessageAt: '11:35',
          ),
          displayName: 'Trần Bảo Ngọc',
          initials: 'BN',
          roleLabel: 'PT 1:1 · Giảm mỡ',
          category: _MessageFilter.coach,
          isOnline: true,
          lastMessage: 'Em đã hoàn thành 3 hiệp Glute Bridge, mai mình tăng thêm 5kg được không anh?',
          timeLabel: '11:35',
          contextTitle: 'Giáo trình Săn chắc Thân dưới · Thực đơn 1.650 kcal',
          messages: [
            const ChatMessage(
              id: 'mc-2-1',
              senderId: 'member-bn',
              messageType: 'TEXT',
              content: 'Em đã hoàn thành 3 hiệp Glute Bridge, mai mình tăng thêm 5kg được không anh?',
              mediaId: null,
              sentAt: '11:35',
            ),
          ],
        ),
        _MockThread(
          conversation: Conversation(
            id: 'mock-coach-conv-3',
            relationshipId: 'rel-admin-mg',
            memberId: 'admin-mg',
            coachId: me,
            memberName: 'Quản trị Meta Gym',
            status: 'ACTIVE',
            unreadCount: 0,
            lastMessageAt: 'Hôm qua',
          ),
          displayName: 'Quản trị Meta Gym',
          initials: 'MG',
          roleLabel: 'Quản trị',
          category: _MessageFilter.support,
          isOnline: false,
          lastMessage:
              'Lịch ca PT tháng 11 và bảng tổng hợp giờ dạy đã được cập nhật.',
          timeLabel: 'Hôm qua',
          contextTitle: 'Kênh hỗ trợ & điều phối HLV Meta Gym',
          messages: [
            const ChatMessage(
              id: 'mc-3-1',
              senderId: 'admin-mg',
              messageType: 'TEXT',
              content: 'Lịch ca PT tháng 11 và bảng tổng hợp giờ dạy đã được cập nhật.',
              mediaId: null,
              sentAt: 'Hôm qua',
            ),
          ],
        ),
      ];
    }

    return [
      _MockThread(
        conversation: const Conversation(
          id: 'mock-conv-1',
          relationshipId: 'rel-coach-nam',
          memberId: 'member-demo',
          coachId: 'coach-nam',
          status: 'ACTIVE',
          unreadCount: 2,
          lastMessageAt: '14:20',
        ),
        displayName: 'Lê Hoàng Nam',
        initials: 'LN',
        roleLabel: 'Coach cá nhân',
        category: _MessageFilter.coach,
        isOnline: true,
        lastMessage:
            'Nhớ khởi động kỹ khớp vai trước buổi Upper Body 17:30 nhé!',
        timeLabel: '14:20',
        contextTitle: 'Buổi tập hôm nay · 17:30 Upper Body & Core',
        messages: [
          const ChatMessage(
            id: 'm-1',
            senderId: 'coach-nam',
            messageType: 'TEXT',
            content:
                'Chào Quân! Hôm nay mình tập Upper Body & Core lúc 17:30 nhé.',
            mediaId: null,
            sentAt: '14:15',
          ),
          ChatMessage(
            id: 'm-2',
            senderId: me,
            messageType: 'TEXT',
            content: 'Dạ ok anh, em sẽ tới sớm 10 phút để khởi động ạ!',
            mediaId: null,
            sentAt: '14:18',
          ),
          const ChatMessage(
            id: 'm-3',
            senderId: 'coach-nam',
            messageType: 'TEXT',
            content: 'Tuyệt vời! Nhớ khởi động kỹ khớp vai trước buổi Upper Body 17:30 nhé!',
            mediaId: null,
            sentAt: '14:20',
          ),
        ],
      ),
      _MockThread(
        conversation: const Conversation(
          id: 'mock-conv-2',
          relationshipId: 'rel-nutrition-ma',
          memberId: 'member-demo',
          coachId: 'coach-minh-anh',
          status: 'ACTIVE',
          unreadCount: 1,
          lastMessageAt: '11:05',
        ),
        displayName: 'Minh Anh · Dinh dưỡng',
        initials: 'MA',
        roleLabel: 'Chuyên gia',
        category: _MessageFilter.coach,
        isOnline: true,
        lastMessage:
            'Mình đã cập nhật thực đơn 160g đạm tuần này cho bạn rồi đó.',
        timeLabel: '11:05',
        contextTitle: 'Thực đơn tăng cơ · Mục tiêu 160g đạm/ngày',
        messages: [
          const ChatMessage(
            id: 'm-n1',
            senderId: 'coach-minh-anh',
            messageType: 'TEXT',
            content: 'Mình đã cập nhật thực đơn 160g đạm tuần này cho bạn rồi đó. Bạn xem ở mục Dinh dưỡng nhé!',
            mediaId: null,
            sentAt: '11:05',
          ),
        ],
      ),
      _MockThread(
        conversation: const Conversation(
          id: 'mock-conv-3',
          relationshipId: 'rel-support',
          memberId: 'member-demo',
          coachId: 'support-mg',
          status: 'ACTIVE',
          unreadCount: 0,
          lastMessageAt: 'Hôm qua',
        ),
        displayName: 'Meta Gym Support',
        initials: 'MG',
        roleLabel: 'Hỗ trợ',
        category: _MessageFilter.support,
        isOnline: false,
        lastMessage: 'Gói Meta Pro của bạn hiện còn 112 ngày hiệu lực.',
        timeLabel: 'Hôm qua',
        contextTitle: 'Hỗ trợ hội viên & Gói tập Meta Gym',
        messages: [
          const ChatMessage(
            id: 'm-s1',
            senderId: 'support-mg',
            messageType: 'TEXT',
            content: 'Xin chào! Gói Meta Pro của bạn hiện còn 112 ngày hiệu lực. Nếu cần gia hạn hoặc đổi khung giờ check-in hãy nhắn tại đây nhé.',
            mediaId: null,
            sentAt: 'Hôm qua',
          ),
        ],
      ),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = optionalProvider<SessionController>(context);
    if (!identical(_sessionController, session)) {
      _sessionController?.removeListener(_handleSessionChanged);
      _sessionController = session;
      _sessionController?.addListener(_handleSessionChanged);
    }
    final isCoach = _resolveCoachHeader(context);
    if (_lastShowcaseCoachMode != isCoach) {
      _lastShowcaseCoachMode = isCoach;
      _mockThreads = _createInitialMockThreads(isCoach: isCoach);
    }
    final nextService =
        widget.service ?? optionalProvider<MessagingService>(context);
    final initialBind = _service == null;
    if (!identical(_service, nextService)) {
      _service = nextService;
      _sessionEpoch++;
    }
    final currentUser = _effectiveUserId;
    if (currentUser != _activeUserId) {
      _resetForUserChange(currentUser);
      return;
    }
    if (initialBind && widget.isActive) _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant ConversationsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.service != null && !identical(widget.service, _service)) {
      _service = widget.service;
      _sessionEpoch++;
    }
    final nextUser = _effectiveUserId;
    if (nextUser != _activeUserId ||
        widget.currentUserId != oldWidget.currentUserId) {
      _resetForUserChange(nextUser);
      return;
    }
    if (widget.isActive && !oldWidget.isActive) _scheduleLoad();
  }

  void _handleSessionChanged() {
    if (!mounted) return;
    final session = _sessionController;
    if (session == null) return;
    if (session.status == SessionStatus.unauthenticated ||
        session.user == null) {
      _sessionEpoch++;
      _activeUserId = '';
      MessagingSessionCache.clearAll();
      setState(() {
        _items = const [];
        _page = 1;
        _hasMore = false;
        _error = null;
        _loading = false;
        _refreshing = false;
        _loadingMore = false;
      });
      return;
    }
    final nextUser = session.user!.id;
    if (nextUser != _activeUserId) {
      _resetForUserChange(nextUser);
    }
  }

  void _resetForUserChange(String nextUser) {
    _sessionEpoch++;
    _activeUserId = nextUser;
    MessagingSessionCache.clearAll();
    if (nextUser.isNotEmpty) {
      MessagingSessionCache.ensureAccount(nextUser);
    }
    setState(() {
      _items = const [];
      _page = 1;
      _hasMore = false;
      _error = null;
      _loading = widget.isActive && nextUser.isNotEmpty;
      _refreshing = false;
      _loadingMore = false;
    });
    if (widget.isActive && nextUser.isNotEmpty) {
      _scheduleLoad();
    }
  }

  bool _isActiveSession(int epoch, String userId) {
    if (!mounted) return false;
    if (epoch != _sessionEpoch || userId != _effectiveUserId) return false;
    final session = _sessionController;
    if (session != null) {
      if (session.status == SessionStatus.unauthenticated) return false;
      if (session.user != null && session.user!.id != userId) return false;
    }
    return true;
  }

  Conversation _enrichFromCache(Conversation item, String userId) {
    final service = _service;
    if (service == null) return item;
    final cached = MessagingSessionCache.readThread(
      userId,
      service,
      item.messageKey,
    );
    if (cached == null || cached.messages.isEmpty) return item;
    final newest = cached.messages.first;
    final itemTime = DateTime.tryParse(item.lastMessageAt ?? '');
    final cachedTime = DateTime.tryParse(newest.sentAt);
    final useCachedPreview =
        (item.lastMessageType == null &&
            (item.lastMessageContent == null ||
                item.lastMessageContent!.trim().isEmpty)) ||
        (cachedTime != null &&
            (itemTime == null || cachedTime.isAfter(itemTime)));
    if (!useCachedPreview) return item;
    return item.copyWith(
      lastMessageAt: newest.sentAt,
      lastMessageType: newest.messageType,
      lastMessageContent: newest.content,
      lastMessageSenderId: newest.senderId,
    );
  }

  List<Conversation> _sortAndDedupeConversations(
    List<Conversation> items,
    String userId,
  ) {
    final byId = <String, Conversation>{};
    final orderIndex = <String, int>{};
    for (var i = 0; i < items.length; i++) {
      final enriched = _enrichFromCache(items[i], userId);
      orderIndex.putIfAbsent(enriched.id, () => i);
      byId[enriched.id] = enriched;
    }
    final unique = byId.values.toList();
    unique.sort((a, b) {
      final aTime = DateTime.tryParse(a.lastMessageAt ?? '');
      final bTime = DateTime.tryParse(b.lastMessageAt ?? '');
      if (aTime != null && bTime != null) {
        final cmp = bTime.compareTo(aTime);
        if (cmp != 0) return cmp;
      } else if (aTime != null) {
        return -1;
      } else if (bTime != null) {
        return 1;
      }
      return orderIndex[a.id]!.compareTo(orderIndex[b.id]!);
    });
    return unique;
  }

  void _scheduleLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive) _load();
    });
  }

  Future<void> _load() async {
    if (_refreshing || _loadingMore) return;
    final service = _service;
    if (service == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _usingMockShowcase = !MetaGymTheme.isFlutterTestEnvironment;
        });
      }
      return;
    }

    final requestEpoch = _sessionEpoch;
    final requestUserId = _effectiveUserId;
    if (requestUserId.isNotEmpty) {
      MessagingSessionCache.ensureAccount(requestUserId);
    }

    _refreshing = true;
    final showInitialLoader = _items.isEmpty;
    setState(() {
      if (showInitialLoader) _loading = true;
      _error = null;
      _usingMockShowcase = false;
    });
    try {
      final items = await service.getConversations(1);
      if (!_isActiveSession(requestEpoch, requestUserId)) return;
      setState(() {
        _items = _sortAndDedupeConversations(items, requestUserId);
        _page = 1;
        _hasMore = items.length == 20;
      });
      final initialConvId = widget.initialConversationId?.trim();
      if (initialConvId != null &&
          initialConvId.isNotEmpty &&
          !_handledInitialConversation) {
        final match = _items
            .where((entry) => entry.id == initialConvId)
            .firstOrNull;
        if (match != null) {
          _handledInitialConversation = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            unawaited(
              _openRealConversation(
                match,
                isCoach: _resolveCoachHeader(context),
              ),
            );
          });
        }
      }
    } on ApiException catch (error) {
      if (!_isActiveSession(requestEpoch, requestUserId)) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!_isActiveSession(requestEpoch, requestUserId)) return;
      setState(() => _error = 'Không tải được cuộc trò chuyện.');
    } finally {
      if (_isActiveSession(requestEpoch, requestUserId)) {
        _refreshing = false;
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadMore() async {
    if (_service == null || _loading || _loadingMore) return;
    final requestEpoch = _sessionEpoch;
    final requestUserId = _effectiveUserId;
    final targetPage = _page + 1;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final items = await _service!.getConversations(targetPage);
      if (!_isActiveSession(requestEpoch, requestUserId)) return;
      setState(() {
        _items = _sortAndDedupeConversations([
          ..._items,
          ...items,
        ], requestUserId);
        _page = targetPage;
        _hasMore = items.length == 20;
      });
    } on ApiException catch (error) {
      if (!_isActiveSession(requestEpoch, requestUserId)) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!_isActiveSession(requestEpoch, requestUserId)) return;
      setState(() => _error = 'Không tải thêm được cuộc trò chuyện.');
    } finally {
      if (_isActiveSession(requestEpoch, requestUserId)) {
        setState(() => _loadingMore = false);
      }
    }
  }

  List<_MockThread> get _filteredMockThreads {
    final query = _searchQuery.trim().toLowerCase();
    return _mockThreads.where((thread) {
      if (_filter == _MessageFilter.coach &&
          thread.category != _MessageFilter.coach) {
        return false;
      }
      if (_filter == _MessageFilter.unread &&
          thread.conversation.unreadCount == 0) {
        return false;
      }
      if (query.isNotEmpty) {
        final haystack =
            '${thread.displayName} ${thread.roleLabel} ${thread.lastMessage}'
                .toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  List<Conversation> get _filteredRealItems {
    final query = _searchQuery.trim().toLowerCase();
    final userId = _effectiveUserId;
    return _items.where((item) {
      if (_filter == _MessageFilter.all &&
          item.coachId == userId &&
          query.isEmpty &&
          item.lastMessageAt == null &&
          item.lastMessageType == null &&
          item.lastMessageContent == null &&
          item.unreadCount == 0) {
        return false;
      }
      if (_filter == _MessageFilter.coach &&
          item.memberId != userId &&
          item.coachId != userId) {
        return false;
      }
      if (_filter == _MessageFilter.unread && item.unreadCount == 0) {
        return false;
      }
      if (query.isNotEmpty) {
        final label = item.displayNameFor(userId).toLowerCase();
        final preview = item.lastMessagePreview.toLowerCase();
        if (!label.contains(query) && !preview.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openMockThread(
    _MockThread thread, {
    required bool isCoach,
  }) async {
    setState(() {
      thread.conversation = thread.conversation.copyWith(unreadCount: 0);
    });

    await MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(
        builder: (_) => ConversationDetailPage(
          conversation: thread.conversation,
          service: _service,
          currentUserId: widget.currentUserId.isNotEmpty
              ? widget.currentUserId
              : (isCoach ? 'coach-demo' : 'member-demo'),
          picker: widget.picker ?? DeviceProgressPhotoPicker(),
          coachMode: isCoach,
          mockTitle: thread.displayName,
          mockInitials: thread.initials,
          mockContextTitle: thread.contextTitle,
          initialMockMessages: List<ChatMessage>.from(thread.messages),
          onMockMessageAdded: (msg) {
            if (!mounted) return;
            setState(() {
              thread.messages.add(msg);
              thread.lastMessage = msg.content ?? 'Đã gửi hình ảnh';
              thread.timeLabel = msg.sentAt;
            });
          },
        ),
      ),
    );
  }

  Future<void> _openRealConversation(
    Conversation item, {
    required bool isCoach,
  }) async {
    final userId = _effectiveUserId;
    await MetaGymNavigation.pushOnce<void>(
      context,
      MetaGymPageRoute(
        builder: (_) => ConversationDetailPage(
          conversation: item,
          service: _service,
          currentUserId: userId,
          picker: widget.picker ?? DeviceProgressPhotoPicker(),
          coachMode: isCoach,
        ),
      ),
    );
    if (!mounted || userId != _effectiveUserId) return;
    setState(() {
      _items = _sortAndDedupeConversations(_items, userId);
    });
    await _load();
  }

  bool _resolveCoachHeader(BuildContext context) {
    if (widget.coachMode != null) return widget.coachMode!;
    try {
      return context.watch<SessionController?>()?.user?.role == UserRole.coach;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final effectiveBottomPadding =
        widget.bottomPadding ?? MetaGymBottomNav.contentBottomPadding(context);
    final useCoachHeader = _resolveCoachHeader(context);
    final showBack =
        widget.bottomPadding == null &&
        (ModalRoute.of(context)?.canPop ?? false);
    final threads = _usingMockShowcase
        ? _filteredMockThreads
        : const <_MockThread>[];
    final items = _usingMockShowcase
        ? const <Conversation>[]
        : _filteredRealItems;
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Material(
        color: colors.canvas,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const MetaGymBackground(),
            ColoredBox(color: colors.canvas.withValues(alpha: 0.18)),
            SafeArea(
              bottom: false,
              child: RefreshIndicator(
                color: MetaGymTheme.primary,
                backgroundColor: colors.overlayGlass,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    0,
                    gutter,
                    effectiveBottomPadding,
                  ),
                  children: [
                    const SizedBox(height: 6),
                    if (_showSearch)
                      _buildSearchBar(colors)
                    else
                      MetaGymBrandHeader(
                        titleIcon: showBack
                            ? null
                            : MetaGymIcons.navMessagesFilled,
                        leading: showBack
                            ? MetaGymCircleIconButton(
                                svgAsset: MetaGymIcons.commonBack,
                                icon: Icons.arrow_back_rounded,
                                tooltip: 'Quay lại',
                                onTap: () => Navigator.of(context).maybePop(),
                              )
                            : null,
                        title: 'Tin nhắn',
                        actions: [
                          MetaGymCircleIconButton(
                            tooltip: 'Tìm kiếm cuộc trò chuyện',
                            icon: Icons.search_rounded,
                            iconSize: 26,
                            onTap: () => setState(() => _showSearch = true),
                          ),
                        ],
                      ),
                    _buildTabs(colors, useCoachHeader),
                    const SizedBox(height: 6),
                    if (_loading && widget.isActive)
                      MetaGymListSkeleton(itemCount: 4, solid: false)
                    else if (_error != null && !_usingMockShowcase)
                      _buildErrorCard(colors)
                    else ...[
                      if (threads.isEmpty && items.isEmpty)
                        _buildEmptyCard(
                          colors,
                          title: _filter == _MessageFilter.unread
                              ? 'Không có tin nhắn chưa đọc.'
                              : _filter == _MessageFilter.all &&
                                    _searchQuery.trim().isEmpty
                              ? 'Bạn chưa có cuộc trò chuyện nào.'
                              : 'Không tìm thấy cuộc trò chuyện phù hợp.',
                          subtitle:
                              useCoachHeader && _searchQuery.trim().isEmpty
                              ? 'Chọn Học viên để bắt đầu trò chuyện.'
                              : 'Thử đổi bộ lọc hoặc từ khóa tìm kiếm.',
                        ),
                      for (final thread in threads)
                        _conversationRow(
                          colors,
                          item: thread.conversation,
                          name: thread.displayName,
                          preview: thread.lastMessage,
                          time: thread.timeLabel,
                          online: thread.isOnline,
                          isCoach: useCoachHeader,
                          onTap: () =>
                              _openMockThread(thread, isCoach: useCoachHeader),
                        ),
                      for (final item in items)
                        _conversationRow(
                          colors,
                          item: item,
                          name: item.displayNameFor(_effectiveUserId),
                          preview: item.lastMessageSenderId == _effectiveUserId
                              ? 'Bạn: ${item.lastMessagePreview}'
                              : item.lastMessagePreview,
                          time: item.formatLastMessageTime(),
                          isCoach: useCoachHeader,
                          onTap: () => _openRealConversation(
                            item,
                            isCoach: useCoachHeader,
                          ),
                        ),
                      if (!_usingMockShowcase && _hasMore)
                        Center(
                          child: TextButton(
                            onPressed: _loadingMore ? null : _loadMore,
                            child: Text(
                              _loadingMore ? 'Đang tải…' : 'Tải thêm',
                              style: TextStyle(
                                color: colors.primaryText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(MetaGymColors colors) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Đóng tìm kiếm',
          icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
          onPressed: () => setState(() {
            _searchController.clear();
            _searchQuery = '';
            _showSearch = false;
          }),
        ),
        Expanded(
          child: TextField(
            autofocus: true,
            controller: _searchController,
            onChanged: (value) => setState(() => _searchQuery = value),
            textInputAction: TextInputAction.search,
            style: TextStyle(color: colors.textPrimary, fontSize: 15),
            decoration: InputDecoration(
              hintText: 'Tìm cuộc trò chuyện',
              hintStyle: TextStyle(color: colors.textSecondary),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa tìm kiếm',
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () => setState(() {
                        _searchController.clear();
                        _searchQuery = '';
                      }),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabs(MetaGymColors colors, bool isCoach) {
    final labels = {
      _MessageFilter.all: 'Tất cả',
      _MessageFilter.unread: 'Chưa đọc',
      _MessageFilter.coach: isCoach ? 'Học viên' : 'Huấn luyện viên',
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in labels.entries)
            Padding(
              padding: const EdgeInsets.only(right: 20),
              child: Semantics(
                selected: _filter == entry.key,
                button: true,
                child: InkWell(
                  onTap: () => setState(() => _filter = entry.key),
                  child: Container(
                    alignment: Alignment.center,
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      minWidth: 48,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 3,
                          color: _filter == entry.key
                              ? colors.primary
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Text(
                      entry.value,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: _filter == entry.key
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _filter == entry.key
                            ? colors.textPrimary
                            : colors.textPrimary.withValues(alpha: 0.76),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _conversationRow(
    MetaGymColors colors, {
    required Conversation item,
    required String name,
    required String preview,
    required String time,
    required bool isCoach,
    required VoidCallback onTap,
    bool online = false,
  }) {
    final unread = item.unreadCount > 0;
    return InkWell(
      key: ValueKey('inbox-${item.id}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: Row(
          children: [
            Stack(
              children: [
                CoachingAvatar(
                  fullName: name,
                  round: true,
                  paletteIndex: isCoach ? 1 + item.id.hashCode % 2 : 0,
                ),
                if (online)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Semantics(
                      label: 'Đang trực tuyến',
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.success,
                          border: Border.all(color: colors.canvas, width: 1.5),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: unread
                          ? colors.textPrimary
                          : colors.textPrimary.withValues(alpha: 0.76),
                      fontSize: 14,
                      fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (time.isNotEmpty)
                  Text(
                    time,
                    style: TextStyle(
                      color: colors.textPrimary.withValues(alpha: 0.76),
                      fontSize: 12,
                      fontFeatures: MetaGymTheme.tabularFigures,
                    ),
                  ),
                if (unread) ...[
                  const SizedBox(height: 4),
                  Container(
                    alignment: Alignment.center,
                    constraints: const BoxConstraints(
                      minWidth: 22,
                      minHeight: 22,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: MetaGymTheme.brandOrangeAccessible,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      item.unreadCount > 99 ? '99+' : '${item.unreadCount}',
                      semanticsLabel: '${item.unreadCount} tin chưa đọc',
                      style: TextStyle(
                        color: colors.onPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorCard(MetaGymColors colors) {
    return MetaGymGlassCard(
      solid: false,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const MetaGymSvgIcon(
                MetaGymIcons.stateError,
                size: 20,
                fallbackIcon: Icons.error_outline_rounded,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: colors.error,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _load,
            icon: const MetaGymSvgIcon(
              MetaGymIcons.commonRefresh,
              size: 16,
              fallbackIcon: Icons.replay_rounded,
            ),
            label: Text(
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

  Widget _buildEmptyCard(
    MetaGymColors colors, {
    required String title,
    required String subtitle,
  }) {
    return MetaGymGlassCard(
      solid: false,
      padding: const EdgeInsets.all(28),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: colors.metricPanelBg,
                shape: BoxShape.circle,
                border: Border.all(color: colors.metricPanelBorder),
              ),
              child: const MetaGymSvgIcon(
                MetaGymIcons.commChat,
                size: 26,
                fallbackIcon: Icons.chat_bubble_outline_rounded,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}
