import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

/// Read-only examples of named features whose OpenStreetMap identities
/// were verified in production. Not recommendations or historical claims.
class SamuiExamples extends StatelessWidget {
  const SamuiExamples({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Примеры объектов на карте',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          const Text(
            'Ищите по названию (часто на английском). Не у всех зданий есть сведения.',
          ),
          const SizedBox(height: 10),
          for (final (id, name, address) in const [
            ('samui-osm-way-1144600396', 'Bonny hotel', 'Ламай'),
            (
              'samui-osm-way-1270650498',
              'J&Ariya Hotel',
              '26/2, Bang Rak Beach',
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: colors == null
                  ? OutlinedButton(
                      key: ValueKey('samui-example-$id'),
                      onPressed: () => context.read<HouseBloc>().add(
                        OpenFeatureEvent(
                          city: 'samui',
                          id: id,
                          name: name,
                          address: '',
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.place_outlined),
                          const SizedBox(width: 8),
                          Expanded(child: Text('$name · $address')),
                        ],
                      ),
                    )
                  : Pressable(
                      key: ValueKey('samui-example-$id'),
                      onTap: () => context.read<HouseBloc>().add(
                        OpenFeatureEvent(
                          city: 'samui',
                          id: id,
                          name: name,
                          address: '',
                        ),
                      ),
                      child: GlassSurface(
                        radius: 20,
                        blur: false,
                        padding: const EdgeInsets.all(14),
                        minTint: .6,
                        child: Row(
                          children: [
                            Icon(
                              CupertinoIcons.map_pin_ellipse,
                              color: colors.accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: TextStyle(
                                      color: colors.label,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    address,
                                    style: TextStyle(
                                      color: colors.secondaryLabel,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              CupertinoIcons.chevron_forward,
                              color: colors.secondaryLabel,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}
