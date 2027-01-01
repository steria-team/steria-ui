import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/glass/glass_app.dart';

/// Follow the new Glass hierarchy; Classic keeps its existing inline controls.
Future<void> openCompactSettingsSection(
  WidgetTester tester,
  String section,
) async {
  if (find.byType(GlassApp).evaluate().isEmpty) return;
  if (const {
    'expenses',
    'automatic',
    'experiments',
    'logs',
    'drawing-stats',
  }.contains(section)) {
    await openCompactSettingsSection(tester, 'management');
  }
  final entry = find.byKey(ValueKey('settings-open-$section'));
  await tapSettingsItem(tester, entry);
}

Future<void> tapSettingsItem(WidgetTester tester, Finder item) async {
  if (item.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      item,
      160,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
  }
  await Scrollable.ensureVisible(tester.element(item), alignment: .5);
  await tester.pumpAndSettle();
  if (item.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      item.hitTestable(),
      100,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.pumpAndSettle();
  }
  expect(item.hitTestable(), findsOneWidget);
  await tester.tap(item.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> returnToSettingsRoot(WidgetTester tester) async {
  if (find.byType(GlassApp).evaluate().isEmpty) return;
  for (var level = 0; level < 5; level++) {
    final back = find.byIcon(CupertinoIcons.chevron_back).hitTestable();
    if (back.evaluate().isEmpty) return;
    await tester.tap(back.last);
    await tester.pumpAndSettle();
  }
  fail('Settings navigation did not return to its root');
}
