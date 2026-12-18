import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';

void main() {
  const convA = AiConversation(
    id: 'conv-a',
    title: 'Hội thoại A',
    createdAt: '2026-12-17T00:00:00Z',
    updatedAt: '2026-12-17T00:00:00Z',
  );
  const convB = AiConversation(
    id: 'conv-b',
    title: 'Hội thoại B',
    createdAt: '2026-12-17T00:00:00Z',
    updatedAt: '2026-12-17T00:00:00Z',
  );

  Future<void> pumpView(
    WidgetTester tester, {
    required AiService service,
    AiConversation conversation = convA,
    bool coachMode = false,
    Duration processingPollInterval = const Duration(milliseconds: 20),
    int maxProcessingPollAttempts = 10,
    Duration maxProcessingPollDuration = const Duration(seconds: 45),
    DateTime Function()? now,
    VoidCallback? onActivity,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: AiMessagesView(
            service: service,
            conversation: conversation,
            coachMode: coachMode,
            processingPollInterval: processingPollInterval,
            maxProcessingPollAttempts: maxProcessingPollAttempts,
            maxProcessingPollDuration: maxProcessingPollDuration,
            now: now,
            onActivity: onActivity,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    '202 PROCESSING polls getTurnStatus without re-calling sendQuestion and deduplicates reply',
    (tester) async {
      var activityCount = 0;
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async => AiAnswerResult(
          requestId: reqId,
          status: 'PROCESSING',
        ),
        pollSequence: [
          const AiAnswerResult(requestId: 'srv-u1', status: 'PROCESSING'),
          const AiAnswerResult(
            requestId: 'srv-u1',
            status: 'COMPLETED',
            reply: AiReply(
              id: 'reply-1',
              content: 'Đã hoàn tất qua polling.',
              createdAt: '2026-12-17T10:00:05Z',
            ),
          ),
        ],
      );

      await pumpView(
        tester,
        service: service,
        onActivity: () => activityCount++,
      );

      await tester.enterText(find.byType(TextField), 'Lịch tập tuần này');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();

      expect(service.sendCalls, 1);
      expect(service.pollCalls, 0);
      expect(find.textContaining('đang phân tích'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 25));
      expect(service.pollCalls, 1);
      expect(service.sendCalls, 1);

      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 1);
      expect(service.pollCalls, 2);
      expect(find.text('Lịch tập tuần này'), findsOneWidget);
      expect(find.text('Đã hoàn tất qua polling.'), findsOneWidget);
      expect(activityCount, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '202 PROCESSING -> poll FAILED stops polling and allows retry even with empty input',
    (tester) async {
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async {
          if (attempt == 1) {
            return AiAnswerResult(requestId: reqId, status: 'PROCESSING');
          }
          return AiAnswerResult(
            requestId: 'srv-u2',
            status: 'COMPLETED',
            reply: const AiReply(
              id: 'reply-2',
              content: 'Đã trả lời sau khi thử lại.',
              createdAt: '2026-12-17T10:01:00Z',
            ),
          );
        },
        pollSequence: [
          const AiAnswerResult(requestId: 'srv-u1', status: 'FAILED'),
        ],
      );

      await pumpView(tester, service: service);

      await tester.enterText(find.byType(TextField), 'Câu hỏi cần retry');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();

      expect(find.textContaining('đã thất bại'), findsOneWidget);
      expect(find.byKey(const Key('ai-retry-turn')), findsOneWidget);
      // Input remains empty; retry still replays _pendingContent with a new requestId.
      expect(find.widgetWithText(TextField, ''), findsOneWidget);

      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 2);
      expect(service.sentRequestIds[0], isNot(service.sentRequestIds[1]));
      expect(service.sentContents[1], 'Câu hỏi cần retry');
      expect(find.text('Đã trả lời sau khi thử lại.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '202 PROCESSING stops auto-polling at max attempts and recovers via manual check with empty input',
    (tester) async {
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async => AiAnswerResult(
          requestId: reqId,
          status: 'PROCESSING',
        ),
        pollSequence: [
          const AiAnswerResult(requestId: 'srv-u1', status: 'PROCESSING'),
          const AiAnswerResult(requestId: 'srv-u1', status: 'PROCESSING'),
          const AiAnswerResult(
            requestId: 'srv-u1',
            status: 'COMPLETED',
            reply: AiReply(
              id: 'reply-manual',
              content: 'Kết quả kiểm tra thủ công.',
              createdAt: '2026-12-17T10:02:00Z',
            ),
          ),
        ],
      );

      await pumpView(
        tester,
        service: service,
        maxProcessingPollAttempts: 2,
      );

      await tester.enterText(find.byType(TextField), 'Gợi ý thực đơn');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 1);
      expect(service.pollCalls, 2);
      expect(find.byKey(const Key('ai-check-turn-status')), findsOneWidget);
      expect(find.text('Kiểm tra lại kết quả'), findsOneWidget);
      expect(find.byKey(const Key('ai-retry-turn')), findsNothing);
      expect(find.widgetWithText(TextField, ''), findsOneWidget);

      await tester.tap(find.byKey(const Key('ai-check-turn-status')));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 1);
      expect(service.pollCalls, 3);
      expect(find.text('Kết quả kiểm tra thủ công.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '202 PROCESSING stops auto-polling when maxProcessingPollDuration is reached',
    (tester) async {
      var fakeNow = DateTime.utc(2026, 12, 17, 10, 0, 0);
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async => AiAnswerResult(
          requestId: reqId,
          status: 'PROCESSING',
        ),
        pollSequence: [
          const AiAnswerResult(requestId: 'srv-u1', status: 'PROCESSING'),
          const AiAnswerResult(requestId: 'srv-u1', status: 'PROCESSING'),
          const AiAnswerResult(requestId: 'srv-u1', status: 'PROCESSING'),
        ],
      );

      await pumpView(
        tester,
        service: service,
        processingPollInterval: const Duration(seconds: 3),
        maxProcessingPollAttempts: 10,
        maxProcessingPollDuration: const Duration(seconds: 5),
        now: () => fakeNow,
      );

      await tester.enterText(find.byType(TextField), 'Kiểm tra giới hạn thời gian');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();

      fakeNow = fakeNow.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(service.pollCalls, 1);

      fakeNow = fakeNow.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(service.pollCalls, 2);
      expect(service.sendCalls, 1);
      expect(find.byKey(const Key('ai-check-turn-status')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mid-flight network failure checks getTurnStatus and recovers completed reply with zero duplicate send',
    (tester) async {
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async {
          throw const ApiException(
            kind: ApiExceptionKind.network,
            message: 'Mất kết nối mạng.',
          );
        },
        pollSequence: [
          const AiAnswerResult(
            requestId: 'srv-recovered',
            status: 'COMPLETED',
            reply: AiReply(
              id: 'reply-recovered',
              content: 'Khôi phục thành công không gọi lại AI.',
              createdAt: '2026-12-17T10:03:00Z',
            ),
          ),
        ],
      );

      await pumpView(tester, service: service);

      await tester.enterText(find.byType(TextField), 'Câu hỏi mất mạng');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 1);
      expect(service.pollCalls, 1);
      expect(service.polledRequestIds.single, service.sentRequestIds.single);
      expect(
        find.text('Khôi phục thành công không gọi lại AI.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mid-flight network failure with offline status check preserves check & retry with empty input',
    (tester) async {
      var failStatusCheck = true;
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async {
          throw const ApiException(
            kind: ApiExceptionKind.network,
            message: 'Mất kết nối mạng.',
          );
        },
        onPoll: (reqId, attempt) async {
          if (failStatusCheck) {
            throw const ApiException(
              kind: ApiExceptionKind.network,
              message: 'Vẫn mất mạng.',
            );
          }
          return const AiAnswerResult(
            requestId: 'srv-net-ok',
            status: 'COMPLETED',
            reply: AiReply(
              id: 'reply-net-ok',
              content: 'Đã lấy lại được kết quả khi có mạng.',
              createdAt: '2026-12-17T10:04:00Z',
            ),
          );
        },
      );

      await pumpView(tester, service: service);

      await tester.enterText(find.byType(TextField), 'Câu hỏi offline');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 1);
      expect(service.pollCalls, 1);
      expect(find.text('Mất kết nối mạng.'), findsOneWidget);
      expect(find.byKey(const Key('ai-check-turn-status')), findsOneWidget);
      expect(find.byKey(const Key('ai-retry-turn')), findsOneWidget);

      // Clear input explicitly; check button must still work with empty input.
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      failStatusCheck = false;

      await tester.tap(find.byKey(const Key('ai-check-turn-status')));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 1);
      expect(service.pollCalls, 2);
      expect(
        find.text('Đã lấy lại được kết quả khi có mạng.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'differentiates 409 AI_TURN_PROCESSING, REQUEST_ID_CONFLICT, DRAFT_CONFLICT, 429, and 503',
    (tester) async {
      late ApiException nextError;
      var shouldThrow = true;
      var reloadedOnce = false;
      final service = _TurnRecoveryFixture(
        onGetMessages: (convId, page) async {
          if (!reloadedOnce) return const [];
          return const [
            AiMessage(
              id: 'turn-a-user',
              role: 'USER',
              content: 'Câu hỏi A từ thiết bị khác',
              status: 'COMPLETED',
              createdAt: '2026-12-17T10:04:50Z',
            ),
            AiMessage(
              id: 'turn-a-reply',
              role: 'ASSISTANT',
              content: 'Phản hồi của A.',
              status: 'COMPLETED',
              createdAt: '2026-12-17T10:04:55Z',
            ),
          ];
        },
        onSend: (reqId, attempt) async {
          if (shouldThrow) throw nextError;
          if (attempt == 2) {
            return const AiAnswerResult(
              requestId: 'srv-b-user',
              status: 'COMPLETED',
              reply: AiReply(
                id: 'reply-b',
                content: 'Phản hồi riêng của B.',
                createdAt: '2026-12-17T10:05:01Z',
              ),
            );
          }
          return const AiAnswerResult(
            requestId: 'srv-ok',
            status: 'COMPLETED',
            reply: AiReply(
              id: 'reply-ok',
              content: 'Hoàn tất sau lỗi.',
              createdAt: '2026-12-17T10:05:00Z',
            ),
          );
        },
        onPoll: (reqId, attempt) async => null,
      );

      await pumpView(tester, service: service);

      // 1) 409 AI_TURN_PROCESSING -> must NOT show check-status or poll rejected id;
      //    allows reload (showing A's reply) then single retry for B.
      nextError = const ApiException(
        kind: ApiExceptionKind.request,
        statusCode: 409,
        code: 'AI_TURN_PROCESSING',
        message: 'Lượt hỏi trước đang xử lý.',
      );
      await tester.enterText(find.byType(TextField), 'Câu hỏi B sau 409');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      expect(find.text('Lượt hỏi trước đang xử lý.'), findsOneWidget);
      expect(find.byKey(const Key('ai-check-turn-status')), findsNothing);
      expect(find.byKey(const Key('ai-reload-conversation')), findsOneWidget);
      expect(find.byKey(const Key('ai-retry-turn')), findsOneWidget);
      expect(service.pollCalls, 0);
      // B's optimistic PROCESSING bubble was removed on 409.
      expect(find.text('Câu hỏi B sau 409'), findsOneWidget); // only in restored TextField

      reloadedOnce = true;
      await tester.tap(find.byKey(const Key('ai-reload-conversation')));
      await tester.pumpAndSettle();
      expect(find.text('Câu hỏi A từ thiết bị khác'), findsOneWidget);
      expect(find.text('Phản hồi của A.'), findsOneWidget);
      expect(service.pollCalls, 0);

      shouldThrow = false;
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();
      expect(service.sendCalls, 2);
      expect(service.pollCalls, 0);
      expect(find.text('Câu hỏi B sau 409'), findsOneWidget);
      expect(find.text('Phản hồi riêng của B.'), findsOneWidget);

      // 2) 409 REQUEST_ID_CONFLICT -> regenerates _pendingRequestId on retry
      shouldThrow = true;
      nextError = const ApiException(
        kind: ApiExceptionKind.request,
        statusCode: 409,
        code: 'REQUEST_ID_CONFLICT',
        message: 'Mã yêu cầu bị trùng.',
      );
      await tester.enterText(find.byType(TextField), 'Câu hỏi trùng ID');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      expect(find.text('Mã yêu cầu bị trùng.'), findsOneWidget);
      shouldThrow = false;
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();
      expect(service.sentRequestIds, hasLength(4));
      expect(service.sentRequestIds[2], isNot(service.sentRequestIds[3]));

      // 3) 409 DRAFT_CONFLICT -> reload guidance
      shouldThrow = true;
      nextError = const ApiException(
        kind: ApiExceptionKind.request,
        statusCode: 409,
        code: 'DRAFT_CONFLICT',
        message: '',
      );
      await tester.enterText(find.byType(TextField), 'Cập nhật nháp');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hãy tải lại để tránh ghi đè'), findsOneWidget);

      // 4) 429 AI_RATE_LIMITED -> preserves message & retry works with empty input
      nextError = const ApiException(
        kind: ApiExceptionKind.request,
        statusCode: 429,
        code: 'AI_RATE_LIMITED',
        message: 'Bạn gửi quá nhanh, vui lòng đợi.',
      );
      await tester.enterText(find.byType(TextField), 'Câu hỏi rate limit');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      expect(find.text('Bạn gửi quá nhanh, vui lòng đợi.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      shouldThrow = false;
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();
      expect(service.sentContents.last, 'Câu hỏi rate limit');
      expect(find.text('Hoàn tất sau lỗi.'), findsWidgets);
    },
  );

  testWidgets(
    'Coach action retry replays _pendingContent and _pendingAction when input is empty',
    (tester) async {
      final adapter = _CoachRetryAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final api = AiApi(client);

      await pumpView(tester, service: api, coachMode: true);

      // Initial message prompts coach to SELECT_STUDENT
      await tester.enterText(find.byType(TextField), 'Lập giáo án cho học viên');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      expect(find.text('Nguyễn Văn A'), findsOneWidget);

      // Tap student card -> first attempt fails with 503
      adapter.failNextSend = true;
      await tester.tap(find.text('Nguyễn Văn A'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Dịch vụ AI chưa sẵn sàng'), findsOneWidget);
      expect(find.widgetWithText(TextField, ''), findsOneWidget);
      expect(find.byKey(const Key('ai-retry-turn')), findsOneWidget);

      // Tap retry -> replays BOTH _pendingContent and _pendingAction with same requestId
      adapter.failNextSend = false;
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();

      expect(adapter.sentBodies, hasLength(3));
      expect(adapter.sentBodies[1]['clientRequestId'],
          adapter.sentBodies[2]['clientRequestId']);
      expect(adapter.sentBodies[2]['content'], 'Chọn học viên: Nguyễn Văn A');
      expect(adapter.sentBodies[2]['coachAction'], {
        'type': 'SELECT_STUDENT',
        'memberId': 'm-1',
      });
      expect(find.byKey(const Key('coach-ai-select-week-card')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switching conversation A -> B drops late response/poll from A and preserves B input',
    (tester) async {
      final completer = Completer<AiAnswerResult>();
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) => completer.future,
      );

      await pumpView(tester, service: service, conversation: convA);

      await tester.enterText(find.byType(TextField), 'Câu hỏi của A');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();

      // Switch to conversation B in-place (triggers didUpdateWidget) and type in B.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: AiMessagesView(
              service: service,
              conversation: convB,
              coachMode: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Nháp đang gõ ở B');
      await tester.pump();

      // Complete A's late failed response -> must NOT leak into B or overwrite B's text.
      completer.completeError(
        const ApiException(
          kind: ApiExceptionKind.server,
          statusCode: 503,
          message: 'Lỗi của A',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'Nháp đang gõ ở B'), findsOneWidget);
      expect(find.textContaining('Dịch vụ AI chưa sẵn sàng'), findsNothing);
      expect(find.text('Câu hỏi của A'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('QA recovery 409 must not poll rejected id', (tester) async {
    final service = _TurnRecoveryFixture(
      onSend: (id, attempt) async {
        throw const ApiException(
          kind: ApiExceptionKind.request,
          statusCode: 409,
          code: 'AI_TURN_PROCESSING',
          message: 'Busy',
        );
      },
      onPoll: (id, n) async => null,
    );
    await pumpView(tester, service: service);
    await tester.enterText(find.byType(TextField), 'Q2');
    await tester.tap(find.text('Hỏi AI'));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('ai-check-turn-status')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('ai-check-turn-status')));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Không tìm thấy yêu cầu AI'), findsNothing);
    expect(
      service.polledRequestIds,
      isNot(contains(service.sentRequestIds.single)),
    );
  });

  testWidgets('QA retry must preserve newly typed content', (tester) async {
    final service = _TurnRecoveryFixture(
      onSend: (id, attempt) async {
        if (attempt == 1) {
          throw const ApiException(
            kind: ApiExceptionKind.request,
            statusCode: 503,
            code: 'AI_TEMPORARILY_UNAVAILABLE',
            message: 'busy',
          );
        }
        return const AiAnswerResult(
          requestId: 'ok',
          status: 'COMPLETED',
          reply: AiReply(
            id: 'r1',
            content: 'Done',
            createdAt: '2026-12-17T10:05:00Z',
          ),
        );
      },
    );
    await pumpView(tester, service: service);
    await tester.enterText(find.byType(TextField), 'Q1');
    await tester.tap(find.text('Hỏi AI'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Q2 typing');
    await tester.tap(find.byKey(const Key('ai-retry-turn')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Q2 typing',
    );
  });

  testWidgets(
    'retry success preserves Vietnamese diacritics, spaces, and cursor selection',
    (tester) async {
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async {
          if (attempt == 1) {
            throw const ApiException(
              kind: ApiExceptionKind.server,
              statusCode: 503,
              code: 'AI_TEMPORARILY_UNAVAILABLE',
              message: 'busy',
            );
          }
          return const AiAnswerResult(
            requestId: 'srv-q1',
            status: 'COMPLETED',
            reply: AiReply(
              id: 'reply-q1',
              content: 'Đã trả lời Q1.',
              createdAt: '2026-12-17T10:06:00Z',
            ),
          );
        },
      );

      await pumpView(tester, service: service);
      await tester.enterText(find.byType(TextField), 'Câu hỏi thứ nhất');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      const drafted = '  Lịch tập chân mới ổn không ạ?  ';
      final controller =
          tester.widget<TextField>(find.byType(TextField)).controller!;
      controller.value = const TextEditingValue(
        text: drafted,
        selection: TextSelection.collapsed(offset: 12),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();

      expect(service.sentContents, ['Câu hỏi thứ nhất', 'Câu hỏi thứ nhất']);
      expect(find.text('Đã trả lời Q1.'), findsOneWidget);
      expect(controller.text, drafted);
      expect(controller.selection, const TextSelection.collapsed(offset: 12));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retry failure (503 twice) keeps newly typed draft intact without overwriting with Q1',
    (tester) async {
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async {
          throw const ApiException(
            kind: ApiExceptionKind.server,
            statusCode: 503,
            code: 'AI_TEMPORARILY_UNAVAILABLE',
            message: 'busy',
          );
        },
      );

      await pumpView(tester, service: service);
      await tester.enterText(find.byType(TextField), 'Q1 lỗi liên tiếp');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Bản nháp Q2 mới');
      await tester.pump();

      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 2);
      expect(service.sentContents, ['Q1 lỗi liên tiếp', 'Q1 lỗi liên tiếp']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Bản nháp Q2 mới',
      );
      expect(find.byKey(const Key('ai-retry-turn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retry returning 202 PROCESSING -> polling 200 COMPLETED preserves newly typed draft',
    (tester) async {
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) async {
          if (attempt == 1) {
            throw const ApiException(
              kind: ApiExceptionKind.server,
              statusCode: 503,
              code: 'SERVICE_UNAVAILABLE',
              message: 'down',
            );
          }
          return AiAnswerResult(requestId: reqId, status: 'PROCESSING');
        },
        pollSequence: [
          const AiAnswerResult(
            requestId: 'srv-q1-async',
            status: 'COMPLETED',
            reply: AiReply(
              id: 'reply-q1-async',
              content: 'Xong qua 202 polling.',
              createdAt: '2026-12-17T10:07:00Z',
            ),
          ),
        ],
      );

      await pumpView(tester, service: service);
      await tester.enterText(find.byType(TextField), 'Q1 qua 202');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Nháp Q2 trong lúc chờ');
      await tester.pump();

      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Nháp Q2 trong lúc chờ',
      );

      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 2);
      expect(service.pollCalls, 1);
      expect(find.text('Xong qua 202 polling.'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Nháp Q2 trong lúc chờ',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switching conversation A -> B during retry isolates late completion/error and preserves B',
    (tester) async {
      final retryCompleter = Completer<AiAnswerResult>();
      var attemptCount = 0;
      final service = _TurnRecoveryFixture(
        onSend: (reqId, attempt) {
          attemptCount = attempt;
          if (attempt == 1) {
            return Future.error(
              const ApiException(
                kind: ApiExceptionKind.server,
                statusCode: 503,
                code: 'AI_TEMPORARILY_UNAVAILABLE',
                message: 'busy',
              ),
            );
          }
          return retryCompleter.future;
        },
      );

      await pumpView(tester, service: service, conversation: convA);
      await tester.enterText(find.byType(TextField), 'Q1 ở hội thoại A');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Nháp tạm ở A');
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pump();
      expect(attemptCount, 2);

      // Switch to B while A's retry is in flight.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: AiMessagesView(
              service: service,
              conversation: convB,
              coachMode: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Câu hỏi mới ở B');
      await tester.pump();

      retryCompleter.complete(
        const AiAnswerResult(
          requestId: 'srv-a-late',
          status: 'COMPLETED',
          reply: AiReply(
            id: 'reply-a-late',
            content: 'Phản hồi muộn của A.',
            createdAt: '2026-12-17T10:08:00Z',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Phản hồi muộn của A.'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Câu hỏi mới ở B',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Coach action SELECT_STUDENT retry preserves newly typed draft and keeps coachAction',
    (tester) async {
      final adapter = _CoachRetryAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final api = AiApi(client);

      await pumpView(tester, service: api, coachMode: true);
      await tester.enterText(find.byType(TextField), 'Lập giáo án');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      adapter.failNextSend = true;
      await tester.tap(find.text('Nguyễn Văn A'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Ghi chú giáo án mới');
      await tester.pump();

      adapter.failNextSend = false;
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();

      expect(adapter.sentBodies, hasLength(3));
      expect(adapter.sentBodies[2]['coachAction'], {
        'type': 'SELECT_STUDENT',
        'memberId': 'm-1',
      });
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Ghi chú giáo án mới',
      );
      expect(find.byKey(const Key('coach-ai-select-week-card')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  const codexResult = AiAnswerResult(
    requestId: 'server-id',
    status: 'COMPLETED',
    reply: AiReply(
      id: 'reply-id',
      content: 'Fresh answer',
      createdAt: '2026-12-17T10:05:00Z',
    ),
  );
  const codexBlank = AiConversation(
    id: '',
    title: 'New',
    createdAt: '2026-12-17T10:05:00Z',
    updatedAt: '2026-12-17T10:05:00Z',
  );

  testWidgets('R5 late reload must not erase a completed reply', (
    tester,
  ) async {
    final reload = Completer<List<AiMessage>>();
    int loads = 0;
    final s = _TurnRecoveryFixture(
      onGetMessages: (c, p) async {
        if (++loads == 1) return const [];
        return reload.future;
      },
      onSend: (id, n) async {
        if (n == 1) {
          throw const ApiException(
            kind: ApiExceptionKind.request,
            statusCode: 409,
            code: 'AI_TURN_PROCESSING',
            message: 'Busy',
          );
        }
        return codexResult;
      },
    );
    await pumpView(tester, service: s);
    await tester.enterText(find.byType(TextField), 'questionB');
    await tester.tap(find.text('Hỏi AI'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ai-reload-conversation')));
    await tester.pump();
    expect(loads, 2);
    final btn = find.text('Hỏi AI');
    if (btn.evaluate().isNotEmpty) {
      await tester.tap(btn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    if (s.sendCalls == 2) expect(find.text('Fresh answer'), findsOneWidget);
    reload.complete([]);
    await tester.pumpAndSettle();
    if (s.sendCalls == 2) {
      expect(
        find.text('Fresh answer'),
        findsOneWidget,
        reason: 'reply disappeared after old GET',
      );
    } else {
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'questionB',
      );
    }
  });

  testWidgets('R6 typing during first conversation creation', (tester) async {
    final s = _TurnRecoveryFixture(onSend: (id, n) async => codexResult);
    final createGate = Completer<AiConversation>();
    s.createFn = () => createGate.future;
    await pumpView(tester, service: s, conversation: codexBlank);
    await tester.enterText(find.byType(TextField), 'questionA');
    await tester.tap(find.text('Hỏi AI'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Next unsent draft');
    createGate.complete(convA);
    await tester.pumpAndSettle();
    expect(s.sentContents, ['questionA']);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Next unsent draft',
    );
  });

  testWidgets(
    'R7 create failure then retry success clears original unchanged question',
    (tester) async {
      final s = _TurnRecoveryFixture(onSend: (id, n) async => codexResult);
      int n = 0;
      s.createFn = () async {
        if (++n == 1) throw Exception('offline');
        return convA;
      };
      await pumpView(tester, service: s, conversation: codexBlank);
      await tester.enterText(find.byType(TextField), 'questionA');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();
      expect(s.sentContents, ['questionA']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
    },
  );

  testWidgets(
    'R5: after reload completes (success or error), B sends once, Coach action unlocks, and stale _load cannot erase reply',
    (tester) async {
      final reloadGate = Completer<List<AiMessage>>();
      final staleInitialLoadGate = Completer<List<AiMessage>>();
      var loadCount = 0;
      final service = _TurnRecoveryFixture(
        onGetMessages: (convId, page) {
          loadCount++;
          if (loadCount == 1) return staleInitialLoadGate.future;
          return reloadGate.future;
        },
        onSend: (reqId, attempt) async {
          if (attempt == 1) {
            throw const ApiException(
              kind: ApiExceptionKind.request,
              statusCode: 409,
              code: 'AI_TURN_PROCESSING',
              message: 'Busy',
            );
          }
          return codexResult;
        },
      );

      // Start with stale initial load pending; complete initial load first with Coach SELECT_STUDENT.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: AiMessagesView(
              service: service,
              conversation: convA,
              coachMode: true,
            ),
          ),
        ),
      );
      await tester.pump();
      staleInitialLoadGate.complete(const [
        AiMessage(
          id: 'coach-prompt',
          role: 'ASSISTANT',
          content: 'Chọn học viên',
          status: 'COMPLETED',
          createdAt: '2026-12-17T10:00:00Z',
          coachAction: {
            'type': 'SELECT_STUDENT',
            'members': [
              {'memberId': 'm-1', 'memberName': 'Nguyễn Văn A'},
            ],
          },
        ),
      ]);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'questionB');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      // Reload #1 fails -> must cleanly unlock sending.
      await tester.tap(find.byKey(const Key('ai-reload-conversation')));
      await tester.pump();
      // While reloading, Coach action tap must be blocked.
      await tester.tap(find.text('Nguyễn Văn A'));
      await tester.pump();
      expect(service.sendCalls, 1);

      reloadGate.completeError(
        const ApiException(
          kind: ApiExceptionKind.network,
          message: 'Mạng chập chờn',
        ),
      );
      await tester.pumpAndSettle();

      // Now unlocked after reload error: retry sends B once and renders Fresh answer.
      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();

      expect(service.sendCalls, 2);
      expect(find.text('Fresh answer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'R5: stale _load() completing after a newer send cannot erase Fresh answer',
    (tester) async {
      final initialLoad = Completer<List<AiMessage>>();
      final service = _TurnRecoveryFixture(
        onGetMessages: (convId, page) => initialLoad.future,
        onSend: (reqId, attempt) async => codexResult,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: AiMessagesView(
              service: service,
              conversation: convA,
              coachMode: false,
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'Câu hỏi mới');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      expect(find.text('Fresh answer'), findsOneWidget);

      // Stale _load() returns old empty list -> must be ignored by _messagesVersion guard.
      initialLoad.complete(const []);
      await tester.pumpAndSettle();

      expect(find.text('Fresh answer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'R6: typing Vietnamese diacritics, spaces, and mid-string selection during create() is preserved on create success and create failure, and chat switch drops stale create',
    (tester) async {
      // 1) Create success preserves diacritics, spaces, and cursor offset.
      final createGate1 = Completer<AiConversation>();
      final service1 = _TurnRecoveryFixture(onSend: (id, n) async => codexResult)
        ..createFn = () => createGate1.future;

      await pumpView(tester, service: service1, conversation: codexBlank);
      await tester.enterText(find.byType(TextField), 'Câu đầu tiên');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();

      const drafted = '  Tập ngực trên 4 hiệp nhé!  ';
      final controller1 =
          tester.widget<TextField>(find.byType(TextField)).controller!;
      controller1.value = const TextEditingValue(
        text: drafted,
        selection: TextSelection.collapsed(offset: 10),
      );
      await tester.pump();

      createGate1.complete(convA);
      await tester.pumpAndSettle();

      expect(service1.sentContents, ['Câu đầu tiên']);
      expect(controller1.text, drafted);
      expect(controller1.selection, const TextSelection.collapsed(offset: 10));

      // 2) Create failure preserves newly typed draft & selection.
      final createGate2 = Completer<AiConversation>();
      final service2 = _TurnRecoveryFixture(onSend: (id, n) async => codexResult)
        ..createFn = () => createGate2.future;

      await pumpView(tester, service: service2, conversation: codexBlank);
      await tester.enterText(find.byType(TextField), 'Câu tạo lỗi');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();

      final controller2 =
          tester.widget<TextField>(find.byType(TextField)).controller!;
      controller2.value = const TextEditingValue(
        text: drafted,
        selection: TextSelection.collapsed(offset: 8),
      );
      await tester.pump();

      createGate2.completeError(
        const ApiException(
          kind: ApiExceptionKind.server,
          statusCode: 503,
          message: 'Lỗi tạo hội thoại',
        ),
      );
      await tester.pumpAndSettle();

      expect(controller2.text, drafted);
      expect(controller2.selection, const TextSelection.collapsed(offset: 8));
      expect(find.byKey(const Key('ai-retry-turn')), findsOneWidget);

      // 3) Switching conversation during create() drops stale create cleanly.
      final createGate3 = Completer<AiConversation>();
      final service3 = _TurnRecoveryFixture(onSend: (id, n) async => codexResult)
        ..createFn = () => createGate3.future;

      await pumpView(tester, service: service3, conversation: codexBlank);
      await tester.enterText(find.byType(TextField), 'Câu đang tạo ở tab cũ');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: AiMessagesView(
              service: service3,
              conversation: convB,
              coachMode: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Nháp ở B');

      createGate3.complete(convA);
      await tester.pumpAndSettle();

      expect(service3.sendCalls, 0);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Nháp ở B',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'R7: create failure -> user edits to other then back to questionA -> retry preserves questionA in composer',
    (tester) async {
      var creates = 0;
      final service = _TurnRecoveryFixture(onSend: (id, n) async => codexResult)
        ..createFn = () async {
          if (++creates == 1) {
            throw const ApiException(
              kind: ApiExceptionKind.network,
              message: 'offline',
            );
          }
          return convA;
        };

      await pumpView(tester, service: service, conversation: codexBlank);
      await tester.enterText(find.byType(TextField), 'questionA');
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      // User manually edits to 'other', then back to 'questionA'.
      await tester.enterText(find.byType(TextField), 'other');
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'questionA');
      await tester.pump();

      await tester.tap(find.byKey(const Key('ai-retry-turn')));
      await tester.pumpAndSettle();

      expect(service.sentContents, ['questionA']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'questionA',
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _TurnRecoveryFixture implements AiService, AiTurnStatusService {
  _TurnRecoveryFixture({
    required this.onSend,
    this.pollSequence = const [],
    this.onPoll,
    this.onGetMessages,
  });

  final Future<AiAnswerResult> Function(String requestId, int attempt) onSend;
  final List<AiAnswerResult?> pollSequence;
  final Future<AiAnswerResult?> Function(String requestId, int attempt)? onPoll;
  final Future<List<AiMessage>> Function(String conversationId, int page)?
  onGetMessages;

  int sendCalls = 0;
  int pollCalls = 0;
  final List<String> sentRequestIds = [];
  final List<String> sentContents = [];
  final List<String> polledRequestIds = [];

  @override
  Future<AiConversation> create() =>
      createFn != null ? createFn!() : throw UnimplementedError();
  Future<AiConversation> Function()? createFn;

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<AiConversation>> getConversations(int page) async => const [];

  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async =>
      onGetMessages != null ? onGetMessages!(conversationId, page) : const [];

  @override
  Future<AiConversation> rename(String id, String title) async =>
      throw UnimplementedError();

  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientRequestId,
  ) {
    sendCalls++;
    sentRequestIds.add(clientRequestId);
    sentContents.add(content);
    return onSend(clientRequestId, sendCalls);
  }

  @override
  Future<AiAnswerResult?> getTurnStatus(
    String conversationId,
    String clientRequestId,
  ) async {
    pollCalls++;
    polledRequestIds.add(clientRequestId);
    if (onPoll != null) {
      return onPoll!(clientRequestId, pollCalls);
    }
    final index = pollCalls - 1;
    if (index < pollSequence.length) {
      return pollSequence[index];
    }
    return pollSequence.isEmpty ? null : pollSequence.last;
  }
}

class _CoachRetryAdapter implements HttpClientAdapter {
  bool failNextSend = false;
  final List<Map<String, dynamic>> sentBodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'GET' && options.path.endsWith('/messages')) {
      return _json(200, {'data': []});
    }
    final raw = utf8.decode(
      (await requestStream!.toList()).expand((c) => c).toList(),
    );
    final body = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    sentBodies.add(body);

    if (failNextSend) {
      return _json(503, {
        'error': {
          'code': 'SERVICE_UNAVAILABLE',
          'message': 'Dịch vụ tạm thời gián đoạn.',
        },
      });
    }

    final action = body['coachAction'] as Map<String, dynamic>?;
    if (action == null) {
      return _json(201, {
        'data': {
          'requestId': 'u-1',
          'status': 'COMPLETED',
          'reply': {
            'id': 'a-1',
            'content': 'Hãy chọn học viên.',
            'createdAt': '2026-12-17T10:00:00Z',
            'coachAction': {
              'type': 'SELECT_STUDENT',
              'members': [
                {'memberId': 'm-1', 'memberName': 'Nguyễn Văn A'},
              ],
            },
          },
        },
      });
    }

    if (action['type'] == 'SELECT_STUDENT') {
      return _json(201, {
        'data': {
          'requestId': 'u-2',
          'status': 'COMPLETED',
          'reply': {
            'id': 'a-2',
            'content': 'Hãy chọn tuần áp dụng.',
            'createdAt': '2026-12-17T10:00:01Z',
            'coachAction': {
              'type': 'SELECT_WEEK',
              'memberName': 'Nguyễn Văn A',
              'weekOptions': [
                {'weekStart': '2026-12-21', 'label': 'Tuần 21/12 - 27/12'},
              ],
            },
          },
        },
      });
    }

    return _json(400, {
      'error': {'code': 'BAD_REQUEST', 'message': 'Không hợp lệ'},
    });
  }

  ResponseBody _json(int status, Map<String, dynamic> data) =>
      ResponseBody.fromString(
        jsonEncode(data),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}
