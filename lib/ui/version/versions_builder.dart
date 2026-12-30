import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/house/server_version.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

import 'app_update.dart';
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

/// The offer to load a newer build of the app.
class UpdateOffer {
  const UpdateOffer({required this.title, this.status, this.onUpdate});

  final String title;

  /// Set while the build loads and after a failure.
  final String? status;

  /// Null while the build loads.
  final VoidCallback? onUpdate;
}

/// Gives both designs the versions of the app or of the server, and an offer if
/// there is a newer build. Asks each time the settings open or the app comes
/// back to them, because the glass design never closes them.
class VersionsBuilder extends StatefulWidget {
  const VersionsBuilder({super.key, required this.builder});

  final Widget Function(
          BuildContext context, List<VersionLine> lines, UpdateOffer? update)
      builder;

  @override
  State<VersionsBuilder> createState() => _VersionsBuilderState();
}

class _VersionsBuilderState extends State<VersionsBuilder> {
  static const _settingsTab = 1;

  ServerVersion? _server;
  bool _loading = false;
  Timer? _clock;
  AppUpdate? _update;
  bool _updating = false;
  bool _updateFailed = false;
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
    if (!_updating) _checkUpdate();
  }

  Future<void> _checkUpdate() async {
    try {
      final update = await AppUpdater.instance.check();
      if (mounted && !_updating) setState(() => _update = update);
    } catch (_) {
      // Without a network there is nothing to offer; asked again next time.
    }
  }

  Future<void> _install(AppUpdate update) async {
    setState(() {
      _updating = true;
      _updateFailed = false;
    });
    try {
      // Restarts the app, so there is nothing to do after it.
      await AppUpdater.instance.install(update);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _updating = false;
        _updateFailed = true;
      });
    }
  }

  UpdateOffer? get _offer {
    final update = _update;
    if (update == null) return null;
    return UpdateOffer(
      title: update.version == appVersion
          ? 'Доступно обновление'
          : 'Доступна версия ${update.version}',
      status: _updating
          ? 'загружаем…'
          : _updateFailed
              ? 'не получилось, попробуйте через минуту'
              : null,
      onUpdate: _updating ? null : () => _install(update),
    );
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
      ], _offer),
    );
  }
}
