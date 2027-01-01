import 'package:steriaf/api/owner_http.dart' show publicGuest;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/house/house.dart';

/// A source pointer, separate from actual media. No additional read is
/// needed: the exact card response carries it. It never fetches image bytes.
class PhotoReferencePanel extends StatelessWidget {
  const PhotoReferencePanel({super.key, required this.house});
  final HouseData house;

  @override
  Widget build(BuildContext context) {
    if (publicGuest) return const SizedBox.shrink();
    final reference = house.photoReference;
    if (reference == null || house.photo?.page == reference.page)
      return const SizedBox.shrink();
    return Column(
      key: const ValueKey('photo-reference-only'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(reference.published
            ? 'Ссылка на опубликованный источник фотографии'
            : 'Ссылка на источник, снимок не проверен'),
        if (reference.title != null) Text(reference.title!),
        TextButton.icon(
          onPressed: () => launchUrl(reference.page,
              mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Открыть оригинал'),
        ),
        if (reference.metadataAttribution != null)
          TextButton(
            onPressed: () => launchUrl(reference.metadataAttribution!,
                mode: LaunchMode.externalApplication),
            child: const Text('Метаданные Wiki Loves Monuments · CC BY-SA 4.0 (не лицензия снимка)'),
          ),
        if (!reference.published)
          const Text('Открытие ссылки не подтверждает права. Изображение в приложении не загружается по этой ссылке.'),
      ],
    );
  }
}
