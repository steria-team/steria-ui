import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

void main() {
  testWidgets(
    'Research and drawing cats share the character palette; both obey Reduce Motion',
    (tester) async {
      final boundary = GlobalKey();
      Future<Uint8List> frame() async {
        final image =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 1);
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        image.dispose();
        return rgba;
      }

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              disableAnimations: true,
              size: Size(800, 600),
            ),
            child: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: boundary,
                  child: SizedBox(
                    width: 320,
                    height: 500,
                    child: Column(
                      children: [
                        const ResearchDesk(stage: 'research'),
                        const Expanded(
                          child: ConstructionSite(
                            stage: IllustrationStage.studying,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final first = (await tester.runAsync(frame))!;
      await tester.pump(const Duration(seconds: 2));
      final second = (await tester.runAsync(frame))!;
      expect(first, orderedEquals(second));
      // Both actual scenes contain the same distinctive grey-lilac fur,
      // orange safety vest and yellow helmet, not an unrelated emoji.
      for (final color in const [
        Color(0xFFA9A6B4),
        Color(0xFFF08A3C),
        Color(0xFFF6C244),
      ]) {
        bool hasColor(int from, int to) {
          final c = color.toARGB32();
          for (var i = from; i < to; i += 4) {
            if (first[i] == (c >> 16 & 255) &&
                first[i + 1] == (c >> 8 & 255) &&
                first[i + 2] == (c & 255) &&
                first[i + 3] == 255)
              return true;
          }
          return false;
        }

        expect(hasColor(0, 320 * 116 * 4), isTrue);
        expect(hasColor(320 * 200 * 4, first.length), isTrue);
      }
      final preview = Platform.environment['STERIA_CAT_PREVIEW'];
      if (preview != null) {
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
          image.dispose();
          await File(preview).writeAsBytes(bytes);
        });
      }
    },
  );
}
