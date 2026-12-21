import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/metagym_realtime.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/messaging/data/messaging_service.dart';
import 'package:meta_gym_app/features/messaging/domain/chat_message.dart';
import 'package:meta_gym_app/features/messaging/domain/conversation.dart';
import 'package:meta_gym_app/features/messaging/presentation/conversations_page.dart';
import 'package:meta_gym_app/features/messaging/presentation/messaging_session_cache.dart';
import 'package:meta_gym_app/features/progress/data/member_photo_service.dart';
import 'package:provider/provider.dart';

class _FakeRealtime implements MetaGymRealtime {
  final _messages = StreamController<String>.broadcast();
  final _calls = StreamController<void>.broadcast();
  final _notifications = StreamController<Map<String, dynamic>>.broadcast();
  final _membershipPlans = StreamController<Map<String, dynamic>>.broadcast();

  void emitMessage(String conversationId) => _messages.add(conversationId);

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Stream<void> get calls => _calls.stream;

  @override
  Stream<Map<String, dynamic>> get notifications => _notifications.stream;

  @override
  Stream<Map<String, dynamic>> get membershipPlansUpdated =>
      _membershipPlans.stream;

  @override
  void dispose() {
    unawaited(_messages.close());
    unawaited(_calls.close());
    unawaited(_notifications.close());
    unawaited(_membershipPlans.close());
  }
}

class _MemoryTokenStorage implements TokenStorage {
  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> delete() async {
    _token = null;
  }
}

class _NoopImagePicker implements ProgressPhotoPicker {
  @override
  Future<SelectedProgressImage?> pick() async => null;
}

class _LocalMessagingFixture implements MessagingService {
  final List<Conversation> conversations = [];
  final Map<String, List<ChatMessage>> threads = {};
  final List<String> messageRequests = [];
  final List<(String key, String messageId)> readCalls = [];
  int getConversationsCalls = 0;
  bool clearUnreadOnMarkRead = false;
  void Function(String relationshipId, String messageId)? onMarkRead;

  @override
  Future<List<Conversation>> getConversations(int page) async {
    getConversationsCalls++;
    return List<Conversation>.from(conversations);
  }

  @override
  Future<List<ChatMessage>> getMessages(String relationshipId, int page) async {
    messageRequests.add('$relationshipId:$page');
    return List<ChatMessage>.from(threads[relationshipId] ?? const []);
  }

  @override
  Future<void> markRead(String relationshipId, String messageId) async {
    readCalls.add((relationshipId, messageId));
    if (clearUnreadOnMarkRead) {
      for (var i = 0; i < conversations.length; i++) {
        if (conversations[i].messageKey == relationshipId) {
          conversations[i] = conversations[i].copyWith(unreadCount: 0);
        }
      }
    }
    onMarkRead?.call(relationshipId, messageId);
  }

  @override
  Future<ChatMessage> sendText(
    String relationshipId,
    String content,
    String clientMessageId,
  ) async {
    final msg = ChatMessage(
      id: 'msg-member-3',
      senderId: 'member-1',
      messageType: 'TEXT',
      content: content,
      sentAt: '2026-12-19T10:10:00Z',
    );
    final current = threads.putIfAbsent(relationshipId, () => []);
    current.insert(0, msg);
    return msg;
  }

  @override
  Future<Conversation> startConversation({
    String? coachId,
    String? memberId,
  }) => throw UnimplementedError();

  @override
  Future<String> uploadImage(SelectedProgressImage image) =>
      throw UnimplementedError();

  @override
  Future<ChatMessage> sendImage(
    String relationshipId,
    String mediaId,
    String clientMessageId,
  ) => throw UnimplementedError();

  @override
  Future<Uri> getImageAccessUrl(String mediaId) => throw UnimplementedError();
}

const _member1 = AuthUser(
  id: 'member-1',
  email: 'member1@metagym.local',
  fullName: 'Member One',
  role: UserRole.member,
  status: 'ACTIVE',
);

const _coach1 = AuthUser(
  id: 'coach-1',
  email: 'coach1@metagym.local',
  fullName: 'Coach One',
  role: UserRole.coach,
  status: 'ACTIVE',
);

