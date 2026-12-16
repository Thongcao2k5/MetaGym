import 'dart:convert';

const String kSessionMetaMarker = '[[MG_SESSION_META]]';
const String kCustomExercisesMarker = '[[MG_CUSTOM_EXERCISES]]';

enum TrainingSessionPeriod {
  morning(
    key: 'morning',
    label: 'Buổi sáng',
    shortLabel: 'Sáng',
    defaultTime: '06:30',
    sortOrder: 0,
  ),
  noon(
    key: 'noon',
    label: 'Buổi trưa',
    shortLabel: 'Trưa',
    defaultTime: '12:00',
    sortOrder: 1,
  ),
  afternoon(
    key: 'afternoon',
    label: 'Buổi chiều',
    shortLabel: 'Chiều',
    defaultTime: '17:30',
    sortOrder: 2,
  ),
  evening(
    key: 'evening',
    label: 'Buổi tối',
    shortLabel: 'Tối',
    defaultTime: '19:30',
    sortOrder: 3,
  );

  const TrainingSessionPeriod({
    required this.key,
    required this.label,
    required this.shortLabel,
    required this.defaultTime,
    required this.sortOrder,
  });

  final String key;
  final String label;
  final String shortLabel;
  final String defaultTime;
  final int sortOrder;

  static const List<TrainingSessionPeriod> suggestionOrder = [
    TrainingSessionPeriod.morning,
    TrainingSessionPeriod.afternoon,
    TrainingSessionPeriod.evening,
    TrainingSessionPeriod.noon,
  ];

  static TrainingSessionPeriod suggestNext(
    Iterable<TrainingSessionPeriod?> existing,
  ) {
    final used = existing.whereType<TrainingSessionPeriod>().toSet();
    for (final candidate in suggestionOrder) {
      if (!used.contains(candidate)) return candidate;
    }
    return TrainingSessionPeriod.morning;
  }

  static TrainingSessionPeriod? fromKey(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.key == normalized) return value;
    }
    return null;
  }

  static TrainingSessionPeriod? inferFromTitle(String? title) {
    final normalized = title?.trim().toLowerCase() ?? '';
    if (normalized.isEmpty) return null;
    if (normalized.contains('buổi sáng') ||
        normalized.startsWith('sáng') ||
        RegExp(r'\b(sáng|morning)\b', caseSensitive: false).hasMatch(normalized)) {
      return TrainingSessionPeriod.morning;
    }
    if (normalized.contains('buổi trưa') ||
        RegExp(r'\b(trưa|noon)\b', caseSensitive: false).hasMatch(normalized)) {
      return TrainingSessionPeriod.noon;
    }
    if (normalized.contains('buổi chiều') ||
        RegExp(r'\b(chiều|afternoon)\b', caseSensitive: false)
            .hasMatch(normalized)) {
      return TrainingSessionPeriod.afternoon;
    }
    if (normalized.contains('buổi tối') ||
        RegExp(r'\b(tối|evening|night)\b', caseSensitive: false)
            .hasMatch(normalized)) {
      return TrainingSessionPeriod.evening;
    }
    return null;
  }
}

class TrainingSessionMeta {
  const TrainingSessionMeta({this.period, this.scheduledTime, this.focusKey});

  final TrainingSessionPeriod? period;
  final String? scheduledTime;
  final String? focusKey;

  bool get isEmpty =>
      period == null &&
      (scheduledTime == null || scheduledTime!.trim().isEmpty) &&
      (focusKey == null || focusKey!.trim().isEmpty);

  @override
  bool operator ==(Object other) =>
      other is TrainingSessionMeta &&
      other.period == period &&
      other.scheduledTime == scheduledTime &&
      other.focusKey == focusKey;

  @override
  int get hashCode => Object.hash(period, scheduledTime, focusKey);
}

final RegExp _externalUrlPattern = RegExp(
  r'https?://[^\s<>"\)\]]+',
  caseSensitive: false,
);

