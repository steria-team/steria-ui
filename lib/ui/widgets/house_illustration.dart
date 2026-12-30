import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'photo_lookup_scope.dart';
import 'research_desk.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/account/sign_in_prompt.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/illustration_story.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

/// The photo of a building with a switch to a drawing by an AI, or only the
/// drawing when there is no photo. Opening or switching views reads existing
/// drawings; only a separate create action may start paid work.
class HousePicture extends StatefulWidget {
  const HousePicture({
    super.key,
    required this.house,
    required this.height,
    this.heroTag,
    this.morph = false,
    this.radius = BorderRadius.zero,
    this.topInset = 12,
    this.bottomInset = 12,
    this.overlap = 0,
    this.panel,
    this.drawingFirst = false,
    this.allowDrawings = true,
    this.allowApproximate = true,
    this.approximateFirst = false,
  });

  final HouseData house;

  /// The height of the photo. A finished drawing takes more, because it is a
  /// square and must be seen whole.
  final double height;

  /// Set when the photo flies in from a card.
  final String? heroTag;
  final bool morph;
  final BorderRadius radius;

  /// Distances from the edges to the switch and to the label of a drawing.
  final double topInset;
  final double bottomInset;

  /// What follows the picture and hides [overlap] of its lower edge.
  final Widget? panel;
  final double overlap;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst;
  final bool allowDrawings, allowApproximate, approximateFirst;

  /// Whether there is, or may soon be, something to look at.
  static bool offered(HouseData house) =>
      house.photo != null ||
      house.illustration != null ||
      house.illustrationBeta != null ||
      house.illustrationApproximate != null;

  @override
  State<HousePicture> createState() => _HousePictureState();
}

class _HousePictureState extends State<HousePicture> {
  late String? _betaPath = widget.house.illustrationBeta;
  bool get _displayOnly => widget.house.photo?.displayOnly == true;
  bool get _hasApproximate =>
      widget.allowApproximate && widget.house.illustrationApproximate != null;
  late PictureChoice _choice =
      widget.approximateFirst && _hasApproximate ||
          (_hasApproximate &&
              widget.house.photo == null &&
              (!widget.drawingFirst ||
                  widget.house.illustration == null && _betaPath == null))
      ? PictureChoice.approximate
      : !widget.allowDrawings || _displayOnly
      ? PictureChoice.photo
      : widget.house.photo != null && !widget.drawingFirst
      ? PictureChoice.photo
      : widget.house.illustration != null
      ? PictureChoice.classic
      : _betaPath != null
      ? PictureChoice.beta
      : PictureChoice.photo;

  final _drawn = <PictureChoice>{};
  final _explicitChoices = <PictureChoice>{};
  // Drawings cost money: mount one only after it has been selected. Both
  // variants are read-only views; the server may start their pair after
  // one explicit create action.
  late final Set<PictureChoice> _wanted = {_choice};
  bool _checkedBeta = false;

  // The bundled home cards predate beta and have no live JSON metadata.
  // Discover the optional path on the first selection of their drawing;
  // old/offline servers simply continue to offer the classic variant.
  Future<void> _discoverBeta() async {
    if (_displayOnly ||
        widget.house.cityId != 'spb' ||
        _checkedBeta ||
        _betaPath != null ||
        widget.house.photo?.asset == null ||
        widget.house.illustration == null) {
      return;
    }
    _checkedBeta = true;
    try {
      final house = await HouseRepository().search(widget.house.fullAddress);
      if (mounted &&
          house.illustrationBeta != null &&
          Uri.tryParse(house.illustration ?? '')?.path ==
              Uri.tryParse(widget.house.illustration ?? '')?.path) {
        setState(() => _betaPath = house.illustrationBeta);
      }
    } catch (_) {
      // This optional capability must never break the existing drawing.
    }
  }

  @override
  void initState() {
    super.initState();
    if (_choice == PictureChoice.classic) _discoverBeta();
  }

