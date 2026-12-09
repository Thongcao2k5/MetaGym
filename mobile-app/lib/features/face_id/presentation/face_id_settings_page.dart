import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_skeleton.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_scan_page.dart';
import 'package:provider/provider.dart';
import 'package:meta_gym_app/features/member/data/member_home_preload_store.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';

Future<bool> openFaceIdEnrollment(
  BuildContext context, {
  String? paymentId,
}) async {
  final session = context.read<SessionController>();
  final user = session.user;
  if (user == null) return false;
  final api = FaceIdApi(context.read<ApiClient>());
  const store = FaceIdDeviceStore();
  final binding =
      await store.read(user.email) ?? FaceIdDeviceStore.createBinding();
  if (!context.mounted || session.user?.id != user.id) return false;
  Future<void>? submission;
  final enrolled = await MetaGymNavigation.pushOnce<bool>(
    context,
    MaterialPageRoute(
      builder: (cameraContext) => FaceIdScanPage<bool>(
        title: 'Đăng ký khuôn mặt',
        successMessage: 'Đăng ký khuôn mặt thành công!',
        compactSuccess: true,
        subtitle: 'Ảnh quét dùng để tạo mẫu khuôn mặt cho tài khoản của bạn.',
        onScan: (image) async {
          if (!cameraContext.mounted || session.user?.id != user.id) {
            throw const ApiException(
              kind: ApiExceptionKind.authentication,
              message: 'Phiên đăng nhập đã thay đổi. Hãy thử lại.',
            );
          }
          await store.write(user.email, binding);
          if (!cameraContext.mounted || session.user?.id != user.id) {
            throw const ApiException(
              kind: ApiExceptionKind.authentication,
              message: 'Phiên đăng nhập đã thay đổi. Hãy thử lại.',
            );
          }
          final request = api.enroll(
            paymentId: paymentId,
            image: image,
            binding: binding,
          );
          submission = request;
          await request;
          return true;
        },
      ),
    ),
  );
  if (enrolled == true) {
    if (context.mounted && session.user?.id == user.id) {
      try {
        context.read<MemberHomePreloadStore>().clear();
      } on ProviderNotFoundException catch (_) {}
      MembershipController? memberships;
      try {
        memberships = context.read<MembershipController>();
      } on ProviderNotFoundException catch (_) {}
      if (memberships != null) await memberships.load();
    }
    return session.user?.id == user.id;
  }
  final pending = submission;
  if (pending == null) return false;
  try {
    await pending;
    return session.user?.id == user.id;
  } on ApiException {
    return false;
  }
}

class FaceIdSettingsPanel extends StatefulWidget {
  const FaceIdSettingsPanel({super.key});

  @override
  State<FaceIdSettingsPanel> createState() => _FaceIdSettingsPanelState();
}

