import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'building_card_facts.dart';
import 'fact_accuracy_badge.dart';
import 'research_provenance.dart';

/// Shared reference-mockup card: pale partial fill, solid full rows, hairline
/// separators and the same evidence projection used by the ordinary card.
class SheetFactGroup extends StatelessWidget{
  const SheetFactGroup({super.key,required this.children,this.partial=false});
  final List<Widget> children;final bool partial;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final glass=theme.extension<GlassColors>();
    final color=partial?(glass?.fill??theme.colorScheme.surfaceContainerHighest):(glass?.glass??theme.colorScheme.surfaceContainerLow);
    final separator=glass?.separator??theme.colorScheme.outlineVariant;
    return Material(color:color,borderRadius:BorderRadius.circular(20),clipBehavior:Clip.antiAlias,
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        for(final (index,child) in children.indexed)...[
          if(index>0)Divider(height:1,thickness:1,color:separator),child,
        ],
      ]));
  }
}

class SheetFactRow extends StatelessWidget{
  const SheetFactRow({super.key,required this.fact,this.content,this.partial=false,this.contentIncludesLabel=false});
  final CardFact fact;final Widget? content;final bool partial,contentIncludesLabel;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final glass=theme.extension<GlassColors>();
    final text=theme.textTheme.bodyLarge??const TextStyle(fontSize:16);
    final tone=glass?.label??theme.colorScheme.onSurface;
    return ConstrainedBox(constraints:const BoxConstraints(minHeight:48),child:Padding(
      padding:EdgeInsets.symmetric(horizontal:15,vertical:partial?5:8),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(!contentIncludesLabel)Text(fact.title,style:TextStyle(fontSize:12,height:partial?1.18:null,color:theme.colorScheme.onSurfaceVariant)),
          content??CardFactText(fact:fact,style:text.copyWith(color:tone,height:partial?1.22:null),noteStyle:theme.textTheme.bodySmall??const TextStyle(fontSize:12),
            accent:glass?.accent??theme.colorScheme.primary),
          if(fact.accuracy case final evidence? when !partial||evidence.displayConfidence!=BuildingFactConfidence.verified)FactStatusText(fact:evidence)
          else if(fact.provenance?.needsLabel==true)ResearchProvenance(fact:fact.provenance),
        ],
      ),
    ));
  }
}
