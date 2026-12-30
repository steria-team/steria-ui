import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/house/house.dart';

import 'frosted_photo.dart';
import 'glass_house_page.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

class GlassHomePage extends StatelessWidget {
  const GlassHomePage({super.key});

  // The same sample cards as on the classic home page.
  static const _houses = [
    HouseData(
      name: 'Test',
      distance: '100',
      assetPath: 'lib/data/house_photo_empty.jpg',
      address: 'Москва, Красная площадь',
    ),
    HouseData(
      name: 'Test2',
      distance: '100500',
      assetPath: 'lib/data/house_photo_empty.jpg',
      address: 'Москва, Красная площадь',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return BlocListener<HouseBloc, HouseState>(
      listener: (context, state) {
        final house = state.houseData;
        if (state is SetHouseState && house != null) {
          GlassHousePage.open(context, house);
        }
      },
      child: GlassPage(
        title: 'Поиск',
        children: [
          const RepaintBoundary(child: _SearchField()),
          const _SearchStatus(),
          const SizedBox(height: 20),
          for (final (i, house) in _houses.indexed)
            Appear(
              order: i,
              child: RepaintBoundary(
                child: _HouseCard(house: house, heroTag: 'house-$i'),
              ),
            ),
        ],
      ),
    );
  }
}

class _SearchField extends StatefulWidget {
  const _SearchField();

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final query = _controller.text.trim();
    if (query.isEmpty) {
      _focus.requestFocus();
      return;
    }
    _focus.unfocus();
    context.read<HouseBloc>().add(SearchHouseEvent(query));
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => AnimatedScale(
        scale: _focus.hasFocus ? 1.015 : 1,
        duration: GlassMotion.of(context, 280),
        curve: GlassMotion.curve,
        child: child,
      ),
      child: GlassSurface(
        radius: 26,
        blur: false,
        child: Row(
          children: [
            Expanded(
              child: CupertinoTextField(
                controller: _controller,
                focusNode: _focus,
                onSubmitted: (_) => _submit(),
                textInputAction: TextInputAction.search,
                placeholder: 'Название улицы и номер дома',
                placeholderStyle:
                    TextStyle(color: colors.secondaryLabel, fontSize: 17),
                style: TextStyle(color: colors.label, fontSize: 17),
                cursorColor: colors.accent,
                // A fading cursor redraws the whole screen in every frame for
                // as long as the field is focused; a blinking one, twice a
                // second.
                cursorOpacityAnimates: false,
                keyboardAppearance: Theme.of(context).brightness,
                decoration: null,
                padding: const EdgeInsets.fromLTRB(20, 15, 8, 15),
              ),
            ),
            Pressable(
              onTap: _submit,
              label: 'Найти',
              scale: 0.88,
              child: SizedBox.square(
                dimension: 52,
                child: BlocBuilder<HouseBloc, HouseState>(
                  builder: (context, state) => AnimatedSwitcher(
                    duration: GlassMotion.of(context, 250),
                    child: state is HouseSearchLoading
                        ? CupertinoActivityIndicator(color: colors.label)
                        : Icon(CupertinoIcons.search, color: colors.accent),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Unfolds under the search field when nothing was found.
class _SearchStatus extends StatelessWidget {
  const _SearchStatus();

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return BlocBuilder<HouseBloc, HouseState>(
      builder: (context, state) => AnimatedSize(
        duration: GlassMotion.of(context, 320),
        curve: GlassMotion.curve,
        alignment: Alignment.topCenter,
        child: state is HouseSearchError
            ? Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.exclamationmark_circle,
                        color: colors.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Упс. Попробуйте другой адрес.',
                          style: TextStyle(color: colors.label, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
    );
  }
}

class _HouseCard extends StatelessWidget {
  const _HouseCard({required this.house, required this.heroTag});

  final HouseData house;
  final String heroTag;

  static const _height = 280.0;
  static const _inset = 10.0;
  static const _minTint = 0.25;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Pressable(
        onTap: () => GlassHousePage.open(context, house, heroTag: heroTag),
        child: SizedBox(
          height: _height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Hero(
                tag: heroTag,
                transitionOnUserGestures: true,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(32),
                  child: Image.asset(house.assetPath, fit: BoxFit.cover),
                ),
              ),
              Positioned(
                left: _inset,
                right: _inset,
                bottom: _inset,
                child: GlassSurface(
                  radius: 24,
                  shadow: false,
                  minTint: _minTint,
                  backdrop: FrostedPhoto(
                    assetPath: house.assetPath,
                    photoHeight: _height,
                    inset: _inset,
                    minTint: _minTint,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              house.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.label,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              house.address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  TextStyle(color: colors.label, fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        CupertinoIcons.location_solid,
                        size: 16,
                        color: colors.label,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        house.distance,
                        style: TextStyle(
                          color: colors.label,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
