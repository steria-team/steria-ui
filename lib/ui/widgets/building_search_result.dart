import 'package:flutter/material.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/research/research_trace_visuals.dart';
import 'building_card_facts.dart';
import 'steria_motion.dart';

enum SearchResultState {
  active, disconnected, uncertain, failed, filtered, partial, notFound,
  unidentified, quota, busy, unavailable, signIn, available, reading, idle,
}
enum SearchResultAction { none, check, signIn, signInAgain, start }

class SearchOutcome {
  const SearchOutcome(this.state, this.title, this.lines, this.action, {this.extras = const [], this.checkAlso = false});
  final SearchResultState state;
  final String title;
  final List<String> lines, extras;
  final SearchResultAction action;
  final bool checkAlso;
}

const _fieldOrder = ['years', 'style', 'purpose', 'original_purpose', 'architect',
  'address', 'opened', 'floors', 'series', 'name'];
const _fieldNames = {
  'years': 'год постройки', 'style': 'стиль', 'purpose': 'назначение',
  'original_purpose': 'первоначальное назначение', 'architect': 'архитектор',
  'address': 'адрес', 'opened': 'год открытия', 'floors': 'этажи', 'series': 'серия дома', 'name': 'название',
};
List<String> _ordered(Iterable<String> fields) {
  final selected = fields.toSet();
  return [for (final field in _fieldOrder) if (selected.contains(field)) field,
    ...selected.where((f) => !_fieldOrder.contains(f))];
}
String _names(Iterable<String> fields) =>
    _ordered(fields).map((f) => _fieldNames[f] ?? f).join(', ');
bool _searchField(CardFact f) => f.field != 'site_address' && f.field != 'year_candidate' && f.field != 'address_candidate';
bool _hasFact(CardFact f) => _searchField(f) && (f.field != 'years'
    ? f.known : f.accuracy?.conflict == true || primaryYearText(f).isNotEmpty);

/// The list is derived from only actual displayed facts, not missing_fields.
/// Year keeps its separate primary row but is included when unknown.
class SearchMissingFacts {
  SearchMissingFacts(List<CardFact> facts, Set<String> filtered)
      : unknown = _ordered(facts.where((f) => _searchField(f) && !_hasFact(f) &&
            !filtered.contains(f.field)).map((f) => f.field)),
        hidden = _ordered(facts.where((f) => _searchField(f) && !_hasFact(f) &&
            filtered.contains(f.field)).map((f) => f.field)),
        nothingKnown = !facts.any(_hasFact);
  final List<String> unknown, hidden;
  final bool nothingKnown;
  bool get hasBlock => unknown.isNotEmpty || hidden.isNotEmpty;
  bool get yearUnknown => unknown.contains('years');
  String get hiddenNames => _names(hidden);
  String get title => unknown.isEmpty && hidden.isNotEmpty
      ? 'Скрыто выбранной точностью'
      : nothingKnown && hidden.isEmpty
      ? 'О здании · пока нет сведений' : 'Пока не знаем';
  String get names {
    final text = _names(unknown);
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }
}

