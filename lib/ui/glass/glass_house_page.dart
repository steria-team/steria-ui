import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_card_header.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';
import 'package:steriaf/ui/widgets/card_media_stretch.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/osm_evidence_panel.dart';
import 'package:steriaf/ui/widgets/house_section_scroll.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/photo_reference_panel.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

import 'glass_architect_page.dart';
import 'glass_house_detail_row.dart';
import 'glass_house_morph.dart';
import 'glass_house_morph_route.dart';
import 'glass_surroundings.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';
import 'glass_route.dart';

class GlassHousePage extends StatefulWidget {
  const GlassHousePage({
    super.key,
    required this.house,
    this.heroTag,
    this.drawingFirst = false,
    this.approximateFirst = false,
    this.allowEntry = false,
    this.sheet,
  });

  final HouseData house;

  /// Set when the photo flies in from a card.
  final String? heroTag;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst, approximateFirst, allowEntry;
  final BuildingSheetCardPresentation? sheet;

  /// The panel overlaps the picture so the glass shows it.
  static const _overlap = 64.0;

  static IconData _icon(String field) => switch (field) {
    'original_purpose' => CupertinoIcons.clock,
    'address' => CupertinoIcons.map_pin_ellipse,
    'architect' => CupertinoIcons.person_2,
    'years' => CupertinoIcons.calendar,
    'style' => CupertinoIcons.building_2_fill,
    'floors' => CupertinoIcons.square_stack_3d_up,
    'series' => CupertinoIcons.square_grid_2x2,
    _ => CupertinoIcons.info,
  };

  static Future<void> open(
    BuildContext context,
    HouseData house, {
    String? heroTag,
    bool drawingFirst = false,
    bool approximateFirst = false,
    bool allowEntry = true,
  }) {
    final sharedPhoto =
        house.photo != null &&
        !drawingFirst &&
        heroTag == houseMorphIdentity(house) &&
        houseMorphEnabled(context, heroTag);
    final morph = sharedPhoto;
    Widget page(BuildContext context) => GlassHousePage(
      house: house,
      heroTag: sharedPhoto ? heroTag : null,
      drawingFirst: drawingFirst,
      approximateFirst: approximateFirst,
      allowEntry: allowEntry,
    );
    return Navigator.of(context).push(
      morph
          ? GlassHouseMorphRoute(builder: page)
          : GlassRoute(
              reduceMotion: MediaQuery.disableAnimationsOf(context),
              builder: page,
            ),
    );
  }

  @override
  State<GlassHousePage> createState() => _GlassHousePageState();
}

