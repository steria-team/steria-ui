import 'package:steriaf/api/owner_http.dart' show ownerActionsAllowed;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'building_card_facts.dart';
import 'building_card_header.dart';
import 'building_card_loader.dart';
import 'building_sheet_controls.dart';
import 'catalogue_loading.dart';
import 'fact_accuracy_badge.dart';
import 'map_building_cover.dart';
import 'map_building_read.dart';
import 'research_provenance.dart';

/// The very same evidence projection/field labels used by the full card.
/// This model never mounts photos, drawing state or neighbouring requests.
class MapBuildingPreviewData {
  MapBuildingPreviewData._(this.house, this.title, this.yearText,this.yearFact, this.rows,
    this.status);
  final HouseData house;
  final String title;
  /// Null while a read is pending: reserve the year line, and reveal only a
  /// static placeholder after the existing 200ms loading delay.
  final String? yearText;
  final CardFact yearFact;
  final List<CardFact> rows;
  final MapBuildingReadStatus status;

  /// «Модерн · Невский проспект, 28», with a word about what is not certain.
  String get summary {
    final style = rows.where((fact) => fact.field == 'style').firstOrNull;
    final address = house.shortAddress.trim();
    final note = switch (style?.accuracy) {
      final evidence? when evidence.conflict => ' (разночтения)',
      final evidence? when evidence.displayConfidence == BuildingFactConfidence.aiFound => ' (найдено ИИ)',
      _ => style?.provenance?.aiFound == true && style?.accuracy == null ? ' (найдено ИИ)' : '',
    };
    return [
      if (style != null && style.value.trim().isNotEmpty) '${style.value.trim()}$note',
      if (address.isNotEmpty && address != title && house.fullAddress != title) address,
    ].join(' · ');
  }

  factory MapBuildingPreviewData.from(MapBuildingReadSnapshot snapshot,
    ResearchAccuracy? accuracy) {
    final raw = snapshot.house ?? const HouseData(name:'',address:'');
    final strict = accuracy == ResearchAccuracy.strict;
    final balanced = accuracy == ResearchAccuracy.balanced;
    final filtered = filteredResearchFields(raw, const {}, strict:strict, balanced:balanced);
    final house = applyBuildingResearch(raw, raw.purpose, const {},
      strict:strict, balanced:balanced);
    final facts = buildingCardFacts(house, house.purpose);
    final year = facts.firstWhere((fact)=>fact.field=='years');
    final shownYear = buildingSheetYearText(year,filtered);
    final yearText = switch(snapshot.status) {
      MapBuildingReadStatus.failed => 'Год не загрузился',
      _ when snapshot.waiting && shownYear=='Год неизвестен' => null,
      _ => shownYear,
    };
    return MapBuildingPreviewData._(house,mapBuildingTitle(house.name,house.fullAddress),
      yearText,year,[
        for (final field in ['address','style','architect','purpose','original_purpose'])
          for (final fact in facts)
            if (fact.field==field && fact.known &&
                (fact.value.trim().isNotEmpty || fact.accuracy?.conflict==true))
              fact,
      ],snapshot.status);
  }
}

MapBuildingPreviewData _previewData(BuildContext context, MapBuildingReadSnapshot snapshot) {
  final cubit = context.watch<CityCubit>();
  return MapBuildingPreviewData.from(snapshot,
    cubit.accuracy);
}

class _Year extends StatelessWidget {
  const _Year({required this.text, required this.style, required this.shownKey});
  final String? text;
  final TextStyle style;
  final Key shownKey;

  @override
  Widget build(BuildContext context) => switch (text) {
    final text? => Text(text, key: shownKey, textAlign: TextAlign.center,
      maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
    null => DelayedStaticLoading(
      key: const ValueKey('map-building-year-wait'), reserveSpace: true,
      child: Semantics(label: 'Читаю год постройки', liveRegion: true,
        child: Container(width: 88, height: MediaQuery.textScalerOf(context).scale(17),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(6))))),
  };
}

/// The short position: the name, the year and the cross, nothing else.
class MapBuildingShort extends StatelessWidget {
  const MapBuildingShort({super.key, required this.snapshot,
    required this.onOpen, required this.onClose});
  final MapBuildingReadSnapshot snapshot;
  final VoidCallback onOpen, onClose;

  /// Height of the capsule without the invisible strip over its grip.
  static double height(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return math.max(74, scaler.scale(17) * 1.16 + scaler.scale(16) * 1.16 + 35);
  }

  @override
  Widget build(BuildContext context) {
    final value = _previewData(context, snapshot);
    final theme = Theme.of(context);
    return MapCardCapsule(title:value.title,onOpen:onOpen,onClose:onClose,
      titleKey:const ValueKey('map-building-short-title'),closeKey:const ValueKey('map-building-short-close'),
      subtitle: _Year(text: value.yearText, shownKey: const ValueKey('map-building-short-year'),
              style: TextStyle(fontSize: 16, height: 1.16, color: theme.colorScheme.onSurfaceVariant)),
    );
  }
}

