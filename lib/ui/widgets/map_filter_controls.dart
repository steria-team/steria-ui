import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:steriaf/bloc/appearance/appearance_state.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';
import 'map_home_filters.dart';
import 'map_style_visuals.dart';
import 'steria_sheet.dart';
import 'press_feedback.dart';

/// The palette comes from the effective basemap (including OSM fallback),
/// not a second source of colors or a reliability grade.
class MapCategorySwatch extends StatelessWidget {
  const MapCategorySwatch({super.key,required this.category,required this.style,required this.dark,this.size=16});
  final MapInfoCategory category;
  final SteriaMapStyle style;
  final bool dark;
  final double size;
  @override Widget build(BuildContext context) {
    final paint=mapCategoryStyle(style,category.flag,dark);
    return ExcludeSemantics(child:Container(
      width:size,height:size,decoration:BoxDecoration(
        color:paint.color.withValues(alpha:paint.fill),
        border:Border.all(color:paint.color,width:paint.stroke),
        borderRadius:BorderRadius.circular(4),
      ),
    ));
  }
}

class MapFilterSnapshot {
  const MapFilterSnapshot({required this.selection,required this.counts,required this.style,
    required this.dark,required this.truncated,required this.canList,this.mapHome=false});
  final MapFilterSelection selection;
  final MapFilterCounts counts;
  final SteriaMapStyle style;
  final bool dark,truncated,canList,mapHome;
  int get visibleCount=>counts.visible(selection);
  @override bool operator==(Object other)=>other is MapFilterSnapshot&&selection==other.selection&&counts==other.counts&&style==other.style&&dark==other.dark&&truncated==other.truncated&&canList==other.canList&&mapHome==other.mapHome;
  @override int get hashCode=>Object.hash(selection,counts,style,dark,truncated,canList,mapHome);
}

/// The overlay owns its own presentation, but the mounted map owns selection
/// and the accepted viewport. The only mutations are local filter actions.
class MapFilterSheetSession extends ValueNotifier<MapFilterSnapshot> {
  MapFilterSheetSession(super.value,{required this.cityId,required this.onToggle,required this.onReset,
    required this.onList,required this.onShow,required this.onClosed,this.onPlaces});
  final String cityId;
  final ValueChanged<MapInfoCategory> onToggle;
  final VoidCallback onReset,onList,onShow,onClosed;
  final VoidCallback? onPlaces;
}

class MapFilterBar extends StatelessWidget {
  const MapFilterBar({super.key,required this.snapshot,required this.onOpen,required this.onToggle});
  final MapFilterSnapshot snapshot;
  final VoidCallback onOpen;
  final ValueChanged<MapInfoCategory> onToggle;

