import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';

/// The purpose and its search as the card puts them together.
Widget purposeView(HouseData house) => HousePurposeLoader(
  house: house,
  builder: (context, purpose, controls) => SingleChildScrollView(
    child: Column(
      children: [
        for (final fact in buildingCardFacts(house, purpose))
          if (fact.field.endsWith('purpose'))
            ClassicHouseDetailRow(
              title: fact.title,
              value: fact.value.isEmpty ? 'Пока неизвестно' : fact.value,
              accuracy: fact.accuracy,
              content: CardFactText(
                fact: fact,
                style: const TextStyle(),
                noteStyle: const TextStyle(),
                accent: Colors.black,
              ),
            ),
        ?controls,
      ],
    ),
  ),
);
