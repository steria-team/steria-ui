import 'package:equatable/equatable.dart';

enum SuggestionType { street, house }

/// A street or a house that fits what has been typed so far.
class Suggestion extends Equatable {
  const Suggestion({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.query,
  });

  factory Suggestion.fromJson(Map<String, dynamic> json) => Suggestion(
        type: json['type'] == 'street'
            ? SuggestionType.street
            : SuggestionType.house,
        title: json['title'] as String,
        subtitle: json['subtitle'] as String,
        query: json['query'] as String,
      );

  final SuggestionType type;
  final String title;

  /// May be empty.
  final String subtitle;

  /// For a street, the text to go on typing from; for a house, the address
  /// that finds it.
  final String query;

  @override
  List<Object?> get props => [type, title, subtitle, query];
}
