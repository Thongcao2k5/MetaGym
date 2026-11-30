// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/notifications/data/notifications_api.dart';

typedef FcmForegroundMessageHandler = void Function(Map<String, dynamic> data, String? title, String? body);
typedef FcmNotificationTapHandler = void Function(Map<String, dynamic> data);

abstract class FcmPushService {
  Future<void> initialize({
    FcmForegroundMessageHandler? onForegroundMessage,
    FcmNotificationTapHandler? onNotificationTap,
  });

  Future<void> syncToken(NotificationsApi api);
  void updateBoundApi(NotificationsApi api);
  Future<void> clearToken(NotificationsApi api);
  Future<void> retryPendingOperations();
  void dispose();
}

class NoopFcmPushService implements FcmPushService {
  const NoopFcmPushService();

  @override
  Future<void> initialize({
    FcmForegroundMessageHandler? onForegroundMessage,
    FcmNotificationTapHandler? onNotificationTap,
  }) async {}

  @override
  Future<void> syncToken(NotificationsApi api) async {}

  @override
  void updateBoundApi(NotificationsApi api) {}

  @override
  Future<void> clearToken(NotificationsApi api) async {}

  @override
  Future<void> retryPendingOperations() async {}

  @override
  void dispose() {}
}

@pragma('vm:entry-point')
Future<void> metaGymFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {}
}

class FirebaseFcmPushService implements FcmPushService {
  FirebaseFcmPushService({
    @visibleForTesting this.bypassTestGuard = false,
    @visibleForTesting Future<void> Function()? initializeFirebase,
    @visibleForTesting Future<void> Function()? requestPermission,
    @visibleForTesting Future<String?> Function()? getToken,
    @visibleForTesting Stream<String>? onTokenRefreshStream,
  }) : _initializeFirebase = initializeFirebase,
       _requestPermission = requestPermission,
       _getToken = getToken,
       _onTokenRefreshStream = onTokenRefreshStream;

  final bool bypassTestGuard;
  final Future<void> Function()? _initializeFirebase;
  final Future<void> Function()? _requestPermission;
  final Future<String?> Function()? _getToken;
  final Stream<String>? _onTokenRefreshStream;

  Future<void>? _initFuture;
  bool _firebaseAvailable = false;
  String? _lastSyncedToken;
  NotificationsApi? _lastSyncedApi;
  NotificationsApi? _boundApi;
  ({NotificationsApi api, String token})? _pendingUnregister;
  bool _pendingRetrySync = false;
  Future<void> _tokenOpChain = Future<void>.value();
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onOpenedSub;

  Future<void> _enqueueTokenOp(Future<void> Function() op) {
    final next = _tokenOpChain.catchError((_) {}).then((_) => op());
    _tokenOpChain = next;
    return next;
  }

  @override
  Future<void> initialize({
    FcmForegroundMessageHandler? onForegroundMessage,
    FcmNotificationTapHandler? onNotificationTap,
  }) {
    return _initFuture ??= _doInitialize(
      onForegroundMessage: onForegroundMessage,
      onNotificationTap: onNotificationTap,
    );
  }

