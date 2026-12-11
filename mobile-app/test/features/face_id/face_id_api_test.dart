import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/offline_mutation_policy.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/membership/data/membership_api.dart';

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  Object response = <String, dynamic>{};
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'data': response}),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Adapter adapter;
  late ApiClient client;
  setUp(() {
    adapter = _Adapter();
    client = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: adapter,
      logger: (_) {},
    );
  });
  test('login prepares challenge before capture and never reuses a consumed challenge', () async {
    final api = _LoginApi(client);
    final login = FaceIdLoginScan(api, 'member@test.local', {});
    expect(api.challenges, 1);
    api.pending.complete('prepared');
    await login.scan(Uint8List(0));
    await login.scan(Uint8List(0));
    expect(api.verified, ['prepared', 'fresh-2']);
  });
  test(
    'an old prepared challenge is renewed before sending an image',
    () async {
      var now = DateTime(2026, 12, 9);
      final api = _LoginApi(client);
      final login = FaceIdLoginScan(
        api,
        'member@test.local',
        {},
        clock: () => now,
      );
      api.pending.complete('expired');
      now = now.add(const Duration(minutes: 2));
      await login.scan(Uint8List(0));
      expect(api.verified, ['fresh-2']);
    },
  );
  test(
    'preparation failure is handled even if the camera was closed',
    () async {
      final api = _LoginApi(client);
      final login = FaceIdLoginScan(api, 'member@test.local', {});
      api.pending.completeError(StateError('unavailable'));
      await Future<void>.delayed(Duration.zero);
      await expectLater(login.scan(Uint8List(0)), throwsStateError);
      expect(api.verified, isEmpty);
    },
  );
  test(
    'a challenge that ages while awaiting its response is renewed',
    () async {
      var now = DateTime(2026, 12, 9);
      final api = _LoginApi(client);
      final login = FaceIdLoginScan(
        api,
        'member@test.local',
        {},
        clock: () => now,
      );
      final scan = login.scan(Uint8List(0));
      now = now.add(const Duration(minutes: 2));
      api.pending.complete('old-in-flight');
      await scan;
      expect(api.verified, ['fresh-2']);
    },
  );
  test('FaceID credentials and pictures can never be queued offline', () {
    for (final path in [
      '/face-id/enrollment',
      '/api/v1/face-id/login/verify',
      '/face-id/settings',
      '/face-id/remove',
      '/face-id/status',
    ]) {
      expect(
        canQueueOffline(
          RequestOptions(
            path: path,
            method: 'POST',
            data: {'password': 'sensitive', 'image': 'sensitive'},
          ),
        ),
        false,
      );
    }
    expect(
      canQueueOffline(RequestOptions(path: '/journal', method: 'POST')),
      true,
    );
  });
  test(
    'FaceID status is requested fresh via POST and reflects backend state',
    () async {
      adapter.response = {
        'enrolled': true,
        'loginEnabled': false,
        'paymentEnabled': true,
      };
      final status = await FaceIdApi(client).status();
      expect(status.enrolled, true);
      expect(status.loginEnabled, false);
      expect(status.paymentEnabled, true);
      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.path, '/face-id/status');
    },
  );
  test('enrollment is requested for the successful checkout payment', () async {
    adapter.response = {'canEnroll': true};
    final api = FaceIdApi(client);
    expect(await api.canEnrollAfterPayment('first-payment'), isTrue);
    expect(adapter.requests.single.data, {'paymentId': 'first-payment'});
    await api.enroll(
      paymentId: 'first-payment',
      image: Uint8List.fromList([1, 2, 3]),
      binding: FaceIdDeviceStore.createBinding(),
    );
    expect(adapter.requests.last.data['paymentId'], 'first-payment');
  });
  test('payment scan binds context and submits image, never a trusted matched flag', () async {
    final api = FaceIdApi(client);
    adapter.response = {'challengeId': 'challenge-1'};
    final id = await api.paymentChallenge(
      planId: 'plan-1',
      amount: 123000,
      method: MembershipApi.checkoutMethod,
      voucherCode: ' save ',
    );
    expect(adapter.requests.last.data, {
      'planId': 'plan-1',
      'amount': 123000,
      'method': MembershipApi.checkoutMethod,
      'voucherCode': 'SAVE',
    });
    adapter.response = {'authorization': 'one-time-token'};
    expect(
      await api.verifyPayment(id, Uint8List.fromList([1, 2, 3])),
      'one-time-token',
    );
    expect(adapter.requests.last.data, {
      'challengeId': 'challenge-1',
      'image': 'AQID',
    });
  });
  test('existing gateway, voucher and idempotency are preserved when adding FaceID proof', () async {
    adapter.response = {'id': 'payment-1', 'status': 'PENDING'};
    final payment = await MembershipApi(client).createPaymentWithFaceId(
      planId: 'plan-1',
      idempotencyKey: 'retry-key',
      authorization: 'proof',
      voucherCode: ' save ',
    );
    final request = adapter.requests.single;
    expect(request.path, '/payments');
    expect(request.headers['idempotency-key'], 'retry-key');
    expect(request.headers['x-face-id-authorization'], 'proof');
    expect(request.data, {
      'planId': 'plan-1',
      'method': MembershipApi.checkoutMethod,
      'voucherCode': 'SAVE',
    });
    expect(payment.status, 'PENDING');
  });
  test('non-FaceID checkout sends no authorization header', () async {
    adapter.response = {'id': 'payment-1', 'status': 'PENDING'};
    await MembershipApi(client)
        .createPayment(planId: 'plan-1', idempotencyKey: 'key');
    expect(
      adapter.requests.single.headers.containsKey('x-face-id-authorization'),
      false,
    );
  });
  test(
    'device binding uses separate unpredictable device identifier and secret',
    () {
      final first = FaceIdDeviceStore.createBinding();
      final second = FaceIdDeviceStore.createBinding();
      expect(first.keys, containsAll(['deviceId', 'deviceSecret']));
      expect(
        first.values.every((v) => RegExp(r'^[a-f0-9]{64}$').hasMatch(v)),
        true,
      );
      expect(first['deviceId'], isNot(first['deviceSecret']));
      expect(first['deviceSecret'], isNot(second['deviceSecret']));
    },
  );
}

class _LoginApi extends FaceIdApi {
  _LoginApi(super.client);
  final pending = Completer<String>();
  final verified = <String>[];
  int challenges = 0;
  @override
  Future<String> loginChallenge(String email, Map<String, String> binding) {
    challenges++;
    return challenges == 1 ? pending.future : Future.value('fresh-$challenges');
  }

  @override
  Future<AuthSession> login(String challengeId, Uint8List image) async {
    verified.add(challengeId);
    return const AuthSession(
      accessToken: 'test',
      user: AuthUser(
        id: 'member',
        email: 'member@test.local',
        fullName: 'Test',
        role: UserRole.member,
        status: 'ACTIVE',
      ),
    );
  }
}
