import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/storage/api_cache_store.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/data/auth_api.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/auth_controller.dart';
import 'package:meta_gym_app/features/auth/presentation/login_page.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:provider/provider.dart';

void main() {
  const memberJson = <String, dynamic>{
    'id': 'member-1',
    'email': 'member@metagym.test',
    'fullName': 'Member Demo',
    'role': 'MEMBER',
    'status': 'ACTIVE',
  };

  const memberUser = AuthUser(
    id: 'member-1',
    email: 'member@metagym.test',
    fullName: 'Member Demo',
    role: UserRole.member,
    status: 'ACTIVE',
  );

  Map<String, dynamic> loginSuccessBody() => {
    'data': {'accessToken': 'jwt-token-1', 'user': memberJson},
  };

  group('ApiClient & ApiException timeout and 429 contract', () {
    test(
      'ApiClient.get retains 15s default receiveTimeout and forwards optional override',
      () async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async => _FakeResponse(200, {
            'data': {'ok': true},
          }),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );

        await client.get<Object?>('/health', decode: (data) => data);
        expect(
          adapter.recordedRequests.last.receiveTimeout,
          const Duration(seconds: 15),
        );

        await client.get<Object?>(
          '/health',
          receiveTimeout: const Duration(seconds: 42),
          decode: (data) => data,
        );
        expect(
          adapter.recordedRequests.last.receiveTimeout,
          const Duration(seconds: 42),
        );
      },
    );

    test(
      'ApiException.fromDio marks Dio timeouts as network with isTimeout=true and REQUEST_TIMEOUT',
      () {
        for (final type in const [
          DioExceptionType.connectionTimeout,
          DioExceptionType.sendTimeout,
          DioExceptionType.receiveTimeout,
        ]) {
          final exception = ApiException.fromDio(
            DioException(
              requestOptions: RequestOptions(path: '/auth/sessions'),
              type: type,
            ),
          );
          expect(exception.kind, ApiExceptionKind.network, reason: type.name);
          expect(exception.isTimeout, isTrue, reason: type.name);
          expect(exception.code, 'REQUEST_TIMEOUT', reason: type.name);
        }

        final offline = ApiException.fromDio(
          DioException(
            requestOptions: RequestOptions(path: '/auth/sessions'),
            type: DioExceptionType.connectionError,
          ),
        );
        expect(offline.kind, ApiExceptionKind.network);
        expect(offline.isTimeout, isFalse);
      },
    );

    test(
      'ApiException.fromDio preserves 429 backend message and uses clean Vietnamese fallback',
      () {
        final withMessage = ApiException.fromDio(
          _dioResponseError(
            429,
            body: {
              'error': {
                'code': 'RATE_LIMITED',
                'message': 'Quá nhiều yêu cầu đăng nhập. Thử lại sau 60 giây.',
              },
            },
          ),
        );
        expect(
          withMessage.message,
          'Quá nhiều yêu cầu đăng nhập. Thử lại sau 60 giây.',
        );

        final withoutMessage = ApiException.fromDio(
          _dioResponseError(429, body: const <String, dynamic>{}),
        );
        expect(
          withoutMessage.message,
          'Bạn đã thử quá nhiều lần. Vui lòng đợi một lát rồi thử lại.',
        );
      },
    );
  });

  group('AuthApi & AuthController login timeout behavior', () {
    testWidgets(
      '4s login response succeeds in 1 POST without triggering slow-connection notice',
      (tester) async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async =>
              _FakeResponse(200, loginSuccessBody(), delay: const Duration(seconds: 4)),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final session = _createSession(authApi);
        final controller = AuthController(authApi, session);
        addTearDown(controller.dispose);

        var sawSlow = false;
        controller.addListener(() {
          if (controller.isSlowConnection) sawSlow = true;
        });

        late bool result;
        unawaited(
          controller
              .login(email: 'member@metagym.test', password: 'Password1!')
              .then((v) => result = v),
        );

        await tester.pump(const Duration(seconds: 3));
        expect(controller.isSubmitting, isTrue);
        expect(controller.isSlowConnection, isFalse);

        await tester.pump(const Duration(seconds: 1));
        expect(result, isTrue);
        expect(sawSlow, isFalse);
        expect(controller.isSubmitting, isFalse);
        expect(controller.isSlowConnection, isFalse);
        expect(adapter.postCount('/auth/sessions'), 1);
        expect(
          adapter.recordedRequests.single.receiveTimeout,
          const Duration(seconds: 60),
        );
        expect(session.status, SessionStatus.authenticated);
      },
    );

    testWidgets(
      '32s login response shows slow-connection state at 5s and succeeds at 32s in 1 POST',
      (tester) async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async =>
              _FakeResponse(200, loginSuccessBody(), delay: const Duration(seconds: 32)),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final session = _createSession(authApi);
        final controller = AuthController(authApi, session);
        addTearDown(controller.dispose);

        await tester.pumpWidget(_wrapLogin(controller));

        await tester.enterText(
          find.byKey(const Key('login-email')),
          'member@metagym.test',
        );
        await tester.enterText(
          find.byKey(const Key('login-password')),
          'Password1!',
        );
        await tester.tap(find.byKey(const Key('login-submit')));
        await tester.pump();

        expect(controller.isSubmitting, isTrue);
        expect(controller.isSlowConnection, isFalse);
        expect(find.text('Đang đăng nhập…'), findsOneWidget);

        // Advance to 5s slow threshold
        await tester.pump(const Duration(seconds: 5));
        expect(controller.isSlowConnection, isTrue);
        expect(
          find.text('Đang kết nối máy chủ, phản hồi hơi chậm…'),
          findsOneWidget,
        );
        expect(find.text('Đang kết nối…'), findsOneWidget);

        // Advance past 15s default timeout (to 20s) -> must NOT timeout
        await tester.pump(const Duration(seconds: 15));
        expect(controller.isSubmitting, isTrue);
        expect(controller.errorMessage, isNull);

        // Advance to 32s -> succeeds cleanly in 1 POST
        await tester.pump(const Duration(seconds: 12));
        await tester.pumpAndSettle();

        expect(controller.isSubmitting, isFalse);
        expect(controller.isSlowConnection, isFalse);
        expect(controller.errorMessage, isNull);
        expect(adapter.postCount('/auth/sessions'), 1);
        expect(session.status, SessionStatus.authenticated);
      },
    );

    testWidgets(
      '65s login response fails at 60s with timeout message, 0 auto-retries, and manual retry succeeds',
      (tester) async {
        var attempt = 0;
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async {
            attempt += 1;
            if (attempt == 1) {
              return _FakeResponse(
                200,
                loginSuccessBody(),
                delay: const Duration(seconds: 65),
              );
            }
            return _FakeResponse(
              200,
              loginSuccessBody(),
              delay: const Duration(seconds: 1),
            );
          },
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final session = _createSession(authApi);
        final controller = AuthController(authApi, session);
        addTearDown(controller.dispose);

        await tester.pumpWidget(_wrapLogin(controller));

        await tester.enterText(
          find.byKey(const Key('login-email')),
          'member@metagym.test',
        );
        await tester.enterText(
          find.byKey(const Key('login-password')),
          'Password1!',
        );
        await tester.tap(find.byKey(const Key('login-submit')));
        await tester.pump();

        // Advance 5s -> slow state
        await tester.pump(const Duration(seconds: 5));
        expect(controller.isSlowConnection, isTrue);

        // Advance remaining 55s -> hits 60s receiveTimeout
        await tester.pump(const Duration(seconds: 55));
        await tester.pumpAndSettle();

        expect(adapter.postCount('/auth/sessions'), 1);
        expect(controller.isSubmitting, isFalse);
        expect(controller.isSlowConnection, isFalse);
        expect(controller.isTimeoutError, isTrue);
        expect(controller.errorMessage, isNotNull);
        expect(find.byKey(const Key('auth-error')), findsOneWidget);
        expect(find.text('Thử đăng nhập lại'), findsOneWidget);
        expect(session.status, isNot(SessionStatus.authenticated));

        // Manual retry succeeds on 2nd POST
        await tester.ensureVisible(find.byKey(const Key('login-submit')));
        await tester.tap(find.byKey(const Key('login-submit')));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(adapter.postCount('/auth/sessions'), 2);
        expect(controller.isTimeoutError, isFalse);
        expect(controller.errorMessage, isNull);
        expect(session.status, SessionStatus.authenticated);
      },
    );

    testWidgets('rapid double-tap sends only 1 POST request', (tester) async {
      final adapter = _FakeTimedHttpAdapter(
        handler: (options, _) async => _FakeResponse(
          200,
          loginSuccessBody(),
          delay: const Duration(seconds: 2),
        ),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final authApi = AuthApi(client);
      final session = _createSession(authApi);
      final controller = AuthController(authApi, session);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_wrapLogin(controller));

      await tester.enterText(
        find.byKey(const Key('login-email')),
        'member@metagym.test',
      );
      await tester.enterText(
        find.byKey(const Key('login-password')),
        'Password1!',
      );

      final submitFinder = find.byKey(const Key('login-submit'));
      await tester.ensureVisible(submitFinder);
      await tester.pump();
      await tester.tap(submitFinder);
      await tester.pump();
      expect(controller.isSubmitting, isTrue);
      await tester.tap(submitFinder, warnIfMissed: false);
      unawaited(
        controller.login(
          email: 'member@metagym.test',
          password: 'Password1!',
        ),
      );
      await tester.pump(const Duration(milliseconds: 10));

      expect(controller.isSubmitting, isTrue);
      expect(adapter.postCount('/auth/sessions'), 1);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(adapter.postCount('/auth/sessions'), 1);
      expect(session.status, SessionStatus.authenticated);
    });

    testWidgets(
      'offline connectionError shows network error in 1 POST and manual retry succeeds',
      (tester) async {
        var attempt = 0;
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async {
            attempt += 1;
            if (attempt == 1) {
              throw DioException.connectionError(
                requestOptions: options,
                reason: 'No network',
              );
            }
            return _FakeResponse(200, loginSuccessBody());
          },
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final session = _createSession(authApi);
        final controller = AuthController(authApi, session);
        addTearDown(controller.dispose);

        await tester.pumpWidget(_wrapLogin(controller));

        await tester.enterText(
          find.byKey(const Key('login-email')),
          'member@metagym.test',
        );
        await tester.enterText(
          find.byKey(const Key('login-password')),
          'Password1!',
        );
        await tester.tap(find.byKey(const Key('login-submit')));
        await tester.pumpAndSettle();

        expect(adapter.postCount('/auth/sessions'), 1);
        expect(controller.isTimeoutError, isFalse);
        expect(controller.errorMessage, isNotNull);
        expect(find.byKey(const Key('auth-error')), findsOneWidget);
        expect(find.text('Thử đăng nhập lại'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('login-submit')));
        await tester.tap(find.byKey(const Key('login-submit')));
        await tester.pumpAndSettle();

        expect(adapter.postCount('/auth/sessions'), 2);
        expect(session.status, SessionStatus.authenticated);
      },
    );

    testWidgets(
      'HTTP 401 INVALID_CREDENTIALS preserves backend message and triggers no session expiry loop',
      (tester) async {
        var sessionExpiredCalls = 0;
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async => _FakeResponse(401, {
            'error': {
              'code': 'INVALID_CREDENTIALS',
              'message': 'Email hoặc mật khẩu không chính xác.',
            },
          }),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
          onSessionExpired: () => sessionExpiredCalls += 1,
        );
        final authApi = AuthApi(client);
        final session = _createSession(authApi);
        final controller = AuthController(authApi, session);
        addTearDown(controller.dispose);

        await tester.pumpWidget(_wrapLogin(controller));
        await tester.enterText(
          find.byKey(const Key('login-email')),
          'member@metagym.test',
        );
        await tester.enterText(
          find.byKey(const Key('login-password')),
          'WrongPass1!',
        );
        await tester.tap(find.byKey(const Key('login-submit')));
        await tester.pumpAndSettle();

        expect(adapter.postCount('/auth/sessions'), 1);
        expect(sessionExpiredCalls, 0);
        expect(controller.isTimeoutError, isFalse);
        expect(
          controller.errorMessage,
          'Email hoặc mật khẩu không chính xác.',
        );
        expect(
          find.text('Email hoặc mật khẩu không chính xác.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'HTTP 429 preserves backend rate-limit message with 0 auto-retries',
      (tester) async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async => _FakeResponse(429, {
            'error': {
              'code': 'RATE_LIMITED',
              'message': 'Bạn đã đăng nhập sai quá nhiều lần. Vui lòng thử lại sau 5 phút.',
            },
          }),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final session = _createSession(authApi);
        final controller = AuthController(authApi, session);
        addTearDown(controller.dispose);

        await tester.pumpWidget(_wrapLogin(controller));
        await tester.enterText(
          find.byKey(const Key('login-email')),
          'member@metagym.test',
        );
        await tester.enterText(
          find.byKey(const Key('login-password')),
          'Password1!',
        );
        await tester.tap(find.byKey(const Key('login-submit')));
        await tester.pumpAndSettle();

        expect(adapter.postCount('/auth/sessions'), 1);
        expect(controller.isTimeoutError, isFalse);
        expect(
          controller.errorMessage,
          'Bạn đã đăng nhập sai quá nhiều lần. Vui lòng thử lại sau 5 phút.',
        );
        expect(
          find.text(
            'Bạn đã đăng nhập sai quá nhiều lần. Vui lòng thử lại sau 5 phút.',
          ),
          findsOneWidget,
        );
      },
    );

    test('non-login requests retain default 15s receiveTimeout', () async {
      final adapter = _FakeTimedHttpAdapter(
        handler: (options, _) async => _FakeResponse(200, {'data': memberJson}),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final authApi = AuthApi(client);

      await authApi.registerMember(
        email: 'new@metagym.test',
        fullName: 'New User',
        password: 'StrongPass1',
      );
      expect(
        adapter.recordedRequests.last.receiveTimeout,
        const Duration(seconds: 15),
      );

      await authApi.loadCurrentUser('token-1');
      expect(
        adapter.recordedRequests.last.receiveTimeout,
        const Duration(seconds: 15),
      );
    });

    testWidgets(
      'disposing AuthController during slow login cancels timer without errors',
      (tester) async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async => _FakeResponse(
            200,
            loginSuccessBody(),
            delay: const Duration(seconds: 10),
          ),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final session = _createSession(authApi);
        final controller = AuthController(authApi, session);

        unawaited(
          controller.login(
            email: 'member@metagym.test',
            password: 'Password1!',
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        controller.dispose();

        // Advance past slow threshold and response delay after dispose
        await tester.pump(const Duration(seconds: 10));
        expect(session.status, isNot(SessionStatus.authenticated));
      },
    );
  });

  group('SessionController.restore timeout and error resilience', () {
    testWidgets(
      'fast /users/me response restores authenticated session',
      (tester) async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async => _FakeResponse(
            200,
            {'data': memberJson},
            delay: const Duration(seconds: 1),
          ),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final tokenStorage = _MemoryTokenStorage('jwt-1');
        final controller = SessionController(
          tokenStorage,
          authApi.loadCurrentUser,
        );

        unawaited(controller.restore());
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(controller.status, SessionStatus.authenticated);
        expect(controller.user?.id, memberUser.id);
      },
    );

    testWidgets(
      'slow/timeout /users/me at 15s restores cached snapshot when available',
      (tester) async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async => _FakeResponse(
            200,
            {'data': memberJson},
            delay: const Duration(seconds: 20),
          ),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final savedAt = DateTime.utc(2026, 12, 17, 10, 0);
        DateTime? offlineRestoredAt;
        final controller = SessionController(
          _MemoryTokenStorage('jwt-1'),
          authApi.loadCurrentUser,
          cachedUserStorage: _MemoryCachedUserStorage(
            CachedUserSnapshot(user: memberUser, savedAt: savedAt),
          ),
          onOfflineSessionRestored: (at) => offlineRestoredAt = at,
        );

        unawaited(controller.restore());
        await tester.pump(const Duration(seconds: 15));
        await tester.pumpAndSettle();

        expect(controller.status, SessionStatus.authenticated);
        expect(controller.user?.id, memberUser.id);
        expect(offlineRestoredAt, savedAt);
      },
    );

    testWidgets(
      'slow/timeout /users/me at 15s without cached snapshot falls back to unauthenticated',
      (tester) async {
        final adapter = _FakeTimedHttpAdapter(
          handler: (options, _) async => _FakeResponse(
            200,
            {'data': memberJson},
            delay: const Duration(seconds: 20),
          ),
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        final authApi = AuthApi(client);
        final controller = SessionController(
          _MemoryTokenStorage('jwt-1'),
          authApi.loadCurrentUser,
        );

        unawaited(controller.restore());
        await tester.pump(const Duration(seconds: 15));
        await tester.pumpAndSettle();

        expect(controller.status, SessionStatus.unauthenticated);
        expect(controller.user, isNull);
      },
    );

    test('offline /users/me restores cached snapshot or unauthenticated', () async {
      final adapter = _FakeTimedHttpAdapter(
        handler: (options, _) async => throw DioException.connectionError(
          requestOptions: options,
          reason: 'Offline',
        ),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final authApi = AuthApi(client);

      final withCache = SessionController(
        _MemoryTokenStorage('jwt-1'),
        authApi.loadCurrentUser,
        cachedUserStorage: _MemoryCachedUserStorage(
          CachedUserSnapshot(
            user: memberUser,
            savedAt: DateTime.utc(2026, 12, 17, 10, 0),
          ),
        ),
      );
      await withCache.restore();
      expect(withCache.status, SessionStatus.authenticated);

      final withoutCache = SessionController(
        _MemoryTokenStorage('jwt-1'),
        authApi.loadCurrentUser,
      );
      await withoutCache.restore();
      expect(withoutCache.status, SessionStatus.unauthenticated);
    });

    test('401 /users/me clears stored token and cached snapshot', () async {
      final adapter = _FakeTimedHttpAdapter(
        handler: (options, _) async => _FakeResponse(401, {
          'error': {
            'code': 'INVALID_SESSION',
            'message': 'Phiên đăng nhập hết hạn.',
          },
        }),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final authApi = AuthApi(client);
      final tokenStorage = _MemoryTokenStorage('expired-jwt');
      final cachedStorage = _MemoryCachedUserStorage(
        CachedUserSnapshot(
          user: memberUser,
          savedAt: DateTime.utc(2026, 12, 17, 10, 0),
        ),
      );
      final controller = SessionController(
        tokenStorage,
        authApi.loadCurrentUser,
        cachedUserStorage: cachedStorage,
      );

      await controller.restore();

      expect(controller.status, SessionStatus.unauthenticated);
      expect(tokenStorage.value, isNull);
      expect(cachedStorage.snapshot, isNull);
    });
  });
}

Widget _wrapLogin(AuthController controller) {
  return ChangeNotifierProvider<AuthController>.value(
    value: controller,
    child: MaterialApp(theme: AppTheme.dark, home: const LoginPage()),
  );
}

SessionController _createSession(AuthApi authApi) => SessionController(
  _MemoryTokenStorage(),
  authApi.loadCurrentUser,
  preferenceStorage: _MemoryPrefStorage(),
);

DioException _dioResponseError(int statusCode, {required Object body}) {
  final request = RequestOptions(path: '/auth/sessions');
  return DioException.badResponse(
    statusCode: statusCode,
    requestOptions: request,
    response: Response<Object?>(
      requestOptions: request,
      statusCode: statusCode,
      data: body,
    ),
  );
}

class _FakeResponse {
  const _FakeResponse(
    this.statusCode,
    this.body, {
    this.delay = Duration.zero,
  });

  final int statusCode;
  final Object body;
  final Duration delay;
}

class _FakeTimedHttpAdapter implements HttpClientAdapter {
  _FakeTimedHttpAdapter({required this.handler});

  final Future<_FakeResponse> Function(
    RequestOptions options,
    int callIndex,
  )
  handler;

  final List<RequestOptions> recordedRequests = [];

  int postCount(String path) => recordedRequests
      .where((r) => r.method == 'POST' && r.path == path)
      .length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    recordedRequests.add(options);
    final result = await handler(options, recordedRequests.length);
    final effectiveTimeout =
        options.receiveTimeout ?? const Duration(seconds: 15);
    if (result.delay > effectiveTimeout) {
      await Future<void>.delayed(effectiveTimeout);
      throw DioException.receiveTimeout(
        timeout: effectiveTimeout,
        requestOptions: options,
      );
    }
    if (result.delay > Duration.zero) {
      await Future<void>.delayed(result.delay);
    }
    return ResponseBody.fromString(
      jsonEncode(result.body),
      result.statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _MemoryTokenStorage implements TokenStorage {
  _MemoryTokenStorage([this.value]);

  String? value;

  @override
  Future<void> delete() async => value = null;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String token) async => value = token;
}

class _MemoryPrefStorage implements AuthPreferenceStorage {
  bool _remember = true;
  String? _email;

  @override
  Future<bool> readRememberMe() async => _remember;

  @override
  Future<String?> readRememberedEmail() async => _email;

  @override
  Future<void> writeRememberMe(bool rememberMe) async => _remember = rememberMe;

  @override
  Future<void> writeRememberedEmail(String? email) async => _email = email;
}

class _MemoryCachedUserStorage implements CachedUserStorage {
  _MemoryCachedUserStorage([this.snapshot]);

  CachedUserSnapshot? snapshot;

  @override
  Future<void> delete() async => snapshot = null;

  @override
  Future<CachedUserSnapshot?> read() async => snapshot;

  @override
  Future<void> write(CachedUserSnapshot snapshot) async =>
      this.snapshot = snapshot;
}
