import 'dart:async';
import 'dart:math' as math;
import 'steria_motion.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'city_sheet_shell.dart';
import 'steria_sheet.dart';
import 'catalogue_loading.dart';
import 'press_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/house/house.dart';

class CityControls extends StatelessWidget {
  const CityControls({super.key});

  // One picker per app city controller, shared by home and map even if
  // the triggering widget is rebuilt or replaced during a navigation change.
  static final _openPickers = Expando<bool>('city picker');

  Future<void> _open(BuildContext context, CityCubit cubit, bool glass) async {
    if (_openPickers[cubit] == true ||
        !cubit.showControls ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final scope = CitySheetScope.maybeOf(context);
    if (scope != null) {
      final render = context.findRenderObject();
      final bounds = render is RenderBox && render.hasSize
          ? render.localToGlobal(Offset.zero) & render.size
          : null;
      if (scope.coordinator.open(openerBounds: bounds)) unawaited(cubit.refresh());
      return;
    }
    _openPickers[cubit] = true;
    ModalRoute<City>? pickerRoute;
    var selecting = false;
    try {
      // Refresh is a read-only background operation. The cached catalogue
      // is sufficient to paint the sheet on its very first frame.
      final refresh = cubit.refresh();
      final picked = await showSteriaSheet<City>(
        context: context,
        builder: (sheetContext) {
          pickerRoute = ModalRoute.of<City>(sheetContext);
          void pick(City item) {
            if (selecting || pickerRoute?.isCurrent != true) return;
            selecting = true;
            Navigator.of(sheetContext).pop(item);
          }

          return FutureBuilder<List<City>>(
            future: refresh,
            builder: (context, snapshot) => BlocBuilder<CityCubit, City>(
              bloc: cubit,
              builder: (context, _) {
                final cities = cubit.cities;
                final list = ListView(
                  key: const ValueKey('city-picker-sheet'),
                  shrinkWrap: true,
                  children: [
                    if (snapshot.connectionState != ConnectionState.done)
                      const DelayedStaticLoading(child: StaticLoadingLabel('Обновляю список городов…')),
                    for (final item in cities)
                      if (glass)
                        Pressable(
                          onTap: () => pick(item),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 17,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: TextStyle(
                                          color: GlassColors.of(context)
                                              .label,
                                          fontSize: 17,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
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
                          onTap: () => pick(item),
                        ),
                    if (cities.any((item) => item.metropolis))
                      CityAdditionalInformation(
                        cities: cities
                            .where((item) => item.metropolis)
                            .toList(),
                      ),
                  ],
                );
                return list;
              },
            ),
          );
        },
      );
      // Validate against the current advertised catalogue, not the tapped
      // row's potentially outdated snapshot. A dismissed picker changes
      // neither city nor the search.
      if (picked != null &&
          context.mounted &&
          !cubit.isClosed &&
          cubit.enabled && cubit.state.id != picked.id &&
          cubit.cities.any((item) => item.id == picked.id) &&
          ModalRoute.of(context)?.isCurrent != false) {
        context.read<HouseBloc>().add(const ResetHouseSearch());
        await cubit.choose(picked);
      }
    } finally {
      // The pop result can arrive before the closing animation finishes.
      // Hold the lock until that route is actually removed.
      try {
        await pickerRoute?.completed;
      } finally {
        _openPickers[cubit] = null;
      }
    }
  }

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
          Builder(builder: (buttonContext) => _CityButton(
            key: const ValueKey('city-selector'),
            icon: glass ? CupertinoIcons.building_2_fill : Icons.location_city,
            label: Text(city.name),
            onPressed: () => _open(buttonContext, cubit, glass),
          )),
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
            SteriaSwitchFeedback(child: CupertinoSwitch(
              value: cubit.enabled,
              onChanged: change,
              activeTrackColor: colors.accent,
            )),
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

/// New city catalogue preference is independent of the old city/map and
/// Samui beta switches. Server availability never implies user opt-in.
class MetropolisesSwitch extends StatelessWidget {
  const MetropolisesSwitch({super.key});
  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CityCubit>();
    const title = 'Мегаполисы';
    final description = !cubit.enabled
        ? 'Доступно в новом режиме городов и карты.'
        : !cubit.metropolitanAvailable
        ? 'Москва и Бангкок появятся, когда сервер подключит данные.'
        : cubit.hasNewYork
        ? 'Москва, Бангкок и Нью-Йорк. Выключите, чтобы оставить только прежние города.'
        : 'Москва и Бангкок. Выключите, чтобы оставить только прежние города.';
    void change(bool value) {
      context.read<HouseBloc>().add(const ResetHouseSearch());
      cubit.setMetropolises(value);
    }

    final colors = Theme.of(context).extension<GlassColors>();
    if (colors != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: colors.label, fontSize: 17),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      color: colors.secondaryLabel,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SteriaSwitchFeedback(child: CupertinoSwitch(
              key: const ValueKey('metropolises-switch'),
              value: cubit.metropolises,
              onChanged: cubit.enabled ? change : null,
              activeTrackColor: colors.accent,
            )),
          ],
        ),
      );
    }
    return SwitchListTile(
      key: const ValueKey('metropolises-switch'),
      title: const Text(title),
      subtitle: Text(description),
      value: cubit.metropolises,
      onChanged: cubit.enabled ? change : null,
    );
  }
}

