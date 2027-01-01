import 'package:steriaf/api/owner_http.dart' show publicGuest, ownerActionsAllowed, accessEpoch, accessEpochIsCurrent;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'card_completion.dart';
import 'research_desk.dart';
import 'unified_building_research.dart';

/// Current and original use. Initial reads and polls are free/read-only;
/// only an explicit authenticated action asks the backend to start research.
class HousePurposeLoader extends StatefulWidget {
  const HousePurposeLoader({
    super.key,
    required this.house,
    required this.builder,this.settledEntry,
  });

  final HouseData house;
  final ValueListenable<bool>? settledEntry;

  /// The controls are null when there is nothing to do or to report.
  final Widget Function(
    BuildContext context,
    HousePurpose? purpose,
    Widget? controls,
  )
  builder;

  @override
  State<HousePurposeLoader> createState() => _HousePurposeLoaderState();
}

class _HousePurposeLoaderState extends State<HousePurposeLoader> {
  static const _pause = Duration(seconds: 3);
  static const _attempts = 60;

  HousePurpose? _fetchedPurpose;
  Timer? _timer;
  int _asked = 0, _generation = 0, _readRevision = -1;
  bool _requesting = false, _submitting = false, _pollPaused = false;
  PurposeStatus? _status;
  bool _sheetPending=false;
  bool get _sheetCanRead=>widget.settledEntry?.value!=false;
  void _gateChanged(){
    final scheduled=_timer?.isActive==true;
    _timer?.cancel();
    _sheetPending=_sheetPending||scheduled;
    if(!_sheetCanRead){_sheetPending=_sheetPending||_requesting||_status==PurposeStatus.searching;return;}
    if(mounted&&_sheetPending&&!_requesting&&widget.house.cityId=='spb'&&widget.house.purposeUrl!=null){
      _sheetPending=false;unawaited(_ask(widget.house.purposeUrl!));
    }
  }
  String _attemptKey(String path) => 'purpose:$path';

  @override
  void initState() {
    super.initState();
    widget.settledEntry?.addListener(_gateChanged);
    if (widget.house.cityId == 'spb')
      if (widget.house.purposeUrl case final path?) _ask(path);
  }

