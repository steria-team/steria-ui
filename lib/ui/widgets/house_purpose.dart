import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'research_desk.dart';

/// What a building is used for and what it was built for. When that is unknown
/// and a visitor has signed in, an AI searches the web, and the backend keeps
/// the answer for everyone. Takes no place when there is nothing to say.
class HousePurposeView extends StatefulWidget {
  const HousePurposeView({
    super.key,
    required this.house,
    required this.style,
    required this.noteStyle,
    required this.accent,
    required this.row,
    this.canonicalRow,
  });

  final HouseData house;
  final TextStyle style;
  final TextStyle noteStyle;

  /// Colour of the links to the sources.
  final Color accent;

  /// Puts the text into a row of the page.
  final Widget Function(Widget content) row;
  final Widget Function(String field, Widget content, BuildingFact accuracy)?
  canonicalRow;

  @override
  State<HousePurposeView> createState() => _HousePurposeViewState();
}

class _HousePurposeViewState extends State<HousePurposeView> {
  static const _pause = Duration(seconds: 3);
  static const _attempts = 60;

  HousePurpose? _fetchedPurpose;
  Timer? _timer;
  int _asked = 0;
  bool _searching = false;

  /// The AI would search if the visitor signed in.
  bool _signIn = false;

  @override
  void initState() {
    super.initState();
    if (widget.house.purposeUrl case final path?) _ask(path);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ask(String path) async {
    _asked++;
    final repository = HouseRepository();
    final session = context.read<AccountCubit>().state.session;
    PurposeStatus status;
    HousePurpose? found;
    try {
      (status, found) = await repository.purpose(path);
      if (_asked == 1 &&
          status == PurposeStatus.absent &&
          session != null &&
          mounted) {
        (status, found) = await repository.purpose(path, session: session);
      }
    } catch (_) {
      // The phone may have lost the network for a moment while waiting.
      status = _searching ? PurposeStatus.searching : PurposeStatus.unavailable;
    }
    if (!mounted) return;
    setState(() {
      _fetchedPurpose = found ?? _fetchedPurpose;
      _searching = status == PurposeStatus.searching && _asked < _attempts;
      _signIn = status == PurposeStatus.absent && session == null;
      if (_searching) _timer = Timer(_pause, () => _ask(path));
    });
  }

  @override
  Widget build(BuildContext context) {
    final purpose = _fetchedPurpose ?? widget.house.purpose;
    final now = purpose?.now ?? '';
    final was = purpose?.was ?? '';
    final sources = purpose?.sources ?? const <Uri>[];
    final canSignIn = context.select(
      (AccountCubit account) => account.state.providers.isNotEmpty,
    );
    if (widget.canonicalRow case final canonicalRow?) {
      if (widget.house.hasCanonicalFacts ||
          _purpose?.hasCanonicalFacts == true) {
        BuildingFact evidence(String field, String value) {
          final fact =
              _purpose?.accuracy(field) ?? widget.house.accuracy(field);
          if (fact != null && (value.isEmpty || fact.value == value))
            return fact;
          // Compatibility with an older purpose-only endpoint. Never infer
          // verified status from its value. AI is explicitly marked by it.
          return BuildingFact(
            value: value.isEmpty ? null : value,
            confidence: _purpose?.ai == true && value.isNotEmpty
                ? BuildingFactConfidence.aiFound
                : BuildingFactConfidence.unknown,
            sources: [
              for (final source in sources)
                BuildingFactSource(
                  url: source,
                  confidence: _purpose?.ai == true
                      ? BuildingFactConfidence.aiFound
                      : BuildingFactConfidence.unknown,
                ),
            ],
          );
        }

        Widget text(String value) => Text(
          value.isEmpty ? 'Пока неизвестно' : value,
          style: widget.style,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            canonicalRow('purpose', text(now), evidence('purpose', now)),
            canonicalRow(
              'original_purpose',
              text(was),
              evidence('original_purpose', was),
            ),
            if (_searching)
              const ResearchDesk(stage: '', label: 'Ищу назначение здания')
            else if (_signIn && canSignIn)
              Text(
                'Войдите, и ИИ поищет нынешнее назначение',
                style: widget.noteStyle,
              ),
          ],
        );
      }
    }
    final notes = [
      if (now.isNotEmpty && was.isNotEmpty) 'Изначально: ${_inside(was)}',
      if (now.isEmpty && was.isNotEmpty) 'Это первоначальное назначение',
      if (_searching)
        'ИИ ищет в интернете…'
      else if (_signIn && canSignIn)
        'Войдите, и ИИ поищет нынешнее назначение',
    ];
    final title = [
      now,
      was,
      if (notes.isNotEmpty) 'Пока неизвестно',
    ].firstWhere((text) => text.isNotEmpty, orElse: () => '');
    if (title.isEmpty) return const SizedBox.shrink();
    return widget.row(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: widget.style),
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(note, style: widget.noteStyle),
            ),
          if (purpose?.ai ?? false)
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Собрано ИИ', style: widget.noteStyle),
                for (final page in sources)
                  Semantics(
                    link: true,
                    child: InkWell(
                      onTap: () => launchUrl(page),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          page.host.replaceFirst('www.', ''),
                          style: widget.noteStyle.copyWith(
                            color: widget.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// For the middle of a sentence.
  static String _inside(String text) =>
      text.substring(0, 1).toLowerCase() + text.substring(1);
}
