class HouseData {
  const HouseData({
    required this.name,
    required this.address,
    this.city,
    this.architect,
    this.style,
    this.year,
    this.photo,
  });

  final String name;
  final String address;

  /// Set when [address] leaves it out.
  final String? city;
  final String? architect;
  final String? style;
  final String? year;
  final HousePhoto? photo;

  String get fullAddress => city == null ? address : '$address, $city';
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
