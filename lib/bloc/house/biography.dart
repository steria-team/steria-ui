import 'dart:async';
import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;

import 'house_repository.dart';

/// What an AI found out about an architect.
class Biography {
  const Biography({
    required this.fullName,
    required this.years,
    required this.text,
    required this.sources,
  });

  factory Biography.fromJson(Map<String, dynamic> json) => Biography(
    fullName: json['full_name'] as String,
    years: json['years'] as String? ?? '',
    text: json['text'] as String,
    sources: [
      for (final address in json['sources'] as List)
        if (Uri.tryParse(address as String) case final uri?
            when uri.isScheme('https') || uri.isScheme('http'))
          uri,
    ],
  );

  final String fullName;

  /// Of life. May be empty.
  final String years;
  final String text;
  final List<Uri> sources;
}

enum BiographyStatus {
  ready,

  /// The AI is at work, ask again in a few seconds.
  writing,

  /// Nobody has asked for it yet.
  absent,

  /// Too little is known, or it is a bureau.
  unknown,

  /// Only a visitor who has signed in may start a new one.
  signIn,

  /// No more new ones today.
  limited,
  paused,
  intentRequired,
  failed,
}

class BiographyRepository {
  /// Never starts a new one.
  Future<(BiographyStatus, Biography?)> look(String architect) =>
      _ask(architect, http.get);

  /// Explicit user action only. Writing may incur cost; status reads use look().
  Future<(BiographyStatus, Biography?)> start(
    String architect, {
    required String session,
  }) => _ask(
    architect,
    (uri) => http.post(
      uri,
      headers: {
        'Authorization': 'Bearer $session',
        'X-Steria-Intent': 'explicit-search',
      },
    ),
  );

  Future<(BiographyStatus, Biography?)> _ask(
    String architect,
    Future<http.Response> Function(Uri uri) send,
  ) async {
    final uri = Uri.parse('${HouseRepository.baseUrl}/v1/architect/biography')
        .replace(queryParameters: {'name': architect});
    final res = await send(uri).timeout(const Duration(seconds: 15));
    String? reason;
    try {
      final body = json.decode(res.body);
      if (body is Map &&
          const [
            'night_experiment_active',
            'explicit_intent_required',
          ].contains(body['reason']))
        reason = body['reason'] as String;
    } catch (_) {
      /* Older responses may omit a reason. */
    }
    return switch (res.statusCode) {
      200 => (
        BiographyStatus.ready,
        Biography.fromJson(json.decode(res.body) as Map<String, dynamic>),
      ),
      202 => (BiographyStatus.writing, null),
      204 => (BiographyStatus.absent, null),
      401 => (BiographyStatus.signIn, null),
      404 => (BiographyStatus.unknown, null),
      428 => (BiographyStatus.intentRequired, null),
      429 when reason == 'night_experiment_active' => (
        BiographyStatus.paused,
        null,
      ),
      429 => (BiographyStatus.limited, null),
      503 when reason == 'night_experiment_active' => (
        BiographyStatus.paused,
        null,
      ),
      _ => (BiographyStatus.failed, null),
    };
  }
}