/// Independent opt-in: unsupported servers leave classic data untouched.
class HiddenTreasuresSwitch extends StatelessWidget {
  const HiddenTreasuresSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CityCubit>();
    const title = 'Спрятанные сокровища (бета)';
    final description = cubit.enabled
        ? 'Дополнительные сведения OpenStreetMap на Самуи. Если сервер поддерживает режим.'
        : 'Доступно после включения нового режима городов и карты.';
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: colors.label, fontSize: 17),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      color: colors.secondaryLabel,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SteriaSwitchFeedback(child: CupertinoSwitch(
              key: const ValueKey('hidden-treasures-switch'),
              value: cubit.hiddenTreasures,
              onChanged: cubit.enabled ? cubit.setHiddenTreasures : null,
              activeTrackColor: colors.accent,
            )),
          ],
        ),
      );
    }
    return SwitchListTile(
      key: const ValueKey('hidden-treasures-switch'),
      title: const Text(title),
      subtitle: Text(description),
      value: cubit.hiddenTreasures,
      onChanged: cubit.enabled ? cubit.setHiddenTreasures : null,
    );
  }
}

class ResearchAccuracySettings extends StatelessWidget {
  const ResearchAccuracySettings({super.key, this.forceVisible = false});
  final bool forceVisible;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CityCubit>();
    final unified = cubit.cities.any((city) => city.buildingResearchEnabled == true);
    if ((!forceVisible && !cubit.hiddenTreasures && !unified) || !cubit.enabled)
      return const SizedBox.shrink();
    final glass = Theme.of(context).extension<GlassColors>();
    final secondary = TextStyle(
      color:
          glass?.secondaryLabel ??
          Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 13,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            unified ? 'Точность поиска сведений' : 'Точность проверки (управляемый поиск)',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final largeText = MediaQuery.textScalerOf(context).scale(12) > 17;
              if (glass != null && !largeText) {
                return SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<ResearchAccuracy>(
                    groupValue: cubit.accuracy,
                    children: {
                      for (final value in ResearchAccuracy.values)
                        value: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 2,
                          ),
                          child: Text(
                            value.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    },
                    onValueChanged: (value) {
                      if (value != null) cubit.setResearchAccuracy(value);
                    },
                  ),
                );
              }
              return SegmentedButton<ResearchAccuracy>(
                direction: constraints.maxWidth < 390 || largeText
                    ? Axis.vertical
                    : Axis.horizontal,
                segments: [
                  for (final value in ResearchAccuracy.values)
                    ButtonSegment(value: value, label: Text(value.title)),
                ],
                selected: {cubit.accuracy},
                onSelectionChanged: (value) =>
                    cubit.setResearchAccuracy(value.single),
              );
            },
          ),
          const SizedBox(height: 8),
          Text(
            unified
                ? switch (cubit.accuracy) {
                    ResearchAccuracy.strict => 'Из новых результатов видны только независимо проверенные сведения.',
                    ResearchAccuracy.balanced => 'Проверенные сведения и допустимые результаты поиска с явным статусом.',
                    ResearchAccuracy.expanded => 'Все допустимые находки о точном здании, включая отдельно отмеченные сведения ИИ и разночтения.',
                  }
                : cubit.accuracy.description,
            style: secondary,
          ),
          const SizedBox(height: 4),
          Text(
            unified
                ? 'Прежние данные каталога остаются со своим статусом. Смена режима не запускает поиск и не тратит лимит. Идентичность здания и права на фото не ослабляются.'
                : 'Строгая проверяет подтверждающие страницы; в остальных режимах могут появиться отдельно отмеченные результаты поиска Яндекса. Идентичность здания, год и права на фото по-прежнему проверяются.',
            style: secondary,
          ),
        ],
      ),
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
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.padded,
          backgroundColor: Theme.of(context).colorScheme.surface,
          foregroundColor: Theme.of(context).colorScheme.onSurface,
        ),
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
            Flexible(
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: colors.label,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
                child: label,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Coverage and limits are deliberately collapsed on the search home and picker.
class CityAdditionalInformation extends StatelessWidget {
  const CityAdditionalInformation({
    super.key,
    required this.cities,
    this.total,
    this.initiallyExpanded = false,
    this.searchHome = false,
  });
  final List<City> cities;
  final int? total;
  final bool initiallyExpanded;
  // The ordinary search home shows geographic scope and attributions only;
  // building confidence and source assessment belong in the building card.
  final bool searchHome;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: ValueKey('city-extra-${cities.map((c) => c.id).join('-')}'),
    initiallyExpanded: initiallyExpanded,
    title: const Text(
      'Дополнительная информация',
      style: TextStyle(fontSize: 14),
    ),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    expandedAlignment: Alignment.centerLeft,
    children: [
      for (final city in cities)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (cities.length > 1)
              Text(
                city.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            Text(city.coverageLabel, key: ValueKey('city-coverage-${city.id}')),
            if (!searchHome && city.coverageNote?.isNotEmpty == true)
              Text(city.coverageNote!),
            if (city.buildingCount != null)
              Text('Контуров в снимке: ${city.buildingCount}'),
            if (total != null)
              Text(searchHome ? 'Карточек в каталоге: $total' : 'Карточек с источниками: $total'),
            if (city.snapshot case final snapshot?)
              Text(
                'Снимок: ${snapshot.day}.${snapshot.month}.${snapshot.year}',
              ),
            if (!searchHome)
              Text(
              city.id == 'msk' && city.researchEnabled == true
                  ? 'История из открытых источников. Управляемый поиск включён для владельца.'
                  : city.photoSearchEnabled == true
                  ? 'История и фотографии из открытых источников.'
                  : 'Сведения из открытых источников. Поиск ИИ и рисунки пока недоступны.',
            ),
            if (city.id == 'nyc') ...[
              if (!searchHome &&
                  city.researchEnabled != true &&
                  city.illustrationEnabled != true)
                const Text('Поиск сведений ИИ и рисунки пока недоступны.'),
              NycDataAttribution(searchHome: searchHome),
            ] else
              Text(searchHome ? '© OpenStreetMap' : '© OpenStreetMap · данные из открытых источников'),
            const SizedBox(height: 8),
          ],
        ),
    ],
  );
}

