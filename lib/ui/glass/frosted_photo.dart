import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/appearance/appearance.dart';

import 'glass_surface.dart';

/// The part of a photo behind a glass pane that lies at its bottom edge,
/// diffused once instead of in every frame.
class FrostedPhoto extends StatefulWidget {
  const FrostedPhoto({
    super.key,
    required this.assetPath,
    required this.photoHeight,
    required this.inset,
    required this.minTint,
  });

  final String assetPath;
  final double photoHeight;

  /// Distance from the pane to the left, right and bottom edges of the photo.
  final double inset;

  /// The same as in the [GlassSurface] this lies under.
  final double minTint;

  /// How many times a photo was diffused since the start.
  @visibleForTesting
  static int renders = 0;

  @override
  State<FrostedPhoto> createState() => _FrostedPhotoState();
}

class _FrostedPhotoState extends State<FrostedPhoto> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    (info, _) => setState(() {
      _photo?.dispose();
      _photo = info;
    }),
    // The photo itself reports the error.
    onError: (_, _) {},
  );
  ImageInfo? _photo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(FrostedPhoto old) {
    super.didUpdateWidget(old);
    if (old.assetPath != widget.assetPath) _resolve();
  }

  void _resolve() {
    final stream = AssetImage(widget.assetPath)
        .resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _photo?.dispose();
    _frosted?.dispose();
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
    ready?.dispose();
    _frostedKey = key;
    final frosted = _frosted =
        picture.toImageSync(small.width.ceil(), small.height.ceil());
    picture.dispose();
    return frosted;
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
