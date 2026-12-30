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
      house.photo != null || house.illustration != null;

  @override
  State<HousePicture> createState() => _HousePictureState();
}

class _HousePictureState extends State<HousePicture> {
  late bool _showDrawing =
      widget.house.photo == null ||
      (widget.drawingFirst && widget.house.illustration != null);
  bool _drawn = false;

  /// A drawing costs money, so it starts only when somebody wants to see it.
  /// Then it stays, for quick switching.
  late bool _wantDrawing = _showDrawing;

  void _choose(bool drawing) => setState(() {
    _showDrawing = drawing;
    _wantDrawing |= drawing;
  });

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
          end: _showDrawing && _drawn
              ? math.max(whole, widget.height)
              : widget.height,
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 400),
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
    final illustration = widget.house.illustration;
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
        if (illustration != null && _wantDrawing)
          Visibility(
            visible: _showDrawing,
            maintainState: true,
            child: ClipRRect(
              borderRadius: widget.radius,
              child: _Illustration(
                house: widget.house,
                path: illustration,
                height: height,
                topInset: widget.topInset,
                bottomInset: widget.bottomInset,
                overlap: widget.overlap,
                onDrawn: () => setState(() => _drawn = true),
              ),
            ),
          ),
        if (photo != null && illustration != null)
          Positioned(
            top: widget.topInset,
            right: 16 + MediaQuery.paddingOf(context).right,
            child: _Switch(drawing: _showDrawing, onChanged: _choose),
          ),
      ],
    );
  }
}

/// Chooses between the photo and the drawing.
class _Switch extends StatelessWidget {
  const _Switch({required this.drawing, required this.onChanged});

  final bool drawing;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black54,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, text) in const [(false, 'Фото'), (true, 'ИИ')])
            Semantics(
              button: true,
              selected: value == drawing,
              child: InkWell(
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
                    color: value == drawing
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0),
                    borderRadius: BorderRadius.circular(19),
                  ),
                  child: Text(
                    text,
                    style: TextStyle(
                      color: value == drawing ? Colors.black : Colors.white,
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

class _Illustration extends StatefulWidget {
  const _Illustration({
    required this.house,
    required this.path,
    required this.height,
    required this.topInset,
    required this.bottomInset,
    required this.overlap,
    required this.onDrawn,
  });

  final HouseData house;
  final String path;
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
      if (answer.status == IllustrationStatus.absent && mounted) {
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
      const _Label('Создано ИИ · примерный вид'),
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
                    label: 'Рисунок ИИ: ${widget.house.name}',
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
        onTap: () => showPicture(
          context,
          image: image,
          label: label,
          caption: caption,
        ),
      ),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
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
