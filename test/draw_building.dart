import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final drawBuilding = find.byKey(const ValueKey('draw-building'));

/// Without a photo: the only button, then the [kind] in the sheet.
Future<void> pickDrawing(WidgetTester tester, String kind) async {
  final button = drawBuilding.evaluate().isEmpty
      ? find.byKey(const ValueKey('picture-choice-more'))
      : drawBuilding;
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  final row = find.byKey(ValueKey('draw-$kind'));
  expect(row, findsOneWidget);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pump();
  await tester.pump();
}
