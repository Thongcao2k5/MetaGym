import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/ai/domain/ai_conversation.dart';
import 'package:meta_gym_app/features/ai/domain/ai_message.dart';
import 'package:meta_gym_app/features/ai/domain/ai_source_uri.dart';
import 'package:meta_gym_app/features/ai/presentation/ai_messages_page.dart';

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
