import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_offers_page.dart';
import 'package:meta_gym_app/features/membership/data/loyalty_service.dart';
import 'package:meta_gym_app/features/membership/domain/loyalty_models.dart';
import 'package:meta_gym_app/features/membership/presentation/loyalty_controller.dart';
import 'package:provider/provider.dart';

enum _QuoteMode { valid, http503, http404, malformed, missingPlan }

class _FakeLoyaltyService implements LoyaltyService {
  @override
  Future<LoyaltySummary> getSummary() async => LoyaltySummary(
    availablePoints: 1000,
    tierPoints: 6000,
    tier: 'DIAMOND',
    tierName: 'Kim Cương',
    tierLabel: 'Hạng Kim Cương',
    nextTier: null,
    nextTierName: null,
    nextTierLabel: null,
    nextTierMinPoints: null,
    remainingToNextTier: 0,
    progressFraction: 1.0,
    coachDiscountPercent: 10,
    pointsMultiplier: 2.0,
    inBodyLabel: 'Không giới hạn',
    perks: LoyaltyTierSpec.defaults[3].perks,
    unusedRedemptionsCount: 0,
    tiers: LoyaltyTierSpec.defaults,
  );

  @override
  Future<List<LoyaltyRedemption>> getMyRedemptions({
    String status = 'ALL',
  }) async => const [];

  @override
  Future<List<LoyaltyReward>> getRewards({String category = 'ALL'}) async =>
      const [];

  @override
  Future<LoyaltyRedeemResult> redeemReward({
    required String rewardId,
    required String idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<LoyaltyRedemption> markRedemptionUsed(String redemptionId) =>
      throw UnimplementedError();

  @override
  Future<List<LoyaltyPointTransaction>> getTransactions({
    String type = 'ALL',
  }) async => const [];
}

class _PricingSyncAdapter implements HttpClientAdapter {
  _PricingSyncAdapter({
    this.eligible = true,
    this.quoteMode = _QuoteMode.valid,
  });

  final bool eligible;
  _QuoteMode quoteMode;
  int holdPostCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/coach-payment-holds/quote') {
      if (quoteMode == _QuoteMode.http503) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {'code': 'UNAVAILABLE', 'message': 'Quote tam gian doan'},
          }),
          503,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      if (quoteMode == _QuoteMode.http404) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': {'code': 'NOT_FOUND', 'message': 'Quote khong ton tai'},
          }),
          404,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      if (quoteMode == _QuoteMode.malformed) {
        return ResponseBody.fromString(
          jsonEncode({'data': {'bad': true}}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
    }
    if (options.method == 'POST' && options.path == '/coach-payment-holds') {
      holdPostCount++;
    }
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
        'quotes': quoteMode == _QuoteMode.missingPlan
            ? const <Object>[]
            : [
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

  testWidgets(
    'RR2: quote HTTP 503 never synthesizes Gym or Loyalty discount, blocks checkout, and recovers cleanly on retry',
    (tester) async {
      final adapter = _PricingSyncAdapter(
        eligible: true,
        quoteMode: _QuoteMode.http503,
      );
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
      );
      final loyaltyCtrl = LoyaltyController(_FakeLoyaltyService());
      await loyaltyCtrl.loadAll();
      addTearDown(loyaltyCtrl.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ApiClient>.value(value: client),
            ChangeNotifierProvider<LoyaltyController>.value(value: loyaltyCtrl),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const CoachOffersPage(coachId: 'coach-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Never synthesize 3% (970.000đ) from 3-month Gym plan or 10% (900.000đ) from cached Loyalty!
      expect(find.text('970.000 ₫'), findsNothing);
      expect(find.text('900.000 ₫'), findsNothing);
      expect(find.textContaining('Đặc quyền'), findsNothing);
      expect(find.text('1.000.000 ₫'), findsWidgets);
      expect(find.byKey(const Key('offers-quote-error-card')), findsOneWidget);
      expect(find.text('Chưa xác nhận được giá từ máy chủ'), findsOneWidget);

      final blockedBtn = find.widgetWithText(
        FilledButton,
        'Chưa xác nhận được giá',
      );
      expect(blockedBtn, findsOneWidget);
      expect(tester.widget<FilledButton>(blockedBtn).onPressed, isNull);
      await tester.ensureVisible(blockedBtn);
      await tester.tap(blockedBtn, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(adapter.holdPostCount, 0);

      // Server recovers -> tapping retry loads authoritative Diamond quote and unlocks checkout
      adapter.quoteMode = _QuoteMode.valid;
      final retryBtn = find.text('Thử tải lại giá');
      await tester.ensureVisible(retryBtn);
      await tester.pumpAndSettle();
      await tester.tap(retryBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('offers-quote-error-card')), findsNothing);
      expect(find.text('Đặc quyền Hạng Kim Cương đang áp dụng'), findsOneWidget);
      expect(find.text('900.000 ₫'), findsWidgets);

      final payBtn = find.widgetWithText(FilledButton, 'Thanh toán');
      await tester.ensureVisible(payBtn);
      await tester.pumpAndSettle();
      await tester.tap(payBtn);
      await tester.pumpAndSettle();
      expect(adapter.holdPostCount, 1);
      expect(find.text('Gói Cơ Bản · 900.000 ₫'), findsOneWidget);
    },
  );

  testWidgets(
    'RR2: quote HTTP 404, malformed JSON, and missing plan quote all block unquoted checkout cleanly',
    (tester) async {
      for (final mode in const [
        _QuoteMode.http404,
        _QuoteMode.malformed,
        _QuoteMode.missingPlan,
      ]) {
        final adapter = _PricingSyncAdapter(eligible: true, quoteMode: mode);
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        await tester.pumpWidget(
          Provider<ApiClient>.value(
            value: client,
            child: MaterialApp(
              theme: AppTheme.dark,
              home: CoachOffersPage(key: UniqueKey(), coachId: 'coach-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('970.000 ₫'), findsNothing, reason: 'mode=$mode');
        expect(find.text('900.000 ₫'), findsNothing, reason: 'mode=$mode');
        expect(
          find.byKey(const Key('offers-quote-error-card')),
          findsOneWidget,
          reason: 'mode=$mode',
        );
        final blockedBtn = find.widgetWithText(
          FilledButton,
          'Chưa xác nhận được giá',
        );
        expect(blockedBtn, findsOneWidget, reason: 'mode=$mode');
        expect(
          tester.widget<FilledButton>(blockedBtn).onPressed,
          isNull,
          reason: 'mode=$mode',
        );
        expect(adapter.holdPostCount, 0, reason: 'mode=$mode');
      }
    },
  );
}
