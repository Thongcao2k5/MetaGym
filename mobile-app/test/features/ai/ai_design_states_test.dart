import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_conversations_page.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_nutrition_edit_page.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/ai/presentation/member_ai_suggestion_detail_page.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coach_member_detail_page.dart';
import 'package:meta_gym_app/features/training/domain/weekly_plan_models.dart';
import 'package:provider/provider.dart';

void main() {
  const viewports = <Size>[Size(375, 812), Size(812, 375)];
  final themes = <(String, ThemeData)>[
    ('dark', AppTheme.dark),
    ('light', AppTheme.light),
  ];

  Future<void> pumpResponsive(
    WidgetTester tester,
    Widget child, {
    required Size size,
    required ThemeData theme,
    EdgeInsets viewInsets = EdgeInsets.zero,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.3),
            viewInsets: viewInsets,
          ),
          child: inner!,
        ),
        home: child,
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('AI-03 History Drawer & Chat States (Dark/Light, 375px & Landscape 1.3x)', () {
    testWidgets('drawer renders empty, flat history, search miss, and error recovery', (
      tester,
    ) async {
      String isoForDaysAgo(int days) =>
          DateTime.now().toUtc().subtract(Duration(days: days)).toIso8601String();

      for (final size in viewports) {
        for (final (themeName, theme) in themes) {
          final emptyService = _DesignAiService();
          await pumpResponsive(
            tester,
            KeyedSubtree(
              key: ValueKey('empty-$size-$themeName'),
              child: AiConversationsPage(service: emptyService, coachMode: true),
            ),
            size: size,
            theme: theme,
          );
          await tester.tap(find.byKey(const Key('ai-open-history')));
          await tester.pumpAndSettle();
          expect(find.text('Bạn chưa có hội thoại AI nào.'), findsOneWidget);
          expect(tester.takeException(), isNull);

          final errorThenData = _DesignAiService(
            failFirstLoad: true,
            conversations: [
              AiConversation(
                id: 'c-1',
                title: 'Giáo án Minh Anh',
                createdAt: isoForDaysAgo(0),
                updatedAt: isoForDaysAgo(0),
              ),
              AiConversation(
                id: 'c-2',
                title: 'Thực đơn giảm mỡ',
                createdAt: isoForDaysAgo(1),
                updatedAt: isoForDaysAgo(1),
              ),
              AiConversation(
                id: 'c-3',
                title: 'Tư vấn phục hồi vai',
                createdAt: isoForDaysAgo(5),
                updatedAt: isoForDaysAgo(5),
              ),
            ],
          );
          await pumpResponsive(
            tester,
            KeyedSubtree(
              key: ValueKey('data-$size-$themeName'),
              child: AiConversationsPage(service: errorThenData, coachMode: true),
            ),
            size: size,
            theme: theme,
          );
          await tester.tap(find.byKey(const Key('ai-open-history')));
          await tester.pumpAndSettle();
          expect(find.text('Không tải được lịch sử.'), findsOneWidget);
          await tester.tap(find.text('Thử lại'));
          await tester.pumpAndSettle();
          expect(find.text('HÔM NAY'), findsNothing);
          expect(find.byKey(const ValueKey('ai-history-c-1')), findsOneWidget);
          expect(find.text('HÔM QUA'), findsNothing);
          final drawerListView = find.descendant(
            of: find.byKey(const Key('ai-history-drawer')),
            matching: find.byType(ListView),
          );
          final drawerScrollable = find.descendant(
            of: drawerListView,
            matching: find.byType(Scrollable),
          );
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('ai-history-c-3')),
            120,
            scrollable: drawerScrollable,
          );
          await tester.pumpAndSettle();
          expect(find.text('TRƯỚC ĐÓ'), findsNothing);
          expect(find.byKey(const ValueKey('ai-history-c-3')), findsOneWidget);

          await tester.enterText(
            find.byKey(const Key('ai-history-search')),
            'khong-ton-tai',
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          expect(find.text('Không tìm thấy hội thoại.'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets(
      'Coach chat renders thinking indicator, SELECT_KIND, SELECT_STUDENT empty & search, SELECT_WEEK, AWAIT_INFORMATION, and PLAN_RESULTS without overflow',
      (tester) async {
        final students = List<Map<String, dynamic>>.generate(
          7,
          (i) => {
            'memberId': 'm-${i + 1}',
            'memberName': 'Học viên 0${i + 1}',
          },
        );
        final coachMessages = <AiMessage>[
          const AiMessage(
            id: 'u-1',
            role: 'USER',
            content: 'Tạo giáo án cho học viên mới',
            status: 'COMPLETED',
            createdAt: '2026-12-12T05:00:00Z',
          ),
          const AiMessage(
            id: 'a-kind',
            role: 'ASSISTANT',
            content: 'Bạn muốn tạo giáo án nào?',
            status: 'COMPLETED',
            createdAt: '2026-12-12T05:00:10Z',
            coachAction: {'type': 'SELECT_KIND'},
          ),
          const AiMessage(
            id: 'a-empty-student',
            role: 'ASSISTANT',
            content: 'Chưa có học viên nào.',
            status: 'COMPLETED',
            createdAt: '2026-12-12T05:00:20Z',
            coachAction: {'type': 'SELECT_STUDENT', 'members': []},
          ),
          const AiMessage(
            id: 'a-week',
            role: 'ASSISTANT',
            content: 'Chọn tuần áp dụng cho Minh Anh:',
            status: 'COMPLETED',
            createdAt: '2026-12-12T05:00:25Z',
            coachAction: {
              'type': 'SELECT_WEEK',
              'memberName': 'Minh Anh',
              'weekOptions': [
                {'weekStart': '2026-12-14', 'label': 'Tuần này (14/12 – 20/12)'},
                {'weekStart': '2026-12-21', 'label': 'Tuần sau (21/12 – 27/12)'},
              ],
            },
          ),
          const AiMessage(
            id: 'a-clarify',
            role: 'ASSISTANT',
            content: 'Mỗi buổi tập kéo dài bao nhiêu phút?',
            status: 'COMPLETED',
            createdAt: '2026-12-12T05:00:30Z',
            coachAction: {
              'type': 'AWAIT_INFORMATION',
              'memberName': 'Minh Anh',
            },
          ),
          const AiMessage(
            id: 'a-results',
            role: 'ASSISTANT',
            content: 'Đã tạo xong hai giáo án riêng.',
            status: 'COMPLETED',
            createdAt: '2026-12-12T05:00:40Z',
            coachAction: {
              'type': 'PLAN_RESULTS',
              'memberName': 'Minh Anh',
              'weekStart': '2026-12-14',
              'results': [
                {
                  'id': 'training-1',
                  'kind': 'TRAINING',
                  'title': 'Giáo án tăng cơ 4 buổi',
                  'status': 'OPEN',
                  'weekStart': '2026-12-14',
                },
                {
                  'id': 'nutrition-1',
                  'kind': 'NUTRITION',
                  'title': 'Thực đơn 2.200 kcal',
                  'status': 'PUBLISHED',
                  'weekStart': '2026-12-14',
                },
              ],
            },
          ),
        ];

        for (final size in viewports) {
          for (final (themeName, theme) in themes) {
            final service = _DesignAiService(presetMessages: coachMessages);
            await pumpResponsive(
              tester,
              KeyedSubtree(
                key: ValueKey('coach-states-$size-$themeName'),
                child: AiMessagesPage(
                  service: service,
                  coachMode: true,
                  conversation: const AiConversation(
                    id: 'conv-1',
                    title: 'Giáo án Minh Anh',
                    createdAt: '2026-12-12T05:00:00Z',
                    updatedAt: '2026-12-12T05:00:40Z',
                  ),
                ),
              ),
              size: size,
              theme: theme,
            );
            final chatListView = find.descendant(
              of: find.byType(AiMessagesView),
              matching: find.byType(ListView),
            );
            final chatScrollable = find.descendant(
              of: chatListView,
              matching: find.byType(Scrollable),
            );
            await tester.scrollUntilVisible(
              find.byKey(const ValueKey('coach-ai-result-training-1')),
              180,
              scrollable: chatScrollable,
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('coach-ai-result-training-1')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('coach-ai-result-nutrition-1')),
              findsOneWidget,
            );
            await tester.scrollUntilVisible(
              find.byKey(const Key('coach-ai-select-week-card')),
              -180,
              scrollable: chatScrollable,
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(const Key('coach-ai-select-week-card')),
              findsOneWidget,
            );
            await tester.scrollUntilVisible(
              find.text('Chưa có học viên đang hoạt động'),
              -180,
              scrollable: chatScrollable,
            );
            await tester.pumpAndSettle();
            expect(find.text('Chưa có học viên đang hoạt động'), findsOneWidget);
            await tester.scrollUntilVisible(
              find.text('CHỌN LOẠI GIÁO ÁN'),
              -180,
              scrollable: chatScrollable,
            );
            await tester.pumpAndSettle();
            expect(find.text('CHỌN LOẠI GIÁO ÁN'), findsOneWidget);
            expect(tester.takeException(), isNull);

            // Thinking indicator state at 375px & landscape 1.3x
            final pendingService = _PendingDesignAiService();
            await pumpResponsive(
              tester,
              KeyedSubtree(
                key: ValueKey('thinking-$size-$themeName'),
                child: AiMessagesPage(
                  service: pendingService,
                  coachMode: true,
                  conversation: const AiConversation(
                    id: 'conv-think',
                    title: 'Đang phân tích',
                    createdAt: '2026-12-12T05:00:00Z',
                    updatedAt: '2026-12-12T05:00:00Z',
                  ),
                ),
              ),
              size: size,
              theme: theme,
            );
            await tester.enterText(find.byType(TextField).last, 'Lập lịch 3 buổi');
            await tester.tap(find.byTooltip('Hỏi AI'));
            await tester.pump(const Duration(milliseconds: 50));
            expect(find.text('Meta Kong đang phân tích…'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        }

        // Student picker search with >5 students
        final pickerService = _DesignAiService(
          presetMessages: [
            AiMessage(
              id: 'a-pick',
              role: 'ASSISTANT',
              content: 'Chọn học viên cần lập giáo án.',
              status: 'COMPLETED',
              createdAt: '2026-12-12T05:00:00Z',
              coachAction: {'type': 'SELECT_STUDENT', 'members': students},
            ),
          ],
        );
        await pumpResponsive(
          tester,
          AiMessagesPage(
            service: pickerService,
            coachMode: true,
            conversation: const AiConversation(
              id: 'conv-pick',
              title: 'Chọn học viên',
              createdAt: '2026-12-12T05:00:00Z',
              updatedAt: '2026-12-12T05:00:00Z',
            ),
          ),
          size: const Size(375, 812),
          theme: AppTheme.dark,
        );
        expect(find.text('7 học viên'), findsOneWidget);
        final searchField = find.widgetWithText(TextField, 'Tìm tên học viên…');
        expect(searchField, findsOneWidget);
        await tester.enterText(searchField, '06');
        await tester.pumpAndSettle();
        expect(find.text('Học viên 06'), findsOneWidget);
        expect(find.text('Học viên 01'), findsNothing);
        await tester.enterText(searchField, 'Không có');
        await tester.pumpAndSettle();
        expect(find.text('Không tìm thấy học viên phù hợp.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AI-04 / AI-05 / AI-07 / AI-08 / AI-09 Result, Edit & Profile Entry States', () {
    testWidgets(
      'CoachAiPlanResultPage renders OPEN/PUBLISHED/SUPERSEDED, missing kcal, and 409 conflict reload across Dark/Light & viewports',
      (tester) async {
        for (final size in viewports) {
          for (final (themeName, theme) in themes) {
            for (final status in ['OPEN', 'PUBLISHED', 'SUPERSEDED']) {
              final adapter = _WorkspaceResultAdapter(
                status: status,
                kind: 'TRAINING',
              );
              final client = ApiClient.withAdapter(
                config: ApiConfig.fromValues(environment: 'local'),
                adapter: adapter,
              );
              await pumpResponsive(
                tester,
                KeyedSubtree(
                  key: ValueKey('tr-$status-$size-$themeName'),
                  child: CoachAiPlanResultPage(
                    client: client,
                    resultId: 'plan-1',
                  ),
                ),
                size: size,
                theme: theme,
              );
              expect(find.text('Giáo án tập luyện AI'), findsOneWidget);
              expect(
                find.byKey(const Key('coach-ai-apply-workspace')),
                findsNothing,
              );
              expect(tester.takeException(), isNull);
            }

            // Nutrition missing kcalPer100g must show honest message, never hardcoded kcal
            final missingKcalAdapter = _WorkspaceResultAdapter(
              status: 'OPEN',
              kind: 'NUTRITION',
              includeKcal: false,
            );
            final missingClient = ApiClient.withAdapter(
              config: ApiConfig.fromValues(environment: 'local'),
              adapter: missingKcalAdapter,
            );
            await pumpResponsive(
              tester,
              KeyedSubtree(
                key: ValueKey('nut-missing-$size-$themeName'),
                child: CoachAiPlanResultPage(
                  client: missingClient,
                  resultId: 'plan-1',
                ),
              ),
              size: size,
              theme: theme,
            );
            final initialErr = tester.takeException();
            expect(initialErr, isNull, reason: initialErr?.toString());
            final resultScrollable = find.descendant(
              of: find.descendant(
                of: find.byType(CoachAiPlanResultPage),
                matching: find.byType(ListView),
              ),
              matching: find.byType(Scrollable),
            );
            await tester.scrollUntilVisible(
              find.text('Chưa có dữ liệu kcal cho ngày này'),
              120,
              scrollable: resultScrollable,
            );
            await tester.pumpAndSettle();
            expect(
              find.text('Chưa có dữ liệu kcal cho ngày này'),
              findsOneWidget,
            );
            await tester.scrollUntilVisible(
              find.text('Chưa có kcal'),
              120,
              scrollable: resultScrollable,
            );
            await tester.pumpAndSettle();
            expect(find.text('Chưa có kcal'), findsOneWidget);
            final err = tester.takeException();
            expect(err, isNull, reason: err?.toString());
          }
        }

        // 409 DRAFT_CONFLICT recovery flow
        final conflictAdapter = _WorkspaceResultAdapter(
          status: 'OPEN',
          kind: 'NUTRITION',
          conflictOnNextAction: true,
        );
        final conflictClient = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: conflictAdapter,
        );
        await pumpResponsive(
          tester,
          CoachAiPlanResultPage(client: conflictClient, resultId: 'plan-1'),
          size: const Size(375, 812),
          theme: AppTheme.dark,
        );
        await tester.tap(find.byKey(const Key('coach-ai-review-send')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weekly-preview-confirm-btn')));
        await tester.pumpAndSettle();
        expect(
          find.text('Giáo án đã thay đổi. Hãy tải lại trước khi tiếp tục.'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Tải lại'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tải lại'));
        await tester.pumpAndSettle();
        expect(
          find.text('Giáo án đã thay đổi. Hãy tải lại trước khi tiếp tục.'),
          findsNothing,
        );
        expect(find.text('Chưa gửi • Chỉ Coach xem được'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CoachAiNutritionEditPage updates live kcal, adds/removes items, and keeps save above keyboard at 375px 1.3x',
      (tester) async {
        final adapter = _WorkspaceResultAdapter(
          status: 'EDITING',
          kind: 'NUTRITION',
        );
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        for (final (themeName, theme) in themes) {
          await pumpResponsive(
            tester,
            KeyedSubtree(
              key: ValueKey('nut-edit-$themeName'),
              child: CoachAiNutritionEditPage(
                client: client,
                payload: {
                  'title': 'Thực đơn tăng cơ',
                  'notes': 'Uống 2.5L nước',
                  'items': [
                    {
                      'day': 1,
                      'meal': 'BREAKFAST',
                      'foodId': 'food-1',
                      'foodName': 'Yến mạch',
                      'grams': 100,
                      'kcalPer100g': 200,
                    },
                  ],
                },
                onSave: (_) async {},
              ),
            ),
            size: const Size(375, 812),
            theme: theme,
            viewInsets: const EdgeInsets.only(bottom: 300),
          );
          expect(find.text('~200 kcal'), findsOneWidget);
          final gramsField = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.labelText == 'Khẩu phần (g)',
          );
          await tester.enterText(gramsField, '150');
          await tester.pumpAndSettle();
          expect(find.text('~300 kcal'), findsOneWidget);

          final saveBtn = find.byKey(const Key('coach-ai-nutrition-save'));
          expect(tester.getRect(saveBtn).bottom, lessThanOrEqualTo(512));

          await tester.ensureVisible(find.text('Thêm món'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Thêm món'));
          await tester.pumpAndSettle();
          expect(find.text('Món #2'), findsOneWidget);
          await tester.ensureVisible(find.text('Xóa món').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Xóa món').last);
          await tester.pumpAndSettle();
          expect(find.text('Món #2'), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'CoachMemberDetailPage renders empty and weekly open draft states cleanly across Dark/Light & viewports',
      (tester) async {
        final adapter = _MemberDetailDraftAdapter();
        final client = ApiClient.withAdapter(
          config: ApiConfig.fromValues(environment: 'local'),
          adapter: adapter,
        );
        for (final size in viewports) {
          for (final (themeName, theme) in themes) {
            adapter.nutritionDraft = null;
            await pumpResponsive(
              tester,
              Provider<ApiClient>.value(
                value: client,
                child: KeyedSubtree(
                  key: ValueKey('member-detail-empty-$size-$themeName'),
                  child: CoachMemberDetailPage(
                    memberId: 'member-1',
                    service: _DesignMembersService(),
                  ),
                ),
              ),
              size: size,
              theme: theme,
            );
            expect(find.text('Chưa có'), findsWidgets);
            expect(tester.takeException(), isNull);

            adapter.nutritionDraft = {
              'id': 'draft-nut-1',
              'memberId': 'member-1',
              'kind': 'NUTRITION',
              'weekStart': WeeklyPlanDates.resolveCurrentWeekStart(),
              'weekEnd': WeeklyPlanDates.weekEndFor(
                WeeklyPlanDates.resolveCurrentWeekStart(),
              ),
              'source': 'AI',
              'status': 'OPEN',
              'title': 'Thực đơn tuần 1 chưa gửi',
              'payload': {
                'title': 'Thực đơn tuần 1 chưa gửi',
                'notes': 'Uống nước đủ',
                'items': [
                  {
                    'day': 1,
                    'meal': 'BREAKFAST',
                    'foodId': 'food-1',
                    'foodName': 'Yến mạch',
                    'grams': 100,
                    'kcalPer100g': 200,
                  },
                ],
              },
              'revision': 1,
              'updatedAt': '2026-12-12T06:30:00Z',
            };
            await pumpResponsive(
              tester,
              Provider<ApiClient>.value(
                value: client,
                child: KeyedSubtree(
                  key: ValueKey('member-detail-draft-$size-$themeName'),
                  child: CoachMemberDetailPage(
                    memberId: 'member-1',
                    service: _DesignMembersService(),
                  ),
                ),
              ),
              size: size,
              theme: theme,
            );
            expect(find.text('Bản nháp'), findsWidgets);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets(
      'MetaGymAiLaunchRoute omits header X, opens Drawer via button, and supports left-edge swipe back on Android and iOS',
      (tester) async {
        for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
          final service = _DesignAiService();
          await pumpResponsive(
            tester,
            KeyedSubtree(
              key: ValueKey('stack-$platform'),
              child: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MetaGymAiLaunchRoute<void>(
                            builder: (_) => AiConversationsPage(
                              service: service,
                              coachMode: true,
                            ),
                          ),
                        );
                      },
                      child: const Text('Mở AI'),
                    ),
                  ),
                ),
              ),
            ),
            size: const Size(375, 812),
            theme: AppTheme.dark.copyWith(platform: platform),
          );

          await tester.tap(find.text('Mở AI'));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('ai-open-history')), findsOneWidget);
          expect(find.byTooltip('Hội thoại AI mới'), findsOneWidget);
          expect(find.byKey(const Key('ai-exit-workspace')), findsNothing);
          expect(find.text('Mở AI'), findsNothing);

          // Open Drawer via button, verify left-edge drag does not pop while Drawer is open
          await tester.tap(find.byKey(const Key('ai-open-history')));
          await tester.pumpAndSettle();
          expect(find.text('Lịch sử hội thoại'), findsOneWidget);

          await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('ai-open-history')), findsOneWidget);

          // Close Drawer, then left-edge swipe pops AI stack route back to Home
          await tester.tap(find.byTooltip('Đóng lịch sử'));
          await tester.pumpAndSettle();

          await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
          await tester.pumpAndSettle();
          expect(find.text('Mở AI'), findsOneWidget);
          expect(find.byKey(const Key('ai-open-history')), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'MemberAiSuggestionDetailPage renders workout & meal across Dark/Light & viewports at 1.3x',
      (tester) async {
        const workout = AiWorkoutSuggestion(
          title: 'Buổi phục hồi lưng & core',
          notes: 'Giữ nhịp thở đều ở từng hiệp.',
          exercises: [
            AiWorkoutExercise(name: 'Dead Bug', sets: 2, reps: '12 mỗi bên'),
            AiWorkoutExercise(name: 'Bird Dog', sets: 3, reps: '10 mỗi bên'),
          ],
        );
        const meal = AiMealSuggestion(
          title: 'Thực đơn nhẹ ngày tập',
          totalCalories: 1850,
          proteinGrams: 120,
          meals: [
            AiMealItem(
              mealType: 'BREAKFAST',
              mealName: 'Yến mạch + 2 trứng luộc',
              estimatedCalories: 520,
              notes: 'Uống thêm 300ml nước ấm.',
            ),
            AiMealItem(
              mealType: 'LUNCH',
              mealName: 'Cơm gạo lứt + ức gà áp chảo',
              estimatedCalories: 680,
            ),
          ],
        );

        for (final size in viewports) {
          for (final (themeName, theme) in themes) {
            await pumpResponsive(
              tester,
              KeyedSubtree(
                key: ValueKey('member-workout-detail-$size-$themeName'),
                child: MemberAiSuggestionDetailPage(
                  workoutSuggestion: workout,
                  onSaveWorkout: (_) async => null,
                ),
              ),
              size: size,
              theme: theme,
            );
            expect(find.text('Chi tiết buổi tập AI'), findsOneWidget);
            expect(find.byKey(const Key('ai-request-edit-btn')), findsOneWidget);
            expect(
              find.byKey(const Key('ai-add-workout-to-training-btn')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);

            await pumpResponsive(
              tester,
              KeyedSubtree(
                key: ValueKey('member-meal-detail-$size-$themeName'),
                child: MemberAiSuggestionDetailPage(
                  mealSuggestion: meal,
                  onSaveMeal: (_) async => false,
                ),
              ),
              size: size,
              theme: theme,
            );
            expect(find.text('Chi tiết thực đơn AI'), findsOneWidget);
            expect(find.byKey(const Key('ai-request-edit-btn')), findsOneWidget);
            expect(
              find.byKey(const Key('ai-add-meal-to-nutrition-btn')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });
}

class _DesignAiService implements AiService, AiConversationSearchService {
  _DesignAiService({
    this.failFirstLoad = false,
    this.conversations = const [],
    this.presetMessages = const [],
  });

  final bool failFirstLoad;
  final List<AiConversation> conversations;
  final List<AiMessage> presetMessages;
  int _loads = 0;

  @override
  Future<List<AiConversation>> getConversations(int page) async =>
      searchConversations('', page);

  @override
  Future<List<AiConversation>> searchConversations(
    String query,
    int page,
  ) async {
    _loads++;
    if (failFirstLoad && _loads == 1) {
      throw const ApiException(
        kind: ApiExceptionKind.network,
        message: 'Không tải được lịch sử.',
      );
    }
    final q = query.trim().toLowerCase();
    return conversations
        .where((c) => q.isEmpty || c.title.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<AiConversation> create() async => const AiConversation(
    id: 'created-1',
    title: 'Cuộc trò chuyện mới',
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
  );

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async =>
      presetMessages;

  @override
  Future<AiConversation> rename(String id, String title) async =>
      AiConversation(
        id: id,
        title: title,
        createdAt: '2026-12-12T00:00:00Z',
        updatedAt: '2026-12-12T00:00:00Z',
      );

  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientRequestId,
  ) async => const AiAnswerResult(
    requestId: 'req-1',
    status: 'COMPLETED',
    reply: AiReply(
      id: 'rep-1',
      content: 'Đã nhận.',
      createdAt: '2026-12-12T00:00:00Z',
    ),
  );
}

class _PendingDesignAiService extends _DesignAiService {
  final Completer<AiAnswerResult> _completer = Completer<AiAnswerResult>();

  @override
  Future<AiAnswerResult> sendQuestion(
    String conversationId,
    String content,
    String clientRequestId,
  ) => _completer.future;
}

class _WorkspaceResultAdapter implements HttpClientAdapter {
  _WorkspaceResultAdapter({
    required this.status,
    required this.kind,
    this.includeKcal = true,
    this.conflictOnNextAction = false,
  });

  String status;
  final String kind;
  final bool includeKcal;
  bool conflictOnNextAction;
  int revision = 1;

  Map<String, dynamic> get _result => {
    'id': 'plan-1',
    'draftId': 'plan-1',
    'memberId': 'member-1',
    'memberName': 'Minh Anh',
    'kind': kind,
    'weekStart': '2026-12-14',
    'weekEnd': '2026-12-20',
    'status': status,
    'revision': revision,
    'supersededByDraftId': status == 'SUPERSEDED' ? 'plan-2' : null,
    'summary': 'Ưu tiên hồ sơ sức khỏe và [nguồn PubMed](https://pubmed.ncbi.nlm.nih.gov/123/).',
    'sources': [
      {'title': 'PubMed', 'url': 'https://pubmed.ncbi.nlm.nih.gov/123/'},
    ],
    'payload': kind == 'TRAINING'
        ? {
            'title': 'Giáo án tăng cơ 4 buổi',
            'goal': 'Tăng sức mạnh phần thân trên',
            'days': [
              {
                'dayNumber': 1,
                'title': 'Upper Body',
                'notes': '',
                'exercises': [
                  {
                    'exerciseId': 'ex-1',
                    'exerciseName': 'Dumbbell Bench Press',
                    'displayOrder': 1,
                    'sets': 3,
                    'reps': '10-12',
                    'restSeconds': 60,
                    'notes': '',
                  },
                ],
              },
            ],
          }
        : {
            'title': 'Thực đơn 2.200 kcal',
            'notes': 'Lưu ý dị ứng hải sản, uống đủ nước.',
            'items': [
              {
                'day': 1,
                'meal': 'BREAKFAST',
                'foodId': 'food-1',
                'foodName': 'Yến mạch',
                'grams': 100,
                if (includeKcal) 'kcalPer100g': 200,
              },
            ],
          },
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/nutrition-foods') {
      return _json(200, {
        'data': [
          {
            'id': 'food-1',
            'name': 'Yến mạch',
            'kcalPer100g': 200,
            'active': true,
          },
        ],
      });
    }
    if (options.path == '/coach/ai-plans/plan-1' && options.method == 'GET') {
      return _json(200, {'data': _result});
    }
    if (options.path == '/coach/weekly-plan-drafts/plan-1/preview' &&
        options.method == 'GET') {
      final payload = _result['payload'] as Map<String, dynamic>;
      return _json(200, {
        'data': {
          'draft': _result,
          'publishedPlan': null,
          'hasPublishedPlan': false,
          'summary': {
            'title': payload['title'],
            'itemCount': 1,
            'estimatedTotalKcal': 200,
            'sessionCount': 1,
          },
          'warnings': [],
          'hasBlockingDanger': false,
          'canPublish': true,
        },
      });
    }
    if (options.path == '/coach/weekly-plan-drafts/plan-1/publish' &&
        options.method == 'POST') {
      if (conflictOnNextAction) {
        conflictOnNextAction = false;
        status = 'OPEN';
        revision++;
        return _json(409, {
          'error': {
            'code': 'DRAFT_CONFLICT',
            'message': 'Giáo án đã thay đổi. Hãy tải lại trước khi tiếp tục.',
            'details': {},
          },
        });
      }
      revision++;
      status = 'PUBLISHED';
      return _json(200, {'data': {'published': _result, 'draft': _result}});
    }
    if (options.path.startsWith('/coach/ai-plans/plan-1/') &&
        options.method == 'POST') {
      if (conflictOnNextAction) {
        conflictOnNextAction = false;
        status = 'EDITING';
        revision++;
        return _json(409, {
          'error': {
            'code': 'REVISION_CONFLICT',
            'message': 'Giáo án đã thay đổi. Hãy tải lại trước khi tiếp tục.',
            'details': {},
          },
        });
      }
      revision++;
      return _json(200, {'data': _result});
    }
    throw StateError('Unexpected ${options.method} ${options.path}');
  }

  ResponseBody _json(int statusCode, Object body) => ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

class _DesignMembersService implements CoachMembersService {
  @override
  Future<CoachMemberDetail> getMember(String memberId) async =>
      const CoachMemberDetail(
        relationshipId: 'rel-1',
        memberId: 'member-1',
        memberFullName: 'Minh Anh',
        status: 'ACTIVE',
        email: 'minhanh@example.com',
        fitnessGoal: 'Tăng cơ giảm mỡ',
      );

  @override
  Future<List<CoachMemberSummary>> getMembers() async => const [];

  @override
  Future<List<CoachTerminationRequest>> getTerminationRequests() async =>
      const [];

  @override
  Future<void> requestTermination(String relationshipId, String reason) async {}

  @override
  Future<CoachTerminationRequest> respondTermination(
    String requestId, {
    required String decision,
    String? reason,
  }) => throw UnimplementedError();
}

class _MemberDetailDraftAdapter implements HttpClientAdapter {
  Map<String, dynamic>? nutritionDraft;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object data;
    if (options.path == '/coach/members/member-1/outcomes' ||
        options.path == '/coach/members/member-1/training-plans') {
      data = const [];
    } else if (options.path == '/coach/members/member-1/weekly-plans') {
      final kind = options.queryParameters['kind']?.toString() ?? 'TRAINING';
      final weekStart =
          options.queryParameters['weekStart']?.toString() ??
          WeeklyPlanDates.resolveCurrentWeekStart();
      data = {
        'member': {
          'memberId': 'member-1',
          'memberName': 'Minh Anh',
          'relationshipStatus': 'ACTIVE',
        },
        'kind': kind,
        'weekStart': weekStart,
        'weekEnd': WeeklyPlanDates.weekEndFor(weekStart),
        'isCurrentWeek': true,
        'isFutureWeek': false,
        'isEditable': true,
        'canCopyPreviousWeek': false,
        'published': null,
        'draft': kind == 'NUTRITION' ? nutritionDraft : null,
      };
    } else if (options.path == '/coach/meal-plans/member-1') {
      data = const {'items': []};
    } else if (options.path == '/coach/ai-plans') {
      data = const [];
    } else {
      throw StateError('Unexpected ${options.method} ${options.path}');
    }
    return ResponseBody.fromString(
      jsonEncode({'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
