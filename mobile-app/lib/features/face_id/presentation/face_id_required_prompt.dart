import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_settings_page.dart';

/// Popup bắt buộc đăng ký khuôn mặt khi hội viên đã có gói tập nhưng chưa thiết lập Face ID.
Future<bool> showFaceIdRequiredDialog(
  BuildContext context, {
  String? paymentId,
  String? planName,
}) async {
  final palette = MetaGymTheme.paletteOf(context);
  final isLight = MetaGymTheme.isLightPalette(context);

  final enrolled = await MetaGymNavigation.showDialogOnce<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _FaceIdRequiredDialog(
      paymentId: paymentId,
      planName: planName,
      palette: palette,
      isLight: isLight,
    ),
  );

  return enrolled == true;
}

class _FaceIdRequiredDialog extends StatefulWidget {
  const _FaceIdRequiredDialog({
    required this.palette,
    required this.isLight,
    this.paymentId,
    this.planName,
  });

  final MetaGymPalette palette;
  final bool isLight;
  final String? paymentId;
  final String? planName;

  @override
  State<_FaceIdRequiredDialog> createState() => _FaceIdRequiredDialogState();
}

class _FaceIdRequiredDialogState extends State<_FaceIdRequiredDialog> {
  bool _opening = false;

  Future<void> _openEnrollment() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final registered = await openFaceIdEnrollment(
        context,
        paymentId: widget.paymentId,
      );
      if (!mounted) return;
      if (registered == true) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _opening = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final isLight = widget.isLight;
    const accent = MetaGymTheme.brandOrange;
    final planLabel = widget.planName?.trim();

    return PopScope(
      canPop: false,
      child: Dialog(
        key: const Key('face-id-required-dialog'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isLight
                      ? [
                          Colors.white.withValues(alpha: 0.96),
                          const Color(0xFFFFF8F2),
                        ]
                      : const [Color(0xF2271D19), Color(0xF516110F)],
                ),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: isLight
                      ? palette.borderSolid
                      : const Color(0x47FFE8D6),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: isLight ? 0.14 : 0.56,
                    ),
                    blurRadius: 34,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: -46,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        width: 190,
                        height: 112,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              accent.withValues(alpha: isLight ? 0.14 : 0.24),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: accent.withValues(
                                alpha: isLight ? 0.08 : 0.10,
                              ),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.18),
                              ),
                            ),
                            child: Center(
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      accent.withValues(
                                        alpha: isLight ? 0.20 : 0.30,
                                      ),
                                      accent.withValues(
                                        alpha: isLight ? 0.10 : 0.14,
                                      ),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.48),
                                    width: 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: accent.withValues(alpha: 0.24),
                                      blurRadius: 14,
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: const MetaGymSvgIcon(
                                  MetaGymIcons.authFaceId,
                                  size: 24,
                                  fallbackIcon: Icons.face_rounded,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(
                                alpha: isLight ? 0.10 : 0.16,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.34),
                              ),
                            ),
                            child: Text(
                              'BẮT BUỘC · XÁC THỰC HỘI VIÊN',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.45,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Đăng ký Face ID ngay',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Tài khoản của bạn đã có gói tập nhưng chưa đăng ký khuôn mặt. Vui lòng hoàn tất đăng ký để điểm danh tại phòng gym và sử dụng ứng dụng.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                        if (planLabel != null && planLabel.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: palette.metricPanelBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: palette.metricPanelBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.verified_rounded,
                                  size: 16,
                                  color: MetaGymTheme.progressGreen,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    planLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'Đang có gói',
                                  style: TextStyle(
                                    color: MetaGymTheme.progressGreen,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        Container(
                          height: 50,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(15),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(
                                  alpha: isLight ? 0.24 : 0.30,
                                ),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: FilledButton.icon(
                            key: const Key('face-id-required-enroll-btn'),
                            onPressed: _opening ? null : _openEnrollment,
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            icon: const Icon(Icons.face_rounded, size: 20),
                            label: Text(
                              _opening
                                  ? 'Đang mở đăng ký…'
                                  : 'Đăng ký khuôn mặt ngay',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
