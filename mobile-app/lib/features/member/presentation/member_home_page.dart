import 'dart:async';

import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_bottom_nav.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_conversations_page.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_required_prompt.dart';
import 'package:meta_gym_app/features/member/presentation/member_dashboard_view.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/messaging/presentation/conversations_page.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_page.dart';
import 'package:meta_gym_app/features/training/presentation/member_training_hub_page.dart';
import 'package:provider/provider.dart';

class MemberHomePage extends StatefulWidget {
  const MemberHomePage({super.key});

  @override
  State<MemberHomePage> createState() => _MemberHomePageState();
}

class _MemberHomePageState extends State<MemberHomePage>
    with WidgetsBindingObserver {
  int _index = 0;
  bool _checkingFaceId = false;
  bool _showingFaceIdPrompt = false;
  String? _checkedUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_checkRequiredFaceIdEnrollment());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.read<SessionController>().user?.id;
    if (userId != null && userId.isNotEmpty && userId != _checkedUserId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_checkRequiredFaceIdEnrollment());
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_checkRequiredFaceIdEnrollment(forceRecheck: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkRequiredFaceIdEnrollment({
    bool forceRecheck = false,
  }) async {
    if (!FaceIdApi.supported || _checkingFaceId || _showingFaceIdPrompt) {
      return;
    }
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final user = context.read<SessionController>().user;
    if (user == null || user.role != UserRole.member) return;
    if (!forceRecheck && _checkedUserId == user.id) return;

    ApiClient? apiClient;
    MembershipController? membershipController;
    try {
      apiClient = context.read<ApiClient>();
    } catch (_) {
      return;
    }
    try {
      membershipController = context.read<MembershipController>();
    } catch (_) {}

    _checkingFaceId = true;
    try {
      if (membershipController != null &&
          membershipController.memberships.isEmpty &&
          !membershipController.isLoading) {
        try {
          await membershipController.load();
        } catch (_) {}
      }
      final status = await FaceIdApi(apiClient).status();
      if (!mounted) return;

      Membership? activeMembership;
      final memberships = membershipController?.memberships ?? const [];
      for (final item in memberships) {
        if (item.status == 'ACTIVE' || item.status == 'SCHEDULED') {
          activeMembership = item;
          break;
        }
      }

      final hasPackage =
          activeMembership != null || status.hasMembership || status.canEnroll;
      final missingFaceId = !status.enrolled && !status.needsAdminUpdate;

      if (!hasPackage || !missingFaceId) {
        _checkedUserId = user.id;
        return;
      }

      final paymentId =
          status.enrollmentPaymentId ?? activeMembership?.sourcePaymentId;
      _showingFaceIdPrompt = true;
      try {
        final enrolled = await showFaceIdRequiredDialog(
          context,
          paymentId: paymentId,
          planName: activeMembership?.planName,
        );
        if (enrolled && mounted) {
          _checkedUserId = user.id;
        }
      } finally {
        _showingFaceIdPrompt = false;
      }
    } catch (_) {
      // Không chặn màn hình chính khi mạng tạm gián đoạn; lần mở/resume sau sẽ kiểm tra lại.
    } finally {
      _checkingFaceId = false;
    }
  }

  void _openAiWorkspace() {
    unawaited(
      MetaGymNavigation.pushOnce<void>(
        context,
        MetaGymAiLaunchRoute<void>(builder: (_) => const AiConversationsPage()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.watch<SessionController>().user?.id ?? '';
    final bottomPadding = MetaGymBottomNav.contentBottomPadding(context);

    // 5 tabs in exact order: Trang chủ · Tập luyện · AI · Tin nhắn · Hồ sơ
    final pages = [
      MemberDashboardView(
        onNavigateTab: (index) {
          if (index == 2) {
            _openAiWorkspace();
            return;
          }
          setState(() => _index = index);
        },
        bottomPadding: bottomPadding,
      ),
      MemberTrainingHubPage(
        bottomPadding: bottomPadding,
        isActive: _index == 1,
      ),
      const SizedBox.shrink(),
      ConversationsPage(
        currentUserId: currentUserId,
        bottomPadding: bottomPadding,
        isActive: _index == 3,
      ),
      ProfilePage(bottomPadding: bottomPadding),
    ];

    return RepaintBoundary(
      child: Scaffold(
        extendBody: true,
        backgroundColor: MetaGymTheme.paletteOf(context).canvas,
        body: IndexedStack(index: _index, children: pages),
        bottomNavigationBar: MetaGymBottomNav(
          currentIndex: _index,
          warmGlass: true,
          onTap: (value) {
            if (value == 2) {
              _openAiWorkspace();
              return;
            }
            if (value == _index) return;
            setState(() => _index = value);
            if (value == 0) {
              try {
                unawaited(
                  context.read<MembershipController>().refreshPlansSilently(),
                );
              } catch (_) {}
            }
          },
        ),
      ),
    );
  }
}
