import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'package:steriaf/bloc/account/research_job_diagnostics.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';

/// Explicit owner-only lookup from an already-authenticated ledger row.
Future<void> showResearchJobDiagnostics(BuildContext context, {
  required String session, required String jobId,
}) async {
  if (!validUnifiedJobId(jobId) ||
      context.read<AccountCubit>().state.session != session) return;
  final account = context.read<AccountCubit>();
  await showSteriaSheet<void>(
    context: context,
    builder: (_) => BlocProvider.value(
      value: account,
      child: ResearchJobDiagnosticsSheet(session: session, jobId: jobId),
    ),
  );
}

class ResearchJobDiagnosticsSheet extends StatefulWidget {
  const ResearchJobDiagnosticsSheet({super.key,
    required this.session, required this.jobId,
  });
  final String session, jobId;

  @override
  State<ResearchJobDiagnosticsSheet> createState() => _ResearchJobDiagnosticsSheetState();
}

class _ResearchJobDiagnosticsSheetState extends State<ResearchJobDiagnosticsSheet> {
  ResearchJobDiagnostics? _trace;
  bool _loading = true, _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (context.read<AccountCubit>().state.session != widget.session) return;
    setState(() { _loading = true; _failed = false; _trace = null; });
    ResearchJobDiagnostics? trace;
    var failed = false;
    try {
      trace = await ResearchJobDiagnostics.fetch(
        session: widget.session, jobId: widget.jobId);
    } catch (_) {
      failed = true;
    }
    if (!mounted || generation != _generation ||
        context.read<AccountCubit>().state.session != widget.session) return;
    setState(() { _trace = trace; _loading = false; _failed = failed; });
  }

  Widget _counter(String label, int value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Text('$value', style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );

  String _status(String value) => switch(value) {
    'queued' || 'reserved' => 'Ожидает',
    'running' => 'В работе',
    'known' => 'Найдены сведения',
    'partial' => 'Найдена часть сведений',
    'not_found' => 'Сведения не найдены',
    'failed' => 'Ошибка',
    'completed' || 'complete' => 'Завершён',
    'cancelled' => 'Отменён',
    _ => 'Итог неизвестен',
  };

  @override
  Widget build(BuildContext context) {
    final authorized = context.watch<AccountCubit>().state.session == widget.session;
    final trace = authorized ? _trace : null;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(children: [
                Expanded(child: Text('Диагностика поиска',
                  style: Theme.of(context).textTheme.titleLarge)),
                IconButton(
                  tooltip: 'Закрыть',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ]),
            ),
            Expanded(child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!authorized)
                    const Text('Доступ закрыт.')
                  else if (_loading)
                    const LinearProgressIndicator(semanticsLabel: 'Читаю журнал поиска')
                  else if (_failed)
                    const Text('Журнал временно недоступен.')
                  else if (trace == null)
                    const Text('Журнал недоступен или нет доступа.')
                  else ...[
                    Text('${trace.day} (UTC) · ${_status(trace.status)}'),
                    const Text('Только чтение журнала. Не запускает поиск и не расходует лимит. Кандидаты и извлечённые сведения ещё не означают независимую проверку.'),
                    _counter('Учтённые обращения', trace.calls),
                    if (trace.reserved case final reserved?)
                      Text('Резерв задания: ${formatExpenseRub(reserved)}'),
                    const Divider(),
                    if (trace.counters == null)
                      const Text('Подробный журнал для этого задания не записан.')
                    else
                      for (final entry in trace.counters!.entries)
                        _counter(diagnosticCounterLabels[entry.key]!, entry.value),
                    if (trace.readReasons.isNotEmpty) ...[
                      const Divider(),
                      const Text('Почему источники не прочитаны', style: TextStyle(fontWeight: FontWeight.w600)),
                      const Text('Уточнение уже учтённых отказов и ошибок; это не дополнительные обращения.'),
                      for (final entry in trace.readReasons.entries)
                        _counter(diagnosticReadReasonLabels[entry.key]!, entry.value),
                    ],
                    if (trace.hosts.isNotEmpty)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('По источникам'),
                        children: [
                          for (final host in trace.hosts) ...[
                            const Divider(),
                            Text(host.hostname, style: const TextStyle(fontWeight: FontWeight.w600)),
                            for (final entry in host.counters.entries)
                              _counter(diagnosticHostLabels[entry.key]!, entry.value),
                            if (host.readReasons.isNotEmpty) ...[
                              const Text('Причины отказов и ошибок'),
                              for (final entry in host.readReasons.entries)
                                _counter(diagnosticReadReasonLabels[entry.key]!, entry.value),
                            ],
                          ],
                        ],
                      ),
                  ],
                  if (authorized && !_loading)
                    TextButton(
                      onPressed: _load,
                      child: const Text('Обновить журнал'),
                    ),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }
}
