import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

/// A real row of the classic building details, reusable with local data.
class ClassicHouseDetailRow extends StatelessWidget {
  const ClassicHouseDetailRow({
    super.key,
    required this.title,
    this.value,
    this.content,
    this.provenance,
  });

  final String title;
  final String? value;
  final Widget? content;
  final ResearchFact? provenance;

  @override
  Widget build(BuildContext context) {
    final text = value;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? Colors.white70 : Colors.black54;
    final foreground = dark ? Colors.white : Colors.black;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(title, style: TextStyle(color: label, fontSize: 14)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ResearchProvenance.wrap(
              provenance,
              content ??
                  Text(text, style: TextStyle(color: foreground, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}
