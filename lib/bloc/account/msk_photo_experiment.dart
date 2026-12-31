import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';

/// Fixed, exact physical identities for the owner-only first Moscow tranche.
/// A server allowlist MUST confirm these before any action is offered.
const mskPhotoTargets = <String, String>{
  'msk-osm-way-31251336': 'Дегтярный пер., 6 с1',
  'msk-osm-way-39690142': 'Казанский пер., 8',
  'msk-osm-way-503287431': 'Малая Молчановка, 7 с4',
  'msk-osm-relation-15540951': 'Глинищевский пер., 3',
  'msk-osm-way-31793990': 'Печатников пер., 18 с2',
};

const mskPhotoReserve = 1000;
const mskPhotoCap = 5000;
const mskPhotoPendingKey = 'owner.mskPhotoExperiment.pendingV1';
const mskPhotoV2PendingKey = 'owner.mskPhotoExperiment.pendingV2';
const mskPhotoV2Targets = <String, String>{
  'msk-osm-way-39690142': 'Казанский пер., 8',
  'msk-osm-way-503287431': 'Малая Молчановка, 7 с4',
  'msk-osm-relation-15540951': 'Глинищевский пер., 3',
  'msk-osm-way-31793990': 'Печатников пер., 18 с2',
};

/// The second stage is a separate immutable ledger and fixed allowlist.
/// Never infer second-stage authorization from the first stage's results.
enum MskPhotoStage {
  first(1, 5000, mskPhotoTargets, mskPhotoPendingKey, '/v1/admin/msk-photo-experiment'),
  second(2, 4000, mskPhotoV2Targets, mskPhotoV2PendingKey, '/v1/admin/msk-photo-experiment-v2');

  const MskPhotoStage(this.variant, this.cap, this.targets, this.pendingKey, this.path);
  final int variant, cap;
  final Map<String, String> targets;
  final String pendingKey, path;
}


enum MskPhotoAttemptState { reserved, completeUnverified, unknown }

class MskPhotoAttempt {
  const MskPhotoAttempt(this.state, this.sources, {this.diagnostics});
  final MskPhotoAttemptState state;
  final List<Uri> sources;
  final MskPhotoDiagnostics? diagnostics;
}

/// Optional aggregate-only saved counts, not the provider's raw result.
class MskPhotoDiagnostics {
  const MskPhotoDiagnostics._(this.returned, this.inspected, this.retained,
      this.duplicates, this.unsafe, this.host, this.identityHint, this.truncated);
  final int returned, inspected, retained, duplicates, unsafe, host, identityHint, truncated;

  static MskPhotoDiagnostics? tryParse(Object? raw) {
    if (raw is! Map) return null;
    const keys = ['returned_hits', 'inspected_hits', 'retained_candidates',
      'duplicate_candidates', 'filtered_unsafe', 'filtered_host', 'filtered_identity_hint', 'truncated_hits'];
    final counts = <int>[];
    for (final key in keys) {
      final value = raw[key];
      if (value is! int || value < 0 || value > 100000) return null;
      counts.add(value);
    }
    if (counts[0] != counts[1] + counts[7] ||
        counts[1] != counts[2] + counts[3] + counts[4] + counts[5] + counts[6]) return null;
    return MskPhotoDiagnostics._(counts[0], counts[1], counts[2], counts[3], counts[4], counts[5], counts[6], counts[7]);
  }
}


/// Do not trust a candidate URL as an image, a fact, or an approved licence.
/// Only link to a bounded public HTTPS reference, never load it here.
Uri? _sourceLink(Object? raw) {
  if (raw is! String || raw.length > 1000) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
      uri.hasPort || uri.hasQuery || uri.hasFragment || !uri.host.contains('.') ||
      !RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(uri.host) ||
      RegExp(r'^\d+(\.\d+){3}$').hasMatch(uri.host) ||
      ['.local', '.internal', '.localhost', '.test', '.invalid', '.onion']
          .any(uri.host.endsWith)) return null;
  final allowed = switch (uri.host) {
    'mos.ru' || 'www.mos.ru' => uri.path.startsWith('/news/') || uri.path.startsWith('/city/projects/'),
    'pastvu.com' => RegExp(r'^/p/[1-9][0-9]*/?$').hasMatch(uri.path),
    'photobuildings.com' => RegExp(r'^/object/[1-9][0-9]*/?$').hasMatch(uri.path),
    _ => false,
  };
  return allowed ? uri : null;
}

Uri? _commonsLink(Object? raw) {
  if (raw is! String || raw.length > 300 || !raw.startsWith('File:') ||
      raw.length <= 5 || !RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(raw) ||
      RegExp(r'[\x00-\x1F\x7F]').hasMatch(raw)) return null;
  return Uri(scheme: 'https', host: 'commons.wikimedia.org',
      pathSegments: ['wiki', raw.replaceAll(' ', '_')]);
}

