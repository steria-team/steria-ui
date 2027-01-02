import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'building_sheet_controls.dart';
import 'steria_motion.dart';

/// The full building presentation has an internal Navigator, not another
/// overlay/route above the map. Existing typed sheet results are returned by
/// popping this nearest navigator. Ordinary pages never install this scope.
class BuildingSheetNavigationScope extends InheritedWidget {
  const BuildingSheetNavigationScope({super.key,required this.state,
    required this.rootTitle,required super.child});

  final BuildingSheetNavigatorState state;
  final String rootTitle;
  static BuildingSheetNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BuildingSheetNavigationScope>();

  Future<T?> step<T>(BuildContext context,WidgetBuilder builder,
    {String title='Подробнее',bool showTitle=true,bool compactHeader=false}) {
    final previous=ModalRoute.of(context)?.settings.name;
    return state.step<T>(builder,title:title,showTitle:showTitle,compactHeader:compactHeader,
      previousTitle:previous==null||previous==BuildingSheetNavigator.rootRoute
        ?rootTitle:previous);
  }

  @override
  bool updateShouldNotify(BuildingSheetNavigationScope oldWidget) =>
      oldWidget.state!=state||oldWidget.rootTitle!=rootTitle;
}

class BuildingSheetNavigator extends StatefulWidget {
  const BuildingSheetNavigator({super.key,required this.root,
    required this.rootTitle,required this.fullSettled});
  static const rootRoute='_steria-building-root';
  final WidgetBuilder root;
  final String rootTitle;
  final ValueListenable<bool> fullSettled;
  @override
  State<BuildingSheetNavigator> createState()=>BuildingSheetNavigatorState();
}

class BuildingSheetNavigatorState extends State<BuildingSheetNavigator> {
  final _navigator=GlobalKey<NavigatorState>();
  final _observer=_BuildingStepObserver();
  final _stepAtTop=<Route<dynamic>,bool>{};
  /// Scroll arbitration follows the currently visible step, not the root
  /// building left underneath the architect/source page.
  bool? get activeAtTop=>_observer.routes.length>1?(_stepAtTop[_observer.routes.last]??true):null;
  String get activeTitle=>_observer.names.lastOrNull==null||_observer.names.lastOrNull==BuildingSheetNavigator.rootRoute?widget.rootTitle:_observer.names.last!;
  late final _root=ValueNotifier<WidgetBuilder>(widget.root);

  bool back(){
    final navigator=_navigator.currentState;
    if(navigator==null||!navigator.canPop())return false;
    navigator.pop();return true;
  }

  Future<T?> step<T>(WidgetBuilder builder,{required String title,
    required String previousTitle,bool showTitle=true,bool compactHeader=false}){
    final navigator=_navigator.currentState;
    // No hidden partial sheet can launch an internal action. The root
    // building remains mounted while a step is presented or collapsed.
    if(!mounted||navigator==null||!widget.fullSettled.value)return Future<T?>.value(null);
    late final PageRouteBuilder<T> route;
    route=PageRouteBuilder<T>(
      settings:RouteSettings(name:title),
      transitionDuration:SteriaMotion.fade(context),
      reverseTransitionDuration:SteriaMotion.fade(context),
      pageBuilder:(context,_,__)=>_BuildingSheetStep(
        previousTitle:previousTitle,title:title,builder:builder,showTitle:showTitle,compactHeader:compactHeader,
        onScroll:(atTop)=>_stepAtTop[route]=atTop),
      transitionsBuilder:(_,animation,__,child)=>FadeTransition(opacity:animation,child:child),
    );
    return navigator.push<T>(route).whenComplete(()=>_stepAtTop.remove(route));
  }

  @override
  void didUpdateWidget(covariant BuildingSheetNavigator oldWidget){
    super.didUpdateWidget(oldWidget);
    if(widget.root!=oldWidget.root)_root.value=widget.root;
  }

  @override
  void dispose(){_root.dispose();super.dispose();}

  @override
  Widget build(BuildContext context)=>BuildingSheetNavigationScope(
    state:this,rootTitle:widget.rootTitle,
    child:Navigator(key:_navigator,observers:[_observer],
      onGenerateInitialRoutes:(_,__)=>[
        PageRouteBuilder<void>(
          settings:const RouteSettings(name:BuildingSheetNavigator.rootRoute),
          transitionDuration:Duration.zero,
          pageBuilder:(context,_,__)=>ValueListenableBuilder<WidgetBuilder>(
            valueListenable:_root,builder:(context,builder,_)=>builder(context)),
        ),
      ],
      onGenerateRoute:(_)=>null,
    ),
  );
}

class _BuildingStepObserver extends NavigatorObserver{
  final names=<String?>[];
  final routes=<Route<dynamic>>[];
  @override void didPush(Route<dynamic> route,Route<dynamic>? previousRoute){names.add(route.settings.name);routes.add(route);}
  @override void didPop(Route<dynamic> route,Route<dynamic>? previousRoute){if(names.isNotEmpty)names.removeLast();routes.remove(route);}
}

/// The user asked for step back, never a close cross. A step lives in the
/// same full sheet and its content can still return any existing typed value.
class _BuildingSheetStep extends StatelessWidget{
  const _BuildingSheetStep({required this.previousTitle,required this.title,
    required this.builder,required this.showTitle,required this.compactHeader,required this.onScroll});
  final String previousTitle,title;
  final WidgetBuilder builder;final bool showTitle,compactHeader;
  final ValueChanged<bool> onScroll;
  @override
  Widget build(BuildContext context)=>Material(
    color:BuildingSheetMetrics.page(context),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(compactHeader)BuildingDetailHeader(title:title,backLabel:'Назад · $previousTitle',
        backKey:const ValueKey('building-sheet-step-back'),onBack:()=>Navigator.of(context).pop())
      else ...[
      SizedBox(height:BuildingSheetMetrics.headerTop(context)),
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(
        key:const ValueKey('building-sheet-step-back'),
        onPressed:()=>Navigator.of(context).pop(),
        style:TextButton.styleFrom(minimumSize:const Size(44,44),visualDensity:VisualDensity.standard,tapTargetSize:MaterialTapTargetSize.padded),
        icon:const Icon(Icons.chevron_left),
        label:Text('Назад · $previousTitle',maxLines:1,
          overflow:TextOverflow.ellipsis))),
      if(showTitle)Semantics(header:true,child:Padding(
        padding:const EdgeInsets.symmetric(horizontal:16,vertical:4),
        child:Text(title,style:Theme.of(context).textTheme.titleLarge,
          textAlign:TextAlign.start))),
      ],
      Expanded(child:NotificationListener<ScrollNotification>(onNotification:(notification){
        if(notification.depth==0&&notification.metrics.axis==Axis.vertical)
          onScroll(notification.metrics.pixels<=notification.metrics.minScrollExtent+.5);
        return false;
      },child:Builder(builder:builder))),
    ]),
  );
}
