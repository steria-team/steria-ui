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

/// A photo from Wikimedia Commons.
class HousePhoto {
  const HousePhoto({
    required this.path,
    required this.author,
    required this.license,
  });

  /// Percent-encoded, with the two folders before the name: `1/1b/Name.jpg`.
  final String path;
  final String author;
  final String license;

  String get _name => path.split('/').last;

  /// Wikimedia only serves a few fixed widths; 960 suits a phone screen.
  String get url => 'https://upload.wikimedia.org/wikipedia/commons/thumb/'
      '$path/960px-$_name';

  /// Describes the photo and links to the text of its licence.
  Uri get page => Uri.parse('https://commons.wikimedia.org/wiki/File:$_name');

  String get credit => '$author, $license, Викисклад';
}
