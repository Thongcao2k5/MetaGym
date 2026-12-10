import 'package:meta_gym_app/features/coaching/data/coach_v2_api.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_models.dart';
import 'package:meta_gym_app/features/sessions/domain/training_session.dart';

/// Ảnh chụp dữ liệu Trang chủ Coach được nạp sẵn trong lúc màn hình Splash chạy.
class CoachHomePreloadSnapshot {
  const CoachHomePreloadSnapshot({
    required this.userId,
    required this.profile,
    required this.members,
    required this.trainingSessions,
    required this.hasSessionsUpdate,
    required this.v2Bookings,
    required this.hasBookingsUpdate,
    required this.notifications,
    required this.offers,
    required this.workDays,
    required this.blocks,
    required this.hasBlocksUpdate,
    required this.hasLiveApi,
    required this.loadedAt,
    this.loadError,
  });

  final String userId;
  final CoachProfile? profile;
  final List<CoachMemberSummary> members;
  final List<TrainingSession> trainingSessions;
  final bool hasSessionsUpdate;
  final List<CoachRecord> v2Bookings;
  final bool hasBookingsUpdate;
  final List<CoachRecord> notifications;
  final List<CoachRecord> offers;
  final List<CoachRecord> workDays;
  final List<CoachRecord> blocks;
  final bool hasBlocksUpdate;
  final bool hasLiveApi;
  final DateTime loadedAt;
  final String? loadError;
}

/// Bộ đệm phiên cho dữ liệu Trang chủ Coach giữa pha Splash và `CoachHomePage`.
class CoachHomePreloadStore {
  CoachHomePreloadSnapshot? _snapshot;
  String? _inFlightUserId;
  Future<CoachHomePreloadSnapshot?>? _inFlightFuture;

  CoachHomePreloadSnapshot? peek(
    String userId, {
    Duration maxAge = const Duration(seconds: 90),
  }) {
    final snap = _snapshot;
    if (snap == null || snap.userId != userId) return null;
    if (DateTime.now().difference(snap.loadedAt) > maxAge) return null;
    return snap;
  }

  Future<CoachHomePreloadSnapshot?>? inFlightFor(String userId) {
    if (_inFlightUserId != userId) return null;
    return _inFlightFuture;
  }

  Future<CoachHomePreloadSnapshot?> runOrJoin(
    String userId,
    Future<CoachHomePreloadSnapshot> Function() loader,
  ) {
    final existing = inFlightFor(userId);
    if (existing != null) return existing;

    _inFlightUserId = userId;
    late final Future<CoachHomePreloadSnapshot?> future;
    future = () async {
      try {
        final snapshot = await loader();
        if (_inFlightUserId == userId) {
          _snapshot = snapshot;
        }
        return snapshot;
      } catch (_) {
        return null;
      } finally {
        if (identical(_inFlightFuture, future)) {
          _inFlightUserId = null;
          _inFlightFuture = null;
        }
      }
    }();
    _inFlightFuture = future;
    return future;
  }

  void save(CoachHomePreloadSnapshot snapshot) {
    _snapshot = snapshot;
  }

  void clear() {
    _snapshot = null;
    _inFlightUserId = null;
    _inFlightFuture = null;
  }
}
