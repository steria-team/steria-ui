import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'research_provenance.dart';

import 'package:steriaf/bloc/house/house.dart';

/// Shows the prompt that the drawing at [path] was made from.
Future<void> showIllustrationStory(BuildContext context, String path) {
  final story = HouseRepository().illustrationStory(path);
  return showSteriaSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: const Text(
                'Как нарисовано',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 12),
            FutureBuilder(
              future: story,
              builder: (context, snapshot) => switch (snapshot) {
                AsyncSnapshot(:final data?) => _Story(data),
                AsyncSnapshot(hasError: true) => const Text(
                  'Не удалось загрузить промпт',
                ),
                _ => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class _Story extends StatelessWidget {
  const _Story(this.story);

  final IllustrationStory story;

  @override
  Widget build(BuildContext context) {
    const heading = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
    const text = TextStyle(fontSize: 16, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          story.geometryOnly
              ? story.approximateGeometry == 'legacy_catalog'
                ? 'Условная иллюстрация, фасад неизвестен. Это не фотография или подтверждённый вид.'
                : 'Иллюстрация по контуру, внешний вид не подтверждён. Это не фотография: фасад и архитектурные детали неизвестны.'
              : story.approximate
              ? 'ИИ по описанию · примерный вид, не фотография и не подтверждённый фасад. Фото не использовались.'
              : story.photos == 0
              ? 'Фотографий здания не нашлось, поэтому ИИ опирался на описания.'
              : 'Фотографий, по которым ИИ изучал здание: ${story.photos}.',
          style: text,
        ),
        if (story.geometryOnly) ...[
          const SizedBox(height: 12),
          Text(switch (story.approximateGeometry) {
            'compact_outline' => 'Основание: компактный контур здания.',
            'elongated_outline' => 'Основание: вытянутый контур здания.',
            'multiple_outline' => 'Основание: несколько частей контура.',
            'legacy_catalog' => 'Основание: запись старого каталога; фасад неизвестен.',
            _ => 'Основание: доступные данные геометрии; фасад неизвестен.',
          }, style: text),
        ],
        if (!story.geometryOnly && story.unique.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            story.approximate
                ? 'Основание примерного вида'
                : 'Что делает здание узнаваемым',
            style: heading,
          ),
          const SizedBox(height: 6),
          Text(story.unique, style: text),
        ],
        const SizedBox(height: 18),
        if (story.approximate && story.sourceFacts.isNotEmpty) ...[
          const Text('Сведения для рисунка', style: heading),
          for (final field in const {
            'name': 'Название',
            'address': 'Адрес',
            'style': 'Стиль',
            'purpose': 'Назначение',
            'original_purpose': 'Первоначальное назначение',
            'architect': 'Архитектор',
            'years': 'Год постройки',
          }.entries)
            if (story.sourceFacts[field.key] case final fact?
                when fact.value?.isNotEmpty == true) ...[
              Text('${field.value}: ${fact.value}', style: text),
              ResearchProvenance(fact: fact),
            ],
          const SizedBox(height: 18),
        ],
        if (story.approximate && !story.geometryOnly && story.sources.isNotEmpty) ...[
          const Text('Источники описания', style: heading),
          for (final link in story.sources)
            TextButton(
              onPressed: () => launchUrl(link),
              child: Text(link.host),
            ),
          const SizedBox(height: 18),
        ],
        const Text('Промпт', style: heading),
        const SizedBox(height: 6),
        SelectableText(story.prompt, style: text),
      ],
    );
  }
}
