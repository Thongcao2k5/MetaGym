import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/app/app_router.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/auth/presentation/auth_glass_scaffold.dart';
import 'package:meta_gym_app/features/profile/presentation/password_reset_controller.dart';
import 'package:provider/provider.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  static const int _maxPasswordUtf8Bytes = 72;

  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _otpFocusNode = FocusNode();

  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  String _lastRequestedEmail = '';
  String? _localError;
  String? _infoNotice;
  int _flowGeneration = 0;
  Timer? _resendTicker;
  late final PasswordResetController _reset;

  @override
  void initState() {
    super.initState();
    _reset = context.read<PasswordResetController>();
    _reset.clear(notify: false);
    _otpController.addListener(_onOtpChanged);
    _newPasswordController.addListener(_onPasswordFieldChanged);
    _confirmPasswordController.addListener(_onPasswordFieldChanged);
  }

  @override
  void dispose() {
    _flowGeneration++;
    _resendTicker?.cancel();
    _reset.clear(notify: false);
    _otpController.removeListener(_onOtpChanged);
    _newPasswordController.removeListener(_onPasswordFieldChanged);
    _confirmPasswordController.removeListener(_onPasswordFieldChanged);
    _emailController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _otpFocusNode.dispose();
    super.dispose();
  }

  void _onOtpChanged() {
    if (!mounted) return;
    if (_localError != null) {
      setState(() => _localError = null);
    } else {
      setState(() {});
    }
  }

  void _onPasswordFieldChanged() {
    if (!mounted) return;
    if (_localError != null) {
      setState(() => _localError = null);
    } else {
      setState(() {});
    }
  }

  void _syncResendTicker(PasswordResetController reset) {
    if (reset.secondsUntilResend <= 0) {
      _resendTicker?.cancel();
      _resendTicker = null;
      return;
    }
    if (_resendTicker?.isActive ?? false) return;
    _resendTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        _resendTicker = null;
        return;
      }
      final remaining = reset.secondsUntilResend;
      if (remaining <= 0) {
        timer.cancel();
        _resendTicker = null;
      }
      setState(() {});
    });
  }

  void _switchToChangeEmail(PasswordResetController reset) {
    final previousEmail = reset.email ?? _lastRequestedEmail;
    _flowGeneration++;
    _resendTicker?.cancel();
    _resendTicker = null;
    reset.changeEmail();
    setState(() {
      _localError = null;
      _infoNotice = null;
      _otpController.clear();
      if (previousEmail.isNotEmpty) {
        _emailController.text = previousEmail;
        _emailController.selection = TextSelection.collapsed(
          offset: previousEmail.length,
        );
      }
    });
  }

  Future<void> _submitEmail(PasswordResetController reset) async {
    if (reset.isBusy) return;
    final trimmed = _emailController.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(trimmed)) {
      setState(() => _localError = 'Vui lòng nhập địa chỉ email hợp lệ.');
      return;
    }

    final gen = ++_flowGeneration;
    setState(() {
      _localError = null;
      _infoNotice = null;
    });

    final ok = await reset.requestCode(trimmed);
    if (!mounted || gen != _flowGeneration) return;
    _syncResendTicker(reset);
    if (ok) {
      setState(() {
        _lastRequestedEmail = reset.email ?? trimmed.toLowerCase();
        _otpController.clear();
        _infoNotice = 'Nếu email thuộc một tài khoản đang hoạt động, mã xác minh sẽ được gửi đến hộp thư.';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && reset.step == PasswordResetStep.verifyCode) {
          _otpFocusNode.requestFocus();
        }
      });
    }
  }

  Future<void> _resendOtp(PasswordResetController reset) async {
    if (!reset.canResend) {
      return;
    }
    final gen = ++_flowGeneration;
    setState(() => _localError = null);
    final ok = await reset.resendCode();
    if (!mounted || gen != _flowGeneration) return;
    _syncResendTicker(reset);
    if (ok) {
      setState(() {
        _otpController.clear();
        _infoNotice = 'Nếu email thuộc một tài khoản đang hoạt động, mã xác minh mới đã được gửi đến hộp thư.';
      });
    }
  }

  Future<void> _submitOtp(PasswordResetController reset) async {
    if (reset.isBusy) return;
    final code = _otpController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _localError = 'Vui lòng nhập đủ 6 chữ số xác minh.');
      return;
    }

    final gen = ++_flowGeneration;
    setState(() => _localError = null);
    final ok = await reset.verifyCode(code);
    if (!mounted || gen != _flowGeneration) return;
    if (ok) {
      _resendTicker?.cancel();
      _resendTicker = null;
      setState(() {
        _infoNotice = null;
        _newPasswordController.clear();
        _confirmPasswordController.clear();
        _obscureNewPassword = true;
        _obscureConfirmPassword = true;
      });
    }
  }

  Future<void> _submitNewPassword(PasswordResetController reset) async {
    if (reset.isBusy) return;
    final password = _newPasswordController.text;
    final confirm = _confirmPasswordController.text;

    final byteLength = utf8.encode(password).length;
    if (byteLength > _maxPasswordUtf8Bytes) {
      setState(
        () => _localError =
            'Mật khẩu không được vượt quá $_maxPasswordUtf8Bytes byte UTF-8.',
      );
      return;
    }
    if (!_meetsPasswordRules(password)) {
      setState(
        () => _localError = 'Mật khẩu cần tối thiểu 8 ký tự, gồm chữ hoa, chữ thường và chữ số.',
      );
      return;
    }
    if (confirm != password) {
      setState(() => _localError = 'Mật khẩu nhập lại chưa khớp.');
      return;
    }

    final gen = ++_flowGeneration;
    setState(() => _localError = null);
    final ok = await reset.resetPassword(password);
    if (!mounted || gen != _flowGeneration) return;
    if (ok) {
      _emailController.clear();
      _otpController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      setState(() {
        _lastRequestedEmail = '';
        _infoNotice = null;
        _localError = null;
      });
    } else {
      _syncResendTicker(reset);
    }
  }

  void _handleBack(BuildContext context, PasswordResetController reset) {
    if (reset.isBusy) return;
    if (reset.step == PasswordResetStep.verifyCode) {
      _switchToChangeEmail(reset);
      return;
    }
    _leaveToLogin(context, reset);
  }

  void _leaveToLogin(BuildContext context, PasswordResetController reset) {
    _flowGeneration++;
    _resendTicker?.cancel();
    _resendTicker = null;
    _emailController.clear();
    _otpController.clear();
    _newPasswordController.clear();
    _confirmPasswordController.clear();
    reset.clear();
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(AppRoutes.login);
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  bool _meetsPasswordRules(String value) =>
      value.length >= 8 &&
      utf8.encode(value).length <= _maxPasswordUtf8Bytes &&
      RegExp('[a-z]').hasMatch(value) &&
      RegExp('[A-Z]').hasMatch(value) &&
      RegExp('[0-9]').hasMatch(value);

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final reset = context.watch<PasswordResetController>();
    final step = reset.step;
    final displayError = _localError ?? reset.errorMessage;
    final disableAnim =
        MetaGymTheme.isFlutterTestEnvironment ||
        MediaQuery.disableAnimationsOf(context);

    final (
      title,
      subtitle,
      badgeIcon,
      accentColor,
      stepIndex,
      ctaLabel,
      onPrimarySubmit,
    ) = switch (step) {
      PasswordResetStep.requestCode => (
        'Quên mật khẩu',
        'Nhập email tài khoản Meta Gym để nhận mã xác minh 6 chữ số.',
        Icons.mark_email_unread_outlined,
        MetaGymTheme.brandOrange,
        0,
        reset.isBusy ? 'Đang gửi mã…' : 'Gửi mã xác minh',
        () => _submitEmail(reset),
      ),
      PasswordResetStep.verifyCode => (
        'Xác minh mã',
        'Nhập mã gồm 6 chữ số vừa được gửi đến hộp thư của bạn.',
        Icons.verified_user_outlined,
        MetaGymTheme.brandOrange,
        1,
        reset.isBusy ? 'Đang xác minh…' : 'Xác minh mã',
        () => _submitOtp(reset),
      ),
      PasswordResetStep.setPassword => (
        'Đặt mật khẩu mới',
        'Tạo mật khẩu mạnh để bảo vệ tài khoản và lịch tập của bạn.',
        Icons.lock_reset_rounded,
        MetaGymTheme.brandOrange,
        2,
        reset.isBusy ? 'Đang cập nhật…' : 'Cập nhật mật khẩu',
        () => _submitNewPassword(reset),
      ),
      PasswordResetStep.completed => (
        'Đã đổi mật khẩu',
        'Tài khoản của bạn đã sẵn sàng đăng nhập bằng mật khẩu mới.',
        Icons.check_rounded,
        palette.success,
        3,
        'Về đăng nhập',
        () async => _leaveToLogin(context, reset),
      ),
    };

    return PopScope(
      canPop: !reset.isBusy && step != PasswordResetStep.verifyCode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !reset.isBusy && step == PasswordResetStep.verifyCode) {
          _switchToChangeEmail(reset);
        }
      },
      child: AuthAtmosphereScaffold(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AuthStaggeredEntrance(
              delayMs: 0,
              child: AuthTopHeader(
                onBack: reset.isBusy ? null : () => _handleBack(context, reset),
              ),
            ),
            const SizedBox(height: 16),
            AuthStaggeredEntrance(
              delayMs: 70,
              child: WarmSmokeGlass(
                padding: EdgeInsets.zero,
                child: Stack(
                  children: [
                    Positioned(
                      top: -54,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            width: 220,
                            height: 120,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  accentColor.withValues(
                                    alpha: isLight ? 0.12 : 0.20,
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ResetStepProgress(currentStepIndex: stepIndex),
                          const SizedBox(height: 16),
                          AnimatedSwitcher(
                            duration: disableAnim
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: Column(
                              key: ValueKey<PasswordResetStep>(step),
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _StepHaloBadge(
                                  icon: badgeIcon,
                                  accent: accentColor,
                                  isLight: isLight,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  subtitle,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 14,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                if (step == PasswordResetStep.requestCode)
                                  _buildEmailStep(reset, palette)
                                else if (step == PasswordResetStep.verifyCode)
                                  _buildOtpStep(reset, palette, isLight)
                                else if (step == PasswordResetStep.setPassword)
                                  _buildSetPasswordStep(reset, palette, isLight)
                                else
                                  _buildCompletedStep(palette),
                              ],
                            ),
                          ),
                          if (displayError != null) ...[
                            const SizedBox(height: 14),
                            AuthErrorBanner(message: displayError),
                          ],
                          const SizedBox(height: 20),
                          AuthPrimaryButton(
                            key: step == PasswordResetStep.completed
                                ? const Key('forgot-password-back-to-login')
                                : const Key('forgot-password-submit'),
                            isLoading: reset.isBusy,
                            label: ctaLabel,
                            trailingIcon: step == PasswordResetStep.completed
                                ? Icons.login_rounded
                                : Icons.arrow_forward_rounded,
                            onPressed: reset.isBusy ? null : onPrimarySubmit,
                          ),
                          if (step == PasswordResetStep.requestCode) ...[
                            const SizedBox(height: 12),
                            Center(
                              child: TextButton(
                                onPressed: reset.isBusy
                                    ? null
                                    : () => _leaveToLogin(context, reset),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 44),
                                  foregroundColor: palette.textSecondary,
                                ),
                                child: Text(
                                  'Quay lại đăng nhập',
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmailStep(
    PasswordResetController reset,
    MetaGymPalette palette,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthGlassField(
          fieldKey: const Key('forgot-password-input'),
          controller: _emailController,
          label: 'Email đăng ký',
          hintText: 'name@example.com',
          icon: Icons.alternate_email_rounded,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.email],
          onChanged: (_) {
            if (_localError != null) {
              setState(() => _localError = null);
            }
          },
          onSubmitted: reset.isBusy ? null : (_) => _submitEmail(reset),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: palette.metricPanelBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.metricPanelBorder),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.shield_outlined,
                  size: 16,
                  color: palette.reflection,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mã xác minh gồm 6 chữ số có hiệu lực trong 15 phút và chỉ dùng một lần.',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOtpStep(
    PasswordResetController reset,
    MetaGymPalette palette,
    bool isLight,
  ) {
    final resendSecondsLeft = reset.secondsUntilResend;
    final canResend = reset.canResend;
    final emailLabel =
        reset.email ??
        (_lastRequestedEmail.isNotEmpty
            ? _lastRequestedEmail
            : _emailController.text.trim());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_infoNotice != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: palette.metricPanelBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: MetaGymTheme.brandOrange.withValues(alpha: 0.36),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.mark_email_read_outlined,
                    size: 16,
                    color: MetaGymTheme.brandOrange,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _infoNotice!,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (emailLabel.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            decoration: BoxDecoration(
              color: palette.metricPanelBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.metricPanelBorder),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.alternate_email_rounded,
                  size: 16,
                  color: palette.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    emailLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                TextButton(
                  key: const Key('forgot-password-change-email'),
                  onPressed: reset.isBusy
                      ? null
                      : () => _switchToChangeEmail(reset),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: palette.primaryText,
                  ),
                  child: const Text(
                    'Đổi email',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        _OtpSixDigitField(
          fieldKey: const Key('forgot-password-input'),
          controller: _otpController,
          focusNode: _otpFocusNode,
          enabled: !reset.isBusy,
          onSubmitted: () => _submitOtp(reset),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.timer_outlined,
                  size: 14,
                  color: palette.textSecondary,
                ),
                const SizedBox(width: 5),
                Text(
                  'Hiệu lực 15 phút',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            OutlinedButton.icon(
              key: const Key('forgot-password-resend'),
              onPressed: canResend ? () => _resendOtp(reset) : null,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                backgroundColor: canResend
                    ? palette.chipActiveBg
                    : palette.metricPanelBg,
                foregroundColor: canResend
                    ? palette.primaryText
                    : palette.textSecondary,
                disabledForegroundColor: palette.textSecondary,
                side: BorderSide(
                  color: canResend
                      ? MetaGymTheme.brandOrange.withValues(
                          alpha: isLight ? 0.36 : 0.45,
                        )
                      : palette.metricPanelBorder,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: Icon(
                Icons.refresh_rounded,
                size: 15,
                color: canResend ? palette.primaryText : palette.textSecondary,
              ),
              label: Text(
                resendSecondsLeft > 0
                    ? 'Gửi lại (${resendSecondsLeft}s)'
                    : 'Gửi lại mã',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFeatures: MetaGymTheme.tabularFigures,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSetPasswordStep(
    PasswordResetController reset,
    MetaGymPalette palette,
    bool isLight,
  ) {
    final pwd = _newPasswordController.text;
    final confirm = _confirmPasswordController.text;
    final utf8Bytes = utf8.encode(pwd).length;
    final tooLong = utf8Bytes > _maxPasswordUtf8Bytes;
    final hasLength = pwd.length >= 8 && !tooLong;
    final hasUpper = RegExp('[A-Z]').hasMatch(pwd);
    final hasLower = RegExp('[a-z]').hasMatch(pwd);
    final hasDigit = RegExp('[0-9]').hasMatch(pwd);
    final confirmMismatch = confirm.isNotEmpty && confirm != pwd;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthGlassField(
          fieldKey: const Key('forgot-password-input'),
          controller: _newPasswordController,
          label: 'Mật khẩu mới',
          hintText: 'Nhập mật khẩu mới',
          icon: Icons.lock_outline_rounded,
          obscureText: _obscureNewPassword,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.newPassword],
          errorText: tooLong
              ? 'Tối đa $_maxPasswordUtf8Bytes byte UTF-8 (hiện tại: $utf8Bytes byte)'
              : null,
          onSubmitted: (_) => FocusScope.of(context).nextFocus(),
          suffixIcon: IconButton(
            tooltip: _obscureNewPassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
            onPressed: () =>
                setState(() => _obscureNewPassword = !_obscureNewPassword),
            icon: MetaGymResolvedIcon(
              _obscureNewPassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 20,
              fallbackColor: palette.textWarmMuted,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.metricPanelBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.metricPanelBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'YÊU CẦU MẬT KHẨU',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _PasswordRuleChip(
                    label: '8+ ký tự (≤72B)',
                    met: hasLength,
                    palette: palette,
                    isLight: isLight,
                  ),
                  _PasswordRuleChip(
                    label: 'Chữ hoa (A-Z)',
                    met: hasUpper,
                    palette: palette,
                    isLight: isLight,
                  ),
                  _PasswordRuleChip(
                    label: 'Chữ thường (a-z)',
                    met: hasLower,
                    palette: palette,
                    isLight: isLight,
                  ),
                  _PasswordRuleChip(
                    label: 'Chữ số (0-9)',
                    met: hasDigit,
                    palette: palette,
                    isLight: isLight,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AuthGlassField(
          fieldKey: const Key('forgot-password-confirm-input'),
          controller: _confirmPasswordController,
          label: 'Xác nhận mật khẩu mới',
          hintText: 'Nhập lại mật khẩu mới',
          icon: Icons.verified_outlined,
          obscureText: _obscureConfirmPassword,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.newPassword],
          errorText: confirmMismatch ? 'Mật khẩu nhập lại chưa khớp' : null,
          onSubmitted: reset.isBusy ? null : (_) => _submitNewPassword(reset),
          suffixIcon: IconButton(
            tooltip: _obscureConfirmPassword
                ? 'Hiện mật khẩu xác nhận'
                : 'Ẩn mật khẩu xác nhận',
            onPressed: () => setState(
              () => _obscureConfirmPassword = !_obscureConfirmPassword,
            ),
            icon: MetaGymResolvedIcon(
              _obscureConfirmPassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 20,
              fallbackColor: palette.textWarmMuted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedStep(MetaGymPalette palette) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.metricPanelBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: palette.success.withValues(alpha: 0.45),
          width: 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: MetaGymSvgIcon(
                  MetaGymIcons.stateSuccess,
                  size: 20,
                  fallbackIcon: Icons.check_circle_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Mật khẩu đã được cập nhật. Hãy đăng nhập lại.',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Các phiên đăng nhập cũ đã được đăng xuất an toàn. Bạn cần đăng nhập lại bằng mật khẩu mới để tiếp tục.',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepHaloBadge extends StatelessWidget {
  const _StepHaloBadge({
    required this.icon,
    required this.accent,
    required this.isLight,
  });

  final IconData icon;
  final Color accent;
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: accent.withValues(alpha: isLight ? 0.08 : 0.10),
          border: Border.all(color: accent.withValues(alpha: 0.18)),
        ),
        child: Center(
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: isLight ? 0.18 : 0.28),
                  accent.withValues(alpha: isLight ? 0.08 : 0.12),
                ],
              ),
              border: Border.all(
                color: accent.withValues(alpha: 0.46),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.22),
                  blurRadius: 14,
                ),
              ],
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
        ),
      ),
    );
  }
}

class _OtpSixDigitField extends StatefulWidget {
  const _OtpSixDigitField({
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onSubmitted,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final VoidCallback onSubmitted;

  @override
  State<_OtpSixDigitField> createState() => _OtpSixDigitFieldState();
}

class _OtpSixDigitFieldState extends State<_OtpSixDigitField> {
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final digits = widget.controller.text;
    final focused = widget.focusNode.hasFocus;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(
            'Mã xác minh 6 chữ số',
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
        ),
        const SizedBox(height: 8),
        Stack(
          alignment: Alignment.center,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.enabled
                  ? () => widget.focusNode.requestFocus()
                  : null,
              child: Row(
                children: List<Widget>.generate(6, (index) {
                  final char = index < digits.length ? digits[index] : '';
                  final isCurrent =
                      focused &&
                      (index == digits.length ||
                          (digits.length == 6 && index == 5));
                  final filled = char.isNotEmpty;

                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: index == 5 ? 0 : 7),
                      child: AnimatedContainer(
                        duration: MetaGymTheme.isFlutterTestEnvironment
                            ? Duration.zero
                            : const Duration(milliseconds: 140),
                        height: 54,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? (isLight
                                    ? palette.surfaceSolid
                                    : const Color(0xB82D241E))
                              : palette.metricPanelBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isCurrent
                                ? MetaGymTheme.brandOrange
                                : filled
                                ? MetaGymTheme.brandOrange.withValues(
                                    alpha: isLight ? 0.50 : 0.56,
                                  )
                                : palette.metricPanelBorder,
                            width: isCurrent ? 1.6 : 1.1,
                          ),
                          boxShadow: isCurrent
                              ? [
                                  BoxShadow(
                                    color: MetaGymTheme.brandOrange.withValues(
                                      alpha: 0.22,
                                    ),
                                    blurRadius: 10,
                                  ),
                                ]
                              : null,
                        ),
                        child: Text(
                          filled ? char : '•',
                          style: TextStyle(
                            color: filled
                                ? palette.textPrimary
                                : palette.textSecondary.withValues(alpha: 0.42),
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            fontFeatures: MetaGymTheme.tabularFigures,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            // Ô TextField thật trong suốt hỗ trợ dán (paste), autofill OTP, số 0 đầu & kiểm thử.
            Positioned.fill(
              child: Opacity(
                opacity: 0.0,
                child: Semantics(
                  label: 'Mã xác minh 6 chữ số',
                  textField: true,
                  child: TextField(
                    key: widget.fieldKey,
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    enabled: widget.enabled,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    enableSuggestions: false,
                    autocorrect: false,
                    showCursor: false,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    onSubmitted: (_) => widget.onSubmitted(),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PasswordRuleChip extends StatelessWidget {
  const _PasswordRuleChip({
    required this.label,
    required this.met,
    required this.palette,
    required this.isLight,
  });

  final String label;
  final bool met;
  final MetaGymPalette palette;
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    final color = met ? palette.success : palette.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: met
            ? palette.success.withValues(alpha: isLight ? 0.10 : 0.15)
            : (isLight
                  ? palette.surfaceSolid
                  : Colors.white.withValues(alpha: 0.04)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: met
              ? palette.success.withValues(alpha: 0.42)
              : palette.metricPanelBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            met ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: met ? palette.textPrimary : palette.textSecondary,
              fontSize: 11,
              fontWeight: met ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ResetStepProgress extends StatelessWidget {
  const _ResetStepProgress({required this.currentStepIndex});

  final int currentStepIndex;

  static const _labels = <String>['Email', 'Xác minh', 'Mật khẩu mới'];

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final duration =
        MetaGymTheme.isFlutterTestEnvironment ||
            MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.metricPanelBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.metricPanelBorder, width: 1),
      ),
      child: Row(
        children: List.generate(_labels.length, (index) {
          final isCompleted = index < currentStepIndex;
          final isActive = index == currentStepIndex;
          final barColor = isCompleted
              ? palette.success
              : isActive
              ? MetaGymTheme.brandOrange
              : isLight
              ? palette.borderSolid
              : Colors.white.withValues(alpha: 0.14);
          final labelColor = isCompleted || isActive
              ? palette.textPrimary
              : palette.textSecondary;

          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                right: index == _labels.length - 1 ? 0 : 8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isCompleted) ...[
                        const MetaGymSvgIcon(
                          MetaGymIcons.stateSuccess,
                          size: 12,
                          fallbackIcon: Icons.check_circle_rounded,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          _labels[index],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: labelColor,
                            fontSize: 11,
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
