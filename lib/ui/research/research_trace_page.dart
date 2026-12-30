import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/map/research_trace.dart';
import 'package:steriaf/ui/glass/glass_route.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

/// Owner diagnostics are fetched afresh on entry. No operation in this page
/// starts research or generation, even when an old record has no trace.
class ResearchTracePage extends StatefulWidget {
  const ResearchTracePage({
    super.key,
    required this.city,
    required this.feature,
    required this.title,
  });

  final String city, feature, title;
  static const pollInterval = Duration(seconds: 3);

  static Future<void> open(
    BuildContext context, {
    required String city,
    required String feature,
    required String title,
  }) {
    Widget page(BuildContext _) =>
        ResearchTracePage(city: city, feature: feature, title: title);
    final glass = Theme.of(context).extension<GlassColors>() != null;
    return Navigator.of(context).push(
      glass
          ? GlassRoute(
              builder: page,
              reduceMotion: MediaQuery.disableAnimationsOf(context),
            )
          : MaterialPageRoute(builder: page),
    );
  }

  @override
  State<ResearchTracePage> createState() => _ResearchTracePageState();
}

class _ResearchTracePageState extends State<ResearchTracePage>
    with WidgetsBindingObserver {
  final _repository = const ResearchTraceRepository();
  Timer? _poll;
  int _generation = 0;
  bool _foreground = true, _busy = false, _rawExpanded = false;
  String? _session, _selected, _error, _detailError;
  bool _unavailable = false;
  int? _next, _total;
  DateTime? _lastUpdated;
  List<ResearchTraceSummary> _runs = const [];
  ResearchTraceRun? _detail;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resetSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _poll?.cancel();
    if (_foreground && mounted && !_busy) _loadList(automatic: true);
  }

  void _resetSession() {
    _generation++;
    _poll?.cancel();
    final session = context.read<AccountCubit>().state.session;
    setState(() {
      _session = session;
      _busy = false;
      _runs = const [];
      _detail = null;
      _selected = null;
      _next = null;
      _total = null;
      _lastUpdated = null;
      _unavailable = false;
      _rawExpanded = false;
      _error = session == null ? 'Войдите в аккаунт владельца.' : null;
      _detailError = null;
    });
    if (session != null) _loadList();
  }

  bool _current(int generation, String session) =>
      mounted &&
      generation == _generation &&
      context.read<AccountCubit>().state.session == session;

  void _deny(ResearchTraceDenied denied) {
    _poll?.cancel();
    setState(() {
      // Access may have been revoked while the page was open.
      _runs = const [];
      _detail = null;
      _selected = null;
      _next = null;
      _total = null;
      _lastUpdated = null;
      _rawExpanded = false;
      _busy = false;
      _unavailable = false;
      _detailError = null;
      _error = denied.code == 401
          ? 'Сессия истекла. Войдите в аккаунт владельца.'
          : 'Журнал доступен только владельцу.';
    });
  }

  void _schedule() {
    _poll?.cancel();
    if (_foreground && _runs.any((r) => r.active)) {
      _poll = Timer(ResearchTracePage.pollInterval, () {
        if (mounted && !_busy) _loadList(automatic: true);
      });
    }
  }

  Future<void> _loadList({bool more = false, bool automatic = false}) async {
    final session = context.read<AccountCubit>().state.session;
    if (session == null || _busy || (more && _next == null)) return;
    final generation = ++_generation;
    _poll?.cancel();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await _repository.list(
        city: widget.city,
        feature: widget.feature,
        session: session,
        offset: more ? _next! : 0,
      );
      if (!_current(generation, session)) return;
      if (page == null) {
        setState(() {
          _unavailable = true;
          _runs = const [];
          _detail = null;
          _selected = null;
          _total = null;
          _next = null;
          _lastUpdated = null;
          _rawExpanded = false;
          _detailError = null;
        });
        return;
      }

      // Preserve already loaded previous runs, but let newly returned
      // summaries replace their earlier versions.
      final retainOlder = automatic && page.nextOffset != null;
      final merged = <String, ResearchTraceSummary>{
        if (!more)
          for (final run in page.runs) run.id: run,
        if (more || retainOlder)
          for (final run in _runs)
            if (more ||
                (!run.active && !page.runs.any((fresh) => fresh.id == run.id)))
              run.id: run,
        if (more)
          for (final run in page.runs) run.id: run,
      };
      final runs = merged.values.toList(growable: false);
      final oldSelection = _selected;
      final selection = runs.any((r) => r.id == oldSelection)
          ? oldSelection
          : runs.firstOrNull?.id;
      final selectedSummary = runs.where((r) => r.id == selection).firstOrNull;
      setState(() {
        _unavailable = false;
        _runs = runs;
        _total = page.total;
        _next = retainOlder && runs.length > page.runs.length
            ? _next
            : page.nextOffset;
        _lastUpdated = DateTime.now();
        _selected = selection;
        if (oldSelection != selection) {
          _detail = null;
          _detailError = null;
          _rawExpanded = false;
        }
      });
      if (selection != null &&
          (!automatic ||
              _detail?.summary.id != selection ||
              selectedSummary?.active == true ||
              _detail?.summary.active == true)) {
        await _fetchDetail(generation, session, selection);
      }
    } on ResearchTraceDenied catch (denied) {
      if (_current(generation, session)) _deny(denied);
    } catch (_) {
      if (_current(generation, session)) {
        setState(
          () => _error = 'Не удалось загрузить журнал. Повторите запрос.',
        );
      }
    } finally {
      if (_current(generation, session)) {
        setState(() => _busy = false);
        _schedule();
      }
    }
  }

  Future<void> _fetchDetail(int generation, String session, String run) async {
    try {
      final result = await _repository.detail(
        city: widget.city,
        feature: widget.feature,
        run: run,
        session: session,
      );
      if (!_current(generation, session) || _selected != run) return;
      setState(() {
        _detail = result;
        _detailError = result == null
            ? 'Подробности этого запуска не сохранены или недоступны.'
            : null;
      });
    } on ResearchTraceDenied catch (denied) {
      if (_current(generation, session)) _deny(denied);
    } catch (_) {
      if (_current(generation, session) && _selected == run) {
        setState(() => _detailError = 'Не удалось загрузить подробности.');
      }
    }
  }

  Future<void> _select(String run) async {
    final session = context.read<AccountCubit>().state.session;
    if (session == null || _busy || run == _selected) return;
    _poll?.cancel();
    final generation = ++_generation;
    setState(() {
      _selected = run;
      _detail = null;
      _detailError = null;
      _rawExpanded = false;
      _busy = true;
    });
    await _fetchDetail(generation, session, run);
    if (_current(generation, session)) {
      setState(() => _busy = false);
      _schedule();
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassColors>();
    final account = context.watch<AccountCubit>().state.session;
    final children = account != _session
        ? <Widget>[const Text('Проверяем доступ…')]
        : _sections(context, glass);
    return BlocListener<AccountCubit, AccountState>(
      listenWhen: (old, now) => old.session != now.session,
      listener: (_, __) => _resetSession(),
      child: glass != null
          ? GlassBackground(
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: GlassPage(
                  title: 'Ход поиска',
                  onBack: () => Navigator.maybePop(context),
                  children: children,
                ),
              ),
            )
          : Scaffold(
              appBar: AppBar(title: const Text('Ход поиска')),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: children,
                ),
              ),
            ),
    );
  }

  List<Widget> _sections(BuildContext context, GlassColors? glass) {
    final selected = _runs.where((run) => run.id == _selected).firstOrNull;
    final run = _detail;
    return [
      _panel(
        context,
        children: [
          Text(
            widget.title,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text('Закрытый журнал владельца · только просмотр'),
          const SizedBox(height: 4),
          SelectableText(widget.feature, style: _secondary(context)),
          if (_lastUpdated != null)
            Text(
              'Обновлено: ${_date(_lastUpdated)}',
              style: _secondary(context),
            ),
          const SizedBox(height: 10),
          _action(
            context,
            'Обновить журнал',
            Icons.refresh,
            _busy || _session == null ? null : () => _loadList(),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(),
            ),
        ],
      ),
      if (_error != null) _panel(context, children: [Text(_error!)]),
      if (_unavailable)
        _panel(
          context,
          children: [
            const Text(
              'Журнал недоступен для этого объекта. Возможно, сервер ещё не сохранял трассы.',
            ),
          ],
        )
      else if (_runs.isEmpty && !_busy && _error == null)
        _panel(
          context,
          children: [
            const Text(
              'Сохранённых запусков пока нет. Старые поиски могли выполняться до появления журнала.',
            ),
          ],
        ),
      if (_runs.isNotEmpty) ...[
        _panel(
          context,
          title: 'Запуски',
          children: [
            Text(
              'Найдено: ${_total ?? _runs.length}',
              style: _secondary(context),
            ),
            if (_runs.any((r) => r.active))
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Активный запуск: обновляем каждые 3 секунды.'),
              ),
            const SizedBox(height: 10),
            for (final item in _runs) ...[
              _runRow(context, item, glass),
              const SizedBox(height: 6),
            ],
            if (_next != null)
              _action(
                context,
                'Предыдущие запуски',
                Icons.expand_more,
                _busy ? null : () => _loadList(more: true),
              ),
          ],
        ),
        if (selected != null) _summary(context, run?.summary ?? selected),
        if (_detailError != null)
          _panel(
            context,
            children: [
              Text(_detailError!),
              _action(
                context,
                'Повторить',
                Icons.refresh,
                _busy ? null : () => _loadList(),
              ),
            ],
          ),
        if (run != null && run.summary.id == _selected) ...[
          _events(context, run),
          if (run.retrieval.isNotEmpty ||
              run.summary.researchAlgorithm == 'managed')
            _retrieval(context, run),
          _raw(context, run),
          _facts(context, run),
          _photos(context, run),
          _saved(context, run),
          if (run.summary.researchScope == 'site' || run.savedSiteFacts != null)
            _savedSite(context, run),
          _errors(context, run),
        ],
      ],
      const SizedBox(height: 16),
    ];
  }

  Widget _runRow(
    BuildContext context,
    ResearchTraceSummary run,
    GlassColors? glass,
  ) {
    final selected = _selected == run.id;
    final child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
      child: Row(
        children: [
          Icon(
            selected
                ? CupertinoIcons.checkmark_circle_fill
                : CupertinoIcons.circle,
            color: glass?.accent ?? Theme.of(context).colorScheme.primary,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _date(run.startedAt),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(_status(run.status), style: _secondary(context)),
              ],
            ),
          ),
          const Icon(CupertinoIcons.chevron_forward, size: 16),
        ],
      ),
    );
    return Semantics(
      key: ValueKey('research-run-${run.id}'),
      button: true,
      selected: selected,
      child: glass != null
          ? Pressable(
              onTap: () => _select(run.id),
              child: GlassSurface(
                radius: 18,
                shadow: false,
                blur: false,
                minTint: selected ? .7 : .35,
                child: child,
              ),
            )
          : Material(
              color: selected
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(onTap: () => _select(run.id), child: child),
            ),
    );
  }

  Widget _summary(BuildContext context, ResearchTraceSummary summary) => _panel(
    context,
    title: 'Обзор запуска',
    children: [
      _line(context, 'Состояние', _status(summary.status)),
      _line(context, 'Начало', _date(summary.startedAt)),
      _line(context, 'Завершение', _date(summary.finishedAt)),
      _line(context, 'Длительность', _duration(summary.durationMs)),
      _line(context, 'Этап', _stage(summary.stage)),
      _line(context, 'Алгоритм', summary.algorithm ?? 'Не указан'),
      if (summary.researchAlgorithm != null)
        _line(
          context,
          'Режим поиска',
          summary.researchAlgorithm == 'managed'
              ? 'Управляемый (бета)'
              : 'Обычный',
        ),
      if (summary.researchScope != null)
        _line(
          context,
          'Область',
          summary.researchScope == 'site'
              ? 'Публичный объект внутри здания'
              : 'Здание',
        ),
      if (summary.researchAccuracy != null)
        _line(context, 'Точность проверки', switch (summary.researchAccuracy) {
          'strict' => 'Строгая',
          'expanded' => 'Расширенная',
          _ => 'Сбалансированная',
        }),
      if (summary.photoOnly) const Text('Режим: только поиск фото'),
      if (summary.refresh) const Text('Режим: повторное исследование'),
      const SizedBox(height: 6),
      SelectableText('ID: ${summary.id}', style: _secondary(context)),
    ],
  );

  Widget _events(BuildContext context, ResearchTraceRun run) => _panel(
    context,
    title: 'Этапы поиска',
    children: [
      if (run.events.isEmpty) const Text('Этапы этого запуска не записаны.'),
      for (final event in run.events) ...[
        _entry(
          context,
          _stage(event.stage),
          children: [
            _line(
              context,
              'Статус',
              event.status == null ? 'Не записан' : _status(event.status),
            ),
            _line(context, 'Время', _date(event.at)),
            _line(context, 'От начала', _duration(event.elapsedMs)),
            if (event.durationMs != null)
              _line(context, 'Длительность этапа', _duration(event.durationMs)),
          ],
        ),
      ],
    ],
  );

  Widget _retrieval(BuildContext context, ResearchTraceRun run) => _panel(
    context,
    title: 'Управляемый поиск источников',
    children: [
      if (run.retrieval.isEmpty)
        const Text('Запросы и решения этого запуска ещё не записаны.'),
      for (final retrieval in run.retrieval)
        _entry(
          context,
          retrieval.language == 'en'
              ? 'Поиск на английском'
              : retrieval.language == 'th'
              ? 'Поиск на тайском'
              : retrieval.language == 'ru'
              ? 'Поиск на русском'
              : 'Поисковый запрос',
          children: [
            if (retrieval.query != null) SelectableText(retrieval.query!),
            _line(context, 'Статус', _status(retrieval.status)),
            _line(context, 'Длительность', _duration(retrieval.durationMs)),
            if (retrieval.reason != null)
              _line(context, 'Причина', _retrievalReason(retrieval.reason)),
            if (retrieval.httpStatus != null)
              _line(context, 'HTTP', retrieval.httpStatus.toString()),
            if (retrieval.searchXmlCode != null)
              _line(
                context,
                'Код ответа поиска (XML)',
                retrieval.searchXmlCode.toString(),
              ),
            if (retrieval.providerCode != null)
              _line(context, 'Код сервиса', retrieval.providerCode!),
            for (final result in retrieval.results) ...[
              const Divider(),
              _line(context, 'Решение', switch (result.decision) {
                'selected' => 'Источник выбран',
                'discovery_only' =>
                  'Только найден, не использован как доказательство',
                'rejected' => 'Отклонён',
                _ => 'Не записано',
              }),
              _line(context, 'Причина', _retrievalReason(result.reason)),
              if (result.durationMs != null)
                _line(context, 'Длительность', _duration(result.durationMs)),
              if (result.urlRedacted)
                Text(
                  result.sourceOriginHost == null
                      ? 'Адрес скрыт'
                      : 'Адрес скрыт; источник: ${result.sourceOriginHost}',
                  style: _secondary(context),
                )
              else
                _source(context, result.url),
            ],
          ],
        ),
    ],
  );

  static String _retrievalReason(String? reason) => switch (reason) {
    'duplicate_source' => 'Повторяющийся источник',
    'source_not_approved' => 'Источник вне разрешённого списка',
    'restricted_source' => 'Источник ограничен, содержание не копируется',
    'no_candidates' => 'Подходящие источники не найдены',
    'source_policy_denied' => 'Доступ запрещён правилами источника',
    'source_evidence_selected' => 'Источник выбран для проверки сведений',
    'site_scope' => 'Сведения относятся к объекту внутри здания',
    'source_unavailable' => 'Источник недоступен',
    'source_limit' => 'Достигнут предел источников',
    'source_identity_mismatch' => 'Источник описывает другой объект',
    'identity_mismatch' => 'Не совпадает объект',
    'invalid_source_url' => 'Некорректный адрес источника',
    'provider_auth' => 'Сервис не разрешил доступ',
    'rate_limited' => 'Лимит сервиса исчерпан',
    'refused' => 'Сервис отказал в обработке',
    'invalid_prompt' => 'Запрос не принят сервисом',
    'provider_request' => 'Ошибка запроса или конфигурации сервиса',
    'provider_unavailable' => 'Сервис недоступен',
    'network' => 'Ошибка соединения',
    'timeout' => 'Истекло время ожидания',
    'cancelled' => 'Запрос отменён',
    'invalid_response' => 'Некорректный ответ сервиса',
    null => 'Не указана',
    _ => 'Другой код решения',
  };

  Widget _raw(BuildContext context, ResearchTraceRun run) {
    final answer = run.rawAnswer;
    // A defensive client limit only; the server already sanitizes and bounds
    // this field. The visible truncation notice is explicit.
    final clientTruncated = answer != null && answer.length > 64000;
    final visible = clientTruncated ? answer.substring(0, 64000) : answer;
    return _panel(
      context,
      title: 'Первичный ответ Яндекса',
      children: [
        if (answer == null)
          Text(switch (run.rawStatus) {
            'malformed_hidden' => 'Ответ не отображается: формат нарушен, необработанный текст скрыт сервером для безопасности.',
            'empty' => 'Первичный ответ пуст.',
            'provider_refusal_hidden' =>
              'Ответ с отказом не отображается; текст поставщика скрыт.',
            _ => 'Безопасная копия первичного ответа не сохранена для этого запуска.',
          })
        else ...[
          Text(
            'Санитизированная запись сервера. Это ответ ИИ, а не подтверждённые факты.',
            style: _secondary(context),
          ),
          if (run.rawTruncated || clientTruncated)
            const Text('Ответ обрезан. Показан только сохранённый фрагмент.'),
          _action(
            context,
            _rawExpanded ? 'Скрыть ответ' : 'Показать исходный ответ',
            _rawExpanded ? Icons.expand_less : Icons.expand_more,
            () => setState(() => _rawExpanded = !_rawExpanded),
          ),
          if (_rawExpanded)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SelectableText(
                visible!,
                key: const ValueKey('research-raw-answer'),
                // Keep Steria's font fallback for Cyrillic and other scripts.
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontSize: 13, height: 1.35),
              ),
            ),
        ],
      ],
    );
  }

  Widget _facts(BuildContext context, ResearchTraceRun run) => _panel(
    context,
    title: 'Решения по сведениям',
    children: [
      if (run.facts.isEmpty)
        const Text('Решения по кандидатам фактов не записаны.'),
      for (final fact in run.facts)
        _entry(
          context,
          _field(fact.field),
          children: [
            _decision(context, fact.decision),
            if (fact.value != null) SelectableText(fact.value!),
            _line(context, 'Причина', _reason(fact.reason)),
            if (fact.strictReason != null)
              _line(context, 'Строгая проверка', _reason(fact.strictReason)),
            _line(context, 'Уверенность', _confidence(fact.confidence)),
            _source(context, fact.source),
          ],
        ),
    ],
  );

  Widget _photos(BuildContext context, ResearchTraceRun run) => _panel(
    context,
    title: 'Решения по фотографиям',
    children: [
      _line(context, 'Состояние фото', _status(run.photoStatus)),
      if (run.photos.isEmpty)
        const Text('Решения по кандидатам фото не записаны.'),
      for (final photo in run.photos)
        _entry(
          context,
          'Кандидат фото',
          children: [
            _decision(context, photo.decision),
            _line(context, 'Лицензия', photo.license ?? 'Не указана'),
            _line(context, 'Причина', _reason(photo.reason)),
            _line(context, 'Уверенность', _confidence(photo.confidence)),
            if (photo.distanceM != null)
              _line(context, 'Расстояние', '${photo.distanceM} м'),
            _source(context, photo.page),
          ],
        ),
    ],
  );

  Widget _saved(BuildContext context, ResearchTraceRun run) => _panel(
    context,
    title: 'Сохранённые факты',
    children: [
      if (run.savedFacts == null)
        const Text('Запись о сохранённых фактах не передана сервером.')
      else if (run.savedFacts!.isEmpty)
        const Text('В этом запуске факты не сохранены.')
      else
        for (final fact in run.savedFacts!)
          _entry(
            context,
            _field(fact.field),
            children: [
              SelectableText(fact.value ?? 'Значение не указано'),
              _line(context, 'Уверенность', _confidence(fact.confidence)),
              if (fact.verified != null)
                _line(
                  context,
                  'Независимая проверка',
                  fact.verified! ? 'Подтверждена' : 'Не подтверждена',
                ),
              if (fact.checkedAt != null)
                _line(context, 'Проверено', _date(fact.checkedAt)),
              if (fact.evidence != null)
                _line(context, 'Свидетельство', fact.evidence!),
              _source(context, fact.source, title: fact.sourceTitle),
            ],
          ),
    ],
  );

  Widget _savedSite(BuildContext context, ResearchTraceRun run) => _panel(
    context,
    title: 'Сохранённые сведения об объекте в здании',
    children: [
      const Text('Не архитектурные факты о здании целиком.'),
      if (run.savedSiteFacts == null || run.savedSiteFacts!.isEmpty)
        const Text('Сведения об объекте в здании не сохранены.')
      else
        for (final fact in run.savedSiteFacts!)
          _entry(
            context,
            _field(fact.field),
            children: [
              SelectableText(fact.value ?? 'Значение не указано'),
              _line(context, 'Уверенность', _confidence(fact.confidence)),
              _source(context, fact.source, title: fact.sourceTitle),
            ],
          ),
    ],
  );

  Widget _errors(BuildContext context, ResearchTraceRun run) => _panel(
    context,
    title: 'Ошибки',
    children: [
      if (run.errors.isEmpty) const Text('Ошибки в трассе не записаны.'),
      for (final error in run.errors)
        _entry(
          context,
          _stage(error.stage),
          children: [
            _line(context, 'Код', error.code ?? 'Не указан'),
            if (error.code == 'refused')
              _line(context, 'Причина отказа', switch (error.refusalCause) {
                'message_refusal' => 'Модель явно вернула отказ в ответе',
                'finish_reason_content_filter' =>
                  'Ответ завершён фильтром содержания',
                'provider_http_policy' =>
                  'HTTP-запрос отклонён политикой содержимого',
                _ => 'Сервис отказал в обработке; тип отказа не записан',
              }),
            if (error.httpStatus != null)
              _line(context, 'HTTP', error.httpStatus.toString()),
            if (error.providerCode != null)
              _line(context, 'Код сервиса', error.providerCode!),
            if (error.operation != null)
              _line(context, 'Операция', switch (error.operation) {
                'chat' => 'Анализ текста',
                'research' => 'Исследование',
                'paint' => 'Рисунок',
                'photo_search' => 'Поиск фото',
                _ => 'Не указана',
              }),
            _line(context, 'Время', _date(error.at)),
          ],
        ),
    ],
  );

  Widget _entry(
    BuildContext context,
    String title, {
    required List<Widget> children,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        ...children,
      ],
    ),
  );

  Widget _decision(BuildContext context, String? decision) {
    final (label, tone) = switch (decision) {
      'verified' => ('Принято · проверено', 1),
      'ai_found' => ('Принято · найдено ИИ', 1),
      'accepted' => ('Принято', 1),
      'rejected' => ('Отклонено', -1),
      null => ('Решение не указано', 0),
      final value => ('Решение: $value', 0),
    };
    final theme = Theme.of(context);
    final color = tone < 0
        ? theme.colorScheme.error
        : tone > 0
        ? (theme.brightness == Brightness.dark
              ? const Color(0xFF84E3A7)
              : const Color(0xFF236841))
        : theme.colorScheme.onSurfaceVariant;
    return Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w700),
    );
  }

  Widget _source(BuildContext context, Uri? uri, {String? title}) {
    if (uri == null)
      return Text('Источник не указан', style: _secondary(context));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => launchUrl(uri),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(title ?? 'Открыть источник'),
          ),
          SelectableText(uri.toString(), style: _secondary(context)),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Text('$label: $value'),
  );

  Widget _panel(
    BuildContext context, {
    String? title,
    required List<Widget> children,
  }) {
    final glass = Theme.of(context).extension<GlassColors>();
    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          ...children,
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: glass != null
          ? GlassSurface(radius: 24, minTint: .48, blur: false, child: content)
          : Material(
              borderRadius: BorderRadius.circular(16),
              color: Theme.of(context).colorScheme.surface,
              child: content,
            ),
    );
  }

  Widget _action(
    BuildContext context,
    String label,
    IconData icon,
    VoidCallback? onTap,
  ) {
    final glass = Theme.of(context).extension<GlassColors>();
    final button = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 19, color: glass?.accent),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(color: glass?.accent, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
    if (glass == null) return OutlinedButton(onPressed: onTap, child: button);
    final surface = GlassSurface(
      radius: 22,
      blur: false,
      shadow: false,
      minTint: .65,
      child: Padding(padding: const EdgeInsets.all(12), child: button),
    );
    return onTap == null
        ? Semantics(
            button: true,
            enabled: false,
            child: Opacity(opacity: .5, child: surface),
          )
        : Pressable(onTap: onTap, child: surface);
  }

  TextStyle _secondary(BuildContext context) => TextStyle(
    fontSize: 13,
    color:
        Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant,
  );

  static String _date(DateTime? date) {
    if (date == null) return 'Не указано';
    final d = date.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  static String _duration(int? ms) {
    if (ms == null) return 'Не указано';
    if (ms < 1000) return '$ms мс';
    final seconds = (ms / 1000).toStringAsFixed(2);
    return '${seconds.replaceFirst('.', ',')} с';
  }

  static String _stage(String? value) => switch (value) {
    'queued' => 'Очередь',
    'identification' => 'Определение здания',
    'research' => 'Поиск сведений',
    'searching_web' => 'Поиск веб-источников',
    'reading_sources' => 'Чтение разрешённых источников',
    'extracting' => 'Извлечение сведений',
    'checking_sources' => 'Проверка источников',
    'photos' => 'Поиск фото',
    'saving' => 'Сохранение',
    'done' => 'Завершение',
    'failed' => 'Ошибка',
    null => 'Не указан',
    final code => code,
  };

  static String _status(String? value) => switch (value) {
    'researching' || 'running' || 'searching' => 'В процессе',
    'queued' => 'В очереди',
    'partial' => 'Частично подтверждено',
    'known' => 'Подтверждено',
    'not_found' => 'Не найдено',
    'failed' => 'Не получилось',
    'ready' => 'Готово',
    'completed' => 'Завершено',
    'started' => 'Начато',
    'skipped' => 'Пропущено',
    'not_tried' => 'Поиск не запускался',
    'cancelled' => 'Отменено',
    null => 'Не указано',
    final code => code,
  };

  static String _confidence(String? value) => switch (value) {
    'verified' => 'Проверено (verified)',
    'ai_found' => 'Найдено ИИ (ai_found)',
    null => 'Не указана',
    final value => value,
  };

  static String _reason(String? code) {
    if (code == null) return 'Не указана';
    const labels = {
      'accepted_verified': 'Факт подтверждён',
      'accepted_ai_found': 'Факт найден ИИ, требуется проверка',
      'expanded_source_normalization': 'Название или назначение нормализовано по совпадающему источнику, требуется проверка',
      'normalized_lodging_name':
          'Название гостиницы приведено к совпадающему названию объекта',
      'normalized_lodging_purpose':
          'Описание проживания приведено к назначению «Гостиница»',
      'unsupported_field': 'Поле не поддерживается',
      'invalid_value': 'Некорректное значение',
      'uncited_source': 'Нет ссылки на источник',
      'invalid_source_url': 'Некорректный адрес источника',
      'identity_mismatch': 'Не совпадает объект',
      'declared_identity_mismatch': 'Заявленная идентичность не совпала',
      'unsupported_purpose': 'Назначение не подтверждено',
      'source_unavailable': 'Источник недоступен',
      'source_limit': 'Достигнут предел источников',
      'restricted_source': 'Источник ограничен',
      'literal_excerpt_mismatch': 'Цитата не совпала с источником',
      'city_mismatch': 'Не совпадает город',
      'construction_evidence_missing': 'Нет свидетельства о постройке',
      'evidence_value_missing': 'В свидетельстве нет этого значения',
      'restricted_listing_not_allowed': 'Источник-каталог не разрешён',
      'source_identity_mismatch': 'Источник описывает другой объект',
      'missing_city_evidence': 'Нет свидетельства о городе',
      'address_unidentifiable': 'Адрес не установлен однозначно',
      'opening_not_construction': 'Указана дата открытия, а не постройки',
      'architectural_evidence_missing': 'Нет архитектурного свидетельства',
      'conflicting_verified_facts': 'Подтверждённые факты противоречат',
      'conflicting_ai_found_facts': 'Найденные ИИ факты противоречат',
      'verified_fact_preferred': 'Выбран подтверждённый факт',
      'corroborates_same_fact': 'Поддерживает тот же факт',
      'no_reliable_evidence': 'Нет надёжного свидетельства',
      'not_a_single_file': 'Не отдельный файл',
      'unsupported_media': 'Неподдерживаемый формат',
      'invalid_photo_url': 'Некорректный адрес фото',
      'license_not_permissive': 'Лицензия не разрешает использование',
      'missing_author': 'Автор не указан',
      'restricted_photo': 'Использование фото ограничено',
      'photo_identity_mismatch': 'На фото другой объект',
      'missing_coordinates': 'Нет координат',
      'photo_too_far': 'Фото слишком далеко',
      'closer_candidate_selected': 'Выбран более близкий кандидат',
      'nearest_licensed_match': 'Ближайшее подходящее лицензированное фото',
      'no_candidates': 'Кандидаты не найдены',
      'photo_lookup_failed': 'Поиск фото не удался',
    };
    final label = labels[code];
    return label == null ? code : '$label ($code)';
  }

  static String _field(String? value) => switch (value) {
    'purpose' => 'Назначение',
    'original_purpose' => 'Первоначальное назначение',
    'year' || 'construction_year' => 'Год постройки',
    'architect' => 'Архитектор',
    'style' => 'Стиль',
    'address' => 'Адрес',
    'name' => 'Название',
    null => 'Поле не указано',
    final field => field,
  };
}
