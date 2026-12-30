class HouseData {
  const HouseData({
    required this.name,
    required this.assetPath,
    required this.distance,
    required this.address,
    this.architect,
    this.style,
    this.year,
  });

  final String name;
  final String assetPath;
  final String distance;
  final String address;
  final String? architect;
  final String? style;
  final String? year;
}
