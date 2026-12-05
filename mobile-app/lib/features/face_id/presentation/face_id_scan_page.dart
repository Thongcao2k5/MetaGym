import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';

class FaceIdScanPage<T> extends StatefulWidget {
  const FaceIdScanPage({
    super.key,
    required this.title,
    required this.onScan,
    this.subtitle,
    this.successMessage = 'Xác thực khuôn mặt thành công!',
    this.autoCapture = true,
  });
  final String title;
  final String? subtitle;
  final String successMessage;
  final bool autoCapture;
  final Future<T> Function(Uint8List image) onScan;
  @override
  State<FaceIdScanPage<T>> createState() => _FaceIdScanPageState<T>();
}

const _retryableFaceCodes = <String>{
  'FACE_DARK',
  'FACE_COUNT',
  'FACE_POSE',
  'FACE_SMALL',
  'FACE_POSITION',
  'FACE_NOT_MATCHED',
  'FACE_BUSY',
};

const _maxAutoAttempts = 8;

class _FaceIdScanPageState<T> extends State<FaceIdScanPage<T>>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  CameraController? _camera;
  Timer? _timer;
  late final AnimationController _scanAnim;
  int _generation = 0;
  int _autoAttempts = 0;
  bool _busy = false;
  bool _opening = false;
  bool _autoPaused = false;
  bool _succeeded = false;
  bool _needsAdjustment = false;
  String _message = 'Đang mở camera trước…';
  @override
  void initState() {
    super.initState();
    _scanAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initialize());
  }

  void _syncScanAnimation() {
    final active = _camera != null && !_succeeded && !_autoPaused;
    if (active) {
      if (!_scanAnim.isAnimating) {
        _scanAnim.repeat(reverse: true);
      }
    } else if (_scanAnim.isAnimating) {
      _scanAnim.stop();
    }
  }

  Future<void> _initialize() async {
    if (_opening) return;
    setState(() => _opening = true);
    final generation = ++_generation;
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      final front = cameras
          .where((camera) => camera.lensDirection == CameraLensDirection.front)
          .firstOrNull;
      if (front == null) {
        throw CameraException(
          'NO_FRONT_CAMERA',
          'Không tìm thấy camera trước.',
        );
      }
      controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted || generation != _generation) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _busy = false;
        _autoPaused = false;
        _needsAdjustment = false;
        _autoAttempts = 0;
        _message = widget.autoCapture
            ? 'Đưa khuôn mặt vào khung hình, hệ thống sẽ tự động quét…'
            : 'Đặt khuôn mặt vào giữa khung và nhìn thẳng.';
      });
      _syncScanAnimation();
      if (widget.autoCapture) {
        _scheduleAutoScan(const Duration(milliseconds: 1200));
      }
    } on CameraException catch (error) {
      await controller?.dispose();
      if (!mounted || generation != _generation) return;
      setState(
        () => _message = error.code == 'CameraAccessDenied'
            ? 'Hãy cấp quyền camera trong cài đặt điện thoại rồi thử lại.'
            : 'Không mở được camera trước. Hãy kiểm tra quyền và thử lại.',
      );
    } catch (_) {
      await controller?.dispose();
      if (mounted && generation == _generation) {
        setState(() => _message = 'Không mở được camera. Hãy thử lại.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _opening = false);
      }
    }
  }

  void _scheduleAutoScan(Duration delay) {
    _timer?.cancel();
    if (!widget.autoCapture || _succeeded || _autoPaused) return;
    final generation = _generation;
    _timer = Timer(delay, () {
      if (!mounted || generation != _generation || _succeeded) return;
      unawaited(_scan(fromAuto: true));
    });
  }

  void _restartAutoScan() {
    setState(() {
      _autoPaused = false;
      _needsAdjustment = false;
      _autoAttempts = 0;
      _message = 'Đưa khuôn mặt vào khung hình, hệ thống sẽ tự động quét…';
    });
    _syncScanAnimation();
    unawaited(_scan(fromAuto: true));
  }

  Future<void> _scan({bool fromAuto = false}) async {
    _timer?.cancel();
    final camera = _camera;
    if (_busy || _succeeded || camera == null || !camera.value.isInitialized) {
      return;
    }
    final generation = _generation;
    if (fromAuto) _autoAttempts++;
    setState(() {
      _busy = true;
      _needsAdjustment = false;
      _message = 'Đang nhận diện khuôn mặt…';
    });
    try {
      final photo = await camera.takePicture();
      final Uint8List bytes;
      try {
        bytes = await photo.readAsBytes();
      } finally {
        try {
          await File(photo.path).delete();
        } on FileSystemException {
          /* Camera cache may already be removed. */
        }
      }
      if (!mounted || generation != _generation) return;
      final result = await widget.onScan(bytes);
      if (!mounted || generation != _generation) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _busy = false;
        _succeeded = true;
        _needsAdjustment = false;
        _message = widget.successMessage;
      });
      _syncScanAnimation();
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (!mounted || generation != _generation) return;
      Navigator.of(context).pop<T>(result);
    } on ApiException catch (error) {
      if (!mounted || generation != _generation) return;
      final canRetry =
          widget.autoCapture &&
          _retryableFaceCodes.contains(error.code) &&
          _autoAttempts < _maxAutoAttempts;
      setState(() {
        _autoPaused = !canRetry;
        _needsAdjustment = true;
        _message = canRetry
            ? '${error.message} Đang tự động quét lại…'
            : error.message;
      });
      _syncScanAnimation();
      if (canRetry) {
        _scheduleAutoScan(const Duration(milliseconds: 1500));
      }
    } on CameraException {
      if (mounted && generation == _generation) {
        setState(() {
          _autoPaused = true;
          _needsAdjustment = true;
          _message = 'Không chụp được ảnh. Hãy thử lại.';
        });
        _syncScanAnimation();
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _autoPaused = true;
          _needsAdjustment = true;
          _message = 'Không xác thực được. Hãy kiểm tra kết nối và thử lại.';
        });
        _syncScanAnimation();
      }
    } finally {
      if (mounted && generation == _generation && !_succeeded) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _timer?.cancel();
      _scanAnim.stop();
      _generation++;
      final camera = _camera;
      _camera = null;
      unawaited(camera?.dispose());
      if (mounted) {
        setState(() {
          _busy = false;
          _opening = false;
          _message = 'Camera đã tạm dừng.';
        });
      }
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      unawaited(_initialize());
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _scanAnim.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_camera?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final camera = _camera;
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (widget.subtitle != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  widget.subtitle!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            SizedBox(
              height: 400,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: palette.surfaceSolid),
                    if (camera != null && camera.value.isInitialized)
                      Center(child: CameraPreview(camera)),
                    IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _scanAnim,
                        builder: (_, _) => CustomPaint(
                          painter: _FaceFramePainter(
                            color: _succeeded
                                ? const Color(0xFF22C55E)
                                : _needsAdjustment
                                ? const Color(0xFFF59E0B)
                                : MetaGymTheme.brandOrange,
                            scanProgress:
                                camera != null && !_succeeded && !_autoPaused
                                ? _scanAnim.value
                                : null,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 14,
                      left: 16,
                      right: 16,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _succeeded
                                ? const Color(0xDD14532D)
                                : _needsAdjustment
                                ? const Color(0xDD78350F)
                                : const Color(0xCC111318),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _succeeded
                                  ? const Color(0xFF22C55E)
                                  : _needsAdjustment
                                  ? const Color(0xFFF59E0B)
                                  : MetaGymTheme.brandOrange,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _succeeded
                                    ? Icons.check_circle_rounded
                                    : _needsAdjustment
                                    ? Icons.warning_amber_rounded
                                    : Icons.face_retouching_natural_rounded,
                                size: 16,
                                color: _succeeded
                                    ? const Color(0xFF4ADE80)
                                    : _needsAdjustment
                                    ? const Color(0xFFFBBF24)
                                    : MetaGymTheme.brandOrange,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _succeeded
                                      ? 'Xác thực thành công'
                                      : _busy
                                      ? 'Đang quét khuôn mặt…'
                                      : _needsAdjustment
                                      ? 'Điều chỉnh vị trí khuôn mặt'
                                      : camera == null
                                      ? 'Đang mở camera…'
                                      : 'Đưa khuôn mặt vào khung',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_succeeded)
                      ColoredBox(
                        color: const Color(0xB3071B10),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF22C55E),
                                  size: 84,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Thành công',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  widget.successMessage,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Color(0xFFD1FAE5),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (_busy)
                      const Positioned(
                        bottom: 16,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Semantics(
              liveRegion: true,
              child: Text(
                _message,
                textAlign: TextAlign.center,
                style: _succeeded
                    ? const TextStyle(
                        color: Color(0xFF22C55E),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 20),
            if (!_succeeded &&
                (!widget.autoCapture || camera == null || _autoPaused))
              FilledButton.icon(
                key: const Key('face-id-scan'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _busy || _opening
                    ? null
                    : camera == null
                    ? _initialize
                    : widget.autoCapture
                    ? _restartAutoScan
                    : _scan,
                icon: Icon(
                  camera == null ? Icons.videocam_outlined : Icons.face,
                ),
                label: Text(
                  _busy
                      ? 'Đang xác thực…'
                      : camera == null
                      ? 'Mở lại camera'
                      : widget.autoCapture
                      ? 'Thử lại'
                      : 'Quét khuôn mặt',
                ),
              ),
            if (!_succeeded)
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Hủy xác thực'),
              ),
          ],
        ),
      ),
    );
  }
}

