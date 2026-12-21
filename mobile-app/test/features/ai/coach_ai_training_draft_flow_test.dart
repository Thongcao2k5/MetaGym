import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';

void main() {
  Future<void> setPhoneViewport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  void expectAccessibleAction(WidgetTester tester, String key) {
    final action = find.byKey(Key(key));
    final snackFinder = find.byType(MetaNotice);
    if (snackFinder.evaluate().isNotEmpty) {
      final snack = tester.getRect(snackFinder);
      expect(snack.bottom, lessThanOrEqualTo(tester.getRect(action).top));
    }
    expect(action.hitTestable(), findsOneWidget);
  }

  Future<void> scrollAndTap(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty &&
        find.byKey(const Key('coach-plan-form-list')).evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        finder,
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('coach-plan-form-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'saving PROPOSED TRAINING plan stores private OPEN draft without publishing or sending',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _TrainingAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final updatedEvents = <(String, String)>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(
            client: client,
            resultId: 'proposal-tr',
            onDraftUpdated: (title, status) =>
                updatedEvents.add((title, status)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đề xuất AI • Chưa lưu'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-save-proposal')), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsNothing);
      expect(find.byKey(const Key('coach-ai-review-send')), findsNothing);

      await tester.tap(find.byKey(const Key('coach-ai-save-proposal')));
      await tester.pumpAndSettle();

      expect(adapter.saveDraftCalls, [false]);
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(
        find.text('Đã lưu bản nháp. Học viên chưa nhận giáo án.'),
        findsNothing,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(MetaNotice), findsNothing);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(find.text('Rev 1'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-save-proposal')), findsNothing);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-review-send')), findsOneWidget);
      expectAccessibleAction(tester, 'coach-ai-edit-draft');
      expectAccessibleAction(tester, 'coach-ai-review-send');
      expect(updatedEvents, [('Giáo án AI Tuần Này', 'OPEN')]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'save-proposal 503 failure keeps PROPOSED state without publishing and retries cleanly',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _TrainingAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      )..failSaveDraftOnce = true;
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final updatedEvents = <(String, String)>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(
            client: client,
            resultId: 'proposal-tr',
            onDraftUpdated: (title, status) =>
                updatedEvents.add((title, status)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('coach-ai-save-proposal')));
      await tester.pumpAndSettle();

      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.byType(MetaNotice), findsOneWidget);
      final saveRect = tester.getRect(
        find.byKey(const Key('coach-ai-save-proposal')),
      );
      final snackRect = tester.getRect(find.byType(MetaNotice));
      expect(
        saveRect.overlaps(snackRect),
        isFalse,
        reason: '1.02 error notice must not overlap save button',
      );
      expect(find.text('Dịch vụ lưu nháp tạm bận.'), findsNothing);
      expect(find.text('Đề xuất AI • Chưa lưu'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-save-proposal')), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsNothing);
      expect(find.byKey(const Key('coach-ai-review-send')), findsNothing);
      expect(updatedEvents, isEmpty);
      expect(adapter.saveDraftCalls, [false]);
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);

      expectAccessibleAction(tester, 'coach-ai-save-proposal');

      await tester.tap(find.byKey(const Key('coach-ai-save-proposal')));
      await tester.pumpAndSettle();

      expect(adapter.saveDraftCalls, [false, false]);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsOneWidget);
      expect(updatedEvents, [('Giáo án AI Tuần Này', 'OPEN')]);
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editing TRAINING draft failure keeps form edits and retries PUT without publishing',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _TrainingAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(client: client, resultId: 'draft-tr-1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('coach-ai-edit-draft')));
      await tester.pumpAndSettle();
      expect(find.byType(CoachPlanFormPage), findsOneWidget);

      final titleField = find.widgetWithText(TextField, 'Giáo án AI Tuần Này');
      await tester.enterText(titleField, 'Giáo án AI sửa sau lỗi');
      final repsField = find.byKey(const Key('exercise-reps-0-0'));
      await tester.ensureVisible(repsField);
      await tester.enterText(repsField, '15');

      adapter.failDraftPutOnce = true;
      await scrollAndTap(
        tester,
        find.byKey(const Key('plan-form-save-draft-btn')),
      );

      expect(find.byType(CoachPlanFormPage), findsOneWidget);
      final formScrollable = find
          .descendant(
            of: find.byKey(const Key('coach-plan-form-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        -300,
        scrollable: formScrollable,
      );
      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.text('Không thể lưu bản nháp lúc này.'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('exercise-reps-0-0')),
        300,
        scrollable: formScrollable,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('exercise-reps-0-0')))
            .controller!
            .text,
        '15',
      );
      await tester.scrollUntilVisible(
        find.text('Giáo án AI sửa sau lỗi'),
        -300,
        scrollable: formScrollable,
      );
      expect(find.text('Giáo án AI sửa sau lỗi'), findsOneWidget);
      expect(adapter.draftPutCalls, 1);
      expect(adapter.draft['revision'], 1);
      expect(adapter.draft['payload']['title'], 'Giáo án AI Tuần Này');
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);

      await scrollAndTap(
        tester,
        find.byKey(const Key('plan-form-save-draft-btn')),
      );

      expect(adapter.draftPutCalls, 2);
      expect(adapter.saveDraftCalls, isEmpty);
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(find.byType(CoachPlanFormPage), findsNothing);
      expect(find.byType(CoachAiPlanResultPage), findsOneWidget);
      expect(find.text('Giáo án AI sửa sau lỗi'), findsOneWidget);
      expect(find.text('Rev 2'), findsOneWidget);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'canceling preview never publishes; non-409 publish 503 reuses idempotencyKey before marking PUBLISHED',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _TrainingAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final updatedEvents = <(String, String)>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(
            client: client,
            resultId: 'draft-tr-1',
            onDraftUpdated: (title, status) =>
                updatedEvents.add((title, status)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1) Open preview then cancel -> zero publish calls, still OPEN
      await tester.tap(find.byKey(const Key('coach-ai-review-send')));
      await tester.pumpAndSettle();
      expect(adapter.previewCalls, 1);
      await tester.tap(find.byKey(const Key('weekly-preview-cancel-btn')));
      await tester.pumpAndSettle();

      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-review-send')), findsOneWidget);

      // 2) Confirm publish with 503 failure -> stays OPEN, no PUBLISHED event
      adapter.failPublishOnce = true;
      await tester.tap(find.byKey(const Key('coach-ai-review-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
      await tester.pumpAndSettle();

      expect(adapter.publishCalls, 1);
      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.text('Tạm thời chưa gửi được giáo án.'), findsNothing);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-review-send')), findsOneWidget);
      expect(
        updatedEvents.where((e) => e.$2 == 'PUBLISHED'),
        isEmpty,
      );

      // 3) Retry publish -> reuses exact same idempotencyKey and marks PUBLISHED
      await tester.tap(find.byKey(const Key('coach-ai-review-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
      await tester.pumpAndSettle();

      expect(adapter.publishCalls, 2);
      expect(adapter.publishIdempotencyKeys.length, 2);
      expect(
        adapter.publishIdempotencyKeys[0],
        adapter.publishIdempotencyKeys[1],
      );
      expect(adapter.sendCalls, 0);
      expect(find.text('Đã gửi cho học viên'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsNothing);
      expect(find.byKey(const Key('coach-ai-review-send')), findsNothing);
      expect(updatedEvents.last, ('Giáo án AI Tuần Này', 'PUBLISHED'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'initial load 503 shows retry without actions; preview 503 blocks publish',
    (tester) async {
      await setPhoneViewport(tester);
      final adapter = _TrainingAiDraftAdapter(
        weekStart: WeeklyPlanDates.resolveCurrentWeekStart(),
      )..failInitialGetOnce = true;
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachAiPlanResultPage(client: client, resultId: 'draft-tr-1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.text('Máy chủ AI tạm bận.'), findsNothing);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.byKey(const Key('coach-ai-save-proposal')), findsNothing);
      expect(find.byKey(const Key('coach-ai-edit-draft')), findsNothing);
      expect(find.byKey(const Key('coach-ai-review-send')), findsNothing);
      expect(adapter.publishCalls, 0);

      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);

      adapter.failPreviewOnce = true;
      await tester.tap(find.byKey(const Key('coach-ai-review-send')));
      await tester.pumpAndSettle();

      expect(
        find.text('Máy chủ đang gặp sự cố. Vui lòng thử lại sau.'),
        findsOneWidget,
      );
      expect(find.text('Không tải được bản xem trước.'), findsNothing);
      expect(find.byKey(const Key('weekly-preview-confirm-btn')), findsNothing);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsOneWidget);
      expect(adapter.publishCalls, 0);
      expect(adapter.sendCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );
}

class _TrainingAiDraftAdapter implements HttpClientAdapter {
  _TrainingAiDraftAdapter({required this.weekStart});

  final String weekStart;
  final saveDraftCalls = <bool>[];
  final publishIdempotencyKeys = <String>[];
  int draftPutCalls = 0;
  int previewCalls = 0;
  int publishCalls = 0;
  int sendCalls = 0;

  bool failInitialGetOnce = false;
  bool failSaveDraftOnce = false;
  bool failDraftPutOnce = false;
  bool failPreviewOnce = false;
  bool failPublishOnce = false;
  bool _proposalSaved = false;

  late Map<String, dynamic> draft = {
    'id': 'draft-tr-1',
    'draftId': 'draft-tr-1',
    'memberId': 'member-1',
    'memberName': 'Minh Anh',
    'kind': 'TRAINING',
    'weekStart': weekStart,
    'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
    'source': 'AI',
    'status': 'OPEN',
    'revision': 1,
    'summary': 'Tối ưu phục hồi khớp gối.',
    'sources': [
      {'title': 'ACSM', 'url': 'https://example.org/acsm'},
    ],
    'payload': {
      'title': 'Giáo án AI Tuần Này',
      'goal': 'Tăng sức mạnh',
      'days': [
        {
          'dayNumber': 1,
          'scheduledDate': weekStart,
          'title': 'Buổi 1',
          'notes': '',
          'exercises': [
            {
              'exerciseId': 'ex-1',
              'exerciseName': 'Leg Press',
              'displayOrder': 1,
              'sets': 3,
              'reps': '10',
              'restSeconds': 60,
              'notes': '',
            },
          ],
        },
      ],
    },
  };

  Map<String, dynamic> get _proposalView => {
    ...draft,
    'id': 'proposal-tr',
    'draftId': null,
    'status': 'PROPOSED',
    'hasExistingDraft': false,
  };

  ResponseBody _json(Object data, {int statusCode = 200}) =>
      ResponseBody.fromString(
        jsonEncode(data),
        statusCode,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  ResponseBody _error(int statusCode, String code, String message) => _json(
    {
      'error': {'code': code, 'message': message, 'details': {}},
    },
    statusCode: statusCode,
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = requestStream == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(
            jsonDecode(
              utf8.decode(
                (await requestStream.toList()).expand((e) => e).toList(),
              ),
            ) as Map,
          );
    final path = options.path;

    if (path == '/coach/ai-plans/proposal-tr' && options.method == 'GET') {
      return _json({'data': _proposalSaved ? draft : _proposalView});
    }
    if (path == '/coach/ai-plans/proposal-tr/save-draft' &&
        options.method == 'POST') {
      saveDraftCalls.add(body['replaceExisting'] as bool? ?? false);
      if (failSaveDraftOnce) {
        failSaveDraftOnce = false;
        return _error(503, 'DRAFT_SAVE_UNAVAILABLE', 'Dịch vụ lưu nháp tạm bận.');
      }
      _proposalSaved = true;
      return _json({'data': draft});
    }
    if (path == '/coach/ai-plans/draft-tr-1' && options.method == 'GET') {
      if (failInitialGetOnce) {
        failInitialGetOnce = false;
        return _error(503, 'AI_DRAFT_LOAD_FAILED', 'Máy chủ AI tạm bận.');
      }
      return _json({'data': draft});
    }
    if (path == '/coach/ai-plans/draft-tr-1/send' && options.method == 'POST') {
      sendCalls++;
      return _error(400, 'UNEXPECTED_LEGACY_SEND', 'Unexpected legacy send');
    }
    if (path == '/exercises') {
      return _json({
        'data': [
          {'id': 'ex-1', 'name': 'Leg Press', 'status': 'ACTIVE'},
        ],
      });
    }
    if (path == '/coach/members/member-1/weekly-plans' &&
        options.method == 'GET') {
      return _json({
        'data': {
          'member': {
            'memberId': 'member-1',
            'memberName': 'Minh Anh',
            'relationshipStatus': 'ACTIVE',
          },
          'kind': 'TRAINING',
          'weekStart': weekStart,
          'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
          'isCurrentWeek': true,
          'isFutureWeek': false,
          'isEditable': true,
          'canCopyPreviousWeek': false,
          'published': draft['status'] == 'PUBLISHED' ? draft['payload'] : null,
          'draft': draft['status'] == 'OPEN' ? draft : null,
        },
      });
    }
    if (path == '/coach/members/member-1/weekly-plans/draft' &&
        options.method == 'PUT') {
      draftPutCalls++;
      if (failDraftPutOnce) {
        failDraftPutOnce = false;
        return _error(
          503,
          'DRAFT_UPDATE_UNAVAILABLE',
          'Không thể lưu bản nháp lúc này.',
        );
      }
      draft['payload'] = Map<String, dynamic>.from(body['payload'] as Map);
      draft['revision'] = (draft['revision'] as int) + 1;
      return _json({
        'data': {'draft': draft, 'supersededPreviousDraft': false},
      });
    }
    if (path == '/coach/weekly-plan-drafts/draft-tr-1/preview' &&
        options.method == 'GET') {
      previewCalls++;
      if (failPreviewOnce) {
        failPreviewOnce = false;
        return _error(
          503,
          'PREVIEW_UNAVAILABLE',
          'Không tải được bản xem trước.',
        );
      }
      return _json({
        'data': {
          'draft': draft,
          'member': {
            'memberId': 'member-1',
            'memberName': 'Minh Anh',
            'relationshipStatus': 'ACTIVE',
          },
          'relationshipStatus': 'ACTIVE',
          'healthWarnings': <Map<String, dynamic>>[],
          'hasBlockingDanger': false,
          'canPublish': true,
        },
      });
    }
    if (path == '/coach/weekly-plan-drafts/draft-tr-1/publish' &&
        options.method == 'POST') {
      publishCalls++;
      final key = body['idempotencyKey']?.toString() ?? '';
      publishIdempotencyKeys.add(key);
      if (failPublishOnce) {
        failPublishOnce = false;
        return _error(
          503,
          'PUBLISH_UNAVAILABLE',
          'Tạm thời chưa gửi được giáo án.',
        );
      }
      draft['status'] = 'PUBLISHED';
      return _json({
        'data': {
          'draft': draft,
          'published': draft['payload'],
          'publicationId': 'pub-tr-1',
        },
      });
    }
    throw StateError('Unexpected request ${options.method} $path');
  }

  @override
  void close({bool force = false}) {}
}
