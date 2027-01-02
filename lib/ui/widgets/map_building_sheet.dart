import 'package:steriaf/api/owner_http.dart' show ownerActionsAllowed;
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'architect_detail_body.dart';
import 'building_sheet_card_presentation.dart';
import 'building_sheet_controls.dart';
import 'building_sheet_navigation.dart';
import 'map_building_cover.dart';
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
  final drawings=MapBuildingDrawings();
  final navigator=GlobalKey<BuildingSheetNavigatorState>();
  ScrollController? fullScroll;
  /// The floating card stays mounted after it was first needed. A sheet that
  /// is only short never reads a picture.
  bool cardSeen=false,mediaSettled=false,disposed=false;
  bool get atTop=>navigator.currentState?.activeAtTop??(fullScroll?.hasClients!=true||fullScroll!.offset<=.5);
  void dispose(){settled.dispose();drawRequest.dispose();drawings.dispose();}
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
  bool get _atMedium=>layout!=null&&sheet.detent==SteriaSheetDetent.medium&&
    (sheet.heightFraction-layout!.fraction(SteriaSheetDetent.medium)).abs()<.001;
  void _requested(){
    if(!(_atMedium&&current?.mediaSettled==true)){
      if(sheet.detent!=SteriaSheetDetent.full)moving();
      else {current?.mediaSettled=false;current?.drawings.watch(false);}
    }
    _changed();
  }
  void _retire(MapBuildingSheetEntry? entry){
    if(entry==null||entry.disposed)return;
    entry.settled.value=false;entry.mediaSettled=false;entry.drawings.watch(false);entry.disposed=true;_retired.add(entry);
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
    final same=identity!=null&&identity==oldIdentity;
    if(same&&!internal){read.retry();return;}
    if(previous!=null){previous.settled.value=false;previous.mediaSettled=false;previous.drawings.watch(false);if(internal){history.add(previous);}else{_retire(previous);_clearHistory();}}
    final entry=MapBuildingSheetEntry(house,previousTitle:internal?previous?.navigator.currentState?.activeTitle??previous?.seed.name:null);
    // A work may be this same exact building. It is a real navigation step,
    // with retained architect state, but needs no duplicate detail request.
    if(same&&previous!=null)entry.snapshot=previous.snapshot;
    current=entry;
    entry.settled.value=_physicallyFull&&sheet.detent==SteriaSheetDetent.full;
    entry.mediaSettled=entry.settled.value||_atMedium;
    _readEntry(entry);
    if(sheet.detent==SteriaSheetDetent.closed)sheet.showMedium();
    else if(_atMedium)entry.drawings.watch(true);
    _changed();
  }
  void showChoices(List<HouseData> houses){
    _retire(current);current=null;_clearHistory();choices=houses;active=true;moving();read.clear();
    if(sheet.detent!=SteriaSheetDetent.compact)sheet.showMedium();_changed();
  }
  void expand(){if(active&&!ambiguous)sheet.showFull();}
  void draw(){if(!ownerActionsAllowed||!active||ambiguous)return;final entry=current;if(entry!=null)entry.drawRequest.value++;expand();}
  void moving(){_physicallyFull=false;current?.settled.value=false;current?.mediaSettled=false;current?.drawings.watch(false);}
  void settled(SteriaSheetDetent detent){
    if(!active)return;
    if(detent==SteriaSheetDetent.closed){forceClose();return;}
    _physicallyFull=detent==SteriaSheetDetent.full;current?.settled.value=_physicallyFull;
    current?.mediaSettled=detent==SteriaSheetDetent.medium||_physicallyFull;
    current?.drawings.watch(detent==SteriaSheetDetent.medium);
    if(!_physicallyFull)onPartialSettled();_changed();
  }
  /// From the full screen back to the card over the map, or to the short
  /// capsule on a low screen. False if the full screen is the only position.
  bool collapse()=>collapseMapCard(sheet,layout);
  bool back(){
    if(current?.navigator.currentState?.back()==true)return true;
    if(!active)return false;
    if(history.isNotEmpty){
      _retire(current);final previous=history.removeLast();current=previous;
      previous.settled.value=_physicallyFull;previous.mediaSettled=_physicallyFull||_atMedium;
      previous.drawings.watch(_atMedium);_readEntry(previous);onRestore(previous.seed);_changed();return true;
    }
    if(collapse())return true;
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

/// The building sheet uses the whole height of the screen: its full position
/// is a full-screen card.
SteriaSheetLayout mapBuildingSheetLayout(BuildContext context,{required double available,
    required double compactBottom,required double partialBottom,required bool ambiguous}){
  const inset=14.0;
  final width=math.min(640.0,MediaQuery.sizeOf(context).width-2*inset);
  return SteriaSheetLayout(available:available,
    compactHeight:ambiguous && available<480
        ? math.max(0,math.min(180.0,available-compactBottom-24))
        : buildingCapsuleGripSlop+MapBuildingShort.height(context),
    mediumHeight:ambiguous?360:MapBuildingCard.heightFor(context,width),
    compactBottom:compactBottom,partialBottom:math.max(inset,partialBottom),
    mediumInset:inset,includeFull:!ambiguous);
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
    final height=MapBuildingShort.height(context);
    final close=Positioned(right:16,top:buildingCapsuleGripSlop+(height-BuildingSheetMetrics.button)/2,
      child:BuildingSheetButton(key:const ValueKey('map-building-close'),label:'Закрыть',
        icon:CupertinoIcons.xmark,onTap:session.dismiss,onGlass:true));
    return Stack(children:[
      if(compact)Positioned(top:buildingCapsuleGripSlop,left:68,right:68,height:height,child:const Center(child:heading))
      else Positioned.fill(child:Padding(padding:EdgeInsets.only(top:buildingCapsuleGripSlop+height),
        child:ListView(controller:scroll,padding:const EdgeInsets.fromLTRB(16,0,16,16),children:[
          for(final house in session.choices)Material(type:MaterialType.transparency,child:ListTile(key:ValueKey('map-choose-${house.featureId??house.legacyId}'),title:Text(mapBuildingTitle(house.name,house.fullAddress)),
            subtitle:house.fullAddress==house.name?null:Text(house.fullAddress),
            onTap:()=>session.onChoose(house,internal:false),minTileHeight:48))]))),
      if(!compact)Positioned(top:buildingCapsuleGripSlop,left:68,right:68,height:height,child:const Center(child:heading)),
      close,
    ]);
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
  MapBuildingReadSnapshot? _coverSnapshot;
  @override void dispose(){
    if(identical(widget.entry.fullScroll,_fullScroll))widget.entry.fullScroll=null;
    _fullScroll.dispose();super.dispose();
  }

  Widget _fullCard(MapBuildingSheetEntry entry,HouseData house,bool glass){
    final session=widget.session;
    return BuildingSheetNavigator(key:entry.navigator,
      rootTitle:mapBuildingTitle(house.name,house.fullAddress),fullSettled:entry.settled,
      root:(context){
        final presentation=BuildingSheetCardPresentation(scroll:_fullScroll,
          fullSettled:entry.settled,initialDetail:_fullDetail,
          drawRequest:entry.drawRequest,readyDrawings:entry.drawings.ready,requestDrawing:ownerActionsAllowed?session.draw:null,
          previousTitle:entry.previousTitle,back:session.back,openBuilding:(house)=>session.onChoose(house,internal:true),
          openArchitect:(context,name,origin){
            BuildingSheetNavigationScope.maybeOf(context)?.step<void>(context,
              (context)=>ArchitectDetailBody(architect:name,city:origin.cityId,house:origin.fullAddress,
                origin:origin,readGate:entry.settled,onChoose:(work)=>session.onChoose(work,internal:true)),
              title:'Архитектор',compactHeader:true);
          });
        return glass?GlassHousePage(house:house,sheet:presentation,allowEntry:ownerActionsAllowed):HousePage(houseData:house,sheet:presentation,allowEntry:ownerActionsAllowed);
      });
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
    final layout=widget.layout;
    if(widget.detent!=SteriaSheetDetent.compact)entry.cardSeen=true;
    final short=widget.detent==SteriaSheetDetent.compact;
    // While short or moving keep only the previously settled media inputs.
    // A late detail must not mount a new photo until actual medium/full settle.
    if(widget.active&&entry.mediaSettled&&!short)_coverSnapshot=snapshot;
    return MapCardTransition(sheet:session.sheet,layout:layout,active:widget.active,short:short,showFull:showFull,
      hasSeen:()=>entry.cardSeen,markSeen:(){entry.cardSeen=true;},
      capsule:MapBuildingShort(snapshot:snapshot,onOpen:session.sheet.showMedium,onClose:session.dismiss),
      preview:(progress)=>MapBuildingCard(snapshot:snapshot,mediaSnapshot:_coverSnapshot,drawings:entry.drawings,
        progress:progress,height:layout.visibleHeight(layout.fraction(SteriaSheetDetent.medium)),
        scroll:widget.scroll,full:full,onOpen:session.expand,onClose:session.dismiss,
        onBack:session.back,onDraw:session.draw,retry:session.read.retry),
      fullPage:_fullHouse==null?null:_fullCard(entry,_fullHouse!,glass));
  }
}

bool collapseMapCard(SteriaSheetController sheet, SteriaSheetLayout? layout){
    // A low screen shows the medium position as the full one.
    if((layout?.resolve(sheet.detent)??sheet.detent)!=SteriaSheetDetent.full)return false;
    final positions=layout?.positions??const [];
    if(positions.contains(SteriaSheetDetent.medium)){sheet.showMedium();return true;}
    if(positions.contains(SteriaSheetDetent.compact)){sheet.showCompact();return true;}
    return false;
  }

/// Shared physical transition. Only the live layer participates in input,
/// focus and accessibility, including on reversal and interrupted drags.
class MapCardTransition extends StatelessWidget {
  const MapCardTransition({super.key,required this.sheet,required this.layout,
    required this.active,required this.short,required this.showFull,
    required this.hasSeen,required this.markSeen,required this.capsule,
    required this.preview,required this.fullPage});
  final SteriaSheetController sheet;
  final SteriaSheetLayout layout;
  final bool active,short,showFull;
  final bool Function() hasSeen;
  final VoidCallback markSeen;
  final Widget capsule;
  final Widget Function(Animation<double>) preview;
  final Widget? fullPage;
  Animation<double> _of(double Function(double extent) value)=>
    Animation.fromValueListenable(sheet.height).drive(Animatable.fromCallback(value));

  /// One of the three layers. Only [live] takes taps and is read aloud; the
  /// others are visible while the sheet moves between its positions.
  Widget _layer({required bool live,required Animation<double> opacity,required Widget child})=>
    IgnorePointer(ignoring:!live,child:ExcludeFocus(excluding:!live,child:ExcludeSemantics(excluding:!live,
      // A layer that cannot be seen is neither painted nor found.
      child:AnimatedBuilder(animation:opacity,
        builder:(context,child)=>Offstage(offstage:opacity.value<=0,child:child),
        child:FadeTransition(opacity:opacity,child:child)))));

  @override Widget build(BuildContext context) {
    final width=math.min(640.0,MediaQuery.sizeOf(context).width);
    return Stack(fit:StackFit.expand,children:[
      if(active)...[
        _layer(live:short,
          opacity:_of((extent)=>(layout.tabVisibility(extent)*2-1).clamp(0.0,1.0)),
          child:Align(alignment:Alignment.topCenter,child:Padding(
            padding:const EdgeInsets.only(top:buildingCapsuleGripSlop),
            child:capsule))),
        // Mounted by the first drag up from the short position too.
        ValueListenableBuilder<double>(valueListenable:sheet.height,
          builder:(context,extent,card){
            if(layout.tabVisibility(extent)<1 && extent>0)markSeen();
            return hasSeen()?card!:const SizedBox.shrink();
          },
          child:_layer(live:!short&&!showFull,
            // Under the full card there is nothing to paint.
            opacity:_of((extent)=>showFull&&layout.fullProgress(extent)>=.4?0:((1-layout.tabVisibility(extent))*2).clamp(0.0,1.0)),
            child:preview(_of(layout.fullProgress)))),
      ],
      if(fullPage!=null)_layer(live:showFull,
        opacity:_of((extent)=>((layout.fullProgress(extent)-.15)*4).clamp(0.0,1.0)),
        child:TickerMode(enabled:showFull,child:OverflowBox(alignment:Alignment.topCenter,
          minHeight:layout.available,maxHeight:layout.available,minWidth:width,maxWidth:width,
          // Pulled down, the whole screen shrinks to the width of the card;
          // its content keeps its own layout.
          child:ScaleTransition(alignment:Alignment.topCenter,
            scale:_of((extent)=>width<=0?1:(math.min(640.0,MediaQuery.sizeOf(context).width-2*layout.horizontalInset(extent))/width).clamp(0.0,1.0)),
            child:fullPage!),
        ))),
    ]);
  }
}
