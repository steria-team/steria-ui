import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/discovery_metadata.dart';

class HouseCard extends StatelessWidget {
  const HouseCard({
    Key? key,
    required this.houseData,
    required this.photo,
    this.shape,
  }) : super(key: key);

  final HouseData houseData;
  final HousePhoto? photo;
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SizedBox(
              width: double.infinity,
              child: Card(
                clipBehavior: Clip.antiAlias,
                shape: shape,
                child: InkWell(
                  onTap: () async {
                    final cities = houseData.cityId != 'spb'
                        ? context.read<CityCubit>()
                        : null;
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => HousePage(houseData: houseData, allowEntry: true),
                      ),
                    );
                    cities?.notifyFeedChanged();
                  },
                  splashColor: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.12),
                  highlightColor: Colors.transparent,
                  child: HouseCardItem(houseData: houseData, photo: photo),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HouseCardItem extends StatelessWidget {
  const HouseCardItem({Key? key, required this.houseData, required this.photo})
    : super(key: key);

  final HouseData houseData;
  final HousePhoto? photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final year = discoveryYear(houseData);
    final status = discoveryEvidence(context, houseData);
    final metadata = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          houseData.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.w700,
            fontSize: 19,
          ),
        ),
        if (houseData.address.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            houseData.address,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (year.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            year,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (photo == null) ...[
          const SizedBox(height: 6),
          Text(
            'Фото пока нет',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (status != null) ...[const SizedBox(height: 5), status],
      ],
    );
    if (photo == null) {
      // A missing photo does not require a large illustrated placeholder.
      // Keep the exact same text-first row in every city.
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.location_city,
                color: theme.colorScheme.primary,
                size: 30,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: metadata),
            const SizedBox(width: 8),
            ExcludeSemantics(
              child: Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            key: const ValueKey('classic-discovery-photo'),
            height: discoveryPhotoHeight(constraints.maxWidth),
            child: HouseImage(photo: photo),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: metadata),
                const SizedBox(width: 8),
                ExcludeSemantics(
                  child: Icon(
                    Icons.chevron_right,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({Key? key, this.title}) : super(key: key);

  final String? title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(title ?? '', style: TextStyle(color: Colors.black)),
      ),
    );
  }
}