String _day(DateTime time, DateTime now) {
  final local = time.toLocal();
  const months = ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
    'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'];
  return '${local.day} ${months[local.month - 1]}${local.year == now.toLocal().year ? '' : ' ${local.year}'}';
}
String _time(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

/// Pure precedence from TЗ3: the existing state machine supplies actions.
/// No display state grants admission or a new retry.
SearchOutcome searchOutcome({
  required BuildingResearchAnswer? answer,
  required SearchMissingFacts missing,
  required ResearchAccuracy mode,
  required DateTime now,
  bool active = false, error = false, entryWait = false, reading = false,
  bool signIn = false, signInAgain = false, canStart = false, canCheck = false,
  bool attempted = false, hasPhoto = false, mytishchi = false,
}) {
  final status = answer?.status;
  final reason = answer?.reason;
  final completed = const {BuildingResearchStatus.known, BuildingResearchStatus.partial,
    BuildingResearchStatus.notFound}.contains(status);
  final hidden = _ordered(missing.hidden);
  final found = answer?.found ?? const <String>[];
  final owner = answer?.owner == true;
  final lines = <String>[];
  SearchResultState state;
  String title;
  SearchResultAction action = canCheck ? SearchResultAction.check : SearchResultAction.none;
  if (active) {
    state = SearchResultState.active; title = '';
  } else if (error) {
    state = SearchResultState.disconnected; title = 'Не удалось узнать, был ли поиск';
    lines.add('Сохранённые сведения на месте.');
  } else if (status == BuildingResearchStatus.unknown || entryWait ||
      attempted && status == BuildingResearchStatus.notTried) {
    state = SearchResultState.uncertain; title = 'Не знаем, чем закончился поиск';
    lines.add('Связь прервалась. Проверка состояния бесплатна и не запускает новый поиск.');
  } else if (status == BuildingResearchStatus.failed) {
    state = SearchResultState.failed; title = 'Поиск прервался из-за сбоя';
    lines.addAll(['Это не значит, что сведений нет: мы не успели проверить.',
      'Запустить поиск по этому дому снова пока нельзя.']);
  } else if (completed && found.isEmpty && hidden.isNotEmpty) {
    state = SearchResultState.filtered; title = 'Нашли, но скрыли: ${_names(hidden)}';
    lines.add(hidden.length == 1
      ? 'Сведение не проходит по выбранной точности «${mode.title}». Чтобы увидеть его, смените точность в настройках.'
      : 'Сведения не проходят по выбранной точности «${mode.title}». Чтобы увидеть их, смените точность в настройках.');
    lines.add('Новый поиск не понадобится.');
  } else if (status == BuildingResearchStatus.partial || status == BuildingResearchStatus.notFound) {
    state = status == BuildingResearchStatus.partial ? SearchResultState.partial : SearchResultState.notFound;
    title = state == SearchResultState.partial ? 'Искали, карточку дополнили' : 'Искали, но ничего не нашли';
    if (state == SearchResultState.partial && found.isNotEmpty) lines.add('Нашли: ${_names(found)}.');
    final at = answer?.searchedAt;
    lines.add('${at == null ? 'Поиск в интернете уже был.' : 'Поиск в интернете был ${_day(at, now)}.'} Каждый дом ищем один раз, чтобы не платить дважды.');
    if (owner && missing.yearUnknown) lines.add('Когда поиск года улучшится, здесь вернётся «Найти сведения».');
    if (hidden.isNotEmpty) lines.add('Ещё нашли, но скрыли точностью: ${_names(hidden)}.');
  } else if (const {'unidentified_building', 'ambiguous_building', 'identity_changed'}.contains(reason)) {
    state = SearchResultState.unidentified; title = 'Не можем точно определить здание';
    lines.add('Чтобы не перепутать его с соседним, поиск не запускаем.');
  } else if (const {'quota_exhausted', 'budget_exhausted'}.contains(reason)) {
    state = SearchResultState.quota; title = 'Лимит на сегодня исчерпан';
    final reset = answer?.resetAt;
    lines.add(reset == null ? 'Этот дом ещё не искали.'
        : 'Этот дом ещё не искали. Лимит обновится ${_day(reset, now)} в ${_time(reset)}.');
  } else if (reason == 'busy') {
    state = SearchResultState.busy; title = 'Сейчас идёт другой поиск';
    lines.add('Этот дом можно будет поискать, когда он закончится.');
  } else if (reason != null && reason != 'auth_required' && reason != 'all_known') {
    state = SearchResultState.unavailable; title = 'Поиск сейчас недоступен';
    lines.add(mytishchi && const {'disabled', 'unsupported_locality'}.contains(reason)
        ? 'Поиск сведений для Мытищ пока недоступен. Сохранённые сведения видны.'
        : 'Сохранённые сведения на месте.');
  } else if (signIn || signInAgain) {
    state = SearchResultState.signIn; title = 'Чтобы искать сведения, войдите';
    action = signInAgain ? SearchResultAction.signInAgain : SearchResultAction.signIn;
    lines.add(signInAgain ? 'Сеанс не подтверждён.' : 'Войдите, чтобы искать недостающие сведения.');
  } else if (canStart) {
    state = SearchResultState.available; title = 'Можно поискать в интернете';
    if (const {'not_found', 'unsupported'}.contains(answer?.freeStatus)) lines.add('В открытых базах ответа нет.');
    lines.add('Этот поиск может быть платным.');
    action = SearchResultAction.start;
    if (!owner) {
      if (answer?.remaining case final remaining?) lines.add('Осталось сегодня: $remaining');
      if (answer?.globalRemaining case final remaining?) lines.add('Общий лимит: $remaining');
    }
  } else {
    state = reading ? SearchResultState.reading : SearchResultState.idle; title = '';
  }
  // Internal free-source outcomes are not a second explanation after a web result.
  if (!active && !completed && status != BuildingResearchStatus.failed && state != SearchResultState.uncertain &&
      state != SearchResultState.disconnected) {
    if (answer?.freeStatus == 'failed') lines.add('Не удалось завершить бесплатную проверку.');
    if (answer?.freeStatus == 'unavailable' &&
        !(mytishchi && reason == 'unsupported_locality' && answer?.entryReason == 'unsupported_locality')) {
      lines.add('Бесплатная проверка сейчас недоступна.');
    }
  }
  final extras = <String>[];
  if (!active && owner) {
    final automatic = switch (answer?.autoStatus) {
      'failed' => 'Автоматическая задача владельца не завершилась.',
      'unknown' => 'Результат автоматической задачи не подтверждён.',
      _ => null,
    };
    if (automatic != null) extras.add(automatic);
    final automaticReason = switch (answer?.entryReason) {
      'budget_exhausted' || 'auto_budget_exhausted' => 'Дневной лимит автоматических задач исчерпан.',
      'budget_halted' || 'auto_budget_halted' => 'Автоматические платные задачи приостановлены.',
      _ => null,
    };
    if (automaticReason != null) extras.add(automaticReason);
    final photo = hasPhoto ? null : switch (answer?.autoImageStatus) {
      'failed' => 'Автоматическая иллюстрация не готова.',
      'unknown' => 'Результат автоматической иллюстрации не подтверждён.',
      'photo_lookup_pending' => 'Фото ещё проверяется.',
      'photo_lookup_failed' => 'Фото проверить не получилось.',
      'photo_not_found' => 'Подходящее фото не нашли.',
      'photo_lookup_not_supported' => 'Проверенный поиск фотографии пока недоступен.',
      _ => null,
    };
    if (photo != null) extras.add(photo);
  }
  return SearchOutcome(state, title, List.unmodifiable([...lines, ...extras]), action, extras: List.unmodifiable(extras),
      checkAlso: action == SearchResultAction.start && canCheck);
}

/// The same no-blur result surface in both Glass and Classic.
class BuildingSearchResult extends StatelessWidget {
  const BuildingSearchResult({super.key, required this.missing,
    required this.outcome, this.scene, this.action, this.history, this.reading = false});
  final SearchMissingFacts missing;
  final SearchOutcome outcome;
  final Widget? scene, action, history;
  final bool reading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final tones = TraceTones.of(context);
    final color = glass?.label ?? theme.colorScheme.onSurface;
    final (icon, iconColor) = switch (outcome.state) {
      SearchResultState.partial => (Icons.check_circle_outline, tones.good),
      SearchResultState.failed || SearchResultState.disconnected ||
        SearchResultState.uncertain || SearchResultState.quota || SearchResultState.busy =>
        (Icons.info_outline, tones.warn),
      SearchResultState.available || SearchResultState.filtered || SearchResultState.signIn =>
        (Icons.manage_search, tones.accent),
      _ => (Icons.manage_search, color),
    };
    final text = outcome.title.isEmpty && outcome.lines.isEmpty ? null :
      Semantics(container: true, liveRegion: true,
        label: [if (outcome.title.isNotEmpty) outcome.title, ...outcome.lines]
            .map((line) => line.endsWith('.') ? line : '$line.').join(' '),
        child: ExcludeSemantics(child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (outcome.title.isNotEmpty) ...[Icon(icon, size: 19, color: iconColor), const SizedBox(width: 9)],
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (outcome.title.isNotEmpty) Text(outcome.title, style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: color)),
                for (final line in outcome.lines)
                  Padding(padding: const EdgeInsets.only(top: 4),
                    child: Text(line, style: TextStyle(fontSize: 14, color: color))),
              ],
            )),
          ],
        )),
      );
    final hasBody = scene != null || action != null || text != null || reading;
    if (!missing.hasBlock) return Column(crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [if (scene != null) scene!, if (reading && scene == null)
        const LinearProgressIndicator(semanticsLabel: 'Читаю сведения…'),
        if (scene == null && (action != null || outcome.title.isEmpty ||
            outcome.state == SearchResultState.unidentified)) ?text
        else if (scene == null)
          for (final line in outcome.extras) Text(line, style: TextStyle(fontSize: 14, color: color)),
        if (action != null) action!, ?history]);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (hasBody) Padding(padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AnimatedSwitcher(
            duration: SteriaMotion.reduced(context) ? Duration.zero : const Duration(milliseconds: 160),
            // Fade the incoming scene/result only; an interrupted transition
            // never leaves a second cat key, ticker or semantic subtree mounted.
            layoutBuilder: (current, previous) => current ?? const SizedBox.shrink(),
            child: KeyedSubtree(key: ValueKey(scene != null ? 'active' : 'result'),
              child: scene ?? text ?? const SizedBox.shrink()),
          ),
          if (reading && scene == null) const LinearProgressIndicator(semanticsLabel: 'Читаю сведения…'),
          ?action,
        ])),
      ?history,
    ]);
    return Padding(key: const ValueKey('building-search-result'),
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: Text(missing.title, style: TextStyle(
          color: color, fontSize: 17, fontWeight: FontWeight.w700))),
        if (missing.names.isNotEmpty && !(missing.nothingKnown && missing.hidden.isEmpty))
          Padding(padding: const EdgeInsets.only(top: 4, bottom: 9),
            child: Text(missing.names, key: const ValueKey('unknown-building-fields'),
              style: TextStyle(fontSize: 14, color: color))),
        if (hasBody || history != null)
          glass == null
            ? DecoratedBox(decoration: BoxDecoration(color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(20)), child: body)
            : GlassSurface(radius: 20, blur: false, shadow: false, minTint: .8, child: body),
      ]));
  }
}