class _GlassHousePageState extends State<GlassHousePage>
    with SingleTickerProviderStateMixin {
  final _stretch = ValueNotifier<double>(1);
  final _compact = ValueNotifier<bool>(false);
  final _cardContact = ValueNotifier<bool>(false);
  final _cardPointers = <int>{};
  final _titleAnchor = GlobalKey();
  final _sheetNearbyAnchor=GlobalKey();
  final _sheetNearbyMemo=HouseSurroundingsMemo();
  late final AnimationController _return;

  @override
  void initState() {
    super.initState();
    _return = AnimationController(vsync: this)..addListener(() {
      _stretch.value = 1 + (_returnTweenFrom - 1) * (1 - _return.value);
    });
  }
  double _pull = 0;
  int? _pointer;
  bool _dragging = false;
  double? _titleThreshold;
  bool _titleCheckScheduled = false;

  // Small, asymptotic resistance rather than an abrupt stop. Only the
  // media listens; layout, hit targets and the panel stay in place.
  static const _maxStretch = .12;
  static const _stretchDistance = 80.0;

  void _setPull(double distance) {
    _pull = distance.clamp(0.0, 1000.0).toDouble();
    _stretch.value = 1 + _maxStretch * _pull / (_pull + _stretchDistance);
  }

  void _interruptReturn() {
    if (_return.isAnimating) _return.stop();
    final overflow = (_stretch.value - 1).clamp(0.0, _maxStretch - .0001);
    _pull = (_stretchDistance * overflow / (_maxStretch - overflow)).toDouble();
  }

  void _finishPull() {
    if (_return.isAnimating && !_dragging) return;
    _dragging = false;
    _pull = 0;
    if (_stretch.value <= 1) return;
    _return.stop();
    if (SteriaMotion.reduced(context)) {
      _stretch.value = 1;
      return;
    }
    // The controller is bounded below/above by 0/1; animate a normalized
    // fraction and map it to the captured scale in the listener below.
    final from = _stretch.value;
    _return.stop();
    _returnTweenFrom = from;
    _return.value = 0;
    _return.animateTo(1, duration: SteriaMotion.tapSettle,
        curve: SteriaMotion.curve);
  }

  double _returnTweenFrom = 1;

  bool _onScroll(ScrollNotification notification, ScrollController scroll) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) return false;
    if(widget.sheet!=null){_scheduleTitleCheck(scroll);return false;}
    final metrics = notification.metrics;
    if (notification is ScrollStartNotification && notification.dragDetails != null) {
      _interruptReturn();
      _dragging = true;
    }
    if (notification is OverscrollNotification &&
        notification.dragDetails != null && _dragging && notification.overscroll < 0 &&
        metrics.pixels <= metrics.minScrollExtent) {
      _setPull(_pull - notification.overscroll);
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null && _dragging) {
      if (metrics.pixels < metrics.minScrollExtent) {
        _setPull(metrics.minScrollExtent - metrics.pixels);
      } else if ((notification.scrollDelta ?? 0) > 0 && _pull > 0) {
        _setPull(_pull - (notification.scrollDelta ?? 0));
      } else if (metrics.pixels > metrics.minScrollExtent) {
        _setPull(0);
      }
    }
    if (notification is ScrollEndNotification) _finishPull();
    // Scroll notifications may be dispatched during viewport layout.
    // Measure the title only after that layout completes.
    _scheduleTitleCheck(scroll);
    return false;
  }

  void _updateCompact(ScrollController scroll) {
    if (!mounted || !scroll.hasClients) return;
    final pixels = scroll.position.pixels;
    final target = _titleAnchor.currentContext?.findRenderObject();
    final top = MediaQuery.paddingOf(context).top + 14 + 44;
    if (target is RenderBox && target.attached && target.hasSize) {
      final bottom = target.localToGlobal(Offset(0, target.size.height)).dy;
      if (bottom.isFinite) _titleThreshold = pixels + bottom - top;
    }
    final threshold = _titleThreshold;
    _compact.value = threshold != null && pixels > 0 && pixels >= threshold;
  }

  void _scheduleTitleCheck(ScrollController scroll) {
    if (_titleCheckScheduled) return;
    _titleCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _titleCheckScheduled = false;
      if (mounted) _updateCompact(scroll);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_dragging && _return.isAnimating && SteriaMotion.reduced(context)) {
      _return.stop();
      _stretch.value = 1;
    }
  }

  @override
  void dispose() {
    _return.dispose();
    _stretch.dispose();
    _compact.dispose();
    _cardContact.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BuildingCardLoader(
    house: widget.house,
    allowEntry: widget.allowEntry && !widget.drawingFirst && !widget.approximateFirst,
    deferInitialLoad: widget.sheet==null && houseMorphEnabled(context, widget.heroTag),
    settledEntry:widget.sheet?.fullSettled,
    initialFeatureDetail:widget.sheet?.initialDetail,
    builder: (context, card) => widget.sheet!=null
      ? _content(context,card,widget.sheet!.scroll,_sheetNearbyAnchor,(){})
      : HouseSectionScroll(
      builder: (context, scroll, nearbyAnchor, jump) =>
          _content(context, card, scroll, nearbyAnchor, jump),
    ),
  );

  Widget _content(
    BuildContext context,
    BuildingCard card,
    ScrollController scroll,
    GlobalKey nearbyAnchor,
    VoidCallback jump,
  ) {
    final house = card.house;
    final colors = GlassColors.of(context);
    final insets = MediaQuery.paddingOf(context);
    final morphIdentity = houseMorphEndpointsMatch(widget.house, house)
        ? widget.heroTag
        : null;
    final morph = houseMorphEnabled(context, morphIdentity);
    Widget reveal(int order, Widget child) => morph
        ? GlassHouseMorphReveal(
            identity: morphIdentity,
            revealStart: (.25 + .105 * order).clamp(.25, .90),
            child: child,
          )
        : Appear(order: order, child: child);
    Widget revealFact(int order, CardFact fact, Widget child) =>
        morph ? reveal(order, child) : child;
    _scheduleTitleCheck(scroll);
    final photoHeight = MediaQuery.sizeOf(context).height * 0.42;
    final valueStyle = TextStyle(color: colors.label, fontSize: 17);
     final hasNearby = house.cityId == 'spb' || house.featureId != null;
    final content=NotificationListener<ScrollNotification>(
              onNotification: (notification) => _onScroll(notification, scroll),
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (event) {
                  _cardPointers.add(event.pointer);
                  _cardContact.value = true;
                  if (widget.sheet!=null || _pointer != null) return;
                  _pointer = event.pointer;
                  _interruptReturn();
                },
                onPointerUp: (event) {
                  _cardPointers.remove(event.pointer);
                  _cardContact.value = _cardPointers.isNotEmpty;
                  if (widget.sheet!=null || _pointer != event.pointer) return;
                  _pointer = null;
                  _finishPull();
                },
                onPointerCancel: (event) {
                  _cardPointers.remove(event.pointer);
                  _cardContact.value = _cardPointers.isNotEmpty;
                  if (widget.sheet!=null || _pointer != event.pointer) return;
                  _pointer = null;
                  _finishPull();
                },
                child: ListView(
              controller: scroll,
              physics: const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.only(
                bottom: insets.bottom + (widget.sheet!=null ? 32 : hasNearby ? 90 : 32),
              ),
              children: [
                CardMediaStretch(
                  scale: _stretch,
                  child: HousePicture(
                  house: house,
                  height: photoHeight,
                  emptyHeight: insets.top + 15 + 160 + GlassHousePage._overlap,
                  heroTag: morphIdentity,
                  morph: morph,
                  radius: const BorderRadius.vertical(
                    bottom: Radius.circular(36),
                  ),
                  // In line with the button on the left.
                  topInset: insets.top + 15,
                  bottomInset: GlassHousePage._overlap + 12,
                  overlap: GlassHousePage._overlap,
                  drawingFirst: widget.drawingFirst,
                  approximateFirst: widget.approximateFirst,
                  allowApproximate: cardAllowsApproximate(context, house),
                  allowDrawings: cardAllowsDrawings(context, house),
                  sheetMode:widget.sheet!=null,
                  sheetDrawRequest:widget.sheet?.drawRequest,
                  sheetFullSettled:widget.sheet?.fullSettled,
                  panel: Padding(
                    padding: EdgeInsets.fromLTRB(
                      16 + insets.left,
                      0,
                      16 + insets.right,
                      0,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: glassContentWidth,
                        ),
                        child: GlassHouseMorphPanel(
                          identity: morphIdentity,
                          radius: 32,
                          minTint: 0.3,
                          padding: const EdgeInsets.fromLTRB(22, 20, 22, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Semantics(
                                      key: _titleAnchor,
                                      header: true,
                                      child: widget.sheet!=null ? Text(house.name,textAlign:TextAlign.center,
                                        style:TextStyle(color:colors.label,fontSize:28,fontWeight:FontWeight.w700)) : GlassHouseMorphText(
                                        identity: morphIdentity,
                                        part: 'title',
                                        text: house.name,
                                        style: TextStyle(
                                          color: colors.label,
                                          fontSize: 28,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                 ],
                              ),
                              BuildingCardFacts(
                                house: house,
                                facts: card.facts,
                                mode: card.accuracy,
                                filteredFields: card.filteredFields,
                                searchResult: card.searchResult,
                                centeredSheetYear:widget.sheet!=null,
                                stabilizeLateFacts: true,
                                loading: card.loading,
                                scrollController: scroll,
                                activeContact: _cardContact,
                                externalAnchor: nearbyAnchor,
                                beforePrimary: (shown) {
                                  final accuracy = shown.accuracy('name');
                                  return accuracy != null
                                      ? FactStatusText(fact: accuracy)
                                      : shown.fact('name')?.needsLabel == true
                                      ? ResearchProvenance(fact: shown.fact('name'))
                                      : null;
                                },
                                afterPrimary: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (card.loading) const CardReadStatus(loading: true),
                                    const ReviewedPlaceSummary(),
                                    if (!card.loading) BuildingCardActions(house: house),
                                  ],
                                ),
                                row: (i, fact) => revealFact(
                                  i + 1,
                                  fact,
                                  GlassHouseDetailRow(
                                    icon: GlassHousePage._icon(fact.field),
                                    title: fact.title,
                                    value: fact.value.isEmpty
                                        ? 'Пока неизвестно'
                                        : fact.value,
                                    provenance: fact.provenance,
                                    accuracy: fact.accuracy,
                                    showAccuracyBadge: false,
                                    content: fact.field == 'years'
                                        ? (primaryYearText(fact).isEmpty
                                            ? Text('Пока неизвестно', style: valueStyle)
                                            : GlassHouseMorphText(
                                                identity: morph ? morphIdentity : null,
                                                part: 'year',
                                                text: primaryYearText(fact),
                                                style: valueStyle.copyWith(fontSize: 26, fontWeight: FontWeight.w700),
                                              ))
                                        : fact.value.isEmpty
                                        ? null
                                        : switch (fact.field) {
                                            'address' => CopyAddressValue(
                                              address: fact.value,
                                              style: valueStyle,
                                              icon: CupertinoIcons.doc_on_doc,
                                              iconColor: colors.secondaryLabel,
                                            ),
                                            'architect' => ArchitectNames(
                                              interactive:
                                                  house.architectHasWorks,
                                              exactCredit:
                                                  house.cityId != 'spb',
                                              architects: fact.value,
                                              style: valueStyle,
                                              accent: colors.accent,
                                              onOpen: (name){
                                                final sheet=widget.sheet;
                                                if(sheet!=null){sheet.openArchitect(context,name,house);}
                                                else{GlassArchitectPage.open(context,name,house:house.fullAddress,city:house.cityId);}
                                              },
                                            ),
                                            'purpose' => CardFactText(
                                              fact: fact,
                                              style: valueStyle,
                                              noteStyle: TextStyle(
                                                color: colors.secondaryLabel,
                                                fontSize: 14,
                                              ),
                                              accent: colors.accent,
                                            ),
                                            _ => null,
                                          },
                                  ),
                                ),
                              ),
                              if (house.photo case final photo?)
                                reveal(
                                  card.facts.length + 1,
                                  GlassHouseDetailRow(
                                    icon: CupertinoIcons.camera,
                                    title: 'Фото',
                                    value: photo.credit,
                                    content: PhotoAttribution(
                                      photo: photo,
                                      style: TextStyle(
                                        color: colors.label,
                                        fontSize: 17,
                                      ),
                                    ),
                                  ),
                                ),
                              PhotoReferencePanel(house: house),
                              ?card.completion,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ),
                if (hasNearby)
                  Padding(
                    key: nearbyAnchor,
                    padding: EdgeInsets.fromLTRB(
                      16 + insets.left,
                      0,
                      16 + insets.right,
                      0,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: glassContentWidth,
                        ),
                        child: GlassSurroundings(house:house,sheetOpen:widget.sheet?.openBuilding,
                          memo:widget.sheet==null?null:_sheetNearbyMemo),
                      ),
                    ),
                  ),
              ],
            ),
              ),
    );
    if(widget.sheet!=null)return Stack(children:[
      content,
      Positioned(top:0,left:16,right:16,child:IgnorePointer(
        child:ValueListenableBuilder<bool>(valueListenable:_compact,builder:(_,visible,__) =>
          !visible?const SizedBox.shrink():ExcludeSemantics(child:Material(
            color:Theme.of(context).colorScheme.surface,
            borderRadius:BorderRadius.circular(16),
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),
              child:Text(house.name,maxLines:1,overflow:TextOverflow.ellipsis,
                textAlign:TextAlign.center,style:TextStyle(color:colors.label,fontWeight:FontWeight.w600)))))))),
    ]);
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            content,
            Positioned(
              top: insets.top + 14,
              left: insets.left + 68,
              right: insets.right + 16,
              child: IgnorePointer(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _compact,
                  builder: (context, visible, _) => AnimatedSwitcher(
                    duration: SteriaMotion.reducedFade,
                    reverseDuration: SteriaMotion.reducedFade,
                    child: !visible ? const SizedBox.shrink() : ExcludeSemantics(
                      key: const ValueKey('glass-house-sticky-title'),
                      child: GlassSurface(
                        radius: 22,
                        blur: false,
                        shadow: false,
                        minTint: .92,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 26),
                          child: Center(
                            child: Text(house.name, maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.label,
                                  fontSize: 17, fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: insets.top + 14,
              left: insets.left + 16,
              child: GlassIconButton(
                icon: CupertinoIcons.chevron_back,
                label: 'Закрыть',
                onTap: () => Navigator.maybePop(context),
              ),
            ),
            if (hasNearby)
              Positioned(
                bottom: insets.bottom + 12,
                right: insets.right + 16,
                child: Pressable(
                  key: const ValueKey('house-jump-nearby'),
                  label: 'На карте — перейти к карте и соседним зданиям',
                  onTap: jump,
                  child: GlassSurface(
                    radius: 24,
                    minTint: .90,
                    blur: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.map,
                          size: 20,
                          color: colors.accent,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          'К карте',
                          style: TextStyle(
                            color: colors.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
