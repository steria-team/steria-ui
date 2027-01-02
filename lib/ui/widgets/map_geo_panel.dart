import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/geo_location.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'city_location_icon.dart';
import 'map_geo_controller.dart';
import 'map_home_art.dart';
import 'map_home_landmarks.dart';
import 'press_feedback.dart';
import 'steria_motion.dart';

class MapPositionLayer extends StatelessWidget {
  const MapPositionLayer(this.fix, {super.key, required this.manual});
  final GeoFix fix;
  final bool manual;

  @override
  Widget build(BuildContext context) {
    final color = manual ? const Color(0xffdb7028) : const Color(0xff1682ff);
    return IgnorePointer(
      child: CircleLayer(
        circles: [
          if (!manual && fix.accuracy > 0)
            CircleMarker(
              point: fix.point,
              useRadiusInMeter: true,
              radius: fix.accuracy,
              color: color.withValues(alpha: .14),
              borderStrokeWidth: 1,
              borderColor: color.withValues(alpha: .38),
            ),
          CircleMarker(point: fix.point, radius: 10, color: Colors.black26),
          CircleMarker(
            point: fix.point,
            radius: 7,
            color: color,
            borderStrokeWidth: 2.5,
            borderColor: Colors.white,
          ),
        ],
      ),
    );
  }
}

class MapGeoActions extends StatelessWidget {
  const MapGeoActions(this.geo, {super.key});
  final MapGeoController geo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final tint = glass?.accent ?? theme.colorScheme.primary;
    Widget pill(
      String key,
      String label,
      IconData icon,
      VoidCallback action, {
      bool text = false,
    }) {
      final child = Padding(
        padding: EdgeInsets.symmetric(horizontal: text ? 14 : 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 23, color: tint),
            if (text) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: glass?.label ?? theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
      final content = SteriaPressable(
        key: ValueKey(key),
        label: label,
        onTap: action,
        child: SizedBox(height: 46, child: ExcludeSemantics(child: child)),
      );
      return glass == null
          ? Material(
              elevation: 3,
              shape: const StadiumBorder(),
              color: theme.colorScheme.surface,
              child: content,
            )
          : GlassSurface(radius: 26, minTint: .85, child: content);
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: pill(
            'geo-nearby',
            'Рядом со мной',
            CupertinoIcons.antenna_radiowaves_left_right,
            () => geo.start(search: true),
            text: true,
          ),
        ),
        const SizedBox(width: 10),
        pill(
          'geo-locate',
          'Моё местоположение',
          CupertinoIcons.location_fill,
          geo.start,
        ),
      ],
    );
  }
}

String _inCity(String id) => switch (id) {
  'spb' => 'в Петербурге',
  'msk' => 'в Москве',
  'samui' => 'на Самуи',
  'nyc' => 'в Нью-Йорке',
  'bangkok' => 'в Бангкоке',
  _ => 'в этом городе',
};

String _distance(int meters) =>
    meters % 1000 == 0 && meters > 0 ? '${meters ~/ 1000} км' : '$meters м';

