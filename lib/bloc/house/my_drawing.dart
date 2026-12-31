import 'house_data.dart';
import '../city/city_identity.dart';

/// A drawing that the visitor has asked for.
class MyDrawing {
  const MyDrawing({
    required this.house,
    required this.status,
    required this.at,
    this.stage,
    this.approximate = false,
  });

  factory MyDrawing.fromJson(Map<String, dynamic> json) => MyDrawing(
    house: _house(json['house'] as Map<String, dynamic>),
    status:
        IllustrationStatus.values.asNameMap()[json['status']] ??
        IllustrationStatus.failed,
    stage: IllustrationStage.values.asNameMap()[json['stage']],
    at: DateTime.parse(json['at'] as String),
    approximate: json['variant'] == 'approximate',
  );

  static HouseData _house(Map<String, dynamic> data) {
    final city = data['city_id'] ?? 'spb';
    if (city is! String || !CityIdentity.ids.contains(city)) {
      throw const FormatException('unsupported drawing city');
    }
    if (city != 'spb' &&
        !CityIdentity.isExactFeature(city, data['feature_id'])) {
      throw const FormatException('invalid drawing feature identity');
    }
    return HouseData.fromJson(data, cityId: city);
  }

  final HouseData house;
  final bool approximate;

  /// Ready, drawing, unknown or failed.
  final IllustrationStatus status;

  /// Set while it is being drawn.
  final IllustrationStage? stage;

  /// When the visitor asked for it.
  final DateTime at;
}
