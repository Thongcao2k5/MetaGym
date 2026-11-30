import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';

/// Quản lý chế độ hiển thị Tối / Sáng và giảm hiệu ứng mờ toàn ứng dụng
/// (mặc định Dark-first theo `DESIGN.md`).
///
/// Tự động lưu lựa chọn người dùng vào [FlutterSecureStorage] và đồng bộ màu
/// biểu tượng thanh trạng thái hệ thống.
class ThemeModeController extends ChangeNotifier {
  ThemeModeController({
    ThemeMode initialMode = ThemeMode.dark,
    bool initialReduceBlur = false,
    FlutterSecureStorage? storage,
    bool? persist,
  }) : _themeMode = initialMode,
       _reduceBlur = initialReduceBlur,
       _storage = storage ?? const FlutterSecureStorage(),
       _persist = persist ?? true;

  static const String storageKey = 'meta_gym.theme_mode';
  static const String reduceBlurStorageKey = 'meta_gym.reduce_blur';
  static const String _legacyStorageKey = 'meta_gym_theme_mode';
  static const String _legacyReduceBlurStorageKey = 'meta_gym_reduce_blur';

  final FlutterSecureStorage _storage;
  final bool _persist;
  ThemeMode _themeMode;
  bool _reduceBlur;
  bool _modeChanged = false;
  bool _reduceBlurChanged = false;
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode;
  bool get isLightMode => _themeMode == ThemeMode.light;
  bool get isLight => isLightMode;
  bool get isDarkMode => _themeMode != ThemeMode.light;
  bool get reduceBlur => _reduceBlur;

  /// Đọc chế độ hiển thị và tùy chọn giảm hiệu ứng mờ đã lưu trước đó (nếu có).
  Future<void> restore() async {
    if (!_persist) return;
    var changed = false;
    try {
      final raw =
          await _storage.read(key: storageKey) ??
          await _storage.read(key: _legacyStorageKey);
      if (_disposed) return;
      if (!_modeChanged) {
        if (raw == 'light' && _themeMode != ThemeMode.light) {
          _themeMode = ThemeMode.light;
          changed = true;
        } else if (raw == 'dark' && _themeMode != ThemeMode.dark) {
          _themeMode = ThemeMode.dark;
          changed = true;
        }
      }

      final rawReduceBlur =
          await _storage.read(key: reduceBlurStorageKey) ??
          await _storage.read(key: _legacyReduceBlurStorageKey);
      if (_disposed) return;
      if (!_reduceBlurChanged) {
        if (rawReduceBlur == 'true' && !_reduceBlur) {
          _reduceBlur = true;
          changed = true;
        } else if (rawReduceBlur == 'false' && _reduceBlur) {
          _reduceBlur = false;
          changed = true;
        }
      }
    } catch (_) {
      // Storage may be unavailable; keep current defaults.
    }
    if (_disposed) return;
    _syncSystemUiOverlay();
    if (changed) {
      notifyListeners();
    }
  }

  /// Bật/tắt chế độ giảm hiệu ứng mờ (Pin yếu) toàn ứng dụng và lưu bền vững.
  Future<void> setReduceBlur(bool value) async {
    if (_disposed) return;
    _reduceBlurChanged = true;
    if (_reduceBlur == value) return;
    _reduceBlur = value;
    notifyListeners();

    if (!_persist) return;
    try {
      await _storage.write(
        key: reduceBlurStorageKey,
        value: value ? 'true' : 'false',
      );
    } catch (_) {
      // Non-fatal: in-memory state is already updated.
    }
  }

  /// Chuyển đổi chế độ hiển thị và lưu bền vững.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_disposed) return;
    _modeChanged = true;
    final normalized = mode == ThemeMode.light
        ? ThemeMode.light
        : ThemeMode.dark;
    if (_themeMode == normalized) return;
    _themeMode = normalized;
    _syncSystemUiOverlay();
    notifyListeners();

    if (!_persist) return;
    try {
      await _storage.write(
        key: storageKey,
        value: normalized == ThemeMode.light ? 'light' : 'dark',
      );
    } catch (_) {
      // Non-fatal: in-memory state is already updated.
    }
  }

  /// Bật nhanh chế độ Sáng (`true`) hoặc Tối (`false`).
  Future<void> setLightMode(bool isLight) =>
      setThemeMode(isLight ? ThemeMode.light : ThemeMode.dark);

  /// Đảo qua lại giữa Tối và Sáng.
  Future<void> toggle() => setLightMode(!isLightMode);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _syncSystemUiOverlay() {
    if (MetaGymTheme.isFlutterTestEnvironment) return;
    SystemChrome.setSystemUIOverlayStyle(
      isLightMode
          ? SystemUiOverlayStyle.dark.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            )
          : SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            ),
    );
  }
}
