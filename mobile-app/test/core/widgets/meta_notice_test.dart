import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_notice.dart';

void main() {
  for (final dark in [true, false]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets(
        'Inline feedback at 360dp, dark=$dark, scale=$scale stays above retry and fades after two seconds',
        (tester) async {
          tester.view.physicalSize = const Size(360, 792);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final anchor = NoticeAnchor();
          int taps = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? AppTheme.dark : AppTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(360, 792),
                  textScaler: TextScaler.linear(scale),
                  viewInsets: const EdgeInsets.only(bottom: 300),
                ),
                child: Scaffold(
                  body: Column(
                    children: [
                      const Spacer(),
                      anchor.slot(),
                      FilledButton(
                        onPressed: () {
                          taps++;
                        },
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final button = find.byType(FilledButton);
          final pos = tester.getCenter(button);
          anchor.show(
            'Chưa lưu được bản nháp. Hãy kiểm tra kết nối và thử lại.',
          );
          await tester.pump();
          final notice = find.byType(MetaNotice);
          expect(
            tester.getRect(notice).bottom,
            lessThanOrEqualTo(tester.getRect(button).top),
          );
          await tester.tap(button);
          expect(taps, 1);
          await tester.pump(const Duration(milliseconds: 1999));
          expect(notice, findsOneWidget);
          await tester.pump(const Duration(milliseconds: 1));
          await tester.pump(const Duration(milliseconds: 180));
          await tester.pump();
          expect(notice, findsNothing);
          expect(tester.getCenter(button), pos);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('Replacing a notice restarts timeout and disposing cancels it', (
    tester,
  ) async {
    final anchor = NoticeAnchor();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: anchor.slot())));
    anchor.show('Lỗi đầu');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    anchor.show('Đã lưu', tone: NoticeTone.success);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Lỗi đầu'), findsNothing);
    expect(find.text('Đã lưu'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Global message replaces, closes, and never follows a route', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('A'))));
    final ctx = tester.element(find.text('A'));
    MetaNotice.show(ctx, 'Một');
    MetaNotice.show(ctx, 'Hai', dismissible: true);
    await tester.pump();
    expect(find.text('Một'), findsNothing);
    expect(find.text('Hai'), findsOneWidget);
    await tester.tap(find.byTooltip('Đóng thông báo'));
    await tester.pump();
    expect(find.byType(MetaNotice), findsNothing);
    MetaNotice.show(ctx, 'Ba');
    await tester.pump();
    Navigator.of(ctx).push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('B'))),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MetaNotice, skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reduced motion removes warning at deadline', (tester) async {
    final anchor = NoticeAnchor();
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            size: Size(360, 792),
          ),
          child: Scaffold(body: anchor.slot()),
        ),
      ),
    );
    anchor.show('Chưa lưu', tone: NoticeTone.warning);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(MetaNotice), findsNothing);
  });
  testWidgets('Last row scrolls just enough to show the full notice', (
    tester,
  ) async {
    final anchor = NoticeAnchor();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: scroll,
            children: [
              const SizedBox(height: 1100),
              Column(
                children: [const Text('Gọi lại'), anchor.slot(reveal: true)],
              ),
            ],
          ),
        ),
      ),
    );
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    anchor.show('Không thể bắt đầu cuộc gọi.');
    await tester.pumpAndSettle();
    final control = tester.getRect(find.text('Gọi lại'));
    final notice = tester.getRect(find.byType(MetaNotice));
    expect(
      notice.bottom,
      lessThanOrEqualTo(tester.getBottomLeft(find.byType(ListView)).dy),
    );
    expect(notice.top, greaterThanOrEqualTo(control.bottom));
    expect(find.text('Gọi lại').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(MetaNotice), findsNothing);
  });
}
