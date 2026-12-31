import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'house_image.dart';
import 'picture_viewer.dart' show PictureTransform;
import 'steria_motion.dart';

/// A single decoded image travels from its exact preview rectangle into the
/// viewer. The route itself is transparent: the small image and backdrop move,
/// not the underlying card, and a pointer can interrupt the settle at any time.
class GlassPictureViewer extends StatefulWidget {
  const GlassPictureViewer({super.key, required this.image, required this.label,
    required this.caption, required this.originRect, required this.originFit});
  final ImageProvider image;
  final String label;
  final WidgetBuilder caption;
  final Rect originRect;
  final BoxFit originFit;
  @override
  State<GlassPictureViewer> createState() => _GlassPictureViewerState();
}

class _PicturePose {
  const _PicturePose(this.clip, this.image, this.backdrop, this.chrome);
  final Rect clip, image;
  final double backdrop, chrome;
  static _PicturePose lerp(_PicturePose a, _PicturePose b, double t) => _PicturePose(
    Rect.lerp(a.clip,b.clip,t)!, Rect.lerp(a.image,b.image,t)!,
    a.backdrop+(b.backdrop-a.backdrop)*t, a.chrome+(b.chrome-a.chrome)*t);
  _PicturePose down(double dy, double screenHeight) {
    final scale = 1-math.min(.32,dy.abs()/math.max(1,screenHeight)*.55);
    Rect move(Rect rect) => Rect.fromCenter(center: rect.center+Offset(0,dy),
      width:rect.width*scale,height:rect.height*scale);
    return _PicturePose(move(clip),move(image),
      backdrop*(1-math.min(.75,dy.abs()/math.max(1,screenHeight)*1.6)), chrome);
  }
}

class _GlassPictureViewerState extends State<GlassPictureViewer> with TickerProviderStateMixin {
  final _view = _ElasticPictureTransform();
  late final _flight = AnimationController(vsync:this,duration:SteriaMotion.transition)..addListener(_tick);
  late final _zoomMotion = AnimationController(vsync:this,duration:SteriaMotion.tapSettle)..addListener(_zoomTick);
  late final ValueNotifier<_PicturePose> _pose;
  _PicturePose? _from, _to, _dragStart;
  Matrix4Tween? _zoomTween;
  bool _zoomSpring=false;
  Size _screen = Size.zero;
  ImageStream? _stream;
  ImageInfo? _info;
  bool _failed=false, _initialized=false, _closing=false, _allowPop=false;
  bool _dragging=false, _cancelled=false, _fling=false, _caught=false;
  double _dragY=0;
  int _epoch=0;
  Offset _tap=Offset.zero;
  Timer? _limit;
  final _pointers=<int>{};

  late final ImageStreamListener _listener = ImageStreamListener((info, _) {
    if (!mounted) { info.dispose(); return; }
    final previous=_info;
    _info=info; _failed=false;
    _view.picture=Size(info.image.width.toDouble(),info.image.height.toDouble());
    if (_initialized && !_dragging && !_closing && !_flight.isAnimating) {
      _pose.value=_full();
    } else if(_initialized && !_dragging && _flight.isAnimating && !_closing) {
      _from=_origin(); _to=_full(); _tick();
    }
    previous?.dispose();
    setState(() {});
  }, onError: (_, _) { if(mounted) setState(()=>_failed=true); });