class MapCardCapsule extends StatelessWidget {
  const MapCardCapsule({super.key,required this.title,required this.subtitle,
    required this.onOpen,required this.onClose,this.titleKey,this.closeKey,this.compactText=false});
  final String title;
  final Widget subtitle;
  final Key? titleKey,closeKey;
  final bool compactText;
  final VoidCallback onOpen,onClose;
  @override Widget build(BuildContext context){
    return SizedBox(height: MapBuildingShort.height(context), child: Stack(children: [
      Positioned.fill(child: GestureDetector(
        behavior: HitTestBehavior.opaque, excludeFromSemantics: !compactText, onTap: onOpen,
        child: Padding(padding: EdgeInsets.fromLTRB(compactText?56:68, 8, compactText?62:68, 0), child: Column(
          mainAxisAlignment: MainAxisAlignment.center, children: [
            Semantics(container: true, header: true, child: Text(title,
              key: titleKey, textAlign: TextAlign.center,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 17, height: 1.16, letterSpacing:compactText?-.4:null, fontWeight: FontWeight.w700))),
            const SizedBox(height: 2),
            subtitle,
          ])))),
      Positioned(right: 16, top: 0, bottom: 0, child: Center(child: BuildingSheetButton(
        key: closeKey, label: 'Закрыть',
        icon: CupertinoIcons.xmark, onTap: onClose, onGlass: true))),
    ]));
  }
}

/// The middle position: a floating card with the picture, the name, the year,
/// the style and the address. While the sheet moves to the full screen the
/// picture grows to its edges, so the full card takes over without a jump.
class MapBuildingCard extends StatelessWidget {
  const MapBuildingCard({super.key, required this.snapshot, required this.drawings,
    required this.progress, required this.height, required this.scroll,
    required this.full, required this.onOpen, required this.onClose,
    required this.onBack, required this.onDraw, required this.retry,this.mediaSnapshot});

  final MapBuildingReadSnapshot snapshot;
  // Null means no media has been admitted at a physical settle yet.
  final MapBuildingReadSnapshot? mediaSnapshot;
  final MapBuildingDrawings drawings;

  /// From 0 in the middle position to 1 on the full screen.
  final ValueListenable<double> progress;

  /// Of the card in the middle position.
  final double height;
  final ScrollController scroll;

  /// The full screen is what the person has asked for.
  final bool full;
  final VoidCallback onOpen, onClose, onBack, onDraw, retry;

  /// The card at the usual text size: a 3:2 picture and three lines of text.
  static double heightFor(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    const inset = BuildingSheetMetrics.pictureInset;
    return inset + (width - 2 * inset) * .68 + 52 +
        (scaler.scale(24) + scaler.scale(19) + scaler.scale(15)) * 1.2;
  }

  @override
  Widget build(BuildContext context) {
    final value = _previewData(context, snapshot);
    final house = value.house;
    final media=mediaSnapshot?.house;
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final label = colors?.label ?? theme.colorScheme.onSurface;
    final drawAllowed = media!=null && ownerActionsAllowed && (cardAllowsDrawings(context, house) &&
            (house.illustration != null || house.illustrationBeta != null) ||
        cardAllowsApproximate(context, house) && house.illustrationApproximate != null);
    if (media!=null && !mediaSnapshot!.waiting && media.photo == null) {
      final paths = MapBuildingDrawings.paths(media,
        drawings: cardAllowsDrawings(context, house),
        approximate: cardAllowsApproximate(context, house));
      // Reads and reports later; until then the card does not say «Фото пока нет».
      drawings.offer(paths);
    }
    final link = buildingShareLink(house);
    final text = SingleChildScrollView(controller: scroll, child: GestureDetector(
      behavior: HitTestBehavior.opaque, excludeFromSemantics: true, onTap: full ? null : onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, BuildingSheetMetrics.titleTop, 20, 18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Semantics(container: true, header: true, child: Text(value.title,
            key: const ValueKey('map-building-title'), textAlign: TextAlign.center,
            maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 24, height: 1.16, fontWeight: FontWeight.w700, color: label))),
          if (house.accuracy('name') case final evidence?) ...[
            if (evidence.displayConfidence != BuildingFactConfidence.verified) FactStatusText(fact: evidence),
          ] else if (house.fact('name')?.needsLabel == true) ResearchProvenance(fact: house.fact('name')),
          const SizedBox(height: 3),
          _Year(text: value.yearText, shownKey: const ValueKey('map-building-year'),
            style: TextStyle(fontSize: 19, height: 1.16, fontWeight: FontWeight.w600, color: label)),
          if (value.yearFact.accuracy case final evidence?) ...[
            if (evidence.displayConfidence != BuildingFactConfidence.verified) FactStatusText(fact: evidence),
          ] else if (value.yearFact.provenance?.needsLabel == true)
            ResearchProvenance(fact: value.yearFact.provenance),
          if (value.summary case final summary when summary.isNotEmpty) Padding(
            padding: const EdgeInsets.only(top: 6),
            // The full screen shows these facts as rows of their own.
            child: FadeTransition(
              opacity: Animation.fromValueListenable(progress).drive(
                Animatable.fromCallback((t) => (1 - t * 2).clamp(0.0, 1.0))),
              child: Text(summary, key: const ValueKey('map-building-summary'),
                textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, height: 1.2,
                  color: colors?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant)))),
          if (value.status == MapBuildingReadStatus.failed)
            TextButton(onPressed: retry, child: const Text('Повторить')),
        ]),
      )));
    return MapCardFrame(progress:progress,height:height,text:text,
      cover: MapBuildingCover(house: media??house, allowMedia:media!=null,waiting: mediaSnapshot?.waiting??true, drawings: drawings,
        onOpen: full ? null : onOpen, onDraw: drawAllowed ? onDraw : null),
      controls: ListenableBuilder(listenable: drawings, builder: (context, _) => BuildingSheetControls(
          progress: progress, title: value.title, year: value.yearText ?? '',
          onClose: onClose, onBack: onBack,
          onDraw: drawAllowed && (media.photo != null || drawings.ready.isNotEmpty) ? onDraw : null,
          onShare: link == null ? null : () => shareBuilding(context, link))));
  }
}