class _RadiusPicker extends StatelessWidget {
  const _RadiusPicker(this.geo, this.tint);
  final MapGeoController geo;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final columns =
              box.maxWidth >= MediaQuery.textScalerOf(context).scale(14) * 18
              ? 4
              : 2;
          return Wrap(
            children: [
              for (final meters in [250, 500, 1000, 2000])
                SizedBox(
                  width: box.maxWidth / columns,
                  child: SteriaPressable(
                    onTap: () {
                      if (geo.radius != meters) geo.load(meters);
                    },
                    semanticSelected: geo.radius == meters,
                    child: Container(
                      alignment: Alignment.center,
                      margin: const EdgeInsets.all(3),
                      constraints: const BoxConstraints(minHeight: 38),
                      decoration: geo.radius == meters
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              color: theme.colorScheme.surface,
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x20000000),
                                  blurRadius: 4,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            )
                          : null,
                      child: Text(
                        _distance(meters),
                        style: TextStyle(
                          color: geo.radius == meters
                              ? tint
                              : theme.colorScheme.onSurface,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class MapGeoPanel extends StatelessWidget {
  const MapGeoPanel(
    this.geo, {
    super.key,
    required this.select,
    required this.useCenter,
    required this.chooseCity,
  });
  final MapGeoController geo;
  final ValueChanged<CityFeature> select;
  final VoidCallback useCenter, chooseCity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint =
        theme.extension<GlassColors>()?.accent ?? theme.colorScheme.primary;
    final hint = theme.colorScheme.onSurfaceVariant;
    final waiting =
        geo.panel == GeoPanel.locating || geo.panel == GeoPanel.loading;
    final city = geo.cities.state;
    final destination = geo.destination;
    final target = destination?.id == 'msk' ? 'Москву' : destination?.name;
    final confirming = geo.panel == GeoPanel.confirm && destination != null;
    final result = geo.result;
    final data = switch (geo.panel) {
      GeoPanel.locating => (
        'Определяем, где вы',
        'Это может занять несколько секунд.',
      ),
      GeoPanel.confirm => (
        'Вы ${_inCity(destination!.id)}?',
        'Сейчас открыта карта ${switch (city.id) {
          'spb' => 'Петербурга',
          'msk' => 'Москвы',
          'nyc' => 'Нью-Йорка',
          'bangkok' => 'Бангкока',
          _ => city.name,
        }}. Переключиться на $target?',
      ),
      GeoPanel.denied => (
        'Геопозиция отключена',
        'Разрешите доступ в настройках сайта или укажите точку на карте.',
      ),
      GeoPanel.help => (
        'Как разрешить доступ',
        'В настройках браузера или приложения разрешите геопозицию для Steria. Проверьте, что службы геолокации на устройстве включены.',
      ),
      GeoPanel.unsupported => (
        'Геопозиция недоступна',
        'Откройте Steria по HTTPS в браузере с поддержкой геопозиции или выберите место вручную.',
      ),
      GeoPanel.timeout || GeoPanel.unavailable => (
        'Не удалось найти вас',
        'Устройство не передало координаты. Попробуйте ещё раз или выберите место на карте.',
      ),
      GeoPanel.outside => (
        'Город не определён',
        'Эта точка может быть за пределами доступных карт. Выберите город вручную.',
      ),
      GeoPanel.approximate => (
        'Примерная позиция',
        'Погрешность — около ${_distance(geo.fix!.accuracy.round())}. Уточните точку для поиска зданий.',
      ),
      GeoPanel.manual => (
        'Укажите точку',
        'Коснитесь карты или выберите её центр.',
      ),
      GeoPanel.loading => ('Ищем здания', 'В радиусе ${_distance(geo.radius)}'),
      GeoPanel.failed => (
        'Не удалось загрузить здания',
        'Проверьте подключение и повторите поиск.',
      ),
      GeoPanel.results => (
        geo.manual ? 'Рядом с точкой' : 'Рядом со мной',
        result!.partial
            ? 'По прямой · показана часть данных'
            : 'Расстояние по прямой',
      ),
      GeoPanel.idle => ('', ''),
    };
    Widget primary(String title, VoidCallback action) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: FilledButton(
        onPressed: action,
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: theme.textTheme.labelLarge?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          minimumSize: const Size.fromHeight(46),
          backgroundColor: const Color(0xff096ee1),
          foregroundColor: Colors.white,
        ),
        child: Text(title, textAlign: TextAlign.center),
      ),
    );
    Widget secondary(String title, VoidCallback action) => TextButton(
      onPressed: action,
      style: TextButton.styleFrom(
        minimumSize: const Size.fromHeight(44),
        foregroundColor: tint,
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
      child: Text(title, textAlign: TextAlign.center),
    );
    final title = Semantics(
      header: true,
      liveRegion: true,
      child: Text(
        data.$1,
        textAlign: confirming ? TextAlign.center : TextAlign.start,
        style: theme.textTheme.titleLarge?.copyWith(
          fontSize: confirming ? 23 : 20,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return Material(
      key: const ValueKey('geo-panel'),
      borderRadius: BorderRadius.circular(28),
      color: theme.brightness == Brightness.light
          ? Colors.white
          : theme.colorScheme.surface,
      shadowColor: const Color(0x30152134),
      elevation: 5,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) > 100) geo.close();
            },
            child: SteriaPressable(
              key: const ValueKey('geo-handle'),
              label: 'Закрыть',
              onTap: geo.close,
              child: SizedBox(
                height: 44,
                width: double.infinity,
                child: Center(
                  child: Container(
                    width: 38,
                    height: 5,
                    decoration: BoxDecoration(
                      color: hint.withValues(alpha: .32),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Flexible(
            child: ListView(
              key: PageStorageKey(('geo', geo.panel, geo.radius, city.id)),
              primary: false,
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              children: [
                if (confirming) ...[
                  Center(child: CityLocationIcon(destination.id)),
                  const SizedBox(height: 8),
                  title,
                ] else
                  Row(
                    children: [
                      if (waiting && !SteriaMotion.reduced(context))
                        const CupertinoActivityIndicator()
                      else
                        Icon(
                          geo.panel == GeoPanel.results
                              ? CupertinoIcons.antenna_radiowaves_left_right
                              : geo.panel == GeoPanel.denied
                              ? CupertinoIcons.location_slash
                              : CupertinoIcons.location_fill,
                          color: tint,
                        ),
                      const SizedBox(width: 10),
                      Expanded(child: title),
                    ],
                  ),
                const SizedBox(height: 4),
                Text(
                  data.$2,
                  textAlign: confirming ? TextAlign.center : TextAlign.start,
                  style: TextStyle(color: hint, fontSize: 15),
                ),
                if (waiting) secondary('Отменить', geo.close),
                if (confirming) ...[
                  primary('Открыть $target', geo.confirm),
                  secondary('Остаться ${_inCity(city.id)}', geo.close),
                ],
                if (geo.panel == GeoPanel.denied ||
                    geo.panel == GeoPanel.unsupported ||
                    geo.panel == GeoPanel.approximate) ...[
                  primary('Указать точку на карте', geo.pick),
                  if (geo.panel == GeoPanel.denied)
                    secondary('Как разрешить доступ', geo.help)
                  else if (geo.panel == GeoPanel.approximate)
                    secondary('Определить ещё раз', geo.retry),
                ],
                if (geo.panel == GeoPanel.help ||
                    geo.panel == GeoPanel.timeout ||
                    geo.panel == GeoPanel.unavailable) ...[
                  primary('Повторить', geo.retry),
                  secondary('Выбрать точку на карте', geo.pick),
                ],
                if (geo.panel == GeoPanel.manual)
                  primary('Искать в центре карты', useCenter),
                if (geo.panel == GeoPanel.outside)
                  primary('Выбрать город', chooseCity),
                if (geo.panel == GeoPanel.failed)
                  primary('Повторить поиск', () => geo.load(geo.radius)),
                if (result != null) ...[
                  const SizedBox(height: 10),
                  _RadiusPicker(geo, tint),
                  if (result.entries.isEmpty) ...[
                    Text(
                      result.partial
                          ? 'В загруженной части нет совпадений.'
                          : 'В радиусе ${_distance(geo.radius)} нет зданий из каталога.',
                    ),
                    if (geo.radius < 2000)
                      primary(
                        'Расширить радиус до ${geo.radius < 1000 ? '1 км' : '2 км'}',
                        () => geo.load(geo.radius < 1000 ? 1000 : 2000),
                      ),
                    secondary('Вернуться к карте', geo.close),
                  ],
                  for (final entry in result.entries)
                    Builder(
                      builder: (context) {
                        final feature = entry.feature;
                        final landmark = mapHomeLandmark(city.id, feature.id);
                        final label = landmark?.title ?? feature.displayTitle;
                        return ListTile(
                          key: ValueKey('nearby-${feature.id}'),
                          contentPadding: EdgeInsets.zero,
                          horizontalTitleGap: 8,
                          leading: SizedBox(
                            width: 40,
                            child: FittedBox(
                              child: MapHomeDrawing(
                                landmark?.art ?? MapHomeArt.house,
                              ),
                            ),
                          ),
                          title: Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle:
                              feature.address.isNotEmpty &&
                                  label != feature.address
                              ? Text(
                                  feature.address,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          trailing: Text(
                            _distance(entry.meters),
                            style: TextStyle(
                              color: tint,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () => select(feature),
                        );
                      },
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