/// Shared attribution for the city selector, feed and building card; sources
/// describe historical facts and geometry separately, not verified history.
class NycDataAttribution extends StatelessWidget {
  const NycDataAttribution({super.key, this.searchHome = false});
  final bool searchHome;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(NycSources.scope),
      const Text(NycSources.credit),
      if (!searchHome)
        const Text(
          'Данные города отфильтрованы и сопоставлены Steria; город не подтверждает результаты.',
        ),
      Wrap(
        children: [
          TextButton(
            onPressed: () => launchUrl(NycSources.footprints),
            child: const Text('Контуры OTI'),
          ),
          TextButton(
            onPressed: () => launchUrl(NycSources.addressPoints),
            child: const Text('Адресные точки OTI'),
          ),
          TextButton(
            onPressed: () => launchUrl(NycSources.landmarks),
            child: const Text('Сведения LPC'),
          ),
          TextButton(
            onPressed: () => launchUrl(NycSources.terms),
            child: const Text('Условия использования'),
          ),
        ],
      ),
    ],
  );
}


/// The mock has proportional segment widths; measure every full label in
/// the current type scale, reserving padding and an actual 44pt target.
List<double> cityAccuracyWidths(BuildContext context) {
  const style = TextStyle(fontSize: 12);
  final scale = MediaQuery.textScalerOf(context);
  return [for (final mode in ResearchAccuracy.values) (() {
    final painter = TextPainter(text: TextSpan(text: mode.title, style: style),
      textDirection: Directionality.of(context), textScaler: scale, maxLines: 1)..layout();
    final width = math.max(44.0, painter.width.ceilToDouble() + 16);
    painter.dispose();
    return width;
  })()];
}

