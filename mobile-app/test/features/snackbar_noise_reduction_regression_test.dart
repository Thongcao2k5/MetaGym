import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/member/presentation/member_explore_articles.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/data/payment_history_service.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_checkout_page.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/payment_detail_page.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/coach_account_info_page.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/personal_info_page.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_shared_widgets.dart';
import 'package:provider/provider.dart';

final _sampleAvatarBytes = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  ),
);

Widget _wrapViewport(
  Widget child, {
  required ThemeData theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: true,
      ),
      child: inner!,
    ),
    home: child,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');

  group('Round 10A · 2.07 Article bookmark (no SnackBar)', () {
    for (final (themeName, theme) in [
      ('dark', MetaGymTheme.dark),
      ('light', MetaGymTheme.light),
    ]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
          'toggles icon and semantics without SnackBar ($themeName ${(scale * 100).round()}%)',
          (tester) async {
            tester.view.physicalSize = const Size(360, 792);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            const article = NewsArticle(
              id: 'art-1',
              categoryId: 'cat-1',
              categoryName: 'Tập luyện',
              title: 'Kỹ thuật hít thở khi Squat nặng',
              slug: 'ky-thuat-hit-tho-squat',
              content: 'Nội dung hướng dẫn bài bản.',
            );

            await tester.pumpWidget(
              _wrapViewport(
                const MemberExploreArticleDetailPage(article: article),
                theme: theme,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            final sem = tester.ensureSemantics();
            try {
              final bookmarkBtn = find.byKey(const Key('article-bookmark-btn'));
              expect(
                tester.widget<MetaGymCircleIconButton>(bookmarkBtn).isActive,
                isFalse,
              );
              expect(
                tester.getSemantics(bookmarkBtn).label,
                contains('Lưu bài viết'),
              );

              await tester.tap(bookmarkBtn);
              await tester.pumpAndSettle();

              expect(find.byType(SnackBar), findsNothing);
              expect(find.byType(MetaNotice), findsNothing);
              expect(
                tester.widget<MetaGymCircleIconButton>(bookmarkBtn).isActive,
                isTrue,
              );
              expect(
                tester.getSemantics(bookmarkBtn).label,
                contains('Đã lưu bài viết'),
              );

              // Rapid toggle off
              await tester.pump(const Duration(milliseconds: 350));
              await tester.tap(bookmarkBtn);
              await tester.pumpAndSettle();

              expect(find.byType(SnackBar), findsNothing);
              expect(find.byType(MetaNotice), findsNothing);
              expect(
                tester.widget<MetaGymCircleIconButton>(bookmarkBtn).isActive,
                isFalse,
              );
              expect(tester.takeException(), isNull);
            } finally {
              sem.dispose();
            }
          },
        );
      }
    }
  });

  group('Round 10A · Form avatar removal (Member & Coach)', () {
    testWidgets(
      'PersonalInfoDetailPage shows unsaved state + undo and zero toast on remove',
      (tester) async {
        tester.view.physicalSize = const Size(360, 792);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final toasts = <String>[];
        var savedCalls = 0;

        await tester.pumpWidget(
          _wrapViewport(
            PersonalInfoDetailPage(
              fullName: 'Nguyễn Minh Quân',
              phone: '0909123456',
              dateOfBirth: '1999-05-14',
              gender: 'MALE',
              role: UserRole.member,
              initials: 'MQ',
              avatarBytes: _sampleAvatarBytes,
              allowedPhotos: const [],
              accessMode: PhotoAccessMode.full,
              onSave: (_, _, _, _) async {
                savedCalls++;
                return true;
              },
              onRequestPermission: () async => PhotoAccessMode.full,
              onLoadNativePhotos: () async => const [],
              onShowToast: (msg, {isError = false}) => toasts.add(msg),
            ),
            theme: MetaGymTheme.dark,
            // Picker sheet in untouched profile_shared_widgets.dart:663 overflows
            // vertically at 360x792 @ 130%; keep avatar-sheet interaction at 1.0x.
            textScale: 1.0,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tải ảnh từ điện thoại'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Xóa ảnh đại diện hiện tại'));
        await tester.pumpAndSettle();

        expect(toasts, isEmpty);
        expect(savedCalls, 0);
        expect(
          find.byKey(const Key('personal-info-avatar-unsaved-note')),
          findsOneWidget,
        );
        expect(find.text('Ảnh mặc định · Chưa lưu thay đổi'), findsOneWidget);
        expect(find.text('MQ'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('personal-info-avatar-undo-btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('personal-info-avatar-unsaved-note')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(ClipOval),
            matching: find.byType(Image),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CoachAccountInfoPage shows unsaved state on avatar remove and inline email copy',
      (tester) async {
        tester.view.physicalSize = const Size(360, 792);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final toasts = <String>[];
        final copiedTexts = <String>[];
        var failClipboard = false;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                if (failClipboard) {
                  throw PlatformException(code: 'CLIPBOARD_FAIL');
                }
                final args = Map<String, dynamic>.from(call.arguments as Map);
                copiedTexts.add(args['text'] as String? ?? '');
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        await tester.pumpWidget(
          _wrapViewport(
            CoachAccountInfoPage(
              fullName: 'Lê Hoàng Nam',
              email: 'coach.nam@metagym.vn',
              phone: '0909111222',
              status: 'ACTIVE',
              initials: 'LN',
              avatarBytes: _sampleAvatarBytes,
              allowedPhotos: const [],
              accessMode: PhotoAccessMode.full,
              onSave: (_, _, _, _) async => true,
              onRequestPermission: () async => PhotoAccessMode.full,
              onLoadNativePhotos: () async => const [],
              onShowToast: (msg, {isError = false}) => toasts.add(msg),
            ),
            theme: MetaGymTheme.dark,
            // Picker sheet in untouched profile_shared_widgets.dart:663 overflows
            // vertically at 360x792 @ 130%; test sheet removal at 1.0x here.
            textScale: 1.0,
          ),
        );
        await tester.pumpAndSettle();

        // Remove avatar inside form -> unsaved state, no toast
        await tester.tap(find.byKey(const Key('coach-account-avatar-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Xóa ảnh đại diện hiện tại'));
        await tester.pumpAndSettle();

        expect(toasts, isEmpty);
        expect(
          find.byKey(const Key('coach-account-avatar-unsaved-note')),
          findsOneWidget,
        );
        expect(find.text('Ảnh mặc định · Chưa lưu thay đổi'), findsOneWidget);

        // Re-mount at 130% text scale for inline email copy overflow check.
        await tester.pumpWidget(
          _wrapViewport(
            CoachAccountInfoPage(
              fullName: 'Lê Hoàng Nam',
              email: 'coach.nam@metagym.vn',
              phone: '0909111222',
              status: 'ACTIVE',
              initials: 'LN',
              avatarBytes: _sampleAvatarBytes,
              allowedPhotos: const [],
              accessMode: PhotoAccessMode.full,
              onSave: (_, _, _, _) async => true,
              onRequestPermission: () async => PhotoAccessMode.full,
              onLoadNativePhotos: () async => const [],
              onShowToast: (msg, {isError = false}) => toasts.add(msg),
            ),
            theme: MetaGymTheme.dark,
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();

        // Clipboard failure -> must NOT show "Đã chép"
        failClipboard = true;
        final copyBtn = find.byKey(const Key('coach-account-copy-email-btn'));
        await tester.ensureVisible(copyBtn);
        await tester.pumpAndSettle();
        await tester.tap(copyBtn);
        await tester.pumpAndSettle();
        expect(find.text('Đã chép'), findsNothing);
        expect(toasts, isEmpty);

        // Clipboard success -> shows inline "Đã chép", no toast, resets after 2s
        failClipboard = false;
        await tester.tap(copyBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(copiedTexts, ['coach.nam@metagym.vn']);
        expect(find.text('Đã chép'), findsOneWidget);
        expect(toasts, isEmpty);

        // Rapid second tap resets timer cleanly without error
        await tester.tap(copyBtn);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Đã chép'), findsOneWidget);

        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Đã chép'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Round 10A · 1.25 PaymentDetailPage inline copy & overflow check', () {
    for (final (themeName, theme) in [
      ('dark', MetaGymTheme.dark),
      ('light', MetaGymTheme.light),
    ]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
          'copies transaction code inline with zero SnackBar and zero overflow ($themeName ${(scale * 100).round()}%)',
          (tester) async {
            tester.view.physicalSize = const Size(360, 792);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final copiedTexts = <String>[];
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, (
                  call,
                ) async {
                  if (call.method == 'Clipboard.setData') {
                    final args = Map<String, dynamic>.from(
                      call.arguments as Map,
                    );
                    copiedTexts.add(args['text'] as String? ?? '');
                  }
                  return null;
                });
            addTearDown(() {
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                  .setMockMethodCallHandler(SystemChannels.platform, null);
            });

            await tester.pumpWidget(
              _wrapViewport(
                PaymentDetailPage(
                  paymentId: 'pay-125',
                  service: _FakePaymentHistoryService(),
                ),
                theme: theme,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            final btn = find.byKey(const Key('payment-detail-copy-code-btn'));
            await tester.scrollUntilVisible(
              btn,
              150,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.ensureVisible(btn);
            await tester.pumpAndSettle();
            await tester.tap(btn);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));

            expect(copiedTexts, ['MG-PAY-2026-000125']);
            expect(find.byType(SnackBar), findsNothing);
            expect(find.byType(MetaNotice), findsNothing);
            expect(find.text('Đã chép'), findsOneWidget);
            expect(find.byIcon(Icons.check_rounded), findsOneWidget);

            // Dispose before 2s timer completes must be safe
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(seconds: 3));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group(
    'Round 10A · 2.02 & 2.01 MembershipCheckoutPage inline copy & bank launch',
    () {
      testWidgets(
        '2.02 shows inline Đã chép only on tapped button and 2.01 hides success SnackBar but keeps failure guidance',
        (tester) async {
          tester.view.physicalSize = const Size(360, 792);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final copiedTexts = <String>[];
          var nextLaunchSuccess = true;
          var nextLaunchThrows = false;

          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (call) async {
                if (call.method == 'Clipboard.setData') {
                  final args = Map<String, dynamic>.from(call.arguments as Map);
                  copiedTexts.add(args['text'] as String? ?? '');
                }
                return null;
              });
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(urlLauncherChannel, (call) async {
                if (call.method == 'launch' || call.method == 'launchUrl') {
                  if (nextLaunchThrows) {
                    throw PlatformException(code: 'NO_APP');
                  }
                  return nextLaunchSuccess;
                }
                return true;
              });
          addTearDown(() {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null);
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(urlLauncherChannel, null);
          });

          final controller = MembershipController(_FakeMembershipService())
            ..pendingPayment = const Payment(
              id: 'pay-vietqr-1',
              status: 'PENDING',
              method: 'VIETQR',
              planName: 'Gói 3 Tháng',
              amount: 1590000,
              transactionCode: 'MG-VQR-999',
              qrPayload: '00020101021238570010A000000727',
              bankTransfer: VietQrTransferInfo(
                bankBin: '970436',
                bankCode: 'VCB',
                bankName: 'Vietcombank',
                accountNumber: '1023456789',
                accountName: 'META GYM FITNESS',
                transferContent: 'METAGYM MGVQR999',
              ),
            );
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            ChangeNotifierProvider<MembershipController>.value(
              value: controller,
              child: _wrapViewport(
                const MembershipCheckoutPage(),
                theme: MetaGymTheme.dark,
                textScale: 1.3,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 2.02 inline copy on bank account button
          final accountCopyBtn = find.byKey(const Key('copy-bank-account-btn'));
          await tester.scrollUntilVisible(
            accountCopyBtn,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(accountCopyBtn);
          await tester.pumpAndSettle();
          await tester.tap(accountCopyBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          expect(copiedTexts.last, '1023456789');
          expect(find.byType(SnackBar), findsNothing);
          expect(find.byType(MetaNotice), findsNothing);
          expect(find.text('Đã chép'), findsOneWidget);

          await tester.pump(const Duration(seconds: 2));
          expect(find.text('Đã chép'), findsNothing);

          // 2.01 bank launch success -> zero SnackBar
          final bankFinder = find.text('Vietcombank').last;
          await tester.scrollUntilVisible(
            bankFinder,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(bankFinder);
          await tester.pumpAndSettle();
          await tester.tap(bankFinder);
          await tester.pumpAndSettle();
          expect(find.byType(SnackBar), findsNothing);
          expect(find.byType(MetaNotice), findsNothing);

          // 2.01 bank launch failure -> keeps inline guidance with content
          nextLaunchSuccess = false;
          await tester.tap(bankFinder);
          await tester.pumpAndSettle();
          expect(find.byType(MetaNotice), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(MetaNotice),
              matching: find.textContaining('METAGYM MGVQR999'),
            ),
            findsOneWidget,
          );

          // 2.01 bank launch exception -> keeps inline guidance
          nextLaunchThrows = true;
          await tester.tap(bankFinder);
          await tester.pumpAndSettle();
          expect(find.byType(MetaNotice), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(MetaNotice),
              matching: find.textContaining('METAGYM MGVQR999'),
            ),
            findsOneWidget,
          );

          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('Round 10A · 1.01 EDITING status is not mislabeled as saved', () {
    testWidgets('shows Đã chỉnh • Chưa lưu when status is EDITING', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 792);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: _EditingDraftAdapter(),
      );

      await tester.pumpWidget(
        _wrapViewport(
          CoachAiPlanResultPage(client: client, resultId: 'draft-editing-1'),
          theme: MetaGymTheme.dark,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đã chỉnh • Chưa lưu'), findsOneWidget);
      expect(find.text('Đã lưu nháp · Chưa gửi học viên'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakePaymentHistoryService implements PaymentHistoryService {
  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<Payment> getPayment(String id) async => Payment(
    id: id,
    status: 'SUCCESS',
    method: 'VIETQR',
    planName: 'Gói 3 Tháng Premium',
    amount: 1590000,
    transactionCode: 'MG-PAY-2026-000125',
    createdAt: '2026-12-01T09:30:00Z',
    confirmedAt: '2026-12-01T09:32:00Z',
  );

  @override
  Future<List<Payment>> getPayments() async => const [];
}

class _FakeMembershipService implements MembershipService {
  @override
  Future<PurchaseResult> confirmMockPayment(String paymentId) =>
      throw UnimplementedError();

  @override
  Future<Payment> createPayment({
    required String planId,
    required String idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<List<Membership>> getCurrentMemberships() async => const [];

  @override
  Future<List<Membership>> getMembershipHistory() async => const [];

  @override
  Future<List<MembershipPlan>> getPlans() async => const [];

  @override
  Future<MembershipQuote> getQuote(String planId) => throw UnimplementedError();
}

class _EditingDraftAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'data': {
          'id': 'draft-editing-1',
          'draftId': 'draft-editing-1',
          'kind': 'TRAINING',
          'status': 'EDITING',
          'revision': 2,
          'memberId': 'mem-1',
          'memberName': 'Nguyễn Văn A',
          'weekStart': '2026-12-21',
          'payload': {
            'title': 'Giáo án đang chỉnh sửa',
            'goal': 'Tăng sức mạnh',
            'days': [
              {
                'dayNumber': 1,
                'scheduledDate': '2026-12-21',
                'title': 'Ngày 1',
                'notes': '',
                'exercises': [
                  {
                    'exerciseId': 'ex-1',
                    'exerciseName': 'Squat',
                    'displayOrder': 1,
                    'sets': 4,
                    'reps': '8',
                    'restSeconds': 90,
                    'notes': '',
                  },
                ],
              },
            ],
          },
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
