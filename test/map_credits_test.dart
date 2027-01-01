import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/widgets/map_credits.dart';

void main() {
  testWidgets('a screen reader does not take the whole map for the sources button', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Stack(children: [
      Positioned.fill(child: ColoredBox(color: Colors.white)),
      Positioned(left: 12, bottom: 12, child: MapCredits(city: 'msk', vector: false, dataset: false)),
    ]))));
    final button = tester.getSemantics(find.bySemanticsLabel('© OpenStreetMap. Все источники карты'));
    expect(button.rect.width, lessThan(250));
    expect(button.rect.height, lessThan(60));
    semantics.dispose();
  });
}
