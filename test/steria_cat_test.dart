import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/steria_progress_caption.dart';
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

        expect(hasColor(0, 320 * 150 * 4), isTrue);
        expect(hasColor(320 * 232 * 4, first.length), isTrue);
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
  for (final width in [320.0, 390.0, 800.0]) {
    for (final dark in [false, true]) {
      testWidgets(
        'Common compact research loading layout: width=$width dark=$dark',
        (tester) async {
          tester.view.physicalSize = Size(width, 600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final boundary = GlobalKey();
          final previewDir = Platform.environment['STERIA_LOADER_PREVIEW_DIR'];
          // Optional visual QA font only; CI does not depend on a system file.
          if (previewDir != null) {
            await tester.runAsync(() async {
              final font = File(
                '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
              );
              final loader = FontLoader('PreviewLoaderFont')
                ..addFont(
                  font.readAsBytes().then(
                    (bytes) => ByteData.sublistView(bytes),
                  ),
                );
              await loader.load();
            });
          }
          ThemeData theme = width == 320
              ? ThemeData(brightness: dark ? Brightness.dark : Brightness.light)
              : glassThemeData(dark ? Brightness.dark : Brightness.light);
          if (previewDir != null)
            theme = theme.copyWith(
              textTheme: theme.textTheme.apply(fontFamily: 'PreviewLoaderFont'),
            );
          Future<void> show(
            String stage, {
            String? label,
            bool pending = false,
            bool active = true,
          }) async {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: Size(width, 600),
                    disableAnimations: true,
                    textScaler: TextScaler.linear(width == 320 ? 1.2 : 1),
                  ),
                  child: Scaffold(
                    body: Center(
                      child: RepaintBoundary(
                        key: boundary,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: ResearchDesk(
                            stage: stage,
                            algorithm: 'managed',
                            label: label,
                            awaitingStart: pending,
                            active: active,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
          }

          await show('', label: 'Отправляю запрос…', pending: true);
          expect(find.text('Отправляю запрос…'), findsOneWidget);
          expect(find.text('Жду подтверждения'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('steria-progress-static-track')),
            findsOneWidget,
          );
          await show('reading_sources');
          expect(find.text('Читаю источники'), findsOneWidget);
          expect(find.text('Карточку можно закрыть'), findsOneWidget);
          expect(find.text('Отправляю запрос…'), findsNothing);
          expect(find.text('Ищу веб-источники'), findsNothing);
          expect(find.byType(SteriaProgressCaption), findsOneWidget);
          for (var i = 0; i < 7; i++) {
            final segment = tester.widget<Container>(
              find.byKey(ValueKey('steria-progress-segment-$i')),
            );
            expect(
              (segment.decoration as BoxDecoration).color,
              i == 2 ? SteriaProgressCaption.progressColor : Colors.white70,
            );
          }
          expect(tester.getSize(find.byType(ResearchDesk)).height, 232);
          if (previewDir != null) {
            await tester.runAsync(() async {
              final image =
                  await (boundary.currentContext!.findRenderObject()
                          as RenderRepaintBoundary)
                      .toImage(pixelRatio: 2);
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!.buffer.asUint8List();
              image.dispose();
              await File(
                '$previewDir/loader-${width.toInt()}-${dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(bytes);
            });
          }
          await show('reading_sources', active: false);
          expect(find.text('Последний известный этап'), findsOneWidget);
          expect(find.text('Читаю источники'), findsOneWidget);
        },
      );
    }
  }
}
