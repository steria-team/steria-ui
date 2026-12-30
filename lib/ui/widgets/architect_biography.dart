import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/biography.dart';

/// A short biography of [architect] by an AI. The backend writes it when
/// somebody opens the page for the first time, and keeps it for everyone.
/// Takes no place when there is nothing to tell.
class ArchitectBiography extends StatefulWidget {
  const ArchitectBiography({
    super.key,
    required this.architect,
    required this.house,
    required this.frame,
    required this.color,
    required this.secondary,
    required this.accent,
  });

  final String architect;

  /// Address of the building to open again after a sign-in.
  final String? house;

  /// Draws the pane of the design around the content.
  final Widget Function(Widget child) frame;
  final Color color;
  final Color secondary;
  final Color accent;

  @override
  State<ArchitectBiography> createState() => _ArchitectBiographyState();
}

class _ArchitectBiographyState extends State<ArchitectBiography>
    with AutomaticKeepAliveClientMixin {
  static const _pause = Duration(seconds: 3);
  static const _attempts = 80;

  Timer? _timer;
  int _asked = 0;

  /// Null until the first answer.
  BiographyStatus? _status;
  Biography? _biography;

  /// Scrolling back must not ask again.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ask() async {
    _asked++;
    (BiographyStatus, Biography?) answer;
    try {
      answer = await BiographyRepository().look(widget.architect);
      if (answer.$1 == BiographyStatus.absent && mounted) {
        final account = context.read<AccountCubit>();
        answer = await BiographyRepository().start(
          widget.architect,
          session: account.state.session,
        );
        if (answer.$1 == BiographyStatus.signIn) await account.expired();
      }
    } catch (_) {
      // The phone may have lost the network for a moment while waiting.
      answer = _status == BiographyStatus.writing
          ? (BiographyStatus.writing, null)
          : (BiographyStatus.failed, null);
    }
    if (!mounted) return;
    var (status, biography) = answer;
    if (status == BiographyStatus.writing) {
      if (_asked < _attempts) {
        _timer = Timer(_pause, _ask);
      } else {
        status = BiographyStatus.failed;
      }
    }
    if (status != _status) {
      setState(() {
        _status = status;
        _biography = biography;
      });
    }
  }

  void _retry() {
    setState(() => _status = null);
    _asked = 0;
    _ask();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final content = _content(context);
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: content == null
          ? const SizedBox(width: double.infinity)
          : widget.frame(content),
    );
  }

  Widget? _content(BuildContext context) {
    final note = TextStyle(color: widget.secondary, fontSize: 14, height: 1.35);
    Widget waiting(String text) => Row(
      children: [
        CupertinoActivityIndicator(color: widget.color),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: note)),
      ],
    );
    return switch (_status) {
      null => waiting('Загружаем биографию'),
      BiographyStatus.writing => waiting(
        'ИИ ищет сведения и пишет биографию. Обычно это занимает до минуты.',
      ),
      BiographyStatus.ready => _Text(_biography!, widget),
      BiographyStatus.unknown => null,
      BiographyStatus.signIn => _signIn(context, note),
      BiographyStatus.limited => Text(
        'Новые биографии появятся завтра',
        style: note,
      ),
      BiographyStatus.absent || BiographyStatus.failed => InkWell(
        onTap: _retry,
        child: Text(
          'Биография не загрузилась. Повторить',
          style: note.copyWith(color: widget.accent),
        ),
      ),
    };
  }

  Widget _signIn(BuildContext context, TextStyle note) {
    final account = context.watch<AccountCubit>();
    final providers = account.state.providers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          providers.isEmpty
              ? 'Новые биографии пока недоступны'
              : 'Биографии пока нет. Войдите, и ИИ её соберёт. '
                    'Имя и почту мы не сохраняем.',
          style: note,
        ),
        for (final provider in providers)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: widget.accent,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                shape: const StadiumBorder(),
              ),
              onPressed: () => account.signIn(provider, house: widget.house),
              child: Text('Войти через ${provider.title}'),
            ),
          ),
      ],
    );
  }
}

class _Text extends StatelessWidget {
  const _Text(this.biography, this.look);

  final Biography biography;
  final ArchitectBiography look;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(color: look.secondary, fontSize: 13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          biography.fullName,
          style: TextStyle(
            color: look.color,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (biography.years.isNotEmpty)
          Text(biography.years, style: small.copyWith(fontSize: 14)),
        const SizedBox(height: 8),
        Text(
          biography.text,
          style: TextStyle(color: look.color, fontSize: 16, height: 1.4),
        ),
        const SizedBox(height: 10),
        Text('Собрано ИИ, возможны ошибки. Источники:', style: small),
        Wrap(
          spacing: 14,
          children: [
            for (final source in biography.sources)
              Semantics(
                link: true,
                child: InkWell(
                  onTap: () => launchUrl(source),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      source.host.replaceFirst('www.', ''),
                      style: small.copyWith(
                        color: look.accent,
                        decoration: TextDecoration.underline,
                        decorationColor: look.accent,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
