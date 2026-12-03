import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_tap.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_shared_widgets.dart';

/// Màn hình **Thông tin tài khoản (Coach)** tách biệt khỏi Hồ sơ chuyên môn công khai:
/// - Card 1 ([MetaGymHeroGlassCard]): Ảnh đại diện Coach Gold + tên trực tiếp + vai trò/trạng thái + 2 ô chỉ số vận hành
/// - Card 2 ([MetaGymGlassCard] solid Level 1): Email đăng nhập (chỉ đọc + sao chép), Họ và tên, Số điện thoại
/// - Card 3 ([MetaGymGlassCard] solid Level 1): Lối tắt tới Hồ sơ chuyên môn công khai & Bảo mật tài khoản
/// - Thanh CTA đáy trong suốt ([ProfileSubPageScaffold]): `Lưu thông tin tài khoản` (`PATCH /users/me` `coachSchema`).
class CoachAccountInfoPage extends StatefulWidget {
  const CoachAccountInfoPage({
    required this.fullName,
    required this.email,
    required this.phone,
    required this.status,
    required this.initials,
    required this.avatarBytes,
    required this.allowedPhotos,
    required this.accessMode,
    required this.onSave,
    required this.onRequestPermission,
    required this.onLoadNativePhotos,
    required this.onShowToast,
    this.activeMemberCount,
    this.experienceYears = 0,
    this.onOpenProfessionalProfile,
    this.onOpenSecurity,
    super.key,
  });

  final String fullName;
  final String email;
  final String phone;
  final String status;
  final String initials;
  final Uint8List? avatarBytes;
  final List<Uint8List> allowedPhotos;
  final PhotoAccessMode accessMode;
  final int? activeMemberCount;
  final int experienceYears;
  final Future<bool> Function(
    Map<String, dynamic> patch,
    Uint8List? newAvatar,
    List<Uint8List> newAllowedPhotos,
    PhotoAccessMode newAccessMode,
  )
  onSave;
  final Future<PhotoAccessMode> Function() onRequestPermission;
  final Future<List<Uint8List>> Function() onLoadNativePhotos;
  final void Function(String message, {bool isError}) onShowToast;
  final VoidCallback? onOpenProfessionalProfile;
  final VoidCallback? onOpenSecurity;

  @override
  State<CoachAccountInfoPage> createState() => _CoachAccountInfoPageState();
}