class _FaceIdSettingsPanelState extends State<FaceIdSettingsPanel> {
  FaceIdStatus? _status;
  bool _busy = false;
  String? _error;
  FaceIdApi get _api => FaceIdApi(context.read<ApiClient>());
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await _api.status();
      if (mounted) setState(() => _status = status);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được cài đặt FaceID.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change({bool? login, bool? payment}) async {
    if (_busy) return;
    final email = context.read<SessionController>().user?.email;
    if (email == null) return;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _PasswordDialog(),
    );
    if (password == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = _api;
    const store = FaceIdDeviceStore();
    try {
      final binding = login == true
          ? await store.read(email) ?? FaceIdDeviceStore.createBinding()
          : null;
      await api.settings(
        password: password,
        loginEnabled: login ?? _status!.loginEnabled,
        paymentEnabled: payment ?? _status!.paymentEnabled,
        deviceBinding: binding,
      );
      if (binding != null) await store.write(email, binding);
      if (mounted) await _load();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không lưu được cài đặt FaceID. Hãy thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final status = _status;
    final statusBadgeText = status == null
        ? 'Đang tải…'
        : status.enrolled
        ? 'Đã đăng ký'
        : status.needsAdminUpdate
        ? 'Cần cập nhật'
        : 'Chưa đăng ký';
    final statusColor = status?.enrolled == true
        ? palette.success
        : palette.textSecondary;

    return MetaGymGlassCard(
      solid: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.chipActiveBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.38),
                  ),
                ),
                child: const MetaGymSvgIcon(
                  MetaGymIcons.authFaceId,
                  size: 20,
                  fallbackIcon: Icons.face_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Xác thực khuôn mặt',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      status == null
                          ? 'Đang tải cài đặt…'
                          : status.enrolled
                          ? 'Đã đăng ký khuôn mặt cho tài khoản.'
                          : 'Chưa đăng ký khuôn mặt.',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: status?.enrolled == true
                      ? palette.success.withValues(alpha: 0.14)
                      : palette.metricPanelBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: status?.enrolled == true
                        ? palette.success.withValues(alpha: 0.42)
                        : palette.metricPanelBorder,
                  ),
                ),
                child: Text(
                  statusBadgeText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.metricPanelBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.metricPanelBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: palette.reflection,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status?.needsAdminUpdate == true
                        ? 'Mẫu khuôn mặt đã đăng ký cần được cập nhật. Hãy liên hệ quản trị viên tại phòng gym.'
                        : 'Mỗi tài khoản có một mẫu khuôn mặt để đăng nhập, xác nhận mua gói và điểm danh. Để cập nhật mẫu, hãy liên hệ quản trị viên tại phòng gym.',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_busy && status == null) ...[
            const SizedBox(height: 12),
            const MetaGymCardStackSkeleton(lineCount: 2),
          ] else if (_busy)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  color: MetaGymTheme.brandOrange,
                  backgroundColor: palette.metricPanelBg,
                ),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: palette.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: palette.error.withValues(alpha: 0.36),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: palette.error,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: _busy ? null : _load,
                    style: TextButton.styleFrom(
                      foregroundColor: palette.primaryText,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(44, 40),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text(
                      'Tải lại',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (status != null) ...[
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: palette.metricPanelBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.metricPanelBorder),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    title: Text(
                      'Đăng nhập bằng khuôn mặt',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    activeThumbColor: Colors.white,
                    activeTrackColor: MetaGymTheme.brandOrange,
                    inactiveThumbColor: Colors.white,
                    inactiveTrackColor: isLight
                        ? const Color(0xFFCBD4DF)
                        : const Color(0x33FFFFFF),
                    value: status.enrolled && status.loginEnabled,
                    onChanged: _busy || !status.enrolled
                        ? null
                        : (value) => _change(login: value),
                  ),
                  Divider(
                    height: 1,
                    indent: 12,
                    endIndent: 12,
                    color: palette.metricPanelBorder,
                  ),
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    title: Text(
                      'Xác thực khi thanh toán',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    activeThumbColor: Colors.white,
                    activeTrackColor: MetaGymTheme.brandOrange,
                    inactiveThumbColor: Colors.white,
                    inactiveTrackColor: isLight
                        ? const Color(0xFFCBD4DF)
                        : const Color(0x33FFFFFF),
                    value: status.enrolled && status.paymentEnabled,
                    onChanged: _busy || !status.enrolled
                        ? null
                        : (value) => _change(payment: value),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();
  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final colors = MetaGymColors.of(context);
    final isLight = MetaGymTheme.isLightPalette(context);

    return AlertDialog(
      backgroundColor: isLight ? palette.surfaceSolid : colors.overlayGlass,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusGlassDock),
        side: BorderSide(color: colors.overlayGlassBorder, width: 1.1),
      ),
      title: Text(
        'Xác nhận thay đổi FaceID',
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: TextField(
        controller: _controller,
        obscureText: true,
        autofocus: true,
        cursorColor: MetaGymTheme.brandOrange,
        style: TextStyle(color: palette.textPrimary, fontSize: 14),
        decoration: InputDecoration(
          labelText: 'Mật khẩu tài khoản',
          labelStyle: TextStyle(color: palette.textSecondary, fontSize: 13),
          filled: true,
          fillColor: palette.metricPanelBg,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            borderSide: BorderSide(color: palette.metricPanelBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            borderSide: BorderSide(color: palette.metricPanelBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            borderSide: const BorderSide(
              color: MetaGymTheme.brandOrange,
              width: 1.5,
            ),
          ),
        ),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            foregroundColor: palette.textSecondary,
            minimumSize: const Size(64, 44),
          ),
          child: const Text(
            'Hủy',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: MetaGymTheme.brandOrange,
            foregroundColor: Colors.white,
            minimumSize: const Size(96, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: _controller.text.isEmpty
              ? null
              : () => Navigator.of(context).pop(_controller.text),
          child: const Text(
            'Tiếp tục',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
