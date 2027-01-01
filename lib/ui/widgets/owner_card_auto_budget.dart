import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/api/owner_http.dart' as http;

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'package:steriaf/bloc/house/house_repository.dart';

/// Current Moscow-day guard for automatic owner card jobs. The existing
/// expense history remains authoritative for per-call tariff estimates.
class OwnerCardAutoBudget extends StatefulWidget {
  const OwnerCardAutoBudget({super.key, required this.session, this.unavailable});
  final String session;
  final Widget? unavailable;

  @override
  State<OwnerCardAutoBudget> createState() => _OwnerCardAutoBudgetState();
}

class _OwnerCardAutoBudgetState extends State<OwnerCardAutoBudget> {
  Map<String, dynamic>? _data;
  bool _loading = false, _failed = false, _saving = false, _uncertain = false;
  int _generation = 0;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(covariant OwnerCardAutoBudget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _generation++;
      _data = null;
      _saving = _uncertain = false;
      _read();
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  static Map<String, dynamic>? _parse(Object? raw) {
    if (raw is! Map<String, dynamic> ||
        raw['enabled'] is! bool || raw['configured'] is! bool ||
        raw['owner_enabled'] is! bool || raw['halted'] is! bool ||
        raw['day'] is! String ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw['day'] as String))
      return null;
    bool amount(String key) => raw[key] is int && (raw[key] as int) >= 0;
    if (!amount('limit_milli_rub') || (raw['limit_milli_rub'] as int) > 200000 ||
        !amount('reserved_milli_rub') || !amount('remaining_milli_rub') ||
        (raw['remaining_milli_rub'] as int) > (raw['limit_milli_rub'] as int) ||
        !amount('unknown_exposure_milli_rub')) return null;
    return raw;
  }

  Future<void> _read() async {
    if (_saving || context.read<AccountCubit>().state.session != widget.session) return;
    final generation = ++_generation;
    final session = widget.session;
    setState(() {
      _loading = true;
      _failed = false;
    });
    Map<String, dynamic>? data;
    var failed = false;
    try {
      final res = await http.get(
        Uri.parse(HouseRepository.baseUrl).resolve('/v1/admin/card-auto-budget'),
        headers: {'Authorization': 'Bearer $session'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        data = _parse(jsonDecode(utf8.decode(res.bodyBytes)));
        failed = data == null;
      } else if (!const {401, 403, 404}.contains(res.statusCode)) {
        failed = true;
      }
    } catch (_) {
      failed = true;
    }
    if (!mounted || generation != _generation ||
        context.read<AccountCubit>().state.session != session) return;
    setState(() {
      _data = data;
      _failed = failed;
      if (data != null) _uncertain = false;
      _loading = false;
    });
  }

  Future<void> _setEnabled(bool enabled) async {
    final budget = _data;
    if (budget == null || _loading || _saving || _uncertain || _confirming ||
        enabled && (budget['configured'] != true || budget['halted'] == true))
      return;
    final session = widget.session;
    if (context.read<AccountCubit>().state.session != session) return;
    _confirming = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(enabled ? 'Включить автоматическое дополнение?' : 'Приостановить автоматические задачи?'),
        content: Text(enabled
            ? 'Только владелец при открытии точной карточки. Сначала бесплатные источники; общий резерв на сведения и иллюстрации до 200 ₽ за московский день. Само включение не запускает задания.'
            : 'Новые автоматические платные задачи не будут начинаться. Уже принятые сервером задачи не отменяются.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(enabled ? 'Включить' : 'Приостановить')),
        ],
      ),
    );
    _confirming = false;
    if (confirmed != true || !mounted || _saving ||
        context.read<AccountCubit>().state.session != session ||
        !identical(_data, budget)) return;
    final generation = ++_generation;
    setState(() => _saving = true);
    Map<String, dynamic>? data;
    try {
      final res = await http.post(
        Uri.parse(HouseRepository.baseUrl).resolve('/v1/admin/card-auto-budget/settings'),
        headers: {'Authorization': 'Bearer $session',
          'Content-Type': 'application/json', 'X-Steria-Intent': 'explicit-setting'},
        body: jsonEncode({'enabled': enabled, 'confirm': true}),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) data = _parse(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (_) {}
    if (!mounted || generation != _generation ||
        context.read<AccountCubit>().state.session != session) return;
    setState(() {
      _saving = false;
      _data = data;
      _uncertain = data == null;
      _failed = data == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (context.watch<AccountCubit>().state.session != widget.session)
      return const SizedBox.shrink();
    final budget = _data;
    if (budget == null && !_failed && !_loading)
      return widget.unavailable ?? const SizedBox.shrink();
    return Column(
      key: const ValueKey('owner-card-auto-budget'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Row(children: [
          const Expanded(child: Text('Автоматическое дополнение карточек',
              style: TextStyle(fontWeight: FontWeight.w700))),
          IconButton(tooltip: 'Обновить лимит автоматических задач',
              onPressed: _loading || _saving ? null : _read, icon: const Icon(Icons.refresh)),
        ]),
        if (_loading || _saving) const LinearProgressIndicator(),
        if (_uncertain) const Text('Сохранение не подтверждено. Можно только обновить состояние.'),
        if (_failed) const Text('Лимит не удалось прочитать. Автоматические задачи разрешает только сервер.'),
        if (budget != null) ...[
          SwitchListTile(
            key: const ValueKey('owner-card-auto-setting'),
            title: const Text('Дополнять автоматически'),
            subtitle: Text(_saving ? 'Сохраняю настройку…'
                : _loading ? 'Обновляю лимит…'
                : budget['configured'] != true
                ? 'Функция пока отключена на сервере'
                : budget['halted'] == true
                ? 'Приостановлено защитой бюджета'
                : 'Только для владельца, после бесплатной проверки'),
            value: budget['owner_enabled'] == true,
            onChanged: _loading || _saving || _uncertain ||
                budget['owner_enabled'] != true &&
                    (budget['configured'] != true || budget['halted'] == true)
                ? null : _setEnabled,
          ),
          Text(budget['enabled'] == true && budget['halted'] != true
              ? 'Включено только для владельца' : 'Автоматические платные задачи остановлены'),
          Text('День: ${budget['day']} (Москва)'),
          Text('Общий лимит сведений и рисунков: ${formatExpenseRub(budget['limit_milli_rub'] as int)}'),
          Text('Резерв: ${formatExpenseRub(budget['reserved_milli_rub'] as int)}'),
          Text('Остаток: ${formatExpenseRub(budget['remaining_milli_rub'] as int)}'),
          Text('Неизвестный расход в пределах резерва: ${formatExpenseRub(budget['unknown_exposure_milli_rub'] as int)}'),
          const Text('Резерв не является фактическим списанием. Оценки по тарифам отображаются в общем журнале расходов; счёт поставщика может быть недоступен.'),
          const Text('Настройка не запускает поиск или рисунок. Сначала используются сохранённые сведения и бесплатные источники.'),
        ],
      ],
    );
  }
}
