import 'package:flutter/foundation.dart';
import 'city_features.dart';

/// A category is only the canonical presence flag, never reliability.
enum MapInfoCategory {
  withInfo, outlines, unknown;

  static MapInfoCategory fromFlag(bool? value) => switch (value) {
    true => withInfo, false => outlines, null => unknown,
  };
  bool? get flag => switch (this) {
    withInfo => true, outlines => false, unknown => null,
  };
  String get label => switch (this) {
    withInfo => 'Со сведениями', outlines => 'Без сведений', unknown => 'Неизвестно',
  };
  String get explanation => switch (this) {
    withInfo => 'Известен год, стиль, архитектор или назначение',
    outlines => 'Пока только контур, имя или адрес',
    unknown => 'Данных о наличии сведений нет',
  };
}

@immutable
class MapFilterSelection {
  const MapFilterSelection.empty() : categories = const {};
  MapFilterSelection(Iterable<MapInfoCategory> values) : categories = Set.unmodifiable(values);
  final Set<MapInfoCategory> categories;
  bool get isEmpty => categories.isEmpty;
  bool includes(CityFeature feature) => isEmpty || categories.contains(MapInfoCategory.fromFlag(feature.hasMeaningfulInfo));
  MapFilterSelection toggle(MapInfoCategory category) => MapFilterSelection(
    categories.contains(category) ? categories.where((item) => item != category) : [...categories, category],
  );
  MapFilterSelection withoutUnknown() => categories.contains(MapInfoCategory.unknown)
      ? toggle(MapInfoCategory.unknown) : this;
  // Old single-choice values all/withInfo/outlines are a subset of the
  // stable token format. Invalid preference tokens fail closed to all.
  factory MapFilterSelection.fromStorage(String value) {
    if (value == 'all' || value.isEmpty) return const MapFilterSelection.empty();
    final items=value.split(',').map((token)=>MapInfoCategory.values.asNameMap()[token]).toList();
    if(items.any((item)=>item==null))return const MapFilterSelection.empty();
    return MapFilterSelection(items.whereType<MapInfoCategory>());
  }
  String get storage => isEmpty ? 'all' : MapInfoCategory.values.where(categories.contains).map((item)=>item.name).join(',');
  @override bool operator ==(Object other) => other is MapFilterSelection && setEquals(categories, other.categories);
  @override int get hashCode => Object.hashAllUnordered(categories);
}

@immutable
class MapFilterCounts {
  const MapFilterCounts({required this.withInfo,required this.outlines,required this.unknown});
  factory MapFilterCounts.of(Iterable<CityFeature> features) {
    var withInfo=0,outlines=0,unknown=0;
    for(final feature in features) {
      switch(MapInfoCategory.fromFlag(feature.hasMeaningfulInfo)) {
        case MapInfoCategory.withInfo: withInfo++;
        case MapInfoCategory.outlines: outlines++;
        case MapInfoCategory.unknown: unknown++;
      }
    }
    return MapFilterCounts(withInfo:withInfo,outlines:outlines,unknown:unknown);
  }
  final int withInfo,outlines,unknown;
  @override bool operator==(Object other)=>other is MapFilterCounts&&withInfo==other.withInfo&&outlines==other.outlines&&unknown==other.unknown;
  @override int get hashCode=>Object.hash(withInfo,outlines,unknown);
  int get total => withInfo+outlines+unknown;
  List<MapInfoCategory> get available => [
    MapInfoCategory.withInfo,MapInfoCategory.outlines,if(unknown>0)MapInfoCategory.unknown,
  ];
  int count(MapInfoCategory category)=>switch(category) {
    MapInfoCategory.withInfo=>withInfo,MapInfoCategory.outlines=>outlines,MapInfoCategory.unknown=>unknown,
  };
  int visible(MapFilterSelection selection) => selection.isEmpty ? total : selection.categories.fold(0,(sum,item)=>sum+count(item));
}
