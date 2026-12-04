import 'dart:convert';

const String kCustomExercisesMarker = '[[MG_CUSTOM_EXERCISES]]';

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

String? encodeDayNotesWithCustomExercises(
  String? plainNotes,
  List<TrainingExercise> customExercises,
) {
  final trimmed = plainNotes?.trim() ?? '';
  if (customExercises.isEmpty) {
    return trimmed.isEmpty ? null : trimmed;
  }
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
      },
  ];
  final encoded = '$kCustomExercisesMarker${jsonEncode(payload)}';
  return trimmed.isEmpty ? encoded : '$trimmed\n$encoded';
}

({String? displayNotes, List<TrainingExercise> customExercises})
decodeDayNotesAndCustomExercises(String? rawNotes, int dayNumber) {
  if (rawNotes == null) {
    return (displayNotes: null, customExercises: const []);
  }
  final markerIndex = rawNotes.indexOf(kCustomExercisesMarker);
  if (markerIndex < 0) {
    final trimmed = rawNotes.trim();
    return (
      displayNotes: trimmed.isEmpty ? null : trimmed,
      customExercises: const [],
    );
  }
  final plain = rawNotes.substring(0, markerIndex).trim();
  final rawJson = rawNotes
      .substring(markerIndex + kCustomExercisesMarker.length)
      .trim();
  final parsed = <TrainingExercise>[];
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is List) {
      for (var i = 0; i < decoded.length; i++) {
        final item = decoded[i];
        if (item is! Map) continue;
        final name = item['n']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final order = (item['o'] as num?)?.toInt() ?? (i + 1);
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
            isCustom: true,
          ),
        );
      }
    }
  } catch (_) {}
  return (
    displayNotes: plain.isEmpty ? null : plain,
    customExercises: parsed,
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
    this.isCustom = false,
  });

  factory TrainingExercise.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return TrainingExercise(
      exerciseId: json['exerciseId'] as String,
      exerciseName: json['exerciseName'] as String,
      displayOrder: json['displayOrder'] as int,
      sets: json['sets'] as int?,
      reps: json['reps'] as String?,
      durationSeconds: json['durationSeconds'] as int?,
      restSeconds: json['restSeconds'] as int?,
      weightGuidance: json['weightGuidance'] as String?,
      notes: json['notes'] as String?,
      instructions: json['instructions'] as String?,
      safetyNotes: json['safetyNotes'] as String?,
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

  String? get displayNotes =>
      decodeDayNotesAndCustomExercises(notes, dayNumber).displayNotes;

  List<TrainingExercise> get customExercises =>
      decodeDayNotesAndCustomExercises(notes, dayNumber).customExercises;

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
  final String? startDate;
  final String? endDate;
  final String? publishedAt;
  final List<TrainingDay> days;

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
      explicitMatches.sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
      return explicitMatches;
    }
    final weeklyMatches = <TrainingDay>[
      for (final day in days)
        if (day.recurringWeekday == date.weekday) day,
    ]..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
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
