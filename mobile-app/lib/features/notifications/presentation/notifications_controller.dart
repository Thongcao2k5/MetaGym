import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:meta_gym_app/core/network/metagym_realtime.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/notifications/data/fcm_push_service.dart';
import 'package:meta_gym_app/features/notifications/data/local_notification_service.dart';
import 'package:meta_gym_app/features/notifications/data/notifications_api.dart';
import 'package:meta_gym_app/features/notifications/domain/notification_models.dart';

class NotificationsController extends ChangeNotifier {
  NotificationsController({
    required NotificationsApi api,
    required SessionController session,
    MetaGymRealtime? realtime,
    LocalNotificationService? localNotifications,
    FcmPushService? fcmPush,
    Future<List<Map<String, dynamic>>> Function()? loadUpcomingBookings,
  }) : _apiClient = api,
       _sessionController = session,
       _realtimeClient = realtime,
       _loadUpcomingBookings = loadUpcomingBookings,
       _localNotifications =
           localNotifications ??
           (MetaGymTheme.isFlutterTestEnvironment
               ? const NoopLocalNotificationService()
               : FlutterLocalNotificationService(
                   scheduleReminders: api.isLocalDemoMode,
                 )),
       _fcmPush =
           fcmPush ??
           (MetaGymTheme.isFlutterTestEnvironment
               ? const NoopFcmPushService()
               : FirebaseFcmPushService()) {
    _sessionController.addListener(_handleSessionChanged);
    _realtimeSub = _realtimeClient?.notifications.listen(_handleRealtimePayload);
    _initServices();
    _handleSessionChanged();
  }

  final NotificationsApi _apiClient;
  final SessionController _sessionController;
  final MetaGymRealtime? _realtimeClient;
  final LocalNotificationService _localNotifications;
  final FcmPushService _fcmPush;
  final Future<List<Map<String, dynamic>>> Function()? _loadUpcomingBookings;

  final _bannerEvents = StreamController<AppNotification>.broadcast();
  final _tapEvents = StreamController<AppNotification>.broadcast();

  StreamSubscription<Map<String, dynamic>>? _realtimeSub;
  Future<void>? _localInitFuture;
  Future<void>? _fcmInitFuture;
  List<Map<String, dynamic>> _cachedBookings = const [];
  bool _hasCachedBookings = false;
  String? _activeUserId;
  NotificationsApi? _pushApi;
  AppNotification? _pendingTap;
  bool _disposed = false;

  List<AppNotification> _items = const [];
  int _unreadCount = 0;
  NotificationPreferences _preferences = NotificationPreferences.defaults;
  bool _isLoading = false;
  bool _isSavingPreferences = false;
  String? _error;

  List<AppNotification> get items => _items;
  int get unreadCount => _unreadCount;
  NotificationPreferences get preferences => _preferences;
  bool get isLoading => _isLoading;
  bool get isSavingPreferences => _isSavingPreferences;
  String? get error => _error;
  AppNotification? get pendingTap => _pendingTap;
  bool get _isCoach => _sessionController.user?.role == UserRole.coach;
  Stream<AppNotification> get bannerEvents => _bannerEvents.stream;
  Stream<AppNotification> get tapEvents => _tapEvents.stream;

  AppNotification? consumePendingTap() {
    final item = _pendingTap;
    _pendingTap = null;
    return item;
  }

  void deferPendingTap(AppNotification item) {
    _pendingTap = item;
  }

  void _emitTap(AppNotification item) {
    if (_disposed) return;
    _pendingTap = item;
    if (!_tapEvents.isClosed) {
      _tapEvents.add(item);
    }
  }

  String? _extractPayloadId(Map<String, dynamic> data) {
    for (final key in const ['id', 'notificationId', 'notification_id']) {
      final raw = data[key]?.toString().trim();
      if (raw != null && raw.isNotEmpty) {
        return raw;
      }
    }
    return null;
  }

