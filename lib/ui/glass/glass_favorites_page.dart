import 'package:flutter/cupertino.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

class GlassFavoritesPage extends StatelessWidget {
  const GlassFavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return GlassPage(
      title: 'Избранное',
      children: [
        const SizedBox(height: 72),
        GlassSurface(
          blur: false,
          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
          child: Column(
            children: [
              Icon(CupertinoIcons.heart, size: 52, color: colors.accent),
              const SizedBox(height: 16),
              Text(
                'Раздел в разработке',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.label,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Здесь появятся сохранённые дома',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.secondaryLabel, fontSize: 15),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