  Rect get _viewport => Offset.zero & _screen;
  Rect _fit(Rect box, BoxFit fit) {
    final size=_view.picture.isEmpty ? box.size : _view.picture;
    final scale=fit==BoxFit.cover
        ? math.max(box.width/size.width,box.height/size.height)
        : math.min(box.width/size.width,box.height/size.height);
    return Rect.fromCenter(center:box.center,width:size.width*scale,height:size.height*scale);
  }
  _PicturePose _full() => _PicturePose(_viewport,_fit(_viewport,BoxFit.contain),1,1);
  _PicturePose _origin() {
    final box=widget.originRect.overlaps(_viewport) ? widget.originRect : _viewport;
    if (SteriaMotion.reduced(context)) return _PicturePose(_viewport,_fit(_viewport,BoxFit.contain),0,0);
    return _PicturePose(box,_fit(box,widget.originFit),0,0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size=MediaQuery.sizeOf(context);
    final changed=_screen!=size;
    _screen=size; _view.screen=size;
    final stream=widget.image.resolve(createLocalImageConfiguration(context));
    if(stream.key!=_stream?.key) {
      _stream?.removeListener(_listener);
      _stream=stream..addListener(_listener);
    }
    if(!_initialized) {
      _initialized=true;
      _pose=ValueNotifier(_origin());
      WidgetsBinding.instance.addPostFrameCallback((_) { if(mounted && !_dragging && !_closing) _settle(_full()); });
    } else if(changed && !_dragging) {
      _stop();
      _pose.value=_full();
      _view.setExact(Matrix4.identity());
    }
  }
  @override
  void dispose() {
    _limit?.cancel(); _stream?.removeListener(_listener); _info?.dispose();
    _flight.dispose(); _zoomMotion.dispose(); _view.dispose();
    if(_initialized) _pose.dispose();
    super.dispose();
  }
  void _stop() {
    _epoch++; _limit?.cancel(); _flight.stop();
    _closing=false;
  }
  void _tick() {
    if(_from==null || _to==null) return;
    final t=_flight.value.clamp(0.0,1.0).toDouble();
    _pose.value=_PicturePose.lerp(_from!,_to!,_fling?t:SteriaMotion.curve.transform(t));
  }
  void _finish(int epoch, _PicturePose target, bool close) {
    if(!mounted || epoch!=_epoch) return;
    _limit?.cancel(); _flight.stop(); _pose.value=target;
    if(close) {
      _closing=false;
      setState(()=>_allowPop=true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted && epoch==_epoch && _allowPop) Navigator.of(context).pop();
      });
    }
  }
  void _settle(_PicturePose target,{bool close=false,double velocity=0}) {
    _stop();
    if(!close && _pose.value.clip==target.clip && _pose.value.image==target.image &&
        _pose.value.backdrop==target.backdrop && _pose.value.chrome==target.chrome) return;
    _closing=close;
    final epoch=_epoch;
    final reduce=SteriaMotion.reduced(context);
    final current=_pose.value;
    _from=reduce ? _PicturePose(target.clip,target.image,current.backdrop,current.chrome) : current;
    _to=target;
    if(reduce) _pose.value=_from!;
    _fling=!reduce && velocity.abs()>0;
    _flight.value=0;
    _flight.duration=reduce ? SteriaMotion.reducedFade : SteriaMotion.transition;
    final future=_fling
        ? _flight.animateWith(SpringSimulation(SteriaMotion.flingSpring,0,1,
            (velocity.abs()/math.max(120,_screen.height*.4)).clamp(0.0,8.0).toDouble()))
        : _flight.forward(from:0);
    _limit=Timer(const Duration(milliseconds:500),()=>_finish(epoch,target,close));
    future.orCancel.then<void>((_)=>_finish(epoch,target,close),onError:(_){});
  }
  void _close() {
    if(_closing || _allowPop) return;
    _zoomMotion.stop();
    // A zoomed picture returns through the same fitted rectangle, not a
    // scaled copy of the source page. Dismiss is still one explicit action.
    if((_view.scale-1).abs()>.001) {
      final full=_full();
      final shift=_view.value.getTranslation(), scale=_view.scale;
      final r=full.image;
      final image=Rect.fromLTRB(r.left*scale+shift.x,r.top*scale+shift.y,
        r.right*scale+shift.x,r.bottom*scale+shift.y);
      _pose.value=_PicturePose(full.clip,image,full.backdrop,full.chrome);
    }
    _view.setExact(Matrix4.identity());
    _settle(_origin(),close:true);
  }
  void _restore({double velocity=0}) => _settle(_full(),velocity:velocity);
  void _down(PointerDownEvent event) {
    if(_pointers.isEmpty) {
      _cancelled=false;
      if(_flight.isAnimating || _closing || _allowPop) {
        _stop(); _caught=true; if(_allowPop) setState(()=>_allowPop=false);
      }
      _zoomMotion.stop();
    }
    _pointers.add(event.pointer);
    if(_pointers.length>1 && _dragging) { _dragging=false; _restore(); }
  }
  void _up(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    if(_caught && _pointers.isEmpty) {
      _caught=false;
      scheduleMicrotask(() { if(mounted && !_dragging && !_closing && !_flight.isAnimating) _restore(); });
    }
  }
  void _cancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer); _caught=false; _cancelled=true; _dragging=false;
    _restore(); _settleZoom();
  }
  void _start(ScaleStartDetails details) {
    if(details.pointerCount!=1 || _view.scale>1.01) return;
    _stop(); _dragging=true; _dragStart=_pose.value; _dragY=0;
  }
  void _update(ScaleUpdateDetails details) {
    if(!_dragging) return;
    if(details.pointerCount>1) { _dragging=false; _restore(); return; }
    _dragY+=details.focalPointDelta.dy;
    _pose.value=_dragStart!.down(_dragY,_screen.height);
  }
  void _end(ScaleEndDetails details) {
    final wasDragging=_dragging; _dragging=false;
    final velocity=details.velocity.pixelsPerSecond.dy;
    if(wasDragging) {
      final distance=_dragY;
      // Cancellation is a raw event; let it win even when ScaleEnd arrives
      // in the same dispatch as the final pointer.
      scheduleMicrotask(() {
        if(!mounted) return;
        final projected=distance+velocity.clamp(-2000.0,2000.0)*.17;
        if(!_cancelled && projected.abs()>110 && projected*distance>0) {
          _view.setExact(Matrix4.identity());
          _settle(_origin(),close:true,velocity:velocity);
        } else {
          _restore(velocity: _cancelled?0:velocity);
        }
      });
    }
    _settleZoom();
  }
  void _zoomTick() {
    if(_zoomTween case final tween?) _view.setExact(tween.transform(_zoomSpring ? _zoomMotion.value.clamp(0.0,1.0).toDouble() : SteriaMotion.curve.transform(_zoomMotion.value)));
  }
  void _animateZoom(double scale,Offset move,{bool spring=false}) {
    _zoomSpring=spring;
    _zoomTween=Matrix4Tween(begin:_view.value.clone(),end:_view.bounded(scale,move));
    if(SteriaMotion.reduced(context)) { _zoomMotion.value=1; _zoomTick(); }
    else if(spring) { _zoomMotion.value=0; _zoomMotion.animateWith(SpringSimulation(SteriaMotion.flingSpring,0,1,0)); }
    else { _zoomMotion.forward(from:0); }
  }
  void _settleZoom() {
    final scale=_view.scale.clamp(1.0,6.0).toDouble();
    if((scale-_view.scale).abs()<.001) return;
    final center=_screen.center(Offset.zero);
    _animateZoom(scale,center-_view.toScene(center)*scale,spring:true);
  }
  void _toggleZoom() {
    _restore();
    final scale=_view.scale>1.01?1.0:2.5;
    _animateZoom(scale,_tap-_view.toScene(_tap)*scale);
  }
  bool _isFull(_PicturePose pose) => pose.clip==_viewport && pose.image==_full().image && pose.backdrop>=.999 && pose.chrome>=.999;
  Widget _raw({BoxFit fit=BoxFit.contain}) => _info!=null
      ? RawImage(image:_info!.image,fit:fit,filterQuality:FilterQuality.medium)
      : _failed?const NoPicture('Не удалось загрузить'):const Center(
          child: Text('Загрузка фото…',style:TextStyle(color:Colors.white)));
  Widget _flightImage(_PicturePose pose) => Positioned.fromRect(
    rect:pose.clip, child: ClipRect(key:const ValueKey('glass-picture-clip'),child: Stack(clipBehavior:Clip.none,children:[
      Positioned.fromRect(rect:pose.image.shift(-pose.clip.topLeft),
        child: KeyedSubtree(key:const ValueKey('glass-picture-frame'),child:_raw(fit:BoxFit.fill))),
    ])));
  @override
  Widget build(BuildContext context) {
    final insets=MediaQuery.paddingOf(context);
    return PopScope<void>(canPop:_allowPop,onPopInvokedWithResult:(didPop,_){if(!didPop)_close();},
      child: CallbackShortcuts(bindings:{const SingleActivator(LogicalKeyboardKey.escape):_close},
        child:Focus(autofocus:true,child:AnnotatedRegion<SystemUiOverlayStyle>(value:SystemUiOverlayStyle.light,
          child:Material(type:MaterialType.transparency,child:Stack(fit:StackFit.expand,children:[
            ValueListenableBuilder<_PicturePose>(valueListenable:_pose,builder:(_,pose,__)=>ColoredBox(
              color:Colors.black.withValues(alpha:pose.backdrop.clamp(0.0,1.0).toDouble()))),
            Listener(onPointerDown:_down,onPointerUp:_up,onPointerCancel:_cancel,
              child:GestureDetector(onDoubleTapDown:(d)=>_tap=d.localPosition,onDoubleTap:_toggleZoom,
                child:ValueListenableBuilder<_PicturePose>(valueListenable:_pose,
                  builder:(_,pose,child)=>Opacity(opacity:_isFull(pose)?1:0,child:child),
                  child:InteractiveViewer(transformationController:_view,minScale:.70,maxScale:8,
                    boundaryMargin:const EdgeInsets.all(double.infinity),
                    onInteractionStart:_start,onInteractionUpdate:_update,onInteractionEnd:_end,
                    child:SizedBox.expand(child:Semantics(image:true,label:widget.label,child:_raw())))))),
            ValueListenableBuilder<_PicturePose>(valueListenable:_pose,builder:(_,pose,__)=>IgnorePointer(
              child:ExcludeSemantics(child:Stack(fit:StackFit.expand,children:[
                if(!_isFull(pose)) _flightImage(pose),
              ])))),
            Positioned(left:16+insets.left,right:16+insets.right,bottom:16+insets.bottom,
              child:ValueListenableBuilder<_PicturePose>(valueListenable:_pose,builder:(_,pose,child)=>IgnorePointer(
                ignoring:pose.chrome<.8,child:Opacity(opacity:pose.chrome.clamp(0.0,1.0).toDouble(),child:child)),
                child:widget.caption(context))),
            Positioned(top:12+insets.top,right:16+insets.right,child:GlassIconButton(
              icon:CupertinoIcons.xmark,label:'Закрыть',onTap:_close)),
          ]))))));
  }
}

/// InteractiveViewer proposes the transform, but the soft outer zoom is
/// bounded by the same image geometry and settles to 1–6 on release.
class _ElasticPictureTransform extends PictureTransform {
  @override
  set value(Matrix4 matrix) {
    final raw=matrix.getMaxScaleOnAxis();
    final scale=(1+5*SteriaMotion.rubberBand((raw-1)/5,1)).clamp(.72,6.5).toDouble();
    final move=matrix.getTranslation();
    super.value=bounded(scale,Offset(move.x,move.y));
  }
  void setExact(Matrix4 matrix) => super.value=matrix;
}
