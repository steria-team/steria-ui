import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Follow the visible canonical-card controls; never invoke production
/// callbacks or relax the exact identity/payment assertions in each test.
Finder buildingDetailScrollable() {
  final supplement = find.byKey(const ValueKey('building-supplement-body'));
  return supplement.evaluate().isNotEmpty
      ? find.descendant(of: supplement, matching: find.byType(Scrollable)).first
      : find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .hitTestable()
            .first;
}

Future<void> revealBuildingFact(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      180,
      scrollable: buildingDetailScrollable(),
      maxScrolls: 60,
    );
  }
  await Scrollable.ensureVisible(tester.element(target.first), alignment: .4);
  await tester.pumpAndSettle();
}

Future<void> openBuildingSupplement(WidgetTester tester) async {
  final action = find.byKey(const ValueKey('building-sheet-completion'));
  if (find
      .byKey(const ValueKey('building-supplement-body'))
      .evaluate()
      .isNotEmpty)
    return;
  await revealBuildingFact(tester, action);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

Future<void> closeBuildingSupplement(WidgetTester tester) async {
  final back = find.byKey(const ValueKey('building-sheet-step-back'));
  if (back.hitTestable().evaluate().isNotEmpty)
    await tester.tap(back.hitTestable());
  else
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}
