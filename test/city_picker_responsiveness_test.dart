import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;

void main() {
  for (final design in ['glass', 'classic']) {
    testWidgets('$design city picker paints cached choices before network, never stacks, reopens', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
        'location.cities': jsonEncode(fixture.catalog(metro: false)),
        'location.city': 'spb',
      });
      final reads = <Completer<http.Response>>[];
      await http.runWithClient(() async {
        await launch(tester, width: 390);
        final selector = find.byKey(const ValueKey('city-selector'));
        final sheet = find.byKey(const ValueKey('city-picker-sheet'));
        final cubit = tester.element(selector).read<CityCubit>();
        Finder row(String label) =>
            find.descendant(of: sheet, matching: find.text(label));
        Future<void> frames() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pump();
        }

        // Simulate rapid taps before another frame; hold the HTTP response.
        final openerPosition = tester.getCenter(selector);
        await tester.tap(selector);
        await tester.tap(selector, warnIfMissed: false);
        await tester.tap(selector, warnIfMissed: false);
        await frames();
        // Subsequent pointer taps after the backdrop is installed must be
        // ignored at their original opener, not toggle the sheet repeatedly.
        for (var i = 0; i < 7; i++) {
          await tester.tapAt(openerPosition);
          await tester.pump(const Duration(milliseconds: 15));
        }
        await frames();
        expect(reads, hasLength(1));
        expect(reads.single.isCompleted, isFalse);
        expect(sheet, findsOneWidget);
        expect(find.byKey(const ValueKey('city-sheet-host'), skipOffstage: false), findsOneWidget);
        expect(row('Самуи'), findsOneWidget);
        expect(row('Москва'), findsNothing);

        // Same-city choice closes without requiring the request to finish.
        await tester.tap(row('Санкт-Петербург'));
        await tester.pumpAndSettle();
        expect(cubit.state.id, 'spb');
        expect(sheet, findsNothing);
        expect(find.byKey(const ValueKey('city-sheet-host'), skipOffstage: false), findsNothing);

        // Reopening during the same unresolved refresh reuses its one GET.
        await tester.tap(selector);
        await frames();
        expect(sheet, findsOneWidget);
        expect(reads, hasLength(1));
        reads.single.complete(fixture.jsonResponse(fixture.catalog()));
        await tester.pumpAndSettle();
        expect(row('Москва'), findsOneWidget);
        expect(row('Самуи'), findsOneWidget);
        await tester.tap(row('Самуи'));
        await tester.pumpAndSettle();
        expect(cubit.state.id, 'samui');
        expect(sheet, findsNothing);

        // Dismiss before a failed read completes: no late routes or city change.
        await tester.tap(selector);
        await frames();
        expect(reads, hasLength(2));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        reads.last.complete(http.Response('', 503));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(cubit.state.id, 'samui');

        // Failed read preserved the advertised cache; this picker can reopen.
        await tester.tap(selector);
        await frames();
        expect(reads, hasLength(3));
        expect(row('Москва'), findsOneWidget);
        reads.last.complete(fixture.jsonResponse(fixture.catalog(metro: false)));
        await tester.pumpAndSettle();
        expect(row('Москва'), findsNothing);
        expect(row('Санкт-Петербург'), findsOneWidget);
        await tester.tap(row('Санкт-Петербург'));
        await tester.pumpAndSettle();
        expect(cubit.state.id, 'spb');
        expect(sheet, findsNothing);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        expect(request.method, 'GET');
        if (request.url.path == '/v1/cities') {
          final read = Completer<http.Response>();
          reads.add(read);
          return read.future;
        }
        if (request.url.path == '/v1/city/houses') {
          return fixture.jsonResponse({'houses': [], 'total': 0});
        }
        return http.Response('', 404);
      }));
    });
  }
  testWidgets('two mounted city controls share route lock; removing opener cannot change city', (tester) async {
    SharedPreferences.setMockInitialValues({
      'location.cities': jsonEncode(fixture.catalog(metro: false)),
    });
    final pending = Completer<http.Response>();
    var reads = 0;
    await http.runWithClient(() async {
      final cities = await CityCubit.load();
      final houses = HouseBloc();
      final firstVisible = ValueNotifier(true);
      addTearDown(cities.close);
      addTearDown(houses.close);
      addTearDown(firstVisible.dispose);
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: cities),
          BlocProvider.value(value: houses),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: firstVisible,
              builder: (context, visible, _) => Column(
                children: [
                  if (visible) const CityControls(key: ValueKey('first')),
                  const CityControls(key: ValueKey('second')),
                ],
              ),
            ),
          ),
        ),
      ));
      Finder selector(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byKey(const ValueKey('city-selector')),
      );
      await tester.tap(selector('first'));
      await tester.tap(selector('second'), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      final sheet = find.byKey(const ValueKey('city-picker-sheet'));
      expect(find.byType(BottomSheet, skipOffstage: false), findsOneWidget);
      expect(reads, 1);
      firstVisible.value = false; // Origin disposed during refresh.
      pending.complete(fixture.jsonResponse(fixture.catalog(metro: false)));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: sheet, matching: find.text('Самуи')));
      await tester.pumpAndSettle();
      expect(cities.state.id, 'spb');
      expect(sheet, findsNothing);
      await tester.tap(selector('second'));
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      expect(reads, 2);
      await tester.tap(find.descendant(of: sheet, matching: find.text('Самуи')));
      await tester.pumpAndSettle();
      expect(cities.state.id, 'samui');
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    }, () => MockClient((request) async {
      expect(request.method, 'GET');
      if (request.url.path == '/v1/cities') {
        reads++;
        if (reads == 1) return pending.future;
        return fixture.jsonResponse(fixture.catalog(metro: false));
      }
      return http.Response('', 404);
    }));
  });

}
