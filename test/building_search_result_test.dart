import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/theme/theme_data.dart' as classic;
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'package:steriaf/ui/research/owner_research_trace_button.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_search_result.dart';
import 'package:steriaf/ui/widgets/card_completion.dart';

CardFact f(String field, [String value = '']) => CardFact(field: field, title: field, value: value);
final now = DateTime(2027, 1, 2);
final missing = SearchMissingFacts([f('architect'), f('address','Дом 1'), f('purpose'),
  f('style'), f('original_purpose'), f('years')], {});
final hidden = SearchMissingFacts([f('years'), f('address','Дом 1'), f('architect'),f('style')], {'architect'});
BuildingResearchAnswer a(BuildingResearchStatus status, {String? reason, bool owner = false,
  DateTime? searchedAt, DateTime? resetAt, List<String> found = const [],
  String? freeStatus, String? autoStatus, String? autoImageStatus, String? entryReason,
  int? remaining, int? globalRemaining}) => BuildingResearchAnswer(
  status: status, stage: '', available: reason == null, reason: reason,
  owner: owner, searchedAt: searchedAt, resetAt: resetAt, found: found,
  freeStatus: freeStatus, autoStatus: autoStatus, autoImageStatus: autoImageStatus,
  entryReason: entryReason, remaining: remaining, globalRemaining: globalRemaining,
);

SearchOutcome result(BuildingResearchAnswer? answer, {SearchMissingFacts? facts,
  bool active=false, error=false, entryWait=false, reading=false, signIn=false,
  signInAgain=false, canStart=false, canCheck=false, attempted=false, hasPhoto=false,
  mytishchi=false}) => searchOutcome(answer: answer, missing: facts ?? missing,
    mode: ResearchAccuracy.strict, now: now, active: active, error: error,
    entryWait: entryWait, reading: reading, signIn: signIn, signInAgain: signInAgain,
    canStart: canStart, canCheck: canCheck, attempted: attempted, hasPhoto: hasPhoto,
    mytishchi: mytishchi);

