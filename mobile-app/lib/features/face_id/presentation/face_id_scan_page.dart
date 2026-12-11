import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';

class FaceIdScanPage<T> extends StatefulWidget {
  const FaceIdScanPage({
    super.key,
    required this.title,
    required this.onScan,
    this.subtitle,
    this.successMessage = 'Xác thực khuôn mặt thành công!',
    this.autoCapture = true,
    this.compactSuccess = false,
    this.autoCloseSuccess = true,
  });
  final String title;
  final String? subtitle;
  final String successMessage;
  final bool autoCapture;
  final bool compactSuccess;
  final bool autoCloseSuccess;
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
  Timer? _successTimer;
  VoidCallback? _completeSuccess;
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
        _scheduleAutoScan(const Duration(milliseconds: 500));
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
      _message = 'Đang xác thực và đối chiếu khuôn mặt…';
    });
    try {
      final photo = await camera.takePicture();
      final Uint8List bytes;
      try {
        bytes = await photo.readAsBytes();
      } finally {
        unawaited(_deleteCapture(photo.path));
      }
      if (!mounted || generation != _generation) return;
      final result = await widget.onScan(bytes);
      if (!mounted || generation != _generation) return;
      unawaited(HapticFeedback.mediumImpact());
      void complete() {
        if (!mounted ||
            _completeSuccess == null ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        _completeSuccess = null;
        _successTimer?.cancel();
        Navigator.of(context).pop<T>(result);
      }

      setState(() {
        _completeSuccess = complete;
        _busy = false;
        _succeeded = true;
        _needsAdjustment = false;
        _message = widget.successMessage;
      });
      _syncScanAnimation();
      if (widget.autoCloseSuccess) {
        _successTimer = Timer(const Duration(milliseconds: 1600), complete);
      }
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
        _scheduleAutoScan(const Duration(milliseconds: 900));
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

  Future<void> _deleteCapture(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // The camera cache may already have removed the file.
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
          if (!_succeeded) _message = 'Camera đã tạm dừng.';
        });
      }
    } else if (state == AppLifecycleState.resumed &&
        _camera == null &&
        !_succeeded) {
      unawaited(_initialize());
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _successTimer?.cancel();
    _scanAnim.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_camera?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final colors = MetaGymColors.of(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600
        ? MetaGymTheme.tabletGutter
        : MetaGymTheme.pageGutter;
    final camera = _camera;
    final compactSuccess = _succeeded && widget.compactSuccess;
    final frameColor = _succeeded && !compactSuccess
        ? palette.success
        : _needsAdjustment
        ? palette.warning
        : MetaGymTheme.brandOrange;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: palette.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const MetaGymBackground(),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
                    child: Row(
                      children: [
                        MetaGymCircleIconButton(
                          svgAsset: MetaGymIcons.commonBack,
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Quay lại',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        4,
                        gutter,
                        MediaQuery.paddingOf(context).bottom + 32,
                      ),
                      children: [
                        if (widget.subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Text(
                              widget.subtitle!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            ),
                          ),
                        Container(
                          height: 400,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: frameColor.withValues(alpha: 0.45),
                              width: 1.2,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(23),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: palette.surfaceSolid),
                                if (camera != null &&
                                    camera.value.isInitialized)
                                  Center(child: CameraPreview(camera)),
                                IgnorePointer(
                                  child: AnimatedBuilder(
                                    animation: _scanAnim,
                                    builder: (_, _) => CustomPaint(
                                      painter: _FaceFramePainter(
                                        color: frameColor,
                                        scanProgress:
                                            camera != null &&
                                                !_succeeded &&
                                                !_autoPaused
                                            ? _scanAnim.value
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                                if (!compactSuccess)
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
                                          color: colors.overlayGlass,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          border: Border.all(
                                            color: frameColor.withValues(
                                              alpha: 0.72,
                                            ),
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
                                                  : Icons
                                                        .face_retouching_natural_rounded,
                                              size: 16,
                                              color: frameColor,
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
                                                style: TextStyle(
                                                  color: isLight
                                                      ? palette.textPrimary
                                                      : Colors.white,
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
                                if (compactSuccess)
                                  Positioned.fill(
                                    child: Center(
                                      child: TweenAnimationBuilder<double>(
                                        duration:
                                            MediaQuery.disableAnimationsOf(
                                              context,
                                            )
                                            ? Duration.zero
                                            : const Duration(milliseconds: 240),
                                        tween: Tween(begin: 0, end: 1),
                                        curve: Curves.easeOutCubic,
                                        builder: (_, progress, child) =>
                                            Opacity(
                                              opacity: progress,
                                              child: Transform.scale(
                                                scale: 0.92 + 0.08 * progress,
                                                child: child,
                                              ),
                                            ),
                                        child: Semantics(
                                          liveRegion: true,
                                          child: Material(
                                            color: palette.surfaceSolid,
                                            elevation: 6,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                              side: BorderSide(
                                                color: palette.success
                                                    .withValues(alpha: 0.4),
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: InkWell(
                                              key: const Key('face-id-success'),
                                              onTap: _completeSuccess,
                                              child: SizedBox.square(
                                                dimension: 184,
                                                child: Padding(
                                                  padding: const EdgeInsets.all(
                                                    20,
                                                  ),
                                                  child: Column(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    children: [
                                                      Icon(
                                                        Icons
                                                            .check_circle_rounded,
                                                        size: 48,
                                                        color: palette.success,
                                                      ),
                                                      const SizedBox(
                                                        height: 16,
                                                      ),
                                                      Text(
                                                        widget.successMessage,
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: TextStyle(
                                                          color: palette
                                                              .textPrimary,
                                                          fontSize: 14,
                                                          height: 1.4,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                else if (_succeeded)
                                  ColoredBox(
                                    color: colors.overlayGlass.withValues(
                                      alpha: 0.86,
                                    ),
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 24,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.check_circle_rounded,
                                              color: palette.success,
                                              size: 80,
                                            ),
                                            const SizedBox(height: 12),
                                            Text(
                                              'Thành công',
                                              style: TextStyle(
                                                color: isLight
                                                    ? palette.textPrimary
                                                    : Colors.white,
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              widget.successMessage,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: palette.success,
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
                                        child: CircularProgressIndicator(
                                          strokeWidth: 3,
                                          color: MetaGymTheme.brandOrange,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (!compactSuccess)
                          MetaGymGlassCard(
                            solid: false,
                            borderColor: _succeeded
                                ? palette.success.withValues(alpha: 0.45)
                                : _needsAdjustment
                                ? palette.warning.withValues(alpha: 0.45)
                                : null,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _message,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _succeeded
                                      ? palette.success
                                      : _needsAdjustment
                                      ? palette.warning
                                      : palette.textPrimary,
                                  fontSize: 14,
                                  fontWeight: _succeeded
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        if (!_succeeded &&
                            (!widget.autoCapture ||
                                camera == null ||
                                _autoPaused)) ...[
                          FilledButton.icon(
                            key: const Key('face-id-scan'),
                            style: FilledButton.styleFrom(
                              backgroundColor: MetaGymTheme.brandOrange,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _busy || _opening
                                ? null
                                : camera == null
                                ? _initialize
                                : widget.autoCapture
                                ? _restartAutoScan
                                : _scan,
                            icon: Icon(
                              camera == null
                                  ? Icons.videocam_outlined
                                  : Icons.face_rounded,
                              size: 20,
                            ),
                            label: Text(
                              _busy
                                  ? 'Đang xác thực…'
                                  : camera == null
                                  ? 'Mở lại camera'
                                  : widget.autoCapture
                                  ? 'Thử lại'
                                  : 'Quét khuôn mặt',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (!_succeeded)
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: palette.textSecondary,
                              backgroundColor: palette.metricPanelBg,
                              side: BorderSide(
                                color: palette.metricPanelBorder,
                              ),
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text(
                              'Hủy xác thực',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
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
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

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