List<String> extractExternalUrls(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  final seen = <String>{};
  final urls = <String>[];
  for (final match in _externalUrlPattern.allMatches(raw)) {
    var candidate = match.group(0)?.trim() ?? '';
    candidate = candidate.replaceFirst(RegExp(r'[.,;!?]+$'), '');
    if (candidate.isEmpty || seen.contains(candidate)) continue;
    final uri = Uri.tryParse(candidate);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) continue;
    seen.add(candidate);
    urls.add(candidate);
  }
  return urls;
}

String? encodeDayNotesWithMetadata(
  String? plainNotes, {
  TrainingSessionMeta? sessionMeta,
  List<TrainingExercise> customExercises = const [],
}) {
  final parts = <String>[];
  final trimmed = plainNotes?.trim() ?? '';
  if (trimmed.isNotEmpty) parts.add(trimmed);

  if (sessionMeta != null && !sessionMeta.isEmpty) {
    final metaJson = <String, Object?>{
      if (sessionMeta.period != null) 'p': sessionMeta.period!.key,
      if (sessionMeta.scheduledTime?.trim().isNotEmpty == true)
        't': sessionMeta.scheduledTime!.trim(),
      if (sessionMeta.focusKey?.trim().isNotEmpty == true)
        'f': sessionMeta.focusKey!.trim(),
    };
    if (metaJson.isNotEmpty) {
      parts.add('$kSessionMetaMarker${jsonEncode(metaJson)}');
    }
  }

  if (customExercises.isNotEmpty) {
    final payload = [
      for (final e in customExercises)
        {
          'o': e.displayOrder,
          'n': e.exerciseName.trim(),
          if (e.sets != null) 's': e.sets,
          if (e.reps?.trim().isNotEmpty == true) 'r': e.reps!.trim(),
          if (e.durationSeconds != null) 'd': e.durationSeconds,
          if (e.restSeconds != null) 'rs': e.restSeconds,
          if (e.weightGuidance?.trim().isNotEmpty == true)
            'w': e.weightGuidance!.trim(),
          if (e.notes?.trim().isNotEmpty == true) 'nt': e.notes!.trim(),
          if (e.instructions?.trim().isNotEmpty == true)
            'ins': e.instructions!.trim(),
          if (e.videoUrl?.trim().isNotEmpty == true) 'v': e.videoUrl!.trim(),
        },
    ];
    parts.add('$kCustomExercisesMarker${jsonEncode(payload)}');
  }

  if (parts.isEmpty) return null;
  return parts.join('\n');
}

