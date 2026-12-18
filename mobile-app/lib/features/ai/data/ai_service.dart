import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';

abstract interface class AiService {
  Future<List<AiConversation>> getConversations(int page);
  Future<AiConversation> create();
  Future<AiConversation> rename(String id, String title);
  Future<void> delete(String id);
  Future<List<AiMessage>> getMessages(String conversationId, int page);
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientRequestId,
  );
}

abstract interface class AiTurnStatusService {
  Future<AiAnswerResult?> getTurnStatus(
    String conversationId,
    String clientRequestId,
  );
}

abstract interface class AiConversationSearchService {
  Future<List<AiConversation>> searchConversations(String query, int page);
}

class AiApi
    implements AiService, AiConversationSearchService, AiTurnStatusService {
  const AiApi(this.client);
  final ApiClient client;

  @override
  Future<List<AiConversation>> getConversations(int page) async =>
      (await client.get<List<AiConversation>>(
        '/ai-conversations',
        queryParameters: {'page': page, 'pageSize': 20},
        decode: (value) =>
            (value as List).map(AiConversation.fromJson).toList(),
      )).data;

  @override
  Future<List<AiConversation>> searchConversations(
    String query,
    int page,
  ) async => (await client.get<List<AiConversation>>(
    '/ai-conversations',
    queryParameters: {
      'page': page,
      'pageSize': 20,
      if (query.isNotEmpty) 'q': query,
    },
    decode: (value) => (value as List).map(AiConversation.fromJson).toList(),
  )).data;

  @override
  Future<AiConversation> create() async => (await client.post<AiConversation>(
    '/ai-conversations',
    body: <String, Object?>{},
    decode: AiConversation.fromJson,
  )).data;

  @override
  Future<AiConversation> rename(String id, String title) async =>
      (await client.patch<AiConversation>(
        '/ai-conversations/${Uri.encodeComponent(id)}',
        body: {'title': title},
        decode: AiConversation.fromJson,
      )).data;

  @override
  Future<void> delete(String id) async {
    await client.delete<Map<String, dynamic>>(
      '/ai-conversations/${Uri.encodeComponent(id)}',
      decode: (value) => Map<String, dynamic>.from(value as Map),
    );
  }

  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async =>
      (await client.get<List<AiMessage>>(
        '/ai-conversations/${Uri.encodeComponent(conversationId)}/messages',
        queryParameters: {'page': page, 'pageSize': 20},
        decode: (value) => (value as List).map(AiMessage.fromJson).toList(),
      )).data;

  Future<AiAnswerResult> sendCoachAction(
    String conversationId,
    String content,
    String requestId,
    Map<String, Object?> action,
  ) async => (await client.post<AiAnswerResult>(
    '/ai-conversations/${Uri.encodeComponent(conversationId)}/messages',
    body: {
      'content': content,
      'clientRequestId': requestId,
      'coachAction': action,
    },
    receiveTimeout: const Duration(seconds: 120),
    decode: AiAnswerResult.fromJson,
  )).data;

  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientRequestId,
  ) async => (await client.post<AiAnswerResult>(
    '/ai-conversations/${Uri.encodeComponent(conversationId)}/messages',
    body: {'content': content, 'clientRequestId': clientRequestId},
    receiveTimeout: const Duration(seconds: 120),
    decode: AiAnswerResult.fromJson,
  )).data;

  @override
  Future<AiAnswerResult?> getTurnStatus(
    String conversationId,
    String clientRequestId,
  ) async {
    try {
      return (await client.get<AiAnswerResult>(
        '/ai-conversations/${Uri.encodeComponent(conversationId)}/requests/${Uri.encodeComponent(clientRequestId)}',
        decode: AiAnswerResult.fromJson,
      )).data;
    } on ApiException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }
}
