import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/card_completion.dart';
import 'package:url_launcher/url_launcher.dart';

/// Sites that may know this building but do not let the server read their
/// pages. The card only opens a search there, nothing is copied from them.
List<({String title, Uri url})> externalSites(HouseData house) {
  final address = house.address.trim();
  final city = switch (house.cityId) {
    'msk' => (name: 'Москва', twoGis: 'moscow'),
    'spb' => (name: 'Санкт-Петербург', twoGis: 'spb'),
    _ => null,
  };
  if (city == null || !address.contains(RegExp('[0-9]'))) return const [];
  // Mytishchi is in the Moscow catalogue, not Moscow itself. Keep the
  // locality already present in the exact address; never prepend Moscow.
  final query = house.hasMytishchiAddress ? address
      : house.isMytishchi ? 'Мытищи, $address' : '${city.name}, $address';
  // A search by site in Yandex needs no knowledge of the site's own routes.
  Uri yandex(String site) => Uri.https('yandex.ru', '/search/', {
    'text': '$query site:$site',
  });
  return [
    if (house.cityId == 'msk')
      (title: 'MoscowMap', url: yandex('moscowmap.ru')),
    (
      title: '2ГИС',
      url: Uri(
        scheme: 'https',
        host: '2gis.ru',
        pathSegments: [city.twoGis, 'search',
          if (house.hasMytishchiAddress || house.isMytishchi) query else address],
      ),
    ),
    (title: 'Дзен', url: yandex('dzen.ru')),
  ];
}

class ExternalSitesPanel extends StatelessWidget {
  const ExternalSitesPanel({super.key, required this.sites});

  final List<({String title, Uri url})> sites;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('external-sites'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 2),
        child: Semantics(
          header: true,
          child: const Text(
            'Посмотреть на других сайтах',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final site in sites)
            Semantics(
              link: true,
              // The glass button fills the width it is given.
              child: IntrinsicWidth(
                child: CardAction(
                  site.title,
                  () =>
                      launchUrl(site.url, mode: LaunchMode.externalApplication),
                ),
              ),
            ),
        ],
      ),
    ],
  );
}
