import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

import 'feature_photo_panel.dart';

import 'package:steriaf/ui/glass/glass_house_morph_route.dart';

import 'package:url_launcher/url_launcher.dart';

/// The metropolises MVP is deliberately data-only. This loader can read one
/// stable feature but cannot submit research, illustrations or paid requests.
class MetropolisHouseLoader extends StatefulWidget {
  const MetropolisHouseLoader({
    super.key,
    required this.seed,
    required this.builder,
    this.deferInitialLoad = false,
  });
  final HouseData seed;
  final bool deferInitialLoad;
  final Widget Function(BuildContext, HouseData, Widget) builder;

  @override
  State<MetropolisHouseLoader> createState() => _MetropolisHouseLoaderState();
}

class _MetropolisHouseLoaderState extends State<MetropolisHouseLoader> {
  late HouseData _house = widget.seed;
  FeatureDetail? _detail;
  int _generation = 0, _polls = 0;
  Timer? _timer;
  bool _pollPaused = false;
  bool _photoBusy = false, _purposeBusy = false;
  bool _loading = true, _failed = false;

  @override
  void initState() {
    super.initState();
    if (!widget.deferInitialLoad) _load();
  }

  bool _arrivalBound = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.deferInitialLoad || _arrivalBound) return;
    _arrivalBound = true;
    final route = ModalRoute.of(context);
    if (route is GlassHouseMorphRoute) {
      route.arrival.then((arrived) {
        if (arrived && mounted) _load();
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  void _applyDetail(FeatureDetail detail) {
    final ready =
        (_detail?.photoLookupRunning == true &&
            detail.photoStatus == 'ready') ||
        (_detail?.purposeLookupRunning == true &&
            detail.purposeStatus == 'ready');
    _timer?.cancel();
    setState(() {
      _house = detail.displayHouse(widget.seed);
      _detail = detail;
      _photoBusy = detail.photoLookupRunning;
      _purposeBusy = detail.purposeLookupRunning;
      _loading = false;
      _failed = false;
      _pollPaused = false;
      if (detail.photoLookupRunning || detail.purposeLookupRunning) {
        if (++_polls <= 100)
          _timer = Timer(const Duration(seconds: 3), () => _load(poll: true));
        else
          _pollPaused = true;
      }
    });
    if (ready) context.read<CityCubit>().notifyFeedChanged();
  }

  Future<void> _load({bool poll = false}) async {
    final cities = context.read<CityCubit>();
    if (!mounted ||
        !cities.enabled ||
        !cities.metropolises ||
        cities.state.id != widget.seed.cityId ||
        widget.seed.featureId == null)
      return;
    final generation = ++_generation;
    setState(() {
      if (!poll) _loading = true;
      _failed = false;
    });
    try {
      final detail = await CityFeatureRepository().detail(
        widget.seed.cityId,
        widget.seed.featureId!,
      );
      if (!mounted ||
          generation != _generation ||
          cities.state.id != widget.seed.cityId ||
          !cities.metropolises)
        return;
      _applyDetail(detail);
    } catch (_) {
      if (!mounted ||
          generation != _generation ||
          cities.state.id != widget.seed.cityId)
        return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cities = context.watch<CityCubit>();
    final metro = cities.cities
        .where((c) => c.id == widget.seed.cityId)
        .firstOrNull;
    final detail = _detail;
    final colors = Theme.of(context).extension<GlassColors>();
    final muted =
        colors?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        const Text(
          'Открытые данные',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        if (metro != null)
          Text(
            metro.coverageLabel,
            key: const ValueKey('metropolis-card-coverage'),
            style: TextStyle(color: muted),
          ),
        if (metro?.coverageNote?.isNotEmpty == true)
          Text(metro!.coverageNote!, style: TextStyle(color: muted)),
        Text(
          metro?.purposeSearchEnabled == true
              ? 'Исторические сведения из указанных источников. Недостающее назначение можно поискать отдельно.'
              : metro?.photoSearchEnabled == true
              ? 'Исторические сведения из указанных источников, не независимая проверка. Поиск исторических сведений ИИ пока недоступен.'
              : 'Данные из указанных источников, не независимая проверка. Поиск ИИ и создание рисунков пока недоступны.',
        ),
        if (metro?.photoSearchEnabled == true && detail != null)
          FeaturePhotoPanel(
            key: const ValueKey('city-photo-lookup'),
            blocked: _purposeBusy,
            onBusy: (value) {
              if (_photoBusy != value) setState(() => _photoBusy = value);
            },
            house: _house,
            detail: detail,
            pollPaused: _pollPaused || _failed,
            onChanged: (value) {
              _polls = 0;
              _applyDetail(value);
            },
          ),
        if (metro?.purposeSearchEnabled == true && detail != null)
          FeaturePhotoPanel(
            key: const ValueKey('city-purpose-lookup'),
            purpose: true,
            house: _house,
            detail: detail,
            blocked: _photoBusy,
            pollPaused: _pollPaused || _failed,
            onBusy: (value) {
              if (_purposeBusy != value) setState(() => _purposeBusy = value);
            },
            onChanged: (value) {
              _polls = 0;
              _applyDetail(value);
            },
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: LinearProgressIndicator(minHeight: 3),
          ),
        if (_failed) ...[
          const Text(
            'Не удалось загрузить сведения. Показаны только ранее доступные данные.',
          ),
          TextButton(onPressed: _load, child: const Text('Повторить проверку')),
        ],
        if (!_loading &&
            !_failed &&
            detail != null &&
            detail.status == 'metadata_only')
          const Text('Дополнительных исторических сведений пока нет.'),
        if (detail != null) ...[
          _ImportedSourceIdentity(info: detail.json['info']),
          _MetropolisSiteInfo(
            info: detail.siteInfo,
            scope: detail.json['site_scope'] == 'organization'
                ? 'organization'
                : 'site',
          ),
        ],
        if (detail != null && detail.sources.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text(
            'Источники',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          for (final source in detail.sources)
            if (_safeSource(source['url']) case final Uri uri)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => launchUrl(uri),
                  child: Text(
                    source['title'] is String &&
                            (source['title'] as String).isNotEmpty
                        ? source['title'] as String
                        : uri.host,
                  ),
                ),
              ),
        ],
        if (_house.lat != null && _house.lon != null)
          Text(
            'Координаты: ${_house.lat!.toStringAsFixed(5)}, ${_house.lon!.toStringAsFixed(5)}',
            style: TextStyle(color: muted, fontSize: 13),
          ),
      ],
    );
    return BlocListener<CityCubit, City>(
      listener: (context, city) {
        if (!cities.enabled ||
            !cities.metropolises ||
            city.id != widget.seed.cityId) {
          _generation++;
          _timer?.cancel();
          if (ModalRoute.of(context)?.isCurrent == true)
            Navigator.maybePop(context);
        }
      },
      child: widget.builder(context, _house, panel),
    );
  }

  static Uri? _safeSource(Object? value) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }
}

/// This endpoint may identify a public place inside the contour. A place's
/// identity/use is separate, never inserted into the building's HouseData.
class _MetropolisSiteInfo extends StatelessWidget {
  const _MetropolisSiteInfo({required this.info, required this.scope});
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

/// A historical source's alternative name/address is not the current map
/// identity. Keep both and label the alternate exactly as reported.
class _ImportedSourceIdentity extends StatelessWidget {
  const _ImportedSourceIdentity({required this.info});
  final Object? info;
  @override
  Widget build(BuildContext context) {
    if (info is! Map) return const SizedBox.shrink();
    final raw = info as Map;
    final facts = ResearchFact.parseMap(raw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final key in const ['imported_name', 'imported_address'])
          if (raw[key] case final Map value)
            if (value['value'] case final String text when text.isNotEmpty)
              if (facts[key]?.sourceReported == true) ...[
                const SizedBox(height: 8),
                Text(
                  key == 'imported_name'
                      ? 'Название по другому источнику'
                      : 'Адрес по другому источнику',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(text),
                ResearchProvenance(fact: facts[key]),
              ],
      ],
    );
  }
}
