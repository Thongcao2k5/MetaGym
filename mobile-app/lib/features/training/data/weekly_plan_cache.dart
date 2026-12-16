import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';

class WeeklyPlanCacheKey {
  const WeeklyPlanCacheKey({
    required this.userId,
    required this.memberId,
    required this.kind,
    required this.weekStart,
  });

  final String userId;
  final String memberId;
  final WeeklyPlanKind kind;
  final String weekStart;

  String get scopeKey => '$userId|$memberId|${kind.wire}';
  String get fullKey => '$userId|$memberId|${kind.wire}|$weekStart';
}

class WeeklyPlanCache {
  WeeklyPlanCache._();

  static final WeeklyPlanCache instance = WeeklyPlanCache._();

  final Map<String, WeeklyPlanBundle> _bundles = <String, WeeklyPlanBundle>{};
  final Map<String, int> _scopeSeq = <String, int>{};

  int beginRequest(String scopeKey) {
    final next = (_scopeSeq[scopeKey] ?? 0) + 1;
    _scopeSeq[scopeKey] = next;
    return next;
  }

  bool isLatestRequest(String scopeKey, int token) =>
      (_scopeSeq[scopeKey] ?? 0) == token;

  WeeklyPlanBundle? getBundle(WeeklyPlanCacheKey key) => _bundles[key.fullKey];

  bool putBundleIfLatest(
    WeeklyPlanCacheKey key,
    int token,
    WeeklyPlanBundle bundle,
  ) {
    if (!isLatestRequest(key.scopeKey, token)) return false;
    _bundles[key.fullKey] = bundle;
    return true;
  }

  void invalidateMemberKind({
    required String userId,
    required String memberId,
    required WeeklyPlanKind kind,
  }) {
    final prefix = '$userId|$memberId|${kind.wire}|';
    _bundles.removeWhere((k, _) => k.startsWith(prefix));
  }

  void clearForUser(String userId) {
    final prefix = '$userId|';
    _bundles.removeWhere((k, _) => k.startsWith(prefix));
    _scopeSeq.removeWhere((k, _) => k.startsWith(prefix));
  }

  void clearAll() {
    _bundles.clear();
    _scopeSeq.clear();
  }
}
