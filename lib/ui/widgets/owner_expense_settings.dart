import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'package:steriaf/bloc/house/illustration_stats.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/owner_msk_photo_experiment.dart';
import 'package:steriaf/ui/widgets/owner_msk_smart_experiment.dart';
import 'package:steriaf/ui/widgets/owner_msk_photo_review.dart';
import 'package:steriaf/bloc/account/msk_photo_experiment.dart';
import 'package:steriaf/ui/widgets/owner_research_job_diagnostics.dart';
import 'package:steriaf/ui/widgets/owner_card_auto_budget.dart';

enum OwnerSettingsContent { all, expenses, automatic, experiments }

/// The same authenticated, read-only section in both settings designs.
/// An owner is determined only by an authenticated backend response, never
/// a local session name or a visitor's settings.
class OwnerExpenseSettings extends StatefulWidget {
  const OwnerExpenseSettings({
    super.key,
    this.content = OwnerSettingsContent.all,
    this.initiallyExpandHistory = false,
  });

  final OwnerSettingsContent content;
  final bool initiallyExpandHistory;

  @override
  State<OwnerExpenseSettings> createState() => _OwnerExpenseSettingsState();
}

class _OwnerExpenseSettingsState extends State<OwnerExpenseSettings> {
  bool get _standalone => widget.content != OwnerSettingsContent.all;
  bool _includes(OwnerSettingsContent content) =>
      widget.content == OwnerSettingsContent.all || widget.content == content;

  String _day = expenseDay(DateTime.now()), _selectedDay = expenseDay(DateTime.now());
  String? _checkedSession;
  AiExpenses? _page;
  bool _authorized = false, _loading = false, _failed = false;
  int _request = 0, _offset = 0;

  @override
  void initState() {
    super.initState();
    if (context.read<NavigatorBloc>().state == 1) unawaited(_load());
  }

  @override
  void dispose() {
    _request++;
    super.dispose();
  }

  Future<void> _load({String? day, int offset = 0}) async {
    final request = ++_request;
    final session = context.read<AccountCubit>().state.session;
    setState(() {
      if (_checkedSession != session) _authorized = false;
      _checkedSession = session;
      _page = null;
      _loading = session != null;
      _failed = false;
      _day = day ?? _day;
      if (_day != 'all') _selectedDay = _day;
      _offset = offset;
    });
    if (session == null) return;
    bool authorized = _authorized, failed = false;
    AiExpenses? page;
    try {
      page = await AiExpenses.fetch(session: session, day: _day, offset: offset);
      authorized = page != null;
    } catch (_) {
      failed = true;
      // An error must not expose an owner panel to ordinary users. During a
      // ledger outage the pre-existing authenticated owner stats may confirm
      // role ONLY; its incomplete legacy cost is never added to this ledger.
      if (!authorized) {
        try {
          authorized = (await IllustrationStats.fetch(session: session))?.costs != null;
        } catch (_) {}
      }
    }
    if (!mounted || request != _request ||
        context.read<AccountCubit>().state.session != session) return;
    setState(() {
      _authorized = authorized;
      _loading = false;
      _failed = failed;
      _page = page;
    });
  }

  void _shift(int delta) {
    final date = DateTime.parse('${_selectedDay}T00:00:00Z')
        .add(Duration(days: delta));
    unawaited(_load(day: expenseDay(date)));
  }

