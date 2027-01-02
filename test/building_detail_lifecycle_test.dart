import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/building_detail_page.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'package:steriaf/ui/widgets/building_sheet_full_body.dart';

import 'launch.dart';

const _first = HouseData(
  name: 'Первый дом',
  address: 'Первая улица, 1',
  year: '1900',
  purpose: HousePurpose(now: 'Музей'),
);
const _second = HouseData(
  name: 'Второй дом',
  address: 'Вторая улица, 2',
  year: '1910',
  purpose: HousePurpose(now: 'Библиотека'),
);

http.Response _json(Object value) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class _ObservedGate extends ValueNotifier<bool> {
  _ObservedGate(super.value);

  bool get hasSubscribers => hasListeners;
}

void main() {
  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design replacing the host gate and house retires old listeners and nearby results',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
        });
        final oldGate = _ObservedGate(false);
        final newGate = _ObservedGate(false);
        final state = ValueNotifier((house: _first, gate: oldGate));
        final scroll = ScrollController();
        addTearDown(oldGate.dispose);
        addTearDown(newGate.dispose);
        addTearDown(state.dispose);
        addTearDown(scroll.dispose);
        final firstRead = Completer<http.Response>();
        final requests = <http.Request>[];
        List<http.Request> nearby() => requests
            .where((request) => request.url.path == '/v1/house/nearby')
            .toList();
        await http.runWithClient(
          () async {
            await launch(tester);
            final context = tester.element(find.byType(Scaffold).first);
            unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: ValueListenableBuilder(
                      valueListenable: state,
                      builder: (context, value, _) => BuildingDetailPage(
                        key: const ValueKey('retained-building-host'),
                        house: value.house,
                        sheet: BuildingSheetCardPresentation(
                          scroll: scroll,
                          fullSettled: value.gate,
                          openBuilding: (_) {},
                          openArchitect: (_, _, _) {},
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 600));
            await tester.pump(const Duration(milliseconds: 50));
            final host = tester.state(find.byType(BuildingDetailPage));
            expect(nearby(), isEmpty);
            expect(oldGate.hasSubscribers, isTrue);

            state.value = (house: _first, gate: newGate);
            await tester.pump();
            expect(tester.state(find.byType(BuildingDetailPage)), same(host));
            expect(oldGate.hasSubscribers, isFalse);
            expect(newGate.hasSubscribers, isTrue);
            oldGate.value = true;
            await tester.pump(const Duration(milliseconds: 100));
            expect(nearby(), isEmpty);
            newGate.value = true;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(nearby(), hasLength(1));
            expect(
              nearby().single.url.queryParameters['address'],
              _first.fullAddress,
            );

            state.value = (house: _second, gate: newGate);
            await tester.pump();
            await tester.pumpAndSettle();
            expect(tester.state(find.byType(BuildingDetailPage)), same(host));
            expect(find.text(_second.name), findsOneWidget);
            expect(find.text(_first.name), findsNothing);
            expect(nearby(), hasLength(2));
            expect(
              nearby().last.url.queryParameters['address'],
              _second.fullAddress,
            );
            firstRead.complete(
              _json({
                'house': {'r_name': _first.name, 'r_adress': _first.address},
                'nearby': [
                  {
                    'r_name': 'Сосед первого дома',
                    'r_adress': 'Старая улица, 3',
                    'lat': 59.9,
                    'lon': 30.3,
                    'distance_m': 25,
                  },
                ],
              }),
            );
            await tester.pumpAndSettle();
            expect(find.text('Сосед первого дома'), findsNothing);
            expect(find.text(_second.name), findsOneWidget);
            expect(nearby(), hasLength(2));
            final visibility = tester
                .widget<BuildingSheetFullBody>(
                  find.byType(BuildingSheetFullBody),
                )
                .presentation
                .supplementVisibility!;
            await tester.pumpWidget(const SizedBox.shrink());
            expect(newGate.hasSubscribers, isFalse);
            // A retained host notification must remain harmless after disposal.
            visibility(false);
            oldGate.value = false;
            newGate.value = false;
            await tester.pump();
            expect(
              requests.where((request) => request.method != 'GET'),
              isEmpty,
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/v1/house/nearby') {
              if (request.url.queryParameters['address'] == _first.fullAddress)
                return firstRead.future;
              return _json({
                'house': {'r_name': _second.name, 'r_adress': _second.address},
                'nearby': [],
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );
  }
}
