import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart' show glassContentWidth;
import 'catalogue_loading.dart';

/// Only after owner auth while no authoritative city is known. Neutral
/// skeletons have no building identity, media or city lookup of their own.
class InitialCityCatalogueLoading extends StatelessWidget {
  const InitialCityCatalogueLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassColors>() != null;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(glass ? 16 : 0, 12, glass ? 16 : 0, glass ? 110 : 20),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: glass ? glassContentWidth : 560),
            child: const SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StaticLoadingLabel('Загружаю список городов…'),
                  DelayedStaticLoading(
                    reserveSpace: true,
                    child: ExcludeSemantics(
                      child: CatalogueSkeletonCards(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
