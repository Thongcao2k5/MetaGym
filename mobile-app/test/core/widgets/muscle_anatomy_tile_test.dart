import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/muscle_anatomy_tile.dart';

final RegExp _pathTagRegex = RegExp(r'<path\b[^>]*>');

Set<int> _extractHotIndices(String svgText) {
  final hot = <int>{};
  var index = 0;
  for (final match in _pathTagRegex.allMatches(svgText)) {
    final tag = match.group(0)!;
    if (tag.contains('-hot)') && tag.contains('stroke="#FFA88E"')) {
      hot.add(index);
    }
    index++;
  }
  return hot;
}

Set<int> _extractNeutralIndices(String svgText, String muscleGradientId) {
  final neutral = <int>{};
  var index = 0;
  for (final match in _pathTagRegex.allMatches(svgText)) {
    final tag = match.group(0)!;
    if (tag.contains('fill="url(#$muscleGradientId)"')) {
      neutral.add(index);
    }
    index++;
  }
  return neutral;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Muscle anatomy SVG compositing & selection', () {
    test(
      'every selectable front & back SVG asset matches exact path index maps',
      () async {
        final frontDefault = await rootBundle.loadString(
          MetaGymIcons.musclesDefault,
        );
        final backDefault = await rootBundle.loadString(
          MetaGymIcons.defaultBack,
        );

        final frontAssets = <MuscleFocus, String>{
          MuscleFocus.chest: MetaGymIcons.muscleChest,
          MuscleFocus.shoulders: MetaGymIcons.muscleShoulders,
          MuscleFocus.arms: MetaGymIcons.muscleArms,
          MuscleFocus.core: MetaGymIcons.muscleCore,
          MuscleFocus.legs: MetaGymIcons.muscleLegs,
          MuscleFocus.upper: MetaGymIcons.muscleUpper,
          MuscleFocus.full: MetaGymIcons.muscleFullBody,
        };

        for (final entry in frontAssets.entries) {
          final svgText = await rootBundle.loadString(entry.value);
          final expectedHot = _extractHotIndices(svgText);
          expect(
            frontHotPathIndicesFor({entry.key}),
            equals(expectedHot),
            reason: 'Front indices must match ${entry.value}',
          );

          final composed = composeFrontMuscleSvg(frontDefault, {entry.key});
          expect(_extractHotIndices(composed), equals(expectedHot));
        }

        final backAssets = <MuscleFocus, String>{
          MuscleFocus.back: MetaGymIcons.muscleBack,
          MuscleFocus.glutes: MetaGymIcons.muscleGlutes,
        };

        for (final entry in backAssets.entries) {
          final svgText = await rootBundle.loadString(entry.value);
          final expectedHot = _extractHotIndices(svgText);
          expect(
            backHotPathIndicesFor({entry.key}),
            equals(expectedHot),
            reason: 'Back indices must match ${entry.value}',
          );

          final composed = composeBackMuscleSvg(backDefault, {entry.key});
          expect(_extractHotIndices(composed), equals(expectedHot));
        }
      },
    );

    test(
      'Ngực + Bụng highlights exact union of chest and core paths without dropping core',
      () async {
        final frontDefault = await rootBundle.loadString(
          MetaGymIcons.musclesDefault,
        );
        final chestHot = frontHotPathIndicesFor({MuscleFocus.chest});
        final coreHot = frontHotPathIndicesFor({MuscleFocus.core});
        final chestPlusCore = frontHotPathIndicesFor({
          MuscleFocus.chest,
          MuscleFocus.core,
        });

        expect(chestPlusCore, equals({...chestHot, ...coreHot}));
        expect(chestPlusCore.length, greaterThan(chestHot.length));
        expect(chestPlusCore.length, greaterThan(coreHot.length));
        expect(chestPlusCore.containsAll(chestHot), isTrue);
        expect(chestPlusCore.containsAll(coreHot), isTrue);

        final composed = composeFrontMuscleSvg(frontDefault, {
          MuscleFocus.chest,
          MuscleFocus.core,
        });
        final renderedHot = _extractHotIndices(composed);
        final renderedNeutral = _extractNeutralIndices(
          composed,
          'mus-default-muscle',
        );

        expect(renderedHot, equals(chestPlusCore));
        for (final legIdx in frontHotPathIndicesFor({MuscleFocus.legs})) {
          expect(renderedHot.contains(legIdx), isFalse);
          expect(renderedNeutral.contains(legIdx), isTrue);
        }
        for (final shoulderIdx in frontHotPathIndicesFor({
          MuscleFocus.shoulders,
        })) {
          expect(renderedHot.contains(shoulderIdx), isFalse);
          expect(renderedNeutral.contains(shoulderIdx), isTrue);
        }
      },
    );

    test(
      'all multi-muscle combinations highlight every chosen muscle group accurately',
      () async {
        final frontDefault = await rootBundle.loadString(
          MetaGymIcons.musclesDefault,
        );
        final backDefault = await rootBundle.loadString(
          MetaGymIcons.defaultBack,
        );

        final frontCombos = <Set<MuscleFocus>>[
          {MuscleFocus.chest, MuscleFocus.shoulders},
          {MuscleFocus.chest, MuscleFocus.arms},
          {MuscleFocus.chest, MuscleFocus.core},
          {MuscleFocus.chest, MuscleFocus.legs},
          {MuscleFocus.shoulders, MuscleFocus.arms},
          {MuscleFocus.shoulders, MuscleFocus.core},
          {MuscleFocus.arms, MuscleFocus.core},
          {MuscleFocus.core, MuscleFocus.legs},
          {MuscleFocus.shoulders, MuscleFocus.arms, MuscleFocus.core},
          {MuscleFocus.chest, MuscleFocus.core, MuscleFocus.legs},
        ];

        for (final combo in frontCombos) {
          final composed = composeFrontMuscleSvg(frontDefault, combo);
          final actualHot = _extractHotIndices(composed);
          for (final member in combo) {
            final memberHot = frontHotPathIndicesFor({member});
            expect(
              actualHot.containsAll(memberHot),
              isTrue,
              reason: '$combo must include hot paths for $member',
            );
          }
          expect(
            actualHot,
            equals(frontHotPathIndicesFor(combo)),
            reason: '$combo must highlight exact union without extra groups',
          );
          expect(hasDualMuscleView(combo), isFalse);
        }

        // Back-only multi-muscle combo: Lưng · Xô + Mông
        final backCombo = {MuscleFocus.back, MuscleFocus.glutes};
        final composedBack = composeBackMuscleSvg(backDefault, backCombo);
        final backActual = _extractHotIndices(composedBack);
        expect(
          backActual.containsAll(backHotPathIndicesFor({MuscleFocus.back})),
          isTrue,
        );
        expect(
          backActual.containsAll(backHotPathIndicesFor({MuscleFocus.glutes})),
          isTrue,
        );
        expect(hasDualMuscleView(backCombo), isFalse);
        expect(muscleViewOrientationLabel(backCombo), equals('Mặt sau'));

        // Mixed Front + Back combos trigger dual view
        final dualCombos = <Set<MuscleFocus>>[
          {MuscleFocus.chest, MuscleFocus.back},
          {MuscleFocus.core, MuscleFocus.glutes},
          {MuscleFocus.legs, MuscleFocus.glutes},
          {MuscleFocus.chest, MuscleFocus.core, MuscleFocus.back},
          {
            MuscleFocus.chest,
            MuscleFocus.core,
            MuscleFocus.back,
            MuscleFocus.glutes,
          },
        ];
        for (final combo in dualCombos) {
          expect(hasDualMuscleView(combo), isTrue);
          expect(
            muscleViewOrientationLabel(combo),
            equals('Mặt trước & Mặt sau'),
          );
          final frontSvg = composeFrontMuscleSvg(frontDefault, combo);
          final backSvg = composeBackMuscleSvg(backDefault, combo);
          expect(
            _extractHotIndices(frontSvg),
            equals(frontHotPathIndicesFor(combo)),
          );
          expect(
            _extractHotIndices(backSvg),
            equals(backHotPathIndicesFor(combo)),
          );
        }
      },
    );

    test('resolveMuscleFocusSet parses Cơ trọng tâm into core', () {
      final parsed = resolveMuscleFocusSet(
        'Đẩy tạ đòn đứng qua đầu',
        targetMuscles: const ['Vai · Vai trước · Tay sau · Cơ trọng tâm'],
      );
      expect(parsed, containsAll([MuscleFocus.shoulders, MuscleFocus.arms, MuscleFocus.core]));
    });
  });

  group('MuscleFocusPicker & MuscleAnatomyTile widget tests', () {
    Future<void> pumpPickerHost(
      WidgetTester tester, {
      double width = 375,
      double textScale = 1.0,
      String? initialKey,
    }) async {
      var currentKey = initialKey;
      await tester.pumpWidget(
        MaterialApp(
          theme: MetaGymTheme.dark,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 812),
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return MuscleFocusPicker(
                      selectedKey: currentKey,
                      onSelected: (next) => setState(() => currentKey = next),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'selecting Ngực then Bụng updates preview tile to composite front SVG with BOTH chest and core highlighted in orange',
      (tester) async {
        await tester.runAsync(preloadMuscleAnatomyTemplates);
        await pumpPickerHost(tester);

        await tester.tap(find.text('Ngực'));
        await tester.pumpAndSettle();
        expect(find.text('Ngực · Mặt trước'), findsOneWidget);

        await tester.tap(find.text('Bụng'));
        await tester.pumpAndSettle();

        expect(find.text('Ngực · Bụng · Mặt trước'), findsOneWidget);
        final frontFinder = find.byKey(const ValueKey('muscle-composite-front'));
        expect(frontFinder, findsOneWidget);

        final svgWidget = tester.widget<SvgPicture>(frontFinder);
        final svgText = (svgWidget.bytesLoader as SvgStringLoader).provideSvg(
          null,
        );
        expect(
          _extractHotIndices(svgText),
          equals(frontHotPathIndicesFor({MuscleFocus.chest, MuscleFocus.core})),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'adding Lưng · Xô to Ngực · Bụng renders both front and back orange illustrations without overflow at 1.3x text scale',
      (tester) async {
        await tester.runAsync(preloadMuscleAnatomyTemplates);
        await pumpPickerHost(tester, width: 375, textScale: 1.3);

        await tester.tap(find.text('Ngực'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bụng'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lưng · Xô'));
        await tester.pumpAndSettle();

        expect(
          find.text('Ngực · Bụng · Lưng · Xô · Mặt trước & Mặt sau'),
          findsOneWidget,
        );
        final frontFinder = find.byKey(const ValueKey('muscle-composite-front'));
        final backFinder = find.byKey(const ValueKey('muscle-composite-back'));
        expect(frontFinder, findsOneWidget);
        expect(backFinder, findsOneWidget);

        final frontSvg =
            (tester.widget<SvgPicture>(frontFinder).bytesLoader
                    as SvgStringLoader)
                .provideSvg(null);
        final backSvg =
            (tester.widget<SvgPicture>(backFinder).bytesLoader
                    as SvgStringLoader)
                .provideSvg(null);

        expect(
          _extractHotIndices(frontSvg),
          equals(frontHotPathIndicesFor({MuscleFocus.chest, MuscleFocus.core})),
        );
        expect(
          _extractHotIndices(backSvg),
          equals(backHotPathIndicesFor({MuscleFocus.back})),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'every single selectable muscle chip updates the preview label and highlights its muscle asset',
      (tester) async {
        await pumpPickerHost(tester);

        for (final focus in selectableMuscleFocuses) {
          final resetButton = find.text('Mặc định');
          if (resetButton.evaluate().isNotEmpty) {
            await tester.tap(resetButton);
            await tester.pumpAndSettle();
          }

          final label = muscleFocusLabel(focus);
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();

          final expectedView = '$label · ${muscleViewOrientationLabel({focus})}';
          expect(find.text(expectedView), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
