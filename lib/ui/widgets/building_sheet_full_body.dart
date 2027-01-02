import 'package:steriaf/api/owner_http.dart' show publicGuest,ownerActionsAllowed;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'architect_works.dart';
import 'building_card_facts.dart';
import 'building_card_header.dart';
import 'building_card_loader.dart';
import 'building_sheet_card_presentation.dart';
import 'building_sheet_controls.dart';
import 'copy_address.dart';
import 'fact_accuracy_badge.dart';
import 'house_illustration.dart';
import 'illustration_story.dart';
import 'osm_evidence_panel.dart';
import 'photo_attribution.dart';
import 'photo_reference_panel.dart';
import 'research_provenance.dart';
import 'sheet_fact_group.dart';

/// Full sheet is a presentation of the same canonical loader, facts,
/// actions, media, evidence, completion and nearby widgets as its page.
/// The reference mockup determines their layout, not duplicated data logic.
class BuildingSheetFullBody extends StatefulWidget{
  const BuildingSheetFullBody({super.key,required this.card,required this.presentation,this.nearby,
    this.heroTag,this.drawingFirst=false,this.approximateFirst=false,this.mediaWrapper,this.activeContact});
  final BuildingCard card;final BuildingSheetCardPresentation presentation;final Widget? nearby;
  final String? heroTag;
  final bool drawingFirst,approximateFirst;
  final Widget Function(Widget child)? mediaWrapper;
  final ValueListenable<bool>? activeContact;
  @override State<BuildingSheetFullBody> createState()=>_BuildingSheetFullBodyState();
}
class _BuildingSheetFullBodyState extends State<BuildingSheetFullBody>{
  final _nameAnchor=GlobalKey();
  double _nameHeight=28;
  final _sticky=ValueNotifier(false);
  final _picture=ValueNotifier(const SheetPicture());
  void _pictureChanged(SheetPicture value){if(mounted)_picture.value=value;}
  late final _supplement=ValueNotifier<(BuildingCard,Widget Function(Widget)?)>((widget.card,null));
  @override void initState(){super.initState();widget.presentation.scroll.addListener(_scrollChanged);}
  @override void didUpdateWidget(covariant BuildingSheetFullBody oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.presentation.scroll!=widget.presentation.scroll){oldWidget.presentation.scroll.removeListener(_scrollChanged);widget.presentation.scroll.addListener(_scrollChanged);}
  }
  void _scrollChanged(){
    if(!widget.presentation.scroll.hasClients)return;
    // From the offset, not from the painted position: the list is laid out
    // again only after this notification.
    final render=_nameAnchor.currentContext?.findRenderObject();
    if(render is RenderBox&&render.hasSize)_nameHeight=render.size.height;
    _sticky.value=widget.presentation.scroll.offset>=BuildingSheetMetrics.fullPicture(context)
      +BuildingSheetMetrics.fullTitleTop+_nameHeight-BuildingSheetMetrics.headerHeight(context);
  }
  @override void dispose(){widget.presentation.scroll.removeListener(_scrollChanged);_supplement.dispose();_sticky.dispose();_picture.dispose();super.dispose();}
  Future<void> _openSupplement(BuildContext context)async{
    widget.presentation.supplementVisibility?.call(true);
    try{
      await showSteriaSheet<void>(context:context,stepTitle:'Дополнить карточку',builder:(context)=>
        _SupplementVisibility(onChanged:widget.presentation.supplementVisibility,
          child:ValueListenableBuilder<(BuildingCard,Widget Function(Widget)?)>(valueListenable:_supplement,
            builder:(context,value,_){final (card,evidence)=value;
              final content=Material(type:MaterialType.transparency,child:ListView(
                key:const ValueKey('building-supplement-body'),padding:const EdgeInsets.all(16),children:[
                  if(card.searchResult case final builder?)builder(card.house,card.facts,card.filteredFields)
                  else for(final fact in card.facts.where((f)=>!f.known))SheetFactRow(fact:fact),
                  ?card.completion,
                ]));
              return evidence?.call(content)??content;
            })));
    }finally{if(mounted)widget.presentation.supplementVisibility?.call(false);}
  }
  @override Widget build(BuildContext context){
    final card=widget.card;final house=card.house;
    final evidence=OsmEvidenceScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_supplement.value=(card,evidence?.wrap);});
    final theme=Theme.of(context);final glass=theme.extension<GlassColors>();
    final label=glass?.label??theme.colorScheme.onSurface;
    final accent=glass?.accent??theme.colorScheme.primary;
    final title=mapBuildingTitle(house.name,house.fullAddress);
    final color=BuildingSheetMetrics.page(context);
    final style=TextStyle(fontSize:17,color:label);
    const overlap=BuildingSheetMetrics.overlap;
    final picture=BuildingSheetMetrics.fullPicture(context);
    final yearFact=card.facts.where((fact)=>fact.field=='years').firstOrNull;
    final year=yearFact==null?'':buildingSheetYearText(yearFact,card.filteredFields);
    final link=buildingShareLink(house);
    final morph=houseMorphEnabled(context,widget.heroTag);
    Widget media(Widget child)=>widget.mediaWrapper?.call(child)??child;
    return Material(color:color,child:Stack(children:[
      ListView(controller:widget.presentation.scroll,physics:const ClampingScrollPhysics(parent:AlwaysScrollableScrollPhysics()),
        padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+32),children:[
          // The sheet of facts is painted over the lower edge of the picture.
          media(SizedBox(height:picture,child:OverflowBox(alignment:Alignment.topCenter,
            minHeight:picture+overlap,maxHeight:picture+overlap,
            child:HousePicture(house:house,height:picture+overlap,
              heroTag:widget.heroTag,morph:morph,drawingFirst:widget.drawingFirst,approximateFirst:widget.approximateFirst,
              topInset:BuildingSheetMetrics.headerHeight(context),bottomInset:overlap+12,
              allowDrawings:cardAllowsDrawings(context,house),allowApproximate:cardAllowsApproximate(context,house),
              sheetMode:true,sheetDrawRequest:widget.presentation.drawRequest,sheetFullSettled:widget.presentation.fullSettled,
              readyDrawings:widget.presentation.readyDrawings,onSheetPicture:_pictureChanged)))),
          GlassHouseMorphPanel(key:const ValueKey('building-sheet-facts'),identity:widget.heroTag,
            radius:overlap,minTint:1,solidColor:color,blur:false,shadow:false,
            padding:const EdgeInsets.fromLTRB(20,BuildingSheetMetrics.fullTitleTop,20,0),child:Material(type:MaterialType.transparency,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Semantics(key:_nameAnchor,container:true,header:true,child:GlassHouseMorphText(identity:widget.heroTag,part:'title',text:title,textAlign:TextAlign.center,
                style:TextStyle(fontSize:24,height:1.16,fontWeight:FontWeight.w700,color:label))),
              const SizedBox(height:3),
              BuildingCardFacts(house:house,facts:card.facts,mode:card.accuracy,filteredFields:card.filteredFields,
                searchResult:card.searchResult,centeredSheetYear:true,
                activeContact:widget.activeContact,
                sheetYearBuilder:(text)=>GlassHouseMorphText(identity:widget.heroTag,part:'year',text:text,textAlign:TextAlign.center,
                  style:TextStyle(fontSize:19,height:1.16,fontWeight:FontWeight.w600,color:label)),
                sheetSupplement:publicGuest?null:()=>_openSupplement(context),stabilizeLateFacts:true,
                scrollController:widget.presentation.scroll,loading:card.loading,
                beforePrimary:(shown){
                  final evidence=shown.accuracy('name');
                  if(evidence!=null)return evidence.displayConfidence==BuildingFactConfidence.verified?null:Center(child:FactStatusText(fact:evidence));
                  return shown.fact('name')?.needsLabel==true?Center(child:ResearchProvenance(fact:shown.fact('name'))):null;
                },
                afterPrimary:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  if(card.loading)const CardReadStatus(loading:true),
                  const ReviewedPlaceSummary(),
                  ValueListenableBuilder(valueListenable:_picture,builder:(context,shown,_)=>
                    shown.path==null?const SizedBox.shrink():_DrawingNote(text:shown.caption,
                      onStory:publicGuest?null:()=>showIllustrationStory(context,shown.path!))),
                ]),
                row:(_,fact)=>SheetFactRow(fact:fact,contentIncludesLabel:fact.field=='address'&&fact.value.isNotEmpty,content:switch(fact.field){
                  'address' when fact.value.isNotEmpty=>CopyAddressValue(address:fact.value,style:style,heading:fact.title,icon:Icons.copy,iconColor:theme.colorScheme.onSurfaceVariant),
                  'architect' when fact.value.isNotEmpty=>ArchitectNames(architects:fact.value,style:style,accent:accent,
                    interactive:house.architectHasWorks,exactCredit:house.cityId!='spb',
                    onOpen:(name)=>widget.presentation.openArchitect(context,name,house)),
                  _=>null,
                })),
              if(house.photo case final photo?)PhotoAttribution(photo:photo),
              PhotoReferencePanel(house:house),
              if(publicGuest) ?card.completion,
              ?widget.nearby,
            ]))),
        ]),
      Positioned(top:0,left:0,right:0,height:BuildingSheetMetrics.headerHeight(context),
        child:ValueListenableBuilder(valueListenable:_picture,builder:(context,shown,_)=>BuildingSheetControls(
          progress:const AlwaysStoppedAnimation(1),scrolled:_sticky,title:title,year:year,
          backLabel:widget.presentation.backLabel??switch(widget.presentation.previousTitle){final previous?=>'Назад · $previous',null=>'Назад к карте'},
          onBack:()=>widget.presentation.back?.call(),
          onDraw:ownerActionsAllowed&&shown.canDraw?widget.presentation.requestDrawing:null,
          onShare:link==null?null:()=>shareBuilding(context,link)))),
    ]));
  }
}

