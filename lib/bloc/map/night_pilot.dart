import 'dart:convert';

import 'package:http/http.dart' as http;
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
      stoppedReason:
          raw['stopped_reason'] is String &&
              (raw['stopped_reason'] as String).isNotEmpty
          ? 'stopped'
          : null,
    );
  }

  static String rubles(int milli) => (milli / 1000)
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .replaceAll('.', ',');
}

class NightPilotBatch {
  const NightPilotBatch._(this.status, this.current, this.count);
  final String status;
  final int current, count;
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
    final count = (raw['items'] as List).length;
    final current = raw['current'] as int;
    if (count < 1 || count > 5 || current < 0 || current > count) return null;
    return NightPilotBatch._(raw['status'] as String, current, count);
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
