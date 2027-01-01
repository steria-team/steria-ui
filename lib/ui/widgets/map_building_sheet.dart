import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'architect_works.dart';
import 'building_sheet_card_presentation.dart';
import 'building_sheet_navigation.dart';
import 'map_building_preview.dart';
import 'map_building_read.dart';
import 'steria_sheet.dart';

typedef MapSheetChoose=void Function(HouseData house,{required bool internal});

/// Each internal building step retains its own typed navigator, scroll and
/// settled gate. Previous cards are hidden and cannot admit paid work.
class MapBuildingSheetEntry{
  MapBuildingSheetEntry(this.seed,{this.previousTitle});
  final HouseData seed;final String? previousTitle;
  MapBuildingReadSnapshot snapshot=const MapBuildingReadSnapshot();
  final settled=ValueNotifier(false);
  final drawRequest=ValueNotifier(0);
  final navigator=GlobalKey<BuildingSheetNavigatorState>();
  ScrollController? fullScroll;
  bool drawing=false,disposed=false;
  bool get atTop=>fullScroll?.hasClients!=true||fullScroll!.offset<=.5;
  void dispose(){settled.dispose();drawRequest.dispose();}
}

/// Exactly one map-owned selection, with a history only for internal steps.
/// A fresh map tap replaces the previous building in the same partial sheet.
class MapBuildingSheetSession extends ChangeNotifier {
  MapBuildingSheetSession({required MapFeatureRead read,required this.onClose,
    required this.onChoose,required this.onRestore,required this.onPartialSettled,MapBuildingReadCache? cache}) : read=MapBuildingReadController(read:read,cache:cache) {
    this.read.addListener(_readChanged);
    sheet.addListener(_requested);
  }
  final MapBuildingReadController read;
  final sheet=SteriaSheetController();
  final VoidCallback onClose,onPartialSettled;
  final MapSheetChoose onChoose;
  final ValueChanged<HouseData> onRestore;
  MapBuildingSheetEntry? current;
  final history=<MapBuildingSheetEntry>[];
  final _retired=<MapBuildingSheetEntry>[];
  SteriaSheetLayout? layout;
  bool active=false,_physicallyFull=false,_disposed=false;
  List<HouseData> choices=const [];
  bool get fullAtTop=>current?.atTop??true;
  bool get ambiguous=>choices.isNotEmpty;
  MapBuildingReadSnapshot get snapshot=>read.snapshot;
  void _changed(){if(!_disposed)notifyListeners();}
  void _readChanged(){if(current case final entry?) entry.snapshot=read.snapshot;_changed();}
  void _requested(){if(sheet.detent!=SteriaSheetDetent.full)moving();_changed();}
  void _retire(MapBuildingSheetEntry? entry){
    if(entry==null||entry.disposed)return;
    entry.settled.value=false;entry.disposed=true;_retired.add(entry);
    WidgetsBinding.instance.addPostFrameCallback((_) {if(_retired.remove(entry))entry.dispose();});
  }
  void _clearHistory(){for(final entry in history)_retire(entry);history.clear();}
  void _readEntry(MapBuildingSheetEntry entry){
    if(entry.seed.cityId=='spb'&&entry.seed.featureId==null)read.selectLegacy(entry.seed);
    else read.select(entry.seed);
  }
  void select(HouseData house,{bool internal=false}){
    choices=const [];
    active=true;
    final previous=current;
    final identity=MapBuildingReadController.identity(house)??house.legacyId;
    final oldIdentity=previous==null?null:MapBuildingReadController.identity(previous.seed)??previous.seed.legacyId;
    if(identity!=null&&identity==oldIdentity){read.retry();return;}
    if(previous!=null){previous.settled.value=false;if(internal){history.add(previous);}else{_retire(previous);_clearHistory();}}
    final entry=MapBuildingSheetEntry(house,previousTitle:internal?previous?.navigator.currentState?.activeTitle??previous?.seed.name:null);
    current=entry;
    entry.settled.value=_physicallyFull&&sheet.detent==SteriaSheetDetent.full;
    _readEntry(entry);
    if(sheet.detent==SteriaSheetDetent.closed)sheet.showMedium();
    _changed();
  }
  void showChoices(List<HouseData> houses){
    _retire(current);current=null;_clearHistory();choices=houses;active=true;moving();read.clear();
    if(sheet.detent!=SteriaSheetDetent.compact)sheet.showMedium();_changed();
  }
  void expand(){if(active&&!ambiguous)sheet.showFull();}
  void draw(){if(!active||ambiguous)return;final entry=current;if(entry!=null)entry.drawRequest.value++;expand();}
  void setDrawing(MapBuildingSheetEntry entry,bool value){if(!entry.disposed&&entry.drawing!=value){entry.drawing=value;if(identical(current,entry))_changed();}}
  void moving(){_physicallyFull=false;current?.settled.value=false;}
  void settled(SteriaSheetDetent detent){
    if(!active)return;
    if(detent==SteriaSheetDetent.closed){forceClose();return;}
    _physicallyFull=detent==SteriaSheetDetent.full;current?.settled.value=_physicallyFull;
    if(!_physicallyFull)onPartialSettled();_changed();
  }
  bool back(){
    if(current?.navigator.currentState?.back()==true)return true;
    if(!active)return false;
    if(history.isNotEmpty){
      _retire(current);final previous=history.removeLast();current=previous;
      previous.settled.value=_physicallyFull;_readEntry(previous);onRestore(previous.seed);_changed();return true;
    }
    dismiss();return true;
  }
  void dismiss(){if(active){moving();sheet.dismiss();}}
  void forceClose(){
    if(!active)return;
    active=false;moving();_retire(current);current=null;_clearHistory();choices=const [];
    read.clear();sheet.dismiss();onClose();_changed();
  }
  @override void dispose(){
    _disposed=true;read.removeListener(_readChanged);sheet.removeListener(_requested);
    _retire(current);_clearHistory();
    for(final entry in _retired)entry.dispose();_retired.clear();
    read.dispose();sheet.dispose();super.dispose();
  }
}

