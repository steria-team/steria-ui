/// Stable destination IDs; settings retains its old ID when the map appears or
/// disappears. Their visual positions are derived from the enabled tabs.
abstract final class SteriaDestination {
  static const search = 0;
  static const settings = 1;
  static const map = 2;

  static List<int> tabs(bool mapEnabled) => [
    search,
    if (mapEnabled) map,
    settings,
  ];

  static int visible(int destination, bool mapEnabled) =>
      tabs(mapEnabled).contains(destination) ? destination : search;
}
