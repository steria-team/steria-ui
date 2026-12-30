import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/account/sign_in_prompt.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/illustration_story.dart';
import 'package:steriaf/ui/widgets/picture_viewer.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

/// The photo of a building with a switch to a drawing by an AI, or only the
/// drawing when there is no photo. The backend makes the drawing when somebody
/// wants to see it for the first time, which takes about a minute.
class HousePicture extends StatefulWidget {
  const HousePicture({
    super.key,
    required this.house,
    required this.height,
    this.heroTag,
    this.radius = BorderRadius.zero,
    this.topInset = 12,
    this.bottomInset = 12,
    this.overlap = 0,
    this.panel,
    this.drawingFirst = false,
  });

  final HouseData house;

  /// The height of the photo. A finished drawing takes more, because it is a
  /// square and must be seen whole.
  final double height;

  /// Set when the photo flies in from a card.
  final String? heroTag;
  final BorderRadius radius;

  /// Distances from the edges to the switch and to the label of a drawing.
  final double topInset;
  final double bottomInset;

  /// What follows the picture and hides [overlap] of its lower edge.
  final Widget? panel;
  final double overlap;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst;

  /// Whether there is, or may soon be, something to look at.
  static bool offered(HouseData house) =>
      house.photo != null ||
      house.illustration != null ||
      house.illustrationBeta != null;

  @override
  State<HousePicture> createState() => _HousePictureState();
}

enum _PictureChoice { photo, classic, beta }

class _HousePictureState extends State<HousePicture> {
  late String? _betaPath = widget.house.illustrationBeta;
  late _PictureChoice _choice =
      widget.house.photo != null && !widget.drawingFirst
      ? _PictureChoice.photo
      : widget.house.illustration != null
      ? _PictureChoice.classic
      : _betaPath != null
      ? _PictureChoice.beta
      : _PictureChoice.photo;

  final _drawn = <_PictureChoice>{};
  // Drawings cost money: mount one only after it has been selected. The
  // backend starts the pair together; GET/POST of the second variant is
  // independent and is needed only once the visitor actually chooses it.
  late final Set<_PictureChoice> _wanted = {_choice};
  bool _checkedBeta = false;

  // The bundled home cards predate beta and have no live JSON metadata.
  // Discover the optional path on the first selection of their drawing;
  // old/offline servers simply continue to offer the classic variant.
  Future<void> _discoverBeta() async {
    if (_checkedBeta ||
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
    if (_choice == _PictureChoice.classic) _discoverBeta();
  }

  bool get _showDrawing => _choice != _PictureChoice.photo;

  void _choose(_PictureChoice choice) {
    setState(() {
      _choice = choice;
      _wanted.add(choice);
    });
    if (choice == _PictureChoice.classic) _discoverBeta();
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
    final paths = <_PictureChoice, String>{
      if (widget.house.illustration case final classic?)
        _PictureChoice.classic: classic,
      if (_betaPath case final beta?) _PictureChoice.beta: beta,
    };
    final choices = [if (photo != null) _PictureChoice.photo, ...paths.keys];
    final image = ClipRRect(
      borderRadius: widget.radius,
      child: HouseImage(photo: photo, height: height),
    );
    return Stack(
      children: [
        if (widget.heroTag case final tag? when !_showDrawing)
          Hero(tag: tag, transitionOnUserGestures: true, child: image)
        else
          image,
        // Over the photo and not around it, so that the flight from a card
        // stays as it was.
        if (photo != null && !_showDrawing)
          Positioned.fill(
            child: _OpenPicture(
              image: houseImage(photo),
              label: 'Фото: ${widget.house.name}',
              caption: (_) => Center(
                child: GestureDetector(
                  onTap: () => launchUrl(photo.page),
                  child: Semantics(
                    link: true,
                    child: _Label('Фото: ${photo.credit}'),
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
                  beta: entry.key == _PictureChoice.beta,
                  height: height,
                  topInset: widget.topInset,
                  bottomInset: widget.bottomInset,
                  overlap: widget.overlap,
                  onDrawn: () => setState(() => _drawn.add(entry.key)),
                ),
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
                child: _Switch(
                  choices: choices,
                  selected: _choice,
                  onChanged: _choose,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Chooses between the photo and the available drawing variants.
class _Switch extends StatelessWidget {
  const _Switch({
    required this.choices,
    required this.selected,
    required this.onChanged,
  });

  final List<_PictureChoice> choices;
  final _PictureChoice selected;
  final ValueChanged<_PictureChoice> onChanged;

  String _title(_PictureChoice value) => switch (value) {
    _PictureChoice.photo => 'Фото',
    _PictureChoice.classic => 'ИИ',
    _PictureChoice.beta => 'ИИ Бета',
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors != null) {
      return GlassSurface(
        radius: 25,
        minTint: .75,
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in choices)
              Semantics(
                selected: value == selected,
                child: Pressable(
                  key: ValueKey('picture-choice-${value.name}'),
                  onTap: () => onChanged(value),
                  child: AnimatedContainer(
                    duration: GlassMotion.of(context, 220),
                    curve: GlassMotion.curve,
                    constraints: const BoxConstraints(
                      minWidth: 52,
                      minHeight: 44,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == selected
                          ? colors.fill
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Text(
                      _title(value),
                      style: TextStyle(
                        color: value == selected ? colors.accent : colors.label,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in choices)
              Semantics(
                button: true,
                selected: value == selected,
                child: InkWell(
                  key: ValueKey('picture-choice-${value.name}'),
                  onTap: () => onChanged(value),
                  borderRadius: BorderRadius.circular(19),
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    height: 38,
                    constraints: const BoxConstraints(minWidth: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == selected
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: Text(
                      _title(value),
                      style: TextStyle(
                        color: value == selected ? Colors.black : Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Illustration extends StatefulWidget {
  const _Illustration({
    super.key,
    required this.house,
    required this.beta,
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
  static const _attempts = 200;

  Timer? _timer;
  int _asked = 0;

  /// Null until the backend says that it is drawing.
  IllustrationStage? _stage;
  Uint8List? _picture;
  String? _problem;
  bool _signIn = false;
  bool _started = false;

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
      if (answer.status == IllustrationStatus.absent && mounted && !_started) {
        _started = true;
        answer = await _start();
      }
    } catch (_) {
      // The phone may have lost the network for a moment while waiting.
      answer = switch (_stage) {
        final stage? => IllustrationAnswer(
          IllustrationStatus.drawing,
          stage: stage,
        ),
        null => const IllustrationAnswer(IllustrationStatus.failed),
      };
    }
    if (!mounted) return;
    setState(() {
      switch (answer.status) {
        case IllustrationStatus.ready:
          _picture = answer.picture;
        case IllustrationStatus.drawing when _asked < _attempts:
          _stage = answer.stage;
          _timer = Timer(_pause, _ask);
        case IllustrationStatus.unknown:
          _problem = 'Рисунка пока нет';
        case IllustrationStatus.signIn:
          _signIn = true;
        case IllustrationStatus.visitorLimited:
          _problem = 'Ваши рисунки на сегодня закончились';
        case IllustrationStatus.limited:
          _problem = 'Новые рисунки появятся завтра';
        case IllustrationStatus.drawing ||
            IllustrationStatus.absent ||
            IllustrationStatus.failed:
          _problem = 'Рисунок не получился';
      }
    });
    if (_picture != null) widget.onDrawn();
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
