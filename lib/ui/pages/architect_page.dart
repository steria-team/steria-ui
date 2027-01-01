import 'package:steriaf/bloc/city/city.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/architect_biography.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';

/// All buildings of one architect.
class ArchitectPage extends StatelessWidget {
  const ArchitectPage({
    super.key,
    required this.architect,
    this.house,
    this.city = 'spb',
  });

  final String architect;
  final String city;

  /// Address of the building that the page was opened from.
  final String? house;

  static Future<void> open(
    BuildContext context,
    String architect, {
    String? house,
    String city = 'spb',
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          ArchitectPage(architect: architect, house: house, city: city),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    appBar: AppBar(title: Text(architect)),
    body: ArchitectWorksLoader(
      architect: architect,
      city: city,
      builder: (context, snapshot, retry) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final works = snapshot.data ?? const <HouseData>[];
        return ListView.builder(
          padding: EdgeInsets.symmetric(vertical: 12),
          itemCount: works.length + 2,
          itemBuilder: (context, i) => switch (i) {
            0 when city != 'spb' => const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Text(sourceArchitectWarning),
            ),
            0 => ArchitectBiography(
              architect: architect,
              house: house,
              color: Theme.of(context).colorScheme.onSurface,
              secondary: Theme.of(context).colorScheme.onSurfaceVariant,
              accent: Theme.of(context).colorScheme.onSurface,
              frame: (child) => Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: SizedBox(width: double.infinity, child: child),
              ),
            ),
            1 when loading => Padding(
              padding: const EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
            1 when snapshot.hasError => TextButton(
              onPressed: retry,
              child: Text('Не удалось загрузить работы. Повторить'),
            ),
            1 => Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                works.isEmpty
                    ? city == 'spb'
                          ? 'Других работ в базе пока нет'
                          : 'Совпадений в источниках пока нет'
                    : city == 'spb'
                    ? 'Зданий в базе: ${works.length}'
                    : 'Зданий с таким указанием: ${works.length}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
            ),
            _ => _WorkTile(house: works[i - 2]),
          },
        );
      },
    ),
  );
}

class _WorkTile extends StatelessWidget {
  const _WorkTile({required this.house});

  final HouseData house;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => HousePage(houseData: house, allowEntry: true))),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          HouseThumbnail(photo: house.photo),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  workTitle(house),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  workSubtitle(house,accuracy:context.watch<CityCubit?>()?.accuracy),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right),
        ],
      ),
    ),
  );
}
