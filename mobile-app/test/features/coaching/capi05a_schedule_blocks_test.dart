import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/features/coach/presentation/coach_schedule_management_pages.dart';

void main() {
  testWidgets(
    'CAPI-05a: CoachWorkWeekPage handles 503/retry, 200 [], valid contiguous preset save, non-contiguous guard, and 409 commitments',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi05aMockAdapter()..failWorkSlotsGet = true;
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CoachWorkWeekPage(apiClient: api, coachId: 'coach-b-id'),
        ),
      );
      await tester.pumpAndSettle();

      // 503 on load surfaces error + retry
      expect(find.text('Thử lại'), findsOneWidget);

      // Retry with 200 empty -> populates default 6/7 draft cleanly
      adapter.failWorkSlotsGet = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsNothing);
      expect(find.text('6 / 7 ngày'), findsOneWidget);

      // Make Monday non-contiguous by adding '14:00' (unique text in Monday's picker: 06:00, 07:30, 09:00, 10:30, 14:00)
      await tester.scrollUntilVisible(
        find.text('14:00'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('14:00'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('workweek-save-btn')));
      await tester.pumpAndSettle();
      expect(adapter.putWorkSlotsPayloads, isEmpty);
      await tester.scrollUntilVisible(
        find.textContaining('cần các khung 90 phút liên tiếp nhau'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('cần các khung 90 phút liên tiếp nhau'),
        findsOneWidget,
      );

      // Select 'Cả ngày (8 ca 90p)' preset -> strictly contiguous 90-min slots
      await tester.scrollUntilVisible(
        find.text('Cả ngày (8 ca 90p)'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Cả ngày (8 ca 90p)'));
      await tester.pumpAndSettle();

      // Server 409 commitment guard shows error without closing page
      adapter.putWorkSlotsStatus = 409;
      await tester.tap(find.byKey(const Key('workweek-save-btn')));
      await tester.pumpAndSettle();
      expect(adapter.putWorkSlotsPayloads.length, 1);
      await tester.scrollUntilVisible(
        find.textContaining('có gói Coach đang hiệu lực'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('có gói Coach đang hiệu lực'),
        findsOneWidget,
      );

      // Verify payload from 'Cả ngày' preset has strictly 90-min contiguous intervals
      final savedDays = adapter.putWorkSlotsPayloads.last['days'] as List;
      expect(savedDays.length, 6);
      final mondayStarts = List<String>.from(
        (savedDays.first as Map)['starts'] as List,
      );
      expect(
        mondayStarts,
        ['06:00', '07:30', '09:00', '10:30', '12:00', '13:30', '15:00', '16:30'],
      );

      // Recover on 200 save
      adapter.putWorkSlotsStatus = 200;
      await tester.tap(find.byKey(const Key('workweek-save-btn')));
      await tester.pumpAndSettle();
      expect(adapter.putWorkSlotsPayloads.length, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CAPI-05a: CoachBlockedSlotsPage handles 503 work-slots, 200 [] unconfigured day without fake slots, block +07:00, and unblock',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _Capi05aMockAdapter()..failWorkSlotsGet = true;
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CoachBlockedSlotsPage(apiClient: api, coachId: 'coach-a-id'),
        ),
      );
      await tester.pumpAndSettle();

      // work-slots failure must NOT be swallowed silently
      expect(find.text('Thử lại'), findsOneWidget);

      // Recover with empty work-slots -> shows no fake hardcoded slots & disables submit
      adapter.failWorkSlotsGet = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Ngày đã chọn chưa mở khung giờ làm việc tuần.'), findsOneWidget);
      expect(find.text('06:00 – 07:30'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('blocked-slot-submit')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('blocked-slot-submit')));
      await tester.pumpAndSettle();
      expect(adapter.putBlockPayloads, isEmpty);

      // Provide all 7 weekdays configured & refresh -> slots appear, block with +07:00 & unblock
      adapter.workDays = [
        for (var wd = 1; wd <= 7; wd++)
          {
            'weekday': wd,
            'starts': ['06:00', '07:30', '09:00', '10:30'],
          },
      ];
      // Scroll back to top of ListView so pull-to-refresh starts at offset 0
      await tester.drag(find.byType(ListView).first, const Offset(0, 800));
      await tester.pumpAndSettle();
      await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('06:00 – 07:30'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('06:00 – 07:30'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('blocked-slot-submit')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('blocked-slot-submit')));
      await tester.pumpAndSettle();
      expect(adapter.putBlockPayloads.length, 1);
      final blockReq = adapter.putBlockPayloads.first;
      expect(blockReq['blocked'], isTrue);
      expect(blockReq['startsAt'].toString(), endsWith('+07:00'));

      // Block now listed -> tap delete button to unblock
      await tester.scrollUntilVisible(
        find.byKey(const Key('blocked-slot-delete-0')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('blocked-slot-delete-0')));
      await tester.pumpAndSettle();
      expect(adapter.putBlockPayloads.length, 2);
      expect(adapter.putBlockPayloads.last['blocked'], isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}

class _Capi05aMockAdapter implements HttpClientAdapter {
  bool failWorkSlotsGet = false;
  int putWorkSlotsStatus = 200;
  List<Map<String, Object?>> workDays = [];
  List<Map<String, Object?>> blocks = [];
  final List<Map<String, dynamic>> putWorkSlotsPayloads = [];
  final List<Map<String, dynamic>> putBlockPayloads = [];

  ResponseBody _error(int status, String code, String message) => ResponseBody.fromString(
    jsonEncode({'error': {'code': code, 'message': message, 'details': {}}}),
    status,
    headers: {Headers.contentTypeHeader: ['application/json']},
  );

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
    if (options.path.endsWith('/work-slots') && options.method == 'GET') {
      if (failWorkSlotsGet) {
        return _error(503, 'SERVICE_UNAVAILABLE', 'Không tải được lịch tuần');
      }
      return _ok({'days': workDays, 'configured': workDays.length >= 6});
    }
    if (options.path == '/coach/work-slots' && options.method == 'PUT') {
      final body = Map<String, dynamic>.from(options.data as Map);
      putWorkSlotsPayloads.add(body);
      if (putWorkSlotsStatus == 409) {
        return _error(
          409,
          'SCHEDULE_HAS_COMMITMENTS',
          'Chưa thể đổi lịch cố định trong khi có gói Coach đang hiệu lực hoặc đang chờ',
        );
      }
      workDays = (body['days'] as List)
          .map((e) => Map<String, Object?>.from(e as Map))
          .toList();
      return _ok({'days': workDays, 'configured': true});
    }
    if (options.path == '/coach-bookings/blocks' && options.method == 'GET') {
      return _ok(blocks);
    }
    if (options.path == '/coach-bookings/blocks' && options.method == 'PUT') {
      final body = Map<String, dynamic>.from(options.data as Map);
      putBlockPayloads.add(body);
      final startsAt = body['startsAt'] as String;
      if (body['blocked'] == true) {
        blocks = [
          {'startsAt': startsAt, 'reason': body['reason']},
          ...blocks,
        ];
      } else {
        blocks = blocks.where((b) => b['startsAt'] != startsAt).toList();
      }
      return _ok({'startsAt': startsAt, 'blocked': body['blocked']});
    }
    return _ok(<Object>[]);
  }

  @override
  void close({bool force = false}) {}
}