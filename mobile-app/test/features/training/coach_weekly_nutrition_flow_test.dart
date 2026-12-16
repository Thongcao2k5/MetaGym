import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/training/data/weekly_plan_cache.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/meal_plans_page.dart';

void main() {
  setUp(() {
    WeeklyPlanCache.instance.clearAll();
  });

  testWidgets(
    'C3: weekly nutrition flow supports week switch, copy previous, inline grams kcal recalc, draft-only notes/save, allergy preview block, confirm send, and unsaved guard',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final currentWeek = WeeklyPlanDates.resolveCurrentWeekStart();
      final nextWeek = WeeklyPlanDates.adjacentWeekStart(currentWeek, 1);
      final adapter = _WeeklyNutritionFlowMockAdapter(
        currentWeek: currentWeek,
        nextWeek: nextWeek,
      );
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MealPlansPage(
                        memberId: 'member-1',
                        memberName: 'Nguyễn Thanh Bình',
                        editable: true,
                        apiClient: api,
                        initialWeekStart: currentWeek,
                      ),
                    ),
                  ),
                  child: const Text('OpenMealPlan'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenMealPlan'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Kỳ trước'), findsOneWidget);
      expect(find.byTooltip('Kỳ sau'), findsOneWidget);
      expect(find.byKey(const Key('meal-save-draft-btn')), findsOneWidget);
      expect(find.byKey(const Key('meal-preview-send-btn')), findsOneWidget);

      await tester.tap(find.text('Chỉnh sửa thực đơn'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meal-save-draft-btn')), findsNothing);
      expect(find.text('Xem trước & cập nhật'), findsOneWidget);
      expect(adapter.draftsByWeek, isEmpty);
      await tester.tap(find.byKey(const Key('meal-preview-send-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Xem trước thay đổi'), findsOneWidget);
      await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
      await tester.pumpAndSettle();
      expect(adapter.draftsByWeek, isEmpty);
      expect(adapter.publishCount, 0);
      // Switch to next week (initially empty, previous week exists).
      await tester.ensureVisible(find.byTooltip('Kỳ sau'));
      await tester.tap(find.byTooltip('Kỳ sau'));
      await tester.pumpAndSettle();
      expect(adapter.legacyPutHits, isEmpty);
      expect(adapter.publishCount, 0);

      // Copy previous week -> clones items into draft for nextWeek (no publish).
      await tester.scrollUntilVisible(
        find.byKey(const Key('weekly-copy-previous-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('weekly-copy-previous-btn')));
      await tester.pumpAndSettle();
      expect(adapter.copyPrevCalls, 1);
      expect(adapter.publishCount, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Inline edit grams on first item -> updates kcal live.
      await tester.scrollUntilVisible(
        find.byKey(const Key('meal-edit-grams-0')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('meal-edit-grams-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('meal-edit-grams-0')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('meal-inline-grams-input')),
        '250',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('meal-inline-grams-confirm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('250 g'), findsOneWidget);

      // Try leaving with dirty inline change -> unsaved confirmation dialog shows.
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa lưu thay đổi?'), findsOneWidget);
      await tester.tap(find.text('Ở lại'));
      await tester.pumpAndSettle();

      // Edit notes using meal-save-notes-btn -> saves ONLY to weekly draft, never publishes!
      await tester.scrollUntilVisible(
        find.byKey(const Key('meal-edit-notes-btn')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('meal-edit-notes-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('meal-edit-notes-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('meal-notes-input')),
        'Tránh đậu phộng hoàn toàn',
      );
      await tester.tap(find.byKey(const Key('meal-save-notes-btn')));
      await tester.pumpAndSettle();
      expect(adapter.saveDraftPayloads.length, 1);
      expect(adapter.lastSaveWeekStart, nextWeek);
      expect(adapter.publishCount, 0);
      expect(adapter.legacyPutHits, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Tap "Lưu bản nháp" -> saves ONLY draft, never publishes.
      await tester.tap(find.byKey(const Key('meal-save-draft-btn')));
      await tester.pumpAndSettle();
      expect(adapter.saveDraftPayloads.length, 2);
      expect(adapter.publishCount, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Preview when server reports allergy danger -> Confirm button is disabled!
      adapter.blockPreviewWithAllergy = true;
      await tester.tap(find.byKey(const Key('meal-preview-send-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Xem trước khi gửi'), findsOneWidget);
      expect(find.textContaining('Dị ứng đậu phộng'), findsWidgets);
      final confirmBtn = tester.widget<FilledButton>(
        find.descendant(
          of: find.byKey(const Key('weekly-preview-confirm-btn')),
          matching: find.byType(FilledButton),
        ),
      );
      expect(confirmBtn.onPressed, isNull);
      await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
      await tester.pumpAndSettle();
      expect(adapter.publishCount, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Clear allergy block -> Confirm sends publish with idempotencyKey!
      adapter.blockPreviewWithAllergy = false;
      await tester.tap(find.byKey(const Key('meal-preview-send-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
      await tester.pumpAndSettle();
      expect(adapter.publishCount, 1);
      expect(adapter.lastPublishIdempotencyKey, isNotNull);
    },
  );
}

class _WeeklyNutritionFlowMockAdapter implements HttpClientAdapter {
  _WeeklyNutritionFlowMockAdapter({
    required this.currentWeek,
    required this.nextWeek,
  }) {
    publishedByWeek[currentWeek] = {
      'id': 'pub-nut-curr',
      'title': 'Thực đơn tuần hiện tại',
      'notes': 'Uống 2.5L nước/ngày',
      'status': 'ACTIVE',
      'weekStart': currentWeek,
      'version': 1,
      'items': [
        {
          'day': DateTime.now().weekday,
          'meal': 'BREAKFAST',
          'foodId': 'food-1',
          'foodName': 'Yến mạch nguyên hạt',
          'kcalPer100g': 380,
          'grams': 100,
          'kcal': 380,
        },
      ],
    };
  }

  final String currentWeek;
  final String nextWeek;
  final Map<String, Map<String, dynamic>> publishedByWeek = {};
  final Map<String, Map<String, dynamic>> draftsByWeek = {};
  final List<Map<String, dynamic>> saveDraftPayloads = [];
  final List<String> legacyPutHits = [];
  String? lastSaveWeekStart;
  int copyPrevCalls = 0;
  int publishCount = 0;
  String? lastPublishIdempotencyKey;
  bool blockPreviewWithAllergy = false;

  ResponseBody _json(Object? data, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode({'data': data}),
        status,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );

  List<Map<String, dynamic>> _enrichItems(Object? raw) {
    return (raw as List? ?? const []).whereType<Map>().map((e) {
      final m = Map<String, dynamic>.from(e);
      final g = (m['grams'] as num?)?.toDouble() ?? 100;
      const kcalPer100 = 380.0;
      return {
        ...m,
        'foodName': 'Yến mạch nguyên hạt',
        'kcalPer100g': kcalPer100,
        'kcal': g * kcalPer100 / 100,
      };
    }).toList();
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final method = options.method;

    if (path.startsWith('/coach/meal-plans/') && method == 'PUT') {
      legacyPutHits.add(path);
      return ResponseBody.fromString(
        jsonEncode({
          'error': {
            'code': 'LEGACY_DIRECT_PUBLISH_DISABLED',
            'message': 'Disabled',
          },
        }),
        410,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    if (path == '/nutrition-foods' && method == 'GET') {
      return _json([
        {'id': 'food-1', 'name': 'Yến mạch nguyên hạt', 'kcalPer100g': 380},
      ]);
    }
    if (path.endsWith('/weekly-plans') && method == 'GET') {
      final week =
          options.queryParameters['weekStart']?.toString() ?? currentWeek;
      final prev = WeeklyPlanDates.adjacentWeekStart(week, -1);
      final prevPub = publishedByWeek[prev];
      return _json({
        'member': {
          'memberId': 'member-1',
          'fullName': 'Nguyễn Thanh Bình',
          'dietaryPreferences': 'Dị ứng đậu phộng',
        },
        'relationshipId': 'rel-1',
        'relationshipStatus': 'ACTIVE',
        'kind': 'NUTRITION',
        'weekStart': week,
        'weekEnd': WeeklyPlanDates.weekEndFor(week),
        'isCurrentWeek': week == currentWeek,
        'isFutureWeek': WeeklyPlanDates.isFutureWeek(week),
        'draft': draftsByWeek[week],
        'published': publishedByWeek[week],
        'canCopyPreviousWeek': prevPub != null,
        'previousWeekStart': prev,
        'healthWarnings': const <Object>[],
        'hasBlockingDanger': false,
      });
    }
    if (path.endsWith('/weekly-plans/current/preview')) {
      final body = Map<String, dynamic>.from(options.data as Map);
      expect(body['baselinePublishedId'], publishedByWeek[currentWeek]!['id']);
      return _json({
        'draft': {
          'id': 'preview',
          'kind': 'NUTRITION',
          'weekStart': currentWeek,
          'payload': body['payload'],
          'title': body['payload']['title'],
        },
        'kind': 'NUTRITION',
        'weekStart': currentWeek,
        'weekLabel': currentWeek,
        'canPublish': true,
        'isEmpty': false,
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
        'id': 'nut-draft-$week',
        'relationshipId': 'rel-1',
        'memberId': 'member-1',
        'coachId': 'coach-1',
        'kind': 'NUTRITION',
        'weekStart': week,
        'weekEnd': WeeklyPlanDates.weekEndFor(week),
        'status': 'OPEN',
        'source': 'COPIED_PREVIOUS',
        'title': src['title'],
        'payload': {
          'title': src['title'],
          'notes': src['notes'],
          'items': src['items'],
        },
        'revision': 1,
        'healthWarnings': const <Object>[],
      };
      draftsByWeek[week] = draft;
      return _json({'draft': draft, 'hasBlockingDanger': false});
    }
    if (path.endsWith('/weekly-plans/draft') && method == 'PUT') {
      final body = Map<String, dynamic>.from(options.data as Map);
      final week = body['weekStart'].toString();
      final payload = Map<String, dynamic>.from(body['payload'] as Map);
      lastSaveWeekStart = week;
      saveDraftPayloads.add(payload);
      final enriched = _enrichItems(payload['items']);
      final existing = draftsByWeek[week];
      final rev = ((existing?['revision'] as num?)?.toInt() ?? 0) + 1;
      final draft = {
        'id': existing?['id'] ?? 'nut-draft-$week',
        'relationshipId': 'rel-1',
        'memberId': 'member-1',
        'coachId': 'coach-1',
        'kind': 'NUTRITION',
        'weekStart': week,
        'weekEnd': WeeklyPlanDates.weekEndFor(week),
        'status': 'OPEN',
        'source': existing?['source'] ?? 'MANUAL',
        'title': payload['title'],
        'payload': {...payload, 'items': enriched},
        'revision': rev,
        'healthWarnings': const <Object>[],
      };
      draftsByWeek[week] = draft;
      return _json({'draft': draft, 'hasBlockingDanger': false});
    }
    if (path.endsWith('/preview') && method == 'GET') {
      final draft = draftsByWeek.values.last;
      final week = draft['weekStart'].toString();
      final warnings = blockPreviewWithAllergy
          ? [
              {
                'severity': 'DANGER',
                'code': 'ALLERGEN_MATCH',
                'message': 'Món ăn xung đột dị ứng: Dị ứng đậu phộng',
              },
            ]
          : <Object>[];
      return _json({
        'draft': draft,
        'member': {
          'memberId': 'member-1',
          'fullName': 'Nguyễn Thanh Bình',
          'dietaryPreferences': 'Dị ứng đậu phộng',
        },
        'kind': 'NUTRITION',
        'weekStart': week,
        'weekEnd': WeeklyPlanDates.weekEndFor(week),
        'weekLabel': WeeklyPlanDates.formatRangeVi(week),
        'currentPublished': publishedByWeek[week],
        'healthWarnings': warnings,
        'hasBlockingDanger': blockPreviewWithAllergy,
        'isEmpty': false,
        'canPublish': !blockPreviewWithAllergy,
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
        'id': 'pub-nut-$week-$publishCount',
        'status': 'ACTIVE',
        'weekStart': week,
        'version': publishCount,
      };
      publishedByWeek[week] = pub;
      draftsByWeek.remove(week);
      return _json({
        'published': pub,
        'draft': {...draft, 'status': 'PUBLISHED'},
      });
    }
    return _json(const <Object>[]);
  }

  @override
  void close({bool force = false}) {}
}
