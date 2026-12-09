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
    this.needsAdminUpdate = false,
    this.canEnroll = false,
    this.hasMembership = false,
    this.enrollmentPaymentId,
  });
  factory FaceIdStatus.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    final rawPaymentId = json['enrollmentPaymentId'] as String?;
    return FaceIdStatus(
      enrolled: json['enrolled'] == true,
      loginEnabled: json['loginEnabled'] == true,
      paymentEnabled: json['paymentEnabled'] == true,
      needsAdminUpdate: json['needsAdminUpdate'] == true,
      canEnroll: json['canEnroll'] == true,
      hasMembership: json['hasMembership'] == true,
      enrollmentPaymentId:
          rawPaymentId != null && rawPaymentId.trim().isNotEmpty
          ? rawPaymentId.trim()
          : null,
    );
  }
  final bool enrolled;
  final bool loginEnabled;
  final bool paymentEnabled;
  final bool needsAdminUpdate;
  final bool canEnroll;
  final bool hasMembership;
  final String? enrollmentPaymentId;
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
}

class FaceIdApi {
  const FaceIdApi(this.client);
  final ApiClient client;
  static const enabled = bool.fromEnvironment('ENABLE_FACE_ID');
  @visibleForTesting
  static bool? supportedOverride;
  static bool get supported =>
      supportedOverride ??
      (enabled && !kIsWeb && defaultTargetPlatform == TargetPlatform.android);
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
  Future<bool> canEnrollAfterPayment(String paymentId) async =>
      (await _post('status', {'paymentId': paymentId}))['canEnroll'] == true;

  Future<void> enroll({
    String? paymentId,
    required Uint8List image,
    required Map<String, String> binding,
  }) async {
    await _post('enrollment', {
      if (paymentId != null && paymentId.trim().isNotEmpty)
        'paymentId': paymentId.trim(),
      'image': base64Encode(image),
      ...binding,
    });
  }

  Future<void> settings({
    required String password,
    required bool loginEnabled,
    required bool paymentEnabled,
    Map<String, String>? deviceBinding,
  }) async {
    await _post('settings', {
      'password': password,
      'loginEnabled': loginEnabled,
      'paymentEnabled': paymentEnabled,
      'deviceBinding': ?deviceBinding,
    });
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

/// Prepares a one-use login challenge while the camera initializes. Images and
/// verification remain on the normal API path; stale or consumed IDs are renewed.
class FaceIdLoginScan {
  FaceIdLoginScan(
    this.api,
    this.email,
    this.binding, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _preparedAt = _clock();
    _prepared = _prepare();
  }
  final FaceIdApi api;
  final String email;
  final Map<String, String> binding;
  final DateTime Function() _clock;
  late final DateTime _preparedAt;
  Future<({String? id, Object? error, StackTrace? stack})>? _prepared;

  Future<({String? id, Object? error, StackTrace? stack})> _prepare() async {
    try {
      return (
        id: await api.loginChallenge(email, binding),
        error: null,
        stack: null,
      );
    } catch (error, stack) {
      // Capture errors immediately even when the user closes the camera before
      // using the prepared challenge. Surface them only when actually scanning.
      return (id: null, error: error, stack: stack);
    }
  }

  Future<AuthSession> scan(Uint8List image) async {
    final prepared = _prepared;
    _prepared = null;
    bool isFresh() {
      final age = _clock().difference(_preparedAt);
      return !age.isNegative && age < const Duration(seconds: 90);
    }

    String? challengeId;
    if (prepared != null && isFresh()) {
      final result = await prepared;
      if (isFresh()) {
        if (result.error != null) {
          Error.throwWithStackTrace(result.error!, result.stack!);
        }
        challengeId = result.id;
      }
    }
    challengeId ??= await api.loginChallenge(email, binding);
    return api.login(challengeId, image);
  }
}
