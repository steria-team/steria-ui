import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/steria_provider.dart';

void main() {
  testWidgets('Start page renders search controls', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => HouseProvider(),
        child: const SteriaApp(),
      ),
    );

    expect(find.text('Найти'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });
}
