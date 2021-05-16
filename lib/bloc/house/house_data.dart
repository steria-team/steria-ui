import 'package:flutter/material.dart';


class HouseData {
  const HouseData({
    @required this.name,
    @required this.assetPath,
    @required this.distance,
    @required this.address})
      : assert(name != null),
        assert(assetPath != null),
        assert(distance != null),
        assert(address != null);

  final String name;
  final String assetPath;
  final String distance;
  final String address;
}