({
  String? displayNotes,
  TrainingSessionMeta sessionMeta,
  List<TrainingExercise> customExercises,
})
decodeDayNotesMetadata(String? rawNotes, int dayNumber) {
  if (rawNotes == null) {
    return (
      displayNotes: null,
      sessionMeta: const TrainingSessionMeta(),
      customExercises: const [],
    );
  }
  final metaIndex = rawNotes.indexOf(kSessionMetaMarker);
  final customIndex = rawNotes.indexOf(kCustomExercisesMarker);
  final markerIndices = [
    if (metaIndex >= 0) metaIndex,
    if (customIndex >= 0) customIndex,
  ];
  if (markerIndices.isEmpty) {
    final trimmed = rawNotes.trim();
    return (
      displayNotes: trimmed.isEmpty ? null : trimmed,
      sessionMeta: const TrainingSessionMeta(),
      customExercises: const [],
    );
  }

  markerIndices.sort();
  final plain = rawNotes.substring(0, markerIndices.first).trim();

  var sessionMeta = const TrainingSessionMeta();
  if (metaIndex >= 0) {
    final metaStart = metaIndex + kSessionMetaMarker.length;
    final metaEnd = customIndex > metaIndex ? customIndex : rawNotes.length;
    final rawMeta = rawNotes.substring(metaStart, metaEnd).trim();
    try {
      final decoded = jsonDecode(rawMeta);
      if (decoded is Map) {
        final period = TrainingSessionPeriod.fromKey(decoded['p']?.toString());
        final timeRaw = decoded['t']?.toString().trim();
        final focusRaw = decoded['f']?.toString().trim();
        sessionMeta = TrainingSessionMeta(
          period: period,
          scheduledTime: timeRaw?.isNotEmpty == true ? timeRaw : null,
          focusKey: focusRaw?.isNotEmpty == true ? focusRaw : null,
        );
      }
    } catch (_) {}
  }

  final parsed = <TrainingExercise>[];
  if (customIndex >= 0) {
    final customStart = customIndex + kCustomExercisesMarker.length;
    final customEnd = metaIndex > customIndex ? metaIndex : rawNotes.length;
    final rawJson = rawNotes.substring(customStart, customEnd).trim();
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is List) {
        for (var i = 0; i < decoded.length; i++) {
          final item = decoded[i];
          if (item is! Map) continue;
          final name = item['n']?.toString().trim() ?? '';
          if (name.isEmpty) continue;
          final order = (item['o'] as num?)?.toInt() ?? (i + 1);
          final rawInstructions = item['ins']?.toString().trim();
          final rawVideoUrl = item['v']?.toString().trim();
          parsed.add(
            TrainingExercise(
              exerciseId: 'custom-$dayNumber-$order',
              exerciseName: name,
              displayOrder: order,
              sets: (item['s'] as num?)?.toInt(),
              reps: item['r']?.toString().trim(),
              durationSeconds: (item['d'] as num?)?.toInt(),
              restSeconds: (item['rs'] as num?)?.toInt(),
              weightGuidance: item['w']?.toString().trim(),
              notes: item['nt']?.toString().trim(),
              instructions: rawInstructions?.isNotEmpty == true
                  ? rawInstructions
                  : null,
              videoUrl: rawVideoUrl?.isNotEmpty == true ? rawVideoUrl : null,
              isCustom: true,
            ),
          );
        }
      }
    } catch (_) {}
  }

  return (
    displayNotes: plain.isEmpty ? null : plain,
    sessionMeta: sessionMeta,
    customExercises: parsed,
  );
}

String? encodeDayNotesWithCustomExercises(
  String? plainNotes,
  List<TrainingExercise> customExercises,
) => encodeDayNotesWithMetadata(
  plainNotes,
  customExercises: customExercises,
);

({String? displayNotes, List<TrainingExercise> customExercises})
decodeDayNotesAndCustomExercises(String? rawNotes, int dayNumber) {
  final decoded = decodeDayNotesMetadata(rawNotes, dayNumber);
  return (
    displayNotes: decoded.displayNotes,
    customExercises: decoded.customExercises,
  );
}

class TrainingExercise {
  const TrainingExercise({
    required this.exerciseId,
    required this.exerciseName,
    required this.displayOrder,
    this.sets,
    this.reps,
    this.durationSeconds,
    this.restSeconds,
    this.weightGuidance,
    this.notes,
    this.instructions,
    this.safetyNotes,
    this.videoUrl,
    this.isCustom = false,
  });

  factory TrainingExercise.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return TrainingExercise(
      exerciseId: json['exerciseId']?.toString() ?? '',
      exerciseName:
          json['exerciseName']?.toString() ??
          json['name']?.toString() ??
          '',
      displayOrder: (json['displayOrder'] as num?)?.toInt() ?? 1,
      sets: (json['sets'] as num?)?.toInt(),
      reps: json['reps']?.toString(),
      durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
      restSeconds: (json['restSeconds'] as num?)?.toInt(),
      weightGuidance: json['weightGuidance']?.toString(),
      notes: json['notes']?.toString(),
      instructions: json['instructions']?.toString(),
      safetyNotes: json['safetyNotes']?.toString(),
      videoUrl: json['videoUrl']?.toString(),
    );
  }

  final String exerciseId;
  final String exerciseName;
  final int displayOrder;
  final int? sets;
  final String? reps;
  final int? durationSeconds;
  final int? restSeconds;
  final String? weightGuidance;
  final String? notes;
  final String? instructions;
  final String? safetyNotes;
  final String? videoUrl;
  final bool isCustom;

  String get prescription => [
    if (sets != null) '$sets hiệp',
    if (reps != null) '$reps lần',
    if (durationSeconds != null) '$durationSeconds giây',
  ].join(' · ');
}

