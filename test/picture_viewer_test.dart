import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';

import 'launch.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final viewer = find.byType(PictureViewer);

  PictureTransform view(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController! as PictureTransform;

  Future<void> openHouse(WidgetTester tester, {double width = 390}) async {
    await launch(tester, width: width);
    await tester.tap(find.text('Исаакиевский собор'));
    await tester.pumpAndSettle();
  }

  Future<void> openPicture(WidgetTester tester) async {
    await openHouse(tester);
    // The lower part of it is the panel with the text.
    await tester.tapAt(
        tester.getTopLeft(find.byType(HousePicture)) + const Offset(195, 180));
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);
  }

  Future<void> doubleTap(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
  }

  testWidgets('A photo opens whole, with its credit, and the button closes it',
      (tester) async {
    await openPicture(tester);
    expect(
        find.descendant(of: viewer, matching: find.textContaining('CC BY-SA')),
        findsOneWidget);
    final links = find.descendant(of: viewer, matching: find.byType(SteriaPressable));
    final linkWidgets = tester.widgetList<SteriaPressable>(links).where((w) => w.link).toList();
    expect(linkWidgets, isNotEmpty);
    for (final link in linkWidgets) {
      final box = tester.getSize(find.byWidget(link));
      expect(box.height, greaterThanOrEqualTo(44));
      expect(box.width, greaterThanOrEqualTo(44));
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.tap(find.byIcon(CupertinoIcons.xmark));
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
  });

  testWidgets('A double tap zooms and the photo cannot be lost',
      (tester) async {
    await openPicture(tester);
    await doubleTap(tester, const Offset(100, 422));
    expect(view(tester).scale, closeTo(2.5, 0.01));
    // The tapped point has stayed in place.
    expect(view(tester).toScene(const Offset(100, 422)).dx, closeTo(100, 1));

    // Moving a zoomed photo does not close it, and stops at its edge.
    await tester.dragFrom(const Offset(200, 400), const Offset(900, 300));
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);
    expect(view(tester).toScene(Offset.zero).dx, closeTo(0, 0.5));
    expect(view(tester).toScene(const Offset(0, 422)).dy, closeTo(422, 0.5));

    await doubleTap(tester, const Offset(200, 422));
    expect(view(tester).scale, closeTo(1, 0.01));
  });

  testWidgets('Two fingers zoom and do not close', (tester) async {
    await openPicture(tester);
    final a = await tester.startGesture(const Offset(180, 422), pointer: 7);
    final b = await tester.startGesture(const Offset(210, 422), pointer: 8);
    for (var i = 0; i < 6; i++) {
      await a.moveBy(const Offset(-15, 0));
      await b.moveBy(const Offset(15, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);
    expect(view(tester).scale, greaterThan(2));
  });

  testWidgets('A long swipe closes the photo and a short one does not',
      (tester) async {
    await openPicture(tester);
    await tester.timedDragFrom(const Offset(195, 422), const Offset(0, 60),
        const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);
    await tester.timedDragFrom(const Offset(195, 422), const Offset(0, 220),
        const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('A tap on the address copies it: $design', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      final copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text']);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await openHouse(tester, width: 600);
      final address = find.textContaining('Исаакиевская площадь').hitTestable();
      await tester.tap(address.first);
      await tester.pumpAndSettle();
      expect(copied, [contains('Исаакиевская площадь')]);
      expect(find.byKey(const ValueKey('house-copy-address-confirmed')), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('house-copy-address-confirmed')), findsNothing);
    });
  }
}
