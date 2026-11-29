import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/app/feature_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_3d_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_bottom_nav.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_conversations_page.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_requests_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_v2_api.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_member_detail_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_notifications_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_offers_page.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/notifications/presentation/notifications_controller.dart';
import 'package:meta_gym_app/features/messaging/presentation/conversations_page.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_page.dart';
import 'package:meta_gym_app/features/sessions/data/coach_sessions_service.dart';
import 'package:meta_gym_app/features/sessions/domain/training_session.dart';
import 'package:provider/provider.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';

const int _coachHardMemberCap = 8;

const List<String> _weekdayShortLabels = <String>[
  'T2',
  'T3',
  'T4',
  'T5',
  'T6',
  'T7',
  'CN',
];

const List<String> _defaultSlotStarts = <String>[
  '07:30',
  '09:00',
  '10:30',
  '12:00',
  '14:00',
  '15:30',
  '17:30',
  '19:00',
];

DateTime _toGymLocal(DateTime time) =>
    time.toUtc().add(const Duration(hours: 7));

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _formatSlotClock(DateTime time) =>
    '${_twoDigits(time.hour)}:${_twoDigits(time.minute)}';

String _formatIsoDate(DateTime time) =>
    '${time.year}-${_twoDigits(time.month)}-${_twoDigits(time.day)}';

T? _tryReadProvider<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// Không gian làm việc chính của Huấn luyện viên (Coach),
/// đồng bộ Futuristic Performance Glass với `MemberDashboardView`.
class CoachHomePage extends StatefulWidget {
  const CoachHomePage({
    this.useSolidGlassFallback = false,
    this.previewMode = false,
    super.key,
  });

  final bool useSolidGlassFallback;
  final bool previewMode;

  @override
  State<CoachHomePage> createState() => _CoachHomePageState();
}

class _CoachHomePageState extends State<CoachHomePage> {
  int _index = 0;
  int _workHubInitialTab = 0;
  final Set<int> _visitedTabs = {0};