final RegExp _restOrRecoveryTitlePattern = RegExp(
  r'(nghỉ|phục hồi|hồi phục|\brest\b|recovery|off\s*day)',
  caseSensitive: false,
);

class TrainingDay {
  const TrainingDay({
    required this.dayNumber,
    required this.title,
    this.scheduledDate,
    this.notes,
    this.exercises = const [],
    this.meals = const [],
  });

  factory TrainingDay.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return TrainingDay(
      dayNumber: json['dayNumber'] as int,
      title: json['title'] as String,
      scheduledDate: json['scheduledDate'] as String?,
      notes: json['notes'] as String?,
      exercises: (json['exercises'] as List? ?? const [])
          .map(TrainingExercise.fromJson)
          .toList(),
      meals: (json['meals'] as List? ?? const [])
          .map(PlannedMeal.fromJson)
          .toList(),
    );
  }

  final int dayNumber;
  final String title;
  final String? scheduledDate;
  final String? notes;
  final List<TrainingExercise> exercises;
  final List<PlannedMeal> meals;

  int get sessionSlotIndex => (dayNumber - 1) ~/ DateTime.daysPerWeek;

  TrainingSessionMeta get sessionMeta =>
      decodeDayNotesMetadata(notes, dayNumber).sessionMeta;

  TrainingSessionPeriod? get effectiveSessionPeriod =>
      sessionMeta.period ?? TrainingSessionPeriod.inferFromTitle(title);

  String? get sessionTime => sessionMeta.scheduledTime;

  String? get explicitFocusKey => sessionMeta.focusKey;

  String? get sessionScheduleBadge {
    final period = effectiveSessionPeriod;
    final time = sessionTime?.trim();
    if (period != null && time != null && time.isNotEmpty) {
      return '${period.label} · $time';
    }
    if (period != null) return period.label;
    if (time != null && time.isNotEmpty) return 'Giờ tập · $time';
    return null;
  }

  String? get displayNotes =>
      decodeDayNotesMetadata(notes, dayNumber).displayNotes;

  List<TrainingExercise> get customExercises =>
      decodeDayNotesMetadata(notes, dayNumber).customExercises;

  List<TrainingExercise> get effectiveExercises {
    final extra = customExercises;
    if (extra.isEmpty) return exercises;
    final merged = [...exercises, ...extra]
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    return merged;
  }

  bool get hasWorkoutExercises => effectiveExercises.isNotEmpty;

  bool get isRestOrRecovery =>
      !hasWorkoutExercises || _restOrRecoveryTitlePattern.hasMatch(title);

  bool get isTrainingDay => !isRestOrRecovery;

  int get recurringWeekday {
    final raw = scheduledDate?.trim();
    if (raw != null && raw.isNotEmpty) {
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.weekday;
    }
    return ((dayNumber - 1) % DateTime.daysPerWeek) + 1;
  }
}

class PlannedMeal {
  const PlannedMeal({
    required this.displayOrder,
    required this.mealType,
    required this.title,
    this.scheduledTime,
    this.notes,
  });

  factory PlannedMeal.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return PlannedMeal(
      displayOrder: json['displayOrder'] as int,
      mealType: json['mealType'] as String,
      title: json['title'] as String,
      scheduledTime: json['scheduledTime'] as String?,
      notes: json['notes'] as String?,
    );
  }

  final int displayOrder;
  final String mealType;
  final String title;
  final String? scheduledTime;
  final String? notes;

  String get typeLabel => switch (mealType) {
    'BREAKFAST' => 'Bữa sáng',
    'LUNCH' => 'Bữa trưa',
    'DINNER' => 'Bữa tối',
    'SNACK' => 'Bữa phụ',
    _ => 'Bữa ăn',
  };
}