class _SupplementVisibility extends StatefulWidget{
  const _SupplementVisibility({required this.onChanged,required this.child});
  final ValueChanged<bool>? onChanged;final Widget child;
  @override State<_SupplementVisibility> createState()=>_SupplementVisibilityState();
}
class _SupplementVisibilityState extends State<_SupplementVisibility>{
  bool? _visible;
  @override void didChangeDependencies(){
    super.didChangeDependencies();final visible=ModalRoute.isCurrentOf(context)??true;
    if(_visible!=visible){_visible=visible;WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)widget.onChanged?.call(visible);});}
  }
  @override Widget build(BuildContext context)=>widget.child;
}

/// What is drawn, next to the name: it must not pass for a photo.
class _DrawingNote extends StatelessWidget{
  const _DrawingNote({required this.text,required this.onStory});
  final String text;final VoidCallback? onStory;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final colors=theme.extension<GlassColors>();
    return Wrap(alignment:WrapAlignment.center,crossAxisAlignment:WrapCrossAlignment.center,children:[
      Text(text,textAlign:TextAlign.center,style:TextStyle(fontSize:13,color:colors?.secondaryLabel??theme.colorScheme.onSurfaceVariant)),
      if(onStory!=null)TextButton(onPressed:onStory,style:TextButton.styleFrom(minimumSize:const Size(44,44),visualDensity:VisualDensity.standard,
        textStyle:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),child:const Text('Промпт')),
    ]);
  }
}