void main() {
  test('only visible missing fields: year first, no hidden or known fields', () {
    expect(missing.names,'Год постройки, стиль, назначение, первоначальное назначение, архитектор');
    expect(hidden.names,'Год постройки, стиль');
    expect(hidden.hidden,['architect']);
    expect(missing.title,'Пока не знаем');
    expect(SearchMissingFacts([f('years'), f('style')],{}).title,'О здании · пока нет сведений');
    expect(SearchMissingFacts([f('years','—'), f('address')],{}).yearUnknown,isTrue);
    final conflict = CardFact(field:'years',title:'Год',value:'',accuracy:
      const BuildingFact(confidence:BuildingFactConfidence.conflict, conflict:true));
    expect(SearchMissingFacts([conflict,f('style','modern')],{}).hasBlock,isFalse);
    expect(SearchMissingFacts([f('years','2001'),f('style','modern')],{}).hasBlock,isFalse);
    expect(SearchMissingFacts([f('name'),f('series'),f('floors'),f('other')],{}).names,'Этажи, серия дома, название, other');
  });

  test('precedence and each primary state, with only permitted actions', () {
    const p=BuildingResearchStatus.partial, n=BuildingResearchStatus.notTried;
    final tests = [
      (result(a(p),active:true,error:true,entryWait:true), SearchResultState.active, SearchResultAction.none),
      (result(a(BuildingResearchStatus.unknown),error:true,entryWait:true,canCheck:true), SearchResultState.disconnected, SearchResultAction.check),
      (result(a(BuildingResearchStatus.failed),entryWait:true,canCheck:true), SearchResultState.uncertain, SearchResultAction.check),
      (result(a(BuildingResearchStatus.unknown),canCheck:true), SearchResultState.uncertain, SearchResultAction.check),
      (result(a(n),attempted:true,canCheck:true), SearchResultState.uncertain, SearchResultAction.check),
      (result(a(BuildingResearchStatus.failed),facts:hidden), SearchResultState.failed, SearchResultAction.none),
      (result(a(p),facts:hidden), SearchResultState.filtered, SearchResultAction.none),
      (result(a(p,found:['style']),facts:hidden), SearchResultState.partial, SearchResultAction.none),
      (result(a(p)), SearchResultState.partial, SearchResultAction.none),
      (result(a(BuildingResearchStatus.notFound)), SearchResultState.notFound, SearchResultAction.none),
      (result(a(n,reason:'unidentified_building')), SearchResultState.unidentified, SearchResultAction.none),
      (result(a(n,reason:'ambiguous_building')), SearchResultState.unidentified, SearchResultAction.none),
      (result(a(n,reason:'identity_changed')), SearchResultState.unidentified, SearchResultAction.none),
      (result(a(n,reason:'quota_exhausted'),canCheck:true), SearchResultState.quota, SearchResultAction.check),
      (result(a(n,reason:'budget_exhausted'),canCheck:true), SearchResultState.quota, SearchResultAction.check),
      (result(a(n,reason:'busy'),canCheck:true), SearchResultState.busy, SearchResultAction.check),
      (result(a(n,reason:'disabled'),canStart:true), SearchResultState.unavailable, SearchResultAction.none),
      (result(a(n,reason:'storage_unavailable')), SearchResultState.unavailable, SearchResultAction.none),
      (result(a(n,reason:'unknown_future')), SearchResultState.unavailable, SearchResultAction.none),
      (result(a(n,reason:'auth_required'),signIn:true), SearchResultState.signIn, SearchResultAction.signIn),
      (result(a(n,reason:'auth_required'),signInAgain:true), SearchResultState.signIn, SearchResultAction.signInAgain),
      (result(a(n),canStart:true), SearchResultState.available, SearchResultAction.start),
      (result(null,reading:true), SearchResultState.reading, SearchResultAction.none),
      (result(null), SearchResultState.idle, SearchResultAction.none),
      (result(a(BuildingResearchStatus.known,reason:'all_known')), SearchResultState.idle, SearchResultAction.none),
    ];
    for (final (outcome,state,action) in tests) {
      expect(outcome.state,state);expect(outcome.action,action);
    }
  });

  test('completed dates, hidden fields and conditional future eligibility', () {
    const status=BuildingResearchStatus.notFound;
    final o=result(a(status,owner:true,searchedAt:DateTime(2027,1,1),freeStatus:'unsupported',autoImageStatus:'photo_lookup_failed'));
    expect(o.lines,containsAll(['Поиск в интернете был 1 января. Каждый дом ищем один раз, чтобы не платить дважды.',
      'Когда поиск года улучшится, здесь вернётся «Найти сведения».','Фото проверить не получилось.']));
    expect(o.lines.last,'Фото проверить не получилось.');
    expect(o.lines.join(' '),isNot(contains('открытых базах')));
    expect(result(a(status,searchedAt:DateTime(2026,12,31))).lines.first,'Поиск в интернете был 31 декабря 2026. Каждый дом ищем один раз, чтобы не платить дважды.');
    expect(result(a(status)).lines.first,'Поиск в интернете уже был. Каждый дом ищем один раз, чтобы не платить дважды.');
    expect(result(a(status)).lines.join(' '),isNot(contains('вернётся')));
    expect(result(a(status,owner:true),facts:SearchMissingFacts([f('years','2020'),f('style')],{})).lines.join(' '),isNot(contains('вернётся')));
    expect(result(a(BuildingResearchStatus.partial,found:['style']),facts:hidden).lines,
      containsAll(['Нашли: стиль.','Ещё нашли, но скрыли точностью: архитектор.']));
    expect(result(a(BuildingResearchStatus.partial)).lines.join(' '),isNot(contains('Нашли:')));
    expect(result(a(BuildingResearchStatus.known),facts:hidden).title,'Нашли, но скрыли: архитектор');
    expect(result(a(BuildingResearchStatus.known),facts:SearchMissingFacts([f('years'),f('style'),f('architect')],{'style','architect'})).lines.first,
      startsWith('Сведения не проходят'));
  });

  test('free, quota, Mytishchi, owner and photo details are bounded and honest', () {
    const n=BuildingResearchStatus.notTried;
    for(final free in ['not_found','unsupported']) {
      final lines=result(a(n,freeStatus:free,remaining:3,globalRemaining:9),canStart:true).lines;
      expect(lines,containsAll(['В открытых базах ответа нет.','Этот поиск может быть платным.','Осталось сегодня: 3','Общий лимит: 9']));
    }
    expect(result(a(n,owner:true,remaining:3,globalRemaining:9),canStart:true).lines, ['Этот поиск может быть платным.']);
    expect(result(a(n,reason:'quota_exhausted',resetAt:DateTime(2027,1,2,7)),canCheck:true).lines.single,
      'Этот дом ещё не искали. Лимит обновится 2 января в 07:00.');
    expect(result(a(n,reason:'budget_exhausted')).lines.single,'Этот дом ещё не искали.');
    final locality=result(a(n,reason:'unsupported_locality',freeStatus:'unavailable',entryReason:'unsupported_locality'),mytishchi:true);
    expect(locality.lines.single,'Поиск сведений для Мытищ пока недоступен. Сохранённые сведения видны.');
    expect(result(a(n,reason:'unsupported_locality',freeStatus:'unavailable',entryReason:'storage_unavailable'),mytishchi:true).lines,
      contains('Бесплатная проверка сейчас недоступна.'));
    expect(result(a(n,freeStatus:'failed')).lines,contains('Не удалось завершить бесплатную проверку.'));
    expect(result(a(BuildingResearchStatus.failed,freeStatus:'failed')).lines,isNot(contains('Не удалось завершить бесплатную проверку.')));
    expect(result(a(n,owner:true,autoImageStatus:'photo_lookup_pending'),canStart:true,canCheck:true).checkAlso,isTrue);
    for(final (image,text) in [
      ('failed','Автоматическая иллюстрация не готова.'),
      ('unknown','Результат автоматической иллюстрации не подтверждён.'),
      ('photo_lookup_pending','Фото ещё проверяется.'),
      ('photo_lookup_failed','Фото проверить не получилось.'),
      ('photo_not_found','Подходящее фото не нашли.'),
      ('photo_lookup_not_supported','Проверенный поиск фотографии пока недоступен.'),
    ]) {
      final answer=a(n,owner:true,autoImageStatus:image);
      expect(result(answer,canCheck:image=='photo_lookup_pending').lines.last,text);
      expect(result(answer,hasPhoto:true).lines,isNot(contains(text)));
      expect(result(answer,active:true).lines,isEmpty);
    }
    expect(result(a(n,owner:true,autoStatus:'failed',entryReason:'auto_budget_exhausted')).lines,
      containsAll(['Автоматическая задача владельца не завершилась.','Дневной лимит автоматических задач исчерпан.']));
    expect(result(a(n,owner:true,autoStatus:'unknown',entryReason:'budget_halted')).lines,
      containsAll(['Результат автоматической задачи не подтверждён.','Автоматические платные задачи приостановлены.']));
    expect(result(a(n,owner:false,autoStatus:'unknown',entryReason:'budget_halted')).lines,isEmpty);
  });

  test('old server and exact optional searched_at parsing', () {
    const identity=BuildingResearchIdentity('msk','msk-osm-way-1');
    final raw={'city':'msk','requested_id':identity.id,'status':'partial','search_available':false};
    expect(BuildingResearchAnswer.parse(raw,identity)?.searchedAt,isNull);
    expect(BuildingResearchAnswer.parse({...raw,'searched_at':'invalid'},identity)?.searchedAt,isNull);
    expect(BuildingResearchAnswer.parse({...raw,'searched_at':'2027-01-01T06:00:00Z'},identity)?.searchedAt,DateTime.utc(2027,1,1,6));
  });

  testWidgets('no missing facts: no block, original history and identity warning stay separate', (tester) async {
    final complete = SearchMissingFacts([f('years','2020'),f('style','Модерн')],{});
    final outcome = result(a(BuildingResearchStatus.notTried,reason:'unidentified_building'),facts:complete);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:BuildingSearchResult(
      missing:complete,outcome:outcome,history:const Text('Ход поиска')))));
    expect(find.byKey(const ValueKey('building-search-result')),findsNothing);
    expect(find.text('Не можем точно определить здание'),findsOneWidget);
    expect(find.text('Ход поиска'),findsOneWidget);
    // No active state or action required, but a distinct photo failure survives
    // and the absent missing-fields block is not reintroduced.
    final photo = result(a(BuildingResearchStatus.partial,owner:true,autoImageStatus:'photo_lookup_failed'),facts:complete);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:BuildingSearchResult(
      missing:complete,outcome:photo,history:const Text('Ход поиска')))));
    expect(find.byKey(const ValueKey('building-search-result')),findsNothing);
    expect(find.text('Фото проверить не получилось.'),findsOneWidget);
    expect(find.text('Искали, карточку дополнили'),findsNothing);
  });

  test('result text contrast is at least 4.5:1 in both actual themes', () {
    double ratio(Color foreground, Color background) {
      final a = foreground.computeLuminance(), b = background.computeLuminance();
      return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    }
    for (final theme in [classic.ThemeBlack().themeData, classic.classicDarkThemeData()]) {
      expect(ratio(theme.colorScheme.onSurface, theme.colorScheme.surfaceContainer),
        greaterThanOrEqualTo(4.5));
    }
    // The result pane has minTint .8; even the least opaque bottom of
    // GlassSurface (0.10 + (0.88-0.10)*.8) over the worst possible backdrop
    // retains sufficient contrast for its primary text color.
    const minAlpha = .10 + (.88 - .10) * .8;
    for (final (colors, backdrop) in [
      (GlassColors.light, Colors.black), (GlassColors.dark, Colors.white),
    ]) {
      final bg = Color.alphaBlend(colors.glass.withValues(alpha: minAlpha), backdrop);
      expect(ratio(colors.label, bg), greaterThanOrEqualTo(4.5));
    }
  });

  for (final glass in [false, true]) {
    for (final brightness in Brightness.values) {
      testWidgets('actual compact theme keeps 44pt hit targets: glass=$glass $brightness',
          (tester) async {
        tester.view.physicalSize = const Size(320, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final handle = tester.ensureSemantics();
        SharedPreferences.setMockInitialValues({'account.session': 'owner'});
        final account = await AccountCubit.load();
        final theme = (glass ? glassThemeData(brightness) : withClassicResponse(
          brightness == Brightness.dark ? classic.classicDarkThemeData() : classic.ThemeBlack().themeData,
        )).copyWith(visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap);
        const labels = ['Найти сведения', 'Проверить состояние', 'Войти снова', 'Войти через Яндекс'];
        final taps = <String>[];
        final calls = <http.Request>[];
        await http.runWithClient(() async {
          await tester.pumpWidget(MultiBlocProvider(providers: [
            BlocProvider(create: (_) => AppearanceCubit()),
            BlocProvider.value(value: account),
          ], child: MaterialApp(theme: theme, home: Scaffold(
            body: SingleChildScrollView(child: BuildingSearchResult(
              missing: missing,
              outcome: result(a(BuildingResearchStatus.notFound, owner: true,
                searchedAt: DateTime(2027, 1, 1))),
              action: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final label in labels) CardAction(label, () => taps.add(label))]),
              history: const OwnerResearchTraceButton(
                city: 'msk', feature: 'msk-osm-way-1236687632',
                title: '2-я Квесисская улица, 24 к3'),
            )),
          ))));
          await tester.pumpAndSettle();
          for (final label in labels) {
            final action = find.widgetWithText(CardAction, label);
            final hit = find.descendant(of: action,
              matching: glass ? find.byType(Pressable) : find.byType(OutlinedButton));
            expect(hit, findsOneWidget);
            final rect = tester.getRect(hit);
            expect(rect.height, greaterThanOrEqualTo(44), reason: label);
            expect(tester.getSemantics(hit).rect.height, greaterThanOrEqualTo(44), reason: label);
            await tester.ensureVisible(hit);
            await tester.pumpAndSettle();
            // Exercise the edge, not just the middle of a visually padded row.
            await tester.tapAt(tester.getCenter(hit) + const Offset(0, -21));
            await tester.pumpAndSettle();
          }
          expect(taps, labels);
          final history = find.byKey(const ValueKey('owner-research-trace'));
          expect(history, findsOneWidget);
          expect(tester.getSize(history).height, greaterThanOrEqualTo(44));
          expect(tester.getSemantics(history).rect.height, greaterThanOrEqualTo(44));
          expect(calls, hasLength(1));
          expect(calls.single.method, 'GET');
          expect(calls.single.url.path, '/v1/feature/msk-osm-way-1236687632/research/traces');
          expect(calls.single.headers['Authorization'], 'Bearer owner');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        }, () => MockClient((request) async {
          calls.add(request);
          return http.Response('{"runs":[],"total":0}', 200);
        }));
        handle.dispose();
        await account.close();
      });
    }
  }

  testWidgets('shared-card screen-reader result has natural sentence boundaries', (tester) async {
    final handle = tester.ensureSemantics();
    Future<void> show(SearchOutcome outcome) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: BuildingSearchResult(
        missing: missing, outcome: outcome,
      ))));
      await tester.pumpAndSettle();
    }
    // Exact terminal state of «2-я Квесисская улица, 24 к3» in production.
    await show(result(a(BuildingResearchStatus.notFound,
      owner: true, searchedAt: DateTime(2027, 1, 1),
      autoImageStatus: 'photo_lookup_failed')));
    const expected = 'Искали, но ничего не нашли. Поиск в интернете был 1 января. '
        'Каждый дом ищем один раз, чтобы не платить дважды. '
        'Когда поиск года улучшится, здесь вернётся «Найти сведения». '
        'Фото проверить не получилось.';
    final live = find.bySemanticsLabel(expected);
    expect(live, findsOneWidget);
    expect(tester.getSemantics(live).getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    expect(find.bySemanticsLabel(RegExp(r'\.\.')), findsNothing);

    // Optional quota lines have no visual punctuation; they still need pauses.
    await show(result(a(BuildingResearchStatus.notTried,
      remaining: 7, globalRemaining: 12), canStart: true));
    expect(find.bySemanticsLabel('Можно поискать в интернете. Этот поиск может быть платным. '
        'Осталось сегодня: 7. Общий лимит: 12.'), findsOneWidget);

    // An outcome without a title must not acquire a leading period.
    await show(const SearchOutcome(SearchResultState.idle, '',
      ['Фото ещё проверяется.'], SearchResultAction.none));
    expect(find.bySemanticsLabel('Фото ещё проверяется.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('cat-to-result transition has one live result, reduced motion immediate', (tester) async {
    Widget show({required bool active, required bool reduced}) => MaterialApp(home:
      MediaQuery(data:MediaQueryData(disableAnimations:reduced),child:Scaffold(
        body:BuildingSearchResult(missing:missing,
          outcome:result(a(active?BuildingResearchStatus.running:BuildingResearchStatus.notFound),active:active),
          scene:active?const Text('Котик ищет'):null,
        ),
      )));
    final handle=tester.ensureSemantics();
    await tester.pumpWidget(show(active:true,reduced:false));
    expect(find.text('Котик ищет'),findsOneWidget);
    await tester.pumpWidget(show(active:false,reduced:false));
    await tester.pumpAndSettle();
    expect(find.text('Котик ищет'),findsNothing);
    expect(find.text('Искали, но ничего не нашли'),findsOneWidget);
    final live=find.bySemanticsLabel(RegExp('Искали, но ничего не нашли'));
    expect(live,findsOneWidget);
    expect(tester.getSemantics(live).getSemanticsData().flagsCollection.isLiveRegion,isTrue);
    await tester.pumpWidget(show(active:true,reduced:true));
    await tester.pumpWidget(show(active:false,reduced:true));
    await tester.pump();
    expect(find.text('Котик ищет'),findsNothing);
    expect(find.text('Искали, но ничего не нашли'),findsOneWidget);
    handle.dispose();
  });

  for(final glass in [false,true]) {
    for(final brightness in Brightness.values) {
      for(final width in [320.0,390.0]) {
        testWidgets('result layout glass=$glass $brightness $width with enlarged text', (tester) async {
          tester.view.physicalSize=Size(width,850); tester.view.devicePixelRatio=1;
          addTearDown(tester.view.reset);
          final outcome=result(a(BuildingResearchStatus.notFound,owner:true,searchedAt:DateTime(2027,1,1),
            autoImageStatus:'photo_lookup_pending'),canCheck:true);
          var checks=0, histories=0;
          await tester.pumpWidget(BlocProvider(create:(_)=>AppearanceCubit(),child:MaterialApp(
            theme:glass?glassThemeData(brightness):ThemeData(brightness:brightness),
            home:MediaQuery(data:const MediaQueryData(textScaler:TextScaler.linear(1.6)),child:Scaffold(
              body:SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(16),child:BuildingSearchResult(
                missing:missing,outcome:outcome,action:CardAction('Проверить состояние',()=>checks++),
                history:TextButton(onPressed:()=>histories++,child:const Text('Ход поиска')),
              ))),
            )),
          )));
          expect(find.text('Пока не знаем'),findsOneWidget);
          expect(find.text(missing.names),findsOneWidget);
          expect(find.text('Искали, но ничего не нашли'),findsOneWidget);
          expect(find.text('Фото ещё проверяется.'),findsOneWidget);
          expect(tester.getRect(find.byType(CardAction)).height,greaterThanOrEqualTo(44));
          for(final label in ['Проверить состояние','Ход поиска']) {
            final target=find.text(label);
            await tester.ensureVisible(target); await tester.pumpAndSettle();
            await tester.tap(target); await tester.pumpAndSettle();
          }
          expect(checks,1); expect(histories,1); expect(tester.takeException(),isNull);
          // Exercise every other mockup/table-state layout at the same
          // physical width, design, theme and 1.6 text scale (Chrome too).
          for (final model in [
            result(a(BuildingResearchStatus.notTried),canStart:true),
            result(a(BuildingResearchStatus.running),active:true),
            result(a(BuildingResearchStatus.partial,found:['style'],searchedAt:DateTime(2027,1,1))),
            result(a(BuildingResearchStatus.failed)),
            result(a(BuildingResearchStatus.unknown),canCheck:true),
            result(a(BuildingResearchStatus.notTried,reason:'quota_exhausted',resetAt:DateTime(2027,1,2,7)),canCheck:true),
            result(a(BuildingResearchStatus.partial),facts:hidden),
            result(a(BuildingResearchStatus.notTried,reason:'unidentified_building')),
            result(a(BuildingResearchStatus.notTried,reason:'busy'),canCheck:true),
            result(a(BuildingResearchStatus.notTried,reason:'disabled')),
            result(a(BuildingResearchStatus.notTried,reason:'auth_required'),signIn:true),
            result(null,error:true,canCheck:true),
          ]) {
            await tester.pumpWidget(BlocProvider(create:(_)=>AppearanceCubit(),child:MaterialApp(
              theme:glass?glassThemeData(brightness):ThemeData(brightness:brightness),
              home:MediaQuery(data:const MediaQueryData(textScaler:TextScaler.linear(1.6),disableAnimations:true),child:Scaffold(
                body:SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(16),child:BuildingSearchResult(
                  missing:model.state==SearchResultState.filtered?hidden:missing,
                  outcome:model,
                  scene:model.state==SearchResultState.active?const Text('Ищу веб-источники'):null,
                  action:model.action==SearchResultAction.none?null:CardAction(
                    model.action==SearchResultAction.start?'Найти сведения':model.action==SearchResultAction.signIn?'Войти':'Проверить состояние',(){}),
                ))),
              )),
            )));
            await tester.pumpAndSettle();
            if(model.title.isNotEmpty) expect(find.text(model.title),findsOneWidget);
            else expect(find.text('Ищу веб-источники'),findsOneWidget);
            expect(tester.takeException(),isNull,reason:model.state.toString());
          }
        });
      }
    }
  }
}
