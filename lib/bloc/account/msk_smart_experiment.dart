import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';

/// Owner-only fixed DEV16–19 cohort, separate from normal research and both
/// photo experiments. A current server allowlist is mandatory.
const mskSmartTargets = <String, String>{
  'msk-osm-way-48287945': '1-й Новокузнецкий переулок, 1',
  'msk-osm-way-51259124': 'улица Рождественка, 20/8 с1',
  'msk-osm-way-34319966': 'улица Спиридоновка, 10',
  'msk-osm-way-40445939': 'улица Воронцово Поле, 3 с3',
};
const mskSmartReserve = 2000;
const mskSmartCap = 8000;
const mskSmartPendingKey = 'owner.mskSmartExperiment.pendingV1';

enum MskSmartAttemptState { reserved, completeUnverified, unknown }

/// Only aggregate result counts; never parses a raw snippet, URL, or fact.
class MskSmartDiagnostics {
  const MskSmartDiagnostics._(this.returned, this.snippets, this.exactClues,
      this.knownRank, this.pdf, this.reviewedRoutes, this.unreviewedRoutes, this.unsafe);
  final int returned, snippets, exactClues, knownRank, pdf,
      reviewedRoutes, unreviewedRoutes, unsafe;

  static MskSmartDiagnostics? tryParse(Object? raw) {
    if (raw is! Map) return null;
    const keys = ['returned_hits', 'snippet_hits', 'exact_address_clues',
      'known_source_rank', 'pdf_hits', 'reviewed_route_hits',
      'unreviewed_route_hits', 'unsafe_hits'];
    final counts = <int>[];
    for (final key in keys) {
      final value = raw[key];
      if (value is! int || value < 0 || value > 5) return null;
      counts.add(value);
    }
    if (counts.skip(1).any((v) => v > counts.first) ||
        counts[2] > counts[1] || counts[5] + counts[6] + counts[7] != counts.first) return null;
    return MskSmartDiagnostics._(counts[0], counts[1], counts[2], counts[3],
        counts[4], counts[5], counts[6], counts[7]);
  }
}

class MskSmartAttempt {
  const MskSmartAttempt(this.state, this.diagnostics);
  final MskSmartAttemptState state;
  final MskSmartDiagnostics? diagnostics;
}

class MskSmartExperiment {
  const MskSmartExperiment._(this.enabled, this.reserved, this.attempts);
  final bool enabled;
  final int reserved;
  final Map<String, MskSmartAttempt> attempts;

  bool get blocked => attempts.values.any((a) => a.state != MskSmartAttemptState.completeUnverified);
  bool canStart(String id) => enabled && !blocked && mskSmartTargets.containsKey(id) &&
      !attempts.containsKey(id) && reserved + mskSmartReserve <= mskSmartCap;

  static MskSmartExperiment parse(Object? raw) {
    if (raw is! Map || raw['version'] != 1 || raw['enabled'] is! bool ||
        raw['max_milli_rub'] != mskSmartCap || raw['reserved_milli_rub'] is! int ||
        raw['allowed_ids'] is! List || raw['attempts'] is! List) {
      throw const FormatException('invalid SMART experiment');
    }
    final ids = raw['allowed_ids'] as List;
    final reserved = raw['reserved_milli_rub'] as int;
    if (ids.length != mskSmartTargets.length || ids.toSet().length != ids.length ||
        ids.any((id) => id is! String || !mskSmartTargets.containsKey(id)) ||
        reserved < 0 || reserved > mskSmartCap) {
      throw const FormatException('invalid SMART limits');
    }
    final attempts = <String, MskSmartAttempt>{};
    final experimentIds = <String>{};
    for (final row in raw['attempts'] as List) {
      if (row is! Map || row['id'] is! String || !mskSmartTargets.containsKey(row['id']) ||
          attempts.containsKey(row['id']) || row['experiment_id'] is! String ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(row['experiment_id'] as String) ||
          !experimentIds.add(row['experiment_id'] as String) || row['at'] is! String ||
          DateTime.tryParse(row['at'] as String) == null) {
        throw const FormatException('invalid SMART attempt');
      }
      final state = switch (row['state']) {
        'reserved' => MskSmartAttemptState.reserved,
        'unknown' => MskSmartAttemptState.unknown,
        'complete_unverified' => MskSmartAttemptState.completeUnverified,
        _ => throw const FormatException('invalid SMART status'),
      };
      attempts[row['id'] as String] = MskSmartAttempt(state,
        state == MskSmartAttemptState.completeUnverified ? MskSmartDiagnostics.tryParse(row['diagnostics']) : null);
    }
    if (reserved != attempts.length * mskSmartReserve) {
      throw const FormatException('invalid SMART reserves');
    }
    return MskSmartExperiment._(raw['enabled'] as bool, reserved, Map.unmodifiable(attempts));
  }

  static Uri get _uri => Uri.parse(HouseRepository.baseUrl).resolve('/v1/admin/msk-smart-experiment');

  static Future<MskSmartExperiment?> fetch(String session) async {
    if (session.isEmpty) return null;
    final result = await http.get(_uri, headers: {'Authorization': 'Bearer $session'})
        .timeout(const Duration(seconds: 10));
    if ([401, 403, 404].contains(result.statusCode)) return null;
    if (result.statusCode != 200) throw const FormatException('SMART status unavailable');
    return parse(json.decode(utf8.decode(result.bodyBytes)));
  }

  /// Only after one explicitly confirmed current permission, never on reads.
  /// All outcomes must be reconciled by a GET, not by retry or POST body.
  static Future<void> start(String session, String id) async {
    if (session.isEmpty || !mskSmartTargets.containsKey(id)) throw const FormatException('invalid SMART start');
    await http.post(_uri.replace(path: '${_uri.path}/start'), headers: {
      'Authorization': 'Bearer $session',
      'X-Steria-Intent': 'explicit-search',
      'Content-Type': 'application/json',
    }, body: json.encode({'building_id': id, 'confirm': true}))
      .timeout(const Duration(seconds: 45));
  }
}
