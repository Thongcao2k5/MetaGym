import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';

class FaceIdStatus {
  const FaceIdStatus({
    required this.enrolled,
    required this.loginEnabled,
    required this.paymentEnabled,
  });
  factory FaceIdStatus.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return FaceIdStatus(
      enrolled: json['enrolled'] == true,
      loginEnabled: json['loginEnabled'] == true,
      paymentEnabled: json['paymentEnabled'] == true,
    );
  }
  final bool enrolled;
  final bool loginEnabled;
  final bool paymentEnabled;
}

class FaceIdDeviceStore {
  const FaceIdDeviceStore([this._storage = const FlutterSecureStorage()]);
  final FlutterSecureStorage _storage;
  String _key(String email) =>
      'face_id_device_v1_${email.trim().toLowerCase()}';
  static Map<String, String> createBinding() {
    final random = Random.secure();
    String secret() => List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return {'deviceId': secret(), 'deviceSecret': secret()};
  }

  Future<Map<String, String>?> read(String email) async {
    final raw = await _storage.read(key: _key(email));
    if (raw == null) return null;
    return Map<String, String>.from(jsonDecode(raw) as Map);
  }

  Future<void> write(String email, Map<String, String> binding) =>
      _storage.write(key: _key(email), value: jsonEncode(binding));
  Future<void> remove(String email) => _storage.delete(key: _key(email));
}

class FaceIdApi {
  const FaceIdApi(this.client);
  final ApiClient client;
  static const enabled = bool.fromEnvironment('ENABLE_FACE_ID');
  static bool get supported =>
      enabled && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async => (await client.post<Map<String, dynamic>>(
    '/face-id/$path',
    body: body,
    receiveTimeout: const Duration(seconds: 60),
    decode: (value) => Map<String, dynamic>.from(value as Map),
  )).data;

  Future<FaceIdStatus> status() async =>
      FaceIdStatus.fromJson(await _post('status', {}));
  Future<void> enroll({
    required String password,
    required Uint8List image,
    required Map<String, String> binding,
  }) async {
    await _post('enrollment', {
      'password': password,
      'image': base64Encode(image),
      ...binding,
    });
  }

  Future<void> settings({
    required String password,
    required bool loginEnabled,
    required bool paymentEnabled,
  }) async {
    await _post('settings', {
      'password': password,
      'loginEnabled': loginEnabled,
      'paymentEnabled': paymentEnabled,
    });
  }

  Future<void> remove(String password) async {
    await _post('remove', {'password': password});
  }

  Future<String> loginChallenge(
    String email,
    Map<String, String> binding,
  ) async =>
      (await _post('login/challenges', {
            'email': email,
            ...binding,
          }))['challengeId']
          as String;
  Future<AuthSession> login(String challengeId, Uint8List image) async =>
      AuthSession.fromJson(
        await _post('login/verify', {
          'challengeId': challengeId,
          'image': base64Encode(image),
        }),
      );
  Future<String> paymentChallenge({
    required String planId,
    required num amount,
    required String method,
    String? voucherCode,
  }) async =>
      (await _post('payment/challenges', {
            'planId': planId,
            'amount': amount,
            'method': method,
            if (voucherCode != null && voucherCode.trim().isNotEmpty)
              'voucherCode': voucherCode.trim().toUpperCase(),
          }))['challengeId']
          as String;
  Future<String> verifyPayment(String challengeId, Uint8List image) async =>
      (await _post('payment/verify', {
            'challengeId': challengeId,
            'image': base64Encode(image),
          }))['authorization']
          as String;
}
