import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/browser/browser.dart' as browser;
import 'package:steriaf/ui/version/reload_stub.dart'
    if (dart.library.js_interop) 'package:steriaf/ui/version/reload_web.dart'
    as web_app;

Future<void> _copyLink(BuildContext context, Uri link) async {
  final messenger = ScaffoldMessenger.of(context);
  String message;
  try {
    await Clipboard.setData(ClipboardData(text: link.toString()));
    message = 'Ссылка на здание скопирована';
  } catch (_) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ссылка на здание'),
        content: SelectableText(link.toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    return;
  }
  if (messenger.mounted) {
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }
}

Future<void> shareBuilding(BuildContext context, Uri link) async {
  if (!browser.canShareLink(link)) return _copyLink(context, link);
  try {
    // User gesture opens the operating system share sheet. An aborted or
    // failed share must not silently copy the link without another tap.
    await browser.shareLink(link);
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Ссылка не отправлена'),
          action: SnackBarAction(
            label: 'Копировать',
            onPressed: () => _copyLink(context, link),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

Future<void> openBuildingDirections(BuildContext context, Uri link) async {
  try {
    if (await launchUrl(link, webOnlyWindowName: '_blank')) return;
  } catch (_) {}
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text('Не удалось открыть карту')));
}

typedef PublicCardAction = Future<void> Function(
  BuildContext context,
  Uri link,
);

/// Common actions in both card designs. All effects require an explicit tap.
class BuildingCardActions extends StatelessWidget {
  const BuildingCardActions({
    super.key,
    required this.house,
    this.share = shareBuilding,
    this.directions = openBuildingDirections,
    this.appBase,
  });
  final HouseData house;
  final PublicCardAction share, directions;
  final Uri? appBase;
  @override
  Widget build(BuildContext context) {
    final target = BuildingShareTarget.forHouse(house);
    final base = appBase ?? web_app.appUri;
    final publicBase =
        (base.scheme == 'https' || base.scheme == 'http') &&
            base.host.isNotEmpty
        ? base
        : Uri.parse('https://steria-team.github.io/steria-ui/');
    final shareLink = target?.link(publicBase);
    final route = buildingDirections(house);
    final buttons = [
      OutlinedButton.icon(
        key: const ValueKey('building-share'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(88, 44)),
        onPressed: shareLink == null ? null : () => share(context, shareLink),
        icon: const Icon(Icons.share_outlined),
        label: const Text('Поделиться'),
      ),
      Tooltip(
        message: route == null
            ? house.legacyIdentityAmbiguous
                  ? 'Точное местоположение здания не подтверждено'
                  : 'Координаты пока неизвестны'
            : 'Маршрут в Google Картах до здания',
        child: OutlinedButton.icon(
          key: const ValueKey('building-route'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: route == null ? null : () => directions(context, route),
          icon: const Icon(Icons.directions_outlined),
          label: const Text('Маршрут'),
        ),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 8, runSpacing: 4, children: buttons),
          if (shareLink == null || route == null)
            Text(
              shareLink == null && route == null
                  ? 'Ссылка и точное местоположение пока недоступны.'
                  : shareLink == null
                  ? 'Точная ссылка пока недоступна.'
                  : 'Координаты пока неизвестны.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
