import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_route.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';

class CityControls extends StatelessWidget {
  const CityControls({super.key, required this.onOpen});
  final ValueChanged<HouseData> onOpen;

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityCubit>().state;
    final cubit = context.read<CityCubit>();
    if (!cubit.showControls) return const SizedBox.shrink();
    final glass = Theme.of(context).extension<GlassColors>() != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          _CityButton(
            key: const ValueKey('city-selector'),
            icon: glass ? CupertinoIcons.building_2_fill : Icons.location_city,
            label: Text(city.name),
            onPressed: () async {
              final cities = await cubit.refresh();
              if (!context.mounted || !cubit.enabled) return;
              final picked = await showModalBottomSheet<City>(
                context: context,
                useSafeArea: true,
                backgroundColor: glass ? Colors.transparent : null,
                sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
                    ? AnimationStyle.noAnimation
                    : null,
                builder: (context) {
                  final list = ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in cities)
                        if (glass)
                          Pressable(
                            onTap: () => Navigator.of(context).pop(item),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 17,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.name,
                                      style: TextStyle(
                                        color: GlassColors.of(context).label,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (cubit.state.id == item.id)
                                    Icon(
                                      CupertinoIcons.check_mark,
                                      color: GlassColors.of(context).accent,
                                      size: 22,
                                    ),
                                ],
                              ),
                            ),
                          )
                        else
                          ListTile(
                            title: Text(item.name),
                            trailing: cubit.state.id == item.id
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () => Navigator.of(context).pop(item),
                          ),
                    ],
                  );
                  return glass
                      ? Padding(
                          padding: const EdgeInsets.all(10),
                          child: GlassSurface(
                            radius: 28,
                            minTint: .85,
                            child: list,
                          ),
                        )
                      : list;
                },
              );
              if (picked != null && context.mounted) {
                context.read<HouseBloc>().add(const ResetHouseSearch());
                await cubit.choose(picked);
              }
            },
          ),
          _CityButton(
            key: const ValueKey('city-map'),
            icon: glass ? CupertinoIcons.map : Icons.map_outlined,
            label: const Text('Карта'),
            onPressed: () async {
              await cubit.refresh();
              if (!context.mounted || !cubit.enabled) return;
              if (!cubit.available) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Новая карта пока недоступна')),
                );
                return;
              }
              await Navigator.of(context).push(
                glass
                    ? GlassRoute(
                        reduceMotion: MediaQuery.disableAnimationsOf(context),
                        builder: (_) =>
                            CityMapPage(city: cubit.state, onOpen: onOpen),
                      )
                    : MaterialPageRoute(
                        builder: (_) =>
                            CityMapPage(city: cubit.state, onOpen: onOpen),
                      ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class CityModeSwitch extends StatelessWidget {
  const CityModeSwitch({super.key});
  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CityCubit>();
    void change(bool value) {
      context.read<HouseBloc>().add(const ResetHouseSearch());
      cubit.setEnabled(value);
    }

    final colors = Theme.of(context).extension<GlassColors>();
    if (colors != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Pressable(
                onTap: () => change(!cubit.enabled),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Новый режим городов и карты',
                      style: TextStyle(color: colors.label, fontSize: 17),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Выключите, чтобы вернуться к прежнему Петербургу',
                      style: TextStyle(
                        color: colors.secondaryLabel,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            CupertinoSwitch(
              value: cubit.enabled,
              onChanged: change,
              activeTrackColor: colors.accent,
            ),
          ],
        ),
      );
    }
    return SwitchListTile(
      title: const Text('Новый режим городов и карты'),
      subtitle: const Text('Выключите, чтобы вернуться к прежнему Петербургу'),
      value: cubit.enabled,
      onChanged: change,
    );
  }
}

class _CityButton extends StatelessWidget {
  const _CityButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final Widget label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors == null)
      return OutlinedButton.icon(
        icon: Icon(icon),
        label: label,
        onPressed: onPressed,
      );
    return Pressable(
      onTap: onPressed,
      child: GlassSurface(
        radius: 25,
        blur: false,
        minTint: .6,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: colors.accent, size: 20),
            const SizedBox(width: 8),
            DefaultTextStyle.merge(
              style: TextStyle(
                color: colors.label,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              child: label,
            ),
          ],
        ),
      ),
    );
  }
}
