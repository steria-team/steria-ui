import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme_data.dart' as classic;
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Measure the shipped Material font instead of the square Ahem test font.
    final sdk = Platform.environment['FLUTTER_ROOT'];
    expect(sdk, isNotNull, reason: 'flutter test exposes its SDK root');
    final loader = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium']) {
      final bytes = await File(
        '$sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
      ).readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });
  for (final dark in [false, true]) {
    testWidgets(
      'Classic at 320px with textScale 2 keeps every tab usable dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({
          'location.cities': json.encode({
            'cities': [
              City.spb.toJson(),
              const City(
                id: 'samui',
                name: 'Самуи',
                lat: 9.5,
                lon: 100,
                zoom: 16,
                bounds: [99.8, 9.3, 100.2, 9.7],
                footprints: true,
              ).toJson(),
            ],
          }),
        });
        final cities = await CityCubit.load();
        final navigator = NavigatorBloc();
        addTearDown(cities.close);
        addTearDown(navigator.close);
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              MultiBlocProvider(
                providers: [
                  BlocProvider.value(value: cities),
                  BlocProvider.value(value: navigator),
                ],
                child: MaterialApp(
                  theme: withClassicResponse(classic.ThemeBlack().themeData),
                  darkTheme: withClassicResponse(
                    classic.classicDarkThemeData(),
                  ),
                  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2)),
                    child: child!,
                  ),
                  home: const Scaffold(
                    body: SizedBox.expand(),
                    bottomNavigationBar: RepaintBoundary(
                      key: ValueKey('classic-tabs-capture'),
                      child: SteriaBottomAppBar(
                        fabLocation: FloatingActionButtonLocation.endDocked,
                        shape: CircularNotchedRectangle(),
                        inShell: true,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final bar = find.byType(BottomNavigationBar);
            expect(
              MediaQuery.textScalerOf(
                tester.element(find.byType(SteriaBottomAppBar)),
              ).scale(12),
              24,
            );
            expect(
              Theme.of(tester.element(bar)).brightness,
              dark ? Brightness.dark : Brightness.light,
            );

            void checkLayout() {
              final bounds = tester.getRect(bar);
              final targets = find.descendant(
                of: bar,
                matching: find.byType(InkResponse),
              );
              expect(targets, findsNWidgets(3));
              for (var i = 0; i < 3; i++) {
                final target = tester.getRect(targets.at(i));
                expect(target.width, greaterThanOrEqualTo(44));
                expect(target.height, greaterThanOrEqualTo(44));
                expect(bounds.contains(target.center), isTrue);
              }
              for (final label in ['Поиск', 'Карта', 'Настройки']) {
                final text = find.descendant(
                  of: bar,
                  matching: find.text(label),
                );
                expect(text.hitTestable(), findsOneWidget);
                final paragraph = tester.renderObject<RenderParagraph>(text);
                expect(
                  paragraph.didExceedMaxLines,
                  isFalse,
                  reason:
                      '$label must not be truncated at the larger text setting',
                );
                final rect = tester.getRect(text);
                expect(rect.left, greaterThanOrEqualTo(bounds.left));
                expect(rect.right, lessThanOrEqualTo(bounds.right));
                expect(rect.top, greaterThanOrEqualTo(bounds.top));
                expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
              }
              expect(tester.takeException(), isNull);
            }

            const capture = String.fromEnvironment(
              'STERIA_CLASSIC_LAYOUT_CAPTURE',
            );
            if (capture.isNotEmpty) {
              await tester.runAsync(() async {
                final boundary = tester.renderObject<RenderRepaintBoundary>(
                  find.byKey(const ValueKey('classic-tabs-capture')),
                );
                final image = await boundary.toImage();
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File('$capture-${dark ? 'dark' : 'light'}.png')
                    .writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }
            checkLayout();
            await tester.tap(
              find.descendant(of: bar, matching: find.text('Настройки')),
            );
            await tester.pumpAndSettle();
            expect(navigator.state, SteriaDestination.settings);
            expect(tester.widget<BottomNavigationBar>(bar).currentIndex, 2);
            checkLayout();
            await tester.tap(
              find.descendant(of: bar, matching: find.text('Карта')),
            );
            await tester.pumpAndSettle();
            expect(navigator.state, SteriaDestination.map);
            checkLayout();
            expect(requests, isEmpty);
          },
          () => MockClient((request) async {
            requests.add(request);
            throw StateError(
              'A standalone tab bar must not make an HTTP request',
            );
          }),
        );
      },
    );
  }
}
