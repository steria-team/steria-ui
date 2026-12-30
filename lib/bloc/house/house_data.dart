class HouseData {
  const HouseData({
    required this.name,
    required this.address,
    this.city,
    this.architect,
    this.style,
    this.year,
    this.photo,
    this.lat,
    this.lon,
  });

  /// Reads the answer of the backend, a flat object of dataset columns.
  factory HouseData.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString() ?? '';
    final name = text('r_name');
    final address = text('r_adress');
    return HouseData(
      name: name.isEmpty ? address : name,
      address: address,
      architect: text('r_architect'),
      style: text('r_style'),
      year: text('r_years_string'),
      lat: (json['lat'] as num?)?.toDouble(),
      lon: (json['lon'] as num?)?.toDouble(),
    );
  }

  final String name;
  final String address;

  /// Set when [address] leaves it out.
  final String? city;
  final String? architect;
  final String? style;
  final String? year;
  final HousePhoto? photo;

  /// Centre of the building, when known.
  final double? lat;
  final double? lon;

  String get fullAddress => city == null ? address : '$address, $city';

  /// The address without the postal code, the city and the letter:
  /// «Невский проспект, 28».
  String get shortAddress => address
      .replaceFirst(RegExp(r'^\d{6},\s*'), '')
      .replaceFirst(RegExp(r'^(г\.\s*)?Санкт-Петербург,?\s*'), '')
      .replaceFirst(', дом ', ', ')
      .replaceFirst(RegExp(r', литера \S+$'), '')
      // Some addresses lack the separator: «Парашютная улица61 к4».
      .replaceFirstMapped(
          RegExp(r'([а-яё]{3})(\d)'), (match) => '${match[1]}, ${match[2]}');
}

/// A building and the ones closest to it.
class HouseSurroundings {
  const HouseSurroundings({required this.house, required this.nearby});

  final HouseData house;

  /// From the nearest to the farthest.
  final List<NearbyHouse> nearby;
}

class NearbyHouse {
  const NearbyHouse({required this.house, required this.distance});

  final HouseData house;

  /// In metres.
  final int distance;
}

/// A photo from Wikimedia Commons, kept in the app.
class HousePhoto {
  const HousePhoto({
    required this.asset,
    required this.file,
    required this.author,
    required this.license,
  });

  final String asset;

  /// Name of the file on Wikimedia Commons, percent-encoded.
  final String file;
  final String author;
  final String license;

  /// Describes the photo and links to the text of its licence.
  Uri get page => Uri.parse('https://commons.wikimedia.org/wiki/File:$file');

  String get credit => '$author, $license, Викисклад';
}
