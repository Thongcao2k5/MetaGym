import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/features/auth/data/auth_service.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';

class AuthController extends ChangeNotifier {
  AuthController(
    this._authService,
    this._sessionController, {
    this.slowConnectionThreshold = const Duration(seconds: 5),
  });

  static const String timeoutErrorMessage =
      'Máy chủ phản hồi quá lâu. Vui lòng chạm "Thử đăng nhập lại" để thử lại.';

  final AuthService _authService;
  final SessionController _sessionController;
  final Duration slowConnectionThreshold;

  bool _isSubmitting = false;
  bool _isSlowConnection = false;
  bool _isTimeoutError = false;
  bool _isNetworkError = false;
  bool _disposed = false;
  Timer? _slowConnectionTimer;
  String? _errorMessage;
  Map<String, String> _fieldErrors = const {};

  bool get isSubmitting => _isSubmitting;
  bool get isSlowConnection => _isSlowConnection;
  bool get isTimeoutError => _isTimeoutError;
  bool get isNetworkError => _isNetworkError;
  String? get errorMessage => _errorMessage;
  Map<String, String> get fieldErrors => _fieldErrors;
  bool get defaultRememberMe => _sessionController.rememberMe;
  String? get rememberedEmail => _sessionController.rememberedEmail;

  void clearErrors() {
    if (_errorMessage == null &&
        _fieldErrors.isEmpty &&
        !_isTimeoutError &&
        !_isNetworkError) {
      return;
    }
    _errorMessage = null;
    _fieldErrors = const {};
    _isTimeoutError = false;
    _isNetworkError = false;
    _notifySafely();
  }

  Future<bool> login({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    if (_isSubmitting) return false;
    final errors = <String, String>{};
    if (!_isValidEmail(email)) errors['email'] = 'Email không hợp lệ.';
    if (password.isEmpty) errors['password'] = 'Vui lòng nhập mật khẩu.';
    if (!_begin(errors)) return false;

    _startSlowConnectionTimer();
    try {
      final session = await _authService.login(
        email: email,
        password: password,
      );
      if (_disposed) return false;
      await _sessionController.authenticate(session, rememberMe: rememberMe);
      return true;
    } on ApiException catch (error) {
      _applyApiError(error);
      return false;
    } finally {
      _finish();
    }
  }

  Future<bool> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    if (_isSubmitting) return false;
    final errors = <String, String>{};
    if (fullName.trim().length < 2) {
      errors['fullName'] = 'Họ tên phải có ít nhất 2 ký tự.';
    }
    if (!_isValidEmail(email)) errors['email'] = 'Email không hợp lệ.';
    if (!_isStrongPassword(password)) {
      errors['password'] =
          'Mật khẩu cần ít nhất 8 ký tự, có chữ hoa, chữ thường và chữ số.';
    }
    if (!_begin(errors)) return false;

    try {
      await _authService.registerMember(
        email: email,
        fullName: fullName,
        password: password,
      );
      final session = await _authService.login(
        email: email,
        password: password,
      );
      if (_disposed) return false;
      await _sessionController.authenticate(session);
      return true;
    } on ApiException catch (error) {
      _applyApiError(error);
      return false;
    } finally {
      _finish();
    }
  }

  bool _begin(Map<String, String> errors) {
    _fieldErrors = errors;
    _errorMessage = null;
    _isTimeoutError = false;
    _isNetworkError = false;
    _isSlowConnection = false;
    _cancelSlowConnectionTimer();
    if (errors.isNotEmpty) {
      _notifySafely();
      return false;
    }
    _isSubmitting = true;
    _notifySafely();
    return true;
  }

  void _startSlowConnectionTimer() {
    _cancelSlowConnectionTimer();
    _slowConnectionTimer = Timer(slowConnectionThreshold, () {
      if (_disposed || !_isSubmitting || _isSlowConnection) return;
      _isSlowConnection = true;
      _notifySafely();
    });
  }

  void _cancelSlowConnectionTimer() {
    _slowConnectionTimer?.cancel();
    _slowConnectionTimer = null;
  }

  void _applyApiError(ApiException error) {
    final rawFields = error.details['fields'];
    if (rawFields is Map) {
      _fieldErrors = {
        for (final entry in rawFields.entries)
          if (entry.key is String &&
              entry.value is List &&
              entry.value.isNotEmpty)
            entry.key as String: entry.value.first.toString(),
      };
    }
    _isTimeoutError = error.isTimeout;
    _isNetworkError = error.kind == ApiExceptionKind.network;
    _errorMessage = error.isTimeout ? timeoutErrorMessage : error.message;
  }

  void _finish() {
    _cancelSlowConnectionTimer();
    _isSlowConnection = false;
    _isSubmitting = false;
    _notifySafely();
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSlowConnectionTimer();
    super.dispose();
  }
}

bool _isValidEmail(String value) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim().toLowerCase());

bool _isStrongPassword(String value) =>
    value.length >= 8 &&
    utf8.encode(value).length <= 72 &&
    RegExp('[a-z]').hasMatch(value) &&
    RegExp('[A-Z]').hasMatch(value) &&
    RegExp('[0-9]').hasMatch(value);
