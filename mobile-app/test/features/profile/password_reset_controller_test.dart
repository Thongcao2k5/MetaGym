import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/features/profile/data/profile_service.dart';
import 'package:meta_gym_app/features/profile/presentation/password_reset_controller.dart';

class _Service implements ProfileService {
  Completer<String>? pending;
  int requests = 0;
  String? sentEmail;
  String? verifiedId;
  bool changed = true;
  ApiException? requestError;
  @override
  Future<String> requestPasswordReset(String email) async {
    requests++;
    sentEmail = email;
    if (requestError != null) throw requestError!;
    return pending?.future ?? 'request-$requests';
  }

  @override
  Future<bool> verifyPasswordReset({
    required String requestId,
    required String code,
  }) async {
    verifiedId = requestId;
    return true;
  }

  @override
  Future<bool> resetPassword({
    required String requestId,
    required String code,
    required String newPassword,
  }) async => changed;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'resend respects cooldown, replaces request and clears verified OTP',
    () async {
      var now = DateTime(2026, 12, 9);
      final service = _Service();
      final c = PasswordResetController(service, clock: () => now);
      addTearDown(c.dispose);
      expect(await c.requestCode(' MEMBER@Example.com '), true);
      expect(service.sentEmail, 'member@example.com');
      expect(c.secondsUntilResend, 60);
      expect(await c.resendCode(), false);
      expect(service.requests, 1);
      now = now.add(const Duration(seconds: 61));
      expect(c.canResend, true);
      expect(await c.resendCode(), true);
      expect(await c.verifyCode('012345'), true);
      expect(service.verifiedId, 'request-2');
      service.changed = false;
      expect(await c.resetPassword('NewPassword1'), false);
      expect(c.step, PasswordResetStep.setPassword);
      service.changed = true;
      expect(await c.resetPassword('NewPassword1'), true);
      expect(c.step, PasswordResetStep.completed);
      expect(c.email, isNull);
    },
  );
  test('changing email invalidates an in-flight request', () async {
    final service = _Service()..pending = Completer<String>();
    final c = PasswordResetController(service);
    addTearDown(c.dispose);
    final request = c.requestCode('old@example.com');
    c.changeEmail();
    service.pending!.complete('stale');
    expect(await request, false);
    expect(c.step, PasswordResetStep.requestCode);
    expect(c.email, isNull);
    expect(c.isBusy, false);
  });
  test('disposing before response does not notify or advance state', () async {
    final service = _Service()..pending = Completer<String>();
    final c = PasswordResetController(service);
    final request = c.requestCode('member@example.com');
    c.dispose();
    service.pending!.complete('stale');
    expect(await request, false);
  });
  test('server retry-after and UTF-8 password limit are enforced', () async {
    var now = DateTime(2026, 12, 9);
    final service = _Service();
    final c = PasswordResetController(service, clock: () => now);
    addTearDown(c.dispose);
    service.requestError = const ApiException(
      kind: ApiExceptionKind.request,
      message: 'Wait',
      code: 'TOO_MANY_REQUESTS',
      statusCode: 429,
      details: {'retryAfterSeconds': 120},
    );
    expect(await c.requestCode('member@example.com'), false);
    expect(c.secondsUntilResend, 120);
    service.requestError = null;
    now = now.add(const Duration(seconds: 121));
    expect(await c.requestCode('member@example.com'), true);
    await c.verifyCode('123456');
    expect(await c.resetPassword('Aa1${'ế' * 30}'), false);
  });
}
