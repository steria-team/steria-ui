import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'launch.dart';

class _Launcher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override LinkDelegate? get linkDelegate => null;
  @override Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
void main() {
  for(final design in ['glass','classic']) {
    testWidgets('$design signed-in featured share route direct reopen switch cached drawing fullscreen is GET only',(tester) async {
      const id = '46c21a0ced64be76';
      const old = '/v1/illustration/$id';
      final raw = {
        'legacy_id': id,
        'r_name':'Исаакиевский собор',
        'r_adress':'190000, г.Санкт-Петербург, Исаакиевская площадь, дом 4, литера А',
        'lat':59.934087,'lon':30.306124,
        'illustration':'$old?v=2',
        'illustration_beta':'$old/beta?v=beta1',
      };
      expect(HouseData.fromJson(raw).legacyId, id);
      SharedPreferences.setMockInitialValues({'appearance.design':design,'appearance.animations':false,'account.session':'mock-owner'});
      final requests=<http.Request>[];
      final launcher=_Launcher();
      final previous=UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance=launcher;
      addTearDown(()=>UrlLauncherPlatform.instance=previous);
      String? copied;
      final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform,(call) async {
        if(call.method=='Clipboard.setData') copied=(call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(()=>messenger.setMockMethodCallHandler(SystemChannels.platform,null));
      final client=MockClient((r) async {
        requests.add(r);
        expect(r.method,'GET',reason:r.url.toString());
        expect(r.headers['X-Steria-Intent'],isNull);
        if(r.url.path=='/v1/house' || r.url.path=='/v1/house/id/$id') {
          return http.Response.bytes(utf8.encode(jsonEncode(raw)),200,headers:{'content-type':'application/json; charset=utf-8'});
        }
        if(r.url.path==old) return http.Response.bytes(png,200);
        if(r.url.path=='$old/beta') return http.Response('',204);
        return http.Response('',404);
      });
      await http.runWithClient(() async {
        await launch(tester,width:design=='glass'?390:600);
        await tester.tap(find.text('Исаакиевский собор'));
        await tester.pumpAndSettle();
        expect(requests.where((r)=>r.url.path.startsWith(old)),isEmpty);
        final share=find.byKey(const ValueKey('building-share'));
        final route=find.byKey(const ValueKey('building-route'));
        await tester.ensureVisible(share);
        await tester.pumpAndSettle();
        await tester.tap(share);
        await tester.pumpAndSettle();
        expect(BuildingShareTarget.parse(Uri.parse(copied!))?.id,id);
        await tester.ensureVisible(route);
        await tester.pumpAndSettle();
        await tester.tap(route);
        await tester.pumpAndSettle();
        expect(Uri.parse(launcher.urls.single).queryParameters['destination'],'59.934087,30.306124');
        await launch(tester,width:design=='glass'?390:600,address:Uri.parse(copied!));
        expect(requests.where((r)=>r.url.path=='/v1/house/id/$id'),hasLength(1));
        final mode=find.text('ИИ');
        await tester.ensureVisible(mode);
        await tester.pumpAndSettle();
        await tester.tap(mode);
        await tester.pumpAndSettle();
        expect(requests.where((r)=>r.url.path==old),hasLength(1));
        final fullscreen=find.byKey(const ValueKey('open-drawing-viewer'));
        expect(fullscreen,findsOneWidget);
        await tester.tap(fullscreen);
        // Fullscreen image decoding can keep the progress ticker active in
        // widget tests. Advance the route animation, not an unbounded settle.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(PictureViewer),findsOneWidget);
        expect(requests.where((r)=>r.method!='GET'),isEmpty);
        expect(requests.where((r)=>r.url.queryParameters.containsKey('auto_photo')),isEmpty);
        expect(tester.takeException(),isNull);
      },()=>client);
    });
  }
}
