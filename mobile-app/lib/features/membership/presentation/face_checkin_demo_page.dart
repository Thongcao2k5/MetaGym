import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_settings_page.dart';

class FaceCheckinDemoPage extends StatefulWidget {
  const FaceCheckinDemoPage({super.key});

  static bool get isEnabled =>
      (FaceIdApi.enabled ||
          const bool.fromEnvironment('ENABLE_FACE_ID_DEMO')) &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  @override
  State<FaceCheckinDemoPage> createState() => _FaceCheckinDemoPageState();
}

class _FaceCheckinDemoPageState extends State<FaceCheckinDemoPage> {
  final _picker = ImagePicker();
  late final WebViewController _engine;
  bool _busy = false;
  bool _ready = false;
  bool _enrolled = false;
  bool _loadFailed = false;
  String _status = 'Đang tải bộ nhận diện…';

  @override
  void initState() {
    super.initState();
    if (FaceIdApi.enabled) return;
    _engine = WebViewController();
    _initializeEngine();
  }

  Future<void> _initializeEngine() async {
    try {
      await _engine.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _engine.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              request.url.startsWith('data:text/html') ||
                  request.url == 'about:blank'
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
        ),
      );
      await _engine.addJavaScriptChannel(
        'FaceDemo',
        onMessageReceived: (message) => _onEngineResult(message.message),
      );
      await _loadEngine();
    } catch (_) {
      _onEngineResult('unavailable');
    }
  }

  Future<void> _loadEngine() async {
    try {
      final html = await rootBundle.loadString('assets/face_checkin_demo.html');
      await _engine.loadHtmlString(html);
    } catch (_) {
      _onEngineResult('unavailable');
    }
  }

  void _onEngineResult(String result) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result == 'ready') _ready = true;
      if (result == 'unavailable') {
        _ready = false;
        _loadFailed = true;
      }
      if (result == 'enrolled') _enrolled = true;
      _status = switch (result) {
        'ready' => 'Sẵn sàng chụp ảnh đăng ký.',
        'unavailable' => 'Không tải được bộ nhận diện. Kiểm tra Internet.',
        'enrolled' => 'Đã đăng ký mẫu. Quét lần nữa để thử đối chiếu.',
        'matched' => 'Khuôn mặt khớp với mẫu đã đăng ký.',
        'unmatched' => 'Khuôn mặt chưa khớp. Hãy thử lại.',
        'multiple' => 'Chỉ để một người trong khung hình.',
        'missing' => 'Chưa thấy rõ khuôn mặt. Nhìn thẳng và quét lại.',
        'pose' => 'Xoay mặt về phía camera để thấy rõ cả hai mắt.',
        _ => 'Không phân tích được ảnh. Hãy thử lại.',
      };
    });
  }

  Future<void> _capture({required bool enroll}) async {
    if (_busy || !_ready) return;
    setState(() => _busy = true);
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 640,
        maxHeight: 640,
        imageQuality: 85,
      );
      if (photo == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final String data;
      try {
        data = base64Encode(await photo.readAsBytes());
      } finally {
        try {
          await File(photo.path).delete();
        } on FileSystemException {
          // The platform camera cache may have already removed the capture.
        }
      }
      if (!mounted) return;
      setState(() => _status = 'Đang phân tích khuôn mặt…');
      await _engine.runJavaScript('window.scanDemoPhoto("$data", $enroll)');
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Không mở được camera. Kiểm tra quyền camera rồi thử lại.';
      });
    } catch (_) {
      _onEngineResult('error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (FaceIdApi.enabled) return const FaceIdSettingsPage();
    final palette = MetaGymTheme.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(title: const Text('Quét khuôn mặt 3D demo')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            MetaGymGlassCard(
              solid: true,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Hướng mặt về camera ở nơi đủ sáng. App ước lượng lưới 3D '
                    'để căn chỉnh khuôn mặt. Mẫu được xoá khi rời màn hình.',
                  ),
                  const SizedBox(height: 16),
                  Semantics(liveRegion: true, child: Text(_status)),
                  const SizedBox(height: 16),
                  if (_loadFailed)
                    MembershipPrimaryButton(
                      label: 'Tải lại',
                      icon: Icons.refresh_rounded,
                      onPressed: () {
                        setState(() {
                          _loadFailed = false;
                          _status = 'Đang tải bộ nhận diện…';
                        });
                        _loadEngine();
                      },
                    )
                  else
                    MembershipPrimaryButton(
                      label: _enrolled ? 'Quét kiểm tra' : 'Quét để đăng ký',
                      icon: Icons.camera_alt_outlined,
                      onPressed: _ready && !_busy
                          ? () => _capture(enroll: !_enrolled)
                          : null,
                    ),
                  if (_enrolled)
                    TextButton(
                      onPressed: _busy ? null : () => _capture(enroll: true),
                      child: const Text('Đăng ký lại'),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 1,
              height: 1,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: WebViewWidget(controller: _engine),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
