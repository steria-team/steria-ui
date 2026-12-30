import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/house/server_version.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

import 'time_ago.dart';

/// What the settings say about the version of the app or of the server.
class VersionLine {
  const VersionLine(this.title, this.version, this.updated);

  final String title;

  /// Null while it is not known.
  final String? version;

  /// When it was updated, or why that is not known. May be empty.
  final String updated;
}

/// Gives both designs the versions of the app and server. Asks each time
/// the settings open or the app resumes, because the glass design keeps them.
class VersionsBuilder extends StatefulWidget {
  const VersionsBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, List<VersionLine> lines) builder;

  @override
  State<VersionsBuilder> createState() => _VersionsBuilderState();
}

class _VersionsBuilderState extends State<VersionsBuilder> {
  static const _settingsTab = 1;

  ServerVersion? _server;
  bool _loading = false;
  Timer? _clock;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // An app on the iPhone home screen stays open for days.
    _lifecycle = AppLifecycleListener(onResume: () {
      if (ModalRoute.of(context)?.isCurrent ?? true) {
        setState(() => _onTab(context.read<NavigatorBloc>().state));
      }
    });
    _onTab(context.read<NavigatorBloc>().state);
  }

  @override
  void dispose() {
    _clock?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _onTab(int index) {
    _clock?.cancel();
    if (index != _settingsTab) return;
    // Keeps «5 минут назад» true while the settings stay open.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    if (!_loading) _load();
  }

  Future<void> _load() async {
    _loading = true;
    ServerVersion? server;
    try {
      server = await ServerVersion.fetch();
    } catch (_) {
      // Shown as unknown; the next opening asks again.
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _server = server;
    });
  }

  static String _updated(String word, DateTime? time) =>
      time == null ? '' : '$word ${timeAgo(time)}';

  @override
  Widget build(BuildContext context) {
    final server = _server;
    return BlocListener<NavigatorBloc, int>(
      listener: (context, index) {
        // The classic design leaves earlier settings pages under the new one.
        if (ModalRoute.of(context)?.isCurrent ?? true) {
          setState(() => _onTab(index));
        } else {
          _clock?.cancel();
        }
      },
      child: widget.builder(context, [
        VersionLine(
            'Приложение', appVersion, _updated('обновлено', appUpdatedAt)),
        if (server != null)
          VersionLine('Сервер', server.version,
              _updated('обновлён', server.updatedAt))
        else
          VersionLine('Сервер', null,
              _loading ? 'узнаём версию…' : 'не удалось узнать версию'),
      ]),
    );
  }
}
