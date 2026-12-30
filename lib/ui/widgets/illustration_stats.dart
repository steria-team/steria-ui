import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/illustration_stats.dart';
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
  ) builder;

  @override
  State<IllustrationStatsBuilder> createState() =>
      _IllustrationStatsBuilderState();
}

class _IllustrationStatsBuilderState extends State<IllustrationStatsBuilder> {
  static const _settingsTab = 2;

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
      VersionLine('Нарисовано', '${stats.drawn}', 'сегодня ${stats.drawnToday}'),
      VersionLine('Осталось на сегодня', '${stats.leftToday}',
          'из ${stats.perDay} на всех'),
      VersionLine('Не получилось', '${stats.failed}', ''),
      if (stats.costs case final costs?)
        VersionLine('Расходы', '≈ \$${costs.spent.toStringAsFixed(2)}',
            'с ${_date(costs.since)}, оценка'),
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

/// Tells the owner why the last drawings did not go as planned.
Future<void> showIllustrationNotes(
  BuildContext context,
  List<IllustrationNote> notes,
) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: SelectionArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: const Text(
                    illustrationNotesTitle,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                  ),
                ),
                if (notes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('Пока всё получалось.',
                        style: TextStyle(fontSize: 16)),
                  ),
                for (final note in notes) ...[
                  const SizedBox(height: 18),
                  Text(
                    note.address,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  Text(timeAgo(note.at), style: const TextStyle(fontSize: 13)),
                  for (final problem in note.problems)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(problem,
                          style: const TextStyle(fontSize: 14, height: 1.35)),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