  Future<void> _doInitialize({
    FcmForegroundMessageHandler? onForegroundMessage,
    FcmNotificationTapHandler? onNotificationTap,
  }) async {
    if (!bypassTestGuard && MetaGymTheme.isFlutterTestEnvironment) return;
    try {
      await (_initializeFirebase?.call() ??
          (Firebase.apps.isEmpty
              ? Firebase.initializeApp()
              : Future<void>.value()));
      _firebaseAvailable = true;
    } catch (_) {
      // Missing google-services.json / GoogleService-Info.plist in dev environment:
      // degrade gracefully while keeping Realtime + Local Notifications active.
      _firebaseAvailable = false;
      return;
    }

    try {
      if (_initializeFirebase == null) {
        FirebaseMessaging.onBackgroundMessage(
          metaGymFirebaseMessagingBackgroundHandler,
        );
        final messaging = FirebaseMessaging.instance;
        await (_requestPermission?.call() ??
            messaging.requestPermission(
              alert: true,
              badge: true,
              sound: true,
            ));

        _tokenRefreshSub =
            (_onTokenRefreshStream ?? messaging.onTokenRefresh).listen((token) {
              final trimmed = token.trim();
              if (trimmed.isEmpty) return;
              unawaited(_enqueueTokenOp(() async {
                final api = _boundApi;
                if (api == null) return;
                await _register(api, trimmed);
              }));
            });

        _onMessageSub = FirebaseMessaging.onMessage.listen((message) {
          if (onForegroundMessage == null) return;
          onForegroundMessage(
            _normalizeData(message.data),
            message.notification?.title,
            message.notification?.body,
          );
        });

        _onOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
          onNotificationTap?.call(_normalizeData(message.data));
        });

        final initialMessage = await messaging.getInitialMessage();
        if (initialMessage != null) {
          onNotificationTap?.call(_normalizeData(initialMessage.data));
        }
      } else {
        await _requestPermission?.call();
        if (_onTokenRefreshStream != null) {
          _tokenRefreshSub = _onTokenRefreshStream.listen((token) {
            final trimmed = token.trim();
            if (trimmed.isEmpty) return;
            unawaited(_enqueueTokenOp(() async {
              final api = _boundApi;
              if (api == null) return;
              await _register(api, trimmed);
            }));
          });
        }
      }
    } catch (_) {
      // Non-blocking fallback if Firebase Messaging is unavailable on platform.
    }

    final pendingApi = _boundApi;
    if (_firebaseAvailable &&
        pendingApi != null &&
        (_lastSyncedToken == null || !identical(_lastSyncedApi, pendingApi))) {
      await _enqueueTokenOp(() async {
        if (!identical(_boundApi, pendingApi) || !_firebaseAvailable) return;
        await _syncTokenForApi(pendingApi);
      });
    }
  }

  @override
  void updateBoundApi(NotificationsApi api) {
    final previousBound = _boundApi;
    _boundApi = api;
    if (previousBound != null && identical(_lastSyncedApi, previousBound)) {
      _lastSyncedApi = api;
    }
  }

  @override
  Future<void> syncToken(NotificationsApi api) async {
    _boundApi = api;
    final init = _initFuture;
    if (init != null) {
      await init;
    }
    if (!identical(_boundApi, api) ||
        !_firebaseAvailable ||
        (!bypassTestGuard && MetaGymTheme.isFlutterTestEnvironment)) {
      return;
    }
    await _enqueueTokenOp(() async {
      if (!identical(_boundApi, api) || !_firebaseAvailable) return;
      if (_lastSyncedToken != null && identical(_lastSyncedApi, api)) return;
      await _syncTokenForApi(api);
    });
  }

  Future<void>? _syncInFlight;

  Future<void> _syncTokenForApi(NotificationsApi api) {
    if (_syncInFlight case final inFlight?) return inFlight;
    final future = () async {
      try {
        final token =
            await (_getToken?.call() ?? FirebaseMessaging.instance.getToken());
        if (!identical(_boundApi, api)) return;
        if (token != null && token.trim().isNotEmpty) {
          await _register(api, token.trim());
        }
      } catch (_) {
        if (identical(_boundApi, api)) {
          _pendingRetrySync = true;
        }
      }
    }();
    return _syncInFlight = future.whenComplete(() {
      _syncInFlight = null;
    });
  }

  Future<void> _register(NotificationsApi api, String token) async {
    if (!identical(_boundApi, api) ||
        (token == _lastSyncedToken && identical(_lastSyncedApi, api))) {
      return;
    }
    try {
      await api.registerDeviceToken(
        token: token,
        platform: _platformName(),
      );
      if (identical(_boundApi, api)) {
        _lastSyncedToken = token;
        _lastSyncedApi = api;
        _pendingRetrySync = false;
        if (_pendingUnregister?.token == token) {
          _pendingUnregister = null;
        }
      }
    } catch (_) {
      if (identical(_boundApi, api)) {
        _pendingRetrySync = true;
      }
    }
  }

  @override
  Future<void> clearToken(NotificationsApi api) async {
    final cachedToken = _lastSyncedToken;
    if (identical(_boundApi, api)) {
      _boundApi = null;
      _pendingRetrySync = false;
    }
    if (identical(_boundApi, null) || identical(_lastSyncedApi, api)) {
      _lastSyncedToken = null;
      _lastSyncedApi = null;
    }
    if (!bypassTestGuard && MetaGymTheme.isFlutterTestEnvironment) {
      return;
    }
    await _enqueueTokenOp(() async {
      String? token = cachedToken;
      if ((token == null || token.trim().isEmpty) && _firebaseAvailable) {
        try {
          token = await (_getToken?.call() ??
              FirebaseMessaging.instance.getToken());
        } catch (_) {}
      }
      final trimmed = token?.trim();
      if (trimmed == null || trimmed.isEmpty) return;
      try {
        await api.unregisterDeviceToken(trimmed);
        if (_pendingUnregister?.token == trimmed) {
          _pendingUnregister = null;
        }
      } catch (_) {
        _pendingUnregister = (api: api, token: trimmed);
      }
    });
  }

  @override
  Future<void> retryPendingOperations() async {
    if (!bypassTestGuard && MetaGymTheme.isFlutterTestEnvironment) {
      return;
    }
    final init = _initFuture;
    if (init != null) {
      await init;
    }
    await _enqueueTokenOp(() async {
      final pendingUnreg = _pendingUnregister;
      if (pendingUnreg != null) {
        try {
          await pendingUnreg.api.unregisterDeviceToken(pendingUnreg.token);
          _pendingUnregister = null;
        } catch (_) {
          // Keep _pendingUnregister for next retry.
        }
      }
      final boundApi = _boundApi;
      if (boundApi != null &&
          _firebaseAvailable &&
          (_pendingRetrySync ||
              _lastSyncedToken == null ||
              !identical(_lastSyncedApi, boundApi))) {
        await _syncTokenForApi(boundApi);
      }
    });
  }

  String _platformName() {
    if (kIsWeb) return 'WEB';
    if (Platform.isIOS) return 'IOS';
    return 'ANDROID';
  }

  Map<String, dynamic> _normalizeData(Map<String, dynamic> raw) {
    final out = <String, dynamic>{};
    for (final entry in raw.entries) {
      final val = entry.value;
      if (val is String && (val.startsWith('{') || val.startsWith('['))) {
        try {
          out[entry.key] = jsonDecode(val);
          continue;
        } catch (_) {}
      }
      out[entry.key] = val;
    }
    return out;
  }

  @override
  void dispose() {
    unawaited(_tokenRefreshSub?.cancel());
    unawaited(_onMessageSub?.cancel());
    unawaited(_onOpenedSub?.cancel());
  }
}
