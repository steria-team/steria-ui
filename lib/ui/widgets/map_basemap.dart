import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:http/http.dart' as http;
import 'package:steriaf/bloc/appearance/appearance_state.dart';

import 'map_style_visuals.dart';
import 'osm_tiles.dart';

typedef BasemapSnapshot = ({
  SteriaMapStyle style,
  bool dark,
  bool ready,
  bool failed,
});

/// Optional scoped source injection for fixtures; the app never needs this.
class MapBasemapSources extends InheritedWidget {
  const MapBasemapSources({
    super.key,
    required this.loader,
    required super.child,
  });
  final Future<vt.Style> Function(String asset) loader;
  @override
  bool updateShouldNotify(MapBasemapSources oldWidget) =>
      loader != oldWidget.loader;
}

/// One shared layer for both maps. Loading errors and provider errors both
/// degrade to the existing raster map, without changing saved preferences.
class MapBasemap extends StatefulWidget {
  const MapBasemap({
    super.key,
    required this.style,
    required this.dark,
    required this.legacyDark,
    required this.onSnapshot,
    this.retinaMode = false,
    this.retryGeneration = 0,
    this.loader,
    this.vectorBuilder,
    this.legacyBuilder,
  });
  final SteriaMapStyle style;
  final bool dark, legacyDark, retinaMode;
  final ValueChanged<BasemapSnapshot> onSnapshot;

  /// An explicit retry. Rebuilding, panning and failed tiles never retry the
  /// source bundle. The current raster stays visible while this attempt runs.
  final int retryGeneration;
  // Injection points keep unit/widget tests independent of any external host.
  final Future<vt.Style> Function(String asset)? loader;
  final Widget Function(vt.Style, vt.TileProviders)? vectorBuilder;
  final Widget Function()? legacyBuilder;

  @override
  State<MapBasemap> createState() => _MapBasemapState();
}

class _MapBasemapState extends State<MapBasemap> {
  int _generation = 0;
  vt.Style? _style;
  vt.TileProviders? _providers;
  Timer? _deadline;
  http.Client? _client;
  bool _failed = false;
  bool _keepFallback = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant MapBasemap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style ||
        (widget.style != SteriaMapStyle.osm && oldWidget.dark != widget.dark)) {
      _start();
    } else if (oldWidget.retryGeneration != widget.retryGeneration && _failed) {
      _start(retry: true);
    }
  }

  void _notify(int generation) {
    final snapshot = (
      style: widget.style,
      dark: widget.dark,
      ready: _style != null && !_failed,
      failed: _failed,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) widget.onSnapshot(snapshot);
    });
  }

  void _retireStyle() {
    final old = _style;
    final client = _client;
    _style = null;
    _client = null;
    _providers = null;
    // The old layer has left the widget tree by the end of this frame.
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        old.dispose();
        client?.close();
      });
    } else {
      // A timeout must abort the unfinished TileJSON request as well as stop
      // waiting for its result. BrowserClient.close aborts its active fetches.
      client?.close();
    }
  }

  void _start({bool retry = false}) {
    final generation = ++_generation;
    _deadline?.cancel();
    _retireStyle();
    _failed = false;
    _keepFallback = retry;
    _notify(generation);
    if (widget.style == SteriaMapStyle.osm) return;
    _deadline = Timer(const Duration(seconds: 12), () => _fail(generation));
    unawaited(_load(generation, mapStyleAsset(widget.style, widget.dark)));
  }

  Future<void> _load(int generation, String asset) async {
    vt.Style? style;
    try {
      final loader =
          widget.loader ??
          context.getInheritedWidgetOfExactType<MapBasemapSources>()?.loader;
      // Public map traffic has its own client, with no application session.
      // Keep it for glyphs while ready, and close it on failure or retirement.
      final client = loader == null ? (_client = http.Client()) : null;
      style =
          await (loader?.call(asset) ??
              vt.StyleReader(uri: asset, httpClient: client).read());
      if (!mounted || generation != _generation || _failed) {
        style.dispose();
        return;
      }
      final provider = style.providers['o'];
      if (provider == null) {
        style.dispose();
        _fail(generation);
        return;
      }
      _deadline?.cancel();
      final loaded = style;
      setState(() {
        _keepFallback = false;
        _style = loaded;
        _providers = vt.TileProviders({
          'o': FallbackTileProvider(provider, () => _fail(generation)),
        }, promoteIds: loaded.providers.promoteIds);
      });
      _notify(generation);
    } catch (_) {
      _fail(generation);
    }
  }

  void _fail(int generation) {
    if (!mounted || generation != _generation || _failed) return;
    _deadline?.cancel();
    setState(() {
      _failed = true;
      _retireStyle();
    });
    _notify(generation);
  }

  @override
  void dispose() {
    _generation++;
    _deadline?.cancel();
    _style?.dispose();
    _client?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.style == SteriaMapStyle.osm || _failed || _keepFallback) {
      final tiles =
          widget.legacyBuilder?.call() ??
          OsmTiles(retinaMode: widget.retinaMode);
      return widget.legacyDark
          ? ColorFiltered(colorFilter: darkMapFilter, child: tiles)
          : tiles;
    }
    final style = _style;
    final providers = _providers;
    if (style == null || providers == null) {
      // Do not fetch both sets of tiles before we know the vector map works.
      return const Center(child: CircularProgressIndicator());
    }
    return widget.vectorBuilder?.call(style, providers) ??
        vt.VectorTileLayer(
          theme: style.theme,
          tileProviders: providers,
          rasterSources: style.rasterSources,
          sprites: style.sprites,
          glyphs: style.glyphs,
          // Bake labels with cached geometry; the screen-space pass dropped
          // NYC labels and missed the existing map's web frame budget.
          labelMode: vt.LabelMode.tile,
        );
  }
}

/// Do not take ownership of the delegate; the loaded Style disposes it.
/// Missing/empty or cancelled tiles are normal; only actual errors trigger
/// fallback. The package has already performed its bounded retries.
class FallbackTileProvider extends vt.VectorTileProvider {
  FallbackTileProvider(this.delegate, this.onFailure);
  final vt.VectorTileProvider delegate;
  final VoidCallback onFailure;
  @override
  int get maximumZoom => delegate.maximumZoom;
  @override
  int get minimumZoom => delegate.minimumZoom;
  @override
  String get cacheKey => delegate.cacheKey;
  @override
  bool get cacheBytesToDisk => delegate.cacheBytesToDisk;
  @override
  Future<vt.TileResponse> load(
    vt.TileKey tile, {
    vt.CancellationToken? cancellation,
  }) async {
    final result = await delegate.load(tile, cancellation: cancellation);
    if (result is vt.TileResponseError) onFailure();
    return result;
  }
}

bool basemapReady(BasemapSnapshot? snapshot, SteriaMapStyle style, bool dark) =>
    snapshot != null &&
    snapshot.style == style &&
    snapshot.dark == dark &&
    snapshot.ready;
bool basemapFailed(
  BasemapSnapshot? snapshot,
  SteriaMapStyle style,
  bool dark,
) =>
    snapshot != null &&
    snapshot.style == style &&
    snapshot.dark == dark &&
    snapshot.failed;
const mapStyleUnavailable = 'Новый стиль карты сейчас недоступен';
