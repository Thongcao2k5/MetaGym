import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/features/profile/data/profile_service.dart';

enum PasswordResetStep { requestCode, verifyCode, setPassword, completed }

class PasswordResetController extends ChangeNotifier {
  PasswordResetController(this._service, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final ProfileService _service;
  final DateTime Function() _clock;
  PasswordResetStep step = PasswordResetStep.requestCode;
  bool isBusy = false;
  String? errorMessage;
  String? _email;
  String? get email => _email;
  String? _requestId;
  String? _code;
  DateTime? _resendAt;
  int _generation = 0;
  bool _disposed = false;
  bool _current(int generation) => !_disposed && generation == _generation;

  // UI repaints the countdown; the server independently enforces its limits.
  int get secondsUntilResend {
    final ms = _resendAt?.difference(_clock()).inMilliseconds ?? 0;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  bool get canResend =>
      !_disposed &&
      !isBusy &&
      _email != null &&
      secondsUntilResend == 0 &&
      step != PasswordResetStep.completed;

  Future<bool> requestCode(String email) => _run((generation) async {
    final normalized = email.trim().toLowerCase();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalized)) {
      throw const FormatException('Email không hợp lệ.');
    }
    if (_email == normalized && secondsUntilResend > 0) {
      throw FormatException(
        'Vui lòng chờ $secondsUntilResend giây trước khi gửi lại mã.',
      );
    }
    _email = normalized;
    _requestId = null;
    _code = null;
    step = PasswordResetStep.requestCode;
    final id = await _service.requestPasswordReset(normalized);
    if (!_current(generation)) return;
    _requestId = id;
    _resendAt = _clock().add(const Duration(seconds: 60));
    step = PasswordResetStep.verifyCode;
  });

  Future<bool> resendCode() =>
      _email == null || _disposed ? Future.value(false) : requestCode(_email!);
  Future<bool> verifyCode(String code) => _run((generation) async {
    if (_requestId == null || step != PasswordResetStep.verifyCode) {
      throw const FormatException('Hãy yêu cầu mã xác minh trước.');
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const FormatException('Mã xác minh phải gồm 6 chữ số.');
    }
    final valid = await _service.verifyPasswordReset(
      requestId: _requestId!,
      code: code,
    );
    if (!_current(generation)) return;
    if (!valid) throw const FormatException('Mã xác minh không hợp lệ.');
    _code = code;
    step = PasswordResetStep.setPassword;
  });

  Future<bool> resetPassword(String newPassword) => _run((generation) async {
    if (_requestId == null ||
        _code == null ||
        step != PasswordResetStep.setPassword) {
      throw const FormatException('Hãy xác minh mã trước khi đổi mật khẩu.');
    }
    if (!_isStrongPassword(newPassword)) {
      throw const FormatException(
        'Mật khẩu cần ít nhất 8 ký tự, chữ hoa, chữ thường, số và tối đa 72 byte UTF-8.',
      );
    }
    final changed = await _service.resetPassword(
      requestId: _requestId!,
      code: _code!,
      newPassword: newPassword,
    );
    if (!_current(generation)) return;
    if (!changed) {
      throw const FormatException('Chưa đổi được mật khẩu. Hãy thử lại.');
    }
    _requestId = null;
    _code = null;
    _email = null;
    _resendAt = null;
    step = PasswordResetStep.completed;
  });

  void changeEmail() => clear();
  void clear({bool notify = true}) {
    if (_disposed) return;
    _generation++;
    _email = null;
    _requestId = null;
    _code = null;
    _resendAt = null;
    errorMessage = null;
    isBusy = false;
    step = PasswordResetStep.requestCode;
    if (notify) notifyListeners();
  }

  Future<bool> _run(Future<void> Function(int generation) action) async {
    if (_disposed || isBusy) return false;
    final generation = _generation;
    isBusy = true;
    errorMessage = null;
    notifyListeners();
    try {
      await action(generation);
      return _current(generation);
    } on ApiException catch (error) {
      if (!_current(generation)) return false;
      errorMessage = error.message;
      if (error.code == 'INVALID_RESET_CODE') {
        _code = null;
        step = PasswordResetStep.verifyCode;
      }
      final retry = error.details['retryAfterSeconds'];
      if (error.statusCode == 429 &&
          retry is num &&
          retry.isFinite &&
          retry > 0) {
        _resendAt = _clock().add(Duration(seconds: retry.ceil()));
      }
      return false;
    } on FormatException catch (error) {
      if (_current(generation)) errorMessage = error.message;
      return false;
    } catch (_) {
      if (_current(generation)) {
        errorMessage =
            'Không thể xử lý yêu cầu. Hãy kiểm tra kết nối và thử lại.';
      }
      return false;
    } finally {
      if (_current(generation)) {
        isBusy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    clear(notify: false);
    _disposed = true;
    super.dispose();
  }
}

bool _isStrongPassword(String value) =>
    value.length >= 8 &&
    utf8.encode(value).length <= 72 &&
    RegExp('[a-z]').hasMatch(value) &&
    RegExp('[A-Z]').hasMatch(value) &&
    RegExp('[0-9]').hasMatch(value);