  @override
  void didUpdateWidget(HousePicture old) {
    super.didUpdateWidget(old);
    if (_displayOnly) {
      _betaPath = null;
      _wanted.removeAll({PictureChoice.classic, PictureChoice.beta});
      _drawn.removeAll({PictureChoice.classic, PictureChoice.beta});
      if (_choice != PictureChoice.approximate) {
        _wanted.add(PictureChoice.photo);
        _choice = PictureChoice.photo;
      }
    }
    if (old.house.illustrationApproximate !=
            widget.house.illustrationApproximate ||
        !_hasApproximate) {
      _wanted.remove(PictureChoice.approximate);
      _drawn.remove(PictureChoice.approximate);
    }
    if (_choice == PictureChoice.approximate && _hasApproximate)
      _wanted.add(_choice);
    if (_choice == PictureChoice.approximate && !_hasApproximate) {
      _choice = PictureChoice.photo;
      _wanted.add(_choice);
    }
    if (_hasApproximate &&
        (widget.approximateFirst && old.house.illustrationApproximate == null ||
            widget.house.photo == null &&
                (widget.house.illustration == null &&
                        widget.house.illustrationBeta == null ||
                    !widget.drawingFirst &&
                        old.house.illustrationApproximate == null &&
                        !_explicitChoices.contains(_choice)))) {
      _choice = PictureChoice.approximate;
      _wanted.add(_choice);
    }
    if (widget.house.cityId == 'spb') return;
    if (!widget.allowDrawings && _choice != PictureChoice.approximate) {
      _wanted.clear();
      _wanted.add(PictureChoice.photo);
      _choice = PictureChoice.photo;
    }
    _betaPath = _displayOnly ? null : widget.house.illustrationBeta;
    if (old.house.illustration != widget.house.illustration) {
      _wanted.remove(PictureChoice.classic);
      _drawn.remove(PictureChoice.classic);
    }
    if (old.house.illustrationBeta != _betaPath) {
      _wanted.remove(PictureChoice.beta);
      _drawn.remove(PictureChoice.beta);
    }
    // New research may add photos and generation capabilities. Keep the
    // photo selected until the user explicitly selects a drawing.
    if (!_wanted.contains(_choice)) {
      _choice = PictureChoice.photo;
      _wanted.add(_choice);
    }
  }

  bool get _showDrawing =>
      _choice == PictureChoice.approximate && _hasApproximate ||
      !_displayOnly && _choice != PictureChoice.photo;

  void _choose(PictureChoice choice) {
    if (_displayOnly &&
        choice != PictureChoice.photo &&
        choice != PictureChoice.approximate)
      return;
    if (choice == PictureChoice.approximate && !_hasApproximate) return;
    setState(() {
      _choice = choice;
      _explicitChoices.add(choice);
      _wanted.add(choice);
    });
    if (choice == PictureChoice.classic) _discoverBeta();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // The whole square, unless the screen is too low for it.
      final whole = math.min(
        constraints.maxWidth + widget.overlap,
        MediaQuery.sizeOf(context).height * 0.62,
      );
      return TweenAnimationBuilder<double>(
        tween: Tween(
          end: _showDrawing && _drawn.contains(_choice)
              ? math.max(whole, widget.height)
              : widget.height,
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : Duration(
                milliseconds: Theme.of(context).extension<GlassColors>() != null
                    ? 280
                    : 400,
              ),
        curve: Curves.easeInOut,
        builder: (context, height, panel) => Stack(
          children: [
            SizedBox(height: height, child: _picture(context, height)),
            if (panel != null)
              Padding(
                padding: EdgeInsets.only(top: height - widget.overlap),
                child: panel,
              ),
          ],
        ),
        child: widget.panel,
      );
    },
  );