SteriaSheetLayout mapBuildingSheetLayout(BuildContext context,{required double available,
    required double compactBottom,required double partialBottom,required bool ambiguous}){
  final scaler=MediaQuery.textScalerOf(context);
  return SteriaSheetLayout(available:available,
    compactHeight:ambiguous && available<480
        ? math.max(0,math.min(180.0,available-compactBottom-24))
        : 26+math.max(66.0,scaler.scale(18)*2+24),
    mediumHeight:430.0+math.max(0.0,scaler.scale(16)-16)*7,
    compactBottom:compactBottom,partialBottom:partialBottom,includeFull:!ambiguous);
}

class MapBuildingSheetHost extends StatelessWidget {
  const MapBuildingSheetHost({super.key,required this.session,required this.layout});
  final MapBuildingSheetSession session;
  final SteriaSheetLayout layout;
  @override Widget build(BuildContext context)=>SteriaSheetHost(
    key:const ValueKey('map-feature-preview'),controller:session.sheet,
    maxHeight:layout.available,layout:layout,buildingMockup:true,
    onDismissed:session.forceClose,onSettled:session.settled,
    onMoving:session.moving,onBack:session.back,
    atTopOverride:()=>session.sheet.detent!=SteriaSheetDetent.full||session.fullAtTop,
    builder:(context,scroll)=>ListenableBuilder(listenable:session,builder:(context,_) {
      final detent=layout.resolve(session.sheet.detent);
      if(session.ambiguous)return _AmbiguousBuildingContent(session:session,
        compact:detent==SteriaSheetDetent.compact && layout.positions.contains(SteriaSheetDetent.medium),scroll:scroll);
      return Stack(fit:StackFit.expand,children:[
        for(final entry in [...session.history,if(session.current case final entry?)entry])
          Offstage(key:ObjectKey(entry),offstage:!identical(entry,session.current),
            child:TickerMode(enabled:identical(entry,session.current),child:_SelectedBuildingContent(entry:entry,
              session:session,detent:detent,layout:layout,scroll:scroll,active:identical(entry,session.current)))),
      ]);
    }),
  );
}

