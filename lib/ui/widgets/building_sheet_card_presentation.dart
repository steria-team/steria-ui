import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show Uint8List, ValueListenable;
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'house_picture_switch.dart' show PictureChoice;

typedef SheetArchitectOpen = void Function(BuildContext context,String architect,HouseData house);

/// The same card contents may be presented by a page or the root full map
/// sheet. A page never supplies this object, so its morph, external routes and
/// legacy automatic-admission behavior stay unchanged.
class BuildingSheetCardPresentation {
  const BuildingSheetCardPresentation({
    required this.scroll,required this.fullSettled,
    required this.openBuilding,required this.openArchitect,
    this.initialDetail,this.drawRequest,this.requestDrawing,this.previousTitle,this.back,
    this.readyDrawings=const {},
  });
  final ScrollController scroll;
  /// Drawings that the floating card has already read and shown.
  final Map<PictureChoice,Uint8List> readyDrawings;
  final ValueListenable<bool> fullSettled;
  final FeatureDetail? initialDetail;
  final ValueChanged<HouseData> openBuilding;
  final SheetArchitectOpen openArchitect;
  final ValueListenable<int>? drawRequest;
  final VoidCallback? requestDrawing;
  final String? previousTitle;
  final bool Function()? back;
}
