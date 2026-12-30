import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';

/// A PNG of one pixel.
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

const _label = 'Создано ИИ · примерный вид';

final _house = HouseData.fromJson(const {
  'r_name': 'Дом',
  'r_adress': 'Улица, дом 1',
  'illustration': '/v1/illustration/0a1b',
});

/// Shows [_house] with a backend that gives the [answers] one after another
/// and repeats the last. Null means no connection.
Future<void> _show(
  WidgetTester tester,
  List<int?> answers,
  Future<void> Function(List<Uri> requests) body,
) {
  final requests = <Uri>[];
  final client = MockClient((request) async {
    final status = answers[requests.length.clamp(0, answers.length - 1)];
    requests.add(request.url);
    if (status == null) throw http.ClientException('offline');
    return http.Response.bytes(status == 200 ? _png : const [], status);
  });
  return http.runWithClient(() async {
    await tester.pumpWidget(
        MaterialApp(home: HousePicture(house: _house, height: 260)));
    await tester.pump();
    await body(requests);
  }, () => client);
}

void main() {
  testWidgets('Waits for a drawing and says that an AI made it',
      (tester) async {
    // Losing the network while waiting is not the end.
    await _show(tester, [202, null, 202, 200], (requests) async {
      expect(find.textContaining('ИИ рисует здание'), findsOneWidget);
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      expect(find.text(_label), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 3));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
      await tester.pump(const Duration(minutes: 1));
      expect(requests, hasLength(4));
      expect(requests.toSet().single.toString(),
          '${HouseRepository.baseUrl}/v1/illustration/0a1b');
    });
  });

  for (final (status, text) in [
    (404, 'Фото пока нет'),
    (429, 'Новые рисунки появятся завтра'),
    (502, 'Рисунок не получился'),
    (null, 'Рисунок не получился'),
  ]) {
    testWidgets('Says why there is no drawing: $status', (tester) async {
      await _show(tester, [status], (requests) async {
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        expect(find.text(_label), findsNothing);
        await tester.pump(const Duration(minutes: 1));
        expect(requests, hasLength(1));
      });
    });
  }

  testWidgets('Closing the page stops the questions', (tester) async {
    await _show(tester, [202], (requests) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      expect(requests, hasLength(1));
    });
  });
}