class _AmbiguousBuildingContent extends StatelessWidget{
  const _AmbiguousBuildingContent({required this.session,required this.compact,required this.scroll});
  final MapBuildingSheetSession session;final bool compact;final ScrollController scroll;
  @override Widget build(BuildContext context){
    const heading=Text('Несколько зданий',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.bold));
    if(compact)return const Center(child:heading);
    return ListView(controller:scroll,padding:const EdgeInsets.all(16),children:[heading,
      for(final house in session.choices)Material(type:MaterialType.transparency,child:ListTile(key:ValueKey('map-choose-${house.featureId??house.legacyId}'),title:Text(mapBuildingTitle(house.name,house.fullAddress)),
        subtitle:house.fullAddress==house.name?null:Text(house.fullAddress),
        onTap:()=>session.onChoose(house,internal:false),minTileHeight:48))]);
  }
}

class _SelectedBuildingContent extends StatefulWidget{
  const _SelectedBuildingContent({required this.session,required this.entry,required this.detent,required this.layout,required this.scroll,required this.active});
  final MapBuildingSheetSession session;final MapBuildingSheetEntry entry;final bool active;final SteriaSheetDetent detent;final SteriaSheetLayout layout;final ScrollController scroll;
  @override State<_SelectedBuildingContent> createState()=>_SelectedBuildingContentState();
}
class _SelectedBuildingContentState extends State<_SelectedBuildingContent>{
  final _fullScroll=ScrollController();
  HouseData? _fullHouse;
  FeatureDetail? _fullDetail;
  @override void dispose(){
    if(identical(widget.entry.fullScroll,_fullScroll))widget.entry.fullScroll=null;
    _fullScroll.dispose();super.dispose();
  }
  @override Widget build(BuildContext context){
    final session=widget.session;
    final entry=widget.entry;final snapshot=entry.snapshot;
    final full=widget.detent==SteriaSheetDetent.full;
    if(full && widget.active && entry.settled.value && (snapshot.detail!=null||snapshot.exactLegacyRecord) && _fullHouse==null){
      _fullHouse=snapshot.house;
      _fullDetail=snapshot.detail;
    }
    final showFull=full && _fullHouse!=null;
    if(_fullHouse!=null)entry.fullScroll=_fullScroll;
    final glass=Theme.of(context).extension<GlassColors>()!=null;
    return Stack(fit:StackFit.expand,children:[
      if(widget.active)Offstage(offstage:showFull,child:MapBuildingPreview(snapshot:snapshot,
        compact:widget.detent==SteriaSheetDetent.compact,scroll:widget.scroll,
        expand:session.expand,retry:session.read.retry,
        requestDrawing:session.draw,drawingInSession:entry.drawing)),
      if(_fullHouse case final house?)Offstage(offstage:!showFull,
        child:TickerMode(enabled:showFull,child:OverflowBox(alignment:Alignment.topCenter,
          minHeight:widget.layout.available,maxHeight:widget.layout.available,
          child:BuildingSheetNavigator(key:entry.navigator,
            rootTitle:mapBuildingTitle(house.name,house.fullAddress),fullSettled:entry.settled,
            root:(context){
              final presentation=BuildingSheetCardPresentation(scroll:_fullScroll,
                fullSettled:entry.settled,initialDetail:_fullDetail,
                drawRequest:entry.drawRequest,drawingChanged:(value)=>session.setDrawing(entry,value),previousTitle:entry.previousTitle,back:session.back,openBuilding:(house)=>session.onChoose(house,internal:true),
                openArchitect:(context,name,origin){
                  BuildingSheetNavigationScope.maybeOf(context)?.step<void>(context,
                    (context)=>ArchitectWorksLoader(architect:name,city:origin.cityId,
                      builder:(context,snapshot,retry){
                        if(snapshot.hasError)return Center(child:TextButton(onPressed:retry,child:const Text('Повторить')));
                        if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
                        return ListView(children:[for(final work in snapshot.data!)ListTile(
                          title:Text(workTitle(work)),subtitle:Text(workSubtitle(work)),onTap:()=>session.onChoose(work,internal:true),minTileHeight:48)]);
                      }),title:name);
                });
              return glass?GlassHousePage(house:house,sheet:presentation,allowEntry:true):HousePage(houseData:house,sheet:presentation,allowEntry:true);
            }),
        )),
      ),
    ]);
  }
}
