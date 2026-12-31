import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house.dart';

/// Optional owner-only, read-only server reservation ledger. Never derive
/// eligibility from the ordinary per-city quota or from a public map label.
class NightPilotQuota {
  const NightPilotQuota._({
    required this.enabled,
    required this.busy,
    required this.deadline,
    required this.searchReserved,
    required this.searchLimit,
    required this.drawingReserved,
    required this.drawingLimit,
    required this.cohort,
    required this.attempts,
    this.stoppedReason,
    this.batch,
  });
  final bool enabled, busy;
  final DateTime deadline;
  final int searchReserved, searchLimit, drawingReserved, drawingLimit;
  final Set<String> cohort;
  final Map<String, String> attempts;
  final String? stoppedReason;
  final NightPilotBatch? batch;

  static const modes = {'strict', 'balanced', 'expanded'};
  bool contains(String city, String feature) =>
      cohort.contains('$city/$feature');
  bool canResearch(String city, String feature, String mode) =>
      enabled &&
      DateTime.now().isBefore(deadline) &&
      !busy &&
      stoppedReason == null &&
      contains(city, feature) &&
      modes.contains(mode) &&
      ['msk', 'samui'].contains(city) &&
      searchReserved + 4000 <= searchLimit &&
      !attempts.containsKey('$city/$feature/$mode');
  static NightPilotQuota? tryParse(Object? raw) {
    if (raw is! Map ||
        raw['enabled'] is! bool ||
        raw['busy'] is! bool ||
        raw['deadline'] is! String ||
        raw['cohort'] is! List ||
        raw['attempts'] is! Map)
      return null;
    final deadline = DateTime.tryParse(raw['deadline'] as String);
    final sr = raw['search_reserved_milli_rub'],
        sl = raw['search_limit_milli_rub'];
    final dr = raw['drawing_reserved_milli_rub'],
        dl = raw['drawing_limit_milli_rub'];
    if (deadline == null ||
        sr is! int ||
        sl is! int ||
        dr is! int ||
        dl is! int ||
        sr < 0 ||
        sl < 0 ||
        sr > sl ||
        dr < 0 ||
        dl < 0 ||
        dr > dl ||
        sl > 480000 ||
        dl > 120000)
      return null;
    final cohort = <String>{
      for (final item in raw['cohort'] as List)
        if (item is String &&
            RegExp(
              r'^(msk|samui|bangkok)/(msk|samui|bangkok)-osm-(way|relation)-[0-9]+$',
            ).hasMatch(item) &&
            item.split('/')[1].startsWith('${item.split('/')[0]}-'))
          item,
    };
    final attempts = <String, String>{};
    for (final item in (raw['attempts'] as Map).entries) {
      if (item.key is! String || item.value is! Map) continue;
      final key = item.key as String;
      final value = item.value as Map;
      final parts = key.split('/');
      if (parts.length != 3 ||
          !cohort.contains('${parts[0]}/${parts[1]}') ||
          !{...modes, 'photo', 'approximate', 'geometry'}.contains(parts[2]))
        continue;
      // Any recorded reservation consumes the attempt, even unknown outcomes.
      attempts[key] = switch (value['status']) {
        'reserved' => 'reserved',
        'partial' => 'partial',
        'known' => 'known',
        'not_found' => 'not_found',
        'failed' => 'failed',
        'completed' => 'completed',
        'interrupted_unknown' => 'interrupted_unknown',
        _ => 'unknown',
      };
    }
    return NightPilotQuota._(
      enabled: raw['enabled'] as bool,
      busy: raw['busy'] as bool,
      deadline: deadline.toUtc(),
      searchReserved: sr,
      searchLimit: sl,
      drawingReserved: dr,
      drawingLimit: dl,
      cohort: Set.unmodifiable(cohort),
      attempts: Map.unmodifiable(attempts),
      batch: NightPilotBatch.tryParse(raw['batch']),
      stoppedReason: safeNightReason(raw['stopped_reason']),
    );
  }

  static String rubles(int milli) => (milli / 1000)
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .replaceAll('.', ',');
}

