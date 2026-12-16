import 'package:meta_gym_app/features/training/domain/training_models.dart';

enum WeeklyPlanKind {
  training('TRAINING'),
  nutrition('NUTRITION');

  const WeeklyPlanKind(this.wire);
  final String wire;

  static WeeklyPlanKind fromWire(String? value) =>
      value == 'NUTRITION' ? nutrition : training;
}

enum WeeklyDraftStatus {
  open('OPEN'),
  published('PUBLISHED'),
  superseded('SUPERSEDED'),
  discarded('DISCARDED');

  const WeeklyDraftStatus(this.wire);
  final String wire;

  static WeeklyDraftStatus fromWire(String? value) => switch (value) {
    'PUBLISHED' => published,
    'SUPERSEDED' => superseded,
    'DISCARDED' => discarded,
    _ => open,
  };
}

enum WeeklyDraftSource {
  manual('MANUAL'),
  copyPreviousWeek('COPY_PREVIOUS_WEEK'),
  ai('AI');

  const WeeklyDraftSource(this.wire);
  final String wire;

  static WeeklyDraftSource fromWire(String? value) => switch (value) {
    'COPY_PREVIOUS_WEEK' => copyPreviousWeek,
    'AI' => ai,
    _ => manual,
  };

  String get labelVi => switch (this) {
    manual => 'Nhập tay',
    copyPreviousWeek => 'Sao chép tuần trước',
    ai => 'AI đề xuất',
  };
}

class WeeklyPlanDates {
  const WeeklyPlanDates._();

  static String? pastDaysNotice(String weekStart, [DateTime? now]) {
    final start = parseIsoDate(weekStart);
    if (start == null) return null;
    final count = vietnamToday(now).difference(start).inDays;
    if (count <= 0) return null;
    if (count >= 7) {
      return 'Tuần này đã kết thúc. Kiểm tra lại ngày trước khi gửi.';
    }
    final days = count == 1 ? 'Thứ Hai' : 'Từ thứ Hai đến thứ ${count + 1}';
    return '$days đã qua. Bạn có thể chỉnh sửa hoặc giữ nguyên cả tuần.';
  }

  static DateTime vietnamNow([DateTime? now]) =>
      (now ?? DateTime.now()).toUtc().add(const Duration(hours: 7));

  static DateTime vietnamToday([DateTime? now]) {
    final vn = vietnamNow(now);
    return DateTime.utc(vn.year, vn.month, vn.day);
  }

  static DateTime? parseIsoDate(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(trimmed);
    if (match == null) return null;
    final y = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!);
    final d = int.parse(match.group(3)!);
    final dt = DateTime.utc(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return dt;
  }

