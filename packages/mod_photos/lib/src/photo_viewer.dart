import 'dart:async';
import 'dart:math' as math;

import 'package:aves_magnifier/aves_magnifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:harrbor_media/harrbor_media.dart';
import 'package:material_ui/material_ui.dart';

import 'compare_view.dart';
import 'grid_layout.dart';
import 'library.dart';
import 'photo_actions.dart';
import 'photo_grid.dart';
import 'photos_prefs.dart';
import 'sharp_parts.dart';
import 'slideshow.dart';

/// Opens [pictures] at [index] over the whole window, and keeps to them when they
/// change. [onShown] hears of every picture you go to.
Future<void> openPhotoViewer(
  BuildContext context, {
  required PhotoActions actions,
  required ValueListenable<List<Picture>> pictures,
  required int index,
  required Object Function(Picture picture) hero,
  Album? album,
  ValueChanged<int>? onShown,
}) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, _) => PhotoViewer(
          actions: actions,
          album: album,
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
const double closest = 14;

/// Where videos were stopped, until Harrbor is closed.
final Map<String, Duration> stoppedAt = {};

class PhotoViewer extends StatefulWidget {
  const PhotoViewer({
    super.key,
    required this.actions,
    required this.pictures,
    required this.index,
    required this.hero,
    required this.opening,
    this.album,
    this.onShown,
  });

  final PhotoActions actions;
  final ValueListenable<List<Picture>> pictures;

  /// Where they are shown from, if not from all.
  final Album? album;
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

  late bool _bare = !_prefs.showButtons;

  /// The video that plays, by its picture. It has buttons of its own.
  String? _playing;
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

  PhotoLibrary get _library => widget.actions.library;
  PhotoActions get _do => widget.actions;
  PhotosPrefs get _prefs => widget.actions.prefs;
  late List<Picture> _pictures = widget.pictures.value;

  /// Pictures that may take the place of the one shown, when that is gone.
  Set<String> _related = const {};
  Timer? _later;

  Picture get _picture => _pictures[_index];

  /// The version on screen.
  String get _shownId => _chosen[_picture.id]?.id ?? _picture.id;
  String get _shownVersion => _chosen[_picture.id]?.version ?? _picture.version;

  @override
  void initState() {
    super.initState();
    _back.addListener(() => _pulled.value = _from * (1 - Curves.easeOutCubic.transform(_back.value)));
    widget.pictures.addListener(_changed);
    _hold();
    if (_prefs.videoAuto && _picture.isVideo && !_inTrash) _playing = _picture.id;
    unawaited(_load());
  }

  void _hold([double? brightness]) => unawaited(
        ScreenHold.keep(awake: _prefs.awake, brightness: brightness ?? (_prefs.bright ? 1 : null)),
      );

  /// The list is another one: stays at the same picture, or what came of it.
  void _changed() {
    if (!mounted) return;
    // Not in the middle of a swipe.
    if (_pages.hasClients && _pages.position.isScrollingNotifier.value) {
      _later?.cancel();
      _later = Timer(const Duration(milliseconds: 300), _changed);
      return;
    }
    final now = widget.pictures.value;
    if (identical(now, _pictures)) return;
    if (now.isEmpty) {
      Navigator.of(context).popUntil((route) => route == ModalRoute.of(context));
      Navigator.of(context).pop();
      return;
    }
    final before = _picture;
    final stack = {for (final f in _details[before.id]?.stack ?? const <PictureFile>[]) f.id};
    var index = now.indexWhere((p) => p.id == _shownId);
    if (index < 0) index = now.indexWhere((p) => p.id == before.id);
    if (index < 0) index = now.indexWhere((p) => stack.contains(p.id) || _related.contains(p.id));
    if (index < 0) index = math.min(_index, now.length - 1);
    final chosen = _chosen[before.id];
    setState(() {
      _pictures = now;
      _index = index;
      _details.clear();
      _chosen.clear();
      // Still the version you were looking at, if it is in there.
      if (chosen != null && now[index].stack > 1 && now[index].id != chosen.id) {
        _chosen[now[index].id] = chosen;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients && _pages.page?.round() != _index) _pages.jumpToPage(_index);
    });
    widget.onShown?.call(index);
    unawaited(_load());
  }

  @override
  void dispose() {
    _later?.cancel();
    unawaited(ScreenHold.keep());
    widget.pictures.removeListener(_changed);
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
      final details = await _library.details(id);
      if (mounted) {
        setState(() {
          _details[id] = details;
          // Taken out of the stack a moment ago.
          if (!details.stack.any((f) => f.id == _chosen[id]?.id)) _chosen.remove(id);
          _problem = null;
        });
      }
    } on PhotosException catch (error) {
      if (mounted) setState(() => _problem = error.message);
    }
  }

  void _shown(int index) {
    setState(() {
      _index = index;
      _playing = _prefs.videoAuto && _picture.isVideo && !_inTrash ? _picture.id : null;
    });
    widget.onShown?.call(index);
    unawaited(_load());
  }

  void _step(int by) {
    final to = _index + by;
    if (to < 0 || to >= _pictures.length) return;
    unawaited(
      _pages.animateToPage(to, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic),
    );
  }

  void _tapped(Alignment at) {
    if (_picture.isVideo) {
      setState(() => _playing = _picture.id);
    } else if (_prefs.tapEdges && _atSide(at)) {
      _step(at.x < 0.5 ? -1 : 1);
    } else {
      setState(() => _bare = !_bare);
    }
  }

  /// Plays in place of the picture, with the player's own buttons.
  Widget _video(Picture picture) {
    final video = _library.video(picture.id, original: _prefs.videoOriginal);
    return HarrborMediaView(
      key: ValueKey('video_${picture.id}'),
      url: video.url,
      headers: video.headers,
      start: _prefs.videoResume ? stoppedAt[picture.id] ?? Duration.zero : Duration.zero,
      muted: _prefs.videoMuted,
      loop: switch (_prefs.videoLoop) {
        VideoLoop.never => false,
        VideoLoop.short => picture.seconds > 0 && picture.seconds <= 30,
        VideoLoop.always => true,
      },
      leading: [
        HarrborIconButton(
          key: const ValueKey('video_back'),
          icon: Icons.arrow_back_rounded,
          label: 'Back',
          onPressed: _close,
        ),
      ],
      trailing: [
        const SizedBox(width: 8),
        HarrborIconButton(
          key: const ValueKey('video_stop'),
          icon: Icons.more_horiz_rounded,
          label: 'Share, delete and more',
          onPressed: () => setState(() {
            _playing = null;
            _bare = false;
          }),
        ),
      ],
      onVolumeSwipe: _prefs.videoSwipe,
      onBrightness: _prefs.videoSwipe ? _hold : null,
      onSwipe: _step,
      onLeft: (at, length) {
        // Not for one that is as good as over, or has hardly begun.
        if (at.inSeconds > 5 && length - at > const Duration(seconds: 5)) {
          stoppedAt[picture.id] = at;
        } else {
          stoppedAt.remove(picture.id);
        }
      },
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
      case LogicalKeyboardKey.delete:
        unawaited(_delete());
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
      openComparison(context, library: _library, files: stack, ratio: _picture.ratio),
    );
  }

  bool get _inTrash => widget.album == Album.trash;

  Future<void> _delete() async {
    if (_inTrash) {
      await _do.deleteForGood([_picture.id]);
      return;
    }
    final stack = _details[_picture.id]?.stack ?? const <PictureFile>[];
    final id = _shownId;
    var whole = true;
    if (_picture.stack > 1) {
      final chosen = await showHarrborDialog<bool?>(
        context: context,
        title: 'Delete which?',
        message: 'This picture has ${_picture.stack} versions.',
        actions: [
          const HarrborDialogAction(label: 'Cancel', result: null),
          const HarrborDialogAction(label: 'Only this version', result: false),
          HarrborDialogAction(
            label: 'All ${_picture.stack} versions',
            result: true,
            variant: HarrborButtonVariant.destructive,
          ),
        ],
      );
      if (chosen == null || !mounted) return;
      whole = chosen;
    }
    _related = whole ? const {} : {for (final f in stack) if (f.id != id) f.id};
    await _do.trash([id], whole: whole);
  }

  void _more(BuildContext button) {
    final box = button.findRenderObject()! as RenderBox;
    final shown = (id: _shownId, version: _shownVersion);
    final stacked = _picture.stack > 1;
    final album = widget.album;
    _related = {for (final f in _details[_picture.id]?.stack ?? const <PictureFile>[]) f.id};
    unawaited(
      showHarrborMenu(
        context,
        position: box.localToGlobal(box.size.bottomLeft(Offset.zero)),
        items: [
          HarrborMenuItem(
            label: 'Slideshow',
            icon: Icons.slideshow_rounded,
            onSelected: () => unawaited(
              openSlideshow(
                context,
                library: _library,
                prefs: _prefs,
                pictures: _pictures,
                start: _picture.id,
              ).then((_) => _hold()),
            ),
          ),
          if (_do.canShare)
            HarrborMenuItem(
              label: 'Save to this phone',
              icon: Icons.download_rounded,
              onSelected: () => unawaited(_do.send([shown], keep: true)),
            ),
          if (!_picture.isVideo)
            HarrborMenuItem(
            label: _do.canShare ? 'Share as a smaller JPEG' : 'Save as a smaller JPEG',
            icon: Icons.photo_size_select_large_rounded,
            onSelected: () => unawaited(_do.send([shown], jpeg: true)),
          ),
          if (stacked && _shownId != _picture.id)
            HarrborMenuItem(
              label: 'Put on top',
              icon: Icons.vertical_align_top_rounded,
              onSelected: () => unawaited(_do.putOnTop(shown.id)),
            ),
          if (_picture.stack > 2)
            HarrborMenuItem(
              label: 'Take out of the stack',
              icon: Icons.filter_none_rounded,
              onSelected: () => unawaited(_do.unstack(shown.id, only: true)),
            ),
          if (stacked)
            HarrborMenuItem(
              label: 'Take the stack apart',
              icon: Icons.layers_clear_outlined,
              onSelected: () => unawaited(_do.unstack(_picture.id)),
            ),
          if (album != null && album.isYours)
            HarrborMenuItem(
              label: 'Take out of ${album.name}',
              icon: Icons.photo_album_outlined,
              onSelected: () => unawaited(_do.takeOutOfAlbum(album, [_picture.id])),
            ),
        ],
      ),
    );
  }

  /// What can be done with the picture.
  Widget _bar() {
    final shown = (id: _shownId, version: _shownVersion);
    final favourite = _picture.favourite;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 10,
      children: _inTrash
          ? [
              HarrborIconButton(
                key: const ValueKey('photo_restore'),
                icon: Icons.restore_from_trash_outlined,
                label: 'Restore',
                onPressed: () => unawaited(_do.restore([_picture.id])),
              ),
              HarrborIconButton(
                key: const ValueKey('photo_delete'),
                icon: Icons.delete_forever_outlined,
                label: 'Delete for good',
                onPressed: () => unawaited(_delete()),
              ),
            ]
          : [
              HarrborIconButton(
                key: const ValueKey('photo_send'),
                icon: _do.canShare ? Icons.share_outlined : Icons.download_rounded,
                label: _do.canShare ? 'Share' : 'Save to Downloads',
                onPressed: () => unawaited(_do.send([shown])),
              ),
              HarrborIconButton(
                key: const ValueKey('photo_favourite'),
                icon: favourite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                label: favourite ? 'Not a favourite' : 'Favourite',
                onPressed: () => unawaited(_do.favourite([_picture.id], on: !favourite)),
              ),
              HarrborIconButton(
                key: const ValueKey('photo_album'),
                icon: Icons.add_photo_alternate_outlined,
                label: 'Add to album',
                onPressed: () => unawaited(_do.addToAlbum([_picture.id])),
              ),
              HarrborIconButton(
                key: const ValueKey('photo_automate'),
                icon: Icons.auto_awesome_outlined,
                label: 'Automate',
                onPressed: _picture.isVideo
                    ? null
                    : () => unawaited(
                          _do.automate(
                            [shown.id],
                            // A version you chose yourself is the one meant.
                            whole: !_chosen.containsKey(_picture.id),
                            inside: widget.album,
                          ),
                        ),
              ),
              HarrborIconButton(
                key: const ValueKey('photo_delete'),
                icon: Icons.delete_outline_rounded,
                label: 'Delete',
                onPressed: () => unawaited(_delete()),
              ),
            ],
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
                  color: switch (_prefs.background) {
                    ViewerBackground.black => Colors.black,
                    ViewerBackground.white => Colors.white,
                    ViewerBackground.harrbor => HarrborTheme.tokensOf(context).canvas,
                  }.withValues(alpha: 1 - (pulled.abs() / 500).clamp(0.0, 0.7)),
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
                      itemCount: _pictures.length,
                      itemBuilder: (context, n) {
                        final picture = _pictures[n];
                        final file = n == _index ? _shownFile() : null;
                        final version = _chosen[picture.id];
                        if (picture.id == _playing) return _video(picture);
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: _PicturePage(
                            key: ValueKey('page_${picture.id}'),
                            library: _library,
                            file: file,
                            id: version?.id ?? picture.id,
                            version: version?.version ?? picture.version,
                            ratio: version?.ratio ?? picture.ratio,
                            isVideo: picture.isVideo,
                            hero: n == _index ? widget.hero(picture) : null,
                            isCurrent: n == _index,
                            onTap: _tapped,
                            tapsAtSides: _prefs.tapEdges,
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
              visible: !_bare && _playing == null,
              opening: widget.opening,
              pulled: _pulled,
              top: _topBar(details),
              bottom: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  if ((details?.stack.length ?? 0) > 1) _versions(details!),
                  _bar(),
                ],
              ),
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

  /// What is known about the file on screen.
  PictureFile? _shownFile() {
    final d = _details[_picture.id];
    if (d == null) return null;
    return d.stack.where((f) => f.id == _shownId).firstOrNull ?? d.file;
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${shortDayOf(_picture.when)}, ${timeOf(_picture.when)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (_prefs.showFacts)
                  if (_shownFile() case final file?)
                    Text(
                      '${file.name}, ${file.facts}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withAlpha(190), fontSize: 12),
                    ),
              ],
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
          if (!_inTrash)
            Builder(
              builder: (button) => HarrborIconButton(
                key: const ValueKey('photo_more'),
                icon: Icons.more_vert_rounded,
                label: 'More',
                onPressed: () => _more(button),
              ),
            ),
        ],
      );

  Widget _versions(PictureDetails details) {
    final shown = _chosen[_picture.id]?.id ?? _picture.id;
    return VersionStrip(
      library: _library,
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

/// [at] counts from 0 to 1 from the top left, unlike other alignments.
bool _atSide(Alignment at) => at.x < 0.2 || at.x > 0.8;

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
    required this.file,
    required this.ratio,
    required this.isVideo,
    required this.hero,
    required this.isCurrent,
    required this.onTap,
    required this.onStep,
    required this.tapsAtSides,
  });

  /// Tapping quickly at the sides goes on quickly instead of zooming.
  final bool tapsAtSides;
  final PhotoLibrary library;
  final String id;
  final String version;

  /// Once it is known, and only of the picture on screen.
  final PictureFile? file;
  final double ratio;
  final bool isVideo;
  final Object? hero;
  final bool isCurrent;
  final ValueChanged<Alignment> onTap;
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
          if (widget.file case final file? when _close && file.id == widget.id && !widget.isVideo) {
            picture = Stack(
              fit: StackFit.expand,
              children: [
                picture,
                SharpParts(
                  library: widget.library,
                  controller: _zoom,
                  id: file.id,
                  version: widget.version,
                  width: file.width,
                  height: file.height,
                ),
              ],
            );
          }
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
              onTap: (_, __, at, ____) => widget.onTap(at),
              allowDoubleTap: (at) => !widget.tapsAtSides || !_atSide(at),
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
                    if (d.work.isNotEmpty)
                      line(Icons.auto_awesome_outlined, switch (d.work) {
                        'Waiting' => 'Waits in Automation',
                        'Failed' => 'Automation did not work',
                        _ => 'Done by Automation',
                      }),
                    for (final tag in d.tags) line(Icons.sell_outlined, tag),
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
