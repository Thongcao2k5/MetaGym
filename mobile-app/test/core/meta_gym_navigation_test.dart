import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/navigation/meta_gym_navigation.dart';

void main() {
  testWidgets('reopens membership after native Navigator back', (tester) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () {
                MetaGymNavigation.pushPathOnce<void>(context, '/membership');
              },
              child: const Text('Open membership'),
            ),
          ),
        ),
        GoRoute(
          path: '/membership',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back'),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Open membership'));
      await tester.pumpAndSettle();
      expect(find.text('Back'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Open membership'), findsOneWidget);
    }
  });
}