  @override Widget build(BuildContext context) {
    final scheme=Theme.of(context).colorScheme;
    final surface=scheme.surface.withAlpha(255);
    // At 320px the next pill must peek beyond the edge even when the count
    // and selected text grow; keep the full 44pt vertical hit targets.
    final tight=MediaQuery.sizeOf(context).width<360;
    Widget pill({required String id,required String label,required Widget leading,
      required VoidCallback action,bool? selected,Widget? trailing,int count=0}) {
      final semantic=selected==null?(count==0?label:'$label $count'):
        '$label, ${selected?'выбрано':'не выбрано'}';
      return SteriaPressable(key:ValueKey(id),label:semantic,semanticSelected:selected,
        scale:1,highlight:true,onTap:action,
        child:ExcludeSemantics(child:Container(
          key:ValueKey('$id-appearance'),
          constraints:const BoxConstraints(minWidth:44,minHeight:44),
          decoration:BoxDecoration(color:surface,borderRadius:BorderRadius.circular(30),
            border:Border.all(color:selected==true?scheme.onSurface:scheme.outlineVariant,width:selected==true?2:1)),
          padding:EdgeInsets.symmetric(horizontal:tight?8:12,vertical:10),
          child:Row(mainAxisSize:MainAxisSize.min,children:[
            leading,const SizedBox(width:7),
            Text(label,softWrap:false,style:Theme.of(context).textTheme.labelLarge?.copyWith(
              color:scheme.onSurface,fontWeight:selected==true?FontWeight.w700:FontWeight.w500)),
            if(trailing!=null)...[const SizedBox(width:7),trailing],
          ]),
        )));
    }
    final count=snapshot.selection.categories.length;
    return SingleChildScrollView(
      key:const ValueKey('map-filter-row'),scrollDirection:Axis.horizontal,
      clipBehavior:Clip.hardEdge,
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        pill(id:'map-information-filter',label:'Фильтры',count:count,
          leading:const Icon(CupertinoIcons.slider_horizontal_3,size:18),
          action:onOpen,
          trailing:count==0?null:Container(
            constraints:const BoxConstraints(minWidth:22,minHeight:22),
            padding:const EdgeInsets.symmetric(horizontal:5),alignment:Alignment.center,
            decoration:BoxDecoration(color:scheme.onSurface,shape:BoxShape.circle),
            child:Text('$count',style:TextStyle(color:surface,fontSize:12,fontWeight:FontWeight.w700)),
          )),
        for(final category in snapshot.counts.available)...[
          SizedBox(width:tight?5:7),
          pill(id:'map-information-filter-${category.name}',label:category.label,
            leading:MapCategorySwatch(category:category,style:snapshot.style,dark:snapshot.dark),
            selected:snapshot.selection.categories.contains(category),action:()=>onToggle(category)),
        ],
      ]),
    );
  }
}

SteriaSheetLayout mapFilterSheetLayout(BuildContext context,MapFilterSnapshot data,
    {required double available,required double tabBottom,required double safeBottom}) {
  final scale=MediaQuery.textScalerOf(context).scale(14)/14;
  // 44pt handle, heading, 2–3 rows, list, and fixed action area. On
  // constrained/large-text screens the list scrolls or expands to full.
  final medium=44+36+data.counts.available.length*math.max(64.0,64*scale)+(data.counts.unknown>0?18:0)+
    math.max(56.0,56*scale)+76+(data.truncated?math.max(48.0,48*scale):0);
  return SteriaSheetLayout(available:available,compactHeight:140,
    mediumHeight:medium.toDouble()+(data.mapHome?410:0),compactBottom:tabBottom+8,
    mediumLimit: data.mapHome ? .76 : .56,
    fullInset: mapSheetGutter,fullBottom: mapSheetGutter,
    partialBottom:safeBottom+8,includeCompact:false);
}

