import 'package:flutter/material.dart';

/// Background metadata only. Actions, progress, failure warnings and field
/// evidence stay in the ordinary card, independently of this disclosure.
class BuildingDataDisclosure extends StatelessWidget {
  const BuildingDataDisclosure({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => children.isEmpty
      ? const SizedBox.shrink()
      : ExpansionTile(
          key: const ValueKey('building-data-disclosure'),
          title: const Text('Об источниках и данных'),
          expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
              ? AnimationStyle.noAnimation
              : null,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        );
}