  bool _initialized = false;
  bool _isLoading = true;
  bool _isMutating = false;
  String? _loadError;
  _CoachSnapshot _snapshot = _CoachSnapshot.empty();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MetaGymBackground.precache(context);
    if (!_initialized) {
      _initialized = true;
      _loadCoachData();
    }
  }

  bool _canQueryCoachV2Api(
    ApiClient? apiClient,
    CoachSessionsService? sessionsService,
    CoachRequestsService? requestsService,
    CoachMembersService? membersService,
  ) {
    if (apiClient == null) return false;
    final hasMockService =
        (sessionsService != null && sessionsService is! CoachSessionsApi) ||
        (requestsService != null && requestsService is! CoachRequestsApi) ||
        (membersService != null && membersService is! CoachMembersApi);
    return !hasMockService;
  }

  Future<void> _loadCoachData() async {
    if (widget.previewMode) {
      if (!mounted) return;
      setState(() {
        _snapshot = _CoachSnapshot.preview();
        _isLoading = false;
        _loadError = null;
      });
      return;
    }

    final coachId =
        _tryReadProvider<SessionController>(context)?.user?.id ?? '';
    final requestsService = _tryReadProvider<CoachRequestsService>(context);
    final membersService = _tryReadProvider<CoachMembersService>(context);
    final sessionsService = _tryReadProvider<CoachSessionsService>(context);
    final apiClient = _tryReadProvider<ApiClient>(context);
    final useV2Api = _canQueryCoachV2Api(
      apiClient,
      sessionsService,
      requestsService,
      membersService,
    );

    CoachProfile? profile;
    List<CoachMemberSummary> members = const [];
    List<TrainingSession> trainingSessions = const [];
    List<CoachRecord> v2Bookings = const [];
    List<CoachRecord> notifications = const [];
    List<CoachRecord> offers = const [];
    List<CoachRecord> workDays = const [];
    List<CoachRecord> blocks = const [];
    Object? firstError;

    if (requestsService != null && coachId.isNotEmpty) {
      try {
        profile = await requestsService.getCoach(coachId);
      } catch (_) {
        // Fixtures without getCoach support should degrade silently.
      }
    }

    if (membersService != null) {
      try {
        members = await membersService.getMembers();
      } catch (error) {
        firstError ??= error;
      }
    }

    if (sessionsService != null) {
      try {
        trainingSessions = await sessionsService.getAll();
      } catch (error) {
        firstError ??= error;
      }
    }

    if (useV2Api) {
      final api = CoachV2Api(apiClient!);
      try {
        v2Bookings = await api.list('/coach-bookings');
        if (mounted) {
          final notificationsController =
              _tryReadProvider<NotificationsController>(context);
          if (notificationsController != null) {
            unawaited(
              notificationsController
                  .syncUpcomingBookings(v2Bookings)
                  .catchError((_) {}),
            );
          }
        }
      } catch (error) {
        firstError ??= error;
      }
      try {
        notifications = await api.list('/coach-notifications');
      } catch (_) {}
      try {
        offers = await api.list('/coach-packages');
      } catch (_) {}
      if (coachId.isNotEmpty) {
        try {
          final schedule = await api.get('/coaches/$coachId/work-slots');
          workDays = (schedule['days'] as List? ?? const [])
              .map((row) => Map<String, dynamic>.from(row as Map))
              .toList();
        } catch (_) {}
      }
      try {
        blocks = await api.list('/coach-bookings/blocks');
      } catch (_) {}
    }

    final memberNames = <String, String>{
      for (final member in members) member.memberId: member.memberFullName,
    };

    final mergedBookings = _mergeBookings(
      v2Bookings: v2Bookings,
      trainingSessions: trainingSessions,
      memberNames: memberNames,
    );

    final activeWorkWeekdays = <int>{
      for (final day in workDays)
        if ((day['weekday'] as num?) != null &&
            ((day['starts'] as List?)?.isNotEmpty ?? false))
          (day['weekday'] as num).toInt(),
    };

    final blockedKeys = <String>{
      for (final block in blocks)
        if (block['startsAt'] is String) block['startsAt'] as String,
    };

    if (!mounted) return;
    setState(() {
      _snapshot = _CoachSnapshot(
        profile: profile,
        members: members,
        bookings: mergedBookings,
        notifications: notifications,
        offers: offers,
        workDays: workDays,
        activeWorkWeekdays: activeWorkWeekdays.isEmpty && !useV2Api
            ? {1, 2, 3, 4, 5, 6}
            : activeWorkWeekdays,
        blocks: blocks,
        blockedSlotKeys: blockedKeys,
        hasLiveApi: useV2Api,
      );
      _isLoading = false;
      _loadError = firstError == null
          ? null
          : 'Không thể cập nhật toàn bộ dữ liệu. Kéo xuống để thử lại.';
    });
  }

  List<_CoachBookingEntry> _mergeBookings({
    required List<CoachRecord> v2Bookings,
    required List<TrainingSession> trainingSessions,
    required Map<String, String> memberNames,
  }) {
    final entries = <_CoachBookingEntry>[];
    for (final raw in v2Bookings) {
      final startsRaw = raw['startsAt'] as String? ?? '';
      final endsRaw = raw['endsAt'] as String?;
      final start = DateTime.tryParse(startsRaw);
      if (start == null) continue;
      final gymStart = _toGymLocal(start);
      final gymEnd = endsRaw != null && DateTime.tryParse(endsRaw) != null
          ? _toGymLocal(DateTime.parse(endsRaw))
          : gymStart.add(const Duration(minutes: 90));
      final memberName =
          (raw['memberName'] as String?)?.trim().isNotEmpty == true
          ? (raw['memberName'] as String).trim()
          : 'Hội viên';
      entries.add(
        _CoachBookingEntry(
          id: raw['id'] as String? ?? startsRaw,
          memberId: raw['memberId'] as String? ?? '',
          memberName: memberName,
          startsAt: start,
          gymStart: gymStart,
          gymEnd: gymEnd,
          focusTitle: 'Buổi tập 1:1 với Coach (90 phút)',
          status: raw['status'] as String? ?? 'BOOKED',
          isV2Booking: true,
        ),
      );
    }

    for (final session in trainingSessions) {
      final start = DateTime.tryParse(session.scheduledStartAt);
      if (start == null) continue;
      final gymStart = _toGymLocal(start);
      final endParsed = session.scheduledEndAt != null
          ? DateTime.tryParse(session.scheduledEndAt!)
          : null;
      final gymEnd = endParsed != null
          ? _toGymLocal(endParsed)
          : gymStart.add(const Duration(minutes: 90));
      final memberName =
          memberNames[session.memberId ?? ''] ?? 'Học viên Meta Gym';
      entries.add(
        _CoachBookingEntry(
          id: session.id,
          memberId: session.memberId ?? '',
          memberName: memberName,
          startsAt: start,
          gymStart: gymStart,
          gymEnd: gymEnd,
          focusTitle: session.title,
          status: session.status,
          isV2Booking: false,
        ),
      );
    }

    entries.sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return entries;
  }

  void _selectTab(int index) {
    if (index == _index) return;
    setState(() {
      _visitedTabs.add(index);
      _index = index;
    });
  }

  void _openWorkHubTab(int subTab) {
    setState(() {
      _workHubInitialTab = subTab;
      _visitedTabs.add(1);
      _index = 1;
    });
  }

  Future<void> _pushRouteAndReload(String path) async {
    await context.push(path);
    if (mounted) await _loadCoachData();
  }

  Future<void> _openNotificationsPage() async {
    final notificationsCtrl = _tryReadProvider<NotificationsController>(context);
    final api = _tryReadProvider<ApiClient>(context);
    if (notificationsCtrl == null && (api == null || !_snapshot.hasLiveApi)) {
      showCoachingSnackBar(
        context,
        'Thông báo Coach đồng bộ trực tiếp khi kết nối máy chủ.',
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const CoachNotificationsPage()),
    );
    if (!mounted) return;
    if (notificationsCtrl != null) {
      unawaited(notificationsCtrl.refresh());
    }
    await _loadCoachData();
  }

  Future<void> _openOffersPage() async {
    final coachId =
        _tryReadProvider<SessionController>(context)?.user?.id ?? '';
    final api = _tryReadProvider<ApiClient>(context);
    if (api == null || coachId.isEmpty) {
      showCoachingSnackBar(context, 'Chưa có thông tin tài khoản Coach.');
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => CoachOffersPage(coachId: coachId)),
    );
    if (mounted) await _loadCoachData();
  }

  Future<void> _completeBooking(_CoachBookingEntry entry) async {
    if (_isMutating) return;
    if (widget.previewMode) {
      setState(() {
        _snapshot = _snapshot.withBookingStatus(entry.id, 'COMPLETED');
      });
      showCoachingSnackBar(context, 'Đã hoàn tất buổi dạy.');
      return;
    }

    setState(() => _isMutating = true);
    try {
      if (entry.isV2Booking) {
        final apiClient = _tryReadProvider<ApiClient>(context);
        if (apiClient != null) {
          await CoachV2Api(apiClient)
              .patch('/coach-bookings/${entry.id}', {'action': 'COMPLETE'});
        }
      } else {
        final sessionsService = _tryReadProvider<CoachSessionsService>(context);
        if (sessionsService != null) {
          await sessionsService.update(entry.id, {'status': 'COMPLETED'});
        }
      }
      if (mounted) {
        await _loadCoachData();
        if (mounted) {
          showCoachingSnackBar(context, 'Đã đánh dấu hoàn thành buổi dạy.');
        }
      }
    } on ApiException catch (error) {
      if (mounted) showCoachingSnackBar(context, error.message);
    } catch (_) {
      if (mounted) {
        showCoachingSnackBar(context, 'Không cập nhật được trạng thái ca dạy.');
      }
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  Future<void> _cancelBooking(_CoachBookingEntry entry) async {
    if (_isMutating) return;
    final reason = await _askReasonDialog(
      title: 'Hủy buổi dạy',
      label: 'Lý do hủy buổi',
    );
    if (reason == null || !mounted) return;

    if (widget.previewMode) {
      setState(() {
        _snapshot = _snapshot.withBookingStatus(entry.id, 'CANCELLED');
      });
      showCoachingSnackBar(context, 'Đã hủy buổi dạy.');
      return;
    }

    setState(() => _isMutating = true);
    try {
      if (entry.isV2Booking) {
        final apiClient = _tryReadProvider<ApiClient>(context);
        if (apiClient != null) {
          await CoachV2Api(apiClient).patch('/coach-bookings/${entry.id}', {
            'action': 'CANCEL',
            'reason': reason,
          });
        }
      } else {
        final sessionsService = _tryReadProvider<CoachSessionsService>(context);
        if (sessionsService != null) {
          await sessionsService.update(entry.id, {
            'status': 'CANCELLED',
            'cancellationReason': reason,
          });
        }
      }
      if (mounted) {
        await _loadCoachData();
        if (mounted) showCoachingSnackBar(context, 'Đã hủy buổi dạy.');
      }
    } on ApiException catch (error) {
      if (mounted) showCoachingSnackBar(context, error.message);
    } catch (_) {
      if (mounted) showCoachingSnackBar(context, 'Không thể hủy buổi dạy.');
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  Future<void> _saveWeeklyWorkdays(Set<int> weekdays) async {
    if (weekdays.length < 6) {
      showCoachingSnackBar(
        context,
        'Cần chọn tối thiểu 6 ngày làm việc mỗi tuần.',
      );
      return;
    }
    if (widget.previewMode || !_snapshot.hasLiveApi) {
      setState(() {
        _snapshot = _snapshot.copyWith(activeWorkWeekdays: weekdays);
      });
      showCoachingSnackBar(context, 'Đã cập nhật lịch làm việc tuần.');
      return;
    }
    final apiClient = _tryReadProvider<ApiClient>(context);
    if (apiClient == null) return;

    final sorted = weekdays.toList()..sort();
    final existingMap = <int, List<String>>{
      for (final day in _snapshot.workDays)
        if ((day['weekday'] as num?) != null)
          (day['weekday'] as num).toInt(): (day['starts'] as List? ?? const [])
              .cast<String>(),
    };
    final payloadDays = [
      for (final wd in sorted)
        {
          'weekday': wd,
          'starts': (existingMap[wd]?.length ?? 0) >= 4
              ? existingMap[wd]!
              : const ['07:30', '09:00', '10:30', '12:00'],
        },
    ];

    setState(() => _isMutating = true);
    try {
      await CoachV2Api(apiClient)
          .put('/coach/work-slots', {'days': payloadDays});
      if (mounted) {
        await _loadCoachData();
        if (mounted) {
          showCoachingSnackBar(context, 'Đã lưu lịch làm việc tuần.');
        }
      }
    } on ApiException catch (error) {
      if (mounted) showCoachingSnackBar(context, error.message);
    } catch (_) {
      if (mounted) {
        showCoachingSnackBar(context, 'Không lưu được lịch làm việc.');
      }
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  Future<void> _toggleBlockedSlot({
    required String slotKey,
    required bool blocked,
    String? reason,
  }) async {
    if (widget.previewMode || !_snapshot.hasLiveApi) {
      final updated = Set<String>.from(_snapshot.blockedSlotKeys);
      if (blocked) {
        updated.add(slotKey);
      } else {
        updated.remove(slotKey);
      }
      setState(() {
        _snapshot = _snapshot.copyWith(blockedSlotKeys: updated);
      });
      showCoachingSnackBar(
        context,
        blocked ? 'Đã chặn khung giờ bận.' : 'Đã mở lại khung giờ.',
      );
      return;
    }

    final apiClient = _tryReadProvider<ApiClient>(context);
    if (apiClient == null) return;
    setState(() => _isMutating = true);
    try {
      await CoachV2Api(apiClient).put('/coach-bookings/blocks', {
        'startsAt': slotKey,
        'blocked': blocked,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      });
      if (mounted) {
        await _loadCoachData();
        if (mounted) {
          showCoachingSnackBar(
            context,
            blocked ? 'Đã khóa khung giờ.' : 'Đã mở khóa khung giờ.',
          );
        }
      }
    } on ApiException catch (error) {
      if (mounted) showCoachingSnackBar(context, error.message);
    } catch (_) {
      if (mounted) {
        showCoachingSnackBar(context, 'Không cập nhật được khung giờ khóa.');
      }
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  Future<String?> _askReasonDialog({
    required String title,
    required String label,
  }) async {
    var reason = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) {
        final palette = MetaGymTheme.paletteOf(ctx);
        final isLight = MetaGymTheme.isLightPalette(ctx);
        return AlertDialog(
          backgroundColor: isLight
              ? palette.surfaceSolid
              : const Color(0xF0241F1B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: isLight ? palette.borderSolid : const Color(0xA3A79D92),
              width: 1.1,
            ),
          ),
          title: Text(
            title,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: TextFormField(
            autofocus: true,
            maxLength: 300,
            style: TextStyle(color: palette.textPrimary),
            onChanged: (value) => reason = value.trim(),
            decoration: InputDecoration(
              labelText: label,
              labelStyle: TextStyle(color: palette.textWarmMuted),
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
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(64, 48),
                foregroundColor: palette.textWarmMuted,
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.brandOrange,
                foregroundColor: MetaGymTheme.onPrimary,
                minimumSize: const Size(96, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () {
                if (reason.isNotEmpty) Navigator.pop(ctx, reason);
              },
              child: const Text('Xác nhận'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final palette = MetaGymTheme.paletteOf(ctx);
        final isLight = MetaGymTheme.isLightPalette(ctx);
        return AlertDialog(
          backgroundColor: isLight
              ? palette.surfaceSolid
              : const Color(0xF0241F1B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: isLight ? palette.borderSolid : const Color(0xA3A79D92),
              width: 1.1,
            ),
          ),
          title: Text(
            'Đăng xuất',
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'Bạn có chắc chắn muốn đăng xuất khỏi tài khoản Coach không?',
            style: TextStyle(color: palette.textSecondary, height: 1.45),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(64, 48),
                foregroundColor: palette.textWarmMuted,
              ),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: MetaGymTheme.dangerCoral,
                foregroundColor: MetaGymTheme.onPrimary,
                minimumSize: const Size(96, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Đăng xuất'),
            ),
          ],
        );
      },
    );
    if (confirmed == true && mounted) {
      await _tryReadProvider<SessionController>(context)?.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _tryReadProvider<SessionController>(context);
    final currentUserId = session?.user?.id ?? '';
    final bottomPadding = MetaGymBottomNav.contentBottomPadding(context);

    final pages = [
      _CoachDashboardView(
        bottomPadding: bottomPadding,
        useSolidGlassFallback: widget.useSolidGlassFallback,
        isLoading: _isLoading,
        isMutating: _isMutating,
        loadError: _loadError,
        snapshot: _snapshot,
        onRefresh: _loadCoachData,
        onNavigateTab: _selectTab,
        onOpenWorkHub: _openWorkHubTab,
        onPushRoute: _pushRouteAndReload,
        onOpenNotifications: _openNotificationsPage,
        onOpenOffers: _openOffersPage,
        onCompleteBooking: _completeBooking,
        onCancelBooking: _cancelBooking,
        onSaveWeeklyWorkdays: _saveWeeklyWorkdays,
        onToggleBlockedSlot: _toggleBlockedSlot,
        onSignOut: _confirmSignOut,
      ),
      if (_visitedTabs.contains(1))
        _CoachWorkHubView(
          bottomPadding: bottomPadding,
          initialSegment: _workHubInitialTab,
          isLoading: _isLoading,
          isMutating: _isMutating,
          snapshot: _snapshot,
          onRefresh: _loadCoachData,
          onOpenMessages: () => _selectTab(3),
          onPushRoute: _pushRouteAndReload,
          onOpenNotifications: _openNotificationsPage,
          onOpenOffers: _openOffersPage,
          onCompleteBooking: _completeBooking,
          onCancelBooking: _cancelBooking,
        )
      else
        const SizedBox.shrink(),
      if (_visitedTabs.contains(2))
        AiConversationsPage(bottomPadding: bottomPadding, coachMode: true)
      else
        const SizedBox.shrink(),
      if (_visitedTabs.contains(3))
        ConversationsPage(
          currentUserId: currentUserId,
          bottomPadding: bottomPadding,
          isActive: _index == 3,
          coachMode: true,
          onAvatarTap: () => _selectTab(4),
        )
      else
        const SizedBox.shrink(),
      if (_visitedTabs.contains(4))
        ProfilePage(bottomPadding: bottomPadding, coachMode: true)
      else
        const SizedBox.shrink(),
    ];

    return RepaintBoundary(
      child: Scaffold(
        extendBody: true,
        backgroundColor: MetaGymTheme.paletteOf(context).canvas,
        body: IndexedStack(index: _index, children: pages),
        bottomNavigationBar: MetaGymBottomNav(
          currentIndex: _index,
          warmGlass: true,
          useSolidFallback: widget.useSolidGlassFallback,
          secondTabLabel: 'Lịch dạy',
          secondTabIcon: Icons.calendar_month_outlined,
          onTap: _selectTab,
        ),
      ),
    );
  }
}

// =============================================================================
// Data Snapshot Models
// =============================================================================

class _CoachBookingEntry {
  const _CoachBookingEntry({
    required this.id,
    required this.memberId,
    required this.memberName,
    required this.startsAt,
    required this.gymStart,
    required this.gymEnd,
    required this.focusTitle,
    required this.status,
    required this.isV2Booking,
  });

  final String id;
  final String memberId;
  final String memberName;
  final DateTime startsAt;
  final DateTime gymStart;
  final DateTime gymEnd;
  final String focusTitle;
  final String status;
  final bool isV2Booking;

  bool get isUpcomingOrActive => status == 'BOOKED' || status == 'SCHEDULED';
  bool get isCompleted => status == 'COMPLETED';
  bool get isCancelled =>
      status == 'CANCELLED' || status == 'NO_SHOW' || status == 'MEMBER_ABSENT';

  String get timeRange =>
      '${_formatSlotClock(gymStart)} – ${_formatSlotClock(gymEnd)}';

  String get initials => coachInitials(memberName);

  _CoachBookingEntry copyWith({String? status}) {
    return _CoachBookingEntry(
      id: id,
      memberId: memberId,
      memberName: memberName,
      startsAt: startsAt,
      gymStart: gymStart,
      gymEnd: gymEnd,
      focusTitle: focusTitle,
      status: status ?? this.status,
      isV2Booking: isV2Booking,
    );
  }
}

class _CoachSnapshot {
  const _CoachSnapshot({
    required this.profile,
    required this.members,
    required this.bookings,
    required this.notifications,
    required this.offers,
    required this.workDays,
    required this.activeWorkWeekdays,
    required this.blocks,
    required this.blockedSlotKeys,
    required this.hasLiveApi,
  });

  factory _CoachSnapshot.empty() => const _CoachSnapshot(
    profile: null,
    members: [],
    bookings: [],
    notifications: [],
    offers: [],
    workDays: [],
    activeWorkWeekdays: {},
    blocks: [],
    blockedSlotKeys: {},
    hasLiveApi: false,
  );

  factory _CoachSnapshot.preview() {
    final nowUtc = DateTime.now().toUtc();
    final gymNow = _toGymLocal(nowUtc);
    final gymTodayMax = DateTime.utc(
      gymNow.year,
      gymNow.month,
      gymNow.day,
      23,
      0,
    );
    final firstGymCandidate = gymNow.add(const Duration(minutes: 20));
    final firstGymStart = firstGymCandidate.isAfter(gymTodayMax)
        ? gymTodayMax
        : firstGymCandidate;
    final firstStartUtc = firstGymStart.subtract(const Duration(hours: 7));
    final secondStartUtc = firstStartUtc.add(const Duration(hours: 2));
    final secondGymStart = firstGymStart.add(const Duration(hours: 2));
    final thirdStartUtc = nowUtc.subtract(const Duration(hours: 2));
    final thirdGymStart = gymNow.subtract(const Duration(hours: 2));
    return _CoachSnapshot(
      profile: const CoachProfile(
        id: 'preview-coach',
        fullName: 'Lê Hoàng Nam',
        memberLimit: _coachHardMemberCap,
        usedSlots: 6,
        availableSlots: 2,
        specialties: ['Hypertrophy', 'Giảm mỡ'],
      ),
      members: const [
        CoachMemberSummary(
          relationshipId: 'rel-1',
          memberId: 'm-1',
          memberFullName: 'Nguyễn Minh Tuấn',
          status: 'ACTIVE',
        ),
        CoachMemberSummary(
          relationshipId: 'rel-2',
          memberId: 'm-2',
          memberFullName: 'Trần Thảo Vy',
          status: 'ACTIVE',
        ),
      ],
      bookings: [
        _CoachBookingEntry(
          id: 'bk-1',
          memberId: 'm-1',
          memberName: 'Nguyễn Minh Tuấn',
          startsAt: firstStartUtc,
          gymStart: firstGymStart,
          gymEnd: firstGymStart.add(const Duration(minutes: 90)),
          focusTitle: 'Upper Body · Sức mạnh',
          status: 'BOOKED',
          isV2Booking: true,
        ),
        _CoachBookingEntry(
          id: 'bk-2',
          memberId: 'm-2',
          memberName: 'Trần Thảo Vy',
          startsAt: secondStartUtc,
          gymStart: secondGymStart,
          gymEnd: secondGymStart.add(const Duration(minutes: 90)),
          focusTitle: 'Glutes & Core · Giảm mỡ',
          status: 'BOOKED',
          isV2Booking: true,
        ),
        _CoachBookingEntry(
          id: 'bk-3',
          memberId: 'm-3',
          memberName: 'Phạm Quốc Bảo',
          startsAt: thirdStartUtc,
          gymStart: thirdGymStart,
          gymEnd: thirdGymStart.add(const Duration(minutes: 90)),
          focusTitle: 'Pull & Mobility',
          status: 'COMPLETED',
          isV2Booking: true,
        ),
      ],
      notifications: const [
        {'id': '1', 'kind': 'BOOKED', 'readAt': null},
        {'id': '2', 'kind': 'PACKAGE_ACTIVE', 'readAt': null},
      ],
      offers: const [
        {
          'code': 'BASIC',
          'name': 'Gói PT Cơ bản',
          'sessionCount': 8,
          'durationDays': 30,
          'price': 3200000,
          'status': 'ACTIVE',
        },
        {
          'code': 'STANDARD',
          'name': 'Gói PT Tiêu chuẩn',
          'sessionCount': 12,
          'durationDays': 45,
          'price': 4500000,
          'status': 'ACTIVE',
        },
      ],
      workDays: const [
        {
          'weekday': 1,
          'starts': ['07:30', '09:00', '14:00', '17:30'],
        },
        {
          'weekday': 2,
          'starts': ['07:30', '09:00', '14:00', '17:30'],
        },
        {
          'weekday': 3,
          'starts': ['07:30', '09:00', '14:00', '17:30'],
        },
        {
          'weekday': 4,
          'starts': ['07:30', '09:00', '14:00', '17:30'],
        },
        {
          'weekday': 5,
          'starts': ['07:30', '09:00', '14:00', '17:30'],
        },
        {
          'weekday': 6,
          'starts': ['09:00', '10:30', '14:00', '15:30'],
        },
      ],
      activeWorkWeekdays: const {1, 2, 3, 4, 5, 6},
      blocks: const [],
      blockedSlotKeys: const {'12:00 – 13:30'},
      hasLiveApi: false,
    );
  }

  final CoachProfile? profile;
  final List<CoachMemberSummary> members;
  final List<_CoachBookingEntry> bookings;
  final List<CoachRecord> notifications;
  final List<CoachRecord> offers;
  final List<CoachRecord> workDays;
  final Set<int> activeWorkWeekdays;
  final List<CoachRecord> blocks;
  final Set<String> blockedSlotKeys;
  final bool hasLiveApi;

  int get activeMembersCount =>
      members.where((item) => item.status == 'ACTIVE').length;

  int get unreadNotificationsCount =>
      notifications.where((item) => item['readAt'] == null).length;

  int get configuredDaysCount => activeWorkWeekdays.length;

  int get blockedCount => math.max(blocks.length, blockedSlotKeys.length);

  List<_CoachBookingEntry> get todayBookings {
    final today = _toGymLocal(DateTime.now());
    return bookings.where((entry) {
      return entry.gymStart.year == today.year &&
          entry.gymStart.month == today.month &&
          entry.gymStart.day == today.day;
    }).toList();
  }

  _CoachBookingEntry? get nextUpcomingBooking {
    final now = DateTime.now();
    for (final entry in bookings) {
      if (entry.isUpcomingOrActive &&
          entry.startsAt.isAfter(now.subtract(const Duration(minutes: 90)))) {
        return entry;
      }
    }
    return todayBookings.isNotEmpty ? todayBookings.first : null;
  }

  _CoachSnapshot copyWith({
    Set<int>? activeWorkWeekdays,
    Set<String>? blockedSlotKeys,
  }) {
    return _CoachSnapshot(
      profile: profile,
      members: members,
      bookings: bookings,
      notifications: notifications,
      offers: offers,
      workDays: workDays,
      activeWorkWeekdays: activeWorkWeekdays ?? this.activeWorkWeekdays,
      blocks: blocks,
      blockedSlotKeys: blockedSlotKeys ?? this.blockedSlotKeys,
      hasLiveApi: hasLiveApi,
    );
  }

  _CoachSnapshot withBookingStatus(String bookingId, String newStatus) {
    return _CoachSnapshot(
      profile: profile,
      members: members,
      bookings: [
        for (final entry in bookings)
          if (entry.id == bookingId)
            entry.copyWith(status: newStatus)
          else
            entry,
      ],
      notifications: notifications,
      offers: offers,
      workDays: workDays,
      activeWorkWeekdays: activeWorkWeekdays,
      blocks: blocks,
      blockedSlotKeys: blockedSlotKeys,
      hasLiveApi: hasLiveApi,
    );
  }
}

// =============================================================================
// Tab 0: Trang chủ Coach (Futuristic Performance Glass — 1:1 với Member Home)
// =============================================================================

class _CoachDashboardView extends StatelessWidget {
  const _CoachDashboardView({
    required this.bottomPadding,
    required this.useSolidGlassFallback,
    required this.isLoading,
    required this.isMutating,
    required this.loadError,
    required this.snapshot,
    required this.onRefresh,
    required this.onNavigateTab,
    required this.onOpenWorkHub,
    required this.onPushRoute,
    required this.onOpenNotifications,
    required this.onOpenOffers,
    required this.onCompleteBooking,
    required this.onCancelBooking,
    required this.onSaveWeeklyWorkdays,
    required this.onToggleBlockedSlot,
    required this.onSignOut,
  });

  final double bottomPadding;
  final bool useSolidGlassFallback;
  final bool isLoading;
  final bool isMutating;
  final String? loadError;
  final _CoachSnapshot snapshot;
  final Future<void> Function() onRefresh;
  final ValueChanged<int> onNavigateTab;
  final ValueChanged<int> onOpenWorkHub;
  final Future<void> Function(String path) onPushRoute;
  final Future<void> Function() onOpenNotifications;
  final Future<void> Function() onOpenOffers;
  final Future<void> Function(_CoachBookingEntry entry) onCompleteBooking;
  final Future<void> Function(_CoachBookingEntry entry) onCancelBooking;
  final Future<void> Function(Set<int> weekdays) onSaveWeeklyWorkdays;
  final Future<void> Function({
    required String slotKey,
    required bool blocked,
    String? reason,
  })
  onToggleBlockedSlot;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final user = _tryReadProvider<SessionController>(context)?.user;
    final coachName = (user?.fullName.trim().isNotEmpty ?? false)
        ? user!.fullName.trim()
        : (snapshot.profile?.fullName ?? 'Huấn luyện viên');

    return Material(
      color: palette.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const MetaGymBackground(),
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: MetaGymTheme.brandOrange,
              backgroundColor: isLight
                  ? palette.surfaceSolid
                  : const Color(0xFF2B2622),
              onRefresh: onRefresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  MetaGymTheme.pageGutter,
                  0,
                  MetaGymTheme.pageGutter,
                  bottomPadding + 32,
                ),
                children: [
                  const SizedBox(height: 6),
                  _buildHeader(context, coachName),
                  const SizedBox(height: 12),
                  _buildQuickActionDock(),
                  const SizedBox(height: 14),
                  if (loadError != null) ...[
                    _buildLoadErrorBanner(context),
                    const SizedBox(height: 12),
                  ],
                  // Warm Smoked Glass Hero Work Summary (<= 20% glass budget)
                  _buildHeroSummaryCard(context, coachName),
                  const SizedBox(height: 14),
                  // Warm Smoked Cards (>= 80% non-blurred surface budget)
                  const _CoachSectionHeader(
                    title: 'Quản lý & Thiết lập lịch',
                    icon: Icons.tune_rounded,
                  ),
                  const SizedBox(height: 8),
                  _buildManagementCard(context),
                  const SizedBox(height: 14),
                  _buildNextSessionCard(context),
                  const SizedBox(height: 14),
                  _buildBentoSection(context),
                  const SizedBox(height: 16),
                  _buildTodayBookingsSection(context),
                  const SizedBox(height: 14),
                  _buildFullFeatureDirectory(context),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.error,
                      backgroundColor: isLight
                          ? palette.surfaceSolid
                          : const Color(0xC42B2622),
                      minimumSize: const Size(double.infinity, 48),
                      side: BorderSide(
                        color: isLight
                            ? palette.error.withValues(alpha: 0.40)
                            : const Color(0xA3A79D92),
                        width: 1.1,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          MetaGymTheme.radiusCard,
                        ),
                      ),
                    ),
                    onPressed: onSignOut,
                    icon: const MetaGymSvgIcon(MetaGymIcons.settingLogout, size: 18, fallbackIcon: Icons.logout_rounded),
                    label: const Text(
                      'Đăng xuất',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, String coachName) {
    return MetaGymBrandHeader(
      eyebrow: 'META GYM · COACH',
      title: 'Xin chào, $coachName',
      subtitle: 'Không gian dành cho huấn luyện viên',
      actions: [
        MetaGymCircleIconButton(
          icon: Icons.search_rounded,
          tooltip: 'Phòng gym và thiết bị',
          onTap: () => onPushRoute('/coach/features/gym'),
        ),
        _CoachNotificationIconButton(
          unreadCount: snapshot.unreadNotificationsCount,
          onTap: onOpenNotifications,
        ),
        Semantics(
          button: true,
          label: 'Hồ sơ Coach',
          child: InkWell(
            onTap: () => onNavigateTab(4),
            customBorder: const CircleBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Center(
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(
                    color: MetaGymTheme.coachAvatarBackground,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    coachInitials(coachName),
                    style: const TextStyle(
                      color: MetaGymTheme.coachAvatarForeground,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActionDock() {
    return Row(
      children: [
        Expanded(
          child: _CoachQuickActionTile(
            icon: Icons.groups_outlined,
            label: 'Học viên',
            useSolidFallback: useSolidGlassFallback,
            onTap: () => onPushRoute('/coach/features/members'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _CoachQuickActionTile(
            icon: Icons.description_outlined,
            icon3dAsset: MetaGym3dIcons.actionCurriculum,
            label: 'Giáo trình',
            useSolidFallback: useSolidGlassFallback,
            onTap: () => onPushRoute('/coach/features/training'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _CoachQuickActionTile(
            icon: Icons.spa_outlined,
            icon3dAsset: MetaGym3dIcons.actionNutrition,
            label: 'Dinh dưỡng',
            useSolidFallback: useSolidGlassFallback,
            onTap: () => onPushRoute('/coach/features/nutrition'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _CoachQuickActionTile(
            icon: Icons.calendar_today_rounded,
            icon3dAsset: MetaGym3dIcons.actionSchedule,
            label: 'Lịch tập',
            useSolidFallback: useSolidGlassFallback,
            onTap: () => onPushRoute('/coach/features/sessions'),
          ),
        ),
      ],
    );
  }

  Widget _buildLoadErrorBanner(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: isLight
            ? palette.warning.withValues(alpha: 0.12)
            : const Color(0xD435281C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: palette.warning.withValues(alpha: 0.55),
          width: 1.1,
        ),
      ),
      child: Row(
        children: [
          MetaGymSvgIcon(MetaGymIcons.stateWarning, size: 19, fallbackIcon: Icons.warning_amber_rounded),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              loadError!,
              style: TextStyle(color: palette.textPrimary, fontSize: 12),
            ),
          ),
          IconButton(
            onPressed: onRefresh,
            tooltip: 'Thử lại',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: MetaGymSvgIcon(MetaGymIcons.commonRefresh, size: 19, fallbackIcon: Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSummaryCard(BuildContext context, String coachName) {
    final palette = MetaGymTheme.paletteOf(context);
    if (isLoading) {
      return MetaGymHeroGlassCard(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 98,
          child: Center(
            child: MetaGymTheme.isFlutterTestEnvironment
                ? const CircularProgressIndicator(
                    value: 0.5,
                    color: MetaGymTheme.brandOrange,
                    strokeWidth: 2,
                  )
                : const CircularProgressIndicator(
                    color: MetaGymTheme.brandOrange,
                    strokeWidth: 2,
                  ),
          ),
        ),
      );
    }

    final profile = snapshot.profile;
    final activeMembers = snapshot.activeMembersCount;
    final unreadNotifications = snapshot.unreadNotificationsCount;
    final upcomingCount = snapshot.bookings
        .where((b) => b.isUpcomingOrActive)
        .length;
    final hasCapacityData = profile != null;
    final effectiveLimit = hasCapacityData
        ? math.min(profile.memberLimit, _coachHardMemberCap)
        : _coachHardMemberCap;
    final effectiveAvailableSlots = hasCapacityData
        ? math.max(0, effectiveLimit - profile.usedSlots)
        : 0;
    final isFull = hasCapacityData && effectiveAvailableSlots <= 0;
    final statusLabel = !hasCapacityData
        ? 'Hoạt động'
        : (isFull ? 'Đã đủ suất' : 'Còn $effectiveAvailableSlots suất');
    final statusTone = !hasCapacityData
        ? CoachingPillTone.green
        : (isFull ? CoachingPillTone.amber : CoachingPillTone.green);

    final heroContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => onOpenWorkHub(0),
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const MetaGymSvgIcon(MetaGymIcons.premiumCrown, size: 18, fallbackIcon: Icons.workspace_premium_rounded),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tổng quan công việc',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  CoachingPill(label: statusLabel, tone: statusTone),
                  const SizedBox(width: 4),
                  MetaGymSvgIcon(MetaGymIcons.commonChevronRight, size: 20, fallbackIcon: Icons.chevron_right_rounded),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: MetaGymMetricPanel(
                  onTap: () => onPushRoute('/coach/features/members'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        hasCapacityData
                            ? '${profile.usedSlots}/$effectiveLimit'
                            : '$activeMembers',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasCapacityData
                            ? 'suất học viên'
                            : 'học viên đang theo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const MetaGymSvgIcon(MetaGymIcons.workoutPlanCalendar, size: 13.5, fallbackIcon: Icons.event_available_rounded),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '$upcomingCount buổi sắp tới',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                fontFeatures: MetaGymTheme.tabularFigures,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MetaGymMetricPanel(
                  onTap: onOpenNotifications,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: const BoxDecoration(
                              color: MetaGymTheme.coachAvatarBackground,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              coachInitials(coachName),
                              style: const TextStyle(
                                color: MetaGymTheme.coachAvatarForeground,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  coachName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.15,
                                  ),
                                ),
                                Text(
                                  'Thông báo Coach',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Text(
                        unreadNotifications > 0
                            ? '$unreadNotifications thông báo chưa đọc'
                            : 'Chưa có thông báo mới',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: unreadNotifications > 0
                              ? palette.warning
                              : palette.textPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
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
      ],
    );

    if (useSolidGlassFallback) {
      return MetaGymGlassCard(
        padding: const EdgeInsets.all(14),
        child: heroContent,
      );
    }
    return MetaGymHeroGlassCard(
      padding: const EdgeInsets.all(14),
      child: heroContent,
    );
  }

  Widget _buildNextSessionCard(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final next = snapshot.nextUpcomingBooking;
    return MetaGymGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const MetaGymSvgIcon(MetaGymIcons.timeClock, size: 18, fallbackIcon: Icons.schedule_rounded),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Ca dạy tiếp theo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              CoachingPill(
                label: next == null
                    ? 'Chưa có lịch'
                    : (next.isCompleted ? 'Hoàn thành' : 'Sắp diễn ra'),
                tone: next == null
                    ? CoachingPillTone.neutral
                    : (next.isCompleted
                          ? CoachingPillTone.neutral
                          : CoachingPillTone.green),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (next == null)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Chưa có ca dạy nào sắp tới',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Thiết lập lịch tuần hoặc xem toàn bộ lịch đặt ca 90 phút.',
                        style: TextStyle(
                          color: palette.textWarmMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MetaGymTheme.brandOrange,
                    foregroundColor: MetaGymTheme.onPrimary,
                    minimumSize: const Size(88, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => onOpenWorkHub(0),
                  child: const Text('Lịch dạy'),
                ),
              ],
            )
          else
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: palette.chipActiveBg,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: MetaGymTheme.brandOrange.withValues(alpha: 0.45),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    next.initials,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        next.memberName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${next.timeRange} · ${next.focusTitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textWarmMuted,
                          fontSize: 12,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MetaGymTheme.brandOrange,
                    foregroundColor: MetaGymTheme.onPrimary,
                    minimumSize: const Size(84, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => onOpenWorkHub(0),
                  child: const Text('Chi tiết'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildBentoSection(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final trackColor = isLight ? palette.borderSolid : const Color(0x80211E1C);
    final activeWeekdays = snapshot.activeWorkWeekdays;
    final configuredDays = snapshot.configuredDaysCount;
    final offers = snapshot.offers;
    final firstOffer = offers.isNotEmpty ? offers.first : null;
    final offerTitle = firstOffer?['name'] as String? ?? 'Gói tập PT 1:1';
    final offerPrice = firstOffer?['price'] as num?;
    final offerSessions = (firstOffer?['sessionCount'] as num?)?.toInt();
    final profile = snapshot.profile;
    final effectiveLimit = profile != null
        ? math.min(profile.memberLimit, _coachHardMemberCap)
        : _coachHardMemberCap;
    final usedRatio = (profile != null && effectiveLimit > 0)
        ? (profile.usedSlots / effectiveLimit).clamp(0.0, 1.0)
        : 0.0;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MetaGymGlassCard(
              child: InkWell(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
                onTap: () => onPushRoute('/coach/features/sessions'),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 112),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const MetaGymSvgIcon(MetaGymIcons.actionCoachWorkweek, size: 14, fallbackIcon: Icons.calendar_view_week_rounded),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Lịch tuần',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            _CompactBentoBadge(
                              label: '$configuredDays/7 ngày',
                              color: configuredDays >= 6
                                  ? palette.success
                                  : palette.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (var i = 0; i < _weekdayShortLabels.length; i++)
                              _CoachWeekBubble(
                                label: _weekdayShortLabels[i],
                                active: activeWeekdays.contains(i + 1),
                              ),
                          ],
                        ),
                        const Spacer(),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Khóa: ${snapshot.blockedCount} giờ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            _CompactBentoBadge(
                              label: configuredDays >= 6
                                  ? 'Đủ chuẩn'
                                  : 'Cập nhật',
                              color: configuredDays >= 6
                                  ? palette.success
                                  : palette.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: (configuredDays / 7).clamp(0.0, 1.0),
                            minHeight: 3,
                            backgroundColor: trackColor,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              configuredDays >= 6
                                  ? palette.success
                                  : palette.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: MetaGymGlassCard(
              child: InkWell(
                borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
                onTap: onOpenOffers,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 112),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const MetaGymSvgIcon(MetaGymIcons.paymentCouponVoucher, size: 14, fallbackIcon: Icons.local_offer_outlined),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Gói PT',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            _CompactBentoBadge(
                              label: '${offers.length} gói',
                              color: palette.success,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          offerTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          offerPrice != null
                              ? '${formatVnd(offerPrice)} · ${offerSessions ?? 0} buổi'
                              : 'Xem bảng giá gói 1:1',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textWarmMuted,
                            fontSize: 10.5,
                            fontFeatures: MetaGymTheme.tabularFigures,
                          ),
                        ),
                        const Spacer(),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                profile != null
                                    ? 'Suất: ${profile.usedSlots}/$effectiveLimit'
                                    : 'HV: ${snapshot.activeMembersCount}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: MetaGymTheme.tabularFigures,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            _CompactBentoBadge(
                              label: 'Mở',
                              color: palette.success,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: profile != null ? usedRatio : 0.25,
                            minHeight: 3,
                            backgroundColor: trackColor,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              palette.success,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildManagementCard(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final dividerColor = isLight
        ? palette.borderSolid
        : const Color(0x26FFF5E9);
    final activeMembers = snapshot.activeMembersCount;
    final configuredDays = snapshot.configuredDaysCount;
    final blockedCount = snapshot.blockedCount;
    final unreadCount = snapshot.unreadNotificationsCount;

    return MetaGymGlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _CoachMenuRow(
            icon: Icons.people_alt_outlined,
            accent: palette.success,
            title: 'Hội viên của tôi',
            subtitle: activeMembers > 0
                ? 'Đang phụ trách $activeMembers học viên'
                : 'Danh sách học viên đang phụ trách',
            onTap: () => onPushRoute('/coach/features/members'),
          ),
          Divider(height: 1, color: dividerColor),
          _CoachMenuRow(
            icon: Icons.event_repeat_rounded,
            accent: palette.reflection,
            title: 'Lịch làm việc cố định theo tuần',
            subtitle: 'Đang mở $configuredDays/7 ngày · Khung 90 phút',
            onTap: () => _openWeeklyScheduleSheet(context),
          ),
          Divider(height: 1, color: dividerColor),
          _CoachMenuRow(
            icon: Icons.block_rounded,
            accent: palette.warning,
            title: 'Chặn khung giờ bận',
            subtitle: blockedCount == 0
                ? 'Chưa chặn khung giờ nào'
                : 'Đang chặn $blockedCount khung giờ',
            onTap: () => _openBlockedSlotsSheet(context),
          ),
          Divider(height: 1, color: dividerColor),
          _CoachMenuRow(
            icon: Icons.local_offer_outlined,
            accent: palette.primaryText,
            title: 'Gói PT & Bảng giá',
            subtitle: snapshot.offers.isEmpty
                ? 'Xem các gói huấn luyện 1:1'
                : '${snapshot.offers.length} gói đang mở bán',
            onTap: onOpenOffers,
          ),
          Divider(height: 1, color: dividerColor),
          _CoachMenuRow(
            icon: Icons.notifications_active_outlined,
            accent: palette.info,
            title: 'Thông báo Coach',
            subtitle: unreadCount > 0
                ? '$unreadCount thông báo chưa đọc'
                : 'Lịch đặt ca, hủy buổi & gói học viên',
            onTap: onOpenNotifications,
          ),
        ],
      ),
    );
  }

  Widget _buildTodayBookingsSection(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final today = snapshot.todayBookings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: _CoachSectionHeader(
                title: 'Lịch dạy hôm nay',
                icon: Icons.today_rounded,
              ),
            ),
            InkWell(
              onTap: () => onOpenWorkHub(0),
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 12,
                  ),
                  child: Text(
                    'Xem tất cả >',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (today.isEmpty)
          MetaGymGlassCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.metricPanelBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.metricPanelBorder),
                  ),
                  child: MetaGymSvgIcon(MetaGymIcons.workoutPlanCalendar, size: 20, fallbackIcon: Icons.event_available_rounded),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Hôm nay chưa có ca dạy nào được đặt.',
                    style: TextStyle(
                      color: palette.textWarmMuted,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          for (final entry in today)
            _CoachBookingTile(
              entry: entry,
              onTap: () => _openBookingDetailSheet(context, entry),
            ),
      ],
    );
  }

  Widget _buildFullFeatureDirectory(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final dividerColor = isLight
        ? palette.borderSolid
        : const Color(0x26FFF5E9);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: false,
        tilePadding: EdgeInsets.zero,
        title: Text(
          'Danh mục tính năng Coach',
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          'Tất cả màn hình nghiệp vụ & liên lạc',
          style: TextStyle(color: palette.textWarmMuted, fontSize: 12),
        ),
        iconColor: palette.reflection,
        collapsedIconColor: palette.textWarmMuted,
        children: [
          MetaGymGlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < coachDestinations.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: dividerColor),
                  ListTile(
                    minTileHeight: 52,
                    minVerticalPadding: 10,
                    title: Text(
                      coachDestinations[i].title,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${coachDestinations[i].section} · ${coachDestinations[i].task}',
                      style: TextStyle(
                        color: palette.textWarmMuted,
                        fontSize: 11.5,
                      ),
                    ),
                    trailing: MetaGymSvgIcon(MetaGymIcons.commonChevronRight, fallbackIcon: Icons.chevron_right_rounded),
                    onTap: () => onPushRoute(coachDestinations[i].path),
                  ),
                ],
                Divider(height: 1, color: dividerColor),
                ListTile(
                  minTileHeight: 52,
                  title: Text(
                    'Thông báo Coach',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Hệ thống · Lịch & Gói PT',
                    style: TextStyle(
                      color: palette.textWarmMuted,
                      fontSize: 11.5,
                    ),
                  ),
                  trailing: MetaGymSvgIcon(MetaGymIcons.commonChevronRight, fallbackIcon: Icons.chevron_right_rounded),
                  onTap: onOpenNotifications,
                ),
                Divider(height: 1, color: dividerColor),
                ListTile(
                  minTileHeight: 52,
                  title: Text(
                    'Gói PT & Bảng giá',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Huấn luyện · Thanh toán',
                    style: TextStyle(
                      color: palette.textWarmMuted,
                      fontSize: 11.5,
                    ),
                  ),
                  trailing: MetaGymSvgIcon(MetaGymIcons.commonChevronRight, fallbackIcon: Icons.chevron_right_rounded),
                  onTap: onOpenOffers,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBookingDetailSheet(
    BuildContext context,
    _CoachBookingEntry entry,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final palette = MetaGymTheme.paletteOf(ctx);
        return _CoachModalSheet(
          title: entry.memberName,
          subtitle: '${entry.timeRange} (90 phút)',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nội dung: ${entry.focusTitle}',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: CoachingSecondaryButton(
                      label: 'Nhắn tin',
                      onPressed: () {
                        Navigator.pop(ctx);
                        onNavigateTab(3);
                      },
                    ),
                  ),
                  if (entry.isUpcomingOrActive) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: MetaGymTheme.brandOrange,
                          foregroundColor: MetaGymTheme.onPrimary,
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: isMutating
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                onCompleteBooking(entry);
                              },
                        child: const Text('Hoàn tất'),
                      ),
                    ),
                  ],
                ],
              ),
              if (entry.isUpcomingOrActive) ...[
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: isMutating
                      ? null
                      : () {
                          Navigator.pop(ctx);
                          onCancelBooking(entry);
                        },
                  child: Text(
                    'Hủy buổi dạy này',
                    style: TextStyle(color: palette.error),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _openWeeklyScheduleSheet(BuildContext context) async {
    final selectedDays = Set<int>.from(snapshot.activeWorkWeekdays);
    const fullWeekLabels = <int, String>{
      1: 'Thứ 2',
      2: 'Thứ 3',
      3: 'Thứ 4',
      4: 'Thứ 5',
      5: 'Thứ 6',
      6: 'Thứ 7',
      7: 'Chủ nhật',
    };

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final palette = MetaGymTheme.paletteOf(ctx);
          final isLight = MetaGymTheme.isLightPalette(ctx);
          return _CoachModalSheet(
            title: 'Lịch làm việc cố định',
            subtitle: 'Chọn tối thiểu 6 ngày mở nhận đặt ca 90 phút',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in fullWeekLabels.entries)
                      FilterChip(
                        label: Text(entry.value),
                        selected: selectedDays.contains(entry.key),
                        selectedColor: isLight
                            ? palette.chipActiveBg
                            : const Color(0xFF472C22),
                        checkmarkColor: palette.primaryText,
                        backgroundColor: palette.metricPanelBg,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        side: BorderSide(
                          color: selectedDays.contains(entry.key)
                              ? MetaGymTheme.brandOrange
                              : palette.metricPanelBorder,
                        ),
                        labelStyle: TextStyle(
                          color: selectedDays.contains(entry.key)
                              ? (isLight
                                    ? palette.primaryText
                                    : palette.textPrimary)
                              : palette.textWarmMuted,
                        ),
                        onSelected: (selected) {
                          setModalState(() {
                            if (selected) {
                              selectedDays.add(entry.key);
                            } else {
                              selectedDays.remove(entry.key);
                            }
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                CoachingPrimaryButton(
                  label: 'Lưu lịch làm việc',
                  onPressed: () {
                    Navigator.pop(ctx);
                    onSaveWeeklyWorkdays(selectedDays);
                  },
                ),
                const SizedBox(height: 8),
                CoachingSecondaryButton(
                  label: 'Cấu hình từng khung giờ',
                  expand: true,
                  onPressed: () {
                    Navigator.pop(ctx);
                    onPushRoute('/coach/features/sessions');
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openBlockedSlotsSheet(BuildContext context) async {
    final today = _formatIsoDate(
      _toGymLocal(DateTime.now().add(const Duration(days: 1))),
    );
    final candidateSlots = [
      for (final start in _defaultSlotStarts) '${today}T$start:00+07:00',
    ];
    final currentBlocked = Set<String>.from(snapshot.blockedSlotKeys);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final palette = MetaGymTheme.paletteOf(ctx);
          final isLight = MetaGymTheme.isLightPalette(ctx);
          return _CoachModalSheet(
            title: 'Chặn khung giờ bận',
            subtitle: 'Học viên không thể đặt các khung giờ bạn đã khóa',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _defaultSlotStarts.length; i++)
                      FilterChip(
                        label: Text(_defaultSlotStarts[i]),
                        selected:
                            currentBlocked.contains(candidateSlots[i]) ||
                            currentBlocked.contains(_defaultSlotStarts[i]),
                        selectedColor: isLight
                            ? palette.warning.withValues(alpha: 0.14)
                            : const Color(0xFF45311D),
                        checkmarkColor: palette.warning,
                        backgroundColor: palette.metricPanelBg,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        side: BorderSide(
                          color:
                              (currentBlocked.contains(candidateSlots[i]) ||
                                  currentBlocked.contains(
                                    _defaultSlotStarts[i],
                                  ))
                              ? palette.warning
                              : palette.metricPanelBorder,
                        ),
                        labelStyle: TextStyle(
                          color: palette.textPrimary,
                          fontFeatures: MetaGymTheme.tabularFigures,
                        ),
                        onSelected: (selected) async {
                          final key = candidateSlots[i];
                          setModalState(() {
                            if (selected) {
                              currentBlocked.add(key);
                            } else {
                              currentBlocked.remove(key);
                            }
                          });
                          await onToggleBlockedSlot(
                            slotKey: key,
                            blocked: selected,
                            reason: selected ? 'Lịch bận cá nhân' : null,
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                CoachingSecondaryButton(
                  label: 'Quản lý khóa lịch theo ngày',
                  expand: true,
                  onPressed: () {
                    Navigator.pop(ctx);
                    onPushRoute('/coach/features/sessions');
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// =============================================================================
// Tab 1: Quản lý Lịch dạy 90p & Học viên / Yêu cầu
// =============================================================================

class _CoachWorkHubView extends StatefulWidget {
  const _CoachWorkHubView({
    required this.bottomPadding,
    required this.initialSegment,
    required this.isLoading,
    required this.isMutating,
    required this.snapshot,
    required this.onRefresh,
    required this.onOpenMessages,
    required this.onPushRoute,
    required this.onOpenNotifications,
    required this.onOpenOffers,
    required this.onCompleteBooking,
    required this.onCancelBooking,
  });

  final double bottomPadding;
  final int initialSegment;
  final bool isLoading;
  final bool isMutating;
  final _CoachSnapshot snapshot;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenMessages;
  final Future<void> Function(String path) onPushRoute;
  final Future<void> Function() onOpenNotifications;
  final Future<void> Function() onOpenOffers;
  final Future<void> Function(_CoachBookingEntry entry) onCompleteBooking;
  final Future<void> Function(_CoachBookingEntry entry) onCancelBooking;

  @override
  State<_CoachWorkHubView> createState() => _CoachWorkHubViewState();
}

class _CoachWorkHubViewState extends State<_CoachWorkHubView> {
  late int _segment;
  late int _selectedWeekdayIndex;

  @override
  void initState() {
    super.initState();
    _segment = widget.initialSegment;
    _selectedWeekdayIndex = _toGymLocal(DateTime.now()).weekday - 1;
  }

  @override
  void didUpdateWidget(covariant _CoachWorkHubView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSegment != widget.initialSegment) {
      _segment = widget.initialSegment;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    final selectedWeekday = _selectedWeekdayIndex + 1;
    final dayBookings = widget.snapshot.bookings
        .where((entry) => entry.gymStart.weekday == selectedWeekday)
        .toList();
    final members = widget.snapshot.members;
    final membersService = _tryReadProvider<CoachMembersService>(context);

    return Material(
      color: palette.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const MetaGymBackground(),
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: MetaGymTheme.brandOrange,
              backgroundColor: isLight
                  ? palette.surfaceSolid
                  : const Color(0xFF2B2622),
              onRefresh: widget.onRefresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  MetaGymTheme.pageGutter,
                  0,
                  MetaGymTheme.pageGutter,
                  widget.bottomPadding + 32,
                ),
                children: [
                  const SizedBox(height: 6),
                  MetaGymBrandHeader(
                    eyebrow: 'META GYM · COACH',
                    title: 'Lịch dạy & Học viên',
                    subtitle: 'Quản lý ca dạy, yêu cầu & học viên',
                    actions: [
                      _CoachNotificationIconButton(
                        unreadCount: widget.snapshot.unreadNotificationsCount,
                        onTap: widget.onOpenNotifications,
                      ),
                      MetaGymCircleIconButton(
                        icon: Icons.calendar_month_rounded,
                        tooltip: 'Lịch đặt ca đầy đủ',
                        onTap: () =>
                            widget.onPushRoute('/coach/features/sessions'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: palette.metricPanelBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: palette.metricPanelBorder,
                        width: 1.1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _SegmentPill(
                            label: 'Lịch dạy (90p)',
                            selected: _segment == 0,
                            onTap: () => setState(() => _segment = 0),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: _SegmentPill(
                            label: 'Học viên (${members.length})',
                            selected: _segment == 1,
                            onTap: () => setState(() => _segment = 1),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (widget.isLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: MetaGymTheme.brandOrange,
                        ),
                      ),
                    )
                  else if (_segment == 0) ...[
                    Row(
                      children: [
                        for (
                          var i = 0;
                          i < _weekdayShortLabels.length;
                          i++
                        ) ...[
                          if (i > 0) const SizedBox(width: 5),
                          Expanded(
                            child: _WeekdaySelectorButton(
                              label: _weekdayShortLabels[i],
                              selected: _selectedWeekdayIndex == i,
                              hasSessions: widget.snapshot.bookings.any(
                                (b) => b.gymStart.weekday == i + 1,
                              ),
                              onTap: () =>
                                  setState(() => _selectedWeekdayIndex = i),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (dayBookings.isEmpty)
                      MetaGymGlassCard(
                        padding: const EdgeInsets.all(20),
                        child: SizedBox(
                          width: double.infinity,
                          child: Column(
                            children: [
                              Text(
                                'Chưa có ca dạy nào trong ngày này.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: palette.textWarmMuted,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 12),
                              CoachingSecondaryButton(
                                label: 'Mở lịch Coach đầy đủ',
                                onPressed: () => widget.onPushRoute(
                                  '/coach/features/sessions',
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      for (final booking in dayBookings)
                        _buildWorkHubBookingCard(context, booking),
                  ] else ...[
                    Row(
                      children: [
                        const Expanded(
                          child: _CoachSectionHeader(
                            title: 'Học viên đang đồng hành',
                            icon: Icons.groups_outlined,
                          ),
                        ),
                        InkWell(
                          onTap: () =>
                              widget.onPushRoute('/coach/features/members'),
                          borderRadius: BorderRadius.circular(10),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 12,
                              ),
                              child: Text(
                                'Tất cả >',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (members.isEmpty)
                      MetaGymGlassCard(
                        padding: const EdgeInsets.all(18),
                        child: SizedBox(
                          width: double.infinity,
                          child: Column(
                            children: [
                              Text(
                                'Chưa có hội viên đang phụ trách.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: palette.textWarmMuted,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 12),
                              CoachingSecondaryButton(
                                label: 'Xem gói PT & Bảng giá',
                                onPressed: widget.onOpenOffers,
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      for (final member in members)
                        _buildMemberCard(context, member, membersService),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkHubBookingCard(
    BuildContext context,
    _CoachBookingEntry booking,
  ) {
    final palette = MetaGymTheme.paletteOf(context);
    final pill = switch (booking.status) {
      'COMPLETED' => const CoachingPill(
        label: 'Hoàn thành',
        tone: CoachingPillTone.green,
      ),
      'CANCELLED' || 'NO_SHOW' || 'MEMBER_ABSENT' => const CoachingPill(
        label: 'Đã hủy',
        tone: CoachingPillTone.neutral,
      ),
      _ => const CoachingPill(
        label: 'Đã lên lịch',
        tone: CoachingPillTone.coral,
      ),
    };

    return MetaGymGlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  booking.timeRange,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              pill,
            ],
          ),
          const SizedBox(height: 6),
          Text(
            booking.memberName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            booking.focusTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.textWarmMuted, fontSize: 12.5),
          ),
          if (booking.isUpcomingOrActive) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      backgroundColor: palette.metricPanelBg,
                      foregroundColor: palette.textPrimary,
                      side: BorderSide(color: palette.metricPanelBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.onOpenMessages,
                    child: const Text(
                      'Nhắn tin',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      backgroundColor: palette.metricPanelBg,
                      foregroundColor: palette.error,
                      side: BorderSide(
                        color: palette.error.withValues(alpha: 0.55),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.isMutating
                        ? null
                        : () => widget.onCancelBooking(booking),
                    child: const Text(
                      'Hủy ca',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      backgroundColor: MetaGymTheme.brandOrange,
                      foregroundColor: MetaGymTheme.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.isMutating
                        ? null
                        : () => widget.onCompleteBooking(booking),
                    child: const Text(
                      'Hoàn tất',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMemberCard(
    BuildContext context,
    CoachMemberSummary member,
    CoachMembersService? service,
  ) {
    final palette = MetaGymTheme.paletteOf(context);
    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          CoachingAvatar(
            fullName: member.memberFullName,
            size: 42,
            round: true,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member.memberFullName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                CoachingPill(
                  label: member.statusLabel,
                  tone: member.status == 'ACTIVE'
                      ? CoachingPillTone.green
                      : CoachingPillTone.amber,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Nhắn tin',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: widget.onOpenMessages,
            icon: MetaGymSvgIcon(MetaGymIcons.commChat, size: 20, fallbackIcon: Icons.chat_bubble_outline_rounded),
          ),
        ],
      ),
    );

    return MetaGymGlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: service == null
          ? content
          : InkWell(
              borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
              onTap: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => CoachMemberDetailPage(
                      memberId: member.memberId,
                      service: service,
                    ),
                  ),
                );
                if (mounted) await widget.onRefresh();
              },
              child: content,
            ),
    );
  }
}

// =============================================================================
// Focused UI Helpers (1:1 với MemberDashboardView + DESIGN.md)
// =============================================================================

class _CoachQuickActionTile extends StatelessWidget {
  const _CoachQuickActionTile({
    required this.icon,
    this.icon3dAsset,
    required this.label,
    required this.onTap,
    required this.useSolidFallback,
  });

  final IconData icon;
  final String? icon3dAsset;
  final String label;
  final VoidCallback onTap;
  final bool useSolidFallback;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: isLight
                ? palette.surfaceSolid
                : (useSolidFallback ? const Color(0xFF302923) : null),
            gradient: isLight || useSolidFallback
                ? null
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xC637302A), Color(0xBB2C2621)],
                  ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isLight ? palette.borderSolid : const Color(0xB7ADA396),
              width: isLight ? 1.0 : 1.1,
            ),
            boxShadow: isLight
                ? const [
                    BoxShadow(
                      color: Color(0x0D0F172A),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            splashColor: isLight
                ? palette.primaryText.withValues(alpha: 0.08)
                : const Color(0x20FFFFFF),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 74),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: icon3dAsset != null ? 7 : 10,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon3dAsset != null) ...[
                      MetaGym3dIcon(icon3dAsset!, size: 34, fallbackIcon: icon),
                      const SizedBox(height: 4),
                    ] else ...[
                      MetaGymResolvedIcon(
                        icon,
                        size: 22,
                        fallbackColor: palette.primaryText,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CoachWeekBubble extends StatelessWidget {
  const _CoachWeekBubble({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 17,
          height: 17,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? MetaGymTheme.brandOrange : palette.metricPanelBg,
            border: Border.all(
              color: active
                  ? MetaGymTheme.brandOrange
                  : palette.metricPanelBorder,
              width: 0.9,
            ),
          ),
          alignment: Alignment.center,
          child: active
              ? const Icon(Icons.check_rounded, size: 11, color: Colors.white)
              : null,
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: active ? palette.textPrimary : palette.textWarmMuted,
            fontSize: 9.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _CompactBentoBadge extends StatelessWidget {
  const _CompactBentoBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          fontFeatures: MetaGymTheme.tabularFigures,
        ),
      ),
    );
  }
}

class _CoachSectionHeader extends StatelessWidget {
  const _CoachSectionHeader({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Row(
      children: [
        MetaGymResolvedIcon(icon, size: 16, fallbackColor: palette.reflection),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _CoachMenuRow extends StatelessWidget {
  const _CoachMenuRow({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 58),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: MetaGymResolvedIcon(icon, size: 18, fallbackColor: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textWarmMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              MetaGymSvgIcon(MetaGymIcons.commonChevronRight, size: 20, fallbackIcon: Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoachBookingTile extends StatelessWidget {
  const _CoachBookingTile({required this.entry, required this.onTap});

  final _CoachBookingEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final pill = switch (entry.status) {
      'COMPLETED' => const CoachingPill(
        label: 'Hoàn thành',
        tone: CoachingPillTone.green,
      ),
      'CANCELLED' || 'NO_SHOW' || 'MEMBER_ABSENT' => const CoachingPill(
        label: 'Đã hủy',
        tone: CoachingPillTone.neutral,
      ),
      _ => const CoachingPill(
        label: 'Đã xác nhận',
        tone: CoachingPillTone.coral,
      ),
    };

    return MetaGymGlassCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MetaGymTheme.radiusCard),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              CoachingAvatar(fullName: entry.memberName, size: 38, round: true),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.memberName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${entry.timeRange} · ${entry.focusTitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textWarmMuted,
                        fontSize: 11.5,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              pill,
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekdaySelectorButton extends StatelessWidget {
  const _WeekdaySelectorButton({
    required this.label,
    required this.selected,
    required this.hasSessions,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool hasSessions;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    return Material(
      color: selected
          ? MetaGymTheme.brandOrange
          : (isLight ? palette.surfaceSolid : const Color(0xC42B2622)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected
              ? MetaGymTheme.brandOrange
              : (isLight ? palette.borderSolid : const Color(0x9A8C8176)),
          width: 1.1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : palette.textWarmMuted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (hasSessions) ...[
                const SizedBox(height: 3),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? Colors.white : MetaGymTheme.brandOrange,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    return Material(
      color: selected
          ? (isLight ? MetaGymTheme.brandOrange : const Color(0xFF472C22))
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected
            ? const BorderSide(color: MetaGymTheme.brandOrange, width: 1.2)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected
                      ? (isLight ? Colors.white : palette.textPrimary)
                      : palette.textWarmMuted,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CoachModalSheet extends StatelessWidget {
  const _CoachModalSheet({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    return Container(
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        22 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: isLight ? palette.surfaceSolid : const Color(0xF0241F1B),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: isLight ? palette.borderSolid : const Color(0xA3A79D92),
          width: 1.1,
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.metricPanelBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(color: palette.textWarmMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _CoachNotificationIconButton extends StatelessWidget {
  const _CoachNotificationIconButton({
    required this.unreadCount,
    required this.onTap,
  });

  final int unreadCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    NotificationsController? notificationsCtrl;
    try {
      notificationsCtrl = Provider.of<NotificationsController>(context);
    } on ProviderNotFoundException {
      notificationsCtrl = null;
    }
    final effectiveUnread = notificationsCtrl?.unreadCount ?? unreadCount;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        MetaGymCircleIconButton(
          icon: Icons.notifications_none_rounded,
          tooltip: 'Thông báo Coach',
          onTap: onTap,
        ),
        if (effectiveUnread > 0)
          Positioned(
            right: -2,
            top: -2,
            child: IgnorePointer(
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: MetaGymTheme.brandOrange,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: palette.canvas, width: 2),
                ),
                child: Text(
                  effectiveUnread > 9 ? '9+' : '$effectiveUnread',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    height: 1.0,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
