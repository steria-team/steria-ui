import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';

import 'building_card_facts.dart';
import 'building_card_header.dart';
import 'building_card_loader.dart';
import 'catalogue_loading.dart';
import 'copy_address.dart';
import 'fact_accuracy_badge.dart';
import 'map_building_read.dart';
import 'research_provenance.dart';

/// The very same evidence projection/field labels used by the full card.
/// This model never mounts photos, drawing state or neighbouring requests.
class MapBuildingPreviewData {
  MapBuildingPreviewData._(this.house, this.title, this.yearText, this.rows,
    this.status);
  final HouseData house;
  final String title;
  /// Null while a read is pending: reserve the year line, and reveal only a
  /// static placeholder after the existing 200ms loading delay.
  final String? yearText;
  final List<CardFact> rows;
  final MapBuildingReadStatus status;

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
    final visibleYear = primaryYearText(year);
    final yearText = switch(snapshot.status) {
      MapBuildingReadStatus.failed => 'Год не загрузился',
      _ when year.accuracy?.conflict == true => 'Год: разночтения',
      _ when visibleYear.isNotEmpty => visibleYear,
      _ when filtered.contains('years') => 'Год скрыт точностью',
      _ when snapshot.waiting => null,
      _ => 'Год неизвестен',
    };
    return MapBuildingPreviewData._(house,mapBuildingTitle(house.name,house.fullAddress),
      yearText,[
        for (final field in ['address','style','architect','purpose','original_purpose'])
          for (final fact in facts)
            if (fact.field==field && fact.known &&
                (fact.value.trim().isNotEmpty || fact.accuracy?.conflict==true))
              fact,
      ],snapshot.status);
  }
}

/// Strictly short/medium contents. Full media must be mounted separately by
/// a settled-full host. The only effectful controls here require explicit tap:
/// exact share, route, copy, and the draw chooser (not a drawing POST).
class MapBuildingPreview extends StatelessWidget {
  const MapBuildingPreview({super.key,required this.snapshot,required this.compact,
    required this.scroll,required this.expand,required this.retry,
    this.requestDrawing,this.drawingInSession=false});
  final MapBuildingReadSnapshot snapshot;
  final bool compact,drawingInSession;
  final ScrollController scroll;
  final VoidCallback expand,retry;
  final VoidCallback? requestDrawing;

  @override
  Widget build(BuildContext context) {
    final cubit=context.watch<CityCubit>();
    final currentCity=cubit.state;
    final value=MapBuildingPreviewData.from(snapshot,
      currentCity.buildingResearchEnabled==true ? cubit.accuracy : null);
    final theme=Theme.of(context);
    final house=value.house;
    final color=theme.colorScheme.onSurface;
    final title=Column(mainAxisSize:MainAxisSize.min,children:[
      Semantics(header:true,child:Text(value.title,key:const ValueKey('map-building-title'),
        textAlign:TextAlign.center,maxLines:compact?1:2,overflow:TextOverflow.ellipsis,
        style:theme.textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w700))),
      const SizedBox(height:4),
      if(value.yearText case final text?)
        Text(text,key:const ValueKey('map-building-year'),textAlign:TextAlign.center,
          style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w600))
      else
        DelayedStaticLoading(key:const ValueKey('map-building-year-wait'),reserveSpace:true,
          child:Semantics(label:'Читаю год постройки',liveRegion:true,
            child:Container(width:88,height:MediaQuery.textScalerOf(context).scale(17),
              decoration:BoxDecoration(color:color.withValues(alpha:.14),
                borderRadius:BorderRadius.circular(6))))),
    ]);
    if(compact) return Padding(
      padding:const EdgeInsets.symmetric(horizontal:16),
      child:Align(alignment:Alignment.topCenter,child:title));
    final drawAllowed=requestDrawing!=null &&
        ((cardAllowsDrawings(context, house) &&
            (house.illustration!=null || house.illustrationBeta!=null)) ||
         (cardAllowsApproximate(context, house) && house.illustrationApproximate!=null));
    final textStyle=theme.textTheme.bodyLarge ?? TextStyle(color:color,fontSize:16);
    return ListView(controller:scroll,
      key:const ValueKey('map-building-medium'),
      padding:const EdgeInsets.fromLTRB(16,3,16,12),children:[
        title,
        if(value.status==MapBuildingReadStatus.failed)
          Center(child:TextButton(onPressed:retry,child:const Text('Повторить'))),
        BuildingCardActions(house:house,leadingAction:drawAllowed?
          OutlinedButton.icon(key:const ValueKey('map-building-draw'),
            onPressed:requestDrawing,icon:const Icon(Icons.brush_outlined),
            label:Text(drawingInSession?'Рисую…':'Нарисовать')):null),
        for(final fact in value.rows)
          Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(fact.title,style:theme.textTheme.labelMedium),
              if(fact.field=='address' && fact.value.isNotEmpty)
                CopyAddressValue(address:fact.value,style:textStyle,
                  icon:Icons.copy,iconColor:theme.colorScheme.onSurfaceVariant)
              else if(fact.value.isNotEmpty)
                CardFactText(fact:fact,style:textStyle,
                  noteStyle:theme.textTheme.bodySmall ?? textStyle.copyWith(fontSize:12),
                  accent:theme.colorScheme.primary),
              if(fact.accuracy case final evidence?)
                FactStatusText(fact:evidence)
              else if(fact.provenance?.needsLabel==true)
                ResearchProvenance(fact:fact.provenance),
            ],
          )),
        const SizedBox(height:8),
        FilledButton(key:const ValueKey('map-preview-details'),onPressed:expand,
          child:const Text('Подробнее')),
      ],
    );
  }
}
