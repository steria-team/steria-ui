import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;

const license = 'https://creativecommons.org/licenses/by-sa/4.0/';
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

Map<String, dynamic> _house(String city) {
  final data = photo.house(city, photo: true);
  return {
    ...data,
    'photo': <String, dynamic>{
      ...data['photo'] as Map,
      'author': 'Московский фотограф',
      'license': 'CC BY-SA 4.0',
      'license_url': license,
      'usage': 'display_only',
      'generation_eligible': false,
    },
    // Deliberately include stale drawing URLs; client must ignore both.
  };
}

Map<String, dynamic> _catalog() => {
  'cities': [
    for (final city in photo.catalog()['cities'])
      {...city as Map, if (city['id'] != 'spb') 'auto_photo_enabled': true},
  ],
};

void main() {
  test('Display-only original retains exact licensed photo and cannot expose stale drawing paths', () {
    for (final city in ['msk', 'bangkok', 'samui']) {
      final raw = _house(city);
      final data = HouseData.fromJson(raw, cityId: city);
      expect(data.photo?.displayOnly, isTrue);
      expect(data.photo?.generationEligible, isFalse);
      expect(data.photo?.author, 'Московский фотограф');
      expect(data.photo?.page.host, 'commons.wikimedia.org');
      expect(data.photo?.licenseUrl.toString(), license);
      expect(data.illustration, isNull);
      expect(data.illustrationBeta, isNull);
      final conflicting = HouseData.fromJson({
        ...raw,
        'photo': <String, dynamic>{
          ...raw['photo'] as Map,
          'generation_eligible': true,
        },
      }, cityId: city);
      expect(conflicting.illustration, isNull);
      final malformed = HouseData.fromJson({
        ...raw,
        'photo': <String, dynamic>{
          ...raw['photo'] as Map,
          'usage': null,
          'generation_eligible': 'false',
        },
      }, cityId: city);
      expect(malformed.photo?.displayOnly, isTrue);
      expect(malformed.illustration, isNull);

      final unsafe = HouseData.fromJson({
        ...raw,
        'photo': <String, dynamic>{
          ...raw['photo'] as Map,
          'license_url':
              'https://creativecommons.org@evil.example/licenses/by-sa/4.0/',
        },
      }, cityId: city);
      expect(unsafe.photo, isNotNull);
      expect(unsafe.photo?.licenseUrl, isNull);
      expect(unsafe.illustration, isNull);
      final legacy = HouseData.fromJson(
        photo.house(city, photo: true),
        cityId: city,
      );
      expect(legacy.photo?.generationEligible, isTrue);
      expect(legacy.illustration, isNotNull);
    }
  });
  test(
    'Race: typed display-only drawing refusal is not an eligible absent result',
    () async {
      await http.runWithClient(
        () async {
          final result = await HouseRepository().illustration(
            '/v1/illustration/msk-0123456789abcdef',
          );
          expect(result.status, IllustrationStatus.displayOnly);
        },
        () => MockClient(
          (r) async =>
              fixture.jsonResponse({'reason': 'photo_display_only'}, 404),
        ),
      );
    },
  );

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: display-only photo, disabled drawing controls and source in fullscreen',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
          'location.city': 'msk',
          'location.cities': json.encode(_catalog()),
          'account.session': 'owner',
        });
        final calls = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(
              tester,
              width: design == 'glass' ? 320 : 390,
              loadCities: true,
            );
            await tester.tap(find.text('Parity msk').first);
            await tester.pumpAndSettle();
            final picture = find.byType(HousePicture);
            final switcher = find.byType(HousePictureSwitch);
            expect(switcher, findsOneWidget);
            final view = tester.widget<HousePictureSwitch>(switcher);
            expect(view.selected, PictureChoice.photo);
            expect(view.disabledChoices, {
              PictureChoice.classic,
              PictureChoice.beta,
            });
            expect(find.text(displayOnlyPhotoNotice), findsOneWidget);
            for (final key in ['classic', 'beta']) {
              final disabled = find.byKey(ValueKey('picture-choice-$key'));
              expect(disabled, findsOneWidget);
              expect(tester.widget<AbsorbPointer>(disabled).absorbing, isTrue);
              await tester.tap(disabled, warnIfMissed: false);
              await tester.pumpAndSettle();
            }
            expect(
              calls.where((r) => r.url.path.startsWith('/v1/illustration/')),
              isEmpty,
            );
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
            expect(
              calls.where((r) => r.url.queryParameters['auto_photo'] == '1'),
              isEmpty,
            );
            // Original photo stays accessible.
            await tester.tapAt(
              tester.getTopLeft(picture) +
                  Offset(tester.getSize(picture).width / 2, 110),
            );
            await tester.pumpAndSettle();
            final viewer = find.byType(PictureViewer);
            expect(viewer, findsOneWidget);
            expect(
              find.descendant(
                of: viewer,
                matching: find.textContaining(
                  'Московский фотограф, CC BY-SA 4.0',
                ),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: viewer,
                matching: find.text('Условия лицензии'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: viewer,
                matching: find.text(displayOnlyPhotoNotice),
              ),
              findsOneWidget,
            );
            Navigator.of(tester.element(viewer)).pop();
            await tester.pumpAndSettle();
            final attribution = find.byType(PhotoAttribution);
            if (attribution.evaluate().isEmpty)
              await tester.scrollUntilVisible(
                attribution,
                180,
                scrollable: find.byType(Scrollable).first,
              );
            await tester.ensureVisible(attribution);
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<PhotoAttribution>(attribution)
                  .photo
                  .licenseUrl
                  .toString(),
              license,
            );
            expect(
              find.byKey(const ValueKey('photo-license-link')),
              findsOneWidget,
            );
            expect(find.text('Найти фото для ИИ'), findsNothing);
            expect(tester.takeException(), isNull);
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/cities')
              return fixture.jsonResponse(_catalog());
            if (r.url.path == '/v1/city/houses')
              return fixture.jsonResponse({
                'houses': [_house('msk')],
                'total': 1,
              });
            if (r.url.path == '/v1/feature/${fixture.id('msk')}')
              return fixture.jsonResponse({
                ...fixture.detail('msk'),
                'house': _house('msk'),
                'photo_status': 'ready',
                'photo_reason': 'photo_display_only',
                'photo_search_available': false,
              });
            if (r.url.path.startsWith('/v1/photo/') ||
                r.url.host == 'tile.openstreetmap.org')
              return http.Response.bytes(png, 200);
            return http.Response('', 404);
          }),
        );
      },
    );
  }
  testWidgets(
    'An explicitly advertised separate eligible photo search is not automatic',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': json.encode(_catalog()),
        'account.session': 'owner',
      });
      final calls = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, width: 390, loadCities: true);
          await tester.tap(find.text('Parity msk').first);
          await tester.pumpAndSettle();
          final button = find.text('Найти фото для ИИ');
          if (button.evaluate().isEmpty)
            await tester.scrollUntilVisible(
              button,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(
            calls.where(
              (r) =>
                  r.method == 'POST' &&
                  r.url.path == '/v1/feature/${fixture.id('msk')}/photo',
            ),
            hasLength(1),
          );
          expect(
            calls.where((r) => r.url.path.startsWith('/v1/illustration/')),
            isEmpty,
          );
        },
        () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities')
            return fixture.jsonResponse(_catalog());
          if (r.url.path == '/v1/city/houses')
            return fixture.jsonResponse({
              'houses': [_house('msk')],
              'total': 1,
            });
          if (r.url.path == '/v1/feature/${fixture.id('msk')}')
            return fixture.jsonResponse({
              ...fixture.detail('msk'),
              'house': _house('msk'),
              'photo_status': 'ready',
              'photo_search_available': true,
            });
          if (r.url.path == '/v1/feature/${fixture.id('msk')}/photo')
            return fixture.jsonResponse({
              ...fixture.detail('msk'),
              'house': _house('msk'),
              'photo_status': 'ready',
              'photo_search_available': false,
            });
          if (r.url.path.startsWith('/v1/photo/') ||
              r.url.host == 'tile.openstreetmap.org')
            return http.Response.bytes(png, 200);
          return http.Response('', 404);
        }),
      );
    },
  );
}
