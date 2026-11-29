import 'package:meta_gym_app/features/coaching/domain/member_coaching_models.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';
import 'package:meta_gym_app/features/progress/domain/progress_models.dart';
import 'package:meta_gym_app/features/sessions/domain/training_session.dart';
import 'package:meta_gym_app/features/training/domain/nutrition_models.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';

/// Ảnh chụp dữ liệu Trang chủ Hội viên được nạp sẵn trong lúc màn hình Splash chạy.
class MemberHomeSnapshot {
  const MemberHomeSnapshot({
    required this.userId,
    required this.memberships,
    required this.plans,
    required this.activeRelationship,
    required this.coachNames,
    required this.coachRequests,
    required this.activeNutrition,
    required this.activePlan,
    required this.sessions,
    required this.progressSummary,
    required this.loadedAt,
    this.articles = const [],
    this.loadError,
  });

  final String userId;
  final List<Membership> memberships;
  final List<MembershipPlan> plans;
  final MemberCoachRelationship? activeRelationship;
  final Map<String, String> coachNames;
  final List<MemberCoachRequest> coachRequests;
  final NutritionGuide? activeNutrition;
  final TrainingPlan? activePlan;
  final List<TrainingSession> sessions;
  final ProgressSummary? progressSummary;
  final DateTime loadedAt;
  final List<NewsArticle> articles;
  final String? loadError;
}

/// Bộ đệm phiên cho dữ liệu Trang chủ Hội viên giữa pha Splash và `MemberDashboardView`.
class MemberHomePreloadStore {
  MemberHomeSnapshot? _snapshot;
  String? _inFlightUserId;
  Future<MemberHomeSnapshot?>? _inFlightFuture;

  MemberHomeSnapshot? peek(
    String userId, {
    Duration maxAge = const Duration(seconds: 90),
  }) {
    final snap = _snapshot;
    if (snap == null || snap.userId != userId) return null;
    if (DateTime.now().difference(snap.loadedAt) > maxAge) return null;
    return snap;
  }

  Future<MemberHomeSnapshot?>? inFlightFor(String userId) {
    if (_inFlightUserId != userId) return null;
    return _inFlightFuture;
  }

  Future<MemberHomeSnapshot?> runOrJoin(
    String userId,
    Future<MemberHomeSnapshot> Function() loader,
  ) {
    final existing = inFlightFor(userId);
    if (existing != null) return existing;

    _inFlightUserId = userId;
    late final Future<MemberHomeSnapshot?> future;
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

  void save(MemberHomeSnapshot snapshot) {
    _snapshot = snapshot;
  }

  void clear() {
    _snapshot = null;
    _inFlightUserId = null;
    _inFlightFuture = null;
  }
}