class TrainingPlan {
  const TrainingPlan({
    required this.id,
    required this.title,
    required this.status,
    required this.version,
    this.relationshipId,
    this.coachId,
    this.goal,
    this.aiReviewNotes,
    this.weekStart,
    this.startDate,
    this.endDate,
    this.publishedAt,
    this.days = const [],
  });

  factory TrainingPlan.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return TrainingPlan(
      id: json['id'] as String,
      title: json['title'] as String,
      status: json['status'] as String,
      version: json['version'] as int,
      relationshipId: json['relationshipId'] as String?,
      coachId: json['coachId'] as String?,
      goal: json['goal'] as String?,
      aiReviewNotes: json['aiReviewNotes'] as String?,
      weekStart: json['weekStart'] as String?,
      startDate: json['startDate'] as String?,
      endDate: json['endDate'] as String?,
      publishedAt: json['publishedAt'] as String?,
      days: (json['days'] as List? ?? const [])
          .map(TrainingDay.fromJson)
          .toList(),
    );
  }

  final String id;
  final String title;
  final String status;
  final int version;
  final String? relationshipId;
  final String? coachId;
  final String? goal;
  final String? aiReviewNotes;
  final String? weekStart;
  final String? startDate;
  final String? endDate;
  final String? publishedAt;
  final List<TrainingDay> days;

  static int compareSessionsChronologically(TrainingDay a, TrainingDay b) {
    final periodCompare = (a.effectiveSessionPeriod?.sortOrder ?? 99)
        .compareTo(b.effectiveSessionPeriod?.sortOrder ?? 99);
    if (periodCompare != 0) return periodCompare;
    final timeCompare = (a.sessionTime ?? '99:99').compareTo(
      b.sessionTime ?? '99:99',
    );
    if (timeCompare != 0) return timeCompare;
    return a.dayNumber.compareTo(b.dayNumber);
  }

  List<TrainingDay> daysForDate(DateTime date) {
    if (days.isEmpty) return const [];
    final iso =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final explicitMatches = <TrainingDay>[
      for (final day in days)
        if (day.scheduledDate != null &&
            day.scheduledDate!.length >= 10 &&
            day.scheduledDate!.substring(0, 10) == iso)
          day,
    ];
    if (explicitMatches.isNotEmpty) {
      explicitMatches.sort(compareSessionsChronologically);
      return explicitMatches;
    }
    // If plan is scoped to a specific weekStart (Mon..Sun), never leak its days into other weeks.
    final scopedStart = weekStart != null && weekStart!.length >= 10
        ? DateTime.tryParse(weekStart!.substring(0, 10))
        : null;
    if (scopedStart != null) {
      final dateOnly = DateTime(date.year, date.month, date.day);
      final startOnly = DateTime(
        scopedStart.year,
        scopedStart.month,
        scopedStart.day,
      );
      final endOnly = startOnly.add(const Duration(days: 6));
      if (dateOnly.isBefore(startOnly) || dateOnly.isAfter(endOnly)) {
        return const [];
      }
    }
    final weeklyMatches = <TrainingDay>[
      for (final day in days)
        if (day.recurringWeekday == date.weekday) day,
    ]..sort(compareSessionsChronologically);
    return weeklyMatches;
  }

  TrainingDay? dayForDate(DateTime date) => daysForDate(date).firstOrNull;

  bool isRestOrRecoveryDate(DateTime date) {
    if (days.isEmpty) return false;
    final day = dayForDate(date);
    return day == null || day.isRestOrRecovery;
  }

  String get statusLabel => switch (status) {
    'ACTIVE' => 'Đã công bố',
    'ARCHIVED' => 'Đã lưu trữ',
    'DRAFT' => 'Bản nháp',
    _ => status,
  };
}