bool cityAccuracyNeedsRows(BuildContext context, double width) =>
    cityAccuracyWidths(context).fold(4.0, (sum, value) => sum + value) > width;

String cityAccuracyExplanation(ResearchAccuracy value) => switch(value) {
  ResearchAccuracy.strict => 'Видны только независимо проверенные сведения.',
  ResearchAccuracy.balanced => 'Проверенные сведения и допустимые результаты поиска с явным статусом.',
  ResearchAccuracy.expanded => 'Все допустимые находки о точном здании, с пометками ИИ и разночтениями.',
};

/// One CityCubit preference, shared with Settings. No research is invoked by
/// choosing a mode. The owner shell owns city choice and dismissal.
class CitySheetContent extends StatelessWidget {
  const CitySheetContent({super.key, required this.controller, required this.layout,
    required this.cities, required this.cubit, required this.scroll, required this.onChoose});
  final SteriaSheetController controller;
  final SteriaSheetLayout layout;
  final List<City> cities;
  final CityCubit cubit;
  final ScrollController scroll;
  final ValueChanged<City> onChoose;

  @override
  Widget build(BuildContext context) {
    final detent = layout.resolve(controller.detent);
    final current = cubit.state.id;
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final palette = theme.colorScheme;
    final label = glass?.label ?? palette.onSurface;
    final selected = glass?.accent ?? palette.primary;
    final selectedLabel = glass == null ? palette.onPrimary :
      theme.brightness == Brightness.dark ? Colors.black : Colors.white;
    final fill = glass?.fill ?? palette.surfaceContainerHighest;
    final separator = glass?.separator ?? palette.outlineVariant;
    final card = glass?.glass ?? palette.surfaceContainerLow;
    if (detent == SteriaSheetDetent.compact) {
      final ordered = [
        ...cities.where((city) => city.id == current),
        ...cities.where((city) => city.id != current),
      ];
      return SingleChildScrollView(
        key: const ValueKey('city-picker-sheet'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final city in ordered)
            Padding(padding: const EdgeInsets.only(right: 8),
              child: Semantics(selected: city.id == current,
                child: ChoiceChip(
                  key: ValueKey('city-compact-${city.id}'),
                  label: Text(city.name, style: TextStyle(fontSize: 15,
                    color: city.id == current ? selectedLabel : label)),
                  selected: city.id == current, showCheckmark: true,
                  checkmarkColor: selectedLabel,
                  selectedColor: selected, backgroundColor: fill,
                  side: BorderSide.none, shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  visualDensity: VisualDensity.standard,
                  onSelected: (_) => onChoose(city),
                ),
              ),
            ),
        ]),
      );
    }
    final hasAccuracy = cubit.cities.any((city) => city.buildingResearchEnabled == true);
    final full = detent == SteriaSheetDetent.full;
    final background = full ? card : fill;
    return ListView(
      key: const ValueKey('city-picker-sheet'),
      controller: scroll,
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + (full ? MediaQuery.paddingOf(context).bottom : 0)),
      children: [
        Semantics(header: true, child: const Text('Город', textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17))),
        if (hasAccuracy) ...[
          const SizedBox(height: 8),
          const Text('Точность поиска сведений', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, c) {
            if (cityAccuracyNeedsRows(context, c.maxWidth)) {
              return Material(color: background, borderRadius: BorderRadius.circular(22), clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (final mode in ResearchAccuracy.values) ...[
                    if (mode != ResearchAccuracy.values.first) Divider(height: 1, thickness: 1, color: separator),
                    ListTile(
                      key: ValueKey('city-accuracy-${mode.name}'),
                      title: Text(mode.title), minTileHeight: 48,
                      visualDensity: VisualDensity.standard,
                      textColor: label, selectedColor: label,
                      selected: cubit.accuracy == mode,
                      trailing: cubit.accuracy == mode ? Icon(Icons.check, color: selected) : null,
                      onTap: () => cubit.setResearchAccuracy(mode),
                    ),
                  ],
                ]));
            }
            final widths = cityAccuracyWidths(context);
            return DecoratedBox(
              key: const ValueKey('city-accuracy-segments'),
              decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(25)),
              child: Padding(padding: const EdgeInsets.all(2), child: Row(children: [
                for (final (index, mode) in ResearchAccuracy.values.indexed)
                  Expanded(flex: widths[index].ceil(), child: Semantics(selected: cubit.accuracy == mode,
                    child: SteriaPressable(
                      label: mode.title,
                      key: ValueKey('city-segment-${mode.name}'),
                      onTap: () => cubit.setResearchAccuracy(mode),
                      scale: 1,
                      child: AnimatedContainer(
                        duration: SteriaMotion.movement(context, SteriaMotion.tapSettle),
                        curve: SteriaMotion.curve,
                        alignment: Alignment.center,
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        decoration: BoxDecoration(color: cubit.accuracy == mode
                          ? (glass?.glass ?? palette.surface) : Colors.transparent,
                          borderRadius: BorderRadius.circular(23)),
                        child: ExcludeSemantics(child: Text(mode.title, textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: label))),
                      ),
                    ),
                  )),
              ])),
            );
          }),
          const SizedBox(height: 6),
          Text(cityAccuracyExplanation(cubit.accuracy), style: theme.textTheme.bodySmall?.copyWith(color: label)),
        ],
        const SizedBox(height: 10),
        Material(key: const ValueKey('city-list-card'), color: background, borderRadius: BorderRadius.circular(20), clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (index, city) in cities.indexed) ...[
              if (index > 0) Divider(height: 1, thickness: 1, color: separator),
              ListTile(
                key: ValueKey('city-row-${city.id}'), minTileHeight: 48,
                contentPadding: const EdgeInsets.symmetric(horizontal: 15),
                title: Text(city.name), selected: city.id == current,
                visualDensity: VisualDensity.standard,
                textColor: label, selectedColor: label,
                trailing: city.id == current ? Icon(Icons.check, color: selected, size: 20) : null,
                onTap: () => onChoose(city),
              ),
            ],
          ]),
        ),
        if (full) ...[
          if (hasAccuracy) ...[
            const SizedBox(height: 10),
            Material(key: const ValueKey('city-accuracy-explanation-card'), color: card,
              borderRadius: BorderRadius.circular(20), clipBehavior: Clip.antiAlias,
              child: Padding(padding: const EdgeInsets.all(14), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Что значит точность', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  for (final mode in ResearchAccuracy.values)
                    Text('${mode.title}: ${cityAccuracyExplanation(mode)}', style: theme.textTheme.bodySmall?.copyWith(color: label)),
                ],
              )),
            ),
          ],
          const SizedBox(height: 10),
          Material(key: const ValueKey('city-coverage-card'), color: card,
            borderRadius: BorderRadius.circular(22), clipBehavior: Clip.antiAlias,
            child: CityAdditionalInformation(cities: cities),
          ),
        ],
      ],
    );
  }
}
