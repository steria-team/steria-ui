import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/bloc/house/shared_house_repository.dart';
import 'package:steriaf/browser/browser.dart' as browser;

/// Consumed once by the currently selected design's initial navigator. A
/// reload of the original URL opens the exact card again; changing designs
/// after closing it does not reopen a stale route.
class SharedBuildingLaunch {
  SharedBuildingLaunch._(this.target);
  final BuildingShareTarget? target;
  bool _claimed = false;

  static SharedBuildingLaunch? fromUri(Uri uri) =>
      BuildingShareTarget.isIncoming(uri)
      ? SharedBuildingLaunch._(BuildingShareTarget.parse(uri))
      : null;

  static SharedBuildingLaunch forTarget(BuildingShareTarget target) =>
      SharedBuildingLaunch._(target);

  bool claim() {
    if (_claimed) return false;
    _claimed = true;
    return true;
  }

  void close() {
    final address = Uri.base;
    if (!BuildingShareTarget.isIncoming(address)) return;
    // Do not preserve the building invitation after the visitor closes it.
    // Unrelated parameters and the app's normal hash navigation stay intact.
    browser.replaceAddress(
      address.replace(
        queryParameters: {
          for (final entry in address.queryParametersAll.entries)
            if (entry.key != 'building' && entry.key != 'city')
              entry.key: entry.value,
        },
      ),
    );
  }
}

class SharedCityUnavailable implements Exception {
  const SharedCityUnavailable();
}

/// Open only an advertised city. Respect the visitor's city/map rollback
/// preferences: never turn settings on or route to Petersburg as a fallback.
Future<void> chooseSharedBuildingCity(
  CityCubit cities,
  String id, {
  required bool Function() active,
}) async {
  if (id == 'spb' && cities.state.id == id && !cities.awaitingInitialCatalogue) return;
  if (!active() || !cities.enabled) throw const SharedCityUnavailable();
  final catalog = await cities.catalogueForSharedLaunch();
  final target = catalog.where((city) => city.id == id).firstOrNull;
  if (!active() || target == null || !cities.enabled)
    throw const SharedCityUnavailable();
  await cities.choose(target);
  if (!active() || cities.state.id != id) throw const SharedCityUnavailable();
}

/// Sits above the ordinary search shell until the public exact identity is
/// loaded. The normal common card is the success content, not a second card
/// implementation. Unknown ID/network error never opens a neighboring house.
class SharedBuildingPage extends StatefulWidget {
  const SharedBuildingPage({
    super.key,
    required this.launch,
    required this.card,
    this.repository = const SharedHouseRepository(),
  });
  final SharedBuildingLaunch launch;
  final Widget Function(HouseData house) card;
  final SharedHouseRepository repository;

  @override
  State<SharedBuildingPage> createState() => _SharedBuildingPageState();
}

class _SharedBuildingPageState extends State<SharedBuildingPage> {
  late Future<HouseData>? _read = widget.launch.target == null ? null : _load();

  Future<HouseData> _load() async {
    final target = widget.launch.target!;
    final cities = context.read<CityCubit>();
    if (target.city != 'spb' && !cities.enabled ||
        City.isMetropolis(target.city) && !cities.metropolises)
      throw const SharedCityUnavailable();
    // Resolve before changing the selected city, so even a malformed or
    // removed building cannot unexpectedly change city preferences.
    final house = await widget.repository.load(target);
    if (!mounted) throw const SharedCityUnavailable();
    await chooseSharedBuildingCity(cities, target.city, active: () => mounted);
    return house;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) widget.launch.close();
    },
    child: FutureBuilder<HouseData>(
      future: _read,
      builder: (context, snapshot) {
        if (snapshot.data case final house?) return widget.card(house);
        final invalid = widget.launch.target == null;
        final error = snapshot.error;
        final busy =
            !invalid && snapshot.connectionState != ConnectionState.done;
        final title = invalid
            ? 'Некорректная ссылка на здание'
            : busy
            ? 'Открываю здание…'
            : error is SharedHouseNotFound
            ? 'Здание по этой ссылке не найдено'
            : error is SharedCityUnavailable
            ? 'Город сейчас недоступен в настройках'
            : 'Не удалось загрузить здание';
        return Scaffold(
          appBar: AppBar(title: const Text('Здание по ссылке')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (busy) const CircularProgressIndicator(),
                      const SizedBox(height: 18),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!busy && !invalid && error is! SharedHouseNotFound)
                        OutlinedButton(
                          onPressed: () => setState(() => _read = _load()),
                          child: const Text('Повторить'),
                        ),
                      TextButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: const Text('К поиску'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