  String _time(DateTime value) {
    final date = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}.${two(date.month)}.${date.year} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  Widget _amountRow(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(title)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(value, textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );

  Widget _summary(AiExpenses page) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Учтённых обращений: ${page.callCount}'),
      const SizedBox(height: 8),
      _amountRow('Оценка по тарифам', '≈ ${formatExpenseRub(page.estimated)}'),
      _amountRow('Зарезервировано', formatExpenseRub(page.reserved)),
      _amountRow('Фактический счёт', page.actual == null
          ? 'Не получен' : formatExpenseRub(page.actual!)),
      _amountRow('Неопределённая сумма в пределах резерва',
          formatExpenseRub(page.unknownExposure)),
      Text('Обращений без оценки цены: ${page.unpriced}'),
      const SizedBox(height: 8),
      const Text('Резерв и оценка пересекаются: их нельзя складывать. Оценка может включать только известную часть цены и не является счётом провайдера.'),
      if (!page.historicalComplete)
        Text('Учёт с ${_time(page.coverageStartedAt)} (местное время). Более ранние расходы не восстановлены.'),
      if (page.byOperation.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('По видам операций'),
          children: [
            for (final operation in page.byOperation)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${expenseOperationLabel(operation.operation)} · ${operation.count}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    _amountRow('Оценка', '≈ ${formatExpenseRub(operation.estimated)}'),
                    _amountRow('Резерв', formatExpenseRub(operation.reserved)),
                    if (operation.unknownExposure > 0)
                      _amountRow('Неизвестный итог', formatExpenseRub(operation.unknownExposure)),
                    if (operation.unpriced > 0)
                      Text('Без цены: ${operation.unpriced}'),
                  ],
                ),
              ),
          ],
        ),
      ExpansionTile(
        key: const PageStorageKey('owner-expense-history'),
        initiallyExpanded: widget.initiallyExpandHistory,
        tilePadding: EdgeInsets.zero,
        title: const Text('История обращений'),
        children: [
          if (page.calls.isEmpty) const Text('За этот период записей нет.'),
          for (final call in page.calls) ...[
            const Divider(),
            Text(expenseOperationLabel(call.operation),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (expenseWorkflowLabel(call.workflow) case final workflow?) Text(workflow),
            Text('${_time(call.startedAt)} · ${expenseOutcomeLabel(call.outcome)}'),
            if (expenseResultLabel(call.result) case final result?) Text(result),
            if (expensePriceLabel(call.priceStatus) case final status?) Text(status),
            _amountRow('Оценка', call.estimated == null
                ? 'Неизвестна' : '≈ ${formatExpenseRub(call.estimated!)}'),
            if (call.reserved != null)
              _amountRow('Резерв', formatExpenseRub(call.reserved!)),
            if (call.actual != null)
              _amountRow('Фактический счёт', formatExpenseRub(call.actual!)),
            if (call.unifiedJobId case final jobId?)
              TextButton(
                key: ValueKey('owner-research-diagnostics-$jobId'),
                onPressed: _checkedSession == null ? null : () =>
                    showResearchJobDiagnostics(context,
                      session: _checkedSession!, jobId: jobId),
                child: const Text('Диагностика поиска'),
              ),
          ],
          if (_offset > 0 || page.nextOffset != null)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                if (_offset > 0)
                  TextButton(onPressed: () => _load(offset: _offset > 25 ? _offset - 25 : 0),
                      child: const Text('Назад')),
                if (page.nextOffset case final next?)
                  TextButton(onPressed: () => _load(offset: next),
                      child: const Text('Дальше')),
              ],
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountCubit>().state;
    final today = expenseDay(DateTime.now());
    final visible = _authorized && account.session != null &&
        account.session == _checkedSession;
    final card = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_includes(OwnerSettingsContent.expenses)) ...[
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: const Text('Расходы ИИ', style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                ),
                IconButton(
                  tooltip: 'Обновить расходы',
                  onPressed: _loading ? null : () => _load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Предыдущий день',
                  onPressed: _loading || _day == 'all' ? null : () => _shift(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(_day == 'all' ? 'Весь журнал' : '$_day (UTC)'),
                IconButton(
                  tooltip: 'Следующий день',
                  onPressed: _loading || _day == 'all' || _day == today ? null : () => _shift(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                TextButton(
                  onPressed: _loading || _day == today ? null : () => _load(day: today),
                  child: const Text('Сегодня'),
                ),
                TextButton(
                  onPressed: _loading || _day == 'all' ? null : () => _load(day: 'all'),
                  child: const Text('Всё учтённое'),
                ),
              ],
            ),
          ],
          if (_loading) LinearProgressIndicator(semanticsLabel:
              _includes(OwnerSettingsContent.expenses) ? 'Читаю расходы' : 'Проверяю доступ к разделу'),
          if (_failed) Text(_includes(OwnerSettingsContent.expenses)
              ? 'Журнал расходов временно недоступен. Попробуйте обновить.'
              : 'Раздел временно недоступен. Попробуйте обновить.'),
          if (_failed && !_includes(OwnerSettingsContent.expenses))
            TextButton.icon(
              onPressed: _loading ? null : () => _load(),
              icon: const Icon(Icons.refresh),
              label: const Text('Проверить доступ'),
            ),
          if (_includes(OwnerSettingsContent.expenses) && _page != null)
            _summary(_page!),
          if (visible && _page != null && account.session != null) ...[
            if (_includes(OwnerSettingsContent.automatic))
              OwnerCardAutoBudget(
                key: const ValueKey('owner-card-auto-budget'),
                session: account.session!,
                unavailable: _standalone
                    ? const Text('Автоматическое дополнение сейчас недоступно.')
                    : null,
              ),
            if (_includes(OwnerSettingsContent.experiments)) ...[
              OwnerMskPhotoExperiment(
                key: const ValueKey('owner-msk-photo-v1'),
                session: account.session!,
                unavailable: _standalone
                    ? const Text('Первый этап поиска фото сейчас недоступен.')
                    : null,
              ),
              OwnerMskPhotoExperiment(
                key: const ValueKey('owner-msk-photo-v2'),
                session: account.session!,
                stage: MskPhotoStage.second,
                unavailable: _standalone
                    ? const Text('Второй этап поиска фото сейчас недоступен.')
                    : null,
              ),
              OwnerMskSmartExperiment(
                key: const ValueKey('owner-msk-smart'),
                session: account.session!,
                unavailable: _standalone
                    ? const Text('SMART-поиск сейчас недоступен.')
                    : null,
              ),
              OwnerPhotoReviewEntry(
                key: const ValueKey('owner-photo-review'),
                session: account.session!,
                unavailable: _standalone
                    ? const Text('Проверка фотографий сейчас недоступна.')
                    : null,
              ),
            ],
          ],
        ],
      ),
    );
    return MultiBlocListener(
      listeners: [
        BlocListener<NavigatorBloc, int>(
          listener: (context, index) {
            if (index == 1 && (ModalRoute.of(context)?.isCurrent ?? true))
              unawaited(_load(day: today));
          },
        ),
        BlocListener<AccountCubit, AccountState>(
          listenWhen: (old, now) => old.session != now.session,
          listener: (_, __) {
            unawaited(_load(day: today));
          },
        ),
      ],
      child: !visible ? (_standalone
          ? Padding(
              key: const ValueKey('owner-settings-unavailable'),
              padding: const EdgeInsets.all(16),
              child: _loading
                  ? const LinearProgressIndicator(semanticsLabel: 'Проверяю доступ к разделу')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Раздел сейчас недоступен для этого аккаунта.'),
                        if (account.session != null)
                          TextButton.icon(
                            onPressed: () => _load(),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Проверить доступ'),
                          ),
                      ],
                    ),
            )
          : const SizedBox.shrink()) : Padding(
        key: const ValueKey('owner-expense-summary'),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Theme.of(context).extension<GlassColors>() != null
            ? GlassSurface(radius: 26, blur: false, child: card)
            : Card(child: card),
      ),
    );
  }
}
