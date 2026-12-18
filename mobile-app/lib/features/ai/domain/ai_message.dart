import 'package:meta_gym_app/features/training/domain/member_self_training_day.dart';

class AiWorkoutExercise {
  const AiWorkoutExercise({
    required this.name,
    required this.sets,
    required this.reps,
  });

  final String name;
  final int sets;
  final String reps;

  factory AiWorkoutExercise.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    final rawSets = json['sets'];
    final parsedSets = rawSets is num
        ? rawSets.toInt()
        : int.tryParse(rawSets?.toString() ?? '') ?? 3;
    return AiWorkoutExercise(
      name: (json['name'] ?? '').toString().trim(),
      sets: parsedSets > 0 ? parsedSets : 3,
      reps: (json['reps'] ?? '10').toString().trim(),
    );
  }

  SelfTrainingExercise toSelfTrainingExercise() =>
      SelfTrainingExercise(id: '', name: name, sets: sets, reps: reps);
}

class AiWorkoutSuggestion {
  const AiWorkoutSuggestion({
    required this.title,
    required this.exercises,
    this.notes = '',
  });

  final String title;
  final String notes;
  final List<AiWorkoutExercise> exercises;

  factory AiWorkoutSuggestion.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    return AiWorkoutSuggestion(
      title: (json['title'] ?? '').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
      exercises: (json['exercises'] as List? ?? const [])
          .map(AiWorkoutExercise.fromJson)
          .where((item) => item.name.isNotEmpty)
          .toList(),
    );
  }
}

class AiMealItem {
  const AiMealItem({
    required this.mealType,
    required this.mealName,
    required this.estimatedCalories,
    this.notes = '',
  });

  final String mealType;
  final String mealName;
  final int estimatedCalories;
  final String notes;

  String get mealTypeLabel => switch (mealType.toUpperCase()) {
    'BREAKFAST' => 'Bữa sáng',
    'LUNCH' => 'Bữa trưa',
    'DINNER' => 'Bữa tối',
    'SNACK' => 'Bữa phụ',
    _ => mealType,
  };

  factory AiMealItem.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    final rawKcal = json['estimatedCalories'];
    final kcal = rawKcal is num
        ? rawKcal.round()
        : int.tryParse(rawKcal?.toString() ?? '') ?? 0;
    return AiMealItem(
      mealType: (json['mealType'] ?? 'SNACK').toString().toUpperCase(),
      mealName: (json['mealName'] ?? '').toString().trim(),
      estimatedCalories: kcal < 0 ? 0 : kcal,
      notes: (json['notes'] ?? '').toString().trim(),
    );
  }
}

class AiMealSuggestion {
  const AiMealSuggestion({
    required this.title,
    required this.totalCalories,
    required this.meals,
    this.proteinGrams = 0,
  });

  final String title;
  final int totalCalories;
  final int proteinGrams;
  final List<AiMealItem> meals;

  factory AiMealSuggestion.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    final rawTotal = json['totalCalories'];
    final rawProtein = json['proteinGrams'];
    return AiMealSuggestion(
      title: (json['title'] ?? '').toString().trim(),
      totalCalories: rawTotal is num
          ? rawTotal.round()
          : int.tryParse(rawTotal?.toString() ?? '') ?? 0,
      proteinGrams: rawProtein is num
          ? rawProtein.round()
          : int.tryParse(rawProtein?.toString() ?? '') ?? 0,
      meals: (json['meals'] as List? ?? const [])
          .map(AiMealItem.fromJson)
          .where((item) => item.mealName.isNotEmpty)
          .toList(),
    );
  }
}

class AiMessage {
  const AiMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.status,
    required this.createdAt,
    this.workoutSuggestion,
    this.mealSuggestion,
    this.coachAction,
  });
  final String id;
  final String role;
  final String content;
  final String status;
  final String createdAt;
  final AiWorkoutSuggestion? workoutSuggestion;
  final AiMealSuggestion? mealSuggestion;
  final Map<String, dynamic>? coachAction;

  factory AiMessage.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    final rawWorkout = json['workoutSuggestion'];
    final parsedWorkout = rawWorkout is Map
        ? AiWorkoutSuggestion.fromJson(rawWorkout)
        : null;
    final rawMeal = json['mealSuggestion'];
    final parsedMeal = rawMeal is Map
        ? AiMealSuggestion.fromJson(rawMeal)
        : null;
    return AiMessage(
      id: json['id'] as String,
      role: json['role'] as String,
      content: json['content'] as String,
      status: json['status'] as String,
      createdAt: json['createdAt'] as String,
      coachAction: json['coachAction'] is Map
          ? Map<String, dynamic>.from(json['coachAction'] as Map)
          : null,
      workoutSuggestion:
          parsedWorkout != null && parsedWorkout.exercises.isNotEmpty
          ? parsedWorkout
          : null,
      mealSuggestion: parsedMeal != null && parsedMeal.meals.isNotEmpty
          ? parsedMeal
          : null,
    );
  }
}

class AiReply {
  const AiReply({
    required this.id,
    required this.content,
    required this.createdAt,
    this.workoutSuggestion,
    this.mealSuggestion,
    this.coachAction,
  });
  final String id;
  final String content;
  final String createdAt;
  final AiWorkoutSuggestion? workoutSuggestion;
  final AiMealSuggestion? mealSuggestion;
  final Map<String, dynamic>? coachAction;

  factory AiReply.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    final rawWorkout = json['workoutSuggestion'];
    final parsedWorkout = rawWorkout is Map
        ? AiWorkoutSuggestion.fromJson(rawWorkout)
        : null;
    final rawMeal = json['mealSuggestion'];
    final parsedMeal = rawMeal is Map
        ? AiMealSuggestion.fromJson(rawMeal)
        : null;
    return AiReply(
      id: json['id'] as String,
      content: json['content'] as String,
      createdAt: json['createdAt'] as String,
      coachAction: json['coachAction'] is Map
          ? Map<String, dynamic>.from(json['coachAction'] as Map)
          : null,
      workoutSuggestion:
          parsedWorkout != null && parsedWorkout.exercises.isNotEmpty
          ? parsedWorkout
          : null,
      mealSuggestion: parsedMeal != null && parsedMeal.meals.isNotEmpty
          ? parsedMeal
          : null,
    );
  }
}

class AiAnswerResult {
  const AiAnswerResult({
    required this.requestId,
    required this.status,
    this.reply,
  });
  final String requestId;
  final String status;
  final AiReply? reply;
  bool get isComplete => status == 'COMPLETED' && reply != null;

  factory AiAnswerResult.fromJson(dynamic value) {
    final json = Map<String, dynamic>.from(value as Map);
    final status = json['status'] as String;
    final reply = json['reply'];
    if (status == 'COMPLETED' && reply == null) {
      throw const FormatException('Phản hồi AI chưa hoàn tất.');
    }
    return AiAnswerResult(
      requestId: (json['requestId'] ?? json['clientRequestId']) as String,
      status: status,
      reply: reply == null ? null : AiReply.fromJson(reply),
    );
  }
}
