import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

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
  failed,
}

class BiographyRepository {
  /// Never starts a new one.
  Future<(BiographyStatus, Biography?)> look(String architect) =>
      _ask(architect, http.get);

  /// Asks to write one. It costs money, so the backend may want the [session]
  /// of a visitor who has signed in.
  Future<(BiographyStatus, Biography?)> start(
    String architect, {
    String? session,
  }) => _ask(
    architect,
    (uri) => http.post(
      uri,
      headers: {if (session != null) 'Authorization': 'Bearer $session'},
    ),
  );

  Future<(BiographyStatus, Biography?)> _ask(
    String architect,
    Future<http.Response> Function(Uri uri) send,
  ) async {
    final uri = Uri.parse(
      '${HouseRepository.baseUrl}/v1/architect/biography',
    ).replace(queryParameters: {'name': architect});
    final res = await send(uri).timeout(const Duration(seconds: 15));
    return switch (res.statusCode) {
      200 => (
        BiographyStatus.ready,
        Biography.fromJson(json.decode(res.body) as Map<String, dynamic>),
      ),
      202 => (BiographyStatus.writing, null),
      204 => (BiographyStatus.absent, null),
      401 => (BiographyStatus.signIn, null),
      404 => (BiographyStatus.unknown, null),
      429 => (BiographyStatus.limited, null),
      _ => (BiographyStatus.failed, null),
    };
  }
}
