import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWasm, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/api/owner_http.dart' show ownerActionsAllowed,accessEpoch,accessEpochIsCurrent;

import 'glass_surface.dart';

/// The part of a photo behind a glass pane that lies at its bottom edge,
/// diffused once instead of in every frame.
class FrostedPhoto extends StatefulWidget {
  const FrostedPhoto({
    super.key,
    required this.image,
    required this.photoHeight,
    required this.inset,
    required this.minTint,
  });

  final ImageProvider image;
  final double photoHeight;

  /// Distance from the pane to the left, right and bottom edges of the photo.
  final double inset;

  /// The same as in the [GlassSurface] this lies under.
  final double minTint;

  /// How many times a photo was diffused since the start.
  @visibleForTesting
  static int renders = 0;

  // CanvasKit and Impeller release the source after rasterization. On native
  // Skia and skwasm, toImageSync can retain the entire source display list.
  @visibleForTesting
  static bool reuseAssetBlurs =
      kIsWeb ? !kIsWasm : ui.ImageFilter.isShaderFilterSupported;

  // The owner gate clears the shared asset-only cache synchronously on revoke.
  static void clearOwnerAssetBlurs() => _FrostedPhotoState._blurs._clear();

  @override
  State<FrostedPhoto> createState() => _FrostedPhotoState();
}

/// One Petersburg feed, at most 20 x 320 x 160 pixels (<4 MiB at RGBA8).
/// Only the finished images are shared. Each mounted card owns its own handle.
class _AssetBlurs with WidgetsBindingObserver {
  final _images = <(String, double, Size, double), ui.Image>{};
  int _users = 0;

  void attach() {
    if (++_users == 1) WidgetsBinding.instance.addObserver(this);
  }

  void detach() {
    if (--_users == 0) {
      WidgetsBinding.instance.removeObserver(this);
      _clear();
    }
  }

  @override
  void didHaveMemoryPressure() => _clear();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) _clear();
  }

  void _clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }

  ui.Image obtain((String, double, Size, double) key, ui.Image Function() render) {
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
      return cached.clone();
    }
    final image = render();
    if (image.width * image.height <= 320 * 160) {
      if (_images.length >= 20) _images.remove(_images.keys.first)!.dispose();
      _images[key] = image.clone();
    }
    return image;
  }
}

class _FrostedPhotoState extends State<FrostedPhoto> {
  static final _blurs = _AssetBlurs();
  final _scopeEpoch = accessEpoch;
  ImageStream? _stream;
  late ImageStreamListener _listener;
  ImageInfo? _photo;
  String? _asset;

  @override
  void initState() {
    super.initState();
    _blurs.attach();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(FrostedPhoto old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _resolve();
  }

  void _resolve() {
    if (!accessEpochIsCurrent(_scopeEpoch)) return;
    final configuration = createLocalImageConfiguration(context);
    final image = widget.image;
    if (image is AssetImage && image.assetName.startsWith('lib/data/photos/') && !ownerActionsAllowed) return;
    final stream = image.resolve(configuration);
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    // A custom bundle can return arbitrary bytes for the same path.
    final asset = ownerActionsAllowed && FrostedPhoto.reuseAssetBlurs &&
            image is AssetImage &&
            image.runtimeType == AssetImage &&
            identical(image.bundle ?? configuration.bundle, rootBundle) &&
            image.keyName.startsWith('lib/data/photos/') &&
            image.keyName.endsWith('.jpg')
        ? image.keyName
        : null;
    _listener = ImageStreamListener(
      (info, _) {
        if (!mounted || !accessEpochIsCurrent(_scopeEpoch)) {info.dispose();return;}
        setState(() {
        _photo?.dispose();
        _photo = info;
        // While a replacement loads, the previous frame still has its own key.
        _asset = asset;
        });
      },
      // The photo itself reports the error.
      onError: (_, _) {},
    );
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _photo?.dispose();
    _frosted?.dispose();
    _blurs.detach();
    super.dispose();
  }

  /// Nothing sharp is left after the blur, so few pixels are enough.
  static const _scale = 0.5;
  ui.Image? _frosted;
  (ui.Image, Size, double)? _frostedKey;

  /// The whole photo, diffused. Kept between paints: a neighbour that moves
  /// can repaint this widget in every frame.
  ui.Image _frost(ui.Image photo, Size size, double sigma) {
    final key = (photo, size, sigma);
    final ready = _frosted;
    if (ready != null && _frostedKey == key) return ready;
    final asset = ownerActionsAllowed && accessEpochIsCurrent(_scopeEpoch) ? _asset : null;
    final frosted = asset == null
        ? _render(photo, size, sigma)
        : _blurs.obtain(
            (asset, _photo!.scale, size, sigma),
            () => _render(photo, size, sigma),
          );
    ready?.dispose();
    _frostedKey = key;
    return _frosted = frosted;
  }

  static ui.Image _render(ui.Image photo, Size size, double sigma) {
    FrostedPhoto.renders++;
    final small = Offset.zero & (size * _scale);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..clipRect(small)
      ..saveLayer(small, Paint()..imageFilter = glassFilter(sigma * _scale));
    paintImage(
      canvas: canvas,
      rect: small,
      image: photo,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(small.width.ceil(), small.height.ceil());
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    if (photo == null) return const SizedBox.expand();
    final setting =
        context.select((AppearanceCubit cubit) => cubit.state.glassTint);
    return CustomPaint(
      painter: _FrostedPainter(
        frost: _frost,
        photo: photo.image,
        photoHeight: widget.photoHeight,
        inset: widget.inset,
        sigma: glassSigma(setting.clamp(widget.minTint, 1.0)),
      ),
    );
  }
}

class _FrostedPainter extends CustomPainter {
  _FrostedPainter({
    required this.frost,
    required this.photo,
    required this.photoHeight,
    required this.inset,
    required this.sigma,
  });

  final ui.Image Function(ui.Image photo, Size size, double sigma) frost;
  final ui.Image photo;
  final double photoHeight;
  final double inset;
  final double sigma;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final whole = Size(size.width + 2 * inset, photoHeight);
    final frosted = frost(photo, whole, sigma);
    canvas.drawImageRect(
      frosted,
      Offset.zero &
          Size(frosted.width.toDouble(), frosted.height.toDouble()),
      Offset(-inset, size.height + inset - photoHeight) & whole,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_FrostedPainter old) =>
      old.photo != photo ||
      old.photoHeight != photoHeight ||
      old.inset != inset ||
      old.sigma != sigma;
}
