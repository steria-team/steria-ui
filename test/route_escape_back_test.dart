import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/widgets/route_escape_back.dart';

Widget _page(String title) =>
    RouteEscapeBack(child: Scaffold(body: Text(title)));

void main() {
  testWidgets(
    'Escape works immediately on a pushed page and leaves the root open',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: _page('Home')),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => _page('Page')),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(navigator.currentState!.canPop(), isFalse);
    },
  );

  testWidgets('holding Escape cannot dismiss the newly revealed parent page', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: _page('Home')),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _page('Parent')),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _page('Child')),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(find.text('Child'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Child'), findsNothing);
    expect(find.text('Parent'), findsOneWidget);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Parent'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets(
    'focused controls receive Escape first and route Back respects PopScope',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var consume = true, allowPop = false, localEscapes = 0, refusedPops = 0;
      late StateSetter change;
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: _page('Home')),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => RouteEscapeBack(
            child: StatefulBuilder(
              builder: (context, setState) {
                change = setState;
                return PopScope<void>(
                  canPop: allowPop,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) refusedPops++;
                  },
                  child: Scaffold(
                    body: Focus(
                      onKeyEvent: (_, event) {
                        if (consume &&
                            event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.escape) {
                          localEscapes++;
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextButton(
                        focusNode: focus,
                        onPressed: () {},
                        child: const Text('Focused control'),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(localEscapes, 1);
      expect(refusedPops, 0);
      expect(find.text('Focused control'), findsOneWidget);
      consume = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(refusedPops, 1);
      expect(find.text('Focused control'), findsOneWidget);
      change(() => allowPop = true);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Focused control'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    },
  );
}
