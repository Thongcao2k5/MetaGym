import 'dart:typed_data' show Uint8List;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/theme_controller.dart';
import 'package:meta_gym_app/core/theme/theme_mode_controller.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_bottom_nav.dart';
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
      'ProfilePage keeps theme controls in app settings and updates global backgrounds',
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

        // Starts in Dark Mode using bg_app_dark.webp
        expect(
          find.byKey(const Key('profile-theme-mode-switch')),
          findsNothing,
        );
        expect(find.text('Giao diện hiển thị'), findsNothing);
        final darkImages = tester
            .widgetList<Image>(find.byType(Image))
            .map((w) => w.image)
            .toList();
        expect(darkImages, contains(MetaGymBackground.darkAsset));
        expect(darkImages, isNot(contains(MetaGymBackground.lightAsset)));

        // Theme controls remain available through app settings.
        await tester.ensureVisible(find.text('Tài khoản & hỗ trợ'));
        await tester.tap(find.text('Tài khoản & hỗ trợ'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cài đặt ứng dụng'));
        await tester.tap(find.text('Cài đặt ứng dụng'));
        await tester.pumpAndSettle();
        expect(find.text('Giao diện hiển thị'), findsOneWidget);
        await tester.tap(find.byKey(const Key('app-settings-theme-light')));
        await tester.pumpAndSettle();

        expect(themeController.themeMode, ThemeMode.light);
        expect(find.text('Sáng · Crisp Daylight Glass'), findsOneWidget);
        final lightImages = tester
            .widgetList<Image>(find.byType(Image))
            .map((w) => w.image)
            .toList();
        expect(lightImages, contains(MetaGymBackground.lightAsset));
        expect(lightImages, isNot(contains(MetaGymBackground.darkAsset)));

        // Tap "Tối" to switch back
        await tester.tap(find.byKey(const Key('app-settings-theme-dark')));
        await tester.pumpAndSettle();

        expect(themeController.themeMode, ThemeMode.dark);
        expect(find.text('Tối · Futuristic Performance Glass'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'persists and restores reduceBlur across ThemeModeController instances',
      () async {
        FlutterSecureStorage.setMockInitialValues(<String, String>{});

        final controller = ThemeModeController(persist: true);
        expect(controller.reduceBlur, isFalse);

        await controller.setReduceBlur(true);
        await controller.setThemeMode(ThemeMode.light);
        expect(controller.reduceBlur, isTrue);
        expect(controller.themeMode, ThemeMode.light);
        controller.dispose();

        final restored = ThemeModeController(persist: true);
        await restored.restore();
        expect(restored.reduceBlur, isTrue);
        expect(restored.themeMode, ThemeMode.light);
        restored.dispose();
      },
    );

    testWidgets(
      'ProfilePage persists reduceBlur toggle across reopen and applies reduced-blur theme globally',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        FlutterSecureStorage.setMockInitialValues(<String, String>{});

        const member = AuthUser(
          id: 'member-blur-1',
          email: 'blur@metagym.vn',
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
        final themeController = ThemeModeController(persist: true);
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
              builder: (context, _) => MaterialApp(
                theme: AppTheme.lightWith(
                  reduceBlur: themeController.reduceBlur,
                ),
                darkTheme: AppTheme.darkWith(
                  reduceBlur: themeController.reduceBlur,
                ),
                themeMode: themeController.themeMode,
                home: Scaffold(
                  body: const ProfilePage(),
                  bottomNavigationBar: MetaGymBottomNav(
                    currentIndex: 4,
                    onTap: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final heroContextBefore = tester.element(
          find.byType(MetaGymHeroGlassCard),
        );
        final navContextBefore = tester.element(find.byType(MetaGymBottomNav));
        expect(MetaGymTheme.isBlurReducedOf(heroContextBefore), isFalse);
        expect(MetaGymTheme.isBlurReducedOf(navContextBefore), isFalse);

        // Open Cài đặt ứng dụng
        await tester.ensureVisible(find.text('Tài khoản & hỗ trợ'));
        await tester.tap(find.text('Tài khoản & hỗ trợ'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cài đặt ứng dụng'));
        await tester.tap(find.text('Cài đặt ứng dụng'));
        await tester.pumpAndSettle();

        // Toggle Giảm hiệu ứng mờ ON
        final blurSwitchFinder = find.byKey(
          const Key('app-settings-reduce-blur-toggle'),
        );
        expect(tester.widget<Switch>(blurSwitchFinder).value, isFalse);
        await tester.ensureVisible(blurSwitchFinder);
        await tester.tap(blurSwitchFinder);
        await tester.pumpAndSettle();

        expect(themeController.reduceBlur, isTrue);
        expect(tester.widget<Switch>(blurSwitchFinder).value, isTrue);

        // Save and return to ProfilePage
        await tester.tap(find.byKey(const Key('app-settings-save-btn')));
        await tester.pumpAndSettle();

        final heroContextAfter = tester.element(
          find.byType(MetaGymHeroGlassCard),
        );
        final glassCardContextAfter = tester.element(
          find.byType(MetaGymGlassCard).first,
        );
        final navContextAfter = tester.element(find.byType(MetaGymBottomNav));
        expect(MetaGymTheme.isBlurReducedOf(heroContextAfter), isTrue);
        expect(MetaGymTheme.isBlurReducedOf(glassCardContextAfter), isTrue);
        expect(MetaGymTheme.isBlurReducedOf(navContextAfter), isTrue);

        // Re-open Cài đặt ứng dụng -> still ON
        await tester.ensureVisible(find.text('Cài đặt ứng dụng'));
        await tester.tap(find.text('Cài đặt ứng dụng'));
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(blurSwitchFinder).value, isTrue);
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
