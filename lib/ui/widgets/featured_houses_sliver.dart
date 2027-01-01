import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/api/owner_http.dart' show ownerActionsAllowed, accessEpoch, accessEpochIsCurrent;
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

/// The Petersburg list already builds cards into the viewport's cache extent.
/// When scrolling down stops, warm just the next asset beyond those cards.
class FeaturedHousesSliver extends StatefulWidget {
  FeaturedHousesSliver({
    super.key,
    required this.houses,
    required Widget Function(int index, HouseData house) card,
  }) : _list = SliverList.builder(
         itemCount: houses.length,
         itemBuilder: (_, i) => card(i, houses[i]),
       );

  final List<HouseData> houses;

  // Keep the same list when just the route's current status changes.
  final SliverList _list;

  @override
  State<FeaturedHousesSliver> createState() => _FeaturedHousesSliverState();
}

class _FeaturedHousesSliverState extends State<FeaturedHousesSliver> {
  final _scopeEpoch = accessEpoch;
  ScrollPosition? _position;
  double? _start;
  double? _pendingEnd;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.of(context).position;
    if (position == _position) return;
    _position?.isScrollingNotifier.removeListener(_scrollChanged);
    _position = position;
    _start = _pendingEnd = null;
    position.isScrollingNotifier.addListener(_scrollChanged);
  }

  @override
  void dispose() {
    _position?.isScrollingNotifier.removeListener(_scrollChanged);
    _pendingEnd = null;
    super.dispose();
  }

  bool get _visible =>
      mounted && ownerActionsAllowed && accessEpochIsCurrent(_scopeEpoch) &&
      context.read<NavigatorBloc>().state == SteriaDestination.search &&
      TickerMode.getValuesNotifier(context).value.enabled &&
      ModalRoute.isCurrentOf(context) != false;

  Future<void> _scrollChanged() async {
    final position = _position!;
    if (position.isScrollingNotifier.value) {
      _start = position.pixels;
      _pendingEnd = null;
      return;
    }
    final end = position.pixels;
    if (_start == null || end <= _start! || end <= 0 || !_visible) return;

    // Wheel events may share a frame or arrive during a decode. Keep only
    // the latest stop and never run two speculative decodes in parallel.
    _pendingEnd = end;
    if (_busy) return;
    _busy = true;
    try {
      do {
        final binding = WidgetsBinding.instance;
        if (binding.hasScheduledFrame || binding.schedulerPhase != SchedulerPhase.idle) {
          await binding.endOfFrame;
        }
        final target = _pendingEnd;
        if (target == null) return;
        _pendingEnd = null;
        await _warmNext(_position!, target);
      } while (_pendingEnd != null);
    } finally {
      _busy = false;
    }
  }

  Future<void> _warmNext(ScrollPosition position, double end) async {
    bool stillIdle() =>
        _visible &&
        position == _position &&
        !position.isScrollingNotifier.value &&
        position.pixels == end;

    if (!stillIdle()) return;
    final list = context.findRenderObject() as RenderSliverList;
    final last = list.lastChild;
    if (last == null) return;
    final next = list.indexOf(last) + 1;
    if (next >= widget.houses.length) return;
    final photo = widget.houses[next].photo;
    if (photo == null || photo.asset?.startsWith('lib/data/photos/') != true) return;

    final provider = houseImage(photo);
    final Object key;
    try {
      key = await provider.obtainKey(createLocalImageConfiguration(context));
    } catch (_) {
      // The asset manifest itself may be unavailable.
      return;
    }
    if (!stillIdle() || imageCache.statusForKey(key).tracked) return;
    await precacheImage(provider, context, onError: (_, _) {
      // A decoder failure can leave the failed stream pending in ImageCache.
      // Let the next scroll or the card itself retry the same bundled file.
      if (imageCache.statusForKey(key).pending) imageCache.evict(key);
    });
    // A speculative bundled asset decode must not populate another role's cache.
    if (!accessEpochIsCurrent(_scopeEpoch)) imageCache.evict(key);
  }

  @override
  Widget build(BuildContext context) => widget._list;
}
