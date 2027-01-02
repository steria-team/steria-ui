import 'dart:async';
import 'dart:math' as math;
import 'steria_motion.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'city_location_icon.dart';
import 'city_sheet_shell.dart';
import 'map_geo_scope.dart';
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
  const CityControls({super.key,this.mapLayout=false,this.mapHome=false,this.withMode=false});
  final bool withMode;
  final bool mapLayout;
  final bool mapHome;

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
    if (mapHome) {
      return Material(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: .96),
        shape: const StadiumBorder(),
        elevation: 3,
        shadowColor: Colors.black26,
        child: Builder(builder: (buttonContext) => SteriaPressable(
          key: const ValueKey('city-selector'),
          label: '${city.name}, выбрать город',
          onTap: () => _open(buttonContext, cubit, glass),
          child: ExcludeSemantics(child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: EdgeInsets.symmetric(horizontal: withMode ? 11 : 15, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(city.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, height: 22 / 17, fontWeight: FontWeight.w600))),
              SizedBox(width: withMode ? 5 : 7),
              Icon(CupertinoIcons.chevron_down, size: withMode ? 13 : 15),
            ]),
          )),
        )),
      );
    }
    if(mapLayout) return Builder(builder:(buttonContext)=>SizedBox(width:double.infinity,child:OutlinedButton(
      key:const ValueKey('city-selector'),onPressed:()=>_open(buttonContext,cubit,glass),
      style:OutlinedButton.styleFrom(minimumSize:const Size(44,44),
        visualDensity:VisualDensity.standard,tapTargetSize:MaterialTapTargetSize.padded,
        alignment:Alignment.centerLeft,shape:const StadiumBorder(),
        padding:const EdgeInsets.symmetric(horizontal:16,vertical:11),
        backgroundColor:Theme.of(context).colorScheme.surface.withAlpha(255),
        foregroundColor:Theme.of(context).colorScheme.onSurface,
        side:BorderSide.none,textStyle:Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight:FontWeight.w700)),
      child:Text(city.name),
    )));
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
  const ResearchAccuracySettings({
    super.key,
    this.forceVisible = false,
    this.verticalChoices = false,
  });
  final bool forceVisible;
  final bool verticalChoices;

  String _description(ResearchAccuracy value, bool unified) => unified
      ? switch (value) {
          ResearchAccuracy.strict => 'Видны только проверенные архитектурные сведения.',
          ResearchAccuracy.balanced => 'Проверенные сведения и допустимые результаты поиска с явным статусом.',
          ResearchAccuracy.expanded => 'Все допустимые находки о точном здании, включая отдельно отмеченные сведения ИИ и разночтения.',
        }
      : value.description;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CityCubit>();
    final unified = cubit.cities.any(
      (city) => city.buildingResearchEnabled == true,
    );
    if ((!forceVisible && !cubit.publicScope && !cubit.hiddenTreasures && !unified) || !cubit.enabled)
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
          if (verticalChoices)
            RadioGroup<ResearchAccuracy>(
              groupValue: cubit.accuracy,
              onChanged: (value) {
                if (value != null) cubit.setResearchAccuracy(value);
              },
              child: Column(
                children: [
                  for (final value in ResearchAccuracy.values)
                    RadioListTile<ResearchAccuracy>(
                      value: value,
                      contentPadding: EdgeInsets.zero,
                      activeColor: glass?.accent,
                      title: Text(
                        value.title,
                        style: const TextStyle(fontSize: 16),
                      ),
                      subtitle: Text(
                        cubit.publicScope ? publicAccuracyExplanation(value) : _description(value, unified),
                        style: secondary,
                      ),
                    ),
                ],
              ),
            )
          else ...[
            Text(
              cubit.publicScope
                  ? 'Точность сведений из базы'
                  : unified
                  ? 'Точность поиска сведений'
                  : 'Точность проверки (управляемый поиск)',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final largeText =
                    MediaQuery.textScalerOf(context).scale(12) > 17;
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
            Text(cubit.publicScope ? publicAccuracyExplanation(cubit.accuracy) : _description(cubit.accuracy, unified), style: secondary),
          ],
          const SizedBox(height: 4),
          Text(
            cubit.publicScope ? 'Меняется только отображение сохранённых сведений. Новый поиск не запускается.' : unified
                ? 'Точность применяется и к сохранённым сведениям. Смена режима не запускает поиск и не тратит лимит. Название, адрес и точная идентичность здания сохраняются.'
                : 'Строгая показывает только проверенные архитектурные сведения. В остальных режимах могут появиться отдельно отмеченные данные источников и ИИ; смена режима не запускает поиск.',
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
  Widget build(BuildContext context) => KeyedSubtree(
    // Its own PageStorage slot. Without it the fold state (a bool) lands in
    // the slot of the page's scroll offset (a double), and either one throws
    // when it reads the other.
    key: PageStorageKey('city-extra-state-${cities.map((c) => c.id).join('-')}'),
    child: ExpansionTile(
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
    ),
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
TextStyle _accuracyStyle(BuildContext context, double width) =>
    DefaultTextStyle.of(context).style.copyWith(
      fontSize: width < 300 ? 12 : 13, height: 1.3,
      fontWeight: FontWeight.w600, letterSpacing: 0,
      color: Theme.of(context).colorScheme.onSurface,
    );

List<double> cityAccuracyWidths(BuildContext context, {double? homeWidth}) {
  final style = homeWidth == null ? const TextStyle(fontSize: 12) : _accuracyStyle(context, homeWidth);
  final scale = MediaQuery.textScalerOf(context);
  return [for (final mode in ResearchAccuracy.values) (() {
    final painter = TextPainter(text: TextSpan(text: mode.title, style: style),
      textDirection: Directionality.of(context), textScaler: scale, maxLines: 1)..layout();
    final width = math.max(44.0, painter.width.ceilToDouble() + (homeWidth == null ? 16 : 10));
    painter.dispose();
    return width;
  })()];
}

bool cityAccuracyNeedsRows(BuildContext context, double width, {bool mapHome = false}) =>
    cityAccuracyWidths(context, homeWidth: mapHome ? width - 6 : null)
        .fold(mapHome ? 6.0 : 4.0, (sum, value) => sum + value) > width;

String publicAccuracyExplanation(ResearchAccuracy value) => switch(value) {
  ResearchAccuracy.strict => 'Только проверенные сохранённые сведения.',
  ResearchAccuracy.balanced => 'Проверенные сведения и допустимые сохранённые факты с явным статусом.',
  ResearchAccuracy.expanded => 'Все допустимые сохранённые сведения о точном здании, с пометками ИИ и разночтениями.',
};

String cityAccuracyExplanation(ResearchAccuracy value) => switch(value) {
  ResearchAccuracy.strict => 'Видны только независимо проверенные сведения.',
  ResearchAccuracy.balanced => 'Проверенные сведения и допустимые результаты поиска с явным статусом.',
  ResearchAccuracy.expanded => 'Все допустимые находки о точном здании, с пометками ИИ и разночтениями.',
};

/// The same rules in a line of the list of all modes.
String cityAccuracyMeaning(ResearchAccuracy value) => switch(value) {
  ResearchAccuracy.strict => 'только независимо проверенное.',
  ResearchAccuracy.balanced => 'ещё и находки поиска с пометкой.',
  ResearchAccuracy.expanded => 'все находки о точном здании, с пометками ИИ и разночтениями.',
};

/// One CityCubit preference, shared with Settings. No research is invoked by
/// choosing a mode. The owner shell owns city choice and dismissal.
class CitySheetContent extends StatefulWidget {
  const CitySheetContent({super.key, this.mapHome=false, required this.controller, required this.layout,
    required this.cities, required this.cubit, required this.scroll, required this.onChoose});
  final SteriaSheetController controller;
  final bool mapHome;
  final SteriaSheetLayout layout;
  final List<City> cities;
  final CityCubit cubit;
  final ScrollController scroll;
  final ValueChanged<City> onChoose;

  @override
  State<CitySheetContent> createState() => _CitySheetContentState();
}

class _CitySheetContentState extends State<CitySheetContent> {
  // Between the short and the middle position the two contents replace each
  // other under the finger. Each of them is built only while it is visible.
  late bool _short, _long, _details;
  // On its way up from the bottom edge the sheet already shows the list, the
  // short row does not flash by.
  bool _opened = false;
  late final _shortOpacity = _follow((extent) => 1 - _opening(extent) / .35);
  late final _longOpacity = _follow((extent) => _opened ? (_opening(extent) - .2) / .4 : 1);
  late final _fullness = _follow((extent) => widget.layout.fullProgress(extent));

  // Opacity is read from the real height, so it also follows a finger.
  Animation<double> _follow(double Function(double extent) value) => Animation.fromValueListenable(
    widget.controller.height, transformer: (extent) => value(extent).clamp(0.0, 1.0).toDouble());

  double _opening(double extent) => 1 - widget.layout.tabVisibility(extent);

  @override
  void initState() {
    super.initState();
    _measure();
    widget.controller.height.addListener(_moved);
  }

  @override
  void didUpdateWidget(CitySheetContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    _measure();
  }

  @override
  void dispose() {
    widget.controller.height.removeListener(_moved);
    super.dispose();
  }

  void _measure() {
    final detent = widget.layout.resolve(widget.controller.detent);
    final extent = widget.controller.height.value;
    final opening = _opening(extent);
    if (opening >= 1 || detent == SteriaSheetDetent.compact) _opened = true;
    _short = _opened && opening < .35;
    _long = detent == SteriaSheetDetent.medium || detent == SteriaSheetDetent.full || opening > .2;
    _details = detent == SteriaSheetDetent.full || widget.layout.fullProgress(extent) > 0;
  }

  void _moved() {
    final before = (_short, _long, _details);
    _measure();
    if (before != (_short, _long, _details) && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.layout.resolve(widget.controller.detent) == SteriaSheetDetent.compact;
    Widget layer(Widget child, Animation<double> opacity, bool active) => Positioned.fill(
      child: IgnorePointer(ignoring: !active, child: ExcludeSemantics(excluding: !active,
        child: ExcludeFocus(excluding: !active, child: FadeTransition(opacity: opacity, child: child)))));
    return Stack(
      key: const ValueKey('city-picker-sheet'),
      children: [
        if (_long) layer(_list(context), _longOpacity, !compact),
        if (_short) layer(Align(alignment: Alignment.topCenter, child: Padding(
          // Below the whole 44pt grip.
          padding: const EdgeInsets.only(top: 44 - citySheetBodyTop), child: _capsules(context))), _shortOpacity, compact),
      ],
    );
  }

  Widget _capsules(BuildContext context) {
    final cities = widget.cities;
    final current = widget.cubit.state.id;
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final palette = theme.colorScheme;
    final label = glass?.label ?? palette.onSurface;
    final selected = glass?.accent ?? palette.primary;
    final selectedLabel = glass == null ? palette.onPrimary :
      theme.brightness == Brightness.dark ? Colors.black : Colors.white;
    final fill = glass?.fill ?? palette.surfaceContainerHighest;
    return SingleChildScrollView(
      key: const ValueKey('city-compact-row'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      child: Row(children: [
        for (final (index, city) in [
          ...cities.where((city) => city.id == current),
          ...cities.where((city) => city.id != current),
        ].indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          Semantics(selected: city.id == current, child: SteriaPressable(
            key: ValueKey('city-compact-${city.id}'),
            label: city.name,
            onTap: () => widget.onChoose(city),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              decoration: ShapeDecoration(shape: const StadiumBorder(),
                color: city.id == current ? selected : fill),
              child: ExcludeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (city.id == current) Padding(padding: const EdgeInsets.only(right: 5),
                  child: Icon(Icons.check, size: 17, color: selectedLabel)),
                Text(city.name, style: TextStyle(fontSize: 15, letterSpacing: 0,
                  color: city.id == current ? selectedLabel : label)),
              ])),
            ),
          )),
        ],
      ]),
    );
  }

  Widget _list(BuildContext context) {
    final cubit = widget.cubit;
    final cities = widget.cities;
    final current = cubit.state.id;
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final palette = theme.colorScheme;
    final label = glass?.label ?? palette.onSurface;
    // Secondary text still has to reach 4.5:1 on glass over a busy map.
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: label.withValues(alpha: .72), fontSize: 13, letterSpacing: 0);
    final selected = glass?.accent ?? palette.primary;
    final fill = glass?.fill ?? palette.surfaceContainerHighest;
    final separator = glass?.separator ?? palette.outlineVariant;
    final card = glass?.glass ?? palette.surfaceContainerLow;
    const detectLabel = 'Определить мой город';
    final detectCity = widget.mapHome ? MapGeoScope.maybeOf(context)?.detectCity : null;
    final hasAccuracy = cubit.publicScope || cubit.cities.any((city) => city.buildingResearchEnabled == true);
    // Map home uses the same solid card for detection and manual choice.
    // In the tabbed picker the tint follows the sheet's position.
    Widget block(Widget child, {Key? key, double radius = 20}) => widget.mapHome
        ? Material(key: key, color: card, borderRadius: BorderRadius.circular(radius),
            clipBehavior: Clip.antiAlias, child: child)
        : AnimatedBuilder(
      key: key, animation: _fullness, child: child,
      builder: (context, child) => Material(
        // Not Color.lerp: halfway from faint black to solid white is grey.
        color: Color.alphaBlend(card.withValues(alpha: card.a * _fullness.value),
          fill.withValues(alpha: fill.a * (1 - _fullness.value))),
        borderRadius: BorderRadius.circular(radius), clipBehavior: Clip.antiAlias, child: child),
    );
    return ListView(
      key: const ValueKey('city-picker-list'),
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + (_details ? MediaQuery.paddingOf(context).bottom : 0)),
      children: [
        Semantics(header: true, child: Text('Город', textAlign: TextAlign.center,
          style: TextStyle(fontWeight: widget.mapHome ? FontWeight.w600 : FontWeight.w700,
            fontSize: 17, height: widget.mapHome ? 22/17 : null, letterSpacing: 0))),
        if (hasAccuracy && !widget.mapHome) ...[
          const SizedBox(height: 8),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(cubit.publicScope ? 'Точность сведений из базы' : 'Точность поиска сведений',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: 0))),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, c) {
            // Judged by the narrower middle position in both, so that the
            // control does not change its form while the sheet is pulled up.
            final middle = math.min(640.0, MediaQuery.sizeOf(context).width) - 48;
            if (cityAccuracyNeedsRows(context, math.min(middle, c.maxWidth))) {
              return block(radius: 22, Column(children: [
                  for (final mode in ResearchAccuracy.values) ...[
                    if (mode != ResearchAccuracy.values.first) Divider(height: 1, thickness: 1, color: separator),
                    ListTile(
                      key: ValueKey('city-accuracy-${mode.name}'),
                      title: Text(mode.title, style: const TextStyle(letterSpacing: 0)), minTileHeight: 48,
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
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(cubit.publicScope ? publicAccuracyExplanation(cubit.accuracy) : cityAccuracyExplanation(cubit.accuracy), style: quiet)),
        ],
        if (detectCity != null) ...[
          const SizedBox(height: 14),
          block(SteriaPressable(
            key: const ValueKey('city-detect'),
            label: detectLabel,
            onTap: detectCity,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
                child: Row(children: [
                  Icon(CupertinoIcons.location_fill, size: 23, color: selected),
                  const SizedBox(width: 10),
                  Expanded(child: Text(detectLabel, style: TextStyle(
                    color: selected, fontSize: 16, height: 22 / 16,
                    fontWeight: FontWeight.w500, letterSpacing: 0,
                  ))),
                ]),
              ),
            ),
          )),
          const SizedBox(height: 16),
        ] else
          const SizedBox(height: 10),
        block(key: const ValueKey('city-list-card'),
          Column(children: [
            for (final (index, city) in cities.indexed) ...[
              if (index > 0) Divider(height: 1, thickness: 1, color: separator,
                indent: widget.mapHome ? 16 : null, endIndent: widget.mapHome ? 16 : null),
              ListTile(
                key: ValueKey('city-row-${city.id}'), minTileHeight: 48,
                contentPadding: const EdgeInsets.symmetric(horizontal: 15),
                leading: widget.mapHome ? CityLocationIcon(city.id, size: 32) : null,
                minLeadingWidth: widget.mapHome ? 32 : null,
                horizontalTitleGap: widget.mapHome ? 10 : null,
                title: Text(city.name, style: TextStyle(letterSpacing: 0,
                  fontSize:widget.mapHome ? 17 : null, height:widget.mapHome ? 22/17 : null)), selected: city.id == current,
                visualDensity: VisualDensity.standard,
                textColor: label, selectedColor: label,
                trailing: city.id == current ? Icon(Icons.check, color: selected, size: 20) : null,
                onTap: () => widget.onChoose(city),
              ),
            ],
          ]),
        ),
        if (widget.mapHome && hasAccuracy) _MapHomeAccuracy(cubit: cubit),
        if (_details) FadeTransition(opacity: _fullness, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasAccuracy) ...[
              const SizedBox(height: 10),
              Material(key: const ValueKey('city-accuracy-explanation-card'), color: card,
                borderRadius: BorderRadius.circular(20), clipBehavior: Clip.antiAlias,
                child: Padding(padding: const EdgeInsets.all(15), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Что значит точность', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0)),
                    for (final mode in ResearchAccuracy.values)
                      Padding(padding: const EdgeInsets.only(top: 4),
                        child: Text('${mode.title}: ${cubit.publicScope ? publicAccuracyExplanation(mode) : cityAccuracyMeaning(mode)}', style: quiet)),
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
        )),
      ],
    );
  }
}

/// Keep both the segment widths and the explanation slot independent of the
/// selection. Screen readers only see the active IndexedStack child.
class _MapHomeAccuracy extends StatelessWidget {
  const _MapHomeAccuracy({required this.cubit});

  final CityCubit cubit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = cubit.accuracy;
    final modes = ResearchAccuracy.values;
    final explanation = cubit.publicScope ? publicAccuracyExplanation : cityAccuracyExplanation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Semantics(header: true, child: Text(
            cubit.publicScope ? 'Точность сведений из базы' : 'Точность поиска сведений',
            style: TextStyle(color: scheme.onSurface, fontSize: 15, height: 20/15,
              fontWeight: FontWeight.w600, letterSpacing: 0),
          )),
        ),
        const SizedBox(height: 7),
        LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth - 6;
          final style = _accuracyStyle(context, width);
          final widths = cityAccuracyWidths(context, homeWidth: width);
          final total = widths.reduce((a,b) => a+b);
          final track = scheme.surfaceContainerHighest;
          if (total > width) {
            return Material(
              color: track, borderRadius: BorderRadius.circular(20), clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final mode in modes)
                  ListTile(
                    key: ValueKey('city-accuracy-${mode.name}'),
                    selected: current == mode,
                    title: Text(mode.title, style: const TextStyle(fontSize: 17)),
                    trailing: current == mode ? const Icon(CupertinoIcons.check_mark) : null,
                    onTap: () => cubit.setResearchAccuracy(mode),
                  ),
              ]),
            );
          }
          final start = widths.take(current.index).fold(0.0, (a,b) => a+b);
          return Container(
            key: const ValueKey('city-accuracy-segments'),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(25)),
            child: Stack(children: [
              AnimatedPositionedDirectional(
                duration: SteriaMotion.movement(context),
                curve: SteriaMotion.curve,
                start: width * start / total,
                width: width * widths[current.index] / total,
                top: 0, bottom: 0,
                child: DecoratedBox(
                  key: const ValueKey('map-home-accuracy-thumb'),
                  decoration: BoxDecoration(
                    color: scheme.surface, borderRadius: BorderRadius.circular(22),
                    boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0,1))],
                  ),
                ),
              ),
              Row(children: [
                for (final mode in modes)
                  Expanded(flex: widths[mode.index].round(),
                    child: SteriaPressable(
                      key: ValueKey('city-segment-${mode.name}'),
                      label: mode.title, semanticSelected: current == mode, scale: 1,
                      onTap: () => cubit.setResearchAccuracy(mode),
                      child: ExcludeSemantics(child: Center(child: Text(
                        mode.title,
                        style: style.copyWith(fontWeight: current == mode ? FontWeight.w600 : FontWeight.w400),
                      ))),
                    ),
                  ),
              ]),
            ]),
          );
        }),
        const SizedBox(height: 7),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Semantics(liveRegion: true, child: IndexedStack(
            index: current.index, alignment: AlignmentDirectional.topStart,
            children: [
              for (final mode in modes)
                Text(explanation(mode), key: ValueKey('map-home-explanation-${mode.name}'),
                  style: TextStyle(fontSize: 13, height: 18/13, letterSpacing: 0, color: scheme.onSurfaceVariant)),
            ],
          )),
        ),
      ],
    );
  }
}
