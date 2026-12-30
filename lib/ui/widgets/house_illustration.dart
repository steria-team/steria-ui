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
/// drawing when there is no photo. The backend makes the drawing when somebody
/// wants to see it for the first time, which takes about a minute.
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
  final bool allowDrawings;

  /// Whether there is, or may soon be, something to look at.
  static bool offered(HouseData house) =>
      house.photo != null ||
      house.illustration != null ||
      house.illustrationBeta != null;

  @override
  State<HousePicture> createState() => _HousePictureState();
}

class _HousePictureState extends State<HousePicture> {
  late String? _betaPath = widget.house.illustrationBeta;
  bool get _displayOnly => widget.house.photo?.displayOnly == true;
  late PictureChoice _choice = !widget.allowDrawings || _displayOnly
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
  // Drawings cost money: mount one only after it has been selected. The
  // backend starts the pair together; GET/POST of the second variant is
  // independent and is needed only once the visitor actually chooses it.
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
      _wanted.clear();
      _wanted.add(PictureChoice.photo);
      _choice = PictureChoice.photo;
      _drawn.clear();
      return;
    }
    if (widget.house.cityId == 'spb') return;
    if (!widget.allowDrawings) {
      _wanted.clear();
      _wanted.add(PictureChoice.photo);
      _choice = PictureChoice.photo;
    }
    _betaPath = widget.house.illustrationBeta;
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

  bool get _showDrawing => !_displayOnly && _choice != PictureChoice.photo;

  void _choose(PictureChoice choice) {
    if (_displayOnly && choice != PictureChoice.photo) return;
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
    };
    final choices = [
      if (photo != null) PictureChoice.photo,
      if (_displayOnly) ...[
        PictureChoice.classic,
        PictureChoice.beta,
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
                  readOnly:
                      widget.house.cityId != 'spb' &&
                      widget.drawingFirst &&
                      !_explicitChoices.contains(entry.key),
                  height: height,
                  topInset: widget.topInset,
                  bottomInset: widget.bottomInset,
                  overlap: widget.overlap,
                  onDrawn: () => setState(() => _drawn.add(entry.key)),
                ),
              ),
            ),
        if (_displayOnly)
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
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: GlassHouseMorphReveal(
                  identity: widget.morph ? widget.heroTag : null,
                  revealStart: .82,
                  child: HousePictureSwitch(
                    choices: choices,
                    selected: _displayOnly ? PictureChoice.photo : _choice,
                    disabledChoices: _displayOnly
                        ? const {PictureChoice.classic, PictureChoice.beta}
                        : const {},
                    onChanged: _choose,
                  ),
                ),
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
    required this.readOnly,
    required this.path,
    required this.height,
    required this.topInset,
    required this.bottomInset,
    required this.overlap,
    required this.onDrawn,
  });

  final HouseData house;
  final String path;
  final bool beta;
  final bool readOnly;
  final double height;
  final double topInset;
  final double bottomInset;
  final double overlap;

  /// Called when there is a drawing to look at.
  final VoidCallback onDrawn;

  @override
  State<_Illustration> createState() => _IllustrationState();
}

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
  bool _waiting = false;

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

  /// The only place that makes the backend draw.
  Future<IllustrationAnswer> _start() async {
    final account = context.read<AccountCubit>();
    final answer = await HouseRepository().startIllustration(
      widget.path,
      session: account.state.session,
    );
    if (answer.status == IllustrationStatus.signIn) await account.expired();
    return answer;
  }

  Future<void> _ask() async {
    _asked++;
    IllustrationAnswer answer;
    try {
      answer = await HouseRepository().illustration(widget.path);
      if (answer.status == IllustrationStatus.absent &&
          mounted &&
          !_started &&
          !widget.readOnly) {
        if (widget.house.cityId != 'spb' &&
            !context.read<AccountCubit>().state.signedIn) {
          answer = const IllustrationAnswer(IllustrationStatus.signIn);
        } else {
          _started = true;
          answer = await _start();
        }
      }
    } catch (_) {
      // The phone may have lost the network for a moment while waiting.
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
    setState(() {
      switch (answer.status) {
        case IllustrationStatus.ready:
          _started = true;
          _waiting = false;
          _picture = answer.picture;
        case IllustrationStatus.drawing:
          // Another variant/device may already have started the generation.
          // Seeing it running makes all later checks read-only.
          _started = true;
          _stage = answer.stage;
          if (_asked < _attempts) {
            _timer = Timer(_pause, _ask);
          } else {
            _waiting = true;
          }
        case IllustrationStatus.unknown:
          _problem = 'Рисунка пока нет';
        case IllustrationStatus.displayOnly:
          _problem = displayOnlyPhotoNotice;
        case IllustrationStatus.signIn:
          _signIn = true;
        case IllustrationStatus.visitorLimited:
          _problem = 'Ваши рисунки на сегодня закончились';
        case IllustrationStatus.limited:
          _problem = 'Новые рисунки появятся завтра';
        case IllustrationStatus.absent when _started:
          _waiting = true;
          _stage = null;
        case IllustrationStatus.absent || IllustrationStatus.failed:
          _problem = 'Рисунок не получился';
      }
    });
    if (_picture != null) widget.onDrawn();
  }

  void _checkAgain() {
    if (!_waiting) return;
    setState(() {
      _waiting = false;
      _asked = 0;
      _started = true; // This is a read-only check, not a new submission.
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
        widget.beta
            ? 'Создано ИИ Бета · примерный вид'
            : 'Создано ИИ · примерный вид',
      ),
      if (widget.house.photo case final photo?)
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
                        '${widget.beta ? 'Рисунок ИИ Бета' : 'Рисунок ИИ'}: ${widget.house.name}',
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
            : _waiting
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _stage != null
                            ? 'Рисунок ещё готовится'
                            : 'Рисунок пока недоступен',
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