  static String formatIso(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String weekStartForDate(DateTime date) {
    final utc = DateTime.utc(date.year, date.month, date.day);
    final monday = utc.subtract(Duration(days: utc.weekday - 1));
    return formatIso(monday);
  }

  static String resolveCurrentWeekStart([DateTime? now]) =>
      weekStartForDate(vietnamToday(now));

  static String weekEndFor(String weekStart) {
    final monday = parseIsoDate(weekStart)!;
    return formatIso(monday.add(const Duration(days: 6)));
  }

  static String adjacentWeekStart(String weekStart, int deltaWeeks) {
    final monday = parseIsoDate(weekStart)!;
    return formatIso(monday.add(Duration(days: deltaWeeks * 7)));
  }

  static String dateForWeekday(String weekStart, int weekday1To7) {
    final monday = parseIsoDate(weekStart)!;
    return formatIso(monday.add(Duration(days: weekday1To7 - 1)));
  }

  static bool isDateInWeek(String isoDate, String weekStart) {
    final d = parseIsoDate(isoDate);
    final start = parseIsoDate(weekStart);
    if (d == null || start == null) return false;
    final end = start.add(const Duration(days: 6));
    return !d.isBefore(start) && !d.isAfter(end);
  }

  static bool isCurrentWeek(String weekStart, [DateTime? now]) =>
      weekStart == resolveCurrentWeekStart(now);

  static bool isFutureWeek(String weekStart, [DateTime? now]) =>
      weekStart.compareTo(resolveCurrentWeekStart(now)) > 0;

  static String formatDateVi(String isoDate) {
    final dt = parseIsoDate(isoDate);
    if (dt == null) return isoDate;
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$d/$m/${dt.year}';
  }

  static String formatRangeVi(String weekStart) {
    final start = parseIsoDate(weekStart);
    if (start == null) return weekStart;
    final end = start.add(const Duration(days: 6));
    final sd = start.day.toString().padLeft(2, '0');
    final sm = start.month.toString().padLeft(2, '0');
    final ed = end.day.toString().padLeft(2, '0');
    final em = end.month.toString().padLeft(2, '0');
    if (start.year == end.year) {
      return '$sd/$sm – $ed/$em/${end.year}';
    }
    return '$sd/$sm/${start.year} – $ed/$em/${end.year}';
  }

  static String relativeLabelVi(String weekStart, [DateTime? now]) {
    final cur = resolveCurrentWeekStart(now);
    if (weekStart == cur) return 'Tuần này';
    if (weekStart == adjacentWeekStart(cur, 1)) return 'Tuần sau';
    if (weekStart == adjacentWeekStart(cur, -1)) return 'Tuần trước';
    return weekStart.compareTo(cur) > 0 ? 'Tuần tương lai' : 'Tuần cũ';
  }

  static String statPeriodLabelVi(
    DateTime selectedDate, {
    required bool isWeekMode,
    DateTime? now,
  }) {
    if (isWeekMode) {
      final weekStart = weekStartForDate(selectedDate);
      final cur = resolveCurrentWeekStart(now);
      if (weekStart == cur) return 'Tuần này';
      if (weekStart == adjacentWeekStart(cur, 1)) return 'Tuần sau';
      if (weekStart == adjacentWeekStart(cur, -1)) return 'Tuần trước';
      return 'Buổi trong tuần';
    }
    final vn = vietnamToday(now);
    if (selectedDate.year == vn.year && selectedDate.month == vn.month) {
      return 'Tháng này';
    }
    return 'Trong tháng';
  }
}

class WeeklyPlanHealthWarning {
  const WeeklyPlanHealthWarning({
    required this.severity,
    required this.code,
    required this.message,
    this.itemRef,
  });

  factory WeeklyPlanHealthWarning.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    return WeeklyPlanHealthWarning(
      severity: json['severity']?.toString() ?? 'WARNING',
      code: json['code']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      itemRef: json['itemRef']?.toString(),
    );
  }

  final String severity;
  final String code;
  final String message;
  final String? itemRef;

  bool get isDanger => severity == 'DANGER';
}

class WeeklyPlanMemberSummary {
  const WeeklyPlanMemberSummary({
    required this.memberId,
    required this.fullName,
    this.fitnessGoal,
    this.healthNotes,
    this.injuryNotes,
    this.dietaryPreferences,
  });

  factory WeeklyPlanMemberSummary.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    return WeeklyPlanMemberSummary(
      memberId: json['memberId']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? '',
      fitnessGoal: json['fitnessGoal']?.toString(),
      healthNotes: json['healthNotes']?.toString(),
      injuryNotes: json['injuryNotes']?.toString(),
      dietaryPreferences: json['dietaryPreferences']?.toString(),
    );
  }

  final String memberId;
  final String fullName;
  final String? fitnessGoal;
  final String? healthNotes;
  final String? injuryNotes;
  final String? dietaryPreferences;
}

class WeeklyPlanDraft {
  const WeeklyPlanDraft({
    required this.id,
    required this.relationshipId,
    required this.memberId,
    required this.coachId,
    required this.kind,
    required this.weekStart,
    required this.weekEnd,
    required this.status,
    required this.source,
    required this.title,
    required this.payload,
    required this.revision,
    this.summary,
    this.sources = const [],
    this.healthWarnings = const [],
    this.conversationId,
    this.publishedPlanId,
    this.supersededByDraftId,
    this.updatedAt,
  });

