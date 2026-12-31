import 'package:flutter/material.dart';

import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/my_drawings.dart';

/// The drawings that the visitor has asked for, with their progress.
class MyDrawingsPage extends StatelessWidget {
  const MyDrawingsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const MyDrawingsPage()));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    appBar: AppBar(title: const Text(myDrawingsTitle)),
    body: MyDrawingsLoader(
      builder: (context, drawings, note, retry) {
        if (drawings == null) {
          return Center(
            child: note == null
                ? const CircularProgressIndicator()
                : TextButton(
                    onPressed: retry,
                    child: Text(note, textAlign: TextAlign.center),
                  ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 12),
          itemCount: drawings.length + 1,
          itemBuilder: (context, i) => i == 0
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(
                    myDrawingsNote(drawings),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 14,
                    ),
                  ),
                )
              : InkWell(
                  onTap: () async {
                    final house = drawings[i - 1].house;
                    if (!await selectDrawingCity(context, house)) {
                      if (context.mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Этот город сейчас недоступен.'),
                          ),
                        );
                      return;
                    }
                    if (!context.mounted) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => HousePage(
                          houseData: house,
                          drawingFirst: true,
                          approximateFirst: drawings[i - 1].approximate,
                        ),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: MyDrawingRow(
                      drawing: drawings[i - 1],
                      color: Theme.of(context).colorScheme.onSurface,
                      secondaryColor: Theme.of(context).colorScheme.onSurfaceVariant,
                      accent: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
        );
      },
    ),
  );
}