  @override
  void didUpdateWidget(HousePurposeLoader old) {
    super.didUpdateWidget(old);
    if(old.settledEntry!=widget.settledEntry){
      old.settledEntry?.removeListener(_gateChanged);widget.settledEntry?.addListener(_gateChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)_gateChanged();});
    }
    if (old.house.purposeUrl == widget.house.purposeUrl &&
        old.house.cityId == widget.house.cityId)
      return;
    _generation++;
    _timer?.cancel();
    _fetchedPurpose = null;
    _asked = 0;
    _readRevision = -1;
    _requesting = _submitting = _pollPaused = false;
    _status = null;
    if (widget.house.cityId == 'spb')
      if (widget.house.purposeUrl case final path?) _ask(path);
  }

  @override
  void dispose() {
    widget.settledEntry?.removeListener(_gateChanged);
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ask(String path, {String? explicitSession}) async {
    if (_requesting || !mounted || explicitSession != null && !ownerActionsAllowed) return;
    if(!_sheetCanRead){_sheetPending=true;return;}
    final generation = _generation;
    final epoch=accessEpoch;
    final account = context.read<AccountCubit>();
    final repository = HouseRepository();
    final readRevision = account.legacySearchRevision(_attemptKey(path));
    _requesting = true;
    if (explicitSession == null) _asked++;
    PurposeStatus status;
    HousePurpose? found;
    try {
      (status, found) = explicitSession == null
          ? await repository.purpose(path)
          : await repository.startPurpose(path, session: explicitSession);
      if (explicitSession != null &&
          mounted &&
          generation == _generation &&
          account.state.session == explicitSession &&
          const [
            PurposeStatus.signIn,
            PurposeStatus.limited,
            PurposeStatus.paused,
            PurposeStatus.intentRequired,
          ].contains(status)) {
        // Definitive refusal: no job was admitted. A later fresh GET may
        // offer a new explicit action, never an automatic retry.
        account.releaseLegacySearch(_attemptKey(path));
        if (status == PurposeStatus.signIn) await account.expired();
      }
    } catch (_) {
      // Unknown transport/response outcome never triggers a new POST.
      status = PurposeStatus.failed;
    }
    if (!mounted || !accessEpochIsCurrent(epoch) || generation != _generation) return;
    if (publicGuest && status != PurposeStatus.ready) status=PurposeStatus.absent;
    if (status == PurposeStatus.searching)
      account.rememberLegacySearch(_attemptKey(path));
    if(!_sheetCanRead){_sheetPending=true;_requesting=_submitting=false;return;}
    _sheetPending=false;
    setState(() {
      _fetchedPurpose = found ?? _fetchedPurpose;
      _requesting = _submitting = false;
      _status = status;
      if (explicitSession == null) _readRevision = readRevision;
      _pollPaused = status == PurposeStatus.searching && _asked >= _attempts;
    });
    _timer?.cancel();
    if (status == PurposeStatus.searching && !_pollPaused) {
      _timer = Timer(_pause, () => _ask(path));
    }
  }

  void _start(String path) {
    if (!ownerActionsAllowed) return;
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    if (!_sheetCanRead || _requesting || _status != PurposeStatus.absent || session == null)
      return;
    if (_readRevision != account.legacySearchRevision(_attemptKey(path))) {
      _check(path); // stale absent view can only read, not start
      return;
    }
    if (!account.claimLegacySearch(_attemptKey(path), revision: _readRevision))
      return;
    setState(() {
      _submitting = true;
      _pollPaused = false;
      _asked = 0;
    });
    _ask(path, explicitSession: session);
  }

  void _check(String path) {
    if (_requesting || !_sheetCanRead) return;
    _timer?.cancel();
    setState(() {
      _asked = 0;
      _pollPaused = false;
    });
    _ask(path);
  }

  Widget? _controls(BuildContext context) {
    if (publicGuest) return null;
    final path = widget.house.purposeUrl;
    if (path == null || widget.house.cityId != 'spb') return null;
    final account = context.watch<AccountCubit>();
    final attempted = account.hasLegacySearchAttempt(_attemptKey(path));
    Widget button(String text, VoidCallback onPressed) =>
        CardAction(text, onPressed);
    Widget note(String text) => Text(text);
    if (_submitting || _status == PurposeStatus.searching)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResearchDesk(
            stage: '',
            label: _submitting ? 'Отправляю запрос…' : 'Ищу назначение здания',
            active: !_pollPaused,
            awaitingStart: _submitting,
          ),
          if (_pollPaused) ...[
            note('Поиск ещё выполняется или его состояние неизвестно.'),
            button('Проверить состояние', () => _check(path)),
          ],
        ],
      );
    // Continue an already running legacy job above, but never offer a second
    // paid action when the unified route is authoritative.
    if (UnifiedResearchScope.of(context) != null) return null;
    if (_status == PurposeStatus.ready || _status == null) return null;
    if (_status == PurposeStatus.absent &&
        !attempted &&
        account.state.signedIn &&
        _readRevision == account.legacySearchRevision(_attemptKey(path)))
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          note(
            'ИИ может поискать назначение в открытых источниках. Поиск начнётся только по нажатию.',
          ),
          button('Найти назначение', () => _start(path)),
        ],
      );
    if ((_status == PurposeStatus.absent && !attempted ||
            _status == PurposeStatus.signIn) &&
        !account.state.signedIn)
      return CardSignIn(house: widget.house);
    final message = switch (_status) {
      PurposeStatus.absent =>
        attempted
            ? 'Запуск уже запрошен или не подтверждён. Повторный поиск не запускается.'
            : 'Состояние изменилось. Проверьте его перед новым поиском.',
      PurposeStatus.limited =>
        'Лимит поиска исчерпан. Повторный запрос не запускается.',
      PurposeStatus.paused =>
        'Поиск временно приостановлен. Повторные запросы не выполняются.',
      PurposeStatus.intentRequired =>
        'Сервер не подтвердил явный запуск. Обновите приложение.',
      PurposeStatus.signIn => 'Сеанс не подтверждён. Войдите снова.',
      PurposeStatus.unavailable =>
        'Поиск назначения для этого здания недоступен.',
      _ => 'Не удалось подтвердить состояние поиска. Повторный поиск не запускается.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        note(message),
        if (_status != PurposeStatus.unavailable && !_requesting)
          button('Проверить состояние', () => _check(path)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _fetchedPurpose ?? widget.house.purpose,
    _controls(context),
  );
}
