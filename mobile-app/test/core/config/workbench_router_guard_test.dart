import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/app/app_router.dart';
import 'package:meta_gym_app/app/meta_gym_app.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/dev/workbench/flow_action.dart';
import 'package:meta_gym_app/dev/workbench/flow_workbench_config.dart';
import 'package:meta_gym_app/dev/workbench/flow_workbench_page.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/login_page.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coach/presentation/coach_home_page.dart';
import 'package:meta_gym_app/features/member/presentation/member_home_page.dart';

class _MemoryTokenStorage implements TokenStorage {
  _MemoryTokenStorage([this._token]);

  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> delete() async {
    _token = null;
  }
}

class _MemoryPrefStorage implements AuthPreferenceStorage {
  bool _rememberMe = true;
  String? _rememberedEmail;

  @override
  Future<bool> readRememberMe() async => _rememberMe;

  @override
  Future<void> writeRememberMe(bool rememberMe) async {
    _rememberMe = rememberMe;
  }

  @override
  Future<String?> readRememberedEmail() async => _rememberedEmail;

  @override
  Future<void> writeRememberedEmail(String? email) async {
    _rememberedEmail = email;
  }
}

class _LocalStubHttpAdapter implements HttpClientAdapter {
  final List<Uri> requestedUris = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUris.add(options.uri);
    return ResponseBody.fromString(
      '{"data":[]}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _memberUser = AuthUser(
  id: 'member-guard-1',
  email: 'member-guard@metagym.local',
  fullName: 'Member Guard',
  role: UserRole.member,
  status: 'ACTIVE',
);

const _coachUser = AuthUser(
  id: 'coach-guard-1',
  email: 'coach-guard@metagym.local',
  fullName: 'Coach Guard',
  role: UserRole.coach,
  status: 'ACTIVE',
);

Future<GoRouter> _pumpAppWithUser(WidgetTester tester, AuthUser? user) async {
  FlutterSecureStorage.setMockInitialValues(<String, String>{});
  tester.view.physicalSize = const Size(393, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final tokenStorage = _MemoryTokenStorage(user == null ? null : 'fake-token');
  final session = SessionController(
    tokenStorage,
    (_) async {
      if (user == null) {
        throw UnimplementedError('No active session');
      }
      return user;
    },
    preferenceStorage: _MemoryPrefStorage(),
  );
  final adapter = _LocalStubHttpAdapter();
  final apiClient = ApiClient.withAdapter(
    config: ApiConfig.fromEnvironment(),
    adapter: adapter,
    accessTokenProvider: () => session.accessToken,
    onSessionExpired: session.expire,
  );

  await tester.pumpWidget(
    MetaGymApp(sessionController: session, apiClient: apiClient),
  );
  await tester.pumpAndSettle();

  final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
  return materialApp.routerConfig! as GoRouter;
}

void main() {
  testWidgets(
    'Member navigating to /member/test-flows obeys build environment guard',
    (tester) async {
      final router = await _pumpAppWithUser(tester, _memberUser);

      router.go(AppRoutes.memberWorkbench);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Không tìm thấy trang.'), findsNothing);

      if (FlowWorkbenchConfig.enabled) {
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.memberWorkbench,
        );
        final page = tester.widget<FlowWorkbenchPage>(
          find.byType(FlowWorkbenchPage),
        );
        expect(page.role, FlowRole.member);
        expect(find.text('Kiểm thử luồng hội viên'), findsOneWidget);
        expect(find.byType(MemberHomePage), findsNothing);
      } else {
        expect(ApiClient.localDemoFromEnvironment, isFalse);
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.memberHome,
        );
        expect(find.byType(MemberHomePage), findsOneWidget);
        expect(find.byType(FlowWorkbenchPage), findsNothing);
      }
    },
  );

  testWidgets(
    'Member navigating to /coach/test-flows is always redirected to /member',
    (tester) async {
      final router = await _pumpAppWithUser(tester, _memberUser);

      router.go(AppRoutes.coachWorkbench);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Không tìm thấy trang.'), findsNothing);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.memberHome,
      );
      expect(find.byType(MemberHomePage), findsOneWidget);
      expect(find.byType(FlowWorkbenchPage), findsNothing);
    },
  );

  testWidgets(
    'Coach navigating to /coach/test-flows obeys build environment guard',
    (tester) async {
      final router = await _pumpAppWithUser(tester, _coachUser);

      router.go(AppRoutes.coachWorkbench);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Không tìm thấy trang.'), findsNothing);

      if (FlowWorkbenchConfig.enabled) {
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.coachWorkbench,
        );
        final page = tester.widget<FlowWorkbenchPage>(
          find.byType(FlowWorkbenchPage),
        );
        expect(page.role, FlowRole.coach);
        expect(find.text('Kiểm thử luồng Coach'), findsOneWidget);
        expect(find.byType(CoachHomePage), findsNothing);
      } else {
        expect(ApiClient.localDemoFromEnvironment, isFalse);
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.coachHome,
        );
        expect(find.byType(CoachHomePage), findsOneWidget);
        expect(find.byType(FlowWorkbenchPage), findsNothing);
      }
    },
  );

  testWidgets(
    'Coach navigating to /member/test-flows is always redirected to /coach',
    (tester) async {
      final router = await _pumpAppWithUser(tester, _coachUser);

      router.go(AppRoutes.memberWorkbench);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Không tìm thấy trang.'), findsNothing);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.coachHome,
      );
      expect(find.byType(CoachHomePage), findsOneWidget);
      expect(find.byType(FlowWorkbenchPage), findsNothing);
    },
  );

  testWidgets(
    'Unauthenticated navigation to workbench routes redirects to /login',
    (tester) async {
      final router = await _pumpAppWithUser(tester, null);

      for (final target in <String>[
        AppRoutes.memberWorkbench,
        AppRoutes.coachWorkbench,
      ]) {
        router.go(target);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Không tìm thấy trang.'), findsNothing);
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.login,
        );
        expect(find.byType(LoginPage), findsOneWidget);
        expect(find.byType(FlowWorkbenchPage), findsNothing);
      }
    },
  );
}
