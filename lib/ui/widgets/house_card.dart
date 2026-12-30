import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

class HouseCard extends StatelessWidget {
  const HouseCard({
    Key? key,
    required this.houseData,
    required this.photo,
    this.shape,
  }) : super(key: key);

  static const height = 298.0;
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
        child: Column(
          children: [
            SizedBox(
              height:
                  MediaQuery.sizeOf(context).width <= 390 ||
                      houseData.hasAiFound ||
                      houseData.metropolis
                  ? null
                  : height,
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
                        builder: (_) => HousePage(houseData: houseData),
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
          ],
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
    if (houseData.metropolis && photo == null) {
      return ListTile(
        leading: Icon(Icons.location_city, color: theme.colorScheme.primary),
        trailing: const Icon(Icons.chevron_right),
        title: Text(
          houseData.name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (houseData.address.isNotEmpty) Text(houseData.address),
              if (houseData.year?.isNotEmpty == true) Text(houseData.year!),
              const SourceReportedBadge(),
            ],
          ),
        ),
      );
    }
    final titleStyle = theme.textTheme.titleLarge?.copyWith(
      color: Colors.white,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 184,
          child: Stack(
            children: [
              Positioned.fill(child: HouseImage(photo: photo)),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: 40,
                  decoration: BoxDecoration(color: Colors.black38),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Text(houseData.name, style: titleStyle),
                  ),
                ),
              ),
            ],
          ),
        ),
        ListTile(
          leading: Icon(Icons.location_pin, size: 60),
          title: Text(
            houseData.year ?? '',
            style: theme.textTheme.titleLarge?.copyWith(
              color: Colors.black,
              fontSize: 20,
            ),
          ),
          subtitle: Text(
            houseData.address,
            style: theme.textTheme.titleLarge?.copyWith(
              color: Colors.black,
              fontSize: 20,
            ),
          ),
        ),
        if (houseData.hasAiFound)
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: AiFoundBadge(),
          ),
      ],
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