class _CoachAccountInfoPageState extends State<CoachAccountInfoPage> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.fullName,
  );
  late final TextEditingController _phoneCtrl = TextEditingController(
    text: widget.phone,
  );
  late Uint8List? _avatar = widget.avatarBytes;
  late List<Uint8List> _allowedPhotos = List<Uint8List>.from(
    widget.allowedPhotos,
  );
  late PhotoAccessMode _accessMode = widget.accessMode;
  final ImagePicker _imagePicker = ImagePicker();
  bool _isSaving = false;
  String? _nameError;
  String? _phoneError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  String get _liveDisplayName {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return 'Huấn luyện viên Meta Gym';
  }

  String get _liveInitials {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isEmpty) return widget.initials;
    final parts = trimmed.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return trimmed.substring(0, trimmed.length >= 2 ? 2 : 1).toUpperCase();
  }

  Future<void> _openAvatarActionSheet() async {
    final action = await showProfileAvatarPickerSheet(
      context,
      accessMode: _accessMode,
      hasCustomAvatar: _avatar != null,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case ProfileAvatarAction.camera:
        await _pickFromCamera();
      case ProfileAvatarAction.gallery:
        await _handleGalleryUpload();
      case ProfileAvatarAction.remove:
        setState(() => _avatar = null);
        widget.onShowToast('Đã gỡ ảnh đại diện hiện tại');
    }
  }

  Future<void> _pickFromCamera() async {
    try {
      final file = await _imagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() => _avatar = bytes);
      }
    } catch (_) {
      widget.onShowToast(
        'Không thể mở máy ảnh trên thiết bị. Vui lòng kiểm tra quyền ứng dụng.',
        isError: true,
      );
    }
  }

  Future<void> _handleGalleryUpload() async {
    final chosenMode = await widget.onRequestPermission();
    if (!mounted) return;
    setState(() => _accessMode = chosenMode);

    if (chosenMode == PhotoAccessMode.denied) {
      setState(() => _allowedPhotos = []);
      widget.onShowToast('Đã từ chối quyền truy cập ảnh', isError: true);
      return;
    }

    try {
      if (chosenMode == PhotoAccessMode.selectedOnly) {
        final nativePhotos = await widget.onLoadNativePhotos();
        if (nativePhotos.isNotEmpty) {
          if (mounted) {
            setState(() {
              _allowedPhotos = nativePhotos;
              _avatar = nativePhotos.first;
            });
          }
          return;
        }
        final files = await _imagePicker.pickMultiImage(
          maxWidth: 800,
          maxHeight: 800,
          imageQuality: 85,
        );
        if (files.isEmpty) return;
        final pickedBytesList = <Uint8List>[];
        for (final f in files) {
          pickedBytesList.add(await f.readAsBytes());
        }
        if (mounted) {
          setState(() {
            _allowedPhotos = pickedBytesList;
            _avatar = pickedBytesList.first;
          });
        }
      } else {
        final file = await _imagePicker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 800,
          maxHeight: 800,
          imageQuality: 85,
        );
        if (file == null) return;
        final bytes = await file.readAsBytes();
        if (mounted) {
          setState(() => _avatar = bytes);
        }
      }
    } catch (_) {
      widget.onShowToast(
        'Không thể mở thư viện ảnh trên thiết bị. Vui lòng kiểm tra quyền ứng dụng.',
        isError: true,
      );
    }
  }

  Future<void> _copyEmail() async {
    final email = widget.email.trim();
    if (email.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: email));
    if (mounted) {
      widget.onShowToast('Đã sao chép email đăng nhập');
    }
  }

  Future<void> _handleSave() async {
    final trimmedName = _nameCtrl.text.trim();
    final trimmedPhone = _phoneCtrl.text.trim();

    String? nextNameError;
    if (trimmedName.length < 2) {
      nextNameError = 'Họ và tên cần ít nhất 2 ký tự';
    } else if (trimmedName.length > 120) {
      nextNameError = 'Họ và tên tối đa 120 ký tự';
    }

    String? nextPhoneError;
    if (trimmedPhone.length > 20) {
      nextPhoneError = 'Số điện thoại tối đa 20 ký tự';
    }

    if (nextNameError != null || nextPhoneError != null) {
      setState(() {
        _nameError = nextNameError;
        _phoneError = nextPhoneError;
      });
      widget.onShowToast(
        nextNameError ?? nextPhoneError!,
        isError: true,
      );
      return;
    }

    setState(() {
      _nameError = null;
      _phoneError = null;
      _isSaving = true;
    });

    final patch = <String, dynamic>{
      'fullName': trimmedName,
      'phone': trimmedPhone.isEmpty ? null : trimmedPhone,
    };

    final ok = await widget.onSave(patch, _avatar, _allowedPhotos, _accessMode);
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (ok) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    final isActive = widget.status == 'ACTIVE';
    final statusColor = isActive ? colors.success : colors.warning;
    final statusLabel = isActive
        ? '● Đang nhận lịch'
        : '● Tạm ngưng nhận lịch';
    final emailDisplay = widget.email.trim().isEmpty
        ? 'Chưa cập nhật email'
        : widget.email.trim();

    return ProfileSubPageScaffold(
      eyebrow: 'Tài khoản huấn luyện viên',
      title: 'Thông tin tài khoản',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Card 1: Thẻ Định danh & Ảnh đại diện (Warm Smoked Glass)
          MetaGymHeroGlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Semantics(
                      button: true,
                      label: 'Đổi ảnh đại diện',
                      child: InkWell(
                        key: const Key('coach-account-avatar-btn'),
                        onTap: _openAvatarActionSheet,
                        customBorder: const CircleBorder(),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                color: MetaGymTheme.coachAvatarBackground,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: MetaGymTheme.brandOrangeAccessible,
                                  width: 1.8,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x33000000),
                                    blurRadius: 10,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: _avatar != null
                                  ? ClipOval(
                                      child: Image.memory(
                                        _avatar!,
                                        width: 68,
                                        height: 68,
                                        fit: BoxFit.cover,
                                      ),
                                    )
                                  : Text(
                                      _liveInitials,
                                      style: const TextStyle(
                                        color: MetaGymTheme.coachAvatarForeground,
                                        fontSize: 21,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                            ),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: MetaGymTheme.brandOrangeAccessible,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.surface,
                                    width: 2,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const MetaGymIcon(
                                  MetaGymIcons.commonCamera,
                                  size: 13,
                                  color: MetaGymTheme.onPrimary,
                                  adaptForLightMode: false,
                                  excludeFromSemantics: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _liveDisplayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.chipActiveBg,
                                  borderRadius: BorderRadius.circular(
                                    MetaGymTheme.radiusFull,
                                  ),
                                  border: Border.all(
                                    color: MetaGymTheme.brandOrangeAccessible
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Text(
                                  'Huấn luyện viên',
                                  style: TextStyle(
                                    color: colors.primaryText,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(
                                    MetaGymTheme.radiusFull,
                                  ),
                                  border: Border.all(
                                    color: statusColor.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Text(
                                  statusLabel,
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          MetaGymTap(
                            onTap: _openAvatarActionSheet,
                            borderRadius: BorderRadius.circular(10),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.metricPanelBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: colors.metricPanelBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const MetaGymIcon(
                                      MetaGymIcons.mediaGallery,
                                      size: 16,
                                      excludeFromSemantics: true,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'Đổi ảnh đại diện',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: colors.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: MetaGymMetricPanel(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Học viên phụ trách',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${widget.activeMemberCount ?? 0}/8',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MetaGymMetricPanel(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Kinh nghiệm',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                widget.experienceYears > 0
                                    ? '${widget.experienceYears} năm'
                                    : 'Chưa cập nhật',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: widget.experienceYears > 0
                                      ? 17
                                      : 13.5,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_allowedPhotos.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Divider(height: 1, color: colors.border),
                  const SizedBox(height: 10),
                  Text(
                    'Ảnh đã cấp quyền trên thiết bị:',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 52,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _allowedPhotos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final photoBytes = _allowedPhotos[i];
                        final isSelected = _avatar == photoBytes;
                        return GestureDetector(
                          onTap: () => setState(() => _avatar = photoBytes),
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? MetaGymTheme.brandOrangeAccessible
                                    : colors.border,
                                width: isSelected ? 2 : 1,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(
                                photoBytes,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Card 2: Thông tin định danh & Liên hệ (Solid Level 1)
          MetaGymGlassCard(
            solid: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const MetaGymIcon(
                      MetaGymIcons.settingPersonalInfo,
                      size: MetaGymIconSize.sm,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Thông tin định danh & Liên hệ',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Email đăng nhập (chỉ đọc + nút sao chép 48x48)
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Email đăng nhập',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.success.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(
                          MetaGymTheme.radiusFull,
                        ),
                      ),
                      child: Text(
                        'Cố định',
                        style: TextStyle(
                          color: colors.success,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                  decoration: BoxDecoration(
                    color: colors.metricPanelBg,
                    borderRadius: BorderRadius.circular(
                      MetaGymTheme.radiusInput,
                    ),
                    border: Border.all(color: colors.metricPanelBorder),
                  ),
                  child: Row(
                    children: [
                      const MetaGymIcon(
                        MetaGymIcons.commEmail,
                        size: MetaGymIconSize.xs,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          emailDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (widget.email.trim().isNotEmpty)
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: IconButton(
                            key: const Key('coach-account-copy-email-btn'),
                            tooltip: 'Sao chép email',
                            onPressed: _copyEmail,
                            icon: MetaGymSvgIcon(
                              MetaGymIcons.commonCopy,
                              size: 18,
                              color: colors.textSecondary,
                              fallbackIcon: Icons.copy_rounded,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                ProfileLabeledTextField(
                  key: const Key('coach-account-name-field'),
                  controller: _nameCtrl,
                  label: 'Họ và tên',
                  hintText: 'Nhập họ và tên hiển thị',
                  leadingSvg: MetaGymIcons.settingPersonalInfo,
                  onChanged: (_) => setState(() => _nameError = null),
                ),
                if (_nameError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _nameError!,
                    style: TextStyle(
                      color: colors.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                ProfileLabeledTextField(
                  key: const Key('coach-account-phone-field'),
                  controller: _phoneCtrl,
                  label: 'Số điện thoại',
                  hintText: '0909 123 456',
                  leadingSvg: MetaGymIcons.callAudioBadge,
                  keyboardType: TextInputType.phone,
                  tabularFigures: true,
                  onChanged: (_) {
                    if (_phoneError != null) {
                      setState(() => _phoneError = null);
                    }
                  },
                ),
                if (_phoneError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _phoneError!,
                    style: TextStyle(
                      color: colors.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (widget.onOpenProfessionalProfile != null ||
              widget.onOpenSecurity != null) ...[
            const SizedBox(height: 14),
            MetaGymGlassCard(
              solid: true,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Liên kết nhanh',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (widget.onOpenProfessionalProfile != null)
                    _QuickLinkRow(
                      key: const Key('coach-account-open-pro-btn'),
                      svgAsset: MetaGymIcons.coachAchievement,
                      title: 'Hồ sơ chuyên môn công khai',
                      subtitle:
                          'Chuyên môn, bằng cấp & giới thiệu với Hội viên',
                      onTap: widget.onOpenProfessionalProfile!,
                    ),
                  if (widget.onOpenProfessionalProfile != null &&
                      widget.onOpenSecurity != null)
                    Divider(height: 1, color: colors.border),
                  if (widget.onOpenSecurity != null)
                    _QuickLinkRow(
                      key: const Key('coach-account-open-security-btn'),
                      svgAsset: MetaGymIcons.settingSecurityShield,
                      title: 'Bảo mật & Đổi mật khẩu',
                      subtitle:
                          'Mật khẩu đăng nhập & xác thực sinh trắc học',
                      onTap: widget.onOpenSecurity!,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      bottomBar: SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton(
          key: const Key('coach-account-save-btn'),
          onPressed: _isSaving ? null : _handleSave,
          style: FilledButton.styleFrom(
            backgroundColor: MetaGymTheme.brandOrangeAccessible,
            foregroundColor: MetaGymTheme.onPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusInput),
            ),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(_isSaving ? 'Đang lưu...' : 'Lưu thông tin tài khoản'),
        ),
      ),
    );
  }
}

class _QuickLinkRow extends StatelessWidget {
  const _QuickLinkRow({
    required this.svgAsset,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final String svgAsset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MetaGymColors.of(context);
    return MetaGymTap(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              MetaGymIcon(
                svgAsset,
                size: MetaGymIconSize.sm,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const MetaGymSvgIcon(
                MetaGymIcons.commonChevronRight,
                size: 18,
                fallbackIcon: Icons.chevron_right_rounded,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
