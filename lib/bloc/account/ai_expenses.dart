import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';
import 'research_job_diagnostics.dart';

/// Owner-only ledger data. All amounts are RUB thousandths; null means that
/// the provider's invoice or applicable tariff is not known, never zero.
int? _amount(Object? value) => value is int && value >= 0 && value <= 9007199254740991
    ? value
    : null;

int _requiredAmount(Object? value) =>
    _amount(value) ?? (throw const FormatException('invalid expense amount'));

DateTime _date(Object? value) =>
    (value is String ? DateTime.tryParse(value) : null) ??
    (throw const FormatException('invalid expense date'));

String formatExpenseRub(int amount) {
  final whole = amount ~/ 1000;
  final fraction = (amount % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? '$whole ₽' : '$whole,$fraction ₽';
}

String expenseDay(DateTime value) {
  final day = value.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

String expenseOperationLabel(String operation) => switch (operation) {
  'drawing_image' => 'Рисование',
  'vision_study' => 'Анализ фотографий',
  'text_review' => 'Проверка сведений',
  'web_research' => 'Поиск сведений',
  'photo_search' => 'Поиск фото',
  'web_search' || 'direct_web' => 'Веб-поиск',
  'smart_web_search' => 'SMART-поиск',
  'flash_extract' => 'Извлечение сведений',
  _ => 'Другая операция',
};

String? expenseWorkflowLabel(String? workflow) => switch (workflow) {
  'msk_photo_experiment' => 'Фото Москвы · эксперимент 1',
  'msk_photo_experiment_v2' => 'Фото Москвы · эксперимент 2',
  'msk_smart_experiment' => 'SMART · эксперимент Москвы',
  'classic' || 'drawing_classic' => 'ИИ',
  'beta' || 'drawing_beta' => 'ИИ Бета',
  'approx' || 'approximate' || 'drawing_approximate' => 'ИИ по описанию',
  'drawing_night_approximate' => 'Пилот · ИИ по описанию',
  'geometry' || 'drawing_night_geometry' => 'Контрольная Бета',
  'purpose' || 'city_purpose' => 'Назначение',
  'biography' => 'Биография',
  'city_research' => 'Исследование здания',
  'managed' || 'managed_research' => 'Управляемый поиск',
  'night' || 'moscow_pilot' => 'Пилот',
  'photo_discovery' => 'Поиск фото',
  'unified' || 'unified_research' => 'Единый поиск',
  _ => null,
};

String? expenseResultLabel(String? result) => switch (result) {
  'invalid_response' => 'Некорректный ответ',
  'provider_rejected' => 'Поставщик отклонил запрос',
  'body_incomplete' || 'provider_incomplete' => 'Неполный ответ',
  'network_unknown' => 'Сетевая ошибка, итог неизвестен',
  'interrupted_unknown' => 'Прерывание, итог неизвестен',
  'provider_filtered' => 'Ограничение поставщика',
  'empty_answer' => 'Пустой ответ',
  _ => null,
};

String? expensePriceLabel(String? status) => switch (status) {
  'partial' => 'Учтена только известная часть цены.',
  'unknown' => 'Цена неизвестна.',
  'reserved' => 'Цена пока не установлена.',
  _ => null,
};

String expenseOutcomeLabel(String outcome) => switch (outcome) {
  'reserved' => 'Ожидает результата',
  'observed' => 'Ответ получен',
  'rejected' => 'Отклонён',
  'unknown' => 'Итог неизвестен',
  _ => 'Итог неизвестен',
};

class AiExpenseBreakdown {
  const AiExpenseBreakdown({
    required this.operation,
    required this.count,
    required this.reserved,
    required this.estimated,
    required this.unknownExposure,
    required this.unpriced,
  });

  factory AiExpenseBreakdown.fromJson(Map<String, dynamic> json) =>
      AiExpenseBreakdown(
        operation: json['operation'] is String ? json['operation'] as String : '',
        count: _requiredAmount(json['call_count']),
        reserved: _requiredAmount(json['reserved_milli_rub']),
        estimated: _requiredAmount(json['estimated_milli_rub']),
        unknownExposure: _requiredAmount(json['unknown_exposure_milli_rub']),
        unpriced: _requiredAmount(json['unpriced_call_count']),
      );

  final String operation;
  final int count, reserved, estimated, unknownExposure, unpriced;
}

class AiExpenseCall {
  const AiExpenseCall({
    required this.operation,
    required this.startedAt,
    required this.outcome,
    this.workflow,
    this.unifiedJobId,
    this.result,
    this.priceStatus,
    this.reserved,
    this.estimated,
    this.actual,
  });

  factory AiExpenseCall.fromJson(Map<String, dynamic> json) => AiExpenseCall(
    operation: json['operation'] is String ? json['operation'] as String : '',
    startedAt: _date(json['started_at']),
    outcome: json['outcome'] is String ? json['outcome'] as String : '',
    workflow: json['workflow'] is String ? json['workflow'] as String : null,
    unifiedJobId: validUnifiedJobId(json['unified_job_id'])
        ? json['unified_job_id'] as String : null,
    result: json['result'] is String ? json['result'] as String : null,
    priceStatus: json['price_status'] is String ? json['price_status'] as String : null,
    reserved: _amount(json['reserved_milli_rub']),
    estimated: _amount(json['estimated_milli_rub']),
    actual: _amount(json['actual_milli_rub']),
  );

  final String operation, outcome;
  final String? workflow, result, priceStatus, unifiedJobId;
  final DateTime startedAt;
  final int? reserved, estimated, actual;
}

class AiExpenses {
  const AiExpenses({
    required this.day,
    required this.coverageStartedAt,
    required this.historicalComplete,
    required this.callCount,
    required this.reserved,
    required this.estimated,
    required this.actual,
    required this.unknownExposure,
    required this.unpriced,
    required this.byOperation,
    required this.calls,
    required this.nextOffset,
  });

  static AiExpenses parse(Object? raw, {required String requestedDay, required int offset, required int limit}) {
    if (raw is! Map<String, dynamic> ||
        raw['day'] != requestedDay ||
        raw['currency'] != 'RUB' ||
        raw['historical_complete'] is! bool ||
        raw['by_operation'] is! List ||
        raw['calls'] is! List) {
      throw const FormatException('invalid ledger response');
    }
    final operations = raw['by_operation'] as List;
    final calls = raw['calls'] as List;
    final next = raw['next_offset'];
    final count = _requiredAmount(raw['call_count']);
    if (operations.length > 100 ||
        calls.length > limit ||
        (next != null &&
            (next is! int || next <= offset ||
              next != offset + calls.length || next > count))) {
      throw const FormatException('invalid ledger page');
    }
    return AiExpenses(
      day: requestedDay,
      coverageStartedAt: _date(raw['coverage_started_at']),
      historicalComplete: raw['historical_complete'] as bool,
      callCount: count,
      reserved: _requiredAmount(raw['reserved_milli_rub']),
      estimated: _requiredAmount(raw['estimated_milli_rub']),
      actual: _amount(raw['actual_milli_rub']),
      unknownExposure: _requiredAmount(raw['unknown_exposure_milli_rub']),
      unpriced: _requiredAmount(raw['unpriced_call_count']),
      byOperation: List.unmodifiable(operations.map((e) =>
          AiExpenseBreakdown.fromJson(e as Map<String, dynamic>))),
      calls: List.unmodifiable(calls.map((e) =>
          AiExpenseCall.fromJson(e as Map<String, dynamic>))),
      nextOffset: next as int?,
    );
  }

  static Future<AiExpenses?> fetch({
    required String session,
    required String day,
    int offset = 0,
    int limit = 25,
  }) async {
    if (session.isEmpty || offset < 0 || limit < 1 || limit > 100 ||
        (day != 'all' && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day))) {
      throw const FormatException('invalid expense request');
    }
    final uri = Uri.parse(HouseRepository.baseUrl).resolve('/v1/admin/ai-expenses')
        .replace(queryParameters: {
          'day': day,
          'offset': '$offset',
          'limit': '$limit',
        });
    final result = await http.get(uri, headers: {
      'Authorization': 'Bearer $session',
    }).timeout(const Duration(seconds: 10));
    // Denied, expired and old server mean no owner-only data is displayed.
    if ([401, 403, 404].contains(result.statusCode)) return null;
    if (result.statusCode != 200) throw const FormatException('ledger unavailable');
    return parse(json.decode(utf8.decode(result.bodyBytes)), requestedDay: day, offset: offset, limit: limit);
  }

  final String day;
  final DateTime coverageStartedAt;
  final bool historicalComplete;
  final int callCount, reserved, estimated, unknownExposure, unpriced;
  final int? actual, nextOffset;
  final List<AiExpenseBreakdown> byOperation;
  final List<AiExpenseCall> calls;
}
