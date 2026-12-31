import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/osm_evidence.dart';
import 'package:steriaf/ui/widgets/photo_reference_panel.dart';
import 'city_photo_parity_test.dart' as fixture;

const source = 'https://commons.wikimedia.org/wiki/File:Exact_source.jpg';
Map<String, dynamic> reference() => {
  'source_page': source, 'source_title': 'File:Exact_source.jpg',
  'evidence': 'wlm_exact_address_point',
  'source_attribution_license': 'CC BY-SA 4.0',
  'source_attribution_license_url': 'https://creativecommons.org/licenses/by-sa/4.0/',
  'subject_status': 'metadata_exact_unverified_visual',
  'license_status': 'unverified', 'discovery_only': true,
};

void main() {
  test('exact unlicensed photo pointer is retained without picture and does not stop a drawing', () {
    final id = 'msk-osm-way-42';
    final json = fixture.house('msk', id: id, photo: true);
    final rawPhoto = Map<String,dynamic>.from(json['photo'] as Map);
    rawPhoto.remove('license');
    rawPhoto['page'] = source;
    final house = HouseData.fromJson({...json, 'photo': rawPhoto}, cityId: 'msk');
    expect(house.photo, isNull);
    expect(house.illustration, isNotNull);
    expect(house.illustrationBeta, json['illustration_beta'] == null ? isNull : isNotNull);
    expect(house.photoReference?.page.toString(), source);
    expect(house.photoReference?.published, isFalse);
    for (final bad in ['https://evil.invalid/wiki/File:a.jpg', '$source?token=secret',
      'https://commons.wikimedia.org/wiki/Category:House']) {
      expect(HousePhotoReference.parse({...reference(), 'source_page':bad}),isNull);
    }
    final wrong = HouseData.fromJson({...json, 'city_id': 'bangkok',
      'photo_reference':reference()},cityId:'msk');
    expect(wrong.photoReference,isNull);
  });

  testWidgets('inline link-only source is visible without any additional request or image', (tester) async {
    final calls = <http.Request>[];
    final house = HouseData.fromJson({
      ...fixture.house('msk'), 'photo_reference':reference(),
    },cityId:'msk');
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:PhotoReferencePanel(house:house))));
      await tester.pumpAndSettle();
      expect(find.text('Открыть оригинал'),findsOneWidget);
      expect(find.byType(Image),findsNothing);
      expect(find.text('Метаданные Wiki Loves Monuments · CC BY-SA 4.0 (не лицензия снимка)'), findsOneWidget);
      expect(find.text('Ссылка на источник, снимок не проверен'),findsOneWidget);
      expect(calls,isEmpty);
    },()=>MockClient((r) async {
      calls.add(r);
      return http.Response('',404);
    }));
  });
  test('reviewed site source URL remains visible without asserted rights', () {
    final evidence = ReviewedSiteEvidence.tryParse({
      'scope':'site','relationship':'reviewed_site_match','name':'Место',
      'publisher':'Архив','source_url':'https://example.org/place',
      'checked_at':'2026-12-31','license':'',
    });
    expect(evidence?.source.toString(),'https://example.org/place');
    expect(evidence?.license,isEmpty);
    expect(ReviewedSiteEvidence.tryParse({
      'scope':'site','relationship':'reviewed_site_match','name':'Место',
      'publisher':'Архив','source_url':'http://unsafe.invalid',
      'checked_at':'2026-12-31',
    }),isNull);
  });

}
