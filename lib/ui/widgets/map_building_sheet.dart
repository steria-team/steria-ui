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

/// Exactly one map-owned selection, exposed upward to the shared tab shell.
/// The geometry/paid gates do not depend on a new Navigator page.
class MapBuildingSheetSession extends ChangeNotifier {
  MapBuildingSheetSession({required MapFeatureRead read,required this.onClose,
    required this.onChoose,required this.onPartialSettled}) : read=MapBuildingReadController(read:read) {
    this.read.addListener(_changed);
    sheet.addListener(_requested);
  }
  final MapBuildingReadController read;
  final sheet=SteriaSheetController();
  final fullSettled=ValueNotifier(false);
  final drawRequest=ValueNotifier(0);
  final VoidCallback onClose,onPartialSettled;
  final ValueChanged<HouseData> onChoose;
  final navigator=GlobalKey<BuildingSheetNavigatorState>();
  bool active=false;
  List<HouseData> choices=const [];
  SteriaSheetLayout? layout;
  ScrollController? fullScroll;
  bool get fullAtTop=>fullScroll?.hasClients!=true || fullScroll!.offset<=.5;
  bool _disposed=false;
  bool _drawingInSession=false;
  bool get drawingInSession=>_drawingInSession;
  bool get ambiguous=>choices.isNotEmpty;
  MapBuildingReadSnapshot get snapshot=>read.snapshot;

  void _changed(){if(!_disposed)notifyListeners();}
  void _requested(){if(sheet.detent!=SteriaSheetDetent.full)fullSettled.value=false;_changed();}
  void select(HouseData house){
    final old=read.snapshot.seed;
    if(old!=null && MapBuildingReadController.identity(old)!=MapBuildingReadController.identity(house)){
      _drawingInSession=false;drawRequest.value=0;
    }
    choices=const [];
    active=true;
    read.select(house);
    if(sheet.detent==SteriaSheetDetent.closed)sheet.showMedium();
    _changed();
  }
  void showChoices(List<HouseData> houses){
    choices=houses;
    drawRequest.value=0;
    active=true;
    fullSettled.value=false;
    read.clear();
    if(sheet.detent!=SteriaSheetDetent.compact)sheet.showMedium();
    _changed();
  }
  void expand(){if(active&&!ambiguous)sheet.showFull();}
  void draw(){if(!active||ambiguous)return;drawRequest.value++;expand();}
  void setDrawing(bool value){if(_drawingInSession!=value){_drawingInSession=value;_changed();}}
  void moving(){fullSettled.value=false;}
  void settled(SteriaSheetDetent detent){
    if(!active)return;
    if(detent==SteriaSheetDetent.closed){forceClose();return;}
    fullSettled.value=detent==SteriaSheetDetent.full;
    if(detent!=SteriaSheetDetent.full)onPartialSettled();
    _changed();
  }
  bool back(){
    if(fullSettled.value && navigator.currentState?.back()==true)return true;
    if(!active)return false;
    dismiss();return true;
  }
  void dismiss(){if(active){moving();sheet.dismiss();}}
  void forceClose(){
    if(!active)return;
    active=false;
    fullSettled.value=false;
    choices=const [];
    _drawingInSession=false;drawRequest.value=0;
    read.clear();
    sheet.dismiss();
    onClose();
    _changed();
  }
  @override void dispose(){
    _disposed=true;
    read.removeListener(_changed);sheet.removeListener(_requested);
    read.dispose();sheet.dispose();fullSettled.dispose();drawRequest.dispose();super.dispose();
  }
}

SteriaSheetLayout mapBuildingSheetLayout(BuildContext context,{required double available,
    required double compactBottom,required double partialBottom,required bool ambiguous}){
  final scaler=MediaQuery.textScalerOf(context);
  return SteriaSheetLayout(available:available,
    compactHeight:26+math.max(66.0,scaler.scale(18)*2+24),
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
        compact:detent==SteriaSheetDetent.compact,scroll:scroll);
      return _SelectedBuildingContent(key:ValueKey(MapBuildingReadController.identity(session.snapshot.seed??const HouseData(name:'',address:''))),
        session:session,detent:detent,layout:layout,scroll:scroll);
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
      for(final house in session.choices)ListTile(title:Text(mapBuildingTitle(house.name,house.fullAddress)),
        subtitle:house.fullAddress==house.name?null:Text(house.fullAddress),
        onTap:()=>session.onChoose(house),minTileHeight:48)]);
  }
}

class _SelectedBuildingContent extends StatefulWidget{
  const _SelectedBuildingContent({super.key,required this.session,required this.detent,required this.layout,required this.scroll});
  final MapBuildingSheetSession session;final SteriaSheetDetent detent;final SteriaSheetLayout layout;final ScrollController scroll;
  @override State<_SelectedBuildingContent> createState()=>_SelectedBuildingContentState();
}
class _SelectedBuildingContentState extends State<_SelectedBuildingContent>{
  final _fullScroll=ScrollController();
  HouseData? _fullHouse;
  FeatureDetail? _fullDetail;
  @override void dispose(){
    if(identical(widget.session.fullScroll,_fullScroll))widget.session.fullScroll=null;
    _fullScroll.dispose();super.dispose();
  }
  @override Widget build(BuildContext context){
    final session=widget.session;
    final snapshot=session.snapshot;
    final full=widget.detent==SteriaSheetDetent.full;
    if(full && session.fullSettled.value && snapshot.detail!=null && _fullHouse==null){
      _fullHouse=snapshot.house;
      _fullDetail=snapshot.detail;
    }
    final showFull=full && _fullHouse!=null;
    if(_fullHouse!=null)session.fullScroll=_fullScroll;
    final glass=Theme.of(context).extension<GlassColors>()!=null;
    return Stack(fit:StackFit.expand,children:[
      Offstage(offstage:showFull,child:MapBuildingPreview(snapshot:snapshot,
        compact:widget.detent==SteriaSheetDetent.compact,scroll:widget.scroll,
        expand:session.expand,retry:session.read.retry,
        requestDrawing:session.draw,drawingInSession:session.drawingInSession)),
      if(_fullHouse case final house?)Offstage(offstage:!showFull,
        child:TickerMode(enabled:showFull,child:OverflowBox(alignment:Alignment.topCenter,
          minHeight:widget.layout.available,maxHeight:widget.layout.available,
          child:BuildingSheetNavigator(key:session.navigator,
            rootTitle:mapBuildingTitle(house.name,house.fullAddress),fullSettled:session.fullSettled,
            root:(context){
              final presentation=BuildingSheetCardPresentation(scroll:_fullScroll,
                fullSettled:session.fullSettled,initialDetail:_fullDetail,
                drawRequest:session.drawRequest,drawingChanged:session.setDrawing,openBuilding:session.onChoose,
                openArchitect:(context,name,origin){
                  BuildingSheetNavigationScope.maybeOf(context)?.step<void>(context,
                    (context)=>ArchitectWorksLoader(architect:name,city:origin.cityId,
                      builder:(context,snapshot,retry){
                        if(snapshot.hasError)return Center(child:TextButton(onPressed:retry,child:const Text('Повторить')));
                        if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
                        return ListView(children:[for(final work in snapshot.data!)ListTile(
                          title:Text(workTitle(work)),subtitle:Text(workSubtitle(work)),onTap:()=>session.onChoose(work),minTileHeight:48)]);
                      }),title:name);
                });
              return glass?GlassHousePage(house:house,sheet:presentation,allowEntry:true):HousePage(houseData:house,sheet:presentation,allowEntry:true);
            }),
        )),
      ),
    ]);
  }
}