class _FaceFramePainter extends CustomPainter {
  const _FaceFramePainter({required this.color, this.scanProgress});
  final Color color;
  final double? scanProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final oval = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.52),
      width: size.width * 0.68,
      height: size.height * 0.72,
    );
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(oval);
    canvas.drawPath(mask, Paint()..color = Colors.black.withValues(alpha: 0.55));

    if (scanProgress != null) {
      canvas.save();
      canvas.clipPath(Path()..addOval(oval));
      final scanY = oval.top + oval.height * scanProgress!;
      final glowRect = Rect.fromLTRB(
        oval.left,
        scanY - 26,
        oval.right,
        scanY + 26,
      );
      canvas.drawRect(
        glowRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.35),
              color.withValues(alpha: 0),
            ],
          ).createShader(glowRect),
      );
      canvas.drawLine(
        Offset(oval.left, scanY),
        Offset(oval.right, scanY),
        Paint()
          ..color = color.withValues(alpha: 0.95)
          ..strokeWidth = 2.5,
      );
      canvas.restore();
    }

    canvas.drawOval(
      oval,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );

    // 4 biometric corner brackets around the oval.
    final frame = oval.inflate(10);
    const corner = 24.0;
    final bracketPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    void drawCorner(Offset origin, double dx, double dy) {
      canvas.drawLine(origin, origin.translate(dx * corner, 0), bracketPaint);
      canvas.drawLine(origin, origin.translate(0, dy * corner), bracketPaint);
    }

    drawCorner(frame.topLeft, 1, 1);
    drawCorner(frame.topRight, -1, 1);
    drawCorner(frame.bottomLeft, 1, -1);
    drawCorner(frame.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(_FaceFramePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.scanProgress != scanProgress;
}
