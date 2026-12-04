import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_detail_page.dart';
import 'package:meta_gym_app/features/training/presentation/coach_plan_form_page.dart';
import 'package:meta_gym_app/features/training/presentation/coach_training_page.dart';

void main() {
  testWidgets(
    'CAPI-06: CoachMemberPlansPage preserves plans on 503 refresh error, recovers on retry, hides DRAFT, and gates PAUSED/ENDED write CTAs',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi06MockAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final service = CoachTrainingApi(api);

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachMemberPlansPage(
            member: const CoachMemberSummary(
              relationshipId: 'rel-act',
              memberId: 'member-1',
              memberFullName: 'Nguyễn Thanh Bình',
              status: 'ACTIVE',
            ),
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // V2 hides DRAFT plans, shows ACTIVE & ARCHIVED, shows update CTA (not create)
      expect(find.text('Giáo án V2 Active'), findsWidgets);
      expect(find.text('Giáo án V1 Archived'), findsOneWidget);
      expect(find.text('Nháp V1 ẩn'), findsNothing);
      expect(find.byKey(const Key('member-plans-update-btn')), findsOneWidget);
      expect(find.byKey(const Key('member-plans-create-btn')), findsNothing);
      expect(find.byKey(const Key('member-plans-header-add')), findsNothing);

      // Refresh with 503 -> preserves existing ACTIVE/ARCHIVED plans + shows retry banner
      adapter.failGetPlans = true;
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text('Giáo án V1 Archived'), findsOneWidget);

      // Recover on retry
      adapter.failGetPlans = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsNothing);

      // PAUSED member hides create & update CTAs completely
      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachMemberPlansPage(
            member: const CoachMemberSummary(
              relationshipId: 'rel-pau',
              memberId: 'member-paused',
              memberFullName: 'Võ Thu Hạnh',
              status: 'PAUSED',
            ),
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('member-plans-update-btn')), findsNothing);
      expect(find.byKey(const Key('member-plans-create-btn')), findsNothing);
      expect(find.byKey(const Key('member-plans-header-add')), findsNothing);
    },
  );

  testWidgets(
    'B06-R1: CoachPlanDetailPage is read-only for PAUSED ACTIVE plan & ARCHIVED plans, and editable only for ACTIVE member ACTIVE plan',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi06MockAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final service = CoachTrainingApi(api);

      // 1. Fresh PAUSED member -> open ACTIVE plan -> detail loads, edit controls MUST be hidden
      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachMemberPlansPage(
            member: const CoachMemberSummary(
              relationshipId: 'rel-pau',
              memberId: 'member-paused',
              memberFullName: 'Võ Thu Hạnh',
              status: 'PAUSED',
            ),
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Giáo án V2 Active').last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Giáo án V2 Active').last);
      await tester.pumpAndSettle();
      expect(find.byType(CoachPlanDetailPage), findsOneWidget);
      expect(find.text('Không tải được giáo trình.'), findsNothing);
      expect(find.textContaining('Barbell Squat'), findsOneWidget);
      expect(find.byKey(const Key('plan-detail-header-edit')), findsNothing);
      expect(find.text('Chỉnh sửa giáo trình'), findsNothing);

      // 2. Fresh ACTIVE member -> open ACTIVE plan -> detail loads & edit controls present
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: MetaGymTheme.dark,
          home: CoachMemberPlansPage(
            member: const CoachMemberSummary(
              relationshipId: 'rel-act',
              memberId: 'member-1',
              memberFullName: 'Nguyễn Thanh Bình',
              status: 'ACTIVE',
            ),
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Giáo án V2 Active').last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Giáo án V2 Active').last);
      await tester.pumpAndSettle();
      expect(find.byType(CoachPlanDetailPage), findsOneWidget);
      expect(find.textContaining('Barbell Squat'), findsOneWidget);
      expect(find.byKey(const Key('plan-detail-header-edit')), findsNothing);
      expect(find.text('Chỉnh sửa giáo trình'), findsOneWidget);

      // 3. Fresh ACTIVE member -> open ARCHIVED plan -> detail is read-only
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: MetaGymTheme.dark,
          home: CoachMemberPlansPage(
            member: const CoachMemberSummary(
              relationshipId: 'rel-act',
              memberId: 'member-1',
              memberFullName: 'Nguyễn Thanh Bình',
              status: 'ACTIVE',
            ),
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Giáo án V1 Archived'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Giáo án V1 Archived'));
      await tester.pumpAndSettle();
      expect(find.byType(CoachPlanDetailPage), findsOneWidget);
      expect(find.textContaining('Barbell Squat'), findsOneWidget);
      expect(find.byKey(const Key('plan-detail-header-edit')), findsNothing);
      expect(find.text('Chỉnh sửa giáo trình'), findsNothing);
    },
  );

  testWidgets(
    'CoachPlanDetailPage(memberId) loads ACTIVE plan directly, opens ARCHIVED history sheet read-only, and renders empty state + Create CTA when no plans exist',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi06MockAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final service = CoachTrainingApi(api);

      // 1. Direct memberId mode: loads ACTIVE plan directly, hides Bữa ăn/Lịch ăn, shows History icon
      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachPlanDetailPage(
            memberId: 'member-1',
            memberName: 'Nguyễn Thanh Bình',
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Giáo án V2 Active'), findsOneWidget);
      expect(find.textContaining('Barbell Squat'), findsOneWidget);
      expect(find.text('Bữa ăn'), findsNothing);
      expect(find.text('Lịch ăn'), findsNothing);
      expect(find.byKey(const Key('plan-detail-header-edit')), findsNothing);
      expect(find.byKey(const Key('plan-detail-edit-active-btn')), findsOneWidget);
      expect(find.byKey(const Key('plan-detail-header-history')), findsOneWidget);

      // Open ARCHIVED history sheet and open read-only archived plan
      await tester.tap(find.byKey(const Key('plan-detail-header-history')));
      await tester.pumpAndSettle();
      expect(find.text('Lịch sử giáo trình'), findsOneWidget);
      expect(find.text('Giáo án V1 Archived'), findsOneWidget);

      await tester.tap(find.text('Giáo án V1 Archived'));
      await tester.pumpAndSettle();
      expect(find.text('Giáo án V1 Archived'), findsWidgets);
      expect(find.text('Chỉnh sửa giáo trình'), findsNothing);
      expect(find.byKey(const Key('plan-detail-create-btn')), findsNothing);

      // 2. Empty plans -> renders empty state + Tạo giáo trình CTA, hides history button
      adapter.emptyPlans = true;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: MetaGymTheme.dark,
          home: CoachPlanDetailPage(
            memberId: 'member-empty',
            memberName: 'Trần Minh Anh',
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chưa có giáo trình tập luyện'), findsOneWidget);
      expect(find.byKey(const Key('plan-detail-create-btn')), findsOneWidget);
      expect(find.byKey(const Key('plan-detail-header-history')), findsNothing);
    },
  );

  testWidgets(
    'CAPI-06: CoachPlanFormPage with CoachTrainingApi saves via PUT /current with catalog exercise and never calls retired V1 POST/publish',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi06MockAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final service = CoachTrainingApi(api);

      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: CoachPlanFormPage(
            memberId: 'member-1',
            memberName: 'Nguyễn Thanh Bình',
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listFinder = find
          .descendant(
            of: find.byKey(const Key('coach-plan-form-list')),
            matching: find.byType(Scrollable),
          )
          .first;

      await tester.enterText(
        find.byKey(const Key('plan-title')),
        'Giáo án V2 Chân & Mông',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('day-date-0')),
        200,
        scrollable: listFinder,
      );
      await tester.tap(find.byKey(const Key('day-date-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('day-title-0')),
        200,
        scrollable: listFinder,
      );
      await tester.enterText(find.byKey(const Key('day-title-0')), 'Ngày 1 Chân');

      await tester.scrollUntilVisible(
        find.byKey(const Key('exercise-choice-0-0')),
        200,
        scrollable: listFinder,
      );
      await tester.tap(find.byKey(const Key('exercise-choice-0-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Barbell Squat').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('exercise-reps-0-0')), '10');
      await tester.scrollUntilVisible(
        find.byKey(const Key('day-meal-0-0')),
        200,
        scrollable: listFinder,
      );
      await tester.enterText(
        find
            .descendant(
              of: find.byKey(const Key('day-meal-0-0')),
              matching: find.byType(TextField),
            )
            .at(1),
        'Ức gà và cơm',
      );

      await tester.scrollUntilVisible(
        find.text('Lưu giáo trình'),
        250,
        scrollable: listFinder,
      );
      await tester.tap(find.text('Lưu giáo trình'));
      await tester.pumpAndSettle();

      expect(adapter.legacyWriteHits, isEmpty);
      expect(adapter.savedCurrentPayloads.length, 1);
      final sent = adapter.savedCurrentPayloads.first;
      expect(sent['title'], 'Giáo án V2 Chân & Mông');
      final days = sent['days'] as List;
      expect((days.first as Map)['exercises'][0]['exerciseId'], 'ex-squat');
    },
  );
}

class _Capi06MockAdapter implements HttpClientAdapter {
  bool failGetPlans = false;
  bool emptyPlans = false;
  final List<Map<String, dynamic>> savedCurrentPayloads = [];
  final List<String> legacyWriteHits = [];

  ResponseBody _ok(Object? data) => ResponseBody.fromString(
    jsonEncode({'data': data}),
    200,
    headers: {Headers.contentTypeHeader: ['application/json']},
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST' || options.method == 'PATCH') {
      legacyWriteHits.add('${options.method} ${options.path}');
      return ResponseBody.fromString(
        jsonEncode({
          'error': {'code': 'LEGACY_WORKFLOW_RETIRED', 'message': 'Retired V1'},
        }),
        410,
        headers: {Headers.contentTypeHeader: ['application/json']},
      );
    }
    if (options.path.endsWith('/training-plans') && options.method == 'GET') {
      if (failGetPlans) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {'code': 'SERVICE_UNAVAILABLE', 'message': 'Lỗi tải giáo trình'},
          }),
          503,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      if (emptyPlans) {
        return _ok(<Object>[]);
      }
      return _ok([
        {
          'id': 'plan-act',
          'title': 'Giáo án V2 Active',
          'status': 'ACTIVE',
          'version': 2,
          'days': <Object>[],
        },
        {
          'id': 'plan-arch',
          'title': 'Giáo án V1 Archived',
          'status': 'ARCHIVED',
          'version': 1,
          'days': <Object>[],
        },
        {
          'id': 'plan-draft',
          'title': 'Nháp V1 ẩn',
          'status': 'DRAFT',
          'version': 3,
          'days': <Object>[],
        },
      ]);
    }
    if (options.path.startsWith('/training-plans/') && options.method == 'GET') {
      final id = options.path.split('/').last;
      final isArchived = id == 'plan-arch';
      return _ok({
        'id': id,
        'title': isArchived ? 'Giáo án V1 Archived' : 'Giáo án V2 Active',
        'status': isArchived ? 'ARCHIVED' : 'ACTIVE',
        'version': isArchived ? 1 : 2,
        'days': [
          {
            'dayNumber': 1,
            'title': 'Ngày 1',
            'exercises': [
              {
                'exerciseId': 'ex-squat',
                'exerciseName': 'Barbell Squat',
                'displayOrder': 1,
                'sets': 4,
                'reps': '10',
              },
            ],
            'meals': <Object>[],
          },
        ],
      });
    }
    if (options.path.endsWith('/exercises') && options.method == 'GET') {
      return _ok([
        {
          'id': 'ex-squat',
          'name': 'Barbell Squat',
          'targetMuscles': ['Đùi trước'],
          'difficulty': 'INTERMEDIATE',
          'status': 'ACTIVE',
        },
      ]);
    }
    if (options.path.endsWith('/training-plans/current') && options.method == 'PUT') {
      final body = Map<String, dynamic>.from(options.data as Map);
      savedCurrentPayloads.add(body);
      return _ok({
        'id': 'plan-new-v3',
        'title': body['title'],
        'status': 'ACTIVE',
        'version': 3,
        'days': body['days'],
      });
    }
    return _ok(<Object>[]);
  }

  @override
  void close({bool force = false}) {}
}
