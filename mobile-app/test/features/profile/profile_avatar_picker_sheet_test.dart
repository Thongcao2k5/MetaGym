import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_shared_widgets.dart';

void main() {
  for (final (themeName, theme) in [
    ('dark', MetaGymTheme.dark),
    ('light', MetaGymTheme.light),
  ]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets(
        'showProfileAvatarPickerSheet fits 360x792 with safe area, scrolls cleanly, and all actions work ($themeName ${(scale * 100).round()}%)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 792);
          tester.view.devicePixelRatio = 1.0;
          tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
          addTearDown(tester.view.reset);

          final actionsToVerify = <(String, ProfileAvatarAction?)>[
            ('Chụp ảnh mới', ProfileAvatarAction.camera),
            ('Chọn từ thư viện ảnh', ProfileAvatarAction.gallery),
            ('Xóa ảnh đại diện hiện tại', ProfileAvatarAction.remove),
            ('Hủy', null),
          ];

          for (final (label, expected) in actionsToVerify) {
            ProfileAvatarAction? result = ProfileAvatarAction.camera;
            var resolved = false;
            late BuildContext hostContext;

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) {
                      hostContext = ctx;
                      return const SizedBox.expand();
                    },
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final future = showProfileAvatarPickerSheet(
              hostContext,
              accessMode: PhotoAccessMode.selectedOnly,
              hasCustomAvatar: true,
            ).then((value) {
              result = value;
              resolved = true;
            });
            await tester.pumpAndSettle();

            expect(
              tester.takeException(),
              isNull,
              reason: 'Sheet overflowed on open ($themeName $scale $label)',
            );

            final optionFinder = find.text(label);
            final scrollFinder = find.byKey(
              const Key('profile-avatar-picker-scroll'),
            );
            expect(scrollFinder, findsOneWidget);
            await tester.ensureVisible(optionFinder);
            await tester.pumpAndSettle();
            expect(
              optionFinder.hitTestable(),
              findsOneWidget,
              reason: '$label must be hit-testable ($themeName $scale)',
            );

            await tester.tap(optionFinder);
            await tester.pumpAndSettle();
            await future;

            expect(resolved, isTrue);
            expect(result, expected);
            expect(tester.takeException(), isNull);
          }
        },
      );
    }
  }
}
