import 'package:flutter/material.dart';
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openBirdLink(BuildContext context, String link) async {
  final u = Uri.tryParse(link);
  if (u == null ||
      u.scheme != 'https' ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty)
    return;
  try {
    if (await launchUrl(u, webOnlyWindowName: '_blank')) return;
  } catch (_) {}
  if (context.mounted)
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Не удалось открыть ссылку')));
}

/// Use the same enabled colour as links in the active Glass or Classic theme.
Color birdLinkColor(BuildContext context) =>
    TextButtonTheme.of(context).style?.foregroundColor?.resolve(const {}) ??
    Theme.of(context).colorScheme.primary;

/// Typography only. The map already owns a single accessible link target.
class EBirdCreditText extends StatelessWidget {
  const EBirdCreditText({super.key, this.fontSize = 13, this.maxLines});
  final double fontSize;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: 'Данные: ',
      children: [
        TextSpan(
          text: 'eBird.org',
          style: TextStyle(
            color: birdLinkColor(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
    style: TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w400,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    maxLines: maxLines,
    overflow: maxLines == null ? TextOverflow.visible : TextOverflow.ellipsis,
  );
}

class EBirdCredit extends StatelessWidget {
  const EBirdCredit({super.key});
  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      textStyle: const TextStyle(fontSize: 13),
    ),
    onPressed: () => openBirdLink(context, 'https://ebird.org/'),
    child: const EBirdCreditText(),
  );
}

class BirdCredit extends StatelessWidget {
  const BirdCredit({super.key, required this.media, this.overlay = false});
  final BirdMedia media;
  final bool overlay;
  @override
  Widget build(BuildContext context) {
    final c = overlay
        ? Colors.white
        : Theme.of(context).colorScheme.onSurfaceVariant;
    Widget link(String title, String uri) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: c,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 3),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 12, height: 1.18),
      ),
      onPressed: () => openBirdLink(context, uri),
      child: Text(title, textAlign: TextAlign.center),
    );
    final dot = Text('·', style: TextStyle(color: c, fontSize: 12));
    final row = Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        link(media.author, media.sourceUrl),
        dot,
        link(media.license, media.licenseUrl),
        dot,
        link(media.source, media.sourceUrl),
      ],
    );
    if (!overlay) return row;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .66),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: row,
      ),
    );
  }
}

class BirdSourcesPage extends StatelessWidget {
  const BirdSourcesPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Источники и лицензии')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Авторы и лицензии указаны у каждой фотографии и записи. Нажмите на имя автора, чтобы открыть оригинал, или на обозначение лицензии, чтобы прочитать её условия.',
          ),
          for (final row in const [
            (
              'eBird • Cornell Lab of Ornithology',
              'Виды, места наблюдения и встречи. Условия использования данных.',
              'https://www.birds.cornell.edu/home/ebird-data-access-terms-of-use/',
            ),
            (
              'iNaturalist',
              'Названия и фотографии с открытыми лицензиями.',
              'https://www.inaturalist.org/pages/terms',
            ),
            (
              'xeno-canto',
              'Песни и позывы птиц. Записи воспроизводятся целиком.',
              'https://xeno-canto.org/about/terms',
            ),
            (
              'Wikimedia Commons',
              'Фотографии. Условия указаны на странице каждого файла.',
              'https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia',
            ),
            (
              'Creative Commons',
              'Условия распространения, авторство и допустимое использование.',
              'https://creativecommons.org/share-your-work/cclicenses/',
            ),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(row.$1),
              subtitle: Text(row.$2),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => openBirdLink(context, row.$3),
            ),
        ],
      ),
    ),
  );
}
