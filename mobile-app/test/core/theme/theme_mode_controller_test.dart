import 'dart:typed_data' show Uint8List;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/theme_controller.dart';
import 'package:meta_gym_app/core/theme/theme_mode_controller.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/profile/data/profile_service.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_controller.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_page.dart';
import 'package:provider/provider.dart';

void main() {
  group('ThemeModeController & Single Theme Contract', () {
    test('toggles themeMode and reduceBlur cleanly, persists & restores (including legacy keys), and disposes safely', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final controller = ThemeModeController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      expect(controller.themeMode, ThemeMode.dark);
      expect(controller.isDarkMode, isTrue);
      expect(controller.reduceBlur, isFalse);

      await controller.setLightMode(true);
      expect(controller.themeMode, ThemeMode.light);
      expect(controller.isLightMode, isTrue);
      expect(notifyCount, 1);

      // No redundant notify on identical state.
      await controller.setThemeMode(ThemeMode.light);
      expect(notifyCount, 1);

      await controller.setReduceBlur(true);
      expect(controller.reduceBlur, isTrue);
      expect(notifyCount, 2);

      // Restore from persisted storage in a new instance.
      final restored = ThemeModeController();
      await restored.restore();
      expect(restored.themeMode, ThemeMode.light);
      expect(restored.reduceBlur, isTrue);

      controller.dispose();
      // Subsequent calls after dispose must not throw.
      await controller.setThemeMode(ThemeMode.dark);
      await controller.setReduceBlur(false);
      restored.dispose();

      // Verify legacy keys also restore cleanly.
      FlutterSecureStorage.setMockInitialValues({
        'meta_gym_theme_mode': 'light',
        'meta_gym_reduce_blur': 'true',
      });
      final legacyRestored = ThemeModeController();
      await legacyRestored.restore();
      expect(legacyRestored.themeMode, ThemeMode.light);
      expect(legacyRestored.reduceBlur, isTrue);
      legacyRestored.dispose();
    });

    testWidgets(
      'ProfilePage hides direct theme switch and AppSettingsDetailPage drives ThemeModeController & reduceBlur',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const member = AuthUser(
          id: 'member-theme-1',
          email: 'theme@metagym.vn',
          fullName: 'Nguyễn Minh Quân',
          phone: '0909 123 456',
          role: UserRole.member,
          status: 'ACTIVE',
          profile: {},
        );
        final session = SessionController(
          _MemoryTokenStorage('token-1'),
          (token) async => member,
        );
        await session.restore();
        final profileController = ProfileController(
          _FakeProfileService(member),
          session,
        );
        final themeController = ThemeModeController(persist: false);
        addTearDown(() {
          session.dispose();
          profileController.dispose();
          themeController.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SessionController>.value(value: session),
              ChangeNotifierProvider<ProfileController>.value(
                value: profileController,
              ),
              ChangeNotifierProvider<ThemeModeController>.value(
                value: themeController,
              ),
            ],
            child: ListenableBuilder(
              listenable: themeController,
              builder: (context, _) => MetaGymSurfacePreferences(
                reduceBlur: themeController.reduceBlur,
                child: MaterialApp(
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: themeController.themeMode,
                  home: const Scaffold(body: ProfilePage()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Direct theme toggle must NOT appear directly on ProfilePage (plan §4D).
        expect(find.byKey(const Key('profile-theme-mode-switch')), findsNothing);
        final darkImages = tester
            .widgetList<Image>(find.byType(Image))
            .map((w) => w.image)
            .toList();
        expect(darkImages, contains(MetaGymBackground.darkAsset));
        expect(darkImages, isNot(contains(MetaGymBackground.lightAsset)));

        // Open "Tài khoản & hỗ trợ" accordion and navigate to Cài đặt ứng dụng.
        await tester.scrollUntilVisible(find.text('Tài khoản & hỗ trợ'), 200);
        await tester.tap(find.text('Tài khoản & hỗ trợ'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Cài đặt ứng dụng'), 200);
        await tester.tap(find.text('Cài đặt ứng dụng'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('app-settings-theme-switch')), findsOneWidget);

        // Switch theme to Light inside AppSettingsDetailPage.
        await tester.tap(find.byKey(const Key('app-settings-theme-light')));
        await tester.pumpAndSettle();

        expect(themeController.themeMode, ThemeMode.light);
        final lightImages = tester
            .widgetList<Image>(find.byType(Image))
            .map((w) => w.image)
            .toList();
        expect(lightImages, contains(MetaGymBackground.lightAsset));
        expect(lightImages, isNot(contains(MetaGymBackground.darkAsset)));

        // Toggle reduceBlur inside AppSettingsDetailPage.
        final reduceToggle = find.byKey(const Key('app-settings-reduce-blur-toggle'));
        await tester.scrollUntilVisible(reduceToggle, 200);
        await tester.tap(reduceToggle);
        await tester.pumpAndSettle();

        expect(themeController.reduceBlur, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _MemoryTokenStorage implements TokenStorage {
  _MemoryTokenStorage(this._token);

  String? _token;

  @override
  Future<void> delete() async => _token = null;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async => _token = token;
}

class _FakeProfileService implements ProfileService {
  _FakeProfileService(this._user);

  final AuthUser _user;

  @override
  Future<AuthUser> getProfile() async => _user;

  @override
  Future<AuthUser> updateProfile(Map<String, Object?> fields) async => _user;

  @override
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async => true;

  @override
  Future<String> requestPasswordReset(String email) async => 'req-1';

  @override
  Future<bool> verifyPasswordReset({
    required String requestId,
    required String code,
  }) async => true;

  @override
  Future<bool> resetPassword({
    required String requestId,
    required String code,
    required String newPassword,
  }) async => true;

  @override
  Future<AuthUser> uploadAvatar(Uint8List bytes) async => _user;

  @override
  Future<AuthUser> deleteAvatar() async => _user;

  @override
  Future<Uint8List?> fetchAvatarBytes(String avatarUrl) async => null;
}
