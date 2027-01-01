import 'press_feedback.dart';
import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

enum PictureChoice { photo, classic, beta, approximate }

/// Chooses between the photo and the available drawing variants.
class HousePictureSwitch extends StatelessWidget {
  const HousePictureSwitch({
    super.key,
    required this.choices,
    required this.selected,
    required this.onChanged,
    this.onMore,
    this.horizontalScroll = false,
    this.moreLabel = 'Ещё',
    this.moreIcon,
  });

  final List<PictureChoice> choices;
  final PictureChoice selected;
  final ValueChanged<PictureChoice> onChanged;

  /// Offers the other ways to draw, after what is already there.
  final VoidCallback? onMore;
  final bool horizontalScroll;
  final String moreLabel;
  final IconData? moreIcon;

  static String title(PictureChoice value) => switch (value) {
    PictureChoice.photo => 'Фото',
    PictureChoice.classic => 'ИИ',
    PictureChoice.beta => 'ИИ Бета',
    PictureChoice.approximate => 'ИИ по описанию',
  };

  Widget _segment(
    BuildContext context,
    PictureChoice value,
    GlassColors? colors,
  ) {
    final active = value == selected;
    final glass = colors != null;
    final key = ValueKey('picture-choice-${value.name}');
    final content = AnimatedContainer(
      duration: glass
          ? GlassMotion.of(context, 220)
          : MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: glass ? GlassMotion.curve : Curves.linear,
      constraints: BoxConstraints(
        minWidth: 52,
        minHeight: 44,
      ),
      padding: EdgeInsets.symmetric(horizontal: glass ? 12 : 14),
      decoration: BoxDecoration(
        color: active ? colors?.fill ?? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(glass ? 22 : 19),
      ),
      // As wide as the text: with an alignment of its own the container would
      // take a whole line of the Wrap.
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          title(value),
          style: TextStyle(
            color: active
                ? colors?.accent ?? Colors.black
                : colors?.label ?? Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    if(horizontalScroll)return SteriaPressable(key:key,label:title(value),semanticSelected:active,
      onTap:()=>onChanged(value),scale:1,highlight:true,child:ExcludeSemantics(child:content));
    return Semantics(
      selected: active,
      button: true,
      enabled: true,
      child: glass
          ? Pressable(key: key, onTap: () => onChanged(value), child: content)
          : SteriaPressable(
              key: key,
              onTap: () => onChanged(value),
              scale: 1, highlight: true,
              child: content,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    Widget moreButton(VoidCallback action)=>TextButton(
      key:const ValueKey('picture-choice-more'),onPressed:action,
      style:TextButton.styleFrom(minimumSize:const Size(52,44),
        visualDensity:horizontalScroll?VisualDensity.standard:null,
        tapTargetSize:horizontalScroll?MaterialTapTargetSize.padded:null,
        foregroundColor:colors?.label??Colors.white,
        textStyle:const TextStyle(fontSize:15,fontWeight:FontWeight.w600)),
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        if(moreIcon case final icon?)...[Icon(icon,size:18),const SizedBox(width:4)],
        Text(moreLabel),
      ]));
    final segments=[
      for(final value in choices)_segment(context,value,colors),
      if(onMore case final more?)
        horizontalScroll?moreButton(more):Semantics(button:true,child:moreButton(more)),
    ];
    final Widget row = horizontalScroll
        ? SingleChildScrollView(scrollDirection:Axis.horizontal,
            child:Row(mainAxisSize:MainAxisSize.min,children:segments))
        : Wrap(alignment: WrapAlignment.end, children: segments);
    if (colors != null)
      return GlassSurface(
        radius: 25,
        minTint: .75,
        padding: const EdgeInsets.all(3),
        child: row,
      );
    return Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(3), child: row),
    );
  }
}
