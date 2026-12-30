import 'dart:typed_data';

class HouseData {
  const HouseData({
    required this.name,
    required this.address,
    this.city,
    this.architect,
    this.style,
    this.year,
    this.photo,
    this.illustration,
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
      photo: switch (json['photo']) {
        final Map<String, dynamic> photo => HousePhoto.fromJson(photo),
        _ => null,
      },
      illustration: json['illustration'] as String?,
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

  /// Path of a drawing by an AI on the backend.
  final String? illustration;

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
        RegExp(r'([а-яё]{3})(\d)'),
        (match) => '${match[1]}, ${match[2]}',
      );
}

/// The names in [HouseData.architect].
List<String> architectNames(String architects) => [
  for (final name in architects.split(RegExp('[,;]')))
    if (name.trim().isNotEmpty) name.trim(),
];

/// False for what the dataset writes in place of a name: a standard design
/// («ТП серия 137») or an unknown architect. The backend has the same rule.
bool hasWorks(String architect) => !RegExp(
  r'^(тп([^а-яё]|$)|не ?установлен|неизвест)',
  caseSensitive: false,
  unicode: true,
).hasMatch(architect);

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

enum IllustrationStatus {
  ready,

  /// Ask again in a few seconds.
  drawing,

  /// Nobody has asked for the drawing yet.
  absent,

  /// Too little is known about the building to draw it.
  unknown,

  /// Only a visitor who has signed in may start a new drawing.
  signIn,

  /// No more new drawings today.
  limited,

  /// No more new drawings today for this visitor.
  visitorLimited,
  failed,
}

/// What the backend does to make a drawing, in this order. The names are those
/// of the API.
enum IllustrationStage { queued, searching, studying, reviewing, painting }

class IllustrationAnswer {
  const IllustrationAnswer(
    this.status, {
    this.picture,
    this.stage = IllustrationStage.queued,
  });

  final IllustrationStatus status;

  /// Set when the drawing is ready.
  final Uint8List? picture;

  /// Means something only while the backend is drawing.
  final IllustrationStage stage;
}

/// How a drawing was made.
class IllustrationStory {
  const IllustrationStory({
    required this.prompt,
    required this.unique,
    required this.photos,
  });

  factory IllustrationStory.fromJson(Map<String, dynamic> json) =>
      IllustrationStory(
        prompt: json['prompt'] as String,
        unique: json['unique'] as String? ?? '',
        photos: json['photos'] as int? ?? 0,
      );

  final String prompt;

  /// What sets the building apart from the others. May be empty.
  final String unique;

  /// Number of photos from the internet that the AI looked at.
  final int photos;
}

/// Why the drawings were not removed.
enum ResetProblem { wrongCode, turnedOff, failed }

/// A photo from Wikimedia Commons.
class HousePhoto {
  /// A copy kept in the app; [file] is its percent-encoded name on Commons.
  const HousePhoto({
    required String this.asset,
    required String file,
    required this.author,
    required this.license,
  }) : url = null,
       _page = 'https://commons.wikimedia.org/wiki/File:$file';

  /// A photo that the backend loads from Commons.
  HousePhoto.fromJson(Map<String, dynamic> json)
    : asset = null,
      url = json['url'] as String,
      _page = json['page'] as String,
      author = json['author'] as String,
      license = json['license'] as String;

  /// Either this or [url] is set.
  final String? asset;
  final String? url;
  final String _page;
  final String author;
  final String license;

  /// Describes the photo and links to the text of its licence.
  Uri get page => Uri.parse(_page);

  String get credit => '$author, $license, Викисклад';
}
