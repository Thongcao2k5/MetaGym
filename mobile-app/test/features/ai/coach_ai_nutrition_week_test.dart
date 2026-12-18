import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_schedule_calendar.dart';
import 'package:meta_gym_app/features/ai/presentation/coach_ai_plan_result_page.dart';

void main() {
  Future<void> mount(WidgetTester tester, String weekStart) async {
    await tester.binding.setSurfaceSize(const Size(430, 1000));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: CoachAiNutritionContent(
              key: const Key('nutrition'),
              payload: {
                'weekStart': weekStart,
                'notes': '',
                'items': [
                  {
                    'day': 1,
                    'meal': 'BREAKFAST',
                    'foodName': 'Yến mạch',
                    'grams': 150,
                    'kcalPer100g': 210,
                  },
                ],
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'AI nutrition calendar starts in the proposal week and follows changed proposals',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await mount(tester, '2030-01-07');
      expect(
        tester
            .widget<MetaGymScheduleCalendar>(
              find.byType(MetaGymScheduleCalendar),
            )
            .selectedDate,
        DateTime(2030, 1, 7),
      );
      expect(find.text('07–13/01'), findsOneWidget);
      expect(find.text('315 kcal'), findsWidgets);
      await mount(tester, '2030-01-14');
      expect(
        tester
            .widget<MetaGymScheduleCalendar>(
              find.byType(MetaGymScheduleCalendar),
            )
            .selectedDate,
        DateTime(2030, 1, 14),
      );
      expect(find.text('14–20/01'), findsOneWidget);
    },
  );
}
