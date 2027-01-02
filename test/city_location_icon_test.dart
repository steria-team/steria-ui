import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/widgets/city_location_icon.dart';

void main() {
  testWidgets(
    'confirmation art repaints for each city and matches SVG colours',
    (tester) async {
      for (final (id, x, y, argb) in const [
        ('spb', 32, 26, 0xffcc8530),
        ('samui', 32, 15, 0xfff1ac36),
        ('msk', 14, 22, 0xff418e85),
        ('bangkok', 32, 32, 0xfff1dfb9),
        ('nyc', 32, 25, 0xfff3d6a4),
        ('unknown', 32, 25, 0),
      ]) {
        await tester.pumpWidget(
          Center(
            child: RepaintBoundary(
              key: const ValueKey('art'),
              child: CityLocationIcon(id),
            ),
          ),
        );
        final box = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('art')),
        );
        expect(box.size, const Size(91, 91 * 52 / 64));
        final pixel = await tester.runAsync(() async {
          final image = await box.toImage(pixelRatio: 2);
          try {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final offset =
                ((y * 182 / 64).floor() * image.width +
                    (x * 182 / 64).floor()) *
                4;
            return (bytes.getUint8(offset + 3) << 24) |
                (bytes.getUint32(offset) >> 8);
          } finally {
            image.dispose();
          }
        });
        expect(pixel, argb, reason: id);
      }
    },
  );
}
