import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';

/// These are counters from an owner-only job trace, never provider text,
/// search queries or source URLs. Ignore unknown fields on older/newer servers.
const diagnosticCounterLabels = <String, String>{
  'search_queries': 'Поисковых запросов',
  'candidate_results': 'Кандидатов из поиска',
  'pdf_candidates': 'Документов PDF',
  'page_reads': 'Чтений страниц',
  'policy_denied': 'Недоступно по правилам источника',
  'read_failed': 'Не удалось прочитать',
  'no_exact_evidence': 'Нет сведений о точном здании',
  'structured_claims': 'Структурированных сведений',
  'extract_attempts': 'Попыток извлечения',
  'extracted_claims': 'Извлечённых сведений',
};

const diagnosticHostLabels = <String, String>{
  'results': 'Результатов',
  'not_approved': 'Источник не разрешён',
  'unsafe_url': 'Небезопасный адрес',
  'duplicate': 'Повторы',
  'title_conflict': 'Название не совпало',
  'pdf': 'PDF',
  'read_limit': 'Достигнут предел чтений',
  'policy_denied': 'Запрещено правилами источника',
  'read_failed': 'Ошибка чтения',
  'no_exact_evidence': 'Нет точного подтверждения',
  'accepted_evidence': 'Кандидатов с точным материалом',
};

/// Reasons refine the existing policy_denied/read_failed counts; never add
/// them to totals or expose the provider's raw URL, path, or error text.
const diagnosticReadReasonLabels = <String, String>{
  'host_or_route': 'Сайт или путь не разрешён',
  'robots_fetch': 'Не удалось получить правила сайта',
  'robots_invalid': 'Правила сайта не удалось разобрать',
  'robots_disallow': 'Путь запрещён правилами сайта',
  'robots_content': 'Содержимое правил сайта не прошло проверку',
  'page_fetch': 'Не удалось получить страницу',
  'page_status': 'Страница вернула ошибку',
  'page_mime': 'Неподдерживаемый формат страницы',
  'page_header': 'Заголовки страницы не прошли проверку',
  'page_content': 'Содержимое страницы не прошло проверку',
  'unknown': 'Причина не уточнена',
};

Map<String, int> _readReasons(Map raw) {
  final reasons = raw['read_reasons'];
  if (reasons is! Map) return const {};
  final result = <String, int>{};
  for (final key in diagnosticReadReasonLabels.keys) {
    if (!reasons.containsKey(key)) continue;
    final value = reasons[key];
    if (value is! int || value < 1 || value > 5) return const {};
    result[key] = value;
  }
  final total = (_count(raw['policy_denied']) ?? 0) + (_count(raw['read_failed']) ?? 0);
  if (result.values.fold(0, (sum, value) => sum + value) > total) return const {};
  return Map.unmodifiable(result);
}

bool validUnifiedJobId(Object? value) => value is String &&
    RegExp(r'^[0-9a-f]{32}$').hasMatch(value);

int? _count(Object? value) => value is int && value >= 0 &&
    value <= 9007199254740991 ? value : null;

Map<String, int> _counters(Map raw, Map<String, String> allowed) => {
  for (final key in allowed.keys)
    if (_count(raw[key]) case final value?) key: value,
};

class ResearchDiagnosticHost {
  const ResearchDiagnosticHost(this.hostname, this.counters, {this.readReasons = const {}});
  final String hostname;
  final Map<String, int> counters;
  final Map<String, int> readReasons;
}

class ResearchJobDiagnostics {
  const ResearchJobDiagnostics({
    required this.jobId, required this.status, required this.day,
    required this.counters, required this.hosts, required this.calls,
    required this.reserved, this.readReasons = const {},
  });

  final String jobId, status, day;
  // null means no trace was recorded, distinct from all-zero counters.
  final Map<String, int>? counters;
  final List<ResearchDiagnosticHost> hosts;
  final Map<String, int> readReasons;
  final int calls;
  final int? reserved;

  static ResearchJobDiagnostics parse(Object? raw, String expectedJob) {
    if (!validUnifiedJobId(expectedJob) || raw is! Map ||
        raw['job_id'] != expectedJob || raw['status'] is! String ||
        raw['day'] is! String || raw['calls'] is! List) {
      throw const FormatException('invalid job trace');
    }
    const statuses = {'queued', 'running', 'known', 'partial', 'not_found',
      'failed', 'unknown'};
    final status = raw['status'] as String;
    final day = raw['day'] as String;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day))
      throw const FormatException('invalid trace day');
    final diag = raw['diagnostics'];
    final hosts = <ResearchDiagnosticHost>[];
    if (diag is Map && diag['hosts'] is List) {
      for (final item in (diag['hosts'] as List).take(15)) {
        if (item is! Map) continue;
        final hostname = item['host'];
        if (hostname is! String || hostname.length > 253 ||
            !RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(hostname)) continue;
        hosts.add(ResearchDiagnosticHost(
          hostname.toLowerCase(), _counters(item, diagnosticHostLabels), readReasons: _readReasons(item)));
      }
    }
    return ResearchJobDiagnostics(
      jobId: expectedJob, status: statuses.contains(status) ? status : 'unknown',
      day: day,
      counters: diag is Map ? _counters(diag, diagnosticCounterLabels) : null,
      readReasons: diag is Map ? _readReasons(diag) : const {},
      hosts: List.unmodifiable(hosts), calls: (raw['calls'] as List).length,
      reserved: _count(raw['job_reserved_milli_rub']),
    );
  }

  static Future<ResearchJobDiagnostics?> fetch({
    required String session, required String jobId,
  }) async {
    if (session.isEmpty || !validUnifiedJobId(jobId))
      throw const FormatException('invalid trace request');
    final uri = Uri.parse(HouseRepository.baseUrl)
        .resolve('/v1/admin/building-research/jobs/$jobId');
    final response = await http.get(uri, headers: {
      'Authorization': 'Bearer $session',
    }).timeout(const Duration(seconds: 10));
    if ([401, 403, 404].contains(response.statusCode)) return null;
    if (response.statusCode != 200)
      throw const FormatException('trace unavailable');
    return parse(json.decode(utf8.decode(response.bodyBytes)), jobId);
  }
}
