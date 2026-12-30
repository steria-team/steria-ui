import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/ui/version/time_ago.dart';

import 'launch.dart';

void main() {
  test('Time since the update in words', () {
    final now = DateTime.utc(2026, 12, 30, 12);
    String ago(Duration passed) => timeAgo(now.subtract(passed), now: now);

    expect(ago(const Duration(minutes: -5)), 'только что');
    expect(ago(const Duration(seconds: 59)), 'только что');
    expect(ago(const Duration(minutes: 1)), '1 минуту назад');
    expect(ago(const Duration(minutes: 12)), '12 минут назад');
    expect(ago(const Duration(minutes: 22)), '22 минуты назад');
    expect(ago(const Duration(hours: 1)), '1 час назад');
    expect(ago(const Duration(hours: 21)), '21 час назад');
    expect(ago(const Duration(days: 3)), '3 дня назад');
    expect(ago(const Duration(days: 29)), '29 дней назад');
    expect(ago(const Duration(days: 60)), '2 месяца назад');
    expect(ago(const Duration(days: 364)), '12 месяцев назад');
    expect(ago(const Duration(days: 365)), '1 год назад');
    expect(ago(const Duration(days: 365 * 5)), '5 лет назад');
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: settings show both versions, asked at each opening',
        (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      var requests = 0;
      var online = false;
      final updated = DateTime.now().toUtc().subtract(const Duration(hours: 3));
      final client = MockClient((request) async {
        // The sign-in is not about versions.
        if (request.url.path == '/v1/auth') return http.Response('', 404);
        requests++;
        expect(request.url.path, '/v1/version');
        return online
            ? http.Response(
                json.encode({
                  'version': '7.8.9',
                  'updated_at': updated.toIso8601String(),
                }),
                200)
            : http.Response('', 404);
      });
      await http.runWithClient(() async {
        Future<void> open(String tab) async {
          await tester.tap(find.text(tab).last);
          await tester.pumpAndSettle();
        }

        await launch(tester, width: 600);
        expect(requests, 0);

        await open('Настройки');
        expect(requests, 1);
        expect(find.textContaining('не удалось узнать версию'), findsOneWidget);

        online = true;
        await open('Поиск');
        await open('Настройки');
        expect(requests, 2);
        expect(find.textContaining(appVersion), findsOneWidget);
        expect(find.textContaining('7.8.9'), findsOneWidget);
        expect(find.textContaining('обновлён 3 часа назад'), findsOneWidget);
      }, () => client);
    });
  }
}