  factory WeeklyPlanDraft.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    final weekStart =
        json['weekStart']?.toString() ??
        WeeklyPlanDates.resolveCurrentWeekStart();
    return WeeklyPlanDraft(
      id: json['id']?.toString() ?? json['draftId']?.toString() ?? '',
      relationshipId: json['relationshipId']?.toString() ?? '',
      memberId: json['memberId']?.toString() ?? '',
      coachId: json['coachId']?.toString() ?? '',
      kind: WeeklyPlanKind.fromWire(json['kind']?.toString()),
      weekStart: weekStart,
      weekEnd:
          json['weekEnd']?.toString() ?? WeeklyPlanDates.weekEndFor(weekStart),
      status: WeeklyDraftStatus.fromWire(json['status']?.toString()),
      source: WeeklyDraftSource.fromWire(json['source']?.toString()),
      title:
          json['title']?.toString() ??
          (json['payload'] is Map
              ? (json['payload']['title']?.toString() ?? '')
              : ''),
      payload: json['payload'] is Map
          ? Map<String, dynamic>.from(json['payload'] as Map)
          : const <String, dynamic>{},
      summary: json['summary']?.toString(),
      sources: (json['sources'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      healthWarnings: (json['healthWarnings'] as List? ?? const [])
          .whereType<Map>()
          .map(WeeklyPlanHealthWarning.fromJson)
          .toList(),
      revision: (json['revision'] as num?)?.toInt() ?? 1,
      conversationId: json['conversationId']?.toString(),
      publishedPlanId: json['publishedPlanId']?.toString(),
      supersededByDraftId: json['supersededByDraftId']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }

  final String id;
  final String relationshipId;
  final String memberId;
  final String coachId;
  final WeeklyPlanKind kind;
  final String weekStart;
  final String weekEnd;
  final WeeklyDraftStatus status;
  final WeeklyDraftSource source;
  final String title;
  final Map<String, dynamic> payload;
  final String? summary;
  final List<Map<String, dynamic>> sources;
  final List<WeeklyPlanHealthWarning> healthWarnings;
  final int revision;
  final String? conversationId;
  final String? publishedPlanId;
  final String? supersededByDraftId;
  final String? updatedAt;

  bool get isOpen => status == WeeklyDraftStatus.open;
  bool get isSuperseded => status == WeeklyDraftStatus.superseded;
  bool get hasBlockingDanger => healthWarnings.any((w) => w.isDanger);

  TrainingPlan toTrainingPlan() {
    return TrainingPlan.fromJson({
      'id': id,
      'title': title.isNotEmpty ? title : (payload['title'] ?? 'Bản nháp'),
      'status': 'DRAFT',
      'version': revision,
      'relationshipId': relationshipId,
      'coachId': coachId,
      'goal': payload['goal'],
      'aiReviewNotes': payload['aiReviewNotes'] ?? summary,
      'weekStart': weekStart,
      'startDate': weekStart,
      'endDate': weekEnd,
      'days': payload['days'] ?? const [],
    });
  }

  String get nutritionNotes => payload['notes']?.toString() ?? '';

  List<Map<String, dynamic>> get nutritionItems =>
      (payload['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
}

class WeeklyPlanHistoryEntry {
  const WeeklyPlanHistoryEntry({
    required this.id,
    required this.title,
    required this.version,
    required this.status,
    this.weekStart,
    this.publishedAt,
    this.archivedAt,
  });

  factory WeeklyPlanHistoryEntry.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    return WeeklyPlanHistoryEntry(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      version: (json['version'] as num?)?.toInt() ?? 1,
      status: json['status']?.toString() ?? 'ARCHIVED',
      weekStart: json['weekStart']?.toString(),
      publishedAt: json['publishedAt']?.toString(),
      archivedAt: json['archivedAt']?.toString(),
    );
  }

  final String id;
  final String title;
  final int version;
  final String status;
  final String? weekStart;
  final String? publishedAt;
  final String? archivedAt;
}

class WeeklyPlanBundle {
  const WeeklyPlanBundle({
    required this.relationshipStatus,
    required this.kind,
    required this.weekStart,
    required this.weekEnd,
    required this.isCurrentWeek,
    required this.isFutureWeek,
    required this.canCopyPreviousWeek,
    required this.previousWeekStart,
    required this.legacyUnmappedCount,
    required this.hasBlockingDanger,
    this.member,
    this.relationshipId,
    this.publishedRaw,
    this.draft,
    this.history = const [],
    this.copyDisabledReason,
    this.healthWarnings = const [],
  });

  factory WeeklyPlanBundle.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    final weekStart =
        json['weekStart']?.toString() ??
        WeeklyPlanDates.resolveCurrentWeekStart();
    return WeeklyPlanBundle(
      member: json['member'] is Map
          ? WeeklyPlanMemberSummary.fromJson(json['member'])
          : null,
      relationshipId: json['relationshipId']?.toString(),
      relationshipStatus: json['relationshipStatus']?.toString() ?? 'ACTIVE',
      kind: WeeklyPlanKind.fromWire(json['kind']?.toString()),
      weekStart: weekStart,
      weekEnd:
          json['weekEnd']?.toString() ?? WeeklyPlanDates.weekEndFor(weekStart),
      isCurrentWeek: json['isCurrentWeek'] == true,
      isFutureWeek: json['isFutureWeek'] == true,
      publishedRaw: json['published'] is Map
          ? Map<String, dynamic>.from(json['published'] as Map)
          : null,
      draft: json['draft'] is Map
          ? WeeklyPlanDraft.fromJson(json['draft'])
          : null,
      history: (json['history'] as List? ?? const [])
          .whereType<Map>()
          .map(WeeklyPlanHistoryEntry.fromJson)
          .toList(),
      canCopyPreviousWeek: json['canCopyPreviousWeek'] == true,
      previousWeekStart:
          json['previousWeekStart']?.toString() ??
          WeeklyPlanDates.adjacentWeekStart(weekStart, -1),
      copyDisabledReason: json['copyDisabledReason']?.toString(),
      legacyUnmappedCount: (json['legacyUnmappedCount'] as num?)?.toInt() ?? 0,
      healthWarnings: (json['healthWarnings'] as List? ?? const [])
          .whereType<Map>()
          .map(WeeklyPlanHealthWarning.fromJson)
          .toList(),
      hasBlockingDanger: json['hasBlockingDanger'] == true,
    );
  }

  final WeeklyPlanMemberSummary? member;
  final String? relationshipId;
  final String relationshipStatus;
  final WeeklyPlanKind kind;
  final String weekStart;
  final String weekEnd;
  final bool isCurrentWeek;
  final bool isFutureWeek;
  final Map<String, dynamic>? publishedRaw;
  final WeeklyPlanDraft? draft;
  final List<WeeklyPlanHistoryEntry> history;
  final bool canCopyPreviousWeek;
  final String previousWeekStart;
  final String? copyDisabledReason;
  final int legacyUnmappedCount;
  final List<WeeklyPlanHealthWarning> healthWarnings;
  final bool hasBlockingDanger;

  bool get isEditable => relationshipStatus == 'ACTIVE';

  TrainingPlan? get publishedTrainingPlan =>
      publishedRaw != null && kind == WeeklyPlanKind.training
      ? TrainingPlan.fromJson(publishedRaw)
      : null;
}

class WeeklyPlanPreview {
  const WeeklyPlanPreview({
    required this.draft,
    required this.kind,
    required this.weekStart,
    required this.weekEnd,
    required this.weekLabel,
    required this.hasBlockingDanger,
    required this.isEmpty,
    required this.canPublish,
    this.member,
    this.currentPublished,
    this.healthWarnings = const [],
  });

  factory WeeklyPlanPreview.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    final weekStart =
        json['weekStart']?.toString() ??
        WeeklyPlanDates.resolveCurrentWeekStart();
    return WeeklyPlanPreview(
      draft: WeeklyPlanDraft.fromJson(json['draft']),
      member: json['member'] is Map
          ? WeeklyPlanMemberSummary.fromJson(json['member'])
          : null,
      kind: WeeklyPlanKind.fromWire(json['kind']?.toString()),
      weekStart: weekStart,
      weekEnd:
          json['weekEnd']?.toString() ?? WeeklyPlanDates.weekEndFor(weekStart),
      weekLabel:
          json['weekLabel']?.toString() ??
          WeeklyPlanDates.formatRangeVi(weekStart),
      currentPublished: json['currentPublished'] is Map
          ? Map<String, dynamic>.from(json['currentPublished'] as Map)
          : null,
      healthWarnings: (json['healthWarnings'] as List? ?? const [])
          .whereType<Map>()
          .map(WeeklyPlanHealthWarning.fromJson)
          .toList(),
      hasBlockingDanger: json['hasBlockingDanger'] == true,
      isEmpty: json['isEmpty'] == true,
      canPublish: json['canPublish'] == true,
    );
  }

  final WeeklyPlanDraft draft;
  final WeeklyPlanMemberSummary? member;
  final WeeklyPlanKind kind;
  final String weekStart;
  final String weekEnd;
  final String weekLabel;
  final Map<String, dynamic>? currentPublished;
  final List<WeeklyPlanHealthWarning> healthWarnings;
  final bool hasBlockingDanger;
  final bool isEmpty;
  final bool canPublish;
}
