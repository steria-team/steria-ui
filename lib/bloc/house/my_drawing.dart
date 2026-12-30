import 'house_data.dart';

/// A drawing that the visitor has asked for.
class MyDrawing {
  const MyDrawing({
    required this.house,
    required this.status,
    required this.at,
    this.stage,
  });

  factory MyDrawing.fromJson(Map<String, dynamic> json) => MyDrawing(
    house: HouseData.fromJson(json['house'] as Map<String, dynamic>),
    status:
        IllustrationStatus.values.asNameMap()[json['status']] ??
        IllustrationStatus.failed,
    stage: IllustrationStage.values.asNameMap()[json['stage']],
    at: DateTime.parse(json['at'] as String),
  );

  final HouseData house;

  /// Ready, drawing, unknown or failed.
  final IllustrationStatus status;

  /// Set while it is being drawn.
  final IllustrationStage? stage;

  /// When the visitor asked for it.
  final DateTime at;
}
