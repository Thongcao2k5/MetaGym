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
import 'package:meta_gym_app/features/ai/presentation/member_ai_suggestion_detail_page.dart';
import 'package:provider/provider.dart';

void main() {
  test('AI answer rejects a completed response without a reply', () {
    expect(
      () => AiAnswerResult.fromJson({
        'requestId': 'request-1',
        'status': 'COMPLETED',
        'reply': null,
      }),
      throwsFormatException,
    );
  });

  test('AI answer decodes structured workoutSuggestion cleanly', () {
    final result = AiAnswerResult.fromJson({
      'requestId': 'req-1',
      'status': 'COMPLETED',
      'reply': {
        'id': 'msg-1',
        'content': 'Gợi ý buổi tập hôm nay.',
        'createdAt': '2026-12-10T10:00:00Z',
        'workoutSuggestion': {
          'title': 'Full Body Nền Tảng',
          'notes': 'Nghỉ 75s',
          'exercises': [
            {'name': 'Leg Press', 'sets': 3, 'reps': '10-12'},
            {'name': 'Machine Chest Press', 'sets': 3, 'reps': '10-12'},
          ],
        },
      },
    });
    expect(result.isComplete, isTrue);
    expect(result.reply?.workoutSuggestion?.title, 'Full Body Nền Tảng');
    expect(result.reply?.workoutSuggestion?.exercises.length, 2);
  });

  test('sends a stable request ID and treats HTTP 202 as processing', () async {
    final adapter = _AiAdapter();
    final api = AiApi(
      ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      ),
    );
    final result = await api.sendQuestion('ai-1', 'Tôi nên tập gì?', 'uuid-1');
    expect(adapter.path, '/ai-conversations/ai-1/messages');
    expect(adapter.receiveTimeout, const Duration(seconds: 120));
    expect(adapter.body, {
      'content': 'Tôi nên tập gì?',
      'clientRequestId': 'uuid-1',
    });
    expect(result.isComplete, isFalse);
    expect(result.reply, isNull);
  });

  testWidgets(
    'AiMessagesPage renders workoutSuggestion card and saves to self-training on tap',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final selfTrainingAdapter = _SelfTrainingCaptureAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: selfTrainingAdapter,
      );

      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: client,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: AiMessagesPage(
              service: _FakeAiService(),
              coachMode: false,
              conversation: const AiConversation(
                id: 'conv-1',
                title: 'Tư vấn cùng Meta AI',
                createdAt: '2026-12-10T10:00:00Z',
                updatedAt: '2026-12-10T10:00:00Z',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter prompt "Bài tập hôm nay" -> sends via Hỏi AI button
      await tester.enterText(find.byType(TextField), 'Bài tập hôm nay');
      await tester.pump();
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();

      expect(find.text('Full Body Nền Tảng'), findsOneWidget);
      expect(find.text('Xem chi tiết'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('ai-open-workout-detail')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-open-workout-detail')));
      await tester.pumpAndSettle();

      expect(find.byType(MemberAiSuggestionDetailPage), findsOneWidget);
      expect(find.text('Đưa vào tập luyện'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('ai-add-workout-to-training-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-add-workout-to-training-btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ai-workout-pick-today')));
      await tester.pumpAndSettle();

      expect(selfTrainingAdapter.lastPath, '/member/self-training-days');
      expect(selfTrainingAdapter.lastBody?['title'], 'Full Body Nền Tảng');
      expect(selfTrainingAdapter.lastBody?['startTime'], '18:00');
      expect((selfTrainingAdapter.lastBody?['exercises'] as List).length, 2);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('ai-suggestion-saved-banner')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('ai-add-workout-to-training-btn')),
          matching: find.textContaining('Đã thêm vào lịch'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('AiAnswerResult decodes mealSuggestion cleanly', () {
    final result = AiAnswerResult.fromJson({
      'requestId': 'req-meal-1',
      'status': 'COMPLETED',
      'reply': {
        'id': 'msg-meal-1',
        'content': 'Thực đơn mẫu.',
        'createdAt': '2026-12-10T10:00:00Z',
        'mealSuggestion': {
          'title': 'Thực đơn mẫu Tăng cơ',
          'totalCalories': 2340,
          'proteinGrams': 124,
          'meals': [
            {
              'mealType': 'BREAKFAST',
              'mealName': '2 trứng ốp la + bánh mì',
              'estimatedCalories': 560,
              'notes': 'Bữa sáng',
            },
          ],
        },
      },
    });
    expect(result.reply?.mealSuggestion?.totalCalories, 2340);
    expect(result.reply?.mealSuggestion?.meals.first.mealTypeLabel, 'Bữa sáng');
  });

  test('AiApi.getTurnStatus handles 202, 200, 404, and non-404 errors', () async {
    final adapter = _TurnStatusAdapter();
    final api = AiApi(
      ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      ),
    );

    adapter.nextStatusCode = 202;
    adapter.nextPayload = {
      'data': {
        'requestId': 'req-1',
        'clientRequestId': 'client-1',
        'status': 'PROCESSING',
        'reply': null,
      },
    };
    final processing = await api.getTurnStatus('conv/1', 'client 1');
    expect(adapter.lastMethod, 'GET');
    expect(adapter.lastPath, '/ai-conversations/conv%2F1/requests/client%201');
    expect(processing?.status, 'PROCESSING');
    expect(processing?.isComplete, isFalse);

    adapter.nextStatusCode = 200;
    adapter.nextPayload = {
      'data': {
        'requestId': 'req-1',
        'status': 'COMPLETED',
        'reply': {
          'id': 'msg-1',
          'content': 'Hoàn tất.',
          'createdAt': '2026-12-17T10:00:00Z',
        },
      },
    };
    final completed = await api.getTurnStatus('conv-1', 'client-1');
    expect(completed?.isComplete, isTrue);
    expect(completed?.reply?.content, 'Hoàn tất.');

    adapter.nextStatusCode = 404;
    adapter.nextPayload = {
      'error': {'code': 'NOT_FOUND', 'message': 'Không tìm thấy'},
    };
    final missing = await api.getTurnStatus('conv-1', 'client-1');
    expect(missing, isNull);

    adapter.nextStatusCode = 500;
    adapter.nextPayload = {
      'error': {'code': 'INTERNAL_ERROR', 'message': 'Lỗi máy chủ'},
    };
    await expectLater(
      api.getTurnStatus('conv-1', 'client-1'),
      throwsA(isA<ApiException>()),
    );
  });
}

class _FakeAiService implements AiService {
  @override
  Future<AiConversation> create() async => throw UnimplementedError();

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<AiConversation>> getConversations(int page) async => const [];

  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async =>
      const [];

  @override
  Future<AiConversation> rename(String id, String title) async =>
      throw UnimplementedError();

  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientRequestId,
  ) async => AiAnswerResult(
    requestId: clientRequestId,
    status: 'COMPLETED',
    reply: const AiReply(
      id: 'reply-1',
      content: 'Đây là buổi tập gợi ý cho bạn.',
      createdAt: '2026-12-10T10:00:01Z',
      workoutSuggestion: AiWorkoutSuggestion(
        title: 'Full Body Nền Tảng',
        notes: 'Nghỉ 75s',
        exercises: [
          AiWorkoutExercise(name: 'Leg Press', sets: 3, reps: '10-12'),
          AiWorkoutExercise(
            name: 'Machine Chest Press',
            sets: 3,
            reps: '10-12',
          ),
        ],
      ),
    ),
  );
}

class _SelfTrainingCaptureAdapter implements HttpClientAdapter {
  String? lastPath;
  Map<String, dynamic>? lastBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastPath = options.path;
    final raw = utf8.decode(
      (await requestStream!.toList()).expand((c) => c).toList(),
    );
    lastBody = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    return ResponseBody.fromString(
      jsonEncode({
        'data': {
          'id': 'std-1',
          'planDate': lastBody?['planDate'] ?? '2026-12-10',
          'title': lastBody?['title'] ?? 'Full Body',
          'startTime': null,
          'notes': lastBody?['notes'] ?? '',
          'exercises': lastBody?['exercises'] ?? const [],
        },
      }),
      201,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _AiAdapter implements HttpClientAdapter {
  String? path;
  Duration? receiveTimeout;
  Map<String, dynamic>? body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    path = options.path;
    receiveTimeout = options.receiveTimeout;
    body = Map<String, dynamic>.from(
      jsonDecode(
        utf8.decode(
          (await requestStream!.toList()).expand((chunk) => chunk).toList(),
        ),
      ) as Map,
    );
    return ResponseBody.fromString(
      jsonEncode({
        'data': {
          'requestId': 'request-1',
          'status': 'PROCESSING',
          'reply': null,
        },
      }),
      202,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _TurnStatusAdapter implements HttpClientAdapter {
  String? lastMethod;
  String? lastPath;
  int nextStatusCode = 200;
  Map<String, dynamic> nextPayload = const {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastMethod = options.method;
    lastPath = options.path;
    return ResponseBody.fromString(
      jsonEncode(nextPayload),
      nextStatusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