/// Both map modes use the very same animated layout, clip and page painter.
/// Content determines the space left for the image. Frame ticks relayout
/// existing children without rebuilding the photo, title or buttons.
class MapCardFrame extends StatelessWidget {
  const MapCardFrame({super.key,required this.progress,required this.height,
    required this.cover,required this.text,required this.controls});
  final ValueListenable<double> progress;
  final double height;
  final Widget cover,text,controls;
  @override Widget build(BuildContext context)=>CustomMultiChildLayout(
    delegate:_CardLayout(progress:progress,cardHeight:height,
      fullPicture:BuildingSheetMetrics.fullPicture(context)),
    children:[
      LayoutId(id:_Part.cover,child:ClipRRect(clipper:_CoverClipper(progress),child:cover)),
      LayoutId(id:_Part.page,child:IgnorePointer(child:CustomPaint(
        painter:_PagePainter(progress,BuildingSheetMetrics.page(context))))),
      LayoutId(id:_Part.text,child:text),
      LayoutId(id:_Part.controls,child:controls),
    ]);
}

enum _Part { cover, page, text, controls }

/// Positions of the card's parts for the actual height of the sheet. Listens
/// to the movement itself: nothing of the card is built anew during it.
class _CardLayout extends MultiChildLayoutDelegate {
  _CardLayout({required this.progress, required this.cardHeight, required this.fullPicture})
    : super(relayout: progress);
  final ValueListenable<double> progress;
  final double cardHeight, fullPicture;

  @override
  void performLayout(Size size) {
    final t = progress.value;
    const inset = BuildingSheetMetrics.pictureInset, overlap = BuildingSheetMetrics.overlap;
    final width = size.width;
    // A long name takes its space from the picture, never from the screen.
    final text = layoutChild(_Part.text, BoxConstraints(minWidth: width, maxWidth: width,
      maxHeight: math.max(0, cardHeight - inset - 100)));
    final side = inset * (1 - t);
    final picture = lerpDouble(math.max(0, cardHeight - inset - text.height), fullPicture + overlap, t)!;
    layoutChild(_Part.cover, BoxConstraints.tightFor(
      width: math.max(0, width - 2 * side), height: picture));
    positionChild(_Part.cover, Offset(side, side));
    final page = side + picture - overlap * t;
    layoutChild(_Part.page, BoxConstraints.tightFor(
      width: width, height: math.max(0, size.height - page)));
    positionChild(_Part.page, Offset(0, page));
    positionChild(_Part.text, Offset(0, page +
      (BuildingSheetMetrics.fullTitleTop - BuildingSheetMetrics.titleTop) * t));
    layoutChild(_Part.controls, BoxConstraints.tightFor(width: width, height: math.min(size.height, 130)));
  }

  @override
  bool shouldRelayout(_CardLayout old) => old.progress != progress ||
      old.cardHeight != cardHeight || old.fullPicture != fullPicture;
}

class _CoverClipper extends CustomClipper<RRect> {
  const _CoverClipper(this.progress) : super(reclip: progress);
  final ValueListenable<double> progress;
  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(Offset.zero & size,
    Radius.circular(BuildingSheetMetrics.pictureRadius * (1 - progress.value)));
  @override
  bool shouldReclip(_CoverClipper old) => old.progress != progress;
}

/// The opaque page with the facts appears as the card fills the screen.
class _PagePainter extends CustomPainter {
  const _PagePainter(this.progress, this.color) : super(repaint: progress);
  final ValueListenable<double> progress;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0 || size.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndCorners(Offset.zero & size,
        topLeft: const Radius.circular(BuildingSheetMetrics.overlap),
        topRight: const Radius.circular(BuildingSheetMetrics.overlap)),
      Paint()..color = color.withValues(alpha: t));
  }
  @override
  bool shouldRepaint(_PagePainter old) => old.progress != progress || old.color != color;
}
