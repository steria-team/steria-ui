import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:url_launcher/url_launcher.dart';

/// The restriction is the app's licensing policy, not a claim that CC BY-SA
/// forbids every derivative work.
const displayOnlyPhotoNotice =
    'Только оригинал · ИИ недоступен для этой лицензии';

/// Preserve the original photographer, source file page and the separate
/// Creative Commons licence link. Both links are explicit and independently
/// actionable; do not nest links inside a whole-row action.
class PhotoAttribution extends StatelessWidget {
  const PhotoAttribution({super.key, required this.photo, this.style});
  final HousePhoto photo;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        link: true,
        button: true,
        label: 'Оригинал фотографии: ${photo.credit}',
        child: InkWell(
          onTap: () => launchUrl(photo.page),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Оригинал фотографии'),
                Text(photo.credit, style: style),
              ],
            ),
          ),
        ),
      ),
      if (photo.licenseUrl case final link?)
        Semantics(
          link: true,
          child: TextButton(
            key: const ValueKey('photo-license-link'),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => launchUrl(link),
            child: const Text('Условия лицензии'),
          ),
        ),
      if (photo.captureDate case final captureDate?)
        Text('Дата съёмки по источнику: $captureDate',
            style: Theme.of(context).textTheme.bodySmall),
      if (photo.currentAppearanceVerified != null)
        Text(photo.currentAppearanceVerified == true
            ? 'Текущий вид подтверждён по данным источника.'
            : 'Текущий внешний вид не подтверждён.',
            style: Theme.of(context).textTheme.bodySmall),
      if (photo.displayOnly)
        Text(
          'В Steria это фото доступно только для просмотра. Генерация ИИ выключена.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );
}
