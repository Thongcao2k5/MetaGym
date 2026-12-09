import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/profile/data/profile_service.dart';
import 'package:meta_gym_app/features/profile/presentation/forgot_password_page.dart';
import 'package:meta_gym_app/features/profile/presentation/password_reset_controller.dart';
import 'package:provider/provider.dart';

class _ResetProfileService implements ProfileService {
  final List<String> requestedEmails = <String>[];
  final List<({String requestId, String code})> verifiedCodes =
      <({String requestId, String code})>[];
  final List<({String requestId, String code, String newPassword})>
  resetSubmissions = <({String requestId, String code, String newPassword})>[];

  ApiException? nextRequestError;
  ApiException? nextVerifyError;
  Completer<String>? requestCompleter;
  int _seq = 0;

  @override
  Future<String> requestPasswordReset(String email) async {
    requestedEmails.add(email);
    if (requestCompleter != null) {
      return requestCompleter!.future;
    }
    if (nextRequestError != null) {
      final err = nextRequestError!;
      nextRequestError = null;
      throw err;
    }
    _seq += 1;
    return 'req-$_seq';
  }

  @override
  Future<bool> verifyPasswordReset({
    required String requestId,
    required String code,
  }) async {
    verifiedCodes.add((requestId: requestId, code: code));
    if (nextVerifyError != null) {
      final err = nextVerifyError!;
      nextVerifyError = null;
      throw err;
    }
    return true;
  }

  @override
  Future<bool> resetPassword({
    required String requestId,
    required String code,
    required String newPassword,
  }) async {
    resetSubmissions.add((
      requestId: requestId,
      code: code,
      newPassword: newPassword,
    ));
    return true;
  }

  @override
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async => true;

  @override
  Future<AuthUser> getProfile() => throw UnimplementedError();

  @override
  Future<AuthUser> updateProfile(Map<String, Object?> fields) =>
      throw UnimplementedError();

  @override
  Future<AuthUser> uploadAvatar(Uint8List bytes) => throw UnimplementedError();

  @override
  Future<AuthUser> deleteAvatar() => throw UnimplementedError();

  @override
  Future<Uint8List?> fetchAvatarBytes(String avatarUrl) async => null;
}

