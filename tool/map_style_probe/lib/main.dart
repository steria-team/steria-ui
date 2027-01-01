import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:latlong2/latlong.dart';
import 'package:web/web.dart' as web;

void main() => runApp(const MaterialApp(home: Probe()));
class Probe extends StatefulWidget {
  const Probe({super.key});
  @override
  State<Probe> createState() => _ProbeState();
}
class _ProbeState extends State<Probe> {
  vt.Style? _style;
  vt.TileProviders? _providers;
  bool _failed = false;
  final _map = MapController();
  final _raster = Uri.base.queryParameters['mode'] == 'osm';
  final _osm = NetworkTileProvider(silenceExceptions: true);
  @override
  void initState() {
    super.initState();
    state(_raster ? 'osm' : 'loading');
    if (!_raster) unawaited(load());
  }
  void state(String value) => web.document.documentElement?.setAttribute('data-map-state', value);
  void fallback() {
    if (!mounted || _failed) return;
    setState(() => _failed = true);
    state('fallback');
  }
  Future<void> load() async {
    try {
      final style = await vt.StyleReader(uri: 'asset://styles/paper-light.json', logger: const vt.Logger.console()).read();
      if (!mounted) { style.dispose(); return; }
      final provider = style.providers['o'];
      if (provider == null) { style.dispose(); fallback(); return; }
      setState(() {
        _style = style;
        _providers = vt.TileProviders({'o': Observed(provider, fallback)}, promoteIds: style.providers.promoteIds);
      });
      state('vector');
    } catch (_) { fallback(); }
  }
  @override
  void dispose() {
    _style?.dispose();
    _map.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    body: FlutterMap(
      mapController: _map,
      options: const MapOptions(initialCenter: LatLng(59.9343, 30.3351), initialZoom: 16, minZoom: 10, maxZoom: 19),
      children: [
        if (!_failed && _style != null)
          vt.VectorTileLayer(theme: _style!.theme, tileProviders: _providers!, rasterSources: _style!.rasterSources, sprites: _style!.sprites, glyphs: _style!.glyphs, logger: const vt.Logger.console())
        else
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'io.github.steria-team.steria-ui', maxNativeZoom: 19, tileProvider: _osm, panBuffer: 0),
        Align(alignment: Alignment.topCenter, child: ColoredBox(color: Colors.white, child: Text(_raster ? 'OSM baseline' : _failed ? 'Новый стиль карты сейчас недоступен' : _style == null ? 'Loading paper-light' : 'Paper-light'))),
        Align(alignment: Alignment.bottomCenter, child: ColoredBox(color: Colors.white, child: Text(_raster || _failed ? '© OpenStreetMap' : 'OpenFreeMap © OpenMapTiles © OpenStreetMap'))),
      ],
    ),
  );
}

class Observed extends vt.VectorTileProvider {
  Observed(this.delegate, this.failed);
  final vt.VectorTileProvider delegate;
  final VoidCallback failed;
  @override int get maximumZoom => delegate.maximumZoom;
  @override int get minimumZoom => delegate.minimumZoom;
  @override String get cacheKey => delegate.cacheKey;
  @override bool get cacheBytesToDisk => delegate.cacheBytesToDisk;
  @override
  Future<vt.TileResponse> load(vt.TileKey tile, {vt.CancellationToken? cancellation}) async {
    final response = await delegate.load(tile, cancellation: cancellation);
    if (response is vt.TileResponseError) failed();
    return response;
  }
}
