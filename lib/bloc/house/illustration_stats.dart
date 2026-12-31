import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;

import 'house_repository.dart';

/// How many buildings the AI has drawn.
class IllustrationStats {
  const IllustrationStats({
    required this.drawn,
    required this.failed,
    required this.drawnToday,
    required this.leftToday,
    required this.perDay,
    this.costs,
  });

  factory IllustrationStats.fromJson(Map<String, dynamic> json) =>
      IllustrationStats(
        drawn: json['drawn'] as int,
        failed: json['failed'] as int,
        drawnToday: json['drawn_today'] as int,
        leftToday: json['left_today'] as int,
        perDay: json['per_day'] as int,
        costs: switch (json['owner']) {
          final Map<String, dynamic> owner => IllustrationCosts.fromJson(owner),
          _ => null,
        },
      );

  /// Null when the backend does not draw or is older than the statistics. The
  /// [session] of the owner adds the costs.
  static Future<IllustrationStats?> fetch({String? session}) async {
    final res = await http.get(
      Uri.parse('${HouseRepository.baseUrl}/v1/illustrations/stats'),
      headers: {if (session != null) 'Authorization': 'Bearer $session'},
    ).timeout(const Duration(seconds: 10));
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) {
      throw Exception('no statistics: ${res.statusCode}');
    }
    return IllustrationStats.fromJson(
        json.decode(res.body) as Map<String, dynamic>);
  }

  final int drawn;
  final int failed;
  final int drawnToday;

  /// How many more visitors may start today, out of [perDay].
  final int leftToday;
  final int perDay;

  /// Only for the owner.
  final IllustrationCosts? costs;
}

class IllustrationCosts {
  const IllustrationCosts({
    required this.spent,
    required this.since,
    required this.notes,
  });

  factory IllustrationCosts.fromJson(Map<String, dynamic> json) =>
      IllustrationCosts(
        spent: (json['spent_usd'] as num).toDouble(),
        since: DateTime.parse(json['since'] as String),
        notes: [
          for (final note
              in (json['notes'] as List).cast<Map<String, dynamic>>())
            IllustrationNote(
              at: DateTime.parse(note['at'] as String),
              address: note['address'] as String,
              problems: (note['problems'] as List).cast<String>(),
            ),
        ],
      );

  /// An estimate in US dollars.
  final double spent;
  final DateTime since;

  /// The newest first.
  final List<IllustrationNote> notes;
}

/// What went wrong while a building was drawn.
class IllustrationNote {
  const IllustrationNote({
    required this.at,
    required this.address,
    required this.problems,
  });

  final DateTime at;
  final String address;
  final List<String> problems;
}