  Widget _picture(BuildContext context, double height) {
    final photo = widget.house.photo;
    final paths = <PictureChoice, String>{
      if (widget.allowDrawings && !_displayOnly)
        if (widget.house.illustration case final classic?)
          PictureChoice.classic: classic,
      if (widget.allowDrawings && !_displayOnly)
        if (_betaPath case final beta?) PictureChoice.beta: beta,
      if (_hasApproximate)
        PictureChoice.approximate: widget.house.illustrationApproximate!,
    };
    final choices = [
      if (photo != null) PictureChoice.photo,
      if (_displayOnly) ...[
        PictureChoice.classic,
        PictureChoice.beta,
        if (_hasApproximate) PictureChoice.approximate,
      ] else
        ...paths.keys,
    ];
    final image = ClipRRect(
      borderRadius: widget.radius,
      child: HouseImage(photo: photo, height: height),
    );
    final lookup = PhotoLookupScope.of(context);
    return Stack(
      children: [
        if (photo == null && lookup?.showHeader == true && !_showDrawing)
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                8,
                widget.topInset,
                8,
                widget.overlap + 8,
              ),
              child: ClipRRect(
                borderRadius: widget.radius,
                child: Center(
                  child: ResearchDesk(
                    key: const ValueKey('photo-header-research-cat'),
                    stage: lookup!.stage,
                    awaitingStart: lookup.pending,
                    active: !lookup.paused,
                    label: lookup.pending
                        ? 'Проверяю наличие фото…'
                        : lookup.stage == 'saving'
                        ? 'Сохраняю фото'
                        : 'Ищу лицензированное фото',
                  ),
                ),
              ),
            ),
          )
        else if (widget.morph &&
            widget.heroTag != null &&
            photo != null &&
            !_showDrawing)
          GlassHousePhotoHero(
            identity: widget.heroTag,
            photo: photo,
            radius: widget.radius,
            height: height,
          )
        else if (photo != null &&
            !_showDrawing &&
            houseMorphEnabled(context, widget.heroTag))
          Hero(
            tag: widget.heroTag!,
            transitionOnUserGestures: true,
            child: image,
          )
        else
          image,
        // Over the photo and not around it, so that the flight from a card
        // stays as it was.
        if (photo != null && !_showDrawing)
          Positioned.fill(
            child: GlassHouseMorphReveal(
              identity: widget.morph ? widget.heroTag : null,
              revealStart: .82,
              child: _OpenPicture(
                image: houseImage(photo),
                label: 'Фото: ${widget.house.name}',
                caption: (_) => Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      GestureDetector(
                        onTap: () => launchUrl(photo.page),
                        child: Semantics(
                          link: true,
                          child: _Label('Фото: ${photo.credit}'),
                        ),
                      ),
                      if (photo.licenseUrl case final link?)
                        GestureDetector(
                          onTap: () => launchUrl(link),
                          child: Semantics(
                            link: true,
                            child: _Label('Условия лицензии'),
                          ),
                        ),
                      if (photo.displayOnly)
                        const _Label(displayOnlyPhotoNotice),
                    ],
                  ),
                ),
              ),
            ),
          ),
        for (final entry in paths.entries)
          if (_wanted.contains(entry.key))
            Visibility(
              key: ValueKey(entry.key),
              visible: _choice == entry.key,
              maintainState: true,
              child: ClipRRect(
                borderRadius: widget.radius,
                child: _Illustration(
                  key: ValueKey(entry.value),
                  house: widget.house,
                  path: entry.value,
                  beta: entry.key == PictureChoice.beta,
                  approximate: entry.key == PictureChoice.approximate,
                  approximateAvailable:
                      widget.house.illustrationApproximateAvailable,
                  showChoiceSwitch: choices.length > 1,
                  visible: _choice == entry.key,
                  paired:
                      paths.containsKey(PictureChoice.classic) &&
                      paths.containsKey(PictureChoice.beta),
                  height: height,
                  topInset:
                      widget.topInset +
                      (entry.key == PictureChoice.approximate &&
                              choices.length > 2 &&
                              MediaQuery.sizeOf(context).width < 465
                          ? 48
                          : 0),
                  bottomInset: widget.bottomInset,
                  overlap: widget.overlap,
                  onDrawn: () => setState(() => _drawn.add(entry.key)),
                ),
              ),
            ),
        if (_displayOnly && !_showDrawing)
          Positioned(
            left: 12,
            right: 12,
            bottom: widget.bottomInset,
            child: const IgnorePointer(
              child: Center(child: _Label(displayOnlyPhotoNotice)),
            ),
          ),
        if (choices.length > 1)
          Positioned(
            top: widget.topInset,
            left: 64 + MediaQuery.paddingOf(context).left,
            right: 16 + MediaQuery.paddingOf(context).right,
            child: Align(
              alignment: Alignment.centerRight,
              child: Builder(
                builder: (context) {
                  final control = GlassHouseMorphReveal(
                    identity: widget.morph ? widget.heroTag : null,
                    revealStart: .82,
                    child: HousePictureSwitch(
                      choices: choices,
                      selected: _choice,
                      disabledChoices: _displayOnly
                          ? const {PictureChoice.classic, PictureChoice.beta}
                          : const {},
                      onChanged: _choose,
                    ),
                  );
                  // New full-size accessible controls wrap on narrow screens
                  // instead of becoming tiny targets in a scaled-down row.
                  return choices.length > 2 &&
                          choices.contains(PictureChoice.approximate)
                      ? ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 430),
                          child: control,
                        )
                      : FittedBox(fit: BoxFit.scaleDown, child: control);
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _Illustration extends StatefulWidget {
  const _Illustration({
    super.key,
    required this.house,
    required this.beta,
    required this.approximate,
    required this.approximateAvailable,
    required this.showChoiceSwitch,
    required this.visible,
    required this.paired,
    required this.path,
    required this.height,
    required this.topInset,
    required this.bottomInset,
    required this.overlap,
    required this.onDrawn,
  });

  final HouseData house;
  final String path;
  final bool beta, approximate, approximateAvailable;
  final bool showChoiceSwitch, visible, paired;
  final double height;
  final double topInset;
  final double bottomInset;
  final double overlap;

  /// Called when there is a drawing to look at.
  final VoidCallback onDrawn;

  @override
  State<_Illustration> createState() => _IllustrationState();
}

// Keep ambiguous or active attempts across route/mode remounts in this app
// session. Classic/Beta share a lease because the backend can start both;
// text-only approximation has its own independent identity. The server
// remains the durable source of truth across a full app restart.
class _DrawingAttempt {
  bool observedRunning = false;
}

// Incremented for every new claim and definitive release so a hidden
// sibling's older GET 204 cannot authorize a new POST.
class _DrawingSlot {
  int revision = 0;
  _DrawingAttempt? attempt;
}

final _drawingAttempts = Expando<Map<String, _DrawingSlot>>('drawing attempts');

class _IllustrationState extends State<_Illustration> {
  static const _pause = Duration(seconds: 3);
  // Backend may continue the job for up to 18 minutes. Allow at
  // least 20 minutes of polling, and never convert a running job to failure.
  static const _attempts = 400;

  Timer? _timer;
  int _asked = 0;

  /// Null until the backend says that it is drawing.
  IllustrationStage? _stage;
  Uint8List? _picture;
  String? _problem;
  bool _signIn = false;
  bool _started = false;
  bool _waiting = false,
      _canStart = false,
      _submitting = false,
      _reading = false;

  String get _attemptKey {
    final path = Uri.tryParse(widget.path)?.path ?? widget.path;
    return path.endsWith('/beta')
        ? path.substring(0, path.length - '/beta'.length)
        : path;
  }

  _DrawingSlot _slotFor(AccountCubit account) {
    final slots = _drawingAttempts[account] ??= <String, _DrawingSlot>{};
    return slots.putIfAbsent(_attemptKey, _DrawingSlot.new);
  }

  _DrawingSlot get _slot => _slotFor(context.read<AccountCubit>());
  bool get _claimed => _slot.attempt != null;
  int? _eligibleRevision;
  bool get _freshRead => _eligibleRevision == _slot.revision;
  bool get _needsFreshRead => _canStart && (_claimed || !_freshRead);

  bool get _available => widget.approximate
      ? widget.approximateAvailable
      : widget.house.photo?.displayOnly != true;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(_Illustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A previously mounted absent variant may have been created together
    // with its sibling. Returning to that view can read the new status.
    if (widget.visible &&
        !oldWidget.visible &&
        _picture == null &&
        _stage == null &&
        (_waiting || _needsFreshRead)) {
      _ask();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Every lifecycle read, mode switch and polling tick is a GET.
  Future<void> _ask() async {
    if (_reading || _submitting || !mounted) return;
    _reading = true;
    _asked++;
    final revision = _slot.revision;
    IllustrationAnswer answer;
    try {
      answer = await HouseRepository().illustration(widget.path);
    } catch (_) {
      // A temporarily lost network cannot turn a confirmed running job
      // into a new generation request.
      answer = switch (_stage) {
        final stage? => IllustrationAnswer(
          IllustrationStatus.drawing,
          stage: stage,
        ),
        null => IllustrationAnswer(
          _started ? IllustrationStatus.absent : IllustrationStatus.failed,
        ),
      };
    }
    if (!mounted) return;
    _reading = false;
    _apply(answer, readRevision: revision);
  }

  void _apply(
    IllustrationAnswer answer, {
    bool submitted = false,
    int? readRevision,
  }) {
    if (!mounted) return;
    _timer?.cancel();
    setState(() {
      _submitting = false;
      _canStart = false;
      _eligibleRevision = null;
      _signIn = false;
      _waiting = false;
      _problem = null;
      switch (answer.status) {
        case IllustrationStatus.ready:
          _started = true;
          _stage = null;
          _picture = answer.picture;
        case IllustrationStatus.drawing:
          _started = true;
          final slot = _slot;
          if (slot.attempt == null) {
            slot.revision++;
            slot.attempt = _DrawingAttempt();
          }
          slot.attempt!.observedRunning = true;
          _stage = answer.stage;
          if (_asked < _attempts) {
            _timer = Timer(_pause, _ask);
          } else {
            _waiting = true;
          }
        case IllustrationStatus.unknown:
          _stage = null;
          _problem = widget.approximate && submitted
              ? 'Недостаточно сведений для рисунка по описанию'
              : 'Рисунка пока нет';
        case IllustrationStatus.displayOnly:
          _stage = null;
          _problem = displayOnlyPhotoNotice;
        case IllustrationStatus.signIn:
          _stage = null;
          _signIn = true;
        case IllustrationStatus.visitorLimited:
          _stage = null;
          _problem = 'Ваши рисунки на сегодня закончились';
          _waiting = true;
        case IllustrationStatus.limited:
          _stage = null;
          _problem = widget.approximate
              ? 'Лимит или бюджет генерации исчерпан'
              : 'Новые рисунки появятся завтра';
          _waiting = true;
        case IllustrationStatus.nightPaused:
          _stage = null;
          _problem = 'Обычная генерация временно приостановлена. Проверьте состояние позже.';
          _waiting = true;
        case IllustrationStatus.intentRequired:
          _stage = null;
          _problem = 'Сервер не подтвердил явный запуск. Проверьте состояние.';
          _waiting = true;
        case IllustrationStatus.absent when _started || _claimed:
          _stage = null;
          _waiting = true;
        case IllustrationStatus.absent:
          _stage = null;
          if (readRevision != _slot.revision) {
            // A sibling changed admission while this old GET was pending.
            _waiting = true;
          } else {
            _eligibleRevision = readRevision;
            _canStart = _available;
            if (!_canStart)
              _problem = 'Недостаточно сведений для нового рисунка';
          }
        case IllustrationStatus.failed:
          _stage = null;
          if (submitted || _started || _claimed) {
            _waiting = true;
            _problem = 'Не удалось подтвердить запуск. Проверьте состояние.';
          } else {
            _problem = 'Рисунок не получился';
          }
      }
    });
    if (_picture != null) widget.onDrawn();
  }

  /// The only entry point for an ordinary paid drawing: the create button.
  Future<void> _startExplicitDrawing() async {
    if (!_canStart ||
        _started ||
        !_available ||
        _reading ||
        _submitting ||
        !mounted)
      return;
    final account = context.read<AccountCubit>();
    final rawSession = account.state.session;
    final session = rawSession?.trim().isNotEmpty == true ? rawSession : null;
    // Legacy Petersburg drawings may allow a guest on an older server;
    // even there the POST follows this explicit action, never a read.
    if ((widget.approximate || widget.house.cityId != 'spb') &&
        session == null) {
      setState(() => _signIn = true);
      return;
    }
    final slot = _slotFor(account);
    if (slot.attempt != null || !_freshRead) {
      // The cached absence was invalidated by another variant or route.
      // Even a tap on a stale widget must be a read, not a new submission.
      setState(() {
        _canStart = false;
        _waiting = true;
      });
      _ask();
      return;
    }
    final claim = _DrawingAttempt();
    slot.revision++;
    slot.attempt = claim;
    setState(() {
      _canStart = false;
      _started = true;
      _submitting = true;
      _asked = 0;
    });
    IllustrationAnswer answer;
    try {
      answer = await HouseRepository().startIllustration(
        widget.path,
        session: session,
      );
      final definitiveRejection = switch (answer.status) {
        IllustrationStatus.signIn ||
        IllustrationStatus.intentRequired ||
        IllustrationStatus.nightPaused ||
        IllustrationStatus.limited ||
        IllustrationStatus.visitorLimited => true,
        _ => false,
      };
      // Only the still-current, definitively rejected claim can be released.
      // A sibling may already have observed the pair running; never erase
      // that evidence or an ambiguous submission. A later GET 204 and a
      // separate deliberate create tap are still required.
      if (definitiveRejection &&
          account.state.session == rawSession &&
          identical(slot.attempt, claim) &&
          !claim.observedRunning) {
        slot.attempt = null;
        slot.revision++;
        if (mounted) _started = false;
      }
      if (answer.status == IllustrationStatus.signIn &&
          session != null &&
          account.state.session == session) {
        await account.expired();
      }
    } catch (_) {
      // Ambiguous response: keep the app-session attempt latched and allow
      // status reads only, including after a route/mode remount.
      if (mounted) {
        setState(() {
          _submitting = false;
          _waiting = true;
        });
      }
      return;
    }
    if (!mounted) return;
    _apply(answer, submitted: true);
  }

  void _checkAgain() {
    if (!(_waiting || _needsFreshRead) || _reading || _submitting) return;
    setState(() {
      _waiting = false;
      _canStart = false;
      _asked = 0;
      // A definitive denial may have released the claim. Only a fresh GET
      // can offer another separate create action; this button never writes.
      _problem = null;
    });
    _ask();
  }

  static const _paper = Color(0xFFF3EEE3);

  /// The label of a drawing and the way to its prompt.
  Widget _caption(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    runSpacing: 6,
    children: [
      _Label(
        widget.approximate
            ? 'ИИ по описанию · примерный вид, не фото'
            : widget.beta
            ? 'Создано ИИ Бета · примерный вид'
            : 'Создано ИИ · примерный вид',
      ),
      if (widget.house.photo case final photo? when !widget.approximate)
        GestureDetector(
          onTap: () => launchUrl(photo.page),
          child: Semantics(
            link: true,
            child: _Label('Фото карточки: ${photo.credit}'),
          ),
        ),
      GestureDetector(
        onTap: () => showIllustrationStory(context, widget.path),
        child: Semantics(
          button: true,
          child: const _Label('Промпт', icon: Icons.notes),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    final problem = _problem;
    return Container(
      height: widget.height,
      width: double.infinity,
      color: const Color(0xFF8E9AA8),
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 600),
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        child: picture != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: _paper,
                    padding: EdgeInsets.only(bottom: widget.overlap),
                    child: Image.memory(
                      picture,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const ColoredBox(
                        color: Color(0xFF8E9AA8),
                        child: NoPicture('Рисунок не загрузился'),
                      ),
                    ),
                  ),
                  _OpenPicture(
                    image: MemoryImage(picture),
                    label:
                        '${widget.approximate
                            ? 'ИИ по описанию · примерный вид'
                            : widget.beta
                            ? 'Рисунок ИИ Бета'
                            : 'Рисунок ИИ'}: ${widget.house.name}',
                    caption: _caption,
                  ),
                  Positioned(
                    left: 16 + MediaQuery.paddingOf(context).left,
                    right: 16 + MediaQuery.paddingOf(context).right,
                    bottom: widget.bottomInset,
                    child: _caption(context),
                  ),
                ],
              )
            : _signIn
            ? Padding(
                padding: EdgeInsets.only(
                  top: widget.topInset,
                  bottom: widget.bottomInset,
                ),
                child: SignInPrompt(house: widget.house),
              )
            : _waiting || _needsFreshRead
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _problem ??
                              (_stage != null
                                  ? 'Рисунок ещё готовится'
                                  : 'Рисунок пока недоступен'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _checkAgain,
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black87,
                          ),
                          child: const Text('Проверить состояние'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : _submitting
            ? ConstructionSite(
                stage: IllustrationStage.queued,
                approximate: widget.approximate,
                awaitingStart: true,
                topInset: widget.topInset,
                bottomInset: widget.bottomInset - 8,
              )
            : _canStart && _available
            ? Center(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    widget.topInset + (widget.showChoiceSwitch ? 44 : 0),
                    12,
                    widget.bottomInset,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.approximate
                              ? 'ИИ по описанию'
                              : 'Рисунка пока нет',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                          ),
                        ),
                        if (widget.approximate)
                          const Text(
                            'Примерный вид, не фотография',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white),
                          ),
                        Text(
                          widget.paired && !widget.approximate
                              ? 'Один запрос на недостающие варианты · использует лимит рисунков'
                              : 'Использует лимит рисунков',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 6),
                        FilledButton(
                          key: const ValueKey('explicit-drawing-start'),
                          onPressed: _startExplicitDrawing,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(44, 44),
                          ),
                          child: Text(
                            widget.approximate
                                ? 'Создать примерный рисунок'
                                : 'Создать рисунок',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : problem != null
            ? NoPicture(problem)
            : switch (_stage) {
                null => const Center(
                  child: CupertinoActivityIndicator(
                    radius: 16,
                    color: Colors.white,
                  ),
                ),
                final stage => ConstructionSite(
                  stage: stage,
                  approximate: widget.approximate,
                  topInset: widget.topInset,
                  bottomInset: widget.bottomInset - 8,
                ),
              },
      ),
    );
  }
}

/// Covers a picture and opens the whole of it on a tap.
class _OpenPicture extends StatelessWidget {
  const _OpenPicture({
    required this.image,
    required this.label,
    required this.caption,
  });

  final ImageProvider image;
  final String label;
  final WidgetBuilder caption;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Открыть целиком',
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () =>
            showPicture(context, image: image, label: label, caption: caption),
      ),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors != null && icon != null) {
      return GlassSurface(
        radius: 22,
        minTint: .8,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.text_alignleft, size: 17, color: colors.accent),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: TextStyle(color: colors.label, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
