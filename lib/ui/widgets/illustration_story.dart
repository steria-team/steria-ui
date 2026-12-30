import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';

/// Shows the prompt that the drawing at [path] was made from.
Future<void> showIllustrationStory(BuildContext context, String path) {
  final story = HouseRepository().illustrationStory(path);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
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
          story.photos == 0
              ? 'Фотографий здания не нашлось, поэтому ИИ опирался на описания.'
              : 'Фотографий, по которым ИИ изучал здание: ${story.photos}.',
          style: text,
        ),
        if (story.unique.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text('Что делает здание узнаваемым', style: heading),
          for (final feature in story.unique)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('• $feature', style: text),
            ),
        ],
        const SizedBox(height: 18),
        const Text('Промпт', style: heading),
        const SizedBox(height: 6),
        SelectableText(story.prompt, style: text),
      ],
    );
  }
}
