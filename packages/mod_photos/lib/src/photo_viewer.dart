import 'dart:async';
import 'dart:math' as math;

import 'package:aves_magnifier/aves_magnifier.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'compare_view.dart';
import 'grid_layout.dart';
import 'library.dart';
import 'photo_grid.dart';

/// Opens [pictures] at [index] over the whole window. [onShown] hears of every
/// picture you go to.
Future<void> openPhotoViewer(
  BuildContext context, {
  required PhotoLibrary library,
  required List<Picture> pictures,
  required int index,
  required Object Function(Picture picture) hero,
  ValueChanged<int>? onShown,
}) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, _) => PhotoViewer(
          library: library,
          pictures: pictures,
          index: index,
          hero: hero,
          onShown: onShown,
          opening: animation,
        ),
      ),
    );

/// The picture is contained in a page of its shape, and that can be enlarged
/// [closest] times. Twice tapping goes to [_twice].
const double _twice = 3;
const double closest = 10;

class PhotoViewer extends StatefulWidget {
  const PhotoViewer({
    super.key,
    required this.library,
    required this.pictures,
    required this.index,
    required this.hero,
    required this.opening,
    this.onShown,
  });

  final PhotoLibrary library;
  final List<Picture> pictures;
  final int index;
  final Object Function(Picture picture) hero;
  final Animation<double> opening;
  final ValueChanged<int>? onShown;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> with SingleTickerProviderStateMixin {
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  final _focus = FocusNode();

  bool _bare = false;
  bool _info = false;

  /// Pulled down by a finger, to close.
  final _pulled = ValueNotifier<double>(0);
  late final AnimationController _back =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  double _from = 0;

  /// The version shown instead of the one on top, by picture.
  final Map<String, PictureFile> _chosen = {};
  final Map<String, PictureDetails> _details = {};
  String? _problem;

  Picture get _picture => widget.pictures[_index];

  @override
  void initState() {
    super.initState();
    _back.addListener(() => _pulled.value = _from * (1 - Curves.easeOutCubic.transform(_back.value)));
    unawaited(_load());
  }

  @override
  void dispose() {
    _pages.dispose();
    _focus.dispose();
    _pulled.dispose();
    _back.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = _picture.id;
    // Not for every picture passed on the way.
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted || _picture.id != id || _details.containsKey(id)) return;
    try {
      final details = await widget.library.details(id);
      if (mounted) {
        setState(() {
          _details[id] = details;
          _problem = null;
        });
      }
    } on PhotosException catch (error) {
      if (mounted) setState(() => _problem = error.message);
    }
  }

  void _shown(int index) {
    setState(() => _index = index);
    widget.onShown?.call(index);
    unawaited(_load());
  }

  void _step(int by) {
    final to = _index + by;
    if (to < 0 || to >= widget.pictures.length) return;
    unawaited(
      _pages.animateToPage(to, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic),
    );
  }

  void _close() => Navigator.of(context).maybePop();

