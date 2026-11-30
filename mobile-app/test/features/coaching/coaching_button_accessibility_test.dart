import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';

void main() {
  for (final theme in [MetaGymTheme.dark, MetaGymTheme.light]) {
    testWidgets(
      'Coach primary action has 4.5:1 text contrast and 48dp target in ${theme.brightness}',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: CoachingPrimaryButton(
                label: 'Lưu lịch làm việc tuần',
                onPressed: () {},
              ),
            ),
          ),
        );
        final finder = find.byType(FilledButton);
        final button = tester.widget<FilledButton>(finder);
        final background = button.style!.backgroundColor!.resolve({})!;
        final foreground = button.style!.foregroundColor!.resolve({})!;
        final luminances = [
          background.computeLuminance(),
          foreground.computeLuminance(),
        ]..sort();
        expect(
          (luminances[1] + 0.05) / (luminances[0] + 0.05),
          greaterThanOrEqualTo(4.5),
        );
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
      },
    );
  }
}
