
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class HouseData {
  const HouseData({
      @required this.name,
      @required this.assetPath,
      @required this.distance,
      @required this.address})
      : assert(name != null),
        assert(assetPath != null),
        assert(distance != null),
        assert(address != null);

  final String name;
  final String assetPath;
  final String distance;
  final String address;
}

List<HouseData> getHouse(BuildContext context) => [
  HouseData(
    name: 'ГУМ',
    assetPath: 'lib/data/house_photo_empty.png',
    distance: '300 метров',
    address: 'Красная площадь, дом 3'
  )
];

class HouseCard extends StatelessWidget {

  const HouseCard(
      {Key key, @required this.houseData, this.shape})
      : assert(houseData != null),
        super(key: key);

  // This height will allow for all the Card's content to fit comfortably within the card.
  static const height = 298.0;
  final HouseData houseData;
  final ShapeBorder shape;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            SectionTitle(title: 'Test'),
            SizedBox(
              height: height,
              child: Card(
                // This ensures that the Card's children (including the ink splash) are clipped correctly.
                clipBehavior: Clip.antiAlias,
                shape: shape,
                child: InkWell(
                  onTap: () {
                    print('Card was tapped');
                  },
                  // Generally, material cards use onSurface with 12% opacity for the pressed state.
                  splashColor:
                  Theme.of(context).colorScheme.onSurface.withOpacity(0.12),
                  // Generally, material cards do not have a highlight overlay.
                  highlightColor: Colors.transparent,
                  child: HouseCardItem(houseData: houseData),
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

  const HouseCardItem({
    Key key, @required this.houseData,
  }) : assert(houseData != null),
       super(key: key);

  final HouseData houseData;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.headline5.copyWith(
      color: Colors.white,
      // backgroundColor: Colors.black38,
    );
    final descriptionStyle = theme.textTheme.subtitle1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 184,
          child: Stack(
            children: [
              Positioned.fill(
                child: Ink.image(
                  image: AssetImage(
                    houseData.assetPath
                  ),
                  fit: BoxFit.cover,
                  child: Container(),
                )
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.black38,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Text(
                      houseData.name,
                      style: titleStyle,
                    )
                  ),
                )
              )
            ]
          )),
      Row(
        children: [
          SizedBox(
            height: 70,
          ),
          Icon(
            Icons.location_pin,
            size: 50,
          ),
          Positioned(
            bottom: 10,
            left: 10,
            right: 10,
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  child: Text(
                    houseData.distance,
                    style: theme.textTheme.headline5.copyWith(
                      color: Colors.black,
                      fontSize: 20,
                      // backgroundColor: Colors.black38,
                    ),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.contain,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    houseData.address,
                    style: theme.textTheme.headline5.copyWith(
                      color: Colors.black,
                      fontSize: 30,
                      // backgroundColor: Colors.black38,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      )
    ]);
  }
}



class SectionTitle extends StatelessWidget {
  const SectionTitle({
    Key key,
    this.title,
  }) : super(key: key);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(title, style: TextStyle(color: Colors.black)),
      ),
    );
  }
}
