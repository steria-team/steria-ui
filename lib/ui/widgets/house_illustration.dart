import 'package:steriaf/api/owner_http.dart' show publicGuest, ownerActionsAllowed, accessEpoch, accessEpochIsCurrent;
import 'press_feedback.dart';
import 'steria_motion.dart';
import 'card_media_stretch.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;


import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/account/sign_in_prompt.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/map_building_cover.dart';
import 'package:steriaf/ui/widgets/illustration_story.dart';
import 'package:steriaf/ui/widgets/unified_building_research.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

/// What the header and the facts of the map card need to know of its picture.
@immutable
class SheetPicture {
  const SheetPicture({this.canDraw = false, this.caption = '', this.path});

  /// «Нарисовать» has something to do: to show a drawing that exists or to
  /// offer a new one. False while the same button is in place of the photo.
  final bool canDraw;

  /// Of the finished drawing on the screen, null for a photo.
  final String? path;
  final String caption;

  @override
  bool operator ==(Object other) => other is SheetPicture &&
      other.canDraw == canDraw && other.caption == caption && other.path == path;
  @override
  int get hashCode => Object.hash(canDraw, caption, path);
}

/// The photo of a building with a switch to a drawing by an AI, or only the
/// drawing when there is no photo. Opening or switching views reads existing
/// drawings; only a separate create action may start paid work.
class HousePicture extends StatefulWidget {
  const HousePicture({
    super.key,
    required this.house,
    required this.height,
    this.emptyHeight,
    this.heroTag,
    this.morph = false,
    this.radius = BorderRadius.zero,
    this.topInset = 12,
    this.bottomInset = 12,
    this.overlap = 0,
    this.panel,
    this.drawingFirst = false,
    this.allowDrawings = true,
    this.allowApproximate = true,
    this.approximateFirst = false,
    this.sheetMode = false,
    this.sheetDrawRequest,
    this.sheetFullSettled,this.onSheetPicture,this.readyDrawings=const {},
  });

  final HouseData house;

  /// Stable height for photo and drawing previews. The full drawing uses
  /// contain and opens at full size through the existing picture viewer.
  final double height;

  /// The height while there is neither a photo nor a drawing to look at.
  final double? emptyHeight;

  /// Set when the photo flies in from a card.
  final String? heroTag;
  final bool morph;
  final BorderRadius radius;

  /// Distances from the edges to the switch and to the label of a drawing.
  final double topInset;
  final double bottomInset;

  /// What follows the picture and hides [overlap] of its lower edge.
  final Widget? panel;
  final double overlap;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst;
  final bool allowDrawings, allowApproximate, approximateFirst;
  /// Supplied only after the map sheet's first full settle; short and middle
  /// never mount a HousePicture or ask its media statuses.
  final bool sheetMode;
  final ValueListenable<int>? sheetDrawRequest;
  final ValueListenable<bool>? sheetFullSettled;
  final ValueChanged<SheetPicture>? onSheetPicture;
  final Map<PictureChoice,Uint8List> readyDrawings;

  @override
  State<HousePicture> createState() => _HousePictureState();
}

class _HousePictureState extends State<HousePicture> with AutomaticKeepAliveClientMixin<HousePicture> {
  @override bool get wantKeepAlive=>widget.sheetMode;
  late String? _betaPath = widget.house.illustrationBeta;
  bool get _hasApproximate =>
      widget.allowApproximate && widget.house.illustrationApproximate != null;
  late PictureChoice _choice =
      widget.approximateFirst && _hasApproximate ||
          (_hasApproximate &&
              widget.house.photo == null &&
              (!widget.drawingFirst ||
                  widget.house.illustration == null && _betaPath == null))
      ? PictureChoice.approximate
      : !widget.allowDrawings
      ? PictureChoice.photo
      : widget.house.photo != null && !widget.drawingFirst
      ? PictureChoice.photo
      : widget.house.illustration != null
      ? PictureChoice.classic
      : _betaPath != null
      ? PictureChoice.beta
      : PictureChoice.photo;

  late final bool _initialPhoto = widget.house.photo != null;
  bool _photoReady=false;
  double _swipeDx=0;
  bool get _glass => Theme.of(context).extension<GlassColors>() != null;
  final _drawn = <PictureChoice>{};
  final _decodedChoices=<PictureChoice>{};
  final _explicitChoices = <PictureChoice>{};
  // Drawings cost money: mount one only after it has been selected. Both
  // variants are read-only views; the server may start their pair after
  // one explicit create action.
  late final Set<PictureChoice> _wanted = {
    _choice,
    // Without a photo every variant is read, free of charge, to show what
    // has already been drawn.
    if (widget.house.photo == null || widget.sheetMode) ..._offered,
  };
  bool _checkedBeta = false;

  Set<PictureChoice> get _offered => {
    if (widget.allowDrawings) ...[
      if (widget.house.illustration != null) PictureChoice.classic,
      if (_betaPath != null) PictureChoice.beta,
    ],
    if (_hasApproximate) PictureChoice.approximate,
  };

  final _progress = <PictureChoice, DrawingProgress>{};
  final _views = <String, GlobalKey<_IllustrationState>>{};

  void _progressed(PictureChoice choice, DrawingProgress progress) {
    if (!mounted) return;
    final news = progress.visible && _progress[choice] != progress;
    setState(() {
      _progress[choice] = progress;
      // Nothing was chosen by hand: show the first drawing there is.
      if (widget.house.photo == null &&
          _explicitChoices.isEmpty &&
          _progress[_choice]?.visible != true &&
          progress.visible) {
        _choice = choice;
      }
    });
    _queueSheetDraw();
    if (!news || choice == PictureChoice.approximate) return;
    // ИИ and ИИ Бета are drawn by one request: read how the other one is.
    for (final other in const [PictureChoice.classic, PictureChoice.beta]) {
      if (other != choice) _views[_path(other)]?.currentState?._catchUp();
    }
  }

  String? _path(PictureChoice choice) => switch (choice) {
    PictureChoice.photo => null,
    PictureChoice.classic => widget.house.illustration,
    PictureChoice.beta => _betaPath,
    PictureChoice.approximate => widget.house.illustrationApproximate,
  };

  /// No photo, no drawing and nobody has asked for one: a single button.
  bool get _inviting {
    if (!ownerActionsAllowed) return false;
    if (widget.house.photo != null || _explicitChoices.isNotEmpty) return false;
    final states = [
      for (final choice in _offered)
        _progress[choice] ?? DrawingProgress.loading,
    ];
    if (states.any((state) => state.visible)) return false;
    return states.every((state) => state != DrawingProgress.trouble) ||
        states.any((state) => state == DrawingProgress.startable);
  }

