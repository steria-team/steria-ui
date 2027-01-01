import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'architect_works.dart';
import 'building_card_facts.dart';
import 'building_card_header.dart';
import 'building_card_loader.dart';
import 'building_sheet_card_presentation.dart';
import 'copy_address.dart';
import 'fact_accuracy_badge.dart';
import 'house_illustration.dart';
import 'photo_attribution.dart';
import 'photo_reference_panel.dart';
import 'research_provenance.dart';
import 'sheet_fact_group.dart';

/// Full sheet is a presentation of the same canonical loader, facts,
/// actions, media, evidence, completion and nearby widgets as its page.
/// The reference mockup determines their layout, not duplicated data logic.
class BuildingSheetFullBody extends StatefulWidget{
  const BuildingSheetFullBody({super.key,required this.card,required this.presentation,this.nearby});
  final BuildingCard card;final BuildingSheetCardPresentation presentation;final Widget? nearby;
  @override State<BuildingSheetFullBody> createState()=>_BuildingSheetFullBodyState();
}
class _BuildingSheetFullBodyState extends State<BuildingSheetFullBody>{
  final _nameAnchor=GlobalKey();
  final _sticky=ValueNotifier(false);
  late final _supplement=ValueNotifier(widget.card);
  @override void initState(){super.initState();widget.presentation.scroll.addListener(_scrollChanged);}
  @override void didUpdateWidget(covariant BuildingSheetFullBody oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.presentation.scroll!=widget.presentation.scroll){oldWidget.presentation.scroll.removeListener(_scrollChanged);widget.presentation.scroll.addListener(_scrollChanged);}
    if(oldWidget.card!=widget.card)WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)_supplement.value=widget.card;});
  }
  void _scrollChanged(){
    final render=_nameAnchor.currentContext?.findRenderObject();
    if(render is RenderBox&&render.attached&&render.hasSize)_sticky.value=render.localToGlobal(Offset.zero).dy+render.size.height<=MediaQuery.paddingOf(context).top+28;
    else if(widget.presentation.scroll.hasClients)_sticky.value=widget.presentation.scroll.offset>100;
  }
  @override void dispose(){widget.presentation.scroll.removeListener(_scrollChanged);_supplement.dispose();_sticky.dispose();super.dispose();}
  void _openSupplement(BuildContext context)=>showSteriaSheet<void>(context:context,stepTitle:'Дополнить карточку',builder:(context)=>
    ValueListenableBuilder<BuildingCard>(valueListenable:_supplement,builder:(context,card,_)=>ListView(
      padding:const EdgeInsets.all(16),children:[
        if(card.searchResult case final builder?)builder(card.house,card.facts,card.filteredFields)
        else for(final fact in card.facts.where((f)=>!f.known))SheetFactRow(fact:fact),
        ?card.completion,
      ])));
  @override Widget build(BuildContext context){
    final card=widget.card;final house=card.house;
    final theme=Theme.of(context);final glass=theme.extension<GlassColors>();
    final label=glass?.label??theme.colorScheme.onSurface;
    final accent=glass?.accent??theme.colorScheme.primary;
    final title=mapBuildingTitle(house.name,house.fullAddress);
    final color=glass?.background??theme.colorScheme.surface;
    final style=TextStyle(fontSize:16,color:label);
    return LayoutBuilder(builder:(context,bounds)=>Material(color:color,child:Stack(children:[
      ListView(controller:widget.presentation.scroll,physics:const ClampingScrollPhysics(parent:AlwaysScrollableScrollPhysics()),
        padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+32),children:[
          HousePicture(house:house,height:math.min(380.0,bounds.maxWidth*.77),
            emptyHeight:math.max(194.0,MediaQuery.textScalerOf(context).scale(150)),topInset:20,bottomInset:12,
            allowDrawings:cardAllowsDrawings(context,house),allowApproximate:cardAllowsApproximate(context,house),
            sheetMode:true,sheetDrawRequest:widget.presentation.drawRequest,sheetFullSettled:widget.presentation.fullSettled,
            sheetDrawingChanged:widget.presentation.drawingChanged),
          Padding(padding:const EdgeInsets.fromLTRB(16,12,16,0),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Semantics(key:_nameAnchor,container:true,header:true,child:Text(title,textAlign:TextAlign.center,
              style:TextStyle(fontSize:24,fontWeight:FontWeight.w700,color:label))),
            BuildingCardFacts(house:house,facts:card.facts,mode:card.accuracy,filteredFields:card.filteredFields,
              searchResult:card.searchResult,centeredSheetYear:true,
              sheetSupplement:()=>_openSupplement(context),stabilizeLateFacts:true,
              scrollController:widget.presentation.scroll,loading:card.loading,
              beforePrimary:(shown){
                final evidence=shown.accuracy('name');
                if(evidence!=null)return evidence.displayConfidence==BuildingFactConfidence.verified?null:Center(child:FactStatusText(fact:evidence));
                return shown.fact('name')?.needsLabel==true?Center(child:ResearchProvenance(fact:shown.fact('name'))):null;
              },
              afterPrimary:BuildingCardActions(house:house,sheetMode:true),
              row:(_,fact)=>SheetFactRow(fact:fact,contentIncludesLabel:fact.field=='address'&&fact.value.isNotEmpty,content:switch(fact.field){
                'address' when fact.value.isNotEmpty=>CopyAddressValue(address:fact.value,style:style,heading:fact.title,icon:Icons.copy,iconColor:theme.colorScheme.onSurfaceVariant),
                'architect' when fact.value.isNotEmpty=>ArchitectNames(architects:fact.value,style:style,accent:accent,
                  interactive:house.architectHasWorks,exactCredit:house.cityId!='spb',
                  onOpen:(name)=>widget.presentation.openArchitect(context,name,house)),
                _=>null,
              })),
            if(house.photo case final photo?)PhotoAttribution(photo:photo),
            PhotoReferencePanel(house:house),
            ?widget.nearby,
          ])),
        ]),
      if(widget.presentation.previousTitle case final previous?)Positioned(top:40,left:12,child:ConstrainedBox(
        constraints:BoxConstraints(maxWidth:math.min(220.0,bounds.maxWidth*.62)),
        child:Material(color:color.withValues(alpha:.92),borderRadius:BorderRadius.circular(22),child:TextButton.icon(
          key:const ValueKey('building-history-back'),onPressed:()=>widget.presentation.back?.call(),
          style:TextButton.styleFrom(minimumSize:const Size(44,44),visualDensity:VisualDensity.standard,tapTargetSize:MaterialTapTargetSize.padded),
          icon:const Icon(Icons.chevron_left,size:20),label:Text('Назад · $previous',maxLines:1,overflow:TextOverflow.ellipsis),
        )))),
      Positioned(top:0,left:0,right:0,child:ValueListenableBuilder<bool>(valueListenable:_sticky,builder:(_,visible,__)=>
        visible?IgnorePointer(child:ColoredBox(color:color,child:Padding(padding:const EdgeInsets.fromLTRB(16,26,16,10),
          child:Text(title,textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontWeight:FontWeight.w700,fontSize:17,color:label))))):const SizedBox.shrink())),
    ])));
  }
}
