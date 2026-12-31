import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'glass_picture_viewer.dart';
import 'steria_motion.dart';

/// Exact on-screen bounds of a media preview, not the bounds of a button.
Rect? pictureOrigin(BuildContext context,{double bottomInset=0}) {
  final box=context.findRenderObject();
  if(box is! RenderBox || !box.hasSize) return null;
  final origin=box.localToGlobal(Offset.zero);
  final size=Size(box.size.width,math.max(0.0,box.size.height-bottomInset));
  final rect=origin & size;
  return rect.isFinite && !rect.isEmpty?rect:null;
}

/// Shows the whole [image] over the page. Two fingers, a double tap or the
/// mouse wheel zoom it; a swipe up or down closes it. The [caption] stays in
/// sight, since a photo needs its credit and a drawing its label.
Future<void> showPicture(
  BuildContext context, {
  required ImageProvider image,
  required String label,
  required WidgetBuilder caption,
  Rect? originRect,
  BoxFit originFit = BoxFit.contain,
}) {
  final morph = Theme.of(context).extension<GlassColors>() != null &&
      originRect != null && originRect.isFinite && !originRect.isEmpty;
  final duration = morph || SteriaMotion.reduced(context)
      ? Duration.zero : const Duration(milliseconds: 250);
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      // The page stays visible while a swipe moves the picture away.
      opaque: false,
      fullscreenDialog: true,
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (_, _, _) =>
          PictureViewer(image: image, label: label, caption: caption,
            originRect: morph ? originRect : null, originFit: originFit),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class PictureViewer extends StatelessWidget {
  const PictureViewer({
    super.key,
    required this.image,
    required this.label,
    required this.caption,
    this.originRect,
    this.originFit = BoxFit.contain,
  });
  final ImageProvider image;
  final String label;
  final WidgetBuilder caption;
  final Rect? originRect;
  final BoxFit originFit;

  @override
  Widget build(BuildContext context) => originRect == null
      ? _ClassicPictureViewer(image: image, label: label, caption: caption)
      : GlassPictureViewer(image: image, label: label, caption: caption,
          originRect: originRect!, originFit: originFit);
}

class _ClassicPictureViewer extends StatefulWidget {
  const _ClassicPictureViewer({required this.image, required this.label, required this.caption});
  final ImageProvider image;
  final String label;
  final WidgetBuilder caption;
  @override
  State<_ClassicPictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<_ClassicPictureViewer>
    with SingleTickerProviderStateMixin {
  static const _maxScale = 6.0;
  static const _doubleTapScale = 2.5;

  /// How far, or how fast, a swipe has to go to close the picture.
  static const _closeDistance = 110.0;
  static const _closeSpeed = 700.0;

  final _view = PictureTransform();
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..addListener(_animate);

  Matrix4Tween? _zoom;
  double _dragFrom = 0;

  /// Distance of a closing swipe.
  final _drag = ValueNotifier<double>(0);

  /// Only a touch that began with one finger on the whole picture can close it.
  bool _dragging = false;
  Offset _tap = Offset.zero;

  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    _view.picture = Size(
      info.image.width.toDouble(),
      info.image.height.toDouble(),
    );
    info.dispose();
  }, onError: (_, _) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _animation.dispose();
    _view.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _animate() {
    final t = Curves.easeOutCubic.transform(_animation.value);
    if (_zoom case final zoom?) {
      _view.value = zoom.transform(t);
    } else {
      _drag.value = _dragFrom * (1 - t);
    }
  }

  void _run() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.value = 1;
      _animate();
    } else {
      _animation.forward(from: 0);
    }
  }

  void _toggleZoom() {
    final scale = _view.scale > 1.01 ? 1.0 : _doubleTapScale;
    // The tapped point stays under the finger.
    final scene = _view.toScene(_tap);
    _zoom = Matrix4Tween(
      begin: _view.value.clone(),
      end: _view.bounded(scale, _tap - scene * scale),
    );
    _run();
  }

  void _start(ScaleStartDetails details) {
    _animation.stop();
    _dragging = details.pointerCount == 1 && _view.scale <= 1.01;
  }

  void _update(ScaleUpdateDetails details) {
    if (!_dragging) return;
    if (details.pointerCount > 1) {
      _dragging = false;
      _return();
    } else {
      _drag.value += details.focalPointDelta.dy;
    }
  }

  void _end(ScaleEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final speed = details.velocity.pixelsPerSecond.dy;
    // A swipe back towards the middle cancels.
    final flung = speed.abs() > _closeSpeed && speed * _drag.value > 0;
    if (flung || _drag.value.abs() > _closeDistance) {
      _close();
    } else {
      _return();
    }
  }

  void _return() {
    if (_drag.value == 0) return;
    _zoom = null;
    _dragFrom = _drag.value;
    _run();
  }

  void _close() => Navigator.maybePop(context);

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ValueListenableBuilder(
                  valueListenable: _drag,
                  builder: (_, drag, _) => ColoredBox(
                    color: Colors.black.withValues(
                      alpha: 1 - math.min(drag.abs() / 400, 0.6),
                    ),
                  ),
                ),
                GestureDetector(
                  onDoubleTapDown: (details) => _tap = details.localPosition,
                  onDoubleTap: _toggleZoom,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      _view.screen = constraints.biggest;
                      return InteractiveViewer(
                        transformationController: _view,
                        minScale: 1,
                        maxScale: _maxScale,
                        onInteractionStart: _start,
                        onInteractionUpdate: _update,
                        onInteractionEnd: _end,
                        child: ValueListenableBuilder(
                          valueListenable: _drag,
                          builder: (_, drag, child) => Transform.translate(
                            offset: Offset(0, drag),
                            child: child,
                          ),
                          child: _picture(),
                        ),
                      );
                    },
                  ),
                ),
                Positioned(
                  left: 16 + insets.left,
                  right: 16 + insets.right,
                  bottom: 16 + insets.bottom,
                  child: widget.caption(context),
                ),
                Positioned(
                  top: 12 + insets.top,
                  right: 16 + insets.right,
                  child: Theme.of(context).extension<GlassColors>() != null
                      ? GlassIconButton(
                          icon: CupertinoIcons.xmark,
                          label: 'Закрыть',
                          onTap: _close,
                        )
                      : Semantics(
                          button: true,
                          label: 'Закрыть',
                          child: Material(
                            color: Colors.black54,
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _close,
                              child: const SizedBox.square(
                                dimension: 46,
                                child: Icon(
                                  CupertinoIcons.xmark,
                                  size: 20,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _picture() => SizedBox.expand(
    child: Image(
      image: widget.image,
      fit: BoxFit.contain,
      semanticLabel: widget.label,
      filterQuality: FilterQuality.medium,
      frameBuilder: (_, child, frame, _) => frame == null
          ? const Center(
              child: CupertinoActivityIndicator(
                radius: 16,
                color: Colors.white,
              ),
            )
          : child,
      errorBuilder: (_, _, _) => const NoPicture('Не удалось загрузить'),
    ),
  );
}

/// Keeps a zoomed picture on the screen: without this one could move the empty
/// bands beside it into view and lose the picture.
class PictureTransform extends TransformationController {
  /// Size of the screen, and of the picture in its own pixels.
  Size screen = Size.zero;
  Size picture = Size.zero;

  double get scale => value.getMaxScaleOnAxis();

  @override
  set value(Matrix4 matrix) {
    final move = matrix.getTranslation();
    super.value = bounded(matrix.getMaxScaleOnAxis(), Offset(move.x, move.y));
  }

  /// The transform closest to [scale] and [move] that shows no more emptiness
  /// than it has to.
  Matrix4 bounded(double scale, Offset move) {
    final shown = picture.isEmpty || screen.isEmpty
        ? screen
        : applyBoxFit(BoxFit.contain, picture, screen).destination;
    double along(double move, double screen, double shown) {
      final middle = screen * (1 - scale) / 2;
      final free = math.max(0.0, (shown * scale - screen) / 2);
      return move.clamp(middle - free, middle + free);
    }

    return Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, scale)
      ..setEntry(0, 3, along(move.dx, screen.width, shown.width))
      ..setEntry(1, 3, along(move.dy, screen.height, shown.height));
  }
}