/// Normalize untrusted reasons; unknown nonempty text still disables starts
/// but is never exposed verbatim.
String? safeNightReason(Object? raw) {
  if (raw == null) return null;
  if (raw is! String) return 'stopped';
  if (raw.trim().isEmpty) return null;
  return const {
        'provider_or_storage_failure',
        'interrupted_unknown',
        'invalid_night_ledger',
        'night_deadline',
        'storage_failure',
        'storage_failed',
        'night_disabled',
        'night_stopped',
        'night_attempt_failed',
        'night_start_rejected',
        'night_budget',
        'night_busy',
        'night_already_reserved',
        'night_not_in_cohort',
        'unidentified_building',
        'ambiguous_building',
        'research_identity_changed',
        'site_identity_label_unresolved',
        'no_verified_facts',
        'no_matching_licensed_photo',
        'research_failed',
        'research_timeout',
        'refused',
      }.contains(raw)
      ? raw
      : 'stopped';
}

String nightStopMessage(String? reason) => switch (reason) {
  'provider_or_storage_failure' => 'Пилот остановлен после ошибки поставщика или сохранения; повторные запросы не выполняются.',
  'interrupted_unknown' => 'Пилот прерван; исход последней попытки неизвестен. Повторные запросы не выполняются.',
  'invalid_night_ledger' => 'Пилот остановлен: журнал резервов не прошёл проверку. Повторные запросы не выполняются.',
  'night_deadline' =>
    'Срок пилота закончился. Новые и повторные запросы не выполняются.',
  'storage_failure' || 'storage_failed' => 'Пилот остановлен после ошибки сохранения. Повторные запросы не выполняются.',
  'night_attempt_failed' =>
    'Пакет остановлен после ошибки попытки. Повторные запросы не выполняются.',
  'night_start_rejected' =>
    'Пакет остановлен: сервер не разрешил запуск следующего запроса.',
  'night_budget' => 'Пилот остановлен: недостаточно резерва.',
  'night_busy' => 'Выполняется другой запрос пилота.',
  _ => 'Пилот завершён или выключен.',
};
String? nightItemReason(String? reason) => switch (reason) {
  'provider_or_storage_failure' => 'Ошибка поставщика или сохранения',
  'interrupted_unknown' => 'Исход неизвестен',
  'invalid_night_ledger' => 'Журнал резервов не прошёл проверку',
  'night_deadline' => 'Срок закончился',
  'storage_failure' || 'storage_failed' => 'Ошибка сохранения',
  'night_start_rejected' => 'Запуск отклонён',
  'night_budget' => 'Недостаточно резерва',
  'night_already_reserved' => 'Попытка уже зарезервирована',
  'night_not_in_cohort' => 'Вне выборки',
  'unidentified_building' ||
  'ambiguous_building' ||
  'research_identity_changed' ||
  'site_identity_label_unresolved' => 'Объект не определён однозначно',
  'no_verified_facts' => 'Не найдены подтверждённые сведения',
  'no_matching_licensed_photo' => 'Не найдено подходящее разрешённое фото',
  'research_failed' || 'night_attempt_failed' => 'Ошибка исследования',
  'research_timeout' => 'Время ожидания истекло',
  'refused' => 'Поставщик отклонил запрос',
  _ => null,
};

class NightPilotBatchItem {
  const NightPilotBatchItem._(
    this.city,
    this.feature,
    this.kind,
    this.status,
    this.reason,
  );
  final String city, feature, kind, status;
  final String? reason;
  static NightPilotBatchItem? tryParse(Object? raw) {
    if (raw is! Map ||
        raw['city'] is! String ||
        raw['feature_id'] is! String ||
        raw['kind'] is! String)
      return null;
    final city = raw['city'] as String,
        feature = raw['feature_id'] as String,
        kind = raw['kind'] as String;
    if (!['samui', 'msk', 'bangkok'].contains(city) ||
        !RegExp('^$city-osm-(way|relation)-[0-9]+\$').hasMatch(feature) ||
        !{...NightPilotQuota.modes, 'photo'}.contains(kind))
      return null;
    final status = switch (raw['status']) {
      'pending' => 'pending',
      'starting' => 'starting',
      'running' => 'running',
      'skipped' => 'skipped',
      'known' => 'known',
      'partial' => 'partial',
      'not_found' => 'not_found',
      'failed' => 'failed',
      'stopped' => 'stopped',
      'completed' => 'completed',
      'interrupted_unknown' => 'interrupted_unknown',
      _ => 'unknown',
    };
    return NightPilotBatchItem._(
      city,
      feature,
      kind,
      status,
      safeNightReason(raw['reason']),
    );
  }

  String get label {
    final place = switch (city) {
      'msk' => 'Москва',
      'samui' => 'Самуи',
      _ => 'Бангкок',
    };
    final mode = switch (kind) {
      'strict' => 'Строгая',
      'balanced' => 'Сбалансированная',
      'expanded' => 'Расширенная',
      _ => 'Фото',
    };
    return '$place · контур ${feature.split('-').last} · $mode';
  }

