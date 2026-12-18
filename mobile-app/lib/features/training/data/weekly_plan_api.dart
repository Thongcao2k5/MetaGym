import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';

class WeeklyPlanSaveResult {
  const WeeklyPlanSaveResult({
    required this.draft,
    required this.hasBlockingDanger,
    this.resumedExisting = false,
  });

  factory WeeklyPlanSaveResult.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    return WeeklyPlanSaveResult(
      draft: WeeklyPlanDraft.fromJson(json['draft']),
      hasBlockingDanger: json['hasBlockingDanger'] == true,
      resumedExisting: json['resumedExisting'] == true,
    );
  }

  final WeeklyPlanDraft draft;
  final bool hasBlockingDanger;
  final bool resumedExisting;
}

class WeeklyPlanPublishResult {
  const WeeklyPlanPublishResult({
    required this.draft,
    required this.published,
    this.alreadyPublished = false,
  });

  factory WeeklyPlanPublishResult.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    return WeeklyPlanPublishResult(
      draft: WeeklyPlanDraft.fromJson(json['draft']),
      published: Map<String, dynamic>.from(json['published'] as Map),
      alreadyPublished: json['alreadyPublished'] == true,
    );
  }

  final WeeklyPlanDraft draft;
  final Map<String, dynamic> published;
  final bool alreadyPublished;
}

class WeeklyPlanLoadedDraft {
  const WeeklyPlanLoadedDraft({
    required this.draft,
    required this.relationshipStatus,
    required this.hasBlockingDanger,
    this.member,
    this.healthWarnings = const [],
  });

  factory WeeklyPlanLoadedDraft.fromJson(Object? raw) {
    final json = Map<String, dynamic>.from(raw as Map);
    return WeeklyPlanLoadedDraft(
      draft: WeeklyPlanDraft.fromJson(json['draft']),
      member: json['member'] is Map
          ? WeeklyPlanMemberSummary.fromJson(json['member'])
          : null,
      relationshipStatus: json['relationshipStatus']?.toString() ?? 'ACTIVE',
      healthWarnings: (json['healthWarnings'] as List? ?? const [])
          .whereType<Map>()
          .map(WeeklyPlanHealthWarning.fromJson)
          .toList(),
      hasBlockingDanger: json['hasBlockingDanger'] == true,
    );
  }

  final WeeklyPlanDraft draft;
  final WeeklyPlanMemberSummary? member;
  final String relationshipStatus;
  final List<WeeklyPlanHealthWarning> healthWarnings;
  final bool hasBlockingDanger;
}

class WeeklyPlanApi {
  const WeeklyPlanApi(this.client);

  final ApiClient client;

  Future<WeeklyPlanBundle> getBundle({
    required String memberId,
    required WeeklyPlanKind kind,
    String? weekStart,
  }) async {
    final result = await client.get(
      '/coach/members/$memberId/weekly-plans',
      queryParameters: {
        'kind': kind.wire,
        if (weekStart != null && weekStart.isNotEmpty) 'weekStart': weekStart,
      },
      decode: WeeklyPlanBundle.fromJson,
    );
    return result.data;
  }

  Future<WeeklyPlanSaveResult> saveDraft({
    required String memberId,
    required WeeklyPlanKind kind,
    required String weekStart,
    required Map<String, dynamic> payload,
    required String? expectedDraftId,
    int? expectedRevision,
    required String? baselinePublishedId,
    bool replaceExisting = false,
  }) async {
    final body = <String, dynamic>{
      'kind': kind.wire,
      'weekStart': weekStart,
      'payload': payload,
      'expectedDraftId': expectedDraftId,
      'expectedRevision': ?expectedRevision,
      if (expectedDraftId == null) 'baselinePublishedId': baselinePublishedId,
      if (replaceExisting) 'replaceExisting': true,
    };
    final result = await client.put(
      '/coach/members/$memberId/weekly-plans/draft',
      body: body,
      decode: WeeklyPlanSaveResult.fromJson,
    );
    return result.data;
  }