  void _initServices() {
    _localInitFuture = _localNotifications.initialize(
      onNotificationTap: (payload) {
        if (payload != null && payload.trim().isNotEmpty && !_disposed) {
          _emitTap(
            AppNotification(
              id: 'local-${DateTime.now().millisecondsSinceEpoch}',
              kind: 'LOCAL_REMINDER',
              category: NotificationCategory.training,
              actionRoute: payload.trim(),
            ),
          );
        }
      },
    );
    unawaited(_localInitFuture!);

    _fcmInitFuture = _fcmPush.initialize(
      onForegroundMessage: (data, title, body) {
        if (_disposed || _activeUserId == null) return;
        final resolvedId = _extractPayloadId(data);
        final item = AppNotification.fromJson({
          ...data,
          'title': ?title,
          'body': ?body,
          'id': resolvedId ?? 'fcm-${DateTime.now().millisecondsSinceEpoch}',
        });
        _ingestLiveNotification(item);
      },
      onNotificationTap: (data) {
        if (_disposed) return;
        final resolvedId = _extractPayloadId(data);
        final item = AppNotification.fromJson({
          ...data,
          'id':
              resolvedId ?? 'fcm-tap-${DateTime.now().millisecondsSinceEpoch}',
        });
        _emitTap(item);
      },
    );
    unawaited(_fcmInitFuture!);
  }

  void _handleSessionChanged() {
    final user = _sessionController.user;
    final token = _sessionController.accessToken;
    final nextUserId =
        _sessionController.status == SessionStatus.authenticated &&
            (user?.role == UserRole.member || user?.role == UserRole.coach)
        ? user?.id
        : null;

    if (nextUserId == _activeUserId) {
      if (nextUserId != null && token != null && token.isNotEmpty) {
        final refreshed = _apiClient.forSession(token);
        _pushApi = refreshed;
        _fcmPush.updateBoundApi(refreshed);
      }
      return;
    }

    final previousUserId = _activeUserId;
    final previousPushApi = _pushApi;
    _activeUserId = nextUserId;
    _pushApi = (nextUserId != null && token != null && token.isNotEmpty)
        ? _apiClient.forSession(token)
        : null;

    if (previousUserId != null) {
      unawaited(_fcmPush.clearToken(previousPushApi ?? _apiClient));
      unawaited(_localNotifications.cancelAll());
    }

    _cachedBookings = const [];
    _hasCachedBookings = false;
    _items = const [];
    _unreadCount = 0;
    _preferences = NotificationPreferences.defaults;
    _error = null;
    _isLoading = false;
    if (previousUserId != null && nextUserId != null) {
      _pendingTap = null;
    }
    notifyListeners();

    if (nextUserId == null) {
      return;
    }

    unawaited(_bootstrapForUser(nextUserId));
  }

  Future<void> _bootstrapForUser(String userId) async {
    final pushApi = _pushApi;
    final syncTokenFuture = () async {
      if (pushApi == null) return;
      await _fcmInitFuture;
      if (_disposed || _activeUserId != userId) return;
      await _fcmPush.syncToken(pushApi);
    }();

    await Future.wait([
      refresh(initial: true),
      loadPreferences(),
      syncTokenFuture,
    ]);

    if (_disposed || _activeUserId != userId) return;
    await _localInitFuture;
    if (_disposed || _activeUserId != userId) return;
    final isCoach = _isCoach;
    await _localNotifications.syncDailyReminders(
      _preferences,
      isCoach: isCoach,
    );
    if (_hasCachedBookings || _preferences.ptBeforeMinutes <= 0) {
      await _localNotifications.syncBookingReminders(
        _cachedBookings,
        beforeMinutes: _preferences.ptBeforeMinutes,
        isCoach: isCoach,
      );
    }
  }

  Future<void> _refreshAndSyncBookingsFor(String userId) async {
    final loader = _loadUpcomingBookings;
    if (loader == null || _disposed || _activeUserId != userId) return;
    try {
      final fetched = await loader();
      if (_disposed || _activeUserId != userId) return;
      _cachedBookings = List<Map<String, dynamic>>.unmodifiable(
        fetched.map((booking) => Map<String, dynamic>.from(booking)),
      );
      _hasCachedBookings = true;
      await _localInitFuture;
      if (_disposed || _activeUserId != userId) return;
      await _localNotifications.syncBookingReminders(
        _cachedBookings,
        beforeMinutes: _preferences.ptBeforeMinutes,
        isCoach: _isCoach,
      );
    } catch (_) {}
  }

