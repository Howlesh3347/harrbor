import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'photo_grid.dart';
import 'photos_prefs.dart';

/// Shows [pictures] one after the other, from [start] on. Videos are left out.
Future<void> openSlideshow(
  BuildContext context, {
  required PhotoLibrary library,
  required PhotosPrefs prefs,
  required List<Picture> pictures,
  String? start,
}) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) => FadeTransition(
          opacity: animation,
          child: Slideshow(library: library, prefs: prefs, pictures: pictures, start: start),
        ),
      ),
    );

class Slideshow extends StatefulWidget {
  const Slideshow({
    super.key,
    required this.library,
    required this.prefs,
    required this.pictures,
    this.start,
  });

  final PhotoLibrary library;
  final PhotosPrefs prefs;
  final List<Picture> pictures;
  final String? start;

  @override
  State<Slideshow> createState() => _SlideshowState();
}

class _SlideshowState extends State<Slideshow> {
  late final List<Picture> _all = _order();
  int _at = 0;
  Timer? _next;
  bool _playing = true;
  bool _buttons = false;

  PhotosPrefs get _prefs => widget.prefs;

  List<Picture> _order() {
    final all = [for (final p in widget.pictures) if (!p.isVideo) p];
    if (_prefs.slideShuffle) all.shuffle();
    final first = all.indexWhere((p) => p.id == widget.start);
    if (first <= 0) return all;
    // Mixed: only the first one is fixed. Else it goes on from there.
    if (_prefs.slideShuffle) return [all[first], ...all.take(first), ...all.skip(first + 1)];
    return _prefs.slideRepeat ? [...all.skip(first), ...all.take(first)] : all.sublist(first);
  }

  @override
  void initState() {
    super.initState();
    unawaited(ScreenHold.keep(awake: true));
    WidgetsBinding.instance.addPostFrameCallback((_) => _wait());
  }

  @override
  void dispose() {
    _next?.cancel();
    unawaited(ScreenHold.keep(awake: false));
    super.dispose();
  }

  PictureImage _image(Picture p) => PictureImage(
        widget.library,
        p.id,
        p.version,
        MediaQuery.sizeOf(context).longestSide * MediaQuery.devicePixelRatioOf(context) > 1500
            ? PictureSize.large
            : PictureSize.screen,
      );

  void _wait() {
    _next?.cancel();
    if (!mounted || !_playing || _all.length < 2) return;
    // The next one is ready before its turn, or its turn waits for it.
    final ready = precacheImage(_image(_all[(_at + 1) % _all.length]), context, onError: (_, __) {});
    _next = Timer(Duration(seconds: _prefs.slideSeconds), () async {
      await ready.timeout(const Duration(seconds: 20), onTimeout: () {});
      if (mounted && _playing) _go(1);
    });
  }

  void _go(int by) {
    final to = _at + by;
    if (to >= _all.length && !_prefs.slideRepeat) {
      Navigator.of(context).maybePop();
      return;
    }
    ScreenHold.stay();
    setState(() => _at = to % _all.length);
    _wait();
  }

  void _toggle() {
    setState(() => _playing = !_playing);
    _wait();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _go(-1);
      case LogicalKeyboardKey.arrowRight:
        _go(1);
      case LogicalKeyboardKey.space:
        _toggle();
      case LogicalKeyboardKey.escape:
        Navigator.of(context).maybePop();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (_all.isEmpty) return const ColoredBox(color: Colors.black);
    final picture = _all[_at];
    final fit = _prefs.slideFill ? BoxFit.cover : BoxFit.contain;
    Widget shown = SizedBox.expand(
      key: ValueKey('slide_${picture.id}_$_at'),
      child: FittedBox(
        fit: fit,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: 1000 * picture.ratio,
          height: 1000,
          child: LayeredPicture(
            library: widget.library,
            id: picture.id,
            version: picture.version,
            size: _image(picture).size,
          ),
        ),
      ),
    );
    if (_prefs.slideChange == SlideChange.zoom) {
      shown = _SlowZoom(
        key: ValueKey('zoom_${picture.id}_$_at'),
        // Longer than it is shown, so it never stands still.
        length: Duration(seconds: _prefs.slideSeconds + 2),
        out: _at.isOdd,
        child: shown,
      );
    }
    final top = math.max(MediaQuery.paddingOf(context).top, 8.0) + 4;
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Material(
        color: Colors.black,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _buttons = !_buttons),
          onHorizontalDragEnd: (d) {
            final speed = d.primaryVelocity ?? 0;
            if (speed.abs() > 200) _go(speed < 0 ? 1 : -1);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: _prefs.slideChange == SlideChange.none
                    ? Duration.zero
                    : const Duration(milliseconds: 700),
                child: shown,
              ),
              if (_buttons)
                Positioned(
                  top: top,
                  left: 8,
                  child: Row(
                    spacing: 8,
                    children: [
                      HarrborIconButton(
                        key: const ValueKey('slides_back'),
                        icon: Icons.arrow_back_rounded,
                        label: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      HarrborIconButton(
                        key: const ValueKey('slides_play'),
                        icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        label: _playing ? 'Pause' : 'Play',
                        onPressed: _toggle,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlowZoom extends StatefulWidget {
  const _SlowZoom({super.key, required this.length, required this.out, required this.child});

  final Duration length;
  final bool out;
  final Widget child;

  @override
  State<_SlowZoom> createState() => _SlowZoomState();
}

class _SlowZoomState extends State<_SlowZoom> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: widget.length)..forward();

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: _run.drive(
          Tween(begin: widget.out ? 1.14 : 1.0, end: widget.out ? 1.0 : 1.14),
        ),
        filterQuality: FilterQuality.medium,
        child: widget.child,
      );
}
