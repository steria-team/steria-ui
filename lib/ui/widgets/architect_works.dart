import 'press_feedback.dart';

import 'package:steriaf/api/owner_backend_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';

import 'discovery_metadata.dart';

import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

/// The names in [HouseData.architect], each on its own line. A tap on one
/// opens the works of that architect.
class ArchitectNames extends StatelessWidget {
  const ArchitectNames({
    super.key,
    required this.architects,
    required this.style,
    required this.accent,
    required this.onOpen,
    this.interactive = true,
    this.exactCredit = false,
  });

  final String architects;
  final TextStyle style;
  final Color accent;
  final ValueChanged<String> onOpen;
  final bool interactive, exactCredit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final name
          in exactCredit ? [architects.trim()] : architectNames(architects))
        if (interactive && hasWorks(name))
          SteriaPressable(
            onTap: () => onOpen(name),
            scale: 1,
            highlight: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Flexible(
                    child: Text(name, style: style.copyWith(color: accent)),
                  ),
                  const SizedBox(width: 6),
                  Icon(CupertinoIcons.chevron_forward, size: 15, color: accent),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(name, style: style),
          ),
    ],
  );
}

typedef WorksBuilder = Widget Function(
  BuildContext context,
  AsyncSnapshot<List<HouseData>> snapshot,
  VoidCallback retry,
);

/// Loads the works of [architect] for the pages of both designs.
class ArchitectWorksLoader extends StatefulWidget {
  const ArchitectWorksLoader({
    super.key,
    required this.architect,
    required this.builder,
    this.city = 'spb',
  });

  final String architect;
  final String city;
  final WorksBuilder builder;

  @override
  State<ArchitectWorksLoader> createState() => _ArchitectWorksLoaderState();
}

class _ArchitectWorksLoaderState extends State<ArchitectWorksLoader> {
  late Future<List<HouseData>> _future = _load();

  Future<List<HouseData>> _load() async => [
    for (final house in await HouseRepository().works(
      widget.architect,
      city: widget.city,
    ))
      withPhoto(house),
  ];

  void _retry() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _future,
    builder: (context, snapshot) => widget.builder(context, snapshot, _retry),
  );
}

String workTitle(HouseData house) =>
    house.name == house.address ? house.shortAddress : house.name;

/// «Невский проспект, 28 · 1902-1904», without what the title already says.
String workSubtitle(
  HouseData house, {
  ResearchAccuracy? accuracy,
  String separator = ' · ',
}) => [
  if (house.name != house.address) house.shortAddress,
  if (discoveryYear(house, accuracy: accuracy) case final year
      when year.isNotEmpty)
    year,
].join(separator);

/// A small photo of a building, or an icon. A drawing is shown only if it is
/// known to be ready, since a list must not start new ones.
class HouseThumbnail extends StatelessWidget {
  const HouseThumbnail({
    super.key,
    required this.photo,
    this.drawing,
    this.width = size,
    this.height = size,
    this.radius = 16,
  });

  static const size = 68.0;

  final HousePhoto? photo;
  final double width, height, radius;

  /// The path of a finished drawing, shown instead of the photo.
  final String? drawing;

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.apartment, size: 32, color: Colors.white70);
    final image = switch ((drawing, photo)) {
      (final path?, _) => backendImage(
        Uri.parse(HouseRepository.baseUrl).resolve(path),
      ),
      (_, final photo?) => houseImage(photo),
      _ => null,
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: width,
        height: height,
        color: const Color(0xFF8E9AA8),
        child: image == null
            ? icon
            : Image(
                // A long list of photos in full size would fill the memory.
                image: ResizeImage(
                  image,
                  width: (width * 1.5 * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                ),
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                frameBuilder: (context, child, frame, _) => frame == null
                    ? const Center(
                        child: CupertinoActivityIndicator(color: Colors.white),
                      )
                    : child,
                errorBuilder: (_, _, _) => icon,
              ),
      ),
    );
  }
}

const sourceArchitectWarning =
    'Здания с такой подписью об авторстве в источниках. Личность и биография не подтверждены; совпадения фамилий не объединяются в одну биографию.';
