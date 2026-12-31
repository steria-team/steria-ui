import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/illustration_stats.dart';
import 'package:steriaf/bloc/house/illustration_problems.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/version/time_ago.dart';
import 'package:steriaf/ui/version/versions_builder.dart';

const String illustrationNotesTitle = 'Что пошло не так';

/// Gives both designs the statistics of the drawings. Asks each time the
/// settings open, because the glass design never closes them, and when the
/// visitor signs in or out.
class IllustrationStatsBuilder extends StatefulWidget {
  const IllustrationStatsBuilder({super.key, required this.builder});

  /// The notes are null for everyone but the owner. There are no lines when
  /// the backend does not draw.
  final Widget Function(
    BuildContext context,
    List<VersionLine> lines,
    List<IllustrationNote>? notes,
  )
  builder;

  @override
  State<IllustrationStatsBuilder> createState() =>
      _IllustrationStatsBuilderState();
}

class _IllustrationStatsBuilderState extends State<IllustrationStatsBuilder> {
  static const _settingsTab = 1;

  IllustrationStats? _stats;
  bool _failed = false;
  bool _loaded = false;

  /// The last request; answers to the earlier ones are out of date.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (context.read<NavigatorBloc>().state == _settingsTab) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final session = context.read<AccountCubit>().state.session;
    IllustrationStats? stats;
    var failed = false;
    try {
      stats = await IllustrationStats.fetch(session: session);
    } catch (_) {
      failed = true;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _loaded = true;
      _failed = failed;
      if (!failed) _stats = stats;
    });
  }

  List<VersionLine> _lines() {
    final stats = _stats;
    if (stats == null) {
      return [
        if (!_loaded)
          const VersionLine('Статистика', null, 'загружаем…')
        else if (_failed)
          const VersionLine('Статистика', null, 'не удалось загрузить'),
      ];
    }
    return [
      VersionLine(
        'Нарисовано',
        '${stats.drawn}',
        'сегодня ${stats.drawnToday}',
      ),
      VersionLine(
        'Осталось на сегодня',
        '${stats.leftToday}',
        'из ${stats.perDay} на всех',
      ),
      VersionLine('Не получилось', '${stats.failed}', ''),
      if (stats.costs case final costs?)
        VersionLine(
          'Расходы рисунков (старая оценка)',
          '≈ \$${costs.spent.toStringAsFixed(2)}',
          'с ${_date(costs.since)}, неполная оценка; не счёт',
        ),
    ];
  }

  static String _date(DateTime date) => [
    '${date.day}'.padLeft(2, '0'),
    '${date.month}'.padLeft(2, '0'),
    date.year,
  ].join('.');

  @override
  Widget build(BuildContext context) => MultiBlocListener(
    listeners: [
      BlocListener<NavigatorBloc, int>(
        listener: (context, index) {
          // The classic design leaves earlier settings under the new ones.
          if (index == _settingsTab &&
              (ModalRoute.of(context)?.isCurrent ?? true)) {
            _load();
          }
        },
      ),
      BlocListener<AccountCubit, AccountState>(
        listenWhen: (old, now) => old.session != now.session,
        listener: (context, _) {
          // The costs must not stay after the owner has signed out.
          setState(() {
            _stats = null;
            _loaded = false;
          });
          _load();
        },
      ),
    ],
    child: widget.builder(context, _lines(), _stats?.costs?.notes),
  );
}

/// Opens the private journal with the current owner session; no tokens are
/// exposed to the UI, and changing accounts invalidates pending requests.
Future<void> showIllustrationNotes(
  BuildContext context,
  List<IllustrationNote> notes,
) {
  final account = context.read<AccountCubit>();
  return showSteriaSheet<void>(
    context: context,
    builder: (_) =>
        BlocProvider.value(value: account, child: const _ProblemsSheet()),
  );
}

class _ProblemsSheet extends StatefulWidget {
  const _ProblemsSheet();

  @override
  State<_ProblemsSheet> createState() => _ProblemsSheetState();
}