  String statusLabel({required bool terminal}) => switch (status) {
    'pending' => terminal ? 'Не запущен' : 'Ожидает',
    'starting' => terminal ? 'Запуск не подтверждён' : 'Запускается',
    'running' => terminal ? 'Исход неизвестен' : 'Выполняется',
    'skipped' => 'Пропущен без запуска',
    'known' || 'completed' => 'Завершён',
    'partial' => 'Частичный результат',
    'not_found' => 'Сведения не найдены',
    'failed' => 'Ошибка',
    'stopped' => 'Остановлен',
    'interrupted_unknown' => 'Исход неизвестен',
    _ => 'Состояние неизвестно',
  };
}

class NightPilotBatch {
  const NightPilotBatch._(
    this.status,
    this.current,
    this.count,
    this.reason,
    this.items,
  );
  final String status;
  final int current, count;
  final String? reason;
  final List<NightPilotBatchItem> items;
  bool get terminal => status != 'running';
  String get title => switch (status) {
    'running' =>
      'Пакет: выполняется запрос ${(current + 1).clamp(1, count)} из $count',
    'completed' => 'Пакет завершён',
    'stopped' => 'Пакет остановлен',
    _ => 'Пакет прерван; исход последнего запроса неизвестен',
  };
  static NightPilotBatch? tryParse(Object? raw) {
    if (raw is! Map ||
        ![
          'running',
          'completed',
          'stopped',
          'interrupted_unknown',
        ].contains(raw['status']) ||
        raw['items'] is! List ||
        raw['current'] is! int)
      return null;
    final count = (raw['items'] as List).length,
        current = raw['current'] as int;
    if (count < 1 || count > 5 || current < 0 || current > count) return null;
    return NightPilotBatch._(
      raw['status'] as String,
      current,
      count,
      safeNightReason(raw['reason']),
      List.unmodifiable([
        for (final item in raw['items'] as List)
          if (NightPilotBatchItem.tryParse(item) case final safe?) safe,
      ]),
    );
  }
}

Future<NightPilotQuota?> readNightPilot(String session) async {
  final uri = Uri.parse(HouseRepository.baseUrl).resolve('/v1/research/night');
  final res = await http
      .get(uri, headers: {'Authorization': 'Bearer $session'})
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) return null;
  return NightPilotQuota.tryParse(json.decode(utf8.decode(res.bodyBytes)));
}

class NightBatchStart {
  const NightBatchStart(this.status, this.quota, this.reason);
  final int status;
  final NightPilotQuota? quota;
  final String? reason;
  bool get accepted => status == 202 && quota?.batch != null;
}

/// Batch only text modes here; photo discovery has an additional definitive
/// free-miss precondition and is not an option in this picker.
Future<NightBatchStart> startNightBatch(
  String session,
  NightPilotQuota quota,
  Set<String> selected,
  String mode,
) async {
  if (session.isEmpty ||
      selected.isEmpty ||
      selected.length > 5 ||
      !NightPilotQuota.modes.contains(mode) ||
      quota.searchReserved + selected.length * 4000 > quota.searchLimit ||
      selected.any((key) {
        final parts = key.split('/');
        return parts.length != 2 ||
            !quota.canResearch(parts[0], parts[1], mode);
      })) {
    throw const FormatException('invalid or ineligible batch');
  }
  final uri = Uri.parse(HouseRepository.baseUrl)
      .resolve('/v1/research/night/batch');
  final res = await http
      .post(
        uri,
        headers: {
          'Authorization': 'Bearer $session',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'items': [
            for (final key in selected)
              {
                'city': key.split('/')[0],
                'feature_id': key.split('/')[1],
                'kind': mode,
              },
          ],
        }),
      )
      .timeout(const Duration(seconds: 15));
  Object? raw;
  try {
    raw = json.decode(utf8.decode(res.bodyBytes));
  } catch (_) {}
  final reason = raw is Map ? raw['request_reason'] ?? raw['reason'] : null;
  return NightBatchStart(
    res.statusCode,
    NightPilotQuota.tryParse(raw),
    const {
          'night_already_reserved',
          'night_busy',
          'night_budget',
          'night_deadline',
          'night_disabled',
          'night_stopped',
          'night_not_in_cohort',
          'night_explicit_required',
        }.contains(reason)
        ? reason as String
        : null,
  );
}