  Future<WeeklyPlanSaveResult> copyPreviousWeek({
    required String memberId,
    required WeeklyPlanKind kind,
    required String weekStart,
    required String? expectedDraftId,
    int? expectedRevision,
    required String? baselinePublishedId,
    bool replaceExisting = true,
  }) async {
    final body = <String, dynamic>{
      'kind': kind.wire,
      'weekStart': weekStart,
      'expectedDraftId': expectedDraftId,
      'expectedRevision': ?expectedRevision,
      'baselinePublishedId': baselinePublishedId,
      'replaceExisting': replaceExisting,
    };
    final result = await client.post(
      '/coach/members/$memberId/weekly-plans/draft/copy-previous',
      body: body,
      decode: WeeklyPlanSaveResult.fromJson,
    );
    return result.data;
  }

  Future<WeeklyPlanSaveResult> ensureDraftFromPublished({
    required String memberId,
    required WeeklyPlanKind kind,
    required String weekStart,
  }) async {
    final result = await client.post(
      '/coach/members/$memberId/weekly-plans/draft/from-published',
      body: {'kind': kind.wire, 'weekStart': weekStart},
      decode: WeeklyPlanSaveResult.fromJson,
    );
    return result.data;
  }

  Future<WeeklyPlanLoadedDraft> getDraft(String draftId) async {
    final result = await client.get(
      '/coach/weekly-plan-drafts/$draftId',
      decode: WeeklyPlanLoadedDraft.fromJson,
    );
    return result.data;
  }

  Future<WeeklyPlanPreview> previewCurrent(
    String memberId,
    Map<String, dynamic> changes,
  ) async {
    final result = await client.post(
      '/coach/members/$memberId/weekly-plans/current/preview',
      body: changes,
      decode: WeeklyPlanPreview.fromJson,
    );
    return result.data;
  }

  Future<void> updateCurrent(
    String memberId,
    Map<String, dynamic> changes, {
    String? idempotencyKey,
  }) async {
    await client.post(
      '/coach/members/$memberId/weekly-plans/current/update',
      body: {
        ...changes,
        'idempotencyKey':
            idempotencyKey ??
            'update-${DateTime.now().microsecondsSinceEpoch}',
      },
      decode: WeeklyPlanPublishResult.fromJson,
    );
  }

  Future<WeeklyPlanPreview> previewDraft(String draftId) async {
    final result = await client.get(
      '/coach/weekly-plan-drafts/$draftId/preview',
      decode: WeeklyPlanPreview.fromJson,
    );
    return result.data;
  }

  Future<WeeklyPlanPublishResult> publishDraft({
    required String draftId,
    int? expectedRevision,
    required String idempotencyKey,
  }) async {
    final result = await client.post(
      '/coach/weekly-plan-drafts/$draftId/publish',
      body: {
        'expectedRevision': ?expectedRevision,
        'idempotencyKey': idempotencyKey,
      },
      decode: WeeklyPlanPublishResult.fromJson,
    );
    return result.data;
  }

  Future<TrainingPlan?> getMemberActiveTraining({String? weekStart}) async {
    final result = await client.get(
      '/training-plans/me/active',
      queryParameters: weekStart == null ? null : {'weekStart': weekStart},
      decode: (data) => data == null ? null : TrainingPlan.fromJson(data),
    );
    return result.data;
  }

  Future<List<TrainingPlan>> getMemberTrainingHistory({
    String? weekStart,
  }) async {
    final result = await client.get(
      '/training-plans/me/history',
      queryParameters: weekStart == null ? null : {'weekStart': weekStart},
      decode: (data) => (data as List).map(TrainingPlan.fromJson).toList(),
    );
    return result.data;
  }

  Future<List<Map<String, dynamic>>> getMemberMealPlans({
    String? weekStart,
  }) async {
    final result = await client.get(
      '/meal-plans/me',
      queryParameters: weekStart == null ? null : {'weekStart': weekStart},
      decode: (data) => (data as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
    return result.data;
  }
}
