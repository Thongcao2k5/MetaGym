import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_draft_page.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:flutter/services.dart';

void main() {
  testWidgets('student plan has no saved-draft entry even with legacy drafts', (
    tester,
  ) async {
    final adapter = _Adapter();
    final api = CoachTrainingApi(
      ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CoachPlanDetailPage(
          service: api,
          memberId: 'member-1',
          memberName: 'Test Member',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Giáo án tập luyện'), findsOneWidget);
    expect(find.byKey(const Key('plan-detail-header-drafts')), findsNothing);
    expect(find.text('Bản nháp chưa áp dụng'), findsNothing);
    expect(adapter.applied, 0);
  });

  testWidgets(
    'AI result remains local; edits save privately as weekly draft and open detail without publishing',
    (tester) async {
      final adapter = await _mount(tester);
      await generate(tester);
      expect(find.byType(CoachPlanFormPage), findsOneWidget);
      expect(adapter.created, 0);
      expect(adapter.updated, 0);
      expect(adapter.applied, 0);
      await tester.enterText(
        find.byKey(const Key('ai-plan-title')),
        'Giáo án Coach đã sửa',
      );
      final reps = find.byKey(const Key('exercise-reps-0-0'));
      await tester.ensureVisible(reps);
      await tester.enterText(reps, '12');
      await tap(tester, find.text('Lưu bản nháp'));
      expect(adapter.applied, 1);
      expect(adapter.created, 0);
      expect(adapter.updated, 0);
      expect(adapter.published, 0);
      expect(adapter.plan['title'], 'Giáo án Coach đã sửa');
      expect(
        (adapter.plan['days'] as List).first['exercises'].first['reps'],
        '12',
      );
      expect(find.byType(CoachPlanDetailPage), findsOneWidget);
      expect(find.byType(CoachPlanFormPage), findsNothing);
      expect(find.byType(CoachAiPlanDraftPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sources remain clickable in review and are included when saving draft',
    (tester) async {
      final opened = <String>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'launch') {
          opened.add((call.arguments as Map)['url'] as String);
        }
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      final adapter = await _mount(tester);
      await selectMember(tester);
      await tester.enterText(
        find.byKey(const Key('coach-ai-instruction')),
        'Giáo án ưu tiên hồ sơ học viên',
      );
      await tap(tester, find.byKey(const Key('coach-ai-web-research')));
      await tap(tester, find.byKey(const Key('coach-ai-generate')));
      expect(adapter.generated.single['useWebResearch'], true);
      expect(adapter.created, 0);
      await tap(tester, find.text('Nguồn PubMed', findRichText: true));
      expect(opened, ['https://pubmed.ncbi.nlm.nih.gov/123/']);
      await tap(tester, find.text('Lưu bản nháp'));
      expect(adapter.applied, 1);
      expect(adapter.published, 0);
      expect(
        adapter.plan['aiReviewNotes'],
        contains('https://pubmed.ncbi.nlm.nih.gov/123/'),
      );
    },
  );

  testWidgets('Coach must choose an ACTIVE student', (tester) async {
    final adapter = await _mount(tester);
    await tap(tester, find.byKey(const Key('coach-ai-generate')));
    expect(
      find.text('Chọn học viên và nhập yêu cầu tạo hoặc chỉnh giáo án.'),
      findsOneWidget,
    );
    expect(adapter.generated, isEmpty);
    await tap(tester, find.byKey(const Key('coach-ai-member')));
    expect(find.text('Paused student'), findsNothing);
    expect(find.text('Test Member'), findsOneWidget);
  });

  testWidgets(
    'leaving REVISE review discards edits without writing; generating again starts fresh',
    (tester) async {
      final adapter = await _mount(tester);
      await selectMember(tester);
      await tap(tester, find.byKey(const Key('coach-ai-mode')));
      await tap(tester, find.text('Chỉnh giáo án đang áp dụng').last);
      await tester.enterText(
        find.byKey(const Key('coach-ai-instruction')),
        'Giảm tải chân',
      );
      await tap(tester, find.byKey(const Key('coach-ai-generate')));
      expect(adapter.generated.single['mode'], 'REVISE');
      expect(adapter.studentPath, contains('/member-1/'));
      await tester.enterText(
        find.byKey(const Key('ai-plan-title')),
        'Thay đổi chưa áp dụng',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Rời đi'));
      expect(adapter.created, 0);
      expect(adapter.applied, 0);
      expect(adapter.plan['title'], 'Giáo án AI');
      expect(find.text('Mở bản nháp đã lưu'), findsNothing);
      await tap(tester, find.byKey(const Key('coach-ai-generate')));
      expect(adapter.generated.length, 2);
      expect(find.text('Thay đổi chưa áp dụng'), findsNothing);
      expect(find.byType(CoachPlanFormPage), findsOneWidget);
      expect(adapter.created, 0);
    },
  );

  for (final overload in [true, false]) {
    testWidgets(
      'generation error preserves request and retries without saving (overload=$overload)',
      (tester) async {
        final adapter = await _mount(tester);
        adapter.temporaryGenerate = overload;
        adapter.failGenerate = !overload;
        await generate(tester);
        expect(adapter.created, 0);
        expect(adapter.applied, 0);
        expect(find.text('Lên giáo án 3 buổi'), findsOneWidget);
        expect(
          overload
              ? find.textContaining('sau các lần thử tự động')
              : find.text('AI đang bận, thử lại sau.'),
          findsOneWidget,
        );
        await tap(tester, find.byKey(const Key('coach-ai-generate')));
        expect(adapter.generated.length, 2);
        expect(find.byType(CoachPlanFormPage), findsOneWidget);
        expect(adapter.created, 0);
        expect(adapter.applied, 0);
      },
    );
  }

  testWidgets(
    'apply failure keeps edits and sources; retry never regenerates or saves a draft',
    (tester) async {
      final adapter = await _mount(tester);
      await generate(tester);
      await tester.enterText(
        find.byKey(const Key('ai-plan-title')),
        'Giáo án sửa sau khi xem',
      );
      adapter.failApply = true;
      await tap(tester, find.text('Lưu bản nháp'));
      expect(find.byType(CoachPlanFormPage), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('ai-plan-title')),
        -400,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('coach-plan-form-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('ai-plan-title')))
            .controller!
            .text,
        'Giáo án sửa sau khi xem',
      );
      expect(adapter.applied, 0);
      expect(adapter.plan['title'], 'Giáo án AI');
      await tap(tester, find.text('Lưu bản nháp'));
      expect(adapter.applied, 1);
      expect(adapter.plan['title'], 'Giáo án sửa sau khi xem');
      expect(adapter.generated.length, 1);
      expect(adapter.created, 0);
      expect(adapter.published, 0);
    },
  );
}

Future<_Adapter> _mount(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(430, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final adapter = _Adapter();
  final client = ApiClient.withAdapter(
    config: ApiConfig.fromValues(environment: 'local'),
    adapter: adapter,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: CoachAiPlanDraftPage(client: client),
    ),
  );
  await tester.pumpAndSettle();
  return adapter;
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty &&
      find.byKey(const Key('coach-plan-form-list')).evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(
      finder,
      400,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('coach-plan-form-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> selectMember(WidgetTester tester) async {
  await tap(tester, find.byKey(const Key('coach-ai-member')));
  await tap(tester, find.text('Test Member').last);
}

Future<void> generate(WidgetTester tester) async {
  await selectMember(tester);
  await tester.enterText(
    find.byKey(const Key('coach-ai-instruction')),
    'Lên giáo án 3 buổi',
  );
  await tap(tester, find.byKey(const Key('coach-ai-generate')));
}

class _Adapter implements HttpClientAdapter {
  final generated = <Map<String, dynamic>>[];
  int created = 0, updated = 0, published = 0, applied = 0;
  bool failGenerate = false,
      failSave = false,
      failPublish = false,
      failApply = false;
  bool temporaryGenerate = false;
  String status = 'ACTIVE';
  String? studentPath;
  Map<String, dynamic> plan = {
    'title': 'Giáo án AI',
    'goal': 'Tăng cơ',
    'days': [
      {
        'dayNumber': 1,
        'title': 'Toàn thân',
        'notes': '',
        'exercises': [
          {
            'exerciseId': 'exercise-1',
            'displayOrder': 1,
            'sets': 3,
            'reps': '10',
            'restSeconds': 60,
            'notes': '',
          },
        ],
      },
    ],
  };
  Map<String, dynamic> get view => {
    ...plan,
    'id': 'draft-1',
    'status': status,
    'version': 2,
    'days': (plan['days'] as List)
        .map(
          (d) => {
            ...d,
            'exercises': (d['exercises'] as List)
                .map((e) => {...e, 'exerciseName': 'Leg Press'})
                .toList(),
          },
        )
        .toList(),
  };
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, dynamic> body = {};
    if (requestStream != null) {
      body = Map<String, dynamic>.from(
        jsonDecode(
          utf8.decode((await requestStream.toList()).expand((e) => e).toList()),
        ) as Map,
      );
    }
    final path = options.path;
    Object data;
    if (path == '/coach/members') {
      data = [
        {
          'id': 'rel-1',
          'memberId': 'member-1',
          'memberFullName': 'Test Member',
          'status': 'ACTIVE',
        },
        {
          'id': 'rel-2',
          'memberId': 'member-2',
          'memberFullName': 'Paused student',
          'status': 'PAUSED',
        },
      ];
    } else if (path.endsWith('/ai-plan-drafts')) {
      expect(options.receiveTimeout, const Duration(seconds: 120));
      generated.add(body);
      studentPath = path;
      if (temporaryGenerate) {
        temporaryGenerate = false;
        return ResponseBody.fromString(
          jsonEncode({
            'error': {
              'code': 'AI_TEMPORARILY_UNAVAILABLE',
              'message': 'Do not display upstream details',
              'details': {},
            },
          }),
          503,
          headers: {
            'content-type': ['application/json'],
          },
        );
      }
      if (failGenerate) {
        failGenerate = false;
        return error(429);
      }
      data = {
        'summary': body['useWebResearch'] == true
            ? 'Theo hồ sơ app và căn cứ [1](https://pubmed.ncbi.nlm.nih.gov/123/).\n[Nguồn PubMed](https://pubmed.ncbi.nlm.nih.gov/123/)'
            : 'Coach kiểm tra đầu gối trước khi áp dụng.',
        'draft': {
          ...plan,
          'aiReviewNotes': body['useWebResearch'] == true
              ? 'Theo hồ sơ app và căn cứ [1](https://pubmed.ncbi.nlm.nih.gov/123/).\n[Nguồn PubMed](https://pubmed.ncbi.nlm.nih.gov/123/)'
              : 'Coach kiểm tra đầu gối trước khi áp dụng.',
        },
      };
    } else if (path == '/coach/members/member-1/weekly-plans/draft' &&
        options.method == 'PUT') {
      if (failApply) {
        failApply = false;
        return error(503);
      }
      applied++;
      plan = Map<String, dynamic>.from(body['payload'] as Map);
      final weekStart =
          body['weekStart'] as String? ??
          WeeklyPlanDates.resolveCurrentWeekStart();
      data = {
        'draft': {
          'id': 'draft-1',
          'memberId': 'member-1',
          'kind': 'TRAINING',
          'weekStart': weekStart,
          'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
          'source': 'MANUAL',
          'status': 'OPEN',
          'title': plan['title'] ?? 'Giáo án AI',
          'payload': plan,
          'revision': 1,
        },
        'supersededPreviousDraft': false,
      };
    } else if (path == '/coach/members/member-1/weekly-plans') {
      final weekStart = WeeklyPlanDates.resolveCurrentWeekStart();
      data = {
        'member': {
          'memberId': 'member-1',
          'memberName': 'Test Member',
          'relationshipStatus': 'ACTIVE',
        },
        'kind': 'TRAINING',
        'weekStart': weekStart,
        'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
        'isCurrentWeek': true,
        'isFutureWeek': false,
        'isEditable': true,
        'canCopyPreviousWeek': false,
        'published': null,
        'draft': applied > 0
            ? {
                'id': 'draft-1',
                'memberId': 'member-1',
                'kind': 'TRAINING',
                'weekStart': weekStart,
                'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
                'source': 'MANUAL',
                'status': 'OPEN',
                'title': plan['title'] ?? 'Giáo án AI',
                'payload': plan,
                'revision': 1,
              }
            : null,
      };
    } else if (path == '/coach/members/member-1/training-plans/current' &&
        options.method == 'PUT') {
      if (failApply) {
        failApply = false;
        return error(503);
      }
      applied++;
      plan = body;
      status = 'ACTIVE';
      data = view;
    } else if (path.endsWith('/training-plan-drafts') &&
        options.method == 'POST') {
      if (failSave) {
        failSave = false;
        return error(503);
      }
      created++;
      plan = body;
      data = view;
    } else if (path == '/exercises') {
      data = [
        {'id': 'exercise-1', 'name': 'Leg Press', 'status': 'ACTIVE'},
      ];
    } else if (path == '/coach/training-plan-drafts/draft-1' &&
        options.method == 'PATCH') {
      updated++;
      plan = body;
      data = view;
    } else if (path.endsWith('/publications')) {
      if (failPublish) {
        failPublish = false;
        return error(503);
      }
      published++;
      status = 'ACTIVE';
      data = view;
    } else if (path == '/coach/members/member-1/training-plans') {
      data = [
        view,
        {...view, 'id': 'legacy-draft', 'status': 'DRAFT'},
      ];
    } else if (path == '/training-plans/draft-1') {
      data = view;
    } else {
      throw StateError('Unexpected request ${options.method} $path');
    }
    return ResponseBody.fromString(
      jsonEncode({'data': data}),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  ResponseBody error(int statusCode) => ResponseBody.fromString(
    jsonEncode({
      'error': {
        'code': 'AI_RATE_LIMITED',
        'message': 'AI đang bận, thử lại sau.',
        'details': {},
      },
    }),
    statusCode,
    headers: {
      'content-type': ['application/json'],
    },
  );
  @override
  void close({bool force = false}) {}
}
