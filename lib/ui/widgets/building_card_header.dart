import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'steria_feedback.dart';
import 'press_feedback.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/browser/browser.dart' as browser;
import 'package:steriaf/ui/version/reload_stub.dart'
    if (dart.library.js_interop) 'package:steriaf/ui/version/reload_web.dart'
    as web_app;

Future<void> _copyLink(BuildContext context, Uri link) async {
  String message;
  try {
    await Clipboard.setData(ClipboardData(text: link.toString()));
    message = 'Ссылка на здание скопирована';
  } catch (_) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ссылка на здание'),
        content: SelectableText(link.toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    return;
  }
  if (context.mounted) showSteriaNotice(context, message);
}

Future<void> shareBuilding(BuildContext context, Uri link) async {
  if (!browser.canShareLink(link)) return _copyLink(context, link);
  try {
    // User gesture opens the operating system share sheet. An aborted or
    // failed share must not silently copy the link without another tap.
    await browser.shareLink(link);
  } catch (_) {
    if (!context.mounted) return;
    showSteriaNotice(
      context,
      'Ссылка не отправлена',
      action: SnackBarAction(
        label: 'Копировать',
        onPressed: () => _copyLink(context, link),
      ),
    );
  }
}

Future<void> openBuildingDirections(BuildContext context, Uri link) async {
  try {
    if (await launchUrl(link, webOnlyWindowName: '_blank')) return;
  } catch (_) {}
  if (!context.mounted) return;
  showSteriaNotice(context, 'Не удалось открыть карту');
}

typedef PublicCardAction = Future<void> Function(
  BuildContext context,
  Uri link,
);

/// Common actions in both card designs. All effects require an explicit tap.
class BuildingCardActions extends StatelessWidget {
  const BuildingCardActions({
    super.key,
    required this.house,
    this.share = shareBuilding,
    this.directions = openBuildingDirections,
    this.appBase,
    this.leadingAction,
    this.sheetMode=false,this.sheetDraw,this.drawingInSession=false,
  });
  final HouseData house;
  final PublicCardAction share, directions;
  final Uri? appBase;
  /// A sheet can prepend its explicit draw chooser without changing the
  /// normal page's share/directions behavior or guessing eligibility.
  final Widget? leadingAction;
  final bool sheetMode,drawingInSession;
  final VoidCallback? sheetDraw;
  @override
  Widget build(BuildContext context) {
    final target = BuildingShareTarget.forHouse(house);
    final base = appBase ?? web_app.appUri;
    final publicBase =
        (base.scheme == 'https' || base.scheme == 'http') &&
            base.host.isNotEmpty
        ? base
        : Uri.parse('https://steria-team.github.io/steria-ui/');
    final shareLink = target?.link(publicBase);
    final route = buildingDirections(house);
    if(sheetMode){
      final colors=Theme.of(context).extension<GlassColors>();
      final accent=colors?.accent??Theme.of(context).colorScheme.primary;
      final actions=<_SheetCardAction>[
        if(sheetDraw!=null)_SheetCardAction(key:const ValueKey('map-building-draw'),
          icon:Icons.brush_outlined,label:drawingInSession?'Рисую…':'Нарисовать',accent:accent,onTap:sheetDraw),
        _SheetCardAction(key:const ValueKey('building-share'),icon:Icons.ios_share,
          label:'Поделиться',accent:accent,onTap:shareLink==null?null:()=>share(context,shareLink)),
        _SheetCardAction(key:const ValueKey('building-route'),icon:Icons.near_me,
          label:'Маршрут',accent:accent,onTap:route==null?null:()=>directions(context,route)),
      ];
      return Padding(padding:const EdgeInsets.only(top:4,bottom:8),child:LayoutBuilder(builder:(context,box){
        double minimum=44;
        final textStyle=DefaultTextStyle.of(context).style.merge(const TextStyle(fontSize:12,fontWeight:FontWeight.w600));
        for(final action in actions){
          final painter=TextPainter(text:TextSpan(text:action.label,style:textStyle),
            textDirection:Directionality.of(context),textScaler:MediaQuery.textScalerOf(context))..layout();
          minimum=math.max(minimum,painter.width.ceilToDouble()+12);painter.dispose();
        }
        final gaps=8*(actions.length-1);
        final cell=(box.maxWidth-gaps)/actions.length;
        // At normal type keep the three reference tiles in one row even if
        // a wide fallback font wraps its label; enlarged type still measures
        // actual glyphs and flows to the adaptive next row without clipping.
        final normalType=MediaQuery.textScalerOf(context).scale(12)<=12.5;
        if(cell>=minimum || normalType&&cell>=76){
          return Row(children:[for(final (i,action) in actions.indexed)...[
            if(i>0)const SizedBox(width:8),Expanded(child:action),
          ]]);
        }
        final width=box.maxWidth>minimum*2+8?(box.maxWidth-8)/2:box.maxWidth;
        return Wrap(spacing:8,runSpacing:8,children:[for(final action in actions)SizedBox(width:width,child:action)]);
      }));
    }
    final buttons = [
      if (leadingAction != null) leadingAction!,
      OutlinedButton.icon(
        key: const ValueKey('building-share'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(88, 44)),
        onPressed: shareLink == null ? null : () => share(context, shareLink),
        icon: const Icon(Icons.share_outlined),
        label: const Text('Поделиться'),
      ),
      Tooltip(
        message: route == null
            ? house.legacyIdentityAmbiguous
                  ? 'Точное местоположение здания не подтверждено'
                  : 'Координаты пока неизвестны'
            : 'Маршрут в Google Картах до здания',
        child: OutlinedButton.icon(
          key: const ValueKey('building-route'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: route == null ? null : () => directions(context, route),
          icon: const Icon(Icons.directions_outlined),
          label: const Text('Маршрут'),
        ),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 8, runSpacing: 4, children: buttons),
          if (shareLink == null || route == null)
            Text(
              shareLink == null && route == null
                  ? 'Ссылка и точное местоположение пока недоступны.'
                  : shareLink == null
                  ? 'Точная ссылка пока недоступна.'
                  : 'Координаты пока неизвестны.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

class _SheetCardAction extends StatelessWidget{
  const _SheetCardAction({super.key,required this.icon,required this.label,required this.accent,this.onTap});
  final IconData icon;final String label;final Color accent;final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>SteriaPressable(onTap:onTap,label:label,
    scale:1,highlight:true,child:ExcludeSemantics(child:Container(
      constraints:const BoxConstraints(minHeight:54),padding:const EdgeInsets.symmetric(horizontal:5,vertical:7),
      decoration:BoxDecoration(color:accent.withValues(alpha:.12),borderRadius:BorderRadius.circular(20)),
      child:Column(mainAxisSize:MainAxisSize.min,mainAxisAlignment:MainAxisAlignment.center,children:[
        Icon(icon,size:18,color:accent),const SizedBox(height:4),
        Text(label,textAlign:TextAlign.center,style:TextStyle(color:accent,fontWeight:FontWeight.w600,fontSize:12)),
      ]),
    )));
}