class _ProblemsSheetState extends State<_ProblemsSheet> {
  String _algorithm = '', _status = '';
  int _request = 0;
  bool _loading = true, _legacy = false;
  bool _legacyAllowed = true;
  List<IllustrationNote> _legacyNotes = [];
  int _offset = 0;
  String? _error;
  IllustrationProblems? _page;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({int offset = 0}) async {
    final request = ++_request;
    final session = context.read<AccountCubit>().state.session;
    setState(() {
      _loading = true;
      _legacy = false;
      _error = null;
      _page = null;
      _legacyNotes = [];
      _offset = offset;
    });
    if (session == null) {
      setState(() {
        _loading = false;
        _error = 'Войдите в аккаунт владельца.';
      });
      return;
    }
    IllustrationProblems? page;
    String? error;
    var legacy = false;
    List<IllustrationNote> legacyNotes = [];
    try {
      page = await IllustrationProblems.fetch(
        session: session,
        algorithm: _algorithm,
        status: _status,
        offset: offset,
      );
      if (page == null && _legacyAllowed) {
        // A 404 does not authenticate the visitor. Verify that the older
        // server still authorizes this session before showing old notes.
        final stats = await IllustrationStats.fetch(session: session);
        legacy = stats?.costs != null;
        legacyNotes = stats?.costs?.notes ?? [];
      }
      if (page == null && !legacy) error = 'Журнал недоступен.';
    } on IllustrationProblemsAccessDenied catch (denied) {
      error = denied.code == 401
          ? 'Сессия истекла. Войдите в аккаунт владельца.'
          : 'Журнал доступен только владельцу.';
    } catch (_) {
      error = 'Не удалось загрузить журнал. Попробуйте ещё раз.';
    }
    if (!mounted ||
        request != _request ||
        context.read<AccountCubit>().state.session != session)
      return;
    setState(() {
      _loading = false;
      _page = page;
      _legacy = legacy;
      _legacyNotes = legacyNotes;
      _error = error;
      if (error != null) _legacyAllowed = false;
    });
  }

  static String _date(DateTime date) {
    date = date.toLocal();
    return '${date.day.toString().padLeft(2, '0')}.'
        '${date.month.toString().padLeft(2, '0')}.${date.year} '
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  Widget _filter(
    String label,
    String value,
    Map<String, String> values,
    ValueChanged<String> change,
  ) => InputDecorator(
    decoration: InputDecoration(labelText: label),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        isExpanded: true,
        value: value,
        items: [
          for (final item in values.entries)
            DropdownMenuItem(value: item.key, child: Text(item.value)),
        ],
        onChanged: (value) {
          if (value != null) change(value);
        },
      ),
    ),
  );

  @override
  Widget build(
    BuildContext context,
  ) => BlocListener<AccountCubit, AccountState>(
    listenWhen: (old, now) => old.session != now.session,
    listener: (_, __) {
      _legacyAllowed = false;
      _load();
    },
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: SelectionArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: const Text(
                        illustrationNotesTitle,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Обновить журнал',
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_legacy) ...[
                const Text('Старый журнал: последние заметки сервера.'),
                if (_legacyNotes.isEmpty) const Text('Пока всё получалось.'),
                for (final note in _legacyNotes) ...[
                  const SizedBox(height: 18),
                  Text(
                    note.address,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(timeAgo(note.at)),
                  for (final problem in note.problems)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(problem),
                    ),
                ],
              ] else if (_error != null)
                Text(_error!)
              else ...[
                _filter(
                  'Алгоритм',
                  _algorithm,
                  const {
                    '': 'Все алгоритмы',
                    'classic': 'Старый (classic)',
                    'beta': 'Новый (beta)',
                  },
                  (value) {
                    setState(() => _algorithm = value);
                    _load();
                  },
                ),
                _filter(
                  'Исход',
                  _status,
                  const {
                    '': 'Все исходы',
                    'failed': 'Не получилось',
                    'recovered': 'Исправлено',
                    'unknown': 'Недостаточно сведений',
                  },
                  (value) {
                    setState(() => _status = value);
                    _load();
                  },
                ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (_page case final page?) ...[
                  Text('Групп проблем: ${page.total}'),
                  if (page.problems.isEmpty) const Text('Проблем не найдено.'),
                  for (final problem in page.problems) ...[
                    const Divider(),
                    Text(
                      problem.category,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${problem.algorithm == "classic"
                          ? "Старый"
                          : problem.algorithm == "beta"
                          ? "Новый (beta)"
                          : "Другой"} · ${problem.stage}',
                    ),
                    if (problem.operation case final operation?)
                      Text('Операция: $operation'),
                    if (problem.httpStatus case final status?)
                      Text('HTTP $status'),
                    if (problem.providerCode case final code?)
                      Text('Код сервиса: $code'),
                    if (problem.providerParameter case final parameter?)
                      Text('Параметр ошибки ART: $parameter'),
                    if (problem.promptRunes != null ||
                        problem.promptUtf8Bytes != null ||
                        problem.promptUtf16Units != null)
                      Text(
                        'Длина запроса ART: ${[if (problem.promptRunes case final runes?) '$runes символов Unicode', if (problem.promptUtf8Bytes case final bytes?) '$bytes байт UTF-8', if (problem.promptUtf16Units case final units?) '$units единиц UTF-16'].join(' · ')}',
                      ),
                    Text('${problem.status} · Повторов: ${problem.count}'),
                    Text('Здание: ${problem.houseId}'),
                    Text('Последний: ${_date(problem.lastAt)}'),
                    Text('Первый: ${_date(problem.firstAt)}'),
                  ],
                  if (_offset > 0)
                    TextButton(
                      onPressed: () =>
                          _load(offset: _offset > 50 ? _offset - 50 : 0),
                      child: const Text("Предыдущая страница"),
                    ),
                  if (page.nextOffset case final offset?)
                    TextButton(
                      onPressed: () => _load(offset: offset),
                      child: const Text('Следующая страница'),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
