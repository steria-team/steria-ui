import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'building_card_facts.dart';
import 'fact_accuracy_badge.dart';
import 'research_provenance.dart';

/// Rows of the full building card between hairlines, straight on its page.
class SheetFactGroup extends StatelessWidget{
  const SheetFactGroup({super.key,required this.children});
  final List<Widget> children;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    final line=Divider(height:1,thickness:1,
      color:theme.extension<GlassColors>()?.separator??theme.colorScheme.outlineVariant);
    return Material(type:MaterialType.transparency,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
      children:[line,for(final child in children)...[child,line]]));
  }
}

class SheetFactRow extends StatelessWidget{
  const SheetFactRow({super.key,required this.fact,this.content,this.contentIncludesLabel=false});
  final CardFact fact;final Widget? content;final bool contentIncludesLabel;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);final glass=theme.extension<GlassColors>();
    final text=theme.textTheme.bodyLarge??const TextStyle(fontSize:16);
    final tone=glass?.label??theme.colorScheme.onSurface;
    return ConstrainedBox(constraints:const BoxConstraints(minHeight:57),child:Padding(
      padding:const EdgeInsets.symmetric(horizontal:2,vertical:8),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(!contentIncludesLabel)Text(fact.title,style:TextStyle(fontSize:13,height:1.25,color:theme.colorScheme.onSurfaceVariant)),
          content??CardFactText(fact:fact,style:text.copyWith(color:tone,fontSize:17,height:1.22),noteStyle:theme.textTheme.bodySmall??const TextStyle(fontSize:12),
            accent:glass?.accent??theme.colorScheme.primary),
          if(fact.accuracy case final evidence?)...[
            if(evidence.displayConfidence!=BuildingFactConfidence.verified)FactStatusText(fact:evidence),
          ]else if(fact.provenance?.needsLabel==true)ResearchProvenance(fact:fact.provenance),
        ],
      ),
    ));
  }
}
