import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'research_provenance.dart';

/// This endpoint may identify a public place inside the contour. A place's
/// identity/use is separate, never inserted into the building's HouseData.
class StoredSiteInfo extends StatelessWidget {
  const StoredSiteInfo({required this.info, required this.scope});
  final String scope;
  final Map<String, dynamic> info;
  @override
  Widget build(BuildContext context) {
    if (info.isEmpty) return const SizedBox.shrink();
    final facts = ResearchFact.parseMap(info);
    final rows = <Widget>[];
    for (final key in const ['name', 'purpose']) {
      final raw = info[key];
      final fact = facts[key];
      if (raw is! Map ||
          raw['value'] is! String ||
          fact?.sourceReported != true ||
          fact!.source == null ||
          fact.source!.scheme != 'https')
        continue;
      rows.addAll([
        const SizedBox(height: 8),
        Text(key == 'name' ? 'Название места' : 'Категория места'),
        Text(raw['value'] as String),
        ResearchProvenance(fact: fact),
      ]);
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            scope == 'organization'
                ? 'Организация в здании'
                : 'Объект в здании',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const Text(
            'Это данные о месте, а не о назначении или истории здания целиком.',
          ),
          ...rows,
        ],
      ),
    );
  }
}

