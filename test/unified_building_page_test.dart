import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'package:steriaf/ui/widgets/building_sheet_full_body.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

const _house = HouseData(
  name: 'Точный дом с длинным названием для проверки узкого экрана',
  address: 'Новая улица, 1',
  year: '1902–1904',
  style: 'Модерн',
  architect: 'А. Архитектор',
  purpose: HousePurpose(now: 'Музей', was: 'Доходный дом'),
  legacyId: '46c21a0ced64be76',
  lat: 59.93,
  lon: 30.3,
  illustration: '/v1/illustration/46c21a0ced64be76?v=2',
  photo: HousePhoto(
    asset: 'lib/data/photos/saint_isaac.jpg',
    file: 'Saint_Isaac%27s_Cathedral_in_SPB.jpeg',
    author: 'Fixture photographer',
    license: 'CC BY-SA 4.0',
  ),
);
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

Future<void> _mount(
  WidgetTester tester, {
  required bool glass,
  required Brightness brightness,
  required bool sheet,
  bool drawingFirst = false,
  bool guest = false,
  double scale = 1.5,
}) async {
  final account = AccountCubit();
  final cities = CityCubit();
  final appearance = AppearanceCubit();
  final full = ValueNotifier(true);
  final scroll = ScrollController();
  addTearDown(account.close);
  addTearDown(cities.close);
  addTearDown(appearance.close);
  addTearDown(full.dispose);
  addTearDown(scroll.dispose);
  if (guest) {
    final policy = OwnerAccessTransport(
      origin: Uri.parse(HouseRepository.baseUrl),
      currentSession: () => 'guest-fixture',
      onDenied: () {},
    );
    OwnerAccessTransport.active = policy;
    expect(policy.confirmGuest('guest-fixture'), isTrue);
  }
  final presentation = BuildingSheetCardPresentation(
    scroll: scroll,
    fullSettled: full,
    openBuilding: (_) {},
    openArchitect: (_, _, _) {},
    back: () => true,
  );
  Widget page() => glass
      ? GlassHousePage(
          house: _house,
          sheet: sheet ? presentation : null,
          drawingFirst: drawingFirst,
          allowEntry: true,
        )
      : HousePage(
          houseData: _house,
          sheet: sheet ? presentation : null,
          drawingFirst: drawingFirst,
          allowEntry: true,
        );
  await tester.pumpWidget(
    MultiBlocProvider(
      key: UniqueKey(),
      providers: [
        BlocProvider.value(value: account),
        BlocProvider.value(value: cities),
        BlocProvider.value(value: appearance),
      ],
      child: MaterialApp(
        theme: glass
            ? glassThemeData(brightness)
            : ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: sheet
            ? Scaffold(
                body: BuildingSheetNavigator(
                  rootTitle: _house.name,
                  fullSettled: full,
                  root: (_) => page(),
                ),
              )
            : page(),
      ),
    ),
  );
  await tester.pump();
  await tester.runAsync(
    () => precacheImage(
      houseImage(_house.photo!),
      tester.element(find.byType(MaterialApp)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _withBackend(
  Future<void> Function(List<http.Request>) body, {
  bool drawingReady = false,
}) {
  final requests = <http.Request>[];
  return http.runWithClient(
    () => body(requests),
    () => MockClient((request) async {
      requests.add(request);
      if (request.url.path.startsWith('/v1/illustration/')) {
        return drawingReady
            ? http.Response.bytes(
                _png,
                200,
                headers: {'content-type': 'image/png'},
              )
            : http.Response('', 204);
      }
      if (request.url.path == '/v1/building-research/46c21a0ced64be76') {
        return http.Response(
          json.encode({
            'city': 'spb',
            'id': _house.legacyId,
            'requested_id': _house.legacyId,
            'accuracy': request.url.queryParameters['accuracy'] ?? 'balanced',
            'status': 'known',
            'search_available': false,
            'reason': 'public_read_only',
            'building_facts': {
              'purpose': {
                'value': 'Сохранённый музей',
                'confidence': 'verified',
                'sources': [
                  {
                    'value': 'Сохранённый музей',
                    'confidence': 'verified',
                    'verified': true,
                    'source': {
                      'url': 'https://example.org/verified-museum',
                      'title': 'Архив музея',
                    },
                  },
                ],
              },
            },
            'missing_fields': [],
            'filtered_fields': [],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/v1/house/nearby') {
        return http.Response(
          '{"nearby":[]}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('', 404);
    }),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    OwnerAccessTransport.active?.revoke();
    OwnerAccessTransport.active = null;
  });
  for (final glass in [true, false]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        '${glass ? 'glass' : 'classic'} ${brightness.name} search and map use the same full card at 320px/150%',
        (tester) async {
          tester.view.physicalSize = const Size(320, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          List<String>? ordinaryFacts;
          await _withBackend((requests) async {
            for (final sheet in [false, true]) {
              await _mount(
                tester,
                glass: glass,
                brightness: brightness,
                sheet: sheet,
              );
              final body = tester.widget<BuildingSheetFullBody>(
                find.byType(BuildingSheetFullBody),
              );
              final card = tester.widget<BuildingCardFacts>(
                find.byType(BuildingCardFacts),
              );
              final facts = card.facts
                  .map((fact) => '${fact.field}:${fact.value}')
                  .toList();
              if (sheet) {
                expect(facts, ordinaryFacts);
              } else {
                ordinaryFacts = facts;
              }
              expect(card.centeredSheetYear, isTrue);
              expect(
                tester.getTopLeft(find.text('1902–1904')).dy,
                lessThan(tester.getTopLeft(find.text('Новая улица, 1')).dy),
              );
              expect(
                tester.getTopLeft(find.text('Новая улица, 1')).dy,
                lessThan(tester.getTopLeft(find.text('Модерн')).dy),
              );
              expect(find.text('Маршрут'), findsNothing);
              expect(find.byType(GlassTabBar), findsNothing);
              expect(find.byType(SteriaBottomAppBar), findsNothing);
              expect(find.byType(BottomNavigationBar), findsNothing);
              expect(
                find.byKey(const ValueKey('building-share')).hitTestable(),
                findsOneWidget,
              );
              expect(body.presentation.scroll.hasClients, isTrue);
              final attribution = find.byType(PhotoAttribution);
              await tester.ensureVisible(attribution);
              await tester.pumpAndSettle();
              expect(
                tester.widget<PhotoAttribution>(attribution).photo,
                same(_house.photo),
              );
              expect(
                find.textContaining('Fixture photographer'),
                findsOneWidget,
              );
              expect(find.textContaining('CC BY-SA 4.0'), findsOneWidget);
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pumpAndSettle();
            }
            expect(requests.every((r) => r.method == 'GET'), isTrue);
          });
        },
      );
    }
    testWidgets(
      '${glass ? 'glass' : 'classic'} guest stored card has attribution and no paid controls in either host',
      (tester) async {
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _withBackend((requests) async {
          for (final sheet in [false, true]) {
            await _mount(
              tester,
              glass: glass,
              brightness: Brightness.light,
              sheet: sheet,
              guest: true,
            );
            expect(find.byType(BuildingSheetFullBody), findsOneWidget);
            expect(
              tester
                  .widget<BuildingCardLoader>(find.byType(BuildingCardLoader))
                  .allowEntry,
              isFalse,
              reason: 'A requested entry is suppressed for the confirmed guest',
            );
            expect(
              tester
                  .widget<BuildingCardFacts>(find.byType(BuildingCardFacts))
                  .house
                  .purpose
                  ?.now,
              'Сохранённый музей',
            );
            expect(
              requests.any(
                (r) =>
                    r.url.path == '/v1/building-research/46c21a0ced64be76' &&
                    r.headers['Authorization'] == 'Bearer guest-fixture',
              ),
              isTrue,
            );
            expect(
              find.byKey(const ValueKey('map-building-draw')),
              findsNothing,
            );
            expect(
              find.byKey(const ValueKey('building-sheet-completion')),
              findsNothing,
            );
            expect(find.text('Дополнить карточку'), findsNothing);
            expect(find.text('Нарисовать'), findsNothing);
            expect(
              find.byKey(const ValueKey('explicit-drawing-start')),
              findsNothing,
            );
            await tester.ensureVisible(find.byType(PhotoAttribution));
            await tester.pumpAndSettle();
            expect(find.textContaining('Fixture photographer'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
            OwnerAccessTransport.active?.revoke();
            OwnerAccessTransport.active = null;
          }
          expect(requests.every((r) => r.method == 'GET'), isTrue);
          expect(
            requests.any(
              (r) =>
                  r.url.path.contains('/entry') ||
                  r.url.path.startsWith('/v1/admin/'),
            ),
            isFalse,
          );
        });
      },
    );
    testWidgets(
      '${glass ? 'glass' : 'classic'} drawing history keeps drawingFirst through the common full body',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _withBackend((requests) async {
          for (final sheet in [false, true]) {
            await _mount(
              tester,
              glass: glass,
              brightness: Brightness.light,
              sheet: sheet,
              drawingFirst: true,
              scale: 1,
            );
            final picture = tester.widget<HousePicture>(
              find.byType(HousePicture),
            );
            expect(picture.drawingFirst, isTrue);
            expect(
              tester
                  .widget<HousePictureSwitch>(find.byType(HousePictureSwitch))
                  .selected,
              PictureChoice.classic,
            );
            expect(find.textContaining('Создано ИИ'), findsWidgets);
            expect(requests.where((r) => r.method != 'GET'), isEmpty);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          }
        }, drawingReady: true);
      },
    );
  }
}
