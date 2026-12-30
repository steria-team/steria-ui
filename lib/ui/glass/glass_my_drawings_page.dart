import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/ui/widgets/my_drawings.dart';

import 'glass_house_page.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';
import 'glass_route.dart';

/// The drawings that the visitor has asked for, with their progress.
class GlassMyDrawingsPage extends StatelessWidget {
  const GlassMyDrawingsPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    GlassRoute(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      builder: (_) => const GlassMyDrawingsPage(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: MyDrawingsLoader(
          builder: (context, drawings, note, retry) => GlassPage(
            title: myDrawingsTitle,
            onBack: () => Navigator.maybePop(context),
            children: [
              if (drawings != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    myDrawingsNote(drawings),
                    style: TextStyle(
                      color: colors.secondaryLabel,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                for (final drawing in drawings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Pressable(
                      onTap: () async {
                        if (!await selectDrawingCity(context, drawing.house)) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Этот город сейчас недоступен.'),
                              ),
                            );
                          return;
                        }
                        if (context.mounted)
                          GlassHousePage.open(
                            context,
                            drawing.house,
                            drawingFirst: true,
                            approximateFirst: drawing.approximate,
                          );
                      },
                      child: GlassSurface(
                        radius: 26,
                        blur: false,
                        shadow: false,
                        padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                        child: MyDrawingRow(
                          drawing: drawing,
                          color: colors.label,
                          secondaryColor: colors.secondaryLabel,
                          accent: colors.accent,
                        ),
                      ),
                    ),
                  ),
              ] else if (note != null)
                Pressable(
                  onTap: retry,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      note,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.accent, fontSize: 15),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 80),
                  child: CupertinoActivityIndicator(
                    radius: 14,
                    color: colors.label,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
