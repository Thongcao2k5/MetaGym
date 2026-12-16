import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';

void main() {
  setUp(() {
    WeeklyPlanCache.instance.clearAll();
  });

  testWidgets(
    'C2: weekly training flow supports week switching, copy previous, draft save (no publish), unsaved leave guard, preview cancel/confirm, and 409 conflict',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);
      final adapter = _WeeklyTrainingFlowMockAdapter(
        currentWeek: currentWeek,
        nextWeek: nextWeek,
      );
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final service = CoachTrainingApi(api);

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachPlanDetailPage(
            memberId: 'member-1',
            memberName: 'Nguyễn Thanh Bình',
            service: service,
            apiClient: api,
            initialWeekStart: currentWeek,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Current week shows published plan and selector.
      expect(find.byTooltip('Kỳ trước'), findsOneWidget);
      expect(find.byKey(const Key('weekly-published-section')), findsNothing);
      expect(find.text('v1'), findsNothing);
      expect(find.text('Đang áp dụng'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Đang áp dụng')).dy,
        lessThan(tester.getTopLeft(find.byTooltip('Kỳ trước')).dy),
      );
      expect(find.byKey(const Key('weekly-draft-section')), findsNothing);
      expect(find.byKey(const Key('weekly-create-manual-btn')), findsNothing);
      expect(find.byKey(const Key('weekly-preview-send-btn')), findsNothing);
      expect(find.byTooltip('Chỉnh sửa giáo án'), findsOneWidget);
      expect(find.byTooltip('Kỳ sau'), findsOneWidget);
      expect(find.textContaining('Giáo án tuần này'), findsWidgets);
      await tester.scrollUntilVisible(
        find.textContaining('Barbell Squat'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Barbell Squat'), findsWidgets);

      // Switch to next week (initially empty, previous week available).
      await tester.ensureVisible(find.byTooltip('Kỳ sau'));
      await tester.tap(find.byTooltip('Kỳ sau'));
      await tester.pumpAndSettle();
      expect(adapter.publishCount, 0);
      expect(find.byKey(const Key('weekly-published-section')), findsNothing);
      expect(find.text('Tạo bản nháp'), findsOneWidget);
      expect(find.byTooltip('Kỳ sau'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('weekly-copy-previous-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('weekly-copy-previous-btn')), findsOneWidget);

      // Copy previous week -> creates draft and opens form; NEVER publishes.
      await tester.tap(find.byKey(const Key('weekly-copy-previous-btn')));
      await tester.pumpAndSettle();
      expect(adapter.copyPrevCalls, 1);
      expect(adapter.publishCount, 0);
      expect(find.byKey(const Key('ai-plan-title')), findsOneWidget);

      // Modify title and try backing out without saving -> triggers unsaved guard.
      await tester.enterText(
        find.byKey(const Key('ai-plan-title')),
        'Giáo án tuần sau đã sửa',
      );
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa lưu thay đổi?'), findsOneWidget);
      await tester.tap(find.text('Ở lại'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-plan-title')), findsOneWidget);

      // Tap "Lưu bản nháp" -> saves ONLY to draft (never publishes!) and sets scheduledDate inside nextWeek.
      Finder formList() => find
          .descendant(
            of: find.byKey(const Key('coach-plan-form-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('plan-form-save-draft-btn')),
        250,
        scrollable: formList(),
      );
      await tester.ensureVisible(
        find.byKey(const Key('plan-form-save-draft-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('plan-form-save-draft-btn')));
      await tester.pumpAndSettle();
      expect(adapter.saveDraftPayloads.length, 1);
      expect(adapter.publishCount, 0);
      expect(adapter.lastSaveWeekStart, nextWeek);
      final savedDays = adapter.saveDraftPayloads.last['days'] as List;
      expect(
        (savedDays.first as Map)['scheduledDate'],
        WeeklyPlanDates.dateForWeekday(nextWeek, 1),
      );

      expect(find.byKey(const Key('weekly-draft-section')), findsNothing);
      expect(find.text('Bản nháp · Chưa gửi'), findsOneWidget);
      expect(find.byTooltip('Chỉnh sửa nháp'), findsOneWidget);
      expect(find.byKey(const Key('weekly-preview-send-btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('weekly-preview-send-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Xem trước khi gửi'), findsOneWidget);
      await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
      await tester.pumpAndSettle();
      expect(adapter.publishCount, 0);
      expect(find.text('Bản nháp · Chưa gửi'), findsOneWidget);

      // Back on detail hub: open draft -> tap "Xem trước & gửi" -> Cancel keeps draft unpublished!
      await tester.tap(find.byKey(const Key('weekly-open-draft-btn')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('plan-form-preview-send-btn')),
        250,
        scrollable: formList(),
      );
      await tester.ensureVisible(
        find.byKey(const Key('plan-form-preview-send-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('plan-form-preview-send-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Xem trước khi gửi'), findsOneWidget);
      expect(
        find.byKey(const Key('weekly-preview-confirm-btn')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
      await tester.pumpAndSettle();
      expect(adapter.publishCount, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Re-open Preview & Confirm send -> calls publishDraft with idempotencyKey.
      await tester.ensureVisible(
        find.byKey(const Key('plan-form-preview-send-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('plan-form-preview-send-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
      await tester.pumpAndSettle();
      expect(adapter.publishCount, 1);
      expect(adapter.lastPublishIdempotencyKey, isNotNull);

      // Opening the current plan must never create another draft.
      await tester.tap(find.byKey(const Key('weekly-edit-published-btn')));
      await tester.pumpAndSettle();
      expect(adapter.draftsByWeek, isEmpty);
      expect(find.byKey(const Key('plan-form-save-draft-btn')), findsNothing);
      adapter.forceSaveConflict = false;
      final update = find.byKey(const Key('plan-form-preview-send-btn'));
      await tester.scrollUntilVisible(update, 250, scrollable: formList());
      await tester.ensureVisible(update);
      await tester.pumpAndSettle();
      await tester.tap(update);
      await tester.pumpAndSettle();
      expect(find.text('Xem trước thay đổi'), findsOneWidget);
      await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
      await tester.pumpAndSettle();
      expect(adapter.draftsByWeek, isEmpty);
      expect(adapter.publishCount, 1);
      adapter.forceSaveConflict = true;
      await tester.tap(update);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Giáo án vừa thay đổi'),
        -250,
        scrollable: formList(),
      );
      expect(find.textContaining('Giáo án vừa thay đổi'), findsOneWidget);
      adapter.forceSaveConflict = false;
      await tester.scrollUntilVisible(update, 250, scrollable: formList());
      await tester.ensureVisible(update);
      await tester.pumpAndSettle();
      await tester.tap(update);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận cập nhật'));
      await tester.pumpAndSettle();
      expect(adapter.publishCount, 2);
      expect(adapter.draftsByWeek, isEmpty);
    },
  );
}

class _WeeklyTrainingFlowMockAdapter implements HttpClientAdapter {
  _WeeklyTrainingFlowMockAdapter({
    required this.currentWeek,
    required this.nextWeek,
  }) {
    publishedByWeek[currentWeek] = {
      'id': 'pub-curr',
      'title': 'Giáo án tuần này',
      'goal': 'Tăng sức mạnh',
      'status': 'ACTIVE',
      'weekStart': currentWeek,
      'version': 1,
      'days': [
        for (var d = 1; d <= 7; d++)
          {
            'dayNumber': d,
            'scheduledDate': WeeklyPlanDates.dateForWeekday(currentWeek, d),
            'title': 'Ngày $d: Chân',
            'exercises': [
              {
                'exerciseId': 'ex-squat',
                'exerciseName': 'Barbell Squat',
                'displayOrder': 1,
                'sets': 4,
                'reps': '8',
              },
            ],
            'meals': <Object>[],
          },
      ],
    };
  }

  final String currentWeek;
  final String nextWeek;
  final Map<String, Map<String, dynamic>> publishedByWeek = {};
  final Map<String, Map<String, dynamic>> draftsByWeek = {};
  final List<Map<String, dynamic>> saveDraftPayloads = [];
  String? lastSaveWeekStart;
  int copyPrevCalls = 0;
  int publishCount = 0;
  String? lastPublishIdempotencyKey;
  bool forceSaveConflict = false;

  ResponseBody _json(Object? data, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode({'data': data}),
        status,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final method = options.method;

    if (path.endsWith('/exercises') && method == 'GET') {
      return _json([
        {
          'id': 'ex-squat',
          'name': 'Barbell Squat',
          'targetMuscles': ['Đùi trước'],
          'difficulty': 'INTERMEDIATE',
          'status': 'ACTIVE',
        },
      ]);
    }
    if (path.endsWith('/training-plans') && method == 'GET') {
      return _json(const <Object>[]);
    }
    if (path.endsWith('/weekly-plans') && method == 'GET') {
      final week =
          options.queryParameters['weekStart']?.toString() ?? currentWeek;
      final prev = WeeklyPlanDates.adjacentWeekStart(week, -1);
      final prevPub = publishedByWeek[prev];
      return _json({
        'member': {'memberId': 'member-1', 'fullName': 'Nguyễn Thanh Bình'},
        'relationshipId': 'rel-1',
        'relationshipStatus': 'ACTIVE',
        'kind': 'TRAINING',
        'weekStart': week,
        'weekEnd': WeeklyPlanDates.weekEndFor(week),
        'isCurrentWeek': week == currentWeek,
        'isFutureWeek': WeeklyPlanDates.isFutureWeek(week),
        'draft': draftsByWeek[week],
        'published': publishedByWeek[week],
        'canCopyPreviousWeek': prevPub != null,
        'previousWeekStart': prev,
        if (prevPub == null)
          'copyDisabledReason': 'Tuần trước chưa có dữ liệu.',
        'healthWarnings': const <Object>[],
        'hasBlockingDanger': false,
      });
    }
    if (path.endsWith('/weekly-plans/draft/copy-previous') &&
        method == 'POST') {
      copyPrevCalls++;
      final body = Map<String, dynamic>.from(options.data as Map);
      final week = body['weekStart'].toString();
      final prev = WeeklyPlanDates.adjacentWeekStart(week, -1);
      final src = publishedByWeek[prev]!;
      final draft = {
        'id': 'draft-$week',
        'relationshipId': 'rel-1',
        'memberId': 'member-1',
        'coachId': 'coach-1',
        'kind': 'TRAINING',
        'weekStart': week,
        'status': 'OPEN',
        'source': 'COPIED_PREVIOUS',
        'title': src['title'],
        'payload': {
          'title': src['title'],
          'goal': src['goal'],
          'days': [
            {
              'dayNumber': 1,
              'scheduledDate': WeeklyPlanDates.dateForWeekday(week, 1),
              'title': 'Thứ 2: Chân',
              'exercises': src['days'][0]['exercises'],
            },
          ],
        },
        'revision': 1,
        'healthCheckStatus': 'CLEAR',
        'healthWarnings': const <Object>[],
      };
      draftsByWeek[week] = draft;
      return _json({
        'draft': draft,
        'healthCheck': {'status': 'CLEAR', 'warnings': const <Object>[]},
      });
    }
    if (path.contains('/weekly-plans/current/')) {
      final body = Map<String, dynamic>.from(options.data as Map);
      expect(
        body['baselinePublishedId'],
        publishedByWeek[body['weekStart']]!['id'],
      );
      if (forceSaveConflict) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {
              'code': 'STALE_WEEK_STATE',
              'message': 'Giáo án vừa thay đổi.',
            },
          }),
          409,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      final week = body['weekStart'].toString();
      final normalized = Map<String, dynamic>.from(body['payload'] as Map);
      for (final day in normalized['days'] as List) {
        for (final exercise in day['exercises'] as List) {
          if (exercise['exerciseId'] == 'ex-squat') {
            exercise['exerciseName'] = 'Barbell Squat';
          }
        }
      }
      final preview = {
        'id': 'preview',
        'kind': 'TRAINING',
        'weekStart': week,
        'revision': 1,
        'payload': normalized,
        'title': body['payload']['title'],
      };
      if (path.endsWith('/preview')) {
        return _json({
          'draft': preview,
          'weekStart': week,
          'weekLabel': WeeklyPlanDates.formatRangeVi(week),
          'kind': 'TRAINING',
          'canPublish': true,
          'isEmpty': false,
          'member': {'fullName': 'Nguyễn Thanh Bình'},
        });
      }
      publishCount++;
      publishedByWeek[week] = {
        ...publishedByWeek[week]!,
        'id': 'published-updated',
      };
      return _json({
        'draft': {...preview, 'status': 'PUBLISHED'},
        'published': publishedByWeek[week],
      });
    }
    if (path.endsWith('/weekly-plans/draft') && method == 'PUT') {
      if (forceSaveConflict) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {
              'code': 'DRAFT_CONFLICT',
              'message': 'Xung đột phiên bản bản nháp.',
            },
          }),
          409,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      final body = Map<String, dynamic>.from(options.data as Map);
      final week = body['weekStart'].toString();
      final payload = Map<String, dynamic>.from(body['payload'] as Map);
      lastSaveWeekStart = week;
      saveDraftPayloads.add(payload);
      // The real draft service resolves the exercise snapshot from the catalog.
      for (final day in payload['days'] as List) {
        for (final exercise in day['exercises'] as List) {
          if (exercise['exerciseId'] == 'ex-squat') {
            exercise['exerciseName'] = 'Barbell Squat';
          }
        }
      }
      final existing = draftsByWeek[week];
      final rev = ((existing?['revision'] as num?)?.toInt() ?? 0) + 1;
      final draft = {
        'id': existing?['id'] ?? 'draft-$week',
        'relationshipId': 'rel-1',
        'memberId': 'member-1',
        'coachId': 'coach-1',
        'kind': 'TRAINING',
        'weekStart': week,
        'status': 'OPEN',
        'source': existing?['source'] ?? 'MANUAL',
        'title': payload['title'],
        'payload': payload,
        'revision': rev,
        'healthCheckStatus': 'CLEAR',
        'healthWarnings': const <Object>[],
      };
      draftsByWeek[week] = draft;
      return _json({
        'draft': draft,
        'healthCheck': {'status': 'CLEAR', 'warnings': const <Object>[]},
      });
    }
    if (path.endsWith('/preview') && method == 'GET') {
      final draft = draftsByWeek.values.last;
      final week = draft['weekStart'].toString();
      return _json({
        'draft': draft,
        'member': {'memberId': 'member-1', 'fullName': 'Nguyễn Thanh Bình'},
        'kind': 'TRAINING',
        'weekStart': week,
        'weekEnd': WeeklyPlanDates.weekEndFor(week),
        'weekLabel': WeeklyPlanDates.formatRangeVi(week),
        'currentPublished': publishedByWeek[week],
        'healthWarnings': const <Object>[],
        'hasBlockingDanger': false,
        'isEmpty': false,
        'canPublish': true,
      });
    }
    if (path.endsWith('/publish') && method == 'POST') {
      publishCount++;
      final body = Map<String, dynamic>.from(options.data as Map);
      lastPublishIdempotencyKey = body['idempotencyKey']?.toString();
      final draft = draftsByWeek.values.last;
      final week = draft['weekStart'].toString();
      final payload = Map<String, dynamic>.from(draft['payload'] as Map);
      final pub = {
        ...payload,
        'id': 'pub-$week-$publishCount',
        'status': 'ACTIVE',
        'weekStart': week,
        'version': publishCount,
      };
      publishedByWeek[week] = pub;
      draftsByWeek.remove(week);
      return _json({
        'published': pub,
        'draft': {...draft, 'status': 'PUBLISHED'},
        'notificationCreated': true,
      });
    }
    return _json(const <Object>[]);
  }

  @override
  void close({bool force = false}) {}
}