void main() {
  Widget wrapPage(
    PasswordResetController controller, {
    ThemeData? theme,
    double textScale = 1.0,
    double keyboardBottomInset = 0.0,
  }) {
    return ChangeNotifierProvider<PasswordResetController>.value(
      value: controller,
      child: MaterialApp(
        theme: theme ?? AppTheme.dark,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(textScale),
              viewInsets: EdgeInsets.only(bottom: keyboardBottomInset),
            ),
            child: child!,
          );
        },
        home: const ForgotPasswordPage(),
      ),
    );
  }

  testWidgets(
    'leaving during a request clears shared state and ignores its late response',
    (tester) async {
      final service = _ResetProfileService()
        ..requestCompleter = Completer<String>();
      final controller = PasswordResetController(service);
      addTearDown(controller.dispose);
      await tester.pumpWidget(wrapPage(controller));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        'member@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pump();
      expect(controller.isBusy, true);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(controller.isBusy, false);
      expect(controller.email, isNull);
      service.requestCompleter!.complete('old-request');
      await tester.pump();
      await tester.pumpWidget(wrapPage(controller));
      await tester.pumpAndSettle();
      expect(controller.step, PasswordResetStep.requestCode);
      expect(find.text('Quên mật khẩu'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'full 4-step flow preserves leading-zero OTP, validates confirm password and 72-byte UTF-8 limit',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var now = DateTime(2026, 12, 9, 10, 0, 0);
      final service = _ResetProfileService();
      final controller = PasswordResetController(service, clock: () => now);

      await tester.pumpWidget(wrapPage(controller));
      await tester.pumpAndSettle();

      // Step 1: Email
      const longEmail =
          'very.long.member.email.address.for.testing@metagym-fitness.example.com';
      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        longEmail,
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();

      // Step 2: Neutral privacy notice + email shown + 60s resend cooldown active
      expect(
        find.text(
          'Nếu email thuộc một tài khoản đang hoạt động, mã xác minh sẽ được gửi đến hộp thư.',
        ),
        findsOneWidget,
      );
      expect(find.text(longEmail), findsOneWidget);
      expect(find.text('Gửi lại (60s)'), findsOneWidget);

      // Change email goes back to Step 1 prefilled
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-change-email')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-change-email')));
      await tester.pumpAndSettle();
      expect(find.text('Quên mật khẩu'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        'member@metagym.test',
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();
      expect(service.requestedEmails, [longEmail, 'member@metagym.test']);

      // Advance 60s to unlock Resend button
      now = now.add(const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Gửi lại mã'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-resend')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forgot-password-resend')));
      await tester.pumpAndSettle();
      expect(service.requestedEmails, hasLength(3));
      expect(find.text('Gửi lại (60s)'), findsOneWidget);

      // Enter leading-zero 6-digit OTP
      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        '012345',
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();

      expect(service.verifiedCodes.single.code, '012345');
      expect(find.text('Đặt mật khẩu mới'), findsOneWidget);

      // Step 3: Reject >72-byte UTF-8 password on client
      final over72Utf8 = 'Aa1${'ệ' * 24}'; // 3 + 72 = 75 UTF-8 bytes
      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        over72Utf8,
      );
      await tester.enterText(
        find.byKey(const Key('forgot-password-confirm-input')),
        over72Utf8,
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();
      expect(service.resetSubmissions, isEmpty);
      expect(find.textContaining('72 byte UTF-8'), findsWidgets);

      // Reject mismatched confirm password
      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        'StrongPass1',
      );
      await tester.enterText(
        find.byKey(const Key('forgot-password-confirm-input')),
        'StrongPass2',
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();
      expect(service.resetSubmissions, isEmpty);
      expect(find.text('Mật khẩu nhập lại chưa khớp.'), findsOneWidget);

      // Submit matching strong password -> Step 4 Completed
      await tester.enterText(
        find.byKey(const Key('forgot-password-confirm-input')),
        'StrongPass1',
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();

      expect(service.resetSubmissions.single.code, '012345');
      expect(service.resetSubmissions.single.newPassword, 'StrongPass1');
      expect(find.text('Đã đổi mật khẩu'), findsOneWidget);
      expect(
        find.text('Mật khẩu đã được cập nhật. Hãy đăng nhập lại.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forgot-password-back-to-login')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'locks submit while busy and keeps user on current step on 429 / 503 / 401 errors',
    (tester) async {
      var now = DateTime(2026, 12, 9, 10, 0, 0);
      final service = _ResetProfileService();
      final completer = Completer<String>();
      service.requestCompleter = completer;
      final controller = PasswordResetController(service, clock: () => now);

      await tester.pumpWidget(wrapPage(controller));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        'member@metagym.test',
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pump();
      expect(controller.isBusy, isTrue);

      // Double tap while busy must not trigger a second API call
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pump();
      expect(service.requestedEmails, hasLength(1));

      // Fail with 503 SERVICE_UNAVAILABLE -> stays on Email step
      completer.completeError(
        const ApiException(
          kind: ApiExceptionKind.server,
          statusCode: 503,
          code: 'SERVICE_UNAVAILABLE',
          message: 'Dịch vụ email hiện chưa sẵn sàng.',
        ),
      );
      service.requestCompleter = null;
      await tester.pumpAndSettle();
      expect(find.text('Quên mật khẩu'), findsOneWidget);
      expect(find.text('Dịch vụ email hiện chưa sẵn sàng.'), findsOneWidget);

      // Proceed to OTP step, then trigger 401 INVALID_RESET_CODE
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();
      service.nextVerifyError = const ApiException(
        kind: ApiExceptionKind.validation,
        statusCode: 401,
        code: 'INVALID_RESET_CODE',
        message: 'Mã xác minh không đúng hoặc đã hết hạn.',
      );
      await tester.enterText(
        find.byKey(const Key('forgot-password-input')),
        '000000',
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-submit')),
      );
      await tester.tap(find.byKey(const Key('forgot-password-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Xác minh mã'), findsWidgets);
      expect(
        find.text('Mã xác minh không đúng hoặc đã hết hạn.'),
        findsOneWidget,
      );

      // Unlock resend and simulate 429 rate limit with server retryAfterSeconds
      now = now.add(const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Gửi lại mã'), findsOneWidget);
      service.nextRequestError = const ApiException(
        kind: ApiExceptionKind.server,
        statusCode: 429,
        code: 'RATE_LIMITED',
        message: 'Bạn thao tác quá nhanh. Vui lòng thử lại sau.',
        details: <String, dynamic>{'retryAfterSeconds': 90},
      );
      await tester.ensureVisible(
        find.byKey(const Key('forgot-password-resend')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forgot-password-resend')));
      await tester.pumpAndSettle();
      expect(
        find.text('Bạn thao tác quá nhanh. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(controller.secondsUntilResend, 90);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'renders cleanly across all steps at 375x812 @ 1.3x scale with keyboard open in Dark and Light themes',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.dark, AppTheme.light]) {
        final service = _ResetProfileService();
        final controller = PasswordResetController(service);

        await tester.pumpWidget(
          wrapPage(
            controller,
            theme: theme,
            textScale: 1.3,
            keyboardBottomInset: 280,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.enterText(
          find.byKey(const Key('forgot-password-input')),
          'long.member.email.address@metagym-fitness.example.com',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot-password-submit')),
        );
        await tester.tap(find.byKey(const Key('forgot-password-submit')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.enterText(
          find.byKey(const Key('forgot-password-input')),
          '012345',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot-password-submit')),
        );
        await tester.tap(find.byKey(const Key('forgot-password-submit')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.enterText(
          find.byKey(const Key('forgot-password-input')),
          'NewPass1',
        );
        await tester.enterText(
          find.byKey(const Key('forgot-password-confirm-input')),
          'NewPass1',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot-password-submit')),
        );
        await tester.tap(find.byKey(const Key('forgot-password-submit')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
