import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'steria_motion.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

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
    {String title='Подробнее',bool showTitle=true}) {
    final previous=ModalRoute.of(context)?.settings.name;
    return state.step<T>(builder,title:title,showTitle:showTitle,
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
  String get activeTitle=>_observer.names.lastOrNull==null||_observer.names.lastOrNull==BuildingSheetNavigator.rootRoute?widget.rootTitle:_observer.names.last!;
  late final _root=ValueNotifier<WidgetBuilder>(widget.root);

  bool back(){
    final navigator=_navigator.currentState;
    if(navigator==null||!navigator.canPop())return false;
    navigator.pop();return true;
  }

  Future<T?> step<T>(WidgetBuilder builder,{required String title,
    required String previousTitle,bool showTitle=true}){
    final navigator=_navigator.currentState;
    // No hidden partial sheet can launch an internal action. The root
    // building remains mounted while a step is presented or collapsed.
    if(!mounted||navigator==null||!widget.fullSettled.value)return Future<T?>.value(null);
    return navigator.push<T>(PageRouteBuilder<T>(
      settings:RouteSettings(name:title),
      transitionDuration:SteriaMotion.fade(context),
      reverseTransitionDuration:SteriaMotion.fade(context),
      pageBuilder:(context,_,__)=>_BuildingSheetStep(
        previousTitle:previousTitle,title:title,builder:builder,showTitle:showTitle),
      transitionsBuilder:(_,animation,__,child)=>FadeTransition(opacity:animation,child:child),
    ));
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
  @override void didPush(Route<dynamic> route,Route<dynamic>? previousRoute){names.add(route.settings.name);}
  @override void didPop(Route<dynamic> route,Route<dynamic>? previousRoute){if(names.isNotEmpty)names.removeLast();}
}

/// The user asked for step back, never a close cross. A step lives in the
/// same full sheet and its content can still return any existing typed value.
class _BuildingSheetStep extends StatelessWidget{
  const _BuildingSheetStep({required this.previousTitle,required this.title,
    required this.builder,required this.showTitle});
  final String previousTitle,title;
  final WidgetBuilder builder;final bool showTitle;
  @override
  Widget build(BuildContext context)=>Material(
    color:Theme.of(context).extension<GlassColors>()?.background??Theme.of(context).colorScheme.surface,
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const SizedBox(height:44), // Keep the physical grip target clear of Back.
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
      Expanded(child:Builder(builder:builder)),
    ]),
  );
}
