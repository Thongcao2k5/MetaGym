import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_offers_page.dart';
import 'package:provider/provider.dart';

class _PricingSyncAdapter implements HttpClientAdapter {
  _PricingSyncAdapter({this.eligible = true});

  final bool eligible;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final payload = switch ((options.method, options.path)) {
      ('GET', '/coach-packages') => [
        {
          'code': 'BASIC',
          'name': 'Gói Cơ Bản',
          'sessionCount': 12,
          'durationDays': 45,
          'price': 1000000,
          'status': 'ACTIVE',
        },
      ],
      ('GET', '/coach-payment-holds/quote') => {
        'eligible': eligible,
        'tier': 'DIAMOND',
        'tierLabel': 'Hạng Kim Cương',
        'pointsMultiplier': 2.0,
        'discountPercent': eligible ? 10 : 0,
        'quotes': [
          {
            'planCode': 'BASIC',
            'planName': 'Gói Cơ Bản',
            'sessionCount': 12,
            'durationDays': 45,
            'eligible': eligible,
            'tier': 'DIAMOND',
            'tierLabel': 'Hạng Kim Cương',
            'pointsMultiplier': 2.0,
            'discountPercent': eligible ? 10 : 0,
            'originalAmount': 1000000,
            'discountAmount': eligible ? 100000 : 0,
            'amount': eligible ? 900000 : 1000000,
          },
        ],
      },
      ('GET', '/coach-payment-holds') => const <Object>[],
      ('POST', '/coach-payment-holds') => {
        'id': 'hold-diamond-1',
        'coachId': 'coach-1',
        'planCode': 'BASIC',
        'planName': 'Gói Cơ Bản',
        'sessionCount': 12,
        'durationDays': 45,
        'originalAmount': 1000000,
        'discountPercent': 10,
        'discountAmount': 100000,
        'loyaltyTier': 'DIAMOND',
        'amount': 900000,
        'status': 'HELD',
        'expiresAt': '2026-12-01T10:15:00Z',
      },
      ('GET', '/coaches/coach-1') => {
        'id': 'coach-1',
        'fullName': 'Nguyễn Văn Coach',
        'availableSlots': 4,
      },
      ('GET', '/users/me') => {
        'id': 'member-1',
        'profile': {'healthDeclarationCompletedAt': '2026-11-01T00:00:00Z'},
      },
      ('GET', '/memberships/me') => eligible
          ? [
              {
                'id': 'mem-1',
                'status': 'ACTIVE',
                'startDate': '2026-11-01',
                'endDate': '2027-02-01',
                'planName': 'Gói 3 Tháng',
              },
            ]
          : const <Object>[],
      ('GET', '/relationships/me') => null,
      ('GET', '/coach-entitlements') => const <Object>[],
      _ => throw StateError('Unexpected ${options.method} ${options.path}'),
    };
    return ResponseBody.fromString(
      jsonEncode({'data': payload}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets(
    'R2: CoachOffersPage renders server-quoted Diamond 10% (900.000đ) and holds at 900.000đ',
    (tester) async {
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: _PricingSyncAdapter(eligible: true),
      );
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: client,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const CoachOffersPage(coachId: 'coach-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đặc quyền Hạng Kim Cương đang áp dụng'), findsOneWidget);
      expect(find.text('900.000 ₫'), findsWidgets);
      expect(find.text('1.000.000 ₫'), findsWidgets);

      final payBtn = find.widgetWithText(FilledButton, 'Thanh toán');
      await tester.ensureVisible(payBtn);
      await tester.pumpAndSettle();
      await tester.tap(payBtn);
      await tester.pumpAndSettle();

      expect(find.text('Gói Cơ Bản · 900.000 ₫'), findsOneWidget);
    },
  );

  testWidgets(
    'R2: CoachOffersPage hides discount when server quote marks Member ineligible (no Gym)',
    (tester) async {
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: _PricingSyncAdapter(eligible: false),
      );
      await tester.pumpWidget(
        Provider<ApiClient>.value(
          value: client,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const CoachOffersPage(coachId: 'coach-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đặc quyền Hạng Kim Cương đang áp dụng'), findsNothing);
      expect(find.text('900.000 ₫'), findsNothing);
      expect(find.text('1.000.000 ₫'), findsWidgets);
    },
  );
}
