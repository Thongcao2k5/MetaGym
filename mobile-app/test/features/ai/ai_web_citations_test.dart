import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/domain/ai_source_uri.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';
import 'package:meta_gym_app/features/ai/presentation/widgets/ai_formatted_content.dart';

const conversation = AiConversation(id: 'web-chat', title: 'Tra cứu',
  createdAt: '2026-12-11T00:00:00Z', updatedAt: '2026-12-11T00:00:00Z');

void main() {
  test('source URL validation rejects executable, private and credential destinations', () {
    for (final url in ['javascript:alert(1)', 'http://example.org', 'https://127.0.0.1', 'https://[::1]',
      'https://localhost', 'https://example.local', 'https://0x7f.0.0.1', 'https://user:password@example.org', 'https://example.org:8080']) {
      expect(safeAiSourceUri(url), isNull, reason: url);
    }
    expect(safeAiSourceUri('https://pubmed.ncbi.nlm.nih.gov/123/')?.host, 'pubmed.ncbi.nlm.nih.gov');
  });

  testWidgets('saved chat citations render as clickable links and retain ordinary answer text', (tester) async {
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') opened.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark, home: AiMessagesPage(
      service: _Sources('Dữ liệu app được ưu tiên. **Kết quả [1](https://example.org/paper)**.\n[Nguồn nghiên cứu](https://example.org/paper)'),
      conversation: conversation, coachMode: false,
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dữ liệu app được ưu tiên.', findRichText: true), findsWidgets);
    final link = find.text('Nguồn nghiên cứu', findRichText: true);
    expect(link, findsOneWidget);
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(opened, ['https://example.org/paper']);
    expect(find.byType(AiMessagesPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsafe historical links remain plain text and do not launch', (tester) async {
    var launches = 0;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async { launches++; return true; });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark, home: AiMessagesPage(
      service: _Sources('[Nguồn không an toàn](https://127.0.0.1/secret)'), conversation: conversation, coachMode: false,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nguồn không an toàn', findRichText: true));
    await tester.pumpAndSettle();
    expect(launches, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('C2: AiFormattedContent separates internal app paths and blocks unverified/javascript links', (tester) async {
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') opened.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      const MaterialApp(
        theme: null,
        home: Scaffold(
          body: AiFormattedContent(
            text:
                '[Lịch tập](/member/self-training)\n'
                '[Xấu](javascript:alert(1))\n'
                '[Bịa](https://unlisted.example/1)\n'
                '[Đúng](https://pubmed.ncbi.nlm.nih.gov/222/)',
            textColor: Colors.white,
            allowedSourceUrls: {'https://pubmed.ncbi.nlm.nih.gov/222/'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lịch tập', findRichText: true), findsOneWidget);
    expect(find.textContaining('(/member/self-training)', findRichText: true), findsNothing);
    expect(find.textContaining('javascript:', findRichText: true), findsNothing);

    await tester.tap(find.text('Lịch tập', findRichText: true));
    await tester.tap(find.text('Xấu', findRichText: true));
    await tester.tap(find.text('Bịa', findRichText: true));
    expect(opened, isEmpty);

    await tester.tap(find.text('Đúng', findRichText: true));
    await tester.pumpAndSettle();
    expect(opened, ['https://pubmed.ncbi.nlm.nih.gov/222/']);
  });

  testWidgets('C3: CoachAiPlanResultPage renders single ordered clickable cited source list without duplicating summary footer across reload/rename', (tester) async {
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') opened.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    final adapter = _PlanDetailAdapter(
      planTitle: 'Giáo án nghỉ giữa hiệp đã đổi tên',
      summary:
          'Nghỉ 2-3 phút [1](https://pubmed.ncbi.nlm.nih.gov/222/) và nhắc lại [1](https://pubmed.ncbi.nlm.nih.gov/222/).\n\n'
          'Nguồn web (tra cứu 2026-12-17):\n[1. Rest Interval Review](https://pubmed.ncbi.nlm.nih.gov/222/) — 2025-04-15',
      sources: const [
        {
          'id': 'S2',
          'number': 1,
          'title': 'Rest Interval Review',
          'url': 'https://pubmed.ncbi.nlm.nih.gov/222/',
          'publishedAt': '2025-04-15',
        },
      ],
    );
    final client = ApiClient.withAdapter(
      config: ApiConfig.fromValues(environment: 'local'),
      adapter: adapter,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CoachAiPlanResultPage(client: client, resultId: 'plan-1'),
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = find.byType(Scrollable).first;
    final explainTile = find.text('Giải thích AI và nguồn tham khảo');
    await tester.scrollUntilVisible(explainTile, 250, scrollable: scrollable);
    await tester.ensureVisible(explainTile);
    await tester.pumpAndSettle();
    if (explainTile.hitTestable().evaluate().isEmpty) {
      await tester.drag(scrollable, const Offset(0, -180));
      await tester.pumpAndSettle();
    }
    expect(explainTile.hitTestable(), findsOneWidget);
    await tester.tap(explainTile);
    await tester.pumpAndSettle();
    await tester.drag(scrollable, const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-plan-cited-sources')), findsOneWidget);
    expect(find.text('Nguồn web (tra cứu 2026-12-17):'), findsNothing);
    final sourceLink = find.text('1. Rest Interval Review — 2025-04-15');
    await tester.ensureVisible(sourceLink);
    await tester.pumpAndSettle();
    if (sourceLink.hitTestable().evaluate().isEmpty) {
      await tester.drag(scrollable, const Offset(0, -180));
      await tester.pumpAndSettle();
    }
    expect(sourceLink, findsOneWidget);
    expect(sourceLink.hitTestable(), findsOneWidget);
    await tester.tap(sourceLink);
    await tester.pumpAndSettle();
    expect(opened, ['https://pubmed.ncbi.nlm.nih.gov/222/']);
  });
}

class _PlanDetailAdapter implements HttpClientAdapter {
  _PlanDetailAdapter({
    required this.planTitle,
    required this.summary,
    required this.sources,
  });

  final String planTitle;
  final String summary;
  final List<Map<String, dynamic>> sources;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'data': {
          'id': 'plan-1',
          'draftId': 'plan-1',
          'memberId': 'm-1',
          'memberName': 'Nguyễn Văn A',
          'kind': 'TRAINING',
          'weekStart': '2026-12-14',
          'weekEnd': '2026-12-20',
          'source': 'AI',
          'status': 'OPEN',
          'title': planTitle,
          'revision': 2,
          'summary': summary,
          'sources': sources,
          'healthWarnings': const [],
          'payload': {
            'title': planTitle,
            'goal': 'Tăng sức mạnh',
            'days': [
              {
                'dayNumber': 1,
                'title': 'Ngày 1',
                'exercises': [
                  {'exerciseId': 'ex-1', 'exerciseName': 'Squat', 'sets': 3, 'reps': '8'}
                ],
              }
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
}

class _Sources implements AiService {
  _Sources(this.content);
  final String content;
  @override
  Future<List<AiMessage>> getMessages(String conversationId, int page) async => [AiMessage(
    id: 'cited-reply', role: 'ASSISTANT', content: content, status: 'COMPLETED', createdAt: '2026-12-11T00:00:00Z')];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
