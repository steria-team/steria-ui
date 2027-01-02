import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Escape follows Back on an ordinary page. Focused child controls handle
/// the key first; retained pages and key repeats cannot dismiss another route.
/// Map sheets keep their own internal-step and detent precedence.
class RouteEscapeBack extends StatelessWidget {
  const RouteEscapeBack({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    skipTraversal: true,
    onKeyEvent: (_, event) {
      if (event is! KeyDownEvent ||
          event.logicalKey != LogicalKeyboardKey.escape ||
          ModalRoute.of(context)?.isCurrent != true ||
          !Navigator.of(context).canPop()) {
        return KeyEventResult.ignored;
      }
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    },
    child: child,
  );
}
