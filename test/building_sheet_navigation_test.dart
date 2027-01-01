import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';

void main(){
  testWidgets('typed internal steps, Back goes previous step, partial cannot open, root never remounts', (tester) async {
    final full=ValueNotifier<bool>(false);
    final rootCounter=ValueNotifier<int>(0);
    addTearDown(full.dispose);addTearDown(rootCounter.dispose);
    final navigator=GlobalKey<BuildingSheetNavigatorState>();
    final outer=GlobalKey<NavigatorState>();
    int? result;int calls=0;bool? sourceResult;
    Widget root(BuildContext context)=>Column(children:[
      ValueListenableBuilder<int>(valueListenable:rootCounter,builder:(_,n,__)=>Text('Дом: $n')),
      TextButton(onPressed:()=>rootCounter.value++, child:const Text('Изменить состояние')),
      TextButton(child:const Text('Нарисовать'),onPressed:()async{
        result=await showSteriaSheet<int>(context:context,stepTitle:'Как нарисовать?',builder:(step)=>Column(children:[
          TextButton(onPressed:()=>Navigator.of(step).pop(7),child:const Text('Выбрать ИИ')),
          TextButton(child:const Text('Источники'),onPressed:()async{
            sourceResult=await showSteriaSheet<bool>(context:step,stepTitle:'Источники',builder:(source)=>Center(
              child:TextButton(onPressed:()=>Navigator.of(source).pop(true),child:const Text('Сохранить выбор'))));
          }),
        ]));
        calls++;
      }),
    ]);
    await tester.pumpWidget(MaterialApp(navigatorKey:outer,home:Scaffold(
      body:BuildingSheetNavigator(key:navigator,root:root,rootTitle:'Дом',fullSettled:full),
    )));
    await tester.tap(find.text('Изменить состояние'));await tester.pump();
    await tester.tap(find.text('Нарисовать'));await tester.pumpAndSettle();
    expect(calls,1);expect(result,isNull);expect(find.text('Дом: 1'),findsOneWidget);
    expect(navigator.currentState!.back(),isFalse);
    full.value=true;
    await tester.tap(find.text('Нарисовать'));await tester.pumpAndSettle();
    expect(find.text('Как нарисовать?'),findsOneWidget);
    expect(find.text('Назад · Дом'),findsOneWidget);
    expect(outer.currentState!.canPop(),isFalse);
    expect(find.byType(BottomSheet),findsNothing);
    await tester.tap(find.text('Источники'));await tester.pumpAndSettle();
    expect(find.text('Назад · Как нарисовать?'),findsOneWidget);
    // Closing this step does not close the selected building's previous step.
    expect(navigator.currentState!.back(),isTrue);
    await tester.pumpAndSettle();
    expect(sourceResult,isNull);expect(find.text('Как нарисовать?'),findsOneWidget);
    await tester.tap(find.text('Источники'));await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить выбор'));await tester.pumpAndSettle();
    expect(sourceResult,isTrue);
    await tester.tap(find.text('Выбрать ИИ'));await tester.pumpAndSettle();
    expect(result,7);expect(calls,2);expect(find.text('Дом: 1'),findsOneWidget);
    expect(outer.currentState!.canPop(),isFalse);
    expect(navigator.currentState!.back(),isFalse);
    await tester.tap(find.text('Нарисовать'));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('building-sheet-step-back')));await tester.pumpAndSettle();
    expect(result,isNull);expect(calls,3);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