class MskPhotoExperiment {
  const MskPhotoExperiment._(this.stage, this.enabled, this.allowed, this.reserved, this.attempts);
  final MskPhotoStage stage;
  final bool enabled;
  final Set<String> allowed;
  final int reserved;
  final Map<String, MskPhotoAttempt> attempts;

  bool get blocked => attempts.values.any((a) => a.state != MskPhotoAttemptState.completeUnverified);
  bool canStart(String id) => enabled && !blocked &&
      allowed.contains(id) && stage.targets.containsKey(id) &&
      !attempts.containsKey(id) && reserved + mskPhotoReserve <= stage.cap;

  static MskPhotoExperiment parse(Object? raw, {MskPhotoStage stage = MskPhotoStage.first}) {
    if (raw is! Map || raw['version'] != stage.variant || raw['enabled'] is! bool ||
        raw['max_milli_rub'] != stage.cap ||
        raw['reserved_milli_rub'] is! int ||
        raw['attempts'] is! List) throw const FormatException('invalid photo pilot');
    final enabled = raw['enabled'] as bool;
    final reserved = raw['reserved_milli_rub'] as int;
    if ((enabled || raw.containsKey('max_variant')) && raw['max_variant'] != stage.variant ||
        (enabled || raw.containsKey('allowed_ids')) && raw['allowed_ids'] is! List) {
      throw const FormatException('invalid photo pilot capability');
    }
    final ids = raw['allowed_ids'] as List? ?? const [];
    if (ids.any((id) => id is! String || !stage.targets.containsKey(id)) ||
        ids.length != ids.toSet().length ||
        (enabled && ids.length != stage.targets.length) ||
        reserved < 0 || reserved > stage.cap) throw const FormatException('invalid photo pilot limits');
    final attempts = <String, MskPhotoAttempt>{};
    for (final row in raw['attempts'] as List) {
      if (row is! Map || row['id'] is! String || row['variant'] != stage.variant ||
          !stage.targets.containsKey(row['id']) || attempts.containsKey(row['id'])) {
        throw const FormatException('invalid photo attempt');
      }
      final state = switch (row['state']) {
        'reserved' => MskPhotoAttemptState.reserved,
        'complete_unverified' => MskPhotoAttemptState.completeUnverified,
        'unknown' => MskPhotoAttemptState.unknown,
        _ => throw const FormatException('invalid photo state'),
      };
      final candidates = row['unverified_candidates'];
      final sources = <Uri>{};
      if (state == MskPhotoAttemptState.completeUnverified && candidates is List) {
        for (final candidate in candidates.take(10)) {
          if (candidate is! Map) continue;
          if (_commonsLink(candidate['commons_title']) case final uri?) sources.add(uri);
          if (_sourceLink(candidate['source_page']) case final uri?) sources.add(uri);
        }
      }
      attempts[row['id'] as String] = MskPhotoAttempt(state, List.unmodifiable(sources),
          diagnostics: stage == MskPhotoStage.second && state == MskPhotoAttemptState.completeUnverified
              ? MskPhotoDiagnostics.tryParse(row['diagnostics']) : null);
    }
    if (reserved != attempts.length * mskPhotoReserve) {
      throw const FormatException('invalid photo reserves');
    }
    return MskPhotoExperiment._(stage, enabled, Set.unmodifiable(ids.cast<String>()), reserved, Map.unmodifiable(attempts));
  }

  static Uri _uri(MskPhotoStage stage) => Uri.parse(HouseRepository.baseUrl).resolve(stage.path);

  /// Signed-in owner confirmation comes from this endpoint itself.
  static Future<MskPhotoExperiment?> fetch(String session, {MskPhotoStage stage = MskPhotoStage.first}) async {
    if (session.isEmpty) return null;
    final result = await http.get(_uri(stage), headers: {'Authorization': 'Bearer $session'})
        .timeout(const Duration(seconds: 10));
    if ([401, 403, 404].contains(result.statusCode)) return null;
    if (result.statusCode != 200) throw const FormatException('photo pilot unavailable');
    return parse(json.decode(utf8.decode(result.bodyBytes)), stage: stage);
  }

  /// The only paid method: call solely from a confirmed explicit owner action.
  /// Never decode the POST body as availability: always reconcile with GET.
  static Future<void> start(String session, String id, {MskPhotoStage stage = MskPhotoStage.first}) async {
    if (session.isEmpty || !stage.targets.containsKey(id)) throw const FormatException('invalid photo pilot start');
    await http.post(_uri(stage).replace(path: '${stage.path}/$id/${stage.variant}'), headers: {
      'Authorization': 'Bearer $session',
      'X-Steria-Intent': 'explicit-search',
    }).timeout(const Duration(seconds: 45));
  }
}
