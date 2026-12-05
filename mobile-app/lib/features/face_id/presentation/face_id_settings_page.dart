import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_scan_page.dart';
import 'package:provider/provider.dart';

class FaceIdSettingsPage extends StatelessWidget {
  const FaceIdSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Xác thực khuôn mặt')),
    body: const SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: FaceIdSettingsPanel(),
      ),
    ),
  );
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

  Future<void> _change({
    bool? login,
    bool? payment,
    bool remove = false,
    bool enroll = false,
  }) async {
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
      if (enroll) {
        final binding = FaceIdDeviceStore.createBinding();
        final result = await Navigator.of(context, rootNavigator: true)
            .push<bool>(
              MaterialPageRoute(
                builder: (_) => FaceIdScanPage<bool>(
              title: 'Đăng ký khuôn mặt',
              successMessage: 'Đăng ký khuôn mặt thành công!',
              subtitle:
                  'Mẫu được dùng để đăng nhập và xác nhận mua gói cho tài khoản $email.',
              onScan: (image) async {
                await api.enroll(
                  password: password,
                  image: image,
                  binding: binding,
                );
                await store.write(email, binding);
                return true;
              },
            ),
          ),
        );
        if (result != true) return;
      } else if (remove) {
        await api.remove(password);
        await store.remove(email);
      } else {
        await api.settings(
          password: password,
          loginEnabled: login ?? _status!.loginEnabled,
          paymentEnabled: payment ?? _status!.paymentEnabled,
        );
      }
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
    final status = _status;
    return MetaGymGlassCard(
      solid: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Xác thực khuôn mặt',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            status == null
                ? 'Đang tải cài đặt…'
                : status.enrolled
                ? 'Đã đăng ký khuôn mặt cho tài khoản.'
                : 'Chưa đăng ký khuôn mặt.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Bản thử nghiệm chưa chống ảnh/video giả. Chỉ sử dụng với giao dịch thử nghiệm.',
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          if (_error != null) ...[
            Semantics(liveRegion: true, child: Text(_error!)),
            TextButton(
              onPressed: _busy ? null : _load,
              child: const Text('Tải lại'),
            ),
          ],
          if (status != null) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Đăng nhập bằng khuôn mặt'),
              value: status.loginEnabled,
              onChanged: _busy || !status.enrolled
                  ? null
                  : (value) => _change(login: value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Xác thực khi thanh toán'),
              value: status.paymentEnabled,
              onChanged: _busy || !status.enrolled
                  ? null
                  : (value) => _change(payment: value),
            ),
            FilledButton.icon(
              key: const Key('face-id-enroll'),
              onPressed: _busy ? null : () => _change(enroll: true),
              icon: const Icon(Icons.face),
              label: Text(
                status.enrolled
                    ? 'Đăng ký lại khuôn mặt'
                    : 'Đồng ý và đăng ký khuôn mặt',
              ),
            ),
            if (status.enrolled)
              TextButton(
                onPressed: _busy ? null : () => _change(remove: true),
                child: const Text('Xóa mẫu khuôn mặt'),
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
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Xác nhận thay đổi FaceID'),
    content: TextField(
      controller: _controller,
      obscureText: true,
      autofocus: true,
      decoration: const InputDecoration(labelText: 'Mật khẩu tài khoản'),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: _controller.text.isEmpty
            ? null
            : () => Navigator.of(context).pop(_controller.text),
        child: const Text('Tiếp tục'),
      ),
    ],
  );
}
