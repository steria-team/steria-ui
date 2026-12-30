import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// The tile layer owns its provider and disposes it when it leaves the map.
class OsmTiles extends StatefulWidget {
  const OsmTiles({super.key, this.retinaMode = false});

  final bool retinaMode;

  @override
  State<OsmTiles> createState() => _OsmTilesState();
}

class _OsmTilesState extends State<OsmTiles> {
  final _provider = NetworkTileProvider(silenceExceptions: true);

  @override
  Widget build(BuildContext context) => TileLayer(
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    userAgentPackageName: 'io.github.steria-team.steria-ui',
    maxNativeZoom: 19,
    retinaMode: widget.retinaMode,
    tileProvider: _provider,
    panBuffer: 0,
  );
}
