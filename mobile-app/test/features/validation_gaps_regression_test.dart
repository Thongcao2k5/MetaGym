import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:meta_gym_app/features/calls/data/calls_service.dart';
import 'package:meta_gym_app/features/calls/domain/call_log.dart';
import 'package:meta_gym_app/features/calls/presentation/calls_page.dart';
import 'package:meta_gym_app/features/membership/data/payment_history_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/payment_detail_page.dart';
import 'package:meta_gym_app/features/messaging/data/messaging_service.dart';
import 'package:meta_gym_app/features/messaging/domain/chat_message.dart';
import 'package:meta_gym_app/features/messaging/domain/conversation.dart';
import 'package:meta_gym_app/features/messaging/presentation/conversations_page.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_shared_widgets.dart';
import 'package:meta_gym_app/features/progress/data/member_photo_service.dart';

Widget _wrapViewport(
  Widget child, {
  required ThemeData theme,
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
  EdgeInsets padding = EdgeInsets.zero,
}) {
  return MaterialApp(
    theme: theme,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        size: const Size(360, 792),
        textScaler: TextScaler.linear(textScale),
        viewInsets: viewInsets,
        padding: padding,
        disableAnimations: true,
      ),
      child: inner!,
    ),
    home: child,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Payment.statusLabel Vietnamese mapping', () {
    test('maps EXPIRED and all known payment statuses in Vietnamese', () {
      expect(
        const Payment(id: 'p1', status: 'PENDING').statusLabel,
        'Đang chờ',
      );
      expect(
        const Payment(id: 'p2', status: 'SUCCESS').statusLabel,
        'Thành công',
      );
      expect(
        const Payment(id: 'p3', status: 'FAILED').statusLabel,
        'Thất bại',
      );
      expect(
        const Payment(id: 'p4', status: 'CANCELLED').statusLabel,
        'Đã hủy',
      );
      expect(
        const Payment(id: 'p5', status: 'EXPIRED').statusLabel,
        'Hết hạn',
      );
    });
  });

  group('PaymentDetailPage long transaction code @ 360x792 130%', () {
    const longCode =
        'MG-PAY-2026-VERY-LONG-TRANSACTION-CODE-00012598765432109876543210000';

    for (final (themeName, theme) in [
      ('dark', MetaGymTheme.dark),
      ('light', MetaGymTheme.light),
    ]) {
      testWidgets(
        'renders EXPIRED label and long code without overflow and copies cleanly ($themeName)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 792);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final copied = <String>[];
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (call) async {
                if (call.method == 'Clipboard.setData') {
                  final args = Map<String, dynamic>.from(call.arguments as Map);
                  copied.add(args['text'] as String? ?? '');
                }
                return null;
              });
          addTearDown(() {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null);
          });

          await tester.pumpWidget(
            _wrapViewport(
              PaymentDetailPage(
                paymentId: 'pay-expired-long',
                service: _ExpiredLongCodePaymentService(longCode),
              ),
              theme: theme,
              textScale: 1.3,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Hết hạn'), findsWidgets);
          expect(find.text('EXPIRED'), findsNothing);
          expect(find.text(longCode), findsOneWidget);

          final copyBtn = find.byKey(const Key('payment-detail-copy-code-btn'));
          await tester.scrollUntilVisible(
            copyBtn,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(copyBtn);
          await tester.pumpAndSettle();
          await tester.tap(copyBtn);
          await tester.pump();
          expect(copied, [longCode]);
          expect(find.byType(SnackBar), findsNothing);
          expect(find.byType(MetaNotice), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('CallsPage UUID relationship dropdown @ 360x792', () {
    for (final scale in [1.0, 1.3]) {
      testWidgets(
        'renders UUID relationship dropdown without overflow (scale=${(scale * 100).round()}%)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 792);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            _wrapViewport(
              CallsPage(
                service: _UuidCallsService(),
                currentUserId: 'member-1',
              ),
              theme: MetaGymTheme.dark,
              textScale: scale,
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('Tạo bản ghi cuộc gọi'), findsOneWidget);
        },
      );
    }
  });

  group('showProfileAvatarPickerSheet with keyboard open @ 360x792 130%', () {
    testWidgets(
      'fits safely above keyboard viewInsets without vertical overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 792);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        addTearDown(tester.view.reset);

        late BuildContext hostContext;
        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) {
                  hostContext = ctx;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final future = showProfileAvatarPickerSheet(
          hostContext,
          accessMode: PhotoAccessMode.selectedOnly,
          hasCustomAvatar: true,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final cancelBtn = find.text('Hủy');
        await tester.ensureVisible(cancelBtn);
        await tester.pumpAndSettle();
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();
        expect(await future, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('ConversationsPage @ 360x792', () {
    for (final (themeName, theme) in [
      ('dark', MetaGymTheme.dark),
      ('light', MetaGymTheme.light),
    ]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
          'renders inbox cleanly without overflow ($themeName ${(scale * 100).round()}%)',
          (tester) async {
            tester.view.physicalSize = const Size(360, 792);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              _wrapViewport(
                ConversationsPage(
                  service: _SimpleMessagingService(),
                  currentUserId: 'member-1',
                ),
                theme: theme,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.text('Huấn luyện viên Nguyễn Minh Anh'), findsOneWidget);
          },
        );
      }
    }
  });
}

class _ExpiredLongCodePaymentService implements PaymentHistoryService {
  const _ExpiredLongCodePaymentService(this.code);
  final String code;

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<Payment> getPayment(String id) async => Payment(
    id: id,
    status: 'EXPIRED',
    method: 'VIETQR',
    planName: 'Gói 6 Tháng Tiêu Chuẩn Đặc Biệt',
    amount: 2990000,
    transactionCode: code,
    createdAt: '2026-12-01T09:30:00Z',
    qrPayload:
        '00020101021238570010A00000072701270006970422011300012598765432109876543210000',
  );

  @override
  Future<List<Payment>> getPayments() async => const [];
}

class _UuidCallsService implements CallsService {
  @override
  Future<List<CallLog>> getCalls(int page) async => const [
    CallLog(
      id: 'call-uuid-1',
      relationshipId: '11111111-2222-3333-4444-555555555555',
      callerId: 'member-1',
      receiverId: 'coach-1',
      callType: 'VIDEO',
      status: 'MISSED',
      initiatedAt: '2026-12-20T10:30:00Z',
      durationSeconds: 0,
    ),
  ];

  @override
  Future<List<Conversation>> getActiveRelationships() async => const [
    Conversation(
      id: 'conv-uuid-1',
      relationshipId: '11111111-2222-3333-4444-555555555555',
      memberId: 'member-1',
      coachId: 'coach-1',
      status: 'ACTIVE',
      unreadCount: 0,
    ),
  ];

  @override
  Future<CallLog> create(String relationshipId, String callType) =>
      throw UnimplementedError();

  @override
  Future<CallLog> updateStatus(
    String callId,
    String status, {
    String? failureReason,
  }) => throw UnimplementedError();
}

class _SimpleMessagingService implements MessagingService {
  @override
  Future<Conversation> startConversation({String? coachId, String? memberId}) =>
      throw UnimplementedError();

  @override
  Future<List<Conversation>> getConversations(int page) async => const [
    Conversation(
      id: 'conv-1',
      relationshipId: 'rel-1',
      memberId: 'member-1',
      coachId: 'coach-1',
      coachName: 'Huấn luyện viên Nguyễn Minh Anh',
      status: 'ACTIVE',
      unreadCount: 3,
      lastMessageType: 'TEXT',
      lastMessageContent:
          'Lịch tập tuần sau đã được cập nhật đầy đủ các bài chân và lưng.',
      lastMessageAt: '2026-12-22T09:15:00Z',
    ),
  ];

  @override
  Future<List<ChatMessage>> getMessages(String relationshipId, int page) async =>
      const [];

  @override
  Future<ChatMessage> sendText(
    String relationshipId,
    String content,
    String clientMessageId,
  ) => throw UnimplementedError();

  @override
  Future<void> markRead(String relationshipId, String messageId) async {}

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
