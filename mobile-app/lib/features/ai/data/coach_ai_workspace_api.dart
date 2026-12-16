import 'package:meta_gym_app/core/network/api_client.dart';

class CoachAiWorkspaceApi {
  const CoachAiWorkspaceApi(this.client);
  final ApiClient client;
  Future<List<Map<String, dynamic>>> pending(String memberId) async =>
      (await client.get<List<Map<String, dynamic>>>(
        '/coach/ai-plans',
        queryParameters: {'memberId': memberId},
        decode: (v) => (v as List)
            .map((i) => Map<String, dynamic>.from(i as Map))
            .toList(),
      )).data;
  Future<Map<String, dynamic>> get(String id) async =>
      (await client.get<Map<String, dynamic>>(
        '/coach/ai-plans/${Uri.encodeComponent(id)}',
        decode: (v) => Map<String, dynamic>.from(v as Map),
      )).data;
  Future<Map<String, dynamic>> act(
    String id,
    String action,
    int revision, {
    Map<String, Object?>? payload,
    bool? replaceExisting,
  }) async => (await client.post<Map<String, dynamic>>(
    '/coach/ai-plans/${Uri.encodeComponent(id)}/$action',
    body: {
      'revision': revision,
      'payload': ?payload,
      'replaceExisting': ?replaceExisting,
    },
    decode: (v) => Map<String, dynamic>.from(v as Map),
  )).data;
}
