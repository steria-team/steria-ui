import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

const aiFoundLabel = 'Найдено ИИ · требует проверки';
const sourceReportedLabel = 'По данным источника · не проверено независимо';

/// Show adjacent to the uncertain field, not just once at the bottom of a
/// card. Verified and legacy facts keep their original presentation.
class ResearchProvenance extends StatelessWidget {
  const ResearchProvenance({super.key, required this.fact});
  final ResearchFact? fact;

  static Widget wrap(ResearchFact? fact, Widget child) =>
      fact?.needsLabel == true
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            child,
            ResearchProvenance(fact: fact),
          ],
        )
      : child;

  @override
  Widget build(BuildContext context) {
    final data = fact;
    if (data == null || !data.needsLabel) return const SizedBox.shrink();
    final colors = Theme.of(context).extension<GlassColors>();
    final color =
        colors?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    final link = colors?.accent ?? Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            data.searchSnippet
                ? 'В выдаче Яндекса · не проверено'
                : data.sourceReported
                ? sourceReportedLabel
                : data.verifiedPurpose
                ? 'Подтверждено источником'
                : aiFoundLabel,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (data.sourceReported && data.precision?.isNotEmpty == true)
            Text(switch (data.precision) {
              'approximate' => 'Точность даты: приблизительно',
              'approximate_or_sentinel' =>
                'Дата приблизительная или условная по источнику',
              'source_text' => 'Дата в формулировке источника',
              'exact' => 'Дата указана источником',
              _ => 'Точность даты определяется источником',
            }, style: TextStyle(color: color, fontSize: 12)),
          if (data.sourceReported &&
              [
                'exact_address_geometry',
                'exact_name_geometry',
                'unique_public_poi_inside',
              ].contains(data.sourceMatch))
            Text(switch (data.sourceMatch) {
              'exact_address_geometry' => 'Сопоставление: адрес и контур',
              'exact_name_geometry' => 'Сопоставление: название и контур',
              _ => 'Сопоставление: публичный объект внутри контура',
            }, style: TextStyle(color: color, fontSize: 12)),
          if ((data.sourceReported || data.verifiedPurpose) &&
              data.sourceLicense?.isNotEmpty == true)
            Text(
              'Лицензия: ${data.sourceLicense}',
              style: TextStyle(color: color, fontSize: 12),
            ),
          if ((data.sourceReported || data.verifiedPurpose) &&
              data.sourceLicenseUrl != null)
            TextButton(
              onPressed: () => launchUrl(data.sourceLicenseUrl!),
              child: const Text('Условия лицензии'),
            ),
          if (data.sourceReported)
            if (data.sourceSnapshot case final DateTime snapshot)
              Text(
                'Снимок: ${snapshot.day}.${snapshot.month}.${snapshot.year}',
                style: TextStyle(color: color, fontSize: 12),
              ),
          if (data.source case final source?)
            Semantics(
              link: true,
              child: TextButton(
                onPressed: () => launchUrl(source),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Источник: ${data.sourceTitle?.isNotEmpty == true ? data.sourceTitle : source.host}',
                  style: TextStyle(color: link, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AiFoundBadge extends StatelessWidget {
  const AiFoundBadge({super.key});
  @override
  Widget build(BuildContext context) => Text(
    aiFoundLabel,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color:
          Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
          Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class SourceReportedBadge extends StatelessWidget {
  const SourceReportedBadge({super.key});
  @override
  Widget build(BuildContext context) => Text(
    'По данным открытых источников',
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color:
          Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
          Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