  void _pullEnd(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    if (_pulled.value > 110 || (_pulled.value > 20 && speed > 700)) {
      _close();
      return;
    }
    if (speed < -500 && _pulled.value <= 0) setState(() => _info = true);
    _from = _pulled.value;
    _back.forward(from: 0);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _step(-1);
      case LogicalKeyboardKey.arrowRight:
        _step(1);
      case LogicalKeyboardKey.keyI:
        setState(() => _info = !_info);
      case LogicalKeyboardKey.keyC:
        _compare();
      case LogicalKeyboardKey.escape:
        _close();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _compare() {
    final stack = _details[_picture.id]?.stack ?? const [];
    if (stack.length < 2) return;
    unawaited(
      openComparison(context, library: widget.library, files: stack, ratio: _picture.ratio),
    );
  }

  @override
  Widget build(BuildContext context) {
    final details = _details[_picture.id];
    final wide = MediaQuery.sizeOf(context).width >= HarrborTheme.desktopBreakpoint;
    final settings = MediaQuery.gestureSettingsOf(context);
    return PopScope(
      canPop: !_info,
      onPopInvokedWithResult: (gone, _) {
        if (!gone) setState(() => _info = false);
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
          fit: StackFit.expand,
          children: [
            // Black behind the picture, thinner while it is pulled away.
            FadeTransition(
              opacity: widget.opening,
              child: ValueListenableBuilder<double>(
                valueListenable: _pulled,
                builder: (_, pulled, __) => ColoredBox(
                  color: Colors.black.withValues(alpha: 1 - (pulled.abs() / 500).clamp(0.0, 0.7)),
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus},
              onVerticalDragStart: (_) => _back.stop(),
              onVerticalDragUpdate: (d) => _pulled.value = math.max(0, _pulled.value + d.delta.dy),
              onVerticalDragEnd: _pullEnd,
              child: ValueListenableBuilder<double>(
                valueListenable: _pulled,
                builder: (_, pulled, child) => Transform.translate(
                  offset: Offset(0, pulled),
                  child: Transform.scale(
                    scale: 1 - (pulled / 1600).clamp(0.0, 0.3),
                    child: child,
                  ),
                ),
                child: MagnifierGestureDetectorScope(
                  axis: const [Axis.horizontal, Axis.vertical],
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      scrollbars: false,
                      dragDevices: PointerDeviceKind.values.toSet(),
                    ),
                    child: PageView.builder(
                      key: const ValueKey('photo_pages'),
                      controller: _pages,
                      // Gives the zoom the first say.
                      physics: MagnifierScrollerPhysics(
                        gestureSettings: settings,
                        parent: const BouncingScrollPhysics(),
                      ),
                      // The pictures beside it are ready before you swipe.
                      allowImplicitScrolling: true,
                      onPageChanged: _shown,
                      itemCount: widget.pictures.length,
                      itemBuilder: (context, n) {
                        final picture = widget.pictures[n];
                        final version = _chosen[picture.id];
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: _PicturePage(
                            key: ValueKey('page_${picture.id}'),
                            library: widget.library,
                            id: version?.id ?? picture.id,
                            version: version?.version ?? picture.version,
                            ratio: version?.ratio ?? picture.ratio,
                            isVideo: picture.isVideo,
                            hero: n == _index ? widget.hero(picture) : null,
                            isCurrent: n == _index,
                            onTap: () => setState(() => _bare = !_bare),
                            onStep: _step,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            _Controls(
              visible: !_bare,
              opening: widget.opening,
              pulled: _pulled,
              top: _topBar(details),
              bottom: (details?.stack.length ?? 0) > 1 ? _versions(details!) : null,
            ),
            _InfoPanel(
              visible: _info,
              wide: wide,
              details: details,
              problem: _problem,
              shown: _chosen[_picture.id]?.id ?? _picture.id,
              onClose: () => setState(() => _info = false),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _topBar(PictureDetails? details) => Row(
        children: [
          HarrborIconButton(
            key: const ValueKey('photo_back'),
            icon: Icons.arrow_back_rounded,
            label: 'Back',
            onPressed: _close,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${dayOf(_picture.when)}, ${timeOf(_picture.when)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
          if (_picture.stack > 1)
            HarrborIconButton(
              key: const ValueKey('photo_compare'),
              icon: Icons.compare_rounded,
              label: 'Compare',
              onPressed: details == null ? null : _compare,
            ),
          HarrborIconButton(
            key: const ValueKey('photo_info'),
            icon: Icons.info_outline_rounded,
            label: 'Info',
            onPressed: () => setState(() => _info = true),
          ),
        ],
      );

  Widget _versions(PictureDetails details) {
    final shown = _chosen[_picture.id]?.id ?? _picture.id;
    return VersionStrip(
      library: widget.library,
      files: details.stack,
      ratio: _picture.ratio,
      isChosen: (file) => file.id == shown,
      onTap: (file) => setState(() => _chosen[_picture.id] = file),
    );
  }
}

/// Small pictures of the versions in a stack.
class VersionStrip extends StatelessWidget {
  const VersionStrip({
    super.key,
    required this.library,
    required this.files,
    required this.ratio,
    required this.isChosen,
    required this.onTap,
    this.mark,
  });

  final PhotoLibrary library;
  final List<PictureFile> files;
  final double ratio;
  final bool Function(PictureFile file) isChosen;
  final ValueChanged<PictureFile> onTap;

  /// A letter on it, or null.
  final String? Function(PictureFile file)? mark;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          for (final file in files)
            Semantics(
              button: true,
              selected: isChosen(file),
              label: file.name,
              child: GestureDetector(
                key: ValueKey('version_${file.id}'),
                onTap: () => onTap(file),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 58 * ratio.clamp(0.6, 1.6),
                  height: 58,
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(t.radiusSm),
                    border: Border.all(
                      color: isChosen(file) ? t.accent : Colors.white.withAlpha(60),
                      width: isChosen(file) ? 2.5 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(t.radiusSm),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LayeredPicture(
                        library: library,
                        id: file.id,
                        version: file.version,
                        size: PictureSize.small,
                        fit: BoxFit.cover,
                      ),
                      if (mark?.call(file) case final letter?)
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Container(
                            margin: const EdgeInsets.all(4),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: ShapeDecoration(
                              color: t.accent,
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              letter,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The size of the page of a picture: drawn once as large as [_twice] times
/// its place on the screen, which is where tapping twice goes.
Size magnifiedSize(BuildContext context, Size view, double ratio) =>
    applyBoxFit(BoxFit.contain, Size(ratio, 1), view).destination *
    (_twice * MediaQuery.devicePixelRatioOf(context));

ScaleState twiceTapped(ScaleState now) =>
    now == ScaleState.initial ? ScaleState.originalSize : ScaleState.initial;

/// Zooms with the mouse wheel, towards the pointer.
void zoomWithWheel(AvesMagnifierController controller, PointerSignalEvent event, Size view) {
  if (event is! PointerScrollEvent) return;
  GestureBinding.instance.pointerSignalResolver.register(event, (_) {
    final edges = controller.scaleBoundaries;
    final now = controller.scale;
    if (edges == null || now == null) return;
    final next = edges
        .clampScale(now * math.exp(-event.scrollDelta.dy / 380))
        .clamp(edges.initialScale, double.infinity)
        .toDouble();
    if (next == now) return;
    final fromCentre = event.localPosition - view.center(Offset.zero);
    final position = fromCentre - (fromCentre - controller.position) * (next / now);
    controller
      ..setScaleState(
        next > edges.initialScale ? ScaleState.zoomedIn : ScaleState.initial,
        ChangeSource.internal,
      )
      ..update(
        position: edges.clampPosition(position: position, scale: next),
        scale: next,
        source: ChangeSource.internal,
      );
  });
}

class _PicturePage extends StatefulWidget {
  const _PicturePage({
    super.key,
    required this.library,
    required this.id,
    required this.version,
    required this.ratio,
    required this.isVideo,
    required this.hero,
    required this.isCurrent,
    required this.onTap,
    required this.onStep,
  });

  final PhotoLibrary library;
  final String id;
  final String version;
  final double ratio;
  final bool isVideo;
  final Object? hero;
  final bool isCurrent;
  final VoidCallback onTap;
  final ValueChanged<int> onStep;

  @override
  State<_PicturePage> createState() => _PicturePageState();
}

class _PicturePageState extends State<_PicturePage> {
  final _zoom = AvesMagnifierController();
  late final StreamSubscription<MagnifierState> _watch;
  bool _close = false;

  @override
  void initState() {
    super.initState();
    _watch = _zoom.stateStream.listen((state) {
      final usual = _zoom.scaleBoundaries?.initialScale;
      if (_close || usual == null || (state.scale ?? 0) < usual * 1.15) return;
      setState(() => _close = true);
    });
  }

  @override
  void didUpdateWidget(_PicturePage old) {
    super.didUpdateWidget(old);
    // The next picture starts whole again.
    if (old.isCurrent && !widget.isCurrent) {
      _zoom.setScaleState(ScaleState.initial, ChangeSource.internal);
      final whole = _zoom.scaleBoundaries?.initialScale;
      if (whole != null) {
        _zoom.update(position: Offset.zero, scale: whole, source: ChangeSource.internal);
      }
      _close = false;
    }
  }

  @override
  void dispose() {
    unawaited(_watch.cancel());
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, space) {
          final view = space.biggest;
          final size = magnifiedSize(context, view, widget.ratio);
          Widget picture = LayeredPicture(
            library: widget.library,
            id: widget.id,
            version: widget.version,
            size: PictureSize.screen,
            also: _close ? PictureSize.large : null,
          );
          if (widget.isVideo) {
            picture = Stack(
              fit: StackFit.expand,
              children: [
                picture,
                FractionallySizedBox(
                  widthFactor: 0.2,
                  heightFactor: 0.2,
                  child: FittedBox(
                    child: Icon(Icons.play_circle_fill_rounded, color: Colors.white.withAlpha(220)),
                  ),
                ),
              ],
            );
          }
          if (widget.hero case final tag?) {
            picture = Hero(
              tag: tag,
              // Flies as a plain picture, cut like its place in the grid.
              flightShuttleBuilder: (_, __, ___, ____, _____) => LayeredPicture(
                library: widget.library,
                id: widget.id,
                version: widget.version,
                size: PictureSize.screen,
                fit: BoxFit.cover,
              ),
              child: picture,
            );
          }
          return Listener(
            onPointerSignal: (event) => zoomWithWheel(_zoom, event, view),
            child: AvesMagnifier(
              controller: _zoom,
              contentSize: size,
              maxScale: const ScaleLevel(ref: ScaleReference.contained, factor: closest),
              minScale: const ScaleLevel(ref: ScaleReference.contained),
              scaleStateCycle: twiceTapped,
              onTap: (_, __, ___, ____) => widget.onTap(),
              onFling: (direction) {
                if (direction == AxisDirection.left) widget.onStep(-1);
                if (direction == AxisDirection.right) widget.onStep(1);
              },
              child: picture,
            ),
          );
        },
      );
}

/// The bars above and below the picture.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.visible,
    required this.opening,
    required this.pulled,
    required this.top,
    required this.bottom,
  });

  final bool visible;
  final Animation<double> opening;
  final ValueNotifier<double> pulled;
  final Widget top;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final edges = MediaQuery.paddingOf(context);
    Widget shade({required bool up, required Widget child}) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: up ? Alignment.topCenter : Alignment.bottomCenter,
              end: up ? Alignment.bottomCenter : Alignment.topCenter,
              colors: [Colors.black.withAlpha(150), Colors.transparent],
            ),
          ),
          child: child,
        );
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 160),
        child: ValueListenableBuilder<double>(
          valueListenable: pulled,
          builder: (_, pulled, child) => Opacity(
            opacity: (1 - pulled / 80).clamp(0.0, 1.0),
            child: child,
          ),
          child: FadeTransition(
            opacity: opening,
            child: Column(
              children: [
                shade(
                  up: true,
                  // Clear of the top edge, where Windows' buttons come up.
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8, math.max(edges.top, 8) + 4, 8, 22),
                    child: top,
                  ),
                ),
                const Spacer(),
                if (bottom != null)
                  shade(
                    up: false,
                    child: Container(
                      width: double.infinity,
                      alignment: Alignment.center,
                      padding: EdgeInsets.fromLTRB(12, 26, 12, edges.bottom + 14),
                      child: bottom,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What is known about the picture: from below on a phone, beside it on a PC.
class _InfoPanel extends StatelessWidget {
  const _InfoPanel({
    required this.visible,
    required this.wide,
    required this.details,
    required this.problem,
    required this.shown,
    required this.onClose,
  });

  final bool visible;
  final bool wide;
  final PictureDetails? details;
  final String? problem;
  final String shown;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final edges = MediaQuery.paddingOf(context);
    final d = details;
    final file = d == null
        ? null
        : d.stack.where((f) => f.id == shown).firstOrNull ?? d.file;
    Widget line(IconData icon, String title, [String? about]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 19, color: t.textMuted),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(color: t.textTitle, fontSize: 14)),
                    if (about != null && about.isNotEmpty)
                      Text(about, style: TextStyle(color: t.textMuted, fontSize: 12.5, height: 1.5)),
                  ],
                ),
              ),
            ],
          ),
        );
    final panel = GestureDetector(
      onVerticalDragEnd: wide
          ? null
          : (d) {
              if ((d.primaryVelocity ?? 0) > 200) onClose();
            },
      child: HarrborPanel(
        key: const ValueKey('photo_info_panel'),
        title: 'Info',
        onClose: onClose,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: d == null || file == null
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    problem ?? 'Loading',
                    style: TextStyle(color: t.textMuted, fontSize: 13.5),
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    line(Icons.image_outlined, file.name, file.facts),
                    line(Icons.schedule_rounded, dayOf(d.when), timeOf(d.when)),
                    if (d.albums.isNotEmpty)
                      line(Icons.photo_album_outlined, d.albums.join(', ')),
                    if (d.camera.isNotEmpty) line(Icons.photo_camera_outlined, d.camera),
                    if (d.place.isNotEmpty) line(Icons.place_outlined, d.place),
                    if (d.about.isNotEmpty) line(Icons.notes_rounded, d.about),
                  ],
                ),
        ),
      ),
    );
    return Align(
      alignment: wide ? Alignment.topRight : Alignment.bottomCenter,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : (wide ? const Offset(1.1, 0) : const Offset(0, 1.1)),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Padding(
            padding: wide
                ? const EdgeInsets.fromLTRB(0, 72, 18, 18)
                : EdgeInsets.fromLTRB(10, 0, 10, edges.bottom + 10),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 360 : 560),
              child: ExcludeSemantics(excluding: !visible, child: panel),
            ),
          ),
        ),
      ),
    );
  }
}
