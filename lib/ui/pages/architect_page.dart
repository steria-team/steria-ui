import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';

/// All buildings of one architect.
class ArchitectPage extends StatelessWidget {
  const ArchitectPage({super.key, required this.architect});

  final String architect;

  static Future<void> open(BuildContext context, String architect) =>
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ArchitectPage(architect: architect)),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(title: Text(architect)),
        body: ArchitectWorksLoader(
          architect: architect,
          builder: (context, snapshot, retry) {
            if (snapshot.connectionState != ConnectionState.done) {
              return Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: TextButton(
                  onPressed: retry,
                  child: Text('Не удалось загрузить работы. Повторить'),
                ),
              );
            }
            final works = snapshot.data!;
            return ListView.builder(
              padding: EdgeInsets.symmetric(vertical: 12),
              itemCount: works.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text(
                      works.isEmpty
                          ? 'Других работ в базе пока нет'
                          : 'Зданий в базе: ${works.length}',
                      style: TextStyle(color: Colors.black54, fontSize: 14),
                    ),
                  );
                }
                return _WorkTile(house: works[i - 1]);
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
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => HousePage(houseData: house)),
        ),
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
                      style: TextStyle(color: Colors.black, fontSize: 16),
                    ),
                    SizedBox(height: 2),
                    Text(
                      workSubtitle(house),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.black54, fontSize: 14),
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