  void _handleRealtimePayload(Map<String, dynamic> payload) {
    if (_disposed || _activeUserId == null) return;
    final item = AppNotification.fromJson(payload);
    _ingestLiveNotification(item);
  }

  void _ingestLiveNotification(AppNotification item) {
    final userId = _activeUserId;
    if (_disposed || userId == null) return;
    if (item.id.isNotEmpty && _items.any((existing) => existing.id == item.id)) {
      return;
    }
    _items = [item, ..._items];
    if (item.isUnread) {
      _unreadCount += 1;
    }
    notifyListeners();
    if (!_bannerEvents.isClosed) {
      _bannerEvents.add(item);
    }
    final kind = item.kind.toUpperCase();
    if ((kind == 'BOOKED' ||
            kind == 'RESCHEDULED' ||
            kind == 'CANCELLED' ||
            kind == 'COMPLETED' ||
            kind == 'NO_SHOW') &&
        _loadUpcomingBookings != null) {
      unawaited(_refreshAndSyncBookingsFor(userId));
    }
  }

  Future<void> refresh({bool initial = false}) async {
    final userId = _activeUserId;
    if (userId == null) return;
    if (initial || _items.isEmpty) {
      _isLoading = true;
      _error = null;
      notifyListeners();
    }
    try {
      final listFuture = _apiClient.listNotifications(limit: 80);
      final countFuture = _apiClient
          .getUnreadCount()
          .then<int?>((count) => count)
          .catchError((_) => null);
      final list = await listFuture;
      final serverUnread = await countFuture;
      if (_disposed || _activeUserId != userId) return;
      _items = list;
      _unreadCount =
          serverUnread ?? list.where((item) => item.isUnread).length;
      _error = null;
    } catch (e) {
      if (_disposed || _activeUserId != userId) return;
      if (_items.isEmpty) {
        _error = 'Không tải được thông báo.';
      }
    } finally {
      if (!_disposed && _activeUserId == userId) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshUnreadCount() async {
    final userId = _activeUserId;
    if (userId == null) return;
    try {
      final count = await _apiClient.getUnreadCount();
      if (_disposed || _activeUserId != userId) return;
      _unreadCount = count;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadPreferences() async {
    final userId = _activeUserId;
    if (userId == null) return;
    try {
      final loaded = await _apiClient.getPreferences();
      if (_disposed || _activeUserId != userId) return;
      _preferences = loaded;
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> updatePreferences(NotificationPreferences next) async {
    final userId = _activeUserId;
    if (userId == null) return false;
    final previous = _preferences;
    _preferences = next;
    _isSavingPreferences = true;
    notifyListeners();

    if (next.workoutRemindersEnabled ||
        next.nutritionRemindersEnabled ||
        next.ptBeforeMinutes > 0) {
      await _localNotifications.requestPermissionsIfNeeded();
    }

    try {
      final saved = await _apiClient.updatePreferences(next);
      if (_disposed || _activeUserId != userId) return true;
      _preferences = saved;
      await _localInitFuture;
      if (_disposed || _activeUserId != userId) return true;
      final isCoach = _isCoach;
      await _localNotifications.syncDailyReminders(saved, isCoach: isCoach);

      if (saved.ptBeforeMinutes <= 0) {
        await _localNotifications.syncBookingReminders(
          const [],
          beforeMinutes: 0,
          isCoach: isCoach,
        );
      } else if (saved.ptBeforeMinutes != previous.ptBeforeMinutes) {
        if (!_hasCachedBookings && _loadUpcomingBookings != null) {
          try {
            final fetched = await _loadUpcomingBookings();
            if (!_disposed && _activeUserId == userId) {
              _cachedBookings = List<Map<String, dynamic>>.unmodifiable(
                fetched.map((booking) => Map<String, dynamic>.from(booking)),
              );
              _hasCachedBookings = true;
            }
          } catch (_) {
            // Keep preference update successful even if bookings refresh fails.
          }
        }
        if (!_disposed && _activeUserId == userId && _hasCachedBookings) {
          await _localNotifications.syncBookingReminders(
            _cachedBookings,
            beforeMinutes: saved.ptBeforeMinutes,
            isCoach: isCoach,
          );
        }
      }
      return true;
    } catch (_) {
      if (_disposed || _activeUserId != userId) return false;
      _preferences = previous;
      return false;
    } finally {
      if (!_disposed && _activeUserId == userId) {
        _isSavingPreferences = false;
        notifyListeners();
      }
    }
  }

  Future<void> markRead(String id) async {
    final userId = _activeUserId;
    final trimmedId = id.trim();
    if (userId == null || trimmedId.isEmpty) return;

    final index = _items.indexWhere((item) => item.id == trimmedId);
    if (index != -1 && !_items[index].isUnread) return;

    final previousItems = _items;
    final previousUnread = _unreadCount;

    if (index != -1) {
      final updated = List<AppNotification>.of(_items);
      updated[index] = updated[index].copyWith(
        readAt: DateTime.now().toUtc().toIso8601String(),
      );
      _items = updated;
    }
    _unreadCount = (_unreadCount - 1).clamp(0, 999999);
    notifyListeners();

    try {
      await _apiClient.markRead(trimmedId);
    } catch (_) {
      if (_disposed || _activeUserId != userId) return;
      _items = previousItems;
      _unreadCount = previousUnread;
      notifyListeners();
    }
  }

  Future<void> markAllRead({NotificationCategory? category}) async {
    final userId = _activeUserId;
    if (userId == null) return;
    final isFilteredCategory = category != null &&
        category != NotificationCategory.all &&
        category != NotificationCategory.unread;
    if (_unreadCount == 0 && _items.every((item) => !item.isUnread)) return;

    final previousItems = _items;
    final previousUnread = _unreadCount;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    var markedLocally = 0;
    _items = [
      for (final item in _items)
        if (!isFilteredCategory || item.category == category)
          if (item.isUnread)
            (() {
              markedLocally += 1;
              return item.copyWith(readAt: nowIso);
            })()
          else
            item
        else
          item,
    ];
    if (!isFilteredCategory) {
      _unreadCount = 0;
    } else {
      _unreadCount = (_unreadCount - markedLocally).clamp(0, 999999);
    }
    notifyListeners();

    try {
      await _apiClient.markAllRead(category: category);
      if (isFilteredCategory && !_disposed && _activeUserId == userId) {
        unawaited(refreshUnreadCount());
      }
    } catch (_) {
      if (_disposed || _activeUserId != userId) return;
      _items = previousItems;
      _unreadCount = previousUnread;
      notifyListeners();
    }
  }

  Future<void> syncUpcomingBookings(List<Map<String, dynamic>> bookings) async {
    final userId = _activeUserId;
    if (userId == null) return;
    _cachedBookings = List<Map<String, dynamic>>.unmodifiable(
      bookings.map((booking) => Map<String, dynamic>.from(booking)),
    );
    _hasCachedBookings = true;
    await _localInitFuture;
    if (_disposed || _activeUserId != userId) return;
    await _localNotifications.syncBookingReminders(
      _cachedBookings,
      beforeMinutes: _preferences.ptBeforeMinutes,
      isCoach: _isCoach,
    );
  }

  Future<void> retryTokenSyncIfNeeded() async {
    if (_disposed || _activeUserId == null) return;
    await _fcmPush.retryPendingOperations();
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionController.removeListener(_handleSessionChanged);
    unawaited(_realtimeSub?.cancel());
    unawaited(_bannerEvents.close());
    unawaited(_tapEvents.close());
    _fcmPush.dispose();
    super.dispose();
  }
}