void main() {
  setUp(ConversationsPage.clearSessionCache);
  tearDown(ConversationsPage.clearSessionCache);

  testWidgets(
    'wrong-conversation realtime event is ignored while matching event refreshes immediately',
    (tester) async {
      final realtime = _FakeRealtime();
      addTearDown(realtime.dispose);
      final service = _LocalMessagingFixture()
        ..conversations.addAll(const [
          Conversation(
            id: 'conv-1',
            relationshipId: 'rel-1',
            memberId: 'member-1',
            coachId: 'coach-1',
            coachName: 'Coach An',
            status: 'ACTIVE',
            unreadCount: 0,
            lastMessageAt: '2026-12-19T10:00:00Z',
            lastMessageType: 'TEXT',
            lastMessageContent: 'Tin ban đầu',
          ),
        ])
        ..threads['rel-1'] = [
          const ChatMessage(
            id: 'msg-coach-1',
            senderId: 'coach-1',
            messageType: 'TEXT',
            content: 'Tin ban đầu',
            sentAt: '2026-12-19T10:00:00Z',
          ),
        ]
        ..threads['rel-other'] = [
          const ChatMessage(
            id: 'msg-other-1',
            senderId: 'coach-2',
            messageType: 'TEXT',
            content: 'Tin của hội thoại khác',
            sentAt: '2026-12-19T10:01:00Z',
          ),
        ];

      await tester.pumpWidget(
        Provider<MetaGymRealtime>.value(
          value: realtime,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: ConversationsPage(
              service: service,
              currentUserId: 'member-1',
              picker: _NoopImagePicker(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Coach An'));
      await tester.pumpAndSettle();
      expect(find.text('Tin ban đầu'), findsOneWidget);

      final callsBefore = service.messageRequests
          .where((r) => r == 'rel-1:1')
          .length;
      final readBefore = service.readCalls.length;

      realtime.emitMessage('conv-other');
      await tester.pumpAndSettle();

      expect(
        service.messageRequests.where((r) => r == 'rel-1:1').length,
        callsBefore,
      );
      expect(service.readCalls.length, readBefore);
      expect(find.text('Tin của hội thoại khác'), findsNothing);

      service.threads['rel-1']!.insert(
        0,
        const ChatMessage(
          id: 'msg-coach-2',
          senderId: 'coach-1',
          messageType: 'TEXT',
          content: 'Đã nhận lịch tập mới',
          sentAt: '2026-12-19T10:05:00Z',
        ),
      );
      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();

      expect(find.text('Đã nhận lịch tập mới'), findsOneWidget);
      expect(service.readCalls.last, ('rel-1', 'msg-coach-2'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'duplicate realtime events and duplicate payloads deduplicate without duplicate markRead or self-read',
    (tester) async {
      final realtime = _FakeRealtime();
      addTearDown(realtime.dispose);
      final service = _LocalMessagingFixture()
        ..conversations.add(
          const Conversation(
            id: 'conv-1',
            relationshipId: 'rel-1',
            memberId: 'member-1',
            coachId: 'coach-1',
            coachName: 'Coach An',
            status: 'ACTIVE',
            unreadCount: 0,
            lastMessageAt: '2026-12-19T10:00:00Z',
            lastMessageType: 'TEXT',
            lastMessageContent: 'Tin mở đầu',
          ),
        )
        ..threads['rel-1'] = [
          const ChatMessage(
            id: 'msg-coach-1',
            senderId: 'coach-1',
            messageType: 'TEXT',
            content: 'Tin mở đầu',
            sentAt: '2026-12-19T10:00:00Z',
          ),
        ];

      await tester.pumpWidget(
        Provider<MetaGymRealtime>.value(
          value: realtime,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: ConversationsPage(
              service: service,
              currentUserId: 'member-1',
              picker: _NoopImagePicker(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coach An'));
      await tester.pumpAndSettle();

      const dupIncoming = ChatMessage(
        id: 'msg-coach-2',
        senderId: 'coach-1',
        messageType: 'TEXT',
        content: 'Nhắc lịch 18h',
        sentAt: '2026-12-19T10:05:00Z',
      );
      service.threads['rel-1']!.insertAll(0, [dupIncoming, dupIncoming]);

      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();
      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();

      expect(find.text('Nhắc lịch 18h'), findsOneWidget);
      expect(
        service.readCalls.where((c) => c.$2 == 'msg-coach-2').length,
        1,
      );

      await tester.enterText(find.byType(TextField), 'Em tới đúng giờ');
      await tester.tap(find.text('Gửi'));
      await tester.pumpAndSettle();

      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();

      expect(find.text('Em tới đúng giờ'), findsOneWidget);
      expect(
        service.readCalls.where((c) => c.$2 == 'msg-member-3'),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Coach inbox respects isActive=false, updates unread badge on realtime, advances read cursor, and clears badge on return',
    (tester) async {
      final realtime = _FakeRealtime();
      addTearDown(realtime.dispose);
      final service = _LocalMessagingFixture()
        ..clearUnreadOnMarkRead = true
        ..conversations.add(
          const Conversation(
            id: 'conv-1',
            relationshipId: 'rel-1',
            memberId: 'member-1',
            coachId: 'coach-1',
            memberName: 'Minh Anh',
            status: 'ACTIVE',
            unreadCount: 0,
            lastMessageAt: '2026-12-19T09:50:00Z',
            lastMessageType: 'TEXT',
            lastMessageContent: 'Chào Coach',
          ),
        )
        ..threads['rel-1'] = [];

      await tester.pumpWidget(
        Provider<MetaGymRealtime>.value(
          value: realtime,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: ConversationsPage(
              service: service,
              currentUserId: 'coach-1',
              coachMode: true,
              isActive: false,
              picker: _NoopImagePicker(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();
      expect(service.getConversationsCalls, 0);

      await tester.pumpWidget(
        Provider<MetaGymRealtime>.value(
          value: realtime,
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: ConversationsPage(
              service: service,
              currentUserId: 'coach-1',
              coachMode: true,
              isActive: true,
              picker: _NoopImagePicker(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Minh Anh'), findsOneWidget);
      expect(find.text('1'), findsNothing);

      service.conversations[0] = service.conversations[0].copyWith(
        unreadCount: 1,
        lastMessageAt: '2026-12-19T10:02:00Z',
        lastMessageContent: 'Em xong bài tập hôm nay',
      );
      service.threads['rel-1']!.insert(
        0,
        const ChatMessage(
          id: 'msg-m-1',
          senderId: 'member-1',
          messageType: 'TEXT',
          content: 'Em xong bài tập hôm nay',
          sentAt: '2026-12-19T10:02:00Z',
        ),
      );
      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();

      expect(find.text('1'), findsOneWidget);
      expect(find.text('Em xong bài tập hôm nay'), findsOneWidget);

      await tester.tap(find.text('Minh Anh'));
      await tester.pumpAndSettle();
      expect(service.readCalls, [('rel-1', 'msg-m-1')]);

      service.threads['rel-1']!.insert(
        0,
        const ChatMessage(
          id: 'msg-m-2',
          senderId: 'member-1',
          messageType: 'TEXT',
          content: 'Ngày mai mấy giờ tập ạ?',
          sentAt: '2026-12-19T10:06:00Z',
        ),
      );
      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();

      expect(find.text('Ngày mai mấy giờ tập ạ?'), findsOneWidget);
      expect(service.readCalls, [('rel-1', 'msg-m-1'), ('rel-1', 'msg-m-2')]);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SessionController.expire clears open thread UI and cache, stops polling, and ignores later realtime events',
    (tester) async {
      final realtime = _FakeRealtime();
      addTearDown(realtime.dispose);
      final session = SessionController(
        _MemoryTokenStorage(),
        (_) async => _member1,
      );
      await session.authenticate(
        const AuthSession(accessToken: 'tok-m1', user: _member1),
      );

      final service = _LocalMessagingFixture()
        ..threads['rel-1'] = [
          const ChatMessage(
            id: 'msg-secret-1',
            senderId: 'coach-1',
            messageType: 'TEXT',
            content: 'Tin mật của member-1',
            sentAt: '2026-12-19T10:00:00Z',
          ),
        ];

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MetaGymRealtime>.value(value: realtime),
          ],
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: ConversationDetailPage(
              conversation: const Conversation(
                id: 'conv-1',
                relationshipId: 'rel-1',
                memberId: 'member-1',
                coachId: 'coach-1',
                coachName: 'Coach An',
                status: 'ACTIVE',
                unreadCount: 0,
              ),
              service: service,
              currentUserId: 'member-1',
              picker: _NoopImagePicker(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tin mật của member-1'), findsOneWidget);
      expect(
        MessagingSessionCache.readThread('member-1', service, 'rel-1'),
        isNotNull,
      );

      await session.expire();
      await tester.pumpAndSettle();

      expect(find.text('Tin mật của member-1'), findsNothing);
      expect(
        MessagingSessionCache.readThread('member-1', service, 'rel-1'),
        isNull,
      );

      final requestsAfterExpire = service.messageRequests.length;
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(service.messageRequests.length, requestsAfterExpire);

      service.threads['rel-1']!.insert(
        0,
        const ChatMessage(
          id: 'msg-after-expire',
          senderId: 'coach-1',
          messageType: 'TEXT',
          content: 'Tin đến sau khi hết phiên',
          sentAt: '2026-12-19T10:15:00Z',
        ),
      );
      realtime.emitMessage('conv-1');
      await tester.pumpAndSettle();

      expect(find.text('Tin mật của member-1'), findsNothing);
      expect(find.text('Tin đến sau khi hết phiên'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SessionController signOut and authenticate isolate ConversationsPage inbox and thread cache',
    (tester) async {
      final realtime = _FakeRealtime();
      addTearDown(realtime.dispose);
      final session = SessionController(
        _MemoryTokenStorage(),
        (_) async => _member1,
      );
      await session.authenticate(
        const AuthSession(accessToken: 'tok-m1', user: _member1),
      );

      final service = _LocalMessagingFixture()
        ..conversations.add(
          const Conversation(
            id: 'conv-1',
            relationshipId: 'rel-1',
            memberId: 'member-1',
            coachId: 'coach-1',
            coachName: 'Coach Của Member 1',
            status: 'ACTIVE',
            unreadCount: 0,
            lastMessageAt: '2026-12-19T10:00:00Z',
            lastMessageType: 'TEXT',
            lastMessageContent: 'Tin mật Member 1',
          ),
        )
        ..threads['rel-1'] = [
          const ChatMessage(
            id: 'msg-m1-only',
            senderId: 'coach-1',
            messageType: 'TEXT',
            content: 'Tin mật Member 1',
            sentAt: '2026-12-19T10:00:00Z',
          ),
        ];

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<MetaGymRealtime>.value(value: realtime),
          ],
          child: MaterialApp(
            theme: MetaGymTheme.dark,
            home: ConversationsPage(
              service: service,
              currentUserId: 'member-1',
              picker: _NoopImagePicker(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Coach Của Member 1'), findsOneWidget);

      await tester.tap(find.text('Coach Của Member 1'));
      await tester.pumpAndSettle();
      expect(find.text('Tin mật Member 1'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await session.signOut();
      await tester.pumpAndSettle();
      expect(find.text('Coach Của Member 1'), findsNothing);
      expect(
        MessagingSessionCache.readThread('member-1', service, 'rel-1'),
        isNull,
      );

      service.conversations
        ..clear()
        ..add(
          const Conversation(
            id: 'conv-2',
            relationshipId: 'rel-1',
            memberId: 'member-2',
            coachId: 'coach-1',
            memberName: 'Học Viên Của Coach 1',
            status: 'ACTIVE',
            unreadCount: 0,
            lastMessageAt: '2026-12-19T10:05:00Z',
            lastMessageType: 'TEXT',
            lastMessageContent: 'Tin của Coach 1',
          ),
        );
      service.threads['rel-1'] = [
        const ChatMessage(
          id: 'msg-c1-only',
          senderId: 'member-2',
          messageType: 'TEXT',
          content: 'Tin của Coach 1',
          sentAt: '2026-12-19T10:05:00Z',
        ),
      ];

      await session.authenticate(
        const AuthSession(accessToken: 'tok-c1', user: _coach1),
      );
      await tester.pumpAndSettle();

      expect(find.text('Coach Của Member 1'), findsNothing);
      expect(find.text('Học Viên Của Coach 1'), findsOneWidget);

      await tester.tap(find.text('Học Viên Của Coach 1'));
      await tester.pumpAndSettle();
      expect(find.text('Tin của Coach 1'), findsOneWidget);
      expect(find.text('Tin mật Member 1'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
