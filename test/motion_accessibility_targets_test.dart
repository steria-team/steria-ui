import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/bloc/house/house.dart';

void main() {
  for (final glass in [false, true]) {
    for (final dark in [false, true]) {
      testWidgets('44pt picture controls and fact links fit 320/large text glass=$glass dark=$dark', (tester) async {
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final brightness = dark ? Brightness.dark : Brightness.light;
        final theme = glass ? glassThemeData(brightness) : withClassicResponse(ThemeData(brightness: brightness));
        final chosen = <PictureChoice>[];
        final architects = <String>[];
        await tester.pumpWidget(BlocProvider(create: (_) => AppearanceCubit(), child: MaterialApp(theme: theme,
          home: Scaffold(body: MediaQuery(data: const MediaQueryData(size: Size(320,844), textScaler: TextScaler.linear(1.65)),
            child: Center(child: SizedBox(width: 240, child: Column(mainAxisSize: MainAxisSize.min, children: [
              HousePictureSwitch(choices: PictureChoice.values, selected: PictureChoice.photo, onChanged: chosen.add),
              ArchitectNames(architects: 'Монферран О.', style: const TextStyle(fontSize: 16), accent: Colors.blue, onOpen: architects.add),
              CardFactText(fact: CardFact(field: 'purpose', title: 'Назначение', value: 'Музей', purpose: HousePurpose(ai:true, sources:[Uri.parse('https://example.com/source')])),
                style: const TextStyle(fontSize: 16), noteStyle: const TextStyle(fontSize: 13), accent: Colors.blue),
            ]))),
          )),
        )));
        for (final choice in PictureChoice.values) {
          final target = find.byKey(ValueKey('picture-choice-${choice.name}'));
          final rect = tester.getRect(target);
          expect(rect.width, greaterThanOrEqualTo(44));
          expect(rect.height, greaterThanOrEqualTo(44));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(320));
        }
        await tester.tap(find.byKey(const ValueKey('picture-choice-beta')));
        await tester.pumpAndSettle();
        expect(chosen, [PictureChoice.beta]);
        final architect = find.ancestor(of: find.text('Монферран О.'), matching: find.byType(SteriaPressable));
        final link = find.ancestor(of: find.text('example.com'), matching: find.byType(SteriaPressable));
        for (final target in [architect, link]) {
          final rect = tester.getRect(target);
          expect(rect.width, greaterThanOrEqualTo(44));
          expect(rect.height, greaterThanOrEqualTo(44));
        }
        expect(tester.widget<SteriaPressable>(link).link, isTrue);
        await tester.tap(architect);
        await tester.pumpAndSettle();
        expect(architects, ['Монферран О.']);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