class MapFilterSheetBody extends StatelessWidget {
  const MapFilterSheetBody({super.key,required this.session,required this.scroll});
  final MapFilterSheetSession session;
  final ScrollController? scroll;
  @override Widget build(BuildContext context)=>ValueListenableBuilder<MapFilterSnapshot>(
    valueListenable:session,builder:(context,data,_)=>SingleChildScrollView(
      key:const ValueKey('map-filter-sheet-body'),controller:scroll,
      padding:const EdgeInsets.fromLTRB(16,0,16,6),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(data.mapHome)...[
          MapHomeFilterHeader(onClose:session.onShow),
          const MapHomeFilters(),
        ]else Semantics(header:true,child:Text('Фильтры',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w700))),
        for(final category in data.counts.available) ...[
          const SizedBox(height:5),
          Semantics(selected:data.selection.categories.contains(category),child:SwitchListTile.adaptive(
            key:ValueKey('map-filter-switch-${category.name}'),
            contentPadding:EdgeInsets.zero,dense:true,
            visualDensity:VisualDensity.standard,
            secondary:MapCategorySwatch(category:category,style:data.style,dark:data.dark,size:23),
            title:Text(category.label,style:Theme.of(context).textTheme.titleSmall),
            subtitle:Text(category.explanation,style:Theme.of(context).textTheme.bodySmall),
            value:data.selection.categories.contains(category),
            onChanged:(_)=>session.onToggle(category),
          )),
          const Divider(height:1),
        ],
        if(session.onPlaces!=null)
          SteriaPressable(
            key:const ValueKey('map-filter-places'),label:'Места на карте',
            onTap:session.onPlaces,scale:1,highlight:true,
            child:ExcludeSemantics(child:Padding(padding:const EdgeInsets.symmetric(vertical:10),
              child:Row(children:[
                Expanded(child:Text('Места на карте',style:Theme.of(context).textTheme.titleSmall)),
                const Icon(CupertinoIcons.chevron_right,size:16),
              ]))),
          ),
        SteriaPressable(
          key:const ValueKey('map-loaded-objects'),label:'Объекты в этой области',
          onTap:data.canList?session.onList:null,scale:1,highlight:true,
          child:ExcludeSemantics(child:Padding(padding:const EdgeInsets.symmetric(vertical:10),
            child:Row(children:[
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('Объекты в этой области',style:Theme.of(context).textTheme.titleSmall),
                Text('Список загруженных зданий',style:Theme.of(context).textTheme.bodySmall),
              ])),
              const Icon(CupertinoIcons.chevron_right,size:16),
            ]))),
        ),
      ]),
    ),
  );
}
class MapFilterSheetFooter extends StatelessWidget {
  const MapFilterSheetFooter({super.key,required this.session});
  final MapFilterSheetSession session;
  @override Widget build(BuildContext context)=>ValueListenableBuilder<MapFilterSnapshot>(
    valueListenable:session,builder:(context,data,_) {
      final scheme=Theme.of(context).colorScheme;
      return Padding(padding:const EdgeInsets.fromLTRB(16,8,16,10),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(data.truncated)const Padding(padding:EdgeInsets.only(bottom:6),
            child:Text('Загружены не все здания, приблизьте карту')),
          LayoutBuilder(builder:(context,box){
            final large=MediaQuery.textScalerOf(context).scale(16)>20;
            final reset=TextButton(
              key:const ValueKey('map-filter-reset'),onPressed:session.onReset,
              style:TextButton.styleFrom(minimumSize:const Size(44,44),
                foregroundColor:scheme.onSurface,visualDensity:VisualDensity.standard,
                tapTargetSize:MaterialTapTargetSize.padded,padding:const EdgeInsets.symmetric(horizontal:8)),
              child:const Text('Сбросить',style:TextStyle(decoration:TextDecoration.underline)),
            );
            final show=FilledButton(
              key:const ValueKey('map-filter-show'),onPressed:session.onShow,
              style:FilledButton.styleFrom(minimumSize:const Size(164,44),
                visualDensity:VisualDensity.standard,tapTargetSize:MaterialTapTargetSize.padded,
                backgroundColor:scheme.onSurface,foregroundColor:scheme.surface,
                shape:const StadiumBorder(),padding:const EdgeInsets.symmetric(horizontal:18,vertical:12)),
              child:Text('Показать: ${data.visibleCount}',textAlign:TextAlign.center),
            );
            return box.maxWidth<250||large?Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[reset,show]):
              Row(children:[reset,const SizedBox(width:12),Expanded(child:Align(alignment:Alignment.centerRight,child:show))]);
          }),
        ]),
      );
    },
  );
}

class MapFilterSheetPanel extends StatelessWidget {
  const MapFilterSheetPanel({super.key,required this.session,required this.scroll});
  final MapFilterSheetSession session;
  final ScrollController scroll;
  @override Widget build(BuildContext context)=>LayoutBuilder(builder:(context,bounds)=>Column(children:[
    Expanded(child:MapFilterSheetBody(session:session,scroll:scroll)),
    ConstrainedBox(constraints:BoxConstraints(maxHeight:bounds.maxHeight*.48),
      child:SingleChildScrollView(child:MapFilterSheetFooter(session:session))),
  ]));
}
