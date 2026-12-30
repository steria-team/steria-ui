import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';

import 'samui_examples.dart';

/// The shared read-only catalogue. Rows are built by the very same card
/// widgets as Saint Petersburg; a city with no verified records has examples,
/// not invented history. A failed refresh retains the last confirmed page.
class SamuiFeed extends StatefulWidget {
  const SamuiFeed({super.key, required this.card, this.cityId = 'samui'});
  final String cityId;
  final Widget Function(BuildContext, HouseData) card;
  @override
  State<SamuiFeed> createState() => _SamuiFeedState();
}

class _SamuiFeedState extends State<SamuiFeed> {
  final _repository = CityFeatureRepository();
  late final StreamSubscription<void> _changes;
  List<HouseData>? _houses;
  int? _next, _total;
  bool _busy = true;
  int? _failedOffset;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    final city = context.read<CityCubit>();
    _houses = city.feedCache(widget.cityId);
    _changes = city.feedChanges.listen((_) {
      _fetch();
    });
    _fetch();
  }

  @override
  void dispose() {
    _generation++;
    _changes.cancel();
    super.dispose();
  }

  Future<void> _fetch({int offset = 0}) async {
    if (!mounted) return;
    final city = context.read<CityCubit>();
    if (!city.enabled || city.state.id != widget.cityId) return;
    final generation = ++_generation;
    if (!_busy)
      setState(() {
        _busy = true;
        _failedOffset = null;
      });
    try {
      final page = await _repository.houses(widget.cityId, offset: offset);
      if (!mounted ||
          generation != _generation ||
          city.state.id != widget.cityId)
        return;
      setState(() {
        final items = <String?, HouseData>{
          for (final house
              in (offset == 0 ? <HouseData>[] : _houses ?? <HouseData>[]))
            house.featureId: house,
          for (final house in page.houses) house.featureId: house,
        };
        _houses = items.values.toList();
        city.storeFeed(widget.cityId, _houses!);
        _next = page.nextOffset;
        _total = page.total;
        _busy = false;
        _failedOffset = null;
      });
    } catch (_) {
      if (!mounted ||
          generation != _generation ||
          city.state.id != widget.cityId)
        return;
      setState(() {
        _busy = false;
        _failedOffset = offset;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final houses = _houses;
    final failedOffset = _failedOffset;
    final city = context.watch<CityCubit>().state;
    if (city.id != widget.cityId) return const SizedBox.shrink();
    final metro = city.metropolis;
    final heading = switch (widget.cityId) {
      'msk' => 'Здания Москвы',
      'bangkok' => 'Здания Бангкока',
      _ => 'Здания Самуи',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metro)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  city.coverageLabel,
                  key: const ValueKey('city-coverage'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (city.coverageNote?.isNotEmpty == true)
                  Text(city.coverageNote!),
                if (city.buildingCount != null)
                  Text('Контуров в снимке: ${city.buildingCount}'),
                if (_total != null) Text('Карточек с источниками: $_total'),
                if (city.snapshot case final snapshot?)
                  Text(
                    'Снимок: ${snapshot.day}.${snapshot.month}.${snapshot.year}',
                  ),
                const Text(
                  'Сведения из открытых источников. Поиск ИИ и рисунки пока недоступны.',
                ),
              ],
            ),
          ),
        if (houses?.isNotEmpty == true) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Text(
              heading,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
          for (final house in houses!) widget.card(context, house),
        ],
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(12),
            child: LinearProgressIndicator(),
          ),
        if (failedOffset != null) ...[
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              houses?.isNotEmpty == true
                  ? 'Не удалось обновить базу. Показаны сохранённые сведения.'
                  : metro
                  ? 'Не удалось загрузить базу города. Попробуйте позже.'
                  : 'Не удалось загрузить базу Самуи. Попробуйте позже.',
            ),
          ),
          TextButton(
            onPressed: () => _fetch(offset: failedOffset),
            child: const Text('Повторить'),
          ),
        ] else if (houses != null && houses.isEmpty && !_busy)
          if (metro)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'В каталоге пока нет опубликованных карточек. Выберите контур на карте или попробуйте поиск по названию.',
              ),
            )
          else
            const SamuiExamples(),
        if (_next != null && !_busy && failedOffset == null)
          TextButton(
            key: ValueKey('${widget.cityId}-more'),
            onPressed: () => _fetch(offset: _next!),
            child: const Text('Показать ещё'),
          ),
      ],
    );
  }
}