  List<PictureChoice> get _startable => !ownerActionsAllowed || UnifiedResearchScope.of(context)?.automaticImageActive == true
      ? const [] : [
    for (final choice in _offered)
      if (_progress[choice] == DrawingProgress.startable) choice,
  ];

  /// The kind is chosen after the button. A tap in the sheet is the explicit
  /// request that may start a paid drawing; closing the sheet starts nothing.
  Future<void> _offerDrawing() async {
    if (!ownerActionsAllowed) return;
    final choices = [
      for (final choice in _startable)
        if (!_explicitChoices.contains(choice)) choice,
    ];
    if (choices.isEmpty) return;
    final choice = await showSteriaSheet<PictureChoice>(
      context: context,
      stepTitle: 'Как нарисовать?',stepHasHeading:true,
      builder: (_) => _DrawingKinds(choices: choices,sheetMode:widget.sheetMode),
    );
    if (!ownerActionsAllowed || choice == null || !mounted || !_offered.contains(choice)) return;
    _choose(choice);
    // After the frame that shows the chosen variant: if what it knows has
    // become outdated meanwhile, it reads again and starts nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _choice == choice)
        _views[_path(choice)]?.currentState?._startExplicitDrawing();
    });
  }

  // The bundled home cards predate beta and have no live JSON metadata.
  // Discover the optional path on the first selection of their drawing;
  // old/offline servers simply continue to offer the classic variant.
  Future<void> _discoverBeta() async {
    if (publicGuest || widget.house.cityId != 'spb' ||
        _checkedBeta ||
        _betaPath != null ||
        widget.house.photo?.asset == null ||
        widget.house.illustration == null) {
      return;
    }
    _checkedBeta = true;
    try {
      final house = await HouseRepository().search(widget.house.fullAddress);
      if (mounted &&
          house.illustrationBeta != null &&
          Uri.tryParse(house.illustration ?? '')?.path ==
              Uri.tryParse(widget.house.illustration ?? '')?.path) {
        setState(() => _betaPath = house.illustrationBeta);
      }
    } catch (_) {
      // This optional capability must never break the existing drawing.
    }
  }

  int _handledSheetDraw = 0;
  bool _sheetDrawQueued = false;
  void _queueSheetDraw() {
    if (!ownerActionsAllowed || !widget.sheetMode || _sheetDrawQueued ||
        (widget.sheetDrawRequest?.value ?? 0) <= _handledSheetDraw) return;
    _sheetDrawQueued = true;
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sheetDrawQueued = false;
      if (!mounted || !ownerActionsAllowed || widget.sheetFullSettled?.value != true) return;
      final request = widget.sheetDrawRequest?.value ?? 0;
      if (request <= _handledSheetDraw) return;
      final active = _offered.where((choice)=>_progress[choice]?.visible==true);
      if (active.isNotEmpty && !(_showDrawing && active.contains(_choice))) {
        _handledSheetDraw = request;
        // A ready or running drawing is a read-only selection, never a new POST.
        _choose(active.first,discover:false);
        return;
      }
      if (UnifiedResearchScope.of(context)?.automaticImageActive == true ||
          _offered.any((choice)=>(_progress[choice]??DrawingProgress.loading)==DrawingProgress.loading)) return;
      _handledSheetDraw = request;
      if (_startable.isNotEmpty) unawaited(_offerDrawing());
    });
  }

  @override
  void initState() {
    super.initState();
    if (_choice == PictureChoice.classic) _discoverBeta();
    widget.sheetDrawRequest?.addListener(_queueSheetDraw);
    widget.sheetFullSettled?.addListener(_queueSheetDraw);
    _queueSheetDraw();
  }

  @override
  void dispose() {
    widget.sheetDrawRequest?.removeListener(_queueSheetDraw);
    widget.sheetFullSettled?.removeListener(_queueSheetDraw);
    super.dispose();
  }

  @override
  void didUpdateWidget(HousePicture old) {
    super.didUpdateWidget(old);
    if(old.sheetMode!=widget.sheetMode)updateKeepAlive();
    if(old.sheetDrawRequest!=widget.sheetDrawRequest){
      _handledSheetDraw=0;
      old.sheetDrawRequest?.removeListener(_queueSheetDraw);
      widget.sheetDrawRequest?.addListener(_queueSheetDraw);
    }
    if(old.sheetFullSettled!=widget.sheetFullSettled){
      old.sheetFullSettled?.removeListener(_queueSheetDraw);
      widget.sheetFullSettled?.addListener(_queueSheetDraw);
    }
    if(widget.sheetMode) _wanted.addAll(_offered);
    _queueSheetDraw();
    if(old.house.photo?.asset!=widget.house.photo?.asset || old.house.photo?.url!=widget.house.photo?.url) _photoReady=false;
    if (old.house.illustrationApproximate !=
            widget.house.illustrationApproximate ||
        !_hasApproximate) {
      _wanted.remove(PictureChoice.approximate);
      _drawn.remove(PictureChoice.approximate);
      _decodedChoices.remove(PictureChoice.approximate);
    }
    if (_choice == PictureChoice.approximate && _hasApproximate)
      _wanted.add(_choice);
    if (_choice == PictureChoice.approximate && !_hasApproximate) {
      _choice = PictureChoice.photo;
      _wanted.add(_choice);
    }
    if (_hasApproximate &&
        (widget.approximateFirst && old.house.illustrationApproximate == null ||
            widget.house.photo == null &&
                (widget.house.illustration == null &&
                        widget.house.illustrationBeta == null ||
                    !widget.drawingFirst &&
                        old.house.illustrationApproximate == null &&
                        !_explicitChoices.contains(_choice)))) {
      _choice = PictureChoice.approximate;
      _wanted.add(_choice);
    }
    if (old.house.photo == null &&
        widget.house.photo != null &&
        _explicitChoices.isEmpty &&
        !widget.approximateFirst &&
        !widget.drawingFirst &&
        _progress[_choice]?.visible != true) {
      // The photo has been found meanwhile.
      _choice = PictureChoice.photo;
      _wanted.add(_choice);
    }
    if (widget.house.photo == null || widget.sheetMode) _wanted.addAll(_offered);
    if (widget.house.cityId == 'spb') return;
    if (!widget.allowDrawings && _choice != PictureChoice.approximate) {
      _wanted.clear();
      _wanted.add(PictureChoice.photo);
      _choice = PictureChoice.photo;
    }
    _betaPath = widget.house.illustrationBeta;
    if (old.house.illustration != widget.house.illustration) {
      _wanted.remove(PictureChoice.classic);
      _drawn.remove(PictureChoice.classic);
      _decodedChoices.remove(PictureChoice.classic);
    }
    if (old.house.illustrationBeta != _betaPath) {
      _wanted.remove(PictureChoice.beta);
      _drawn.remove(PictureChoice.beta);
      _decodedChoices.remove(PictureChoice.beta);
    }
    // New research may add photos and generation capabilities. Keep the
    // photo selected until the user explicitly selects a drawing.
    if (!_wanted.contains(_choice)) {
      _choice = PictureChoice.photo;
      _wanted.add(_choice);
    }
    if (widget.house.photo == null || widget.sheetMode) _wanted.addAll(_offered);
    _progress.removeWhere((choice, _) => !_wanted.contains(choice));
  }

  bool get _showDrawing =>
      !_inviting &&
      (_choice == PictureChoice.approximate && _hasApproximate ||
          _choice != PictureChoice.photo);

  void _choose(PictureChoice choice, {bool discover=true}) {
    if (choice == PictureChoice.approximate && !_hasApproximate) return;
    setState(() {
      _choice = choice;
      _explicitChoices.add(choice);
      _wanted.add(choice);
    });
    if (discover && choice == PictureChoice.classic) _discoverBeta();
  }

  List<PictureChoice> get _readyChoices => [
    if (_photoReady && widget.house.photo!=null) PictureChoice.photo,
    for(final choice in _offered) if(_progress[choice]==DrawingProgress.ready && _decodedChoices.contains(choice)) choice,
  ];
  void _swipeEnd(DragEndDetails event) {
    final choices=_readyChoices;
    final index=choices.indexOf(_choice);
    final projected=_swipeDx+event.velocity.pixelsPerSecond.dx.clamp(-1400.0,1400.0)*.14;
    _swipeDx=0;
    if(index<0 || projected.abs()<48) return;
    final next=index+(projected<0?1:-1);
    if(next>=0 && next<choices.length) _choose(choices[next],discover:false);
  }
  void _readyPhoto(HousePhoto? value) {
    if(!mounted || (!_glass&&!widget.sheetMode) || _photoReady || value==null || widget.house.photo?.asset!=value.asset || widget.house.photo?.url!=value.url) return;
    setState(()=>_photoReady=true);
  }
  Widget _mediaStretch(Widget child) {
    final stretch=CardMediaStretch.maybeOf(context);
    if(!_glass || stretch==null) return child;
    return ValueListenableBuilder<double>(valueListenable:stretch,child:child,
      builder:(_,scale,child)=>Transform.scale(scale:scale.clamp(1.0,1.12).toDouble(),alignment:Alignment.bottomCenter,child:child));
  }
  Widget _showVariant(PictureChoice choice, bool visible,Widget child) {
    if(!_glass) return Visibility(key:ValueKey(choice),visible:visible,maintainState:true,child:child);
    return _MediaVariantFade(key:ValueKey(choice),visible:visible,child:child);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(
    builder: (context, constraints) {
      if(widget.sheetMode){
        _reportSheetPicture();
        return SizedBox(height:widget.height,child:_picture(context,widget.height));
      }
      // The whole square, unless the screen is too low for it.
      final whole = math.min(
        constraints.maxWidth + widget.overlap,
        MediaQuery.sizeOf(context).height * 0.62,
      );
      return TweenAnimationBuilder<double>(
        tween: Tween(
          end: _glass ? (_initialPhoto ? widget.height : widget.emptyHeight ?? widget.height)
              : widget.house.photo != null
              ? widget.height
              : _drawn.isNotEmpty
              ? math.max(whole, widget.height)
              : widget.house.photo == null &&
                    !_showDrawing
              ? widget.emptyHeight ?? widget.height
              : widget.height,
        ),
        duration: _glass || SteriaMotion.reduced(context) ? Duration.zero : const Duration(milliseconds:400),
        curve: Curves.easeInOut,
        builder: (context, height, panel) => Stack(
          children: [
            SizedBox(height: height, child: _picture(context, height)),
            if (panel != null)
              Padding(
                padding: EdgeInsets.only(top: height - widget.overlap),
                child: panel,
              ),
          ],
        ),
        child: widget.panel,
      );
    },
  );
  }

  SheetPicture? _reported;
  void _reportSheetPicture() {
    final report=widget.onSheetPicture;
    if(report==null)return;
    final ready=_showDrawing&&_progress[_choice]==DrawingProgress.ready;
    final fresh=_startable.any((choice)=>!_explicitChoices.contains(choice));
    final other=!_showDrawing&&widget.house.photo!=null&&_offered.any((choice)=>_progress[choice]?.visible==true);
    final next=SheetPicture(canDraw:ownerActionsAllowed&&!_inviting&&(fresh||other),path:ready?_path(_choice):null,
      caption:!ready?'':drawingCaption(widget.house,_choice));
    if(next==_reported)return;
    _reported=next;
    WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)report(next);});
  }

  Widget _picture(BuildContext context, double height) {
    final photo = widget.house.photo;
    final paths = <PictureChoice, String>{
      if (widget.allowDrawings)
        if (widget.house.illustration case final classic?)
          PictureChoice.classic: classic,
      if (widget.allowDrawings)
        if (_betaPath case final beta?) PictureChoice.beta: beta,
      if (_hasApproximate)
        PictureChoice.approximate: widget.house.illustrationApproximate!,
    };
    final inviting = _inviting;
    final startable = _startable;
    final choices = [
      if (photo != null) PictureChoice.photo,
      if (photo != null && !widget.sheetMode)
        ...paths.keys
      else if (!inviting || photo != null)
        // Without a photo only what there is to see. The rest is behind «Ещё».
        for (final choice in paths.keys)
          if (choice == _choice ||
              _explicitChoices.contains(choice) ||
              _progress[choice]?.visible == true)
            choice,
    ];
    final more = (photo == null && !inviting || widget.sheetMode && photo != null && choices.length > 1) &&
        startable.any((choice) => !choices.contains(choice));
    final selectedProgress=_progress[_choice]??DrawingProgress.loading;
    final sheetProgress=widget.sheetMode&&_showDrawing&&(selectedProgress==DrawingProgress.running||selectedProgress==DrawingProgress.loading);
    final image = ClipRRect(
      borderRadius: widget.radius,
      child: HouseImage(photo: photo, height: height,onReady:()=>_readyPhoto(photo)),
    );
    final stack = Stack(
      children: [
        if (widget.morph &&
            widget.heroTag != null &&
            photo != null &&
            !_showDrawing)
          _mediaStretch(GlassHousePhotoHero(
            identity: widget.heroTag,
            photo: photo,
            radius: widget.radius,
            height: height,
            onReady:()=>_readyPhoto(photo),
          ))
        else if (photo != null &&
            !_showDrawing &&
            houseMorphEnabled(context, widget.heroTag))
          _mediaStretch(Hero(
            tag: widget.heroTag!,
            transitionOnUserGestures: true,
            child: image,
          ))
        else if (photo == null && publicGuest)
          const ColoredBox(color: Color(0xFF8E9AA8), child: NoPicture('Фото пока не опубликовано'))
        else if (photo == null)
          _DrawingInvitation(
            radius: widget.radius,
            topInset: widget.topInset,
            bottomInset: widget.bottomInset,sheetMode:widget.sheetMode,
            checking:
                inviting &&
                startable.isEmpty &&
                _offered.any(
                  (choice) =>
                      (_progress[choice] ?? DrawingProgress.loading) ==
                      DrawingProgress.loading,
                ),
            notice: !widget.allowDrawings && !widget.allowApproximate
                ? 'Рисование пока недоступно для этого города.'
                : (widget.allowApproximate
                      ? widget.house.approximateAvailabilityNotice
                      : null) ??
                    (_offered.isEmpty
                        ? null
                        : 'Для рисунка пока недостаточно сведений.'),
            onDraw: inviting && startable.isNotEmpty ? _offerDrawing : null,
          )
        else
          _mediaStretch(image),
        // Over the photo and not around it, so that the flight from a card
        // stays as it was.
        if (photo != null && !_showDrawing)
          Positioned.fill(
            child: GlassHouseMorphReveal(
              identity: widget.morph ? widget.heroTag : null,
              revealStart: .82,
              child: _OpenPicture(
                image: houseImage(photo),
                originFit:BoxFit.cover,
                label: 'Фото: ${widget.house.name}',
                caption: (_) => Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      SteriaPressable(
                        onTap: () => launchUrl(photo.page), link: true,
                        scale: 1, highlight: true,
                        child: _Label('Фото: ${photo.credit}', action: true),
                      ),
                      if (photo.licenseUrl case final link?)
                        SteriaPressable(
                          onTap: () => launchUrl(link), link: true,
                          scale: 1, highlight: true,
                          child: _Label('Условия лицензии', action: true),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        for (final entry in paths.entries)
          if (_wanted.contains(entry.key))
            _showVariant(entry.key,_showDrawing && _choice==entry.key,ClipRRect(
                borderRadius: widget.radius,
                child: _Illustration(
                  // A new path is another drawing with a state of its own.
                  key: _views.putIfAbsent(
                    entry.value,
                    () => GlobalKey<_IllustrationState>(),
                  ),
                  house: widget.house,
                  path: entry.value,
                  beta: entry.key == PictureChoice.beta,
                  approximate: entry.key == PictureChoice.approximate,
                  approximateAvailable:
                      widget.house.illustrationApproximateAvailable,
                  showChoiceSwitch: choices.length > 1 || more,
                  visible: _showDrawing && _choice == entry.key,
                  paired:
                      paths.containsKey(PictureChoice.classic) &&
                      paths.containsKey(PictureChoice.beta),
                  height: height,
                  topInset:
                      widget.topInset +
                      (entry.key == PictureChoice.approximate &&
                              choices.length > 2 &&
                              MediaQuery.sizeOf(context).width < 465
                          ? 48
                          : 0),
                  bottomInset: widget.bottomInset,
                  overlap: widget.overlap,
                  onDrawn: () => setState(() => _drawn.add(entry.key)),
                  onDecoded:(ready){if(mounted && _decodedChoices.contains(entry.key)!=ready) setState((){if(ready)_decodedChoices.add(entry.key);else _decodedChoices.remove(entry.key);});},
                  onProgress: (progress) => _progressed(entry.key, progress),sheetMode:widget.sheetMode,
                  readGate: widget.sheetFullSettled,
                  known: widget.readyDrawings[entry.key],
                ),
              )),
        if (!sheetProgress && (choices.length > 1 || more))
          Positioned(
            top: widget.sheetMode ? null : widget.topInset,
            bottom: widget.sheetMode ? widget.bottomInset : null,
            left: (widget.sheetMode ? 16 : 64) + MediaQuery.paddingOf(context).left,
            right: 16 + MediaQuery.paddingOf(context).right,
            child: Align(
              alignment: widget.sheetMode?Alignment.center:Alignment.centerRight,
              child: Builder(
                builder: (context) {
                  final control = GlassHouseMorphReveal(
                    identity: widget.morph ? widget.heroTag : null,
                    revealStart: .82,
                    child: HousePictureSwitch(
                      choices: choices,
                      selected: _choice,
                      onChanged: _choose,
                      onMore: more ? _offerDrawing : null,
                      horizontalScroll: widget.sheetMode,
                      moreLabel: 'Ещё',
                    ),
                  );
                  // New full-size accessible controls wrap on narrow screens
                  // instead of becoming tiny targets in a scaled-down row.
                  return ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: control,
                  );
                },
              ),
            ),
          ),
      ],
    );
    final canSwipe=(_glass||widget.sheetMode) && _readyChoices.length>1 && _readyChoices.contains(_choice);
    return canSwipe ? GestureDetector(
      key:const ValueKey('ready-picture-swipe'),
      excludeFromSemantics:true,
      onHorizontalDragStart:(_)=>_swipeDx=0,
      onHorizontalDragUpdate:(event)=>_swipeDx+=event.delta.dx,
      onHorizontalDragEnd:_swipeEnd,onHorizontalDragCancel:()=>_swipeDx=0,
      child:stack,
    ):stack;
  }
}

/// Hold paint during a short reveal, then remove the inactive visual from
/// paint/hit/semantics while keeping its existing read-only state mounted.
class _MediaVariantFade extends StatefulWidget {
  const _MediaVariantFade({super.key,required this.visible,required this.child});
  final bool visible;
  final Widget child;
  @override
  State<_MediaVariantFade> createState()=>_MediaVariantFadeState();
}
class _MediaVariantFadeState extends State<_MediaVariantFade> {
  late bool _paint=widget.visible;
  @override
  void didUpdateWidget(_MediaVariantFade old) {
    super.didUpdateWidget(old);
    if(widget.visible) _paint=true;
  }
  @override
  Widget build(BuildContext context)=>Offstage(offstage:!_paint,
    child:AnimatedOpacity(opacity:widget.visible?1:0,duration:SteriaMotion.fade(context),
      onEnd:(){if(mounted && !widget.visible && _paint) setState(()=>_paint=false);},
      child:IgnorePointer(ignoring:!widget.visible,child:ExcludeSemantics(excluding:!widget.visible,
        child:TickerMode(enabled:widget.visible,child:widget.child)))));
}

/// What is known about one variant of the drawing.
enum DrawingProgress {
  loading,
  startable,
  running,
  ready,
  unavailable,

  /// Something to tell the visitor: a limit, a lost answer, a sign-in.
  trouble;

  bool get visible => this == running || this == ready;
}

/// In place of a photo: the only button, or why there is none.
class _DrawingInvitation extends StatelessWidget {
  const _DrawingInvitation({
    required this.radius,
    required this.topInset,
    required this.bottomInset,
    required this.checking,
    required this.notice,
    required this.onDraw,this.sheetMode=false,
  });

  final BorderRadius radius;
  final double topInset, bottomInset;
  final bool checking,sheetMode;
  final String? notice;
  final VoidCallback? onDraw;

  @override
  Widget build(BuildContext context) {
    if(sheetMode){final theme=Theme.of(context);final colors=theme.extension<GlassColors>();
      final accent=colors?.accent??theme.colorScheme.primary;
      final dark=theme.brightness==Brightness.dark;
      return DecoratedBox(decoration:BoxDecoration(gradient:noPictureGradient(dark)),
        child:Center(child:Padding(padding:EdgeInsets.fromLTRB(16,topInset,16,bottomInset),
          child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            Text('Фото пока нет',style:TextStyle(color:dark?Colors.white:const Color(0xff172033),fontWeight:FontWeight.w700,fontSize:16)),
            if(onDraw case final draw?)...[
              const SizedBox(height:12),FilledButton.icon(key:const ValueKey('draw-building'),onPressed:draw,
                style:FilledButton.styleFrom(backgroundColor:accent,foregroundColor:dark?Colors.black:Colors.white,
                  minimumSize:const Size(44,44),visualDensity:VisualDensity.standard,tapTargetSize:MaterialTapTargetSize.padded,shape:const StadiumBorder()),
                icon:const Icon(CupertinoIcons.pencil,size:19),label:const Text('Нарисовать')),
            ]else if(checking)const Padding(padding:EdgeInsets.all(10),child:CupertinoActivityIndicator())
            else if(notice case final reason?)Padding(padding:const EdgeInsets.only(top:8),child:Text(reason,textAlign:TextAlign.center)),
          ])))));
    }
    return ClipRRect(
    borderRadius: radius,
    child: Container(
      width: double.infinity,
      height: double.infinity,
      color: const Color(0xFF8E9AA8),
      padding: EdgeInsets.fromLTRB(20, topInset, 20, bottomInset),
      alignment: Alignment.center,
      // Large text shrinks instead of scrolling inside the page.
      child: LayoutBuilder(
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: constraints.maxWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.apartment, size: 44, color: Colors.white70),
                const SizedBox(height: 4),
                const Text(
                  'Фото пока нет',
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
                if (onDraw case final draw?) ...[
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey('draw-building'),
                    onPressed: draw,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF1C1C1E),
                      minimumSize: const Size(44, 44),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.brush_outlined, size: 20),
                    label: const Text('Нарисовать'),
                  ),
                ] else if (checking) ...[
                  const SizedBox(height: 10),
                  const CupertinoActivityIndicator(color: Colors.white),
                ] else if (notice case final notice?) ...[
                  const SizedBox(height: 4),
                  Text(
                    notice,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
  }
}

/// The kinds of a new drawing. Each row starts one.
class _DrawingKinds extends StatelessWidget {
  const _DrawingKinds({required this.choices,this.sheetMode=false});

  final List<PictureChoice> choices;final bool sheetMode;

  static (IconData, String) _about(PictureChoice choice) => switch (choice) {
    PictureChoice.approximate => (
      Icons.notes,
      'Примерный вид по известным сведениям, без фотографии',
    ),
    PictureChoice.beta => (
      Icons.science_outlined,
      'Новый способ: сначала сверяет найденные фотографии',
    ),
    _ => (Icons.brush_outlined, 'Находит фотографии здания и рисует по ним'),
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    final muted =
        colors?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    final paired =
        choices.contains(PictureChoice.classic) &&
        choices.contains(PictureChoice.beta);
    if(sheetMode)return SingleChildScrollView(padding:const EdgeInsets.fromLTRB(16,12,16,16),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Как нарисовать?',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
        const SizedBox(height:6),Text('Рисунок начнётся сразу и расходует дневной лимит.${paired?' ИИ и ИИ Бета готовятся одним запросом.':''}',style:TextStyle(color:muted,fontSize:14)),
        const SizedBox(height:10),Material(color:colors?.glass??Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius:BorderRadius.circular(20),clipBehavior:Clip.antiAlias,child:Column(children:[
            for(final (i,choice) in choices.indexed)...[
              if(i>0)const Divider(height:1,thickness:1),ListTile(key:ValueKey('draw-${choice.name}'),
                title:Text(HousePictureSwitch.title(choice),style:const TextStyle(fontWeight:FontWeight.w600)),
                subtitle:Text(_about(choice).$2,style:TextStyle(color:muted)),
                onTap:()=>Navigator.of(context).pop(choice),minTileHeight:48),
            ],
          ])),
      ]));
    return Material(
      type: MaterialType.transparency,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Semantics(
                header: true,
                child: Text(
                  'Как нарисовать?',
                  style: TextStyle(
                    color: colors?.label,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            for (final choice in choices)
              ListTile(
                key: ValueKey('draw-${choice.name}'),
                leading: Icon(_about(choice).$1, color: colors?.accent),
                title: Text(
                  HousePictureSwitch.title(choice),
                  style: TextStyle(
                    color: colors?.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  _about(choice).$2,
                  style: TextStyle(color: muted),
                ),
                onTap: () => Navigator.of(context).pop(choice),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                [
                  'Рисунок начнётся сразу и расходует дневной лимит.',
                  if (paired) 'ИИ и ИИ Бета готовятся одним запросом.',
                ].join(' '),
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Illustration extends StatefulWidget {
  const _Illustration({
    super.key,
    required this.house,
    required this.beta,
    required this.approximate,
    required this.approximateAvailable,
    required this.showChoiceSwitch,
    required this.visible,
    required this.paired,
    required this.path,
    required this.height,
    required this.topInset,
    required this.bottomInset,
    required this.overlap,
    required this.onDrawn,
    required this.onDecoded,
    required this.onProgress,this.sheetMode=false,this.readGate,this.known,
  });

  final Uint8List? known;
  final HouseData house;
  final String path;
  final bool beta, approximate, approximateAvailable,sheetMode;
  final bool showChoiceSwitch, visible, paired;
  final ValueListenable<bool>? readGate;
  final double height;
  final double topInset;
  final double bottomInset;
  final double overlap;

  /// Called when there is a drawing to look at.
  final VoidCallback onDrawn;
  final ValueChanged<bool> onDecoded;
  final ValueChanged<DrawingProgress> onProgress;

  @override
  State<_Illustration> createState() => _IllustrationState();
}

// Keep ambiguous or active attempts across route/mode remounts in this app
// session. Classic/Beta share a lease because the backend can start both;
// text-only approximation has its own independent identity. The server
// remains the durable source of truth across a full app restart.
class _DrawingAttempt {
  bool observedRunning = false;
}

// Incremented for every new claim and definitive release so a hidden
// sibling's older GET 204 cannot authorize a new POST.
class _DrawingSlot {
  int revision = 0;
  _DrawingAttempt? attempt;
}

final _drawingAttempts = Expando<Map<String, _DrawingSlot>>('drawing attempts');

class _IllustrationState extends State<_Illustration> {
  final _scopeEpoch=accessEpoch;
  static const _pause = Duration(seconds: 3);
  // Backend may continue the job for up to 18 minutes. Allow at
  // least 20 minutes of polling, and never convert a running job to failure.
  static const _attempts = 400;

  Timer? _timer;
  ({IllustrationAnswer answer,bool submitted,int? revision})? _deferredAnswer;
  bool _resumeRead=false;
  int _asked = 0;

  /// Null until the backend says that it is drawing.
  IllustrationStage? _stage;
  Uint8List? _picture;
  bool _decoded=false;
  IllustrationStage? _decodingStage;
  bool get _glass => Theme.of(context).extension<GlassColors>()!=null;
  bool get _pictureVisible => _picture!=null;
  String? _problem;
  bool _signIn = false;
  bool _started = false;
  bool _waiting = false,
      _canStart = false,
      _submitting = false,
      _reading = false;

  String get _attemptKey {
    final path = Uri.tryParse(widget.path)?.path ?? widget.path;
    return path.endsWith('/beta')
        ? path.substring(0, path.length - '/beta'.length)
        : path;
  }

  _DrawingSlot _slotFor(AccountCubit account) {
    final slots = _drawingAttempts[account] ??= <String, _DrawingSlot>{};
    return slots.putIfAbsent(_attemptKey, _DrawingSlot.new);
  }

  _DrawingSlot get _slot => _slotFor(context.read<AccountCubit>());
  bool get _claimed => _slot.attempt != null;
  int? _eligibleRevision;
  bool get _freshRead => _eligibleRevision == _slot.revision;
  bool get _needsFreshRead => _canStart && (_claimed || !_freshRead);

  bool get _automaticImageActive => UnifiedResearchScope.of(context)?.automaticImageActive == true;
  int _unifiedMediaRevision = 0;

  bool get _available =>
      !widget.approximate || widget.approximateAvailable;

  @override
  void initState() {
    super.initState();
    widget.readGate?.addListener(_gateChanged);
    if (widget.known case final known? when accessEpochIsCurrent(_scopeEpoch)) {
      _picture = known;
      _started = true;
      _asked = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !accessEpochIsCurrent(_scopeEpoch)) return;
        widget.onDrawn();
        _report();
      });
    } else {
      _ask();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final revision = UnifiedResearchScope.of(context)?.mediaRevision ?? 0;
    if (revision > _unifiedMediaRevision) {
      _unifiedMediaRevision = revision;
      if (widget.approximate && _picture == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ask(); // Status only; backend owns automatic jobs.
        });
      }
    }
  }

  @override
  void didUpdateWidget(_Illustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.readGate != widget.readGate){
      oldWidget.readGate?.removeListener(_gateChanged);
      widget.readGate?.addListener(_gateChanged);
      _gateChanged();
    }
    // A previously mounted absent variant may have been created together
    // with its sibling. Returning to that view can read the new status.
    if (widget.visible && !oldWidget.visible) _catchUp();
  }

  // Hidden map detents retain the view state but never read media.
  void _gateChanged(){
    _timer?.cancel();
    if(!mounted||widget.readGate?.value==false)return;
    final requested=_resumeRead;_resumeRead=false;
    if(_deferredAnswer case final pending?){
      _deferredAnswer=null;
      _apply(pending.answer,submitted:pending.submitted,readRevision:pending.revision);
      if(requested&&_picture==null&&_stage==null)_ask();
      return;
    }
    if(requested||_asked==0||_stage!=null||_waiting||_needsFreshRead)_ask();
  }

  /// Only a GET, and only if the last answer may have become outdated.
  void _catchUp() {
    if (_picture == null && _stage == null && (_waiting || _needsFreshRead))
      _ask();
  }

  @override
  void dispose() {
    widget.readGate?.removeListener(_gateChanged);
    _timer?.cancel();
    super.dispose();
  }

  /// Every lifecycle read, mode switch and polling tick is a GET.
  Future<void> _ask() async {
    if(!mounted)return;
    if(widget.readGate?.value==false){_resumeRead=true;return;}
    if (_reading || _submitting) return;
    _reading = true;
    _asked++;
    final revision = _slot.revision;
    final epoch=accessEpoch;
    IllustrationAnswer answer;
    try {
      answer = await HouseRepository().illustration(widget.path);
    } catch (_) {
      // A temporarily lost network cannot turn a confirmed running job
      // into a new generation request.
      answer = switch (_stage) {
        final stage? => IllustrationAnswer(
          IllustrationStatus.drawing,
          stage: stage,
        ),
        null => IllustrationAnswer(
          _started ? IllustrationStatus.absent : IllustrationStatus.failed,
        ),
      };
    }
    if (!mounted || !accessEpochIsCurrent(epoch)) return;
    _reading = false;
    _apply(answer, readRevision: revision);
  }

  void _apply(
    IllustrationAnswer answer, {
    bool submitted = false,
    int? readRevision,
  }) {
    if (!mounted) return;
    _timer?.cancel();
    if(widget.readGate?.value==false){
      // Keep returned bytes/status without decoding or mounting a hidden image.
      _deferredAnswer=(answer:answer,submitted:submitted,revision:readRevision);return;
    }
    if (publicGuest && answer.status != IllustrationStatus.ready) {
      setState(() {
        _picture=null;_stage=null;_signIn=_waiting=_canStart=_submitting=false;
        _problem='Рисунок пока не опубликован';
      });
      _report();
      return;
    }
    final previousPicture=_picture;
    setState(() {
      _submitting = false;
      _canStart = false;
      _eligibleRevision = null;
      _signIn = false;
      _waiting = false;
      _problem = null;
      switch (answer.status) {
        case IllustrationStatus.ready:
          _started = true;
          _decodingStage = _stage;
          _stage = null;
          if(!identical(_picture,answer.picture)) {
            _decoded=false;
            _picture = answer.picture;
          }
        case IllustrationStatus.drawing:
          _started = true;
          final slot = _slot;
          if (slot.attempt == null) {
            slot.revision++;
            slot.attempt = _DrawingAttempt();
          }
          slot.attempt!.observedRunning = true;
          _stage = answer.stage;
          if (_asked < _attempts) {
            if(widget.readGate?.value != false) _timer = Timer(_pause, _ask);
          } else {
            _waiting = true;
          }
        case IllustrationStatus.unknown:
          _stage = null;
          _problem = widget.approximate && submitted
              ? 'Недостаточно сведений для рисунка по описанию'
              : 'Рисунка пока нет';
        case IllustrationStatus.signIn:
          _stage = null;
          _signIn = true;
        case IllustrationStatus.visitorLimited:
          _stage = null;
          _problem = 'Ваши рисунки на сегодня закончились';
          _waiting = true;
        case IllustrationStatus.limited:
          _stage = null;
          _problem = widget.approximate
              ? 'Лимит или бюджет генерации исчерпан'
              : 'Новые рисунки появятся завтра';
          _waiting = true;
        case IllustrationStatus.nightPaused:
          _stage = null;
          _problem = 'Обычная генерация временно приостановлена. Проверьте состояние позже.';
          _waiting = true;
        case IllustrationStatus.intentRequired:
          _stage = null;
          _problem = 'Сервер не подтвердил явный запуск. Проверьте состояние.';
          _waiting = true;
        case IllustrationStatus.absent when _started || _claimed:
          _stage = null;
          _waiting = true;
        case IllustrationStatus.absent:
          _stage = null;
          if (readRevision != _slot.revision) {
            // A sibling changed admission while this old GET was pending.
            _waiting = true;
          } else {
            _eligibleRevision = readRevision;
            _canStart = ownerActionsAllowed && _available;
            if (!_canStart)
              _problem = 'Недостаточно сведений для нового рисунка';
          }
        case IllustrationStatus.failed:
          _stage = null;
          if (submitted || _started || _claimed) {
            _waiting = true;
            _problem = 'Не удалось подтвердить запуск. Проверьте состояние.';
          } else {
            _problem = 'Рисунок не получился';
          }
      }
    });
    if (!identical(previousPicture,_picture)) widget.onDecoded(false);
    if (_pictureVisible) widget.onDrawn();
    _report();
  }

  /// The only entry point for an ordinary paid drawing: the create button.
  Future<void> _startExplicitDrawing() async {
    if (!ownerActionsAllowed || !_canStart ||
        widget.readGate?.value == false ||
        _automaticImageActive ||
        _started ||
        !_available ||
        _reading ||
        _submitting ||
        !mounted)
      return;
    final account = context.read<AccountCubit>();
    final rawSession = account.state.session;
    final session = rawSession?.trim().isNotEmpty == true ? rawSession : null;
    // Legacy Petersburg drawings may allow a guest on an older server;
    // even there the POST follows this explicit action, never a read.
    if ((widget.approximate || widget.house.cityId != 'spb') &&
        session == null) {
      setState(() => _signIn = true);
      return;
    }
    final slot = _slotFor(account);
    if (slot.attempt != null || !_freshRead) {
      // The cached absence was invalidated by another variant or route.
      // Even a tap on a stale widget must be a read, not a new submission.
      setState(() {
        _canStart = false;
        _waiting = true;
      });
      _ask();
      return;
    }
    final claim = _DrawingAttempt();
    slot.revision++;
    slot.attempt = claim;
    setState(() {
      _canStart = false;
      _started = true;
      _submitting = true;
      _asked = 0;
    });
    IllustrationAnswer answer;
    try {
      answer = await HouseRepository().startIllustration(
        widget.path,
        session: session,
      );
      final definitiveRejection = switch (answer.status) {
        IllustrationStatus.signIn ||
        IllustrationStatus.intentRequired ||
        IllustrationStatus.nightPaused ||
        IllustrationStatus.limited ||
        IllustrationStatus.visitorLimited => true,
        _ => false,
      };
      // Only the still-current, definitively rejected claim can be released.
      // A sibling may already have observed the pair running; never erase
      // that evidence or an ambiguous submission. A later GET 204 and a
      // separate deliberate create tap are still required.
      if (definitiveRejection &&
          account.state.session == rawSession &&
          identical(slot.attempt, claim) &&
          !claim.observedRunning) {
        slot.attempt = null;
        slot.revision++;
        if (mounted) _started = false;
      }
      if (answer.status == IllustrationStatus.signIn &&
          session != null &&
          account.state.session == session) {
        await account.expired();
      }
    } catch (_) {
      // Ambiguous response: keep the app-session attempt latched and allow
      // status reads only, including after a route/mode remount.
      if (mounted) {
        setState(() {
          _submitting = false;
          _waiting = true;
        });
      }
      return;
    }
    if (!mounted) return;
    _apply(answer, submitted: true);
  }

  void _checkAgain() {
    if (!ownerActionsAllowed) return;
    if (!(_waiting || _needsFreshRead) || _reading || _submitting) return;
    setState(() {
      _waiting = false;
      _canStart = false;
      _asked = 0;
      // A definitive denial may have released the claim. Only a fresh GET
      // can offer another separate create action; this button never writes.
      _problem = null;
    });
    _ask();
  }

  /// Tells the picture what there is to see. A guest may start too: the sign-in
  /// follows the tap.
  void _report() => widget.onProgress(
    _pictureVisible
        ? DrawingProgress.ready
        : _stage != null || _submitting
        ? DrawingProgress.running
        : _canStart && !_needsFreshRead
        ? DrawingProgress.startable
        : !_available
        ? DrawingProgress.unavailable
        : DrawingProgress.trouble,
  );

  static const _paper = Color(0xFFF3EEE3);

  String get _approximateLabel => widget.house.approximateDrawingLabel;

  /// The label of a drawing and the way to its prompt.
  Widget _caption(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    runSpacing: 6,
    children: [
      _Label(
        widget.approximate
            ? _approximateLabel
            : widget.beta
            ? 'Создано ИИ Бета · примерный вид'
            : 'Создано ИИ · примерный вид',
      ),
      if (widget.house.photo case final photo? when !widget.approximate)
        SteriaPressable(
          onTap: () => launchUrl(photo.page), link: true,
          scale: 1, highlight: true,
          child: _Label('Фото карточки: ${photo.credit}', action: true),
        ),
      if (!publicGuest) SteriaPressable(
        onTap: () => showIllustrationStory(context, widget.path),
        scale: 1, highlight: true,
        child: const _Label('Промпт', icon: Icons.notes, action: true),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final picture = _pictureVisible ? _picture : null;
    final stretch=CardMediaStretch.maybeOf(context);
    Widget visual(Widget child) => _glass && stretch!=null ? ValueListenableBuilder<double>(valueListenable:stretch,child:child,builder:(_,scale,child)=>Transform.scale(scale:scale.clamp(1.0,1.12).toDouble(),alignment:Alignment.bottomCenter,child:child)) : child;
    final problem = _problem;
    return Container(
      height: widget.height,
      width: double.infinity,
      color: const Color(0xFF8E9AA8),
      child: AnimatedSwitcher(
        duration: _glass ? SteriaMotion.fade(context) : MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds:600),
        layoutBuilder: (current, previous) => Stack(fit:StackFit.expand,children:[
          for(final old in previous) IgnorePointer(child:ExcludeSemantics(child:old)),?current,
        ]),
        child: picture != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: _paper,
                    padding: EdgeInsets.only(bottom: widget.overlap),
                    child: visual(Image.memory(
                      picture,
                      fit: widget.sheetMode ? BoxFit.cover : BoxFit.contain,
                      frameBuilder:(_glass||widget.sheetMode) ? (context,child,frame,sync) {
                        if(frame!=null && !_decoded) {
                          final bytes=picture;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if(mounted && !_decoded && identical(_picture,bytes)) {
                              _decoded=true; widget.onDecoded(true);
                            }
                          });
                        }
                        if(sync && frame!=null) return child;
                        return AnimatedSwitcher(duration:SteriaMotion.fade(context),
                          layoutBuilder:(current,previous)=>Stack(fit:StackFit.expand,children:[...previous,?current]),
                          child:frame!=null ? KeyedSubtree(key:const ValueKey('decoded-drawing-frame'),child:child)
                            : _decodingStage!=null ? ConstructionSite(key:const ValueKey('finished-drawing-placeholder'),
                                stage:_decodingStage!,finishedPreview:true,approximate:widget.approximate,
                                topInset:widget.topInset,bottomInset:widget.bottomInset-8)
                              : const Center(key:ValueKey('ready-drawing-placeholder'),child:Text('Рисунок загружается…')));
                      } : null,
                      errorBuilder: (_, _, _) => const ColoredBox(
                        color: Color(0xFF8E9AA8),
                        child: NoPicture('Рисунок не загрузился'),
                      ),
                    )),
                  ),
                  _OpenPicture(
                    image: MemoryImage(picture),
                    originBottomInset:widget.overlap,
                    label:
                        '${widget.approximate
                            ? (widget.house.illustrationApproximateGeometryOnly
                                ? _approximateLabel : 'ИИ по описанию · примерный вид')
                            : widget.beta
                            ? 'Рисунок ИИ Бета'
                            : 'Рисунок ИИ'}: ${widget.house.name}',
                    caption: _caption,
                  ),
                  if(!widget.sheetMode)Positioned(
                    left: 16 + MediaQuery.paddingOf(context).left,
                    right: 16 + MediaQuery.paddingOf(context).right,
                    bottom: widget.bottomInset,
                    child: _caption(context),
                  ),
                  // In a compact preview the source and provenance captions
                  // can occupy part of the picture. Give the viewer its own
                  // visible, reachable control rather than making the user
                  // guess which free part of the preview can be tapped.
                  if(!widget.sheetMode)Positioned(
                    left: 16 + MediaQuery.paddingOf(context).left,
                    top: widget.topInset + (widget.showChoiceSwitch ? 56 : 0),
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const ValueKey('open-drawing-viewer'),
                        tooltip: 'Открыть рисунок целиком',
                        color: Colors.white,
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: const Icon(Icons.fullscreen),
                        onPressed: () => showPicture(
                          context,
                          image: MemoryImage(picture),
                          originRect:pictureOrigin(context,bottomInset:widget.overlap),
                          label:
                              '${widget.approximate
                                  ? (widget.house.illustrationApproximateGeometryOnly
                                ? _approximateLabel : 'ИИ по описанию · примерный вид')
                                  : widget.beta
                                  ? 'Рисунок ИИ Бета'
                                  : 'Рисунок ИИ'}: ${widget.house.name}',
                          caption: _caption,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : publicGuest
            ? (_reading ? const Center(child:CupertinoActivityIndicator()) : const NoPicture('Рисунок пока не опубликован'))
            : _signIn
            ? Padding(
                padding: EdgeInsets.only(
                  top: widget.topInset,
                  bottom: widget.bottomInset,
                ),
                child: SignInPrompt(house: widget.house),
              )
            : _waiting || _needsFreshRead
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _problem ??
                              (_stage != null
                                  ? 'Рисунок ещё готовится'
                                  : 'Рисунок пока недоступен'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _checkAgain,
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black87,
                          ),
                          child: const Text('Проверить состояние'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : _submitting
            ? ConstructionSite(
                stage: IllustrationStage.queued,
                approximate: widget.approximate,
                awaitingStart: true,
                topInset: widget.topInset,
                bottomInset: widget.bottomInset - 8,
              )
            : _canStart && _available && _automaticImageActive
            ? const NoPicture('Автоматическая проверка ещё выполняется')
            : _canStart && _available
            ? Center(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    widget.topInset + (widget.showChoiceSwitch ? 44 : 0),
                    12,
                    widget.bottomInset,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.approximate
                              ? 'ИИ по описанию'
                              : 'Рисунка пока нет',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                          ),
                        ),
                        if (widget.approximate)
                          const Text(
                            'Примерный вид, не фотография',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white),
                          ),
                        Text(
                          widget.paired && !widget.approximate
                              ? 'Один запрос на недостающие варианты · использует лимит рисунков'
                              : 'Использует лимит рисунков',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 6),
                        FilledButton(
                          key: const ValueKey('explicit-drawing-start'),
                          onPressed: _startExplicitDrawing,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(44, 44),
                          ),
                          child: Text(
                            widget.approximate
                                ? 'Создать примерный рисунок'
                                : 'Создать рисунок',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : problem != null
            ? NoPicture(problem)
            : switch (_stage) {
                null => const Center(
                  child: CupertinoActivityIndicator(
                    radius: 16,
                    color: Colors.white,
                  ),
                ),
                final stage => ConstructionSite(
                  stage: stage,
                  approximate: widget.approximate,
                  topInset: widget.topInset,
                  bottomInset: widget.bottomInset - 8,
                ),
              },
      ),
    );
  }
}

/// Covers a picture and opens the whole of it on a tap.
class _OpenPicture extends StatelessWidget {
  const _OpenPicture({
    required this.image,
    required this.label,
    required this.caption,
    this.originFit=BoxFit.contain,
    this.originBottomInset=0,
  });

  final ImageProvider image;
  final String label;
  final WidgetBuilder caption;
  final BoxFit originFit;
  final double originBottomInset;

  @override
  Widget build(BuildContext context) => SteriaPressable(
    label: 'Открыть целиком', scale: 1, highlight: true,
    onTap: () => showPicture(context, image: image, label: label, caption: caption,
      originRect:pictureOrigin(context,bottomInset:originBottomInset),originFit:originFit),
    child: const SizedBox.expand(),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.icon, this.action = false});

  final String text;
  final IconData? icon;
  final bool action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors != null && icon != null) {
      return GlassSurface(
        radius: 22,
        minTint: .8,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.text_alignleft, size: 17, color: colors.accent),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: TextStyle(color: colors.label, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      constraints: BoxConstraints(minHeight: action ? 44 : 36),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
