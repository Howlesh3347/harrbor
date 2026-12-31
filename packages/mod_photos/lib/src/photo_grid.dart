import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'grid_layout.dart';
import 'library.dart';
import 'photos_prefs.dart';

/// The sizes of the grid, as the height of a row.
List<double> gridSizes(double width) => width < 600
    ? const [62, 100, 150, 215, 330, 600]
    : const [100, 160, 235, 330, 470, 680];

int defaultGridSize(double width) => width < 600 ? 3 : 2;

/// What is shown on and between the pictures.
@immutable
class GridLook {
  const GridLook({
    this.dates = PhotoDates.auto,
    this.count = true,
    this.heart = true,
    this.length = true,
  });

  GridLook.of(PhotosPrefs prefs)
      : dates = prefs.dates,
        count = prefs.showCount,
        heart = prefs.showHeart,
        length = prefs.showLength;

  final PhotoDates dates;
  final bool count;
  final bool heart;
  final bool length;
}

/// Pictures by date. Two fingers, or Ctrl and the mouse wheel, change their
/// size; the picture under them stays where it is.
class PhotoGrid extends StatefulWidget {
  const PhotoGrid({
    super.key,
    required this.library,
    required this.pictures,
    required this.size,
    required this.onSize,
    required this.onOpen,
    required this.hero,
    this.header,
    this.onRefresh,
    this.selected = const {},
    this.onSelect,
    this.onMenu,
    this.look = const GridLook(),
  });

  final PhotoLibrary library;
  final List<Picture> pictures;

  /// Which of [gridSizes]. Null for the usual one.
  final int? size;
  final ValueChanged<int> onSize;
  final ValueChanged<int> onOpen;

  /// The name of the flight of a picture into the viewer.
  final Object Function(Picture picture) hero;

  /// Scrolls along above the pictures.
  final Widget? header;
  final Future<void> Function()? onRefresh;

  /// Holding a picture starts choosing, and moving on takes the ones on the way.
  /// On a PC: Ctrl and Shift with a click.
  final Set<String> selected;
  final ValueChanged<Set<String>>? onSelect;

  final GridLook look;

  /// Right-click on a picture.
  final void Function(Picture picture, Offset position)? onMenu;

  @override
  State<PhotoGrid> createState() => PhotoGridState();
}

class PhotoGridState extends State<PhotoGrid> with SingleTickerProviderStateMixin {
  final _scroll = HarrborScrollController();
  final _header = GlobalKey();
  final _area = GlobalKey();

  GridLayout? _layout;
  double _width = 0;
  int? _size;

  /// While two fingers are on it: how much larger than its size it is drawn.
  final _scale = ValueNotifier<double>(1);
  Offset _focus = Offset.zero;
  late final AnimationController _settle =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 170));

  final Map<int, Offset> _fingers = {};
  double _startDistance = 0;
  double _startHeight = 0;
  bool _pinching = false;
  double _wheel = 0;

  /// Choosing: where it began, and what was chosen before.
  int? _anchor;
  Set<String> _before = const {};
  Offset _finger = Offset.zero;
  Timer? _edge;

  /// The picture at a place on the screen, or null above and below them.
  int? _at(Offset global) {
    final box = _area.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scroll.hasClients || widget.pictures.isEmpty) return null;
    final local = box.globalToLocal(global);
    final y = _scroll.position.pixels + local.dy - _headerHeight;
    if (y < 0 || y > _laidOut().height) return null;
    return _laidOut().pictureAt(Offset(local.dx, y));
  }

  Set<String> _between(int a, int b) =>
      {for (var n = math.min(a, b); n <= math.max(a, b); n++) widget.pictures[n].id};

  void _tapped(int index) {
    if (_pinching) return;
    final keys = HardwareKeyboard.instance;
    final id = widget.pictures[index].id;
    final select = widget.onSelect;
    if (select != null && keys.isShiftPressed && _anchor != null && _anchor! < widget.pictures.length) {
      select({...widget.selected, ..._between(_anchor!, index)});
    } else if (select != null && (widget.selected.isNotEmpty || keys.isControlPressed)) {
      _anchor = index;
      select(
        widget.selected.contains(id)
            ? ({...widget.selected}..remove(id))
            : {...widget.selected, id},
      );
    } else {
      widget.onOpen(index);
    }
  }

  void _holdStart(LongPressStartDetails details) {
    final index = _at(details.globalPosition);
    if (index == null || _pinching || _fingers.length > 1) return;
    HapticFeedback.mediumImpact();
    _anchor = index;
    _before = widget.selected;
    _finger = details.globalPosition;
    widget.onSelect!({..._before, widget.pictures[index].id});
    // Goes on by itself at the top and bottom.
    _edge = Timer.periodic(const Duration(milliseconds: 16), (_) => _holdAtEdge());
  }

  void _holdMove(LongPressMoveUpdateDetails details) {
    _finger = details.globalPosition;
    _reach();
  }

  void _reach() {
    final from = _anchor, to = _at(_finger);
    if (_edge == null || from == null || to == null) return;
    final now = {..._before, ..._between(from, to)};
    if (now.length != widget.selected.length || !now.containsAll(widget.selected)) {
      HapticFeedback.selectionClick();
      widget.onSelect!(now);
    }
  }

  void _holdAtEdge() {
    final box = _area.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scroll.hasClients) return;
    final y = box.globalToLocal(_finger).dy;
    const reach = 70.0;
    final by = y < reach
        ? (y - reach) / 5
        : y > box.size.height - reach
            ? (y - box.size.height + reach) / 5
            : 0.0;
    if (by == 0) return;
    final p = _scroll.position;
    final to = (p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent);
    if (to == p.pixels) return;
    p.jumpTo(to);
    _reach();
  }

  void _holdEnd() {
    _edge?.cancel();
    _edge = null;
  }

  /// All of a day or month, once choosing has begun.
  void _tappedDate(GridRow row) {
    if (widget.onSelect == null || widget.selected.isEmpty) return;
    final rows = _laidOut().rows;
    var end = widget.pictures.length;
    for (final r in rows) {
      if (r.title != null && r.first > row.first) {
        end = r.first;
        break;
      }
    }
    final ids = _between(row.first, end - 1);
    widget.onSelect!(
      widget.selected.containsAll(ids)
          ? widget.selected.difference(ids)
          : {...widget.selected, ...ids},
    );
  }

  List<double> get _sizes => gridSizes(_width);
  int get _now => (_size ?? defaultGridSize(_width)).clamp(0, _sizes.length - 1);

  double get _headerHeight => _header.currentContext?.size?.height ?? 0;

  @override
  void initState() {
    super.initState();
    _size = widget.size;
    _settle.addListener(() => _scale.value = 1 + (_from - 1) * (1 - Curves.easeOutCubic.transform(_settle.value)));
  }

  double _from = 1;

  @override
  void didUpdateWidget(PhotoGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.pictures, widget.pictures) ||
        oldWidget.look.dates != widget.look.dates) {
      _layout = null;
    }
  }

  @override
  void dispose() {
    _edge?.cancel();
    _settle.dispose();
    _scale.dispose();
    _scroll.dispose();
    super.dispose();
  }

  GridLayout _laidOut() =>
      _layout ??= GridLayout(
        widget.pictures,
        width: _width,
        rowHeight: _sizes[_now],
        dates: widget.look.dates,
      );

  /// Brings a picture on screen, if it is not. For coming back from the viewer.
  void show(int index) {
    if (!_scroll.hasClients || index >= widget.pictures.length) return;
    final rect = _laidOut().rectOf(index).translate(0, _headerHeight);
    final position = _scroll.position;
    final view = position.viewportDimension;
    if (rect.top >= position.pixels && rect.bottom <= position.pixels + view) return;
    position.jumpTo(
      (rect.center.dy - view / 2).clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  /// Another size, with the picture at [focus] staying there.
  void _change(int size, Offset focus) {
    if (size == _now || !_scroll.hasClients || widget.pictures.isEmpty) return;
    final position = _scroll.position;
    final header = _headerHeight;
    final before = _laidOut();
    final at = Offset(focus.dx, math.max(0, position.pixels + focus.dy - header));
    final picture = before.pictureAt(at);
    final old = before.rectOf(picture);
    final part = ((at.dy - old.top) / old.height).clamp(0.0, 1.0);
    setState(() {
      _size = size;
      _layout = null;
      final now = _laidOut().rectOf(picture);
      final atTop = position.pixels <= 0;
      final wanted = header + now.top + now.height * part - focus.dy;
      final most = math.max(0.0, header + _laidOut().height - position.viewportDimension);
      position.correctPixels(atTop && wanted < header ? 0 : wanted.clamp(0.0, most));
    });
    widget.onSize(size);
  }

  void _down(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse) return;
    _fingers[event.pointer] = event.localPosition;
    if (_fingers.length != 2 || widget.pictures.isEmpty) return;
    // Ends scrolling that has begun with the first finger.
    if (_scroll.hasClients) _scroll.position.jumpTo(_scroll.position.pixels);
    final [a, b] = _fingers.values.toList();
    _settle.stop();
    _startDistance = math.max(24, (a - b).distance);
    _startHeight = _sizes[_now] * _scale.value;
    _focus = (a + b) / 2;
    setState(() => _pinching = true);
  }

  void _move(PointerMoveEvent event) {
    if (!_fingers.containsKey(event.pointer)) return;
    _fingers[event.pointer] = event.localPosition;
    if (!_pinching || _fingers.length < 2) return;
    final [a, b, ...] = _fingers.values.toList();
    final wanted = _startHeight * (a - b).distance / _startDistance;
    // Goes to the next size a little after the middle, so it does not flicker.
    var size = _now;
    while (size + 1 < _sizes.length && wanted > _middle(size) * 1.06) {
      size++;
    }
    while (size > 0 && wanted < _middle(size - 1) / 1.06) {
      size--;
    }
    if (size != _now) {
      _change(size, _focus);
      HapticFeedback.selectionClick();
    }
    _scale.value = (wanted / _sizes[size]).clamp(0.72, 1.6);
  }

  double _middle(int size) => math.sqrt(_sizes[size] * _sizes[size + 1]);

  void _up(PointerEvent event) {
    _fingers.remove(event.pointer);
    if (_fingers.length == 1 && _pinching) {
      _from = _scale.value;
      _settle.forward(from: 0);
    }
    // One finger left over does not scroll or open anything.
    if (_fingers.isEmpty && _pinching) setState(() => _pinching = false);
  }

  void _signal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !HardwareKeyboard.instance.isControlPressed) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final box = _area.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) return;
      _wheel += event.scrollDelta.dy;
      if (_wheel.abs() < 40) return;
      final size = (_now + (_wheel < 0 ? 1 : -1)).clamp(0, _sizes.length - 1);
      _wheel = 0;
      _change(size, box.globalToLocal(event.position));
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth != _width) {
          _width = constraints.maxWidth;
          _layout = null;
        }
        final layout = _laidOut();
        final list = CustomScrollView(
          key: const ValueKey('photo_grid'),
          controller: _scroll,
          physics: _pinching
              ? const NeverScrollableScrollPhysics()
              : const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: KeyedSubtree(key: _header, child: widget.header ?? const SizedBox())),
            SliverVariedExtentList.builder(
              itemCount: layout.rows.length,
              itemExtentBuilder: (n, _) => n < layout.rows.length ? layout.rows[n].height : null,
              itemBuilder: (context, n) => _row(context, layout.rows[n]),
            ),
            SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 8)),
          ],
        );
        return ClipRect(
          child: Listener(
            key: _area,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _scale,
                    builder: (context, scale, child) => Transform.scale(
                      scale: scale,
                      origin: _focus,
                      alignment: Alignment.topLeft,
                      child: child,
                    ),
                    child: GestureDetector(
                      onLongPressStart: widget.onSelect == null ? null : _holdStart,
                      onLongPressMoveUpdate: widget.onSelect == null ? null : _holdMove,
                      onLongPressEnd: widget.onSelect == null ? null : (_) => _holdEnd(),
                      onLongPressCancel: widget.onSelect == null ? null : _holdEnd,
                      onSecondaryTapUp: widget.onMenu == null
                          ? null
                          : (details) {
                              final index = _at(details.globalPosition);
                              if (index != null) {
                                widget.onMenu!(widget.pictures[index], details.globalPosition);
                              }
                            },
                      child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                      child: widget.onRefresh == null
                          ? list
                          : RefreshIndicator(onRefresh: widget.onRefresh!, child: list),
                    ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: _DateHandle(
                    controller: _scroll,
                    label: (offset) {
                      if (widget.pictures.isEmpty) return '';
                      final row = layout.rows[layout.rowAt(math.max(0, offset - _headerHeight))];
                      return monthOf(widget.pictures[row.first].when);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, GridRow row) {
    if (row.title case final title?) {
      return Listener(
        onPointerSignal: _signal,
        behavior: HitTestBehavior.opaque,
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.selected.isEmpty ? null : () => _tappedDate(row),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: HarrborTheme.tokensOf(context).textTitle,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        ),
      );
    }
    return Listener(
      onPointerSignal: _signal,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        children: [
          for (var n = 0; n < row.count; n++)
            Positioned(
              left: row.lefts[n],
              top: 0,
              width: row.widths[n],
              bottom: 2,
              child: PictureTile(
                key: ValueKey('picture_${widget.pictures[row.first + n].id}'),
                library: widget.library,
                picture: widget.pictures[row.first + n],
                hero: widget.hero(widget.pictures[row.first + n]),
                look: widget.look,
                chosen: widget.selected.isEmpty
                    ? null
                    : widget.selected.contains(widget.pictures[row.first + n].id),
                onTap: () => _tapped(row.first + n),
              ),
            ),
        ],
      ),
    );
  }
}

/// One picture in the grid.
class PictureTile extends StatelessWidget {
  const PictureTile({
    super.key,
    required this.library,
    required this.picture,
    required this.hero,
    required this.onTap,
    this.chosen,
    this.look = const GridLook(),
  });

  final GridLook look;

  /// Null while nothing is being chosen.
  final bool? chosen;
  final PhotoLibrary library;
  final Picture picture;
  final Object hero;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, space) {
          final pixels = space.biggest.longestSide * MediaQuery.devicePixelRatioOf(context);
          final size = pixels <= 300
              ? PictureSize.small
              : pixels <= 900
                  ? PictureSize.tile
                  : PictureSize.screen;
          final small = space.maxWidth < 90;
          return Semantics(
            button: true,
            selected: chosen,
            label: 'Picture, ${dayOf(picture.when)}',
            child: GestureDetector(
              onTap: onTap,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedPadding(
                    duration: const Duration(milliseconds: 120),
                    padding: EdgeInsets.all(chosen == true ? (small ? 5 : 10) : 0),
                    child: Hero(
                    tag: hero,
                    child: LayeredPicture(
                      library: library,
                      id: picture.id,
                      version: picture.version,
                      size: size,
                      fit: BoxFit.cover,
                      background: HarrborTheme.tokensOf(context).surfaceSubtle,
                    ),
                    ),
                  ),
                  if (chosen case final chosen?)
                    Positioned(
                      top: small ? 3 : 6,
                      left: small ? 3 : 6,
                      child: _Chosen(chosen, small: small),
                    ),
                  if (picture.favourite && !small && look.heart)
                    const Positioned(
                      left: 7,
                      bottom: 7,
                      child: Icon(
                        Icons.favorite_rounded,
                        size: 14,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 5)],
                      ),
                    ),
                  if (picture.stack > 1 && look.count)
                    Positioned(
                      top: small ? 3 : 6,
                      right: small ? 3 : 6,
                      child: _Count(picture.stack, small: small),
                    ),
                  if (picture.isVideo)
                    Positioned(
                      right: small ? 3 : 6,
                      bottom: small ? 3 : 6,
                      child: _Length(
                        look.length && !small && picture.seconds > 0 ? picture.length : null,
                        small: small,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
}

class _Chosen extends StatelessWidget {
  const _Chosen(this.chosen, {required this.small});

  final bool chosen;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 16.0 : 22.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: chosen ? HarrborTheme.tokensOf(context).accent : Colors.black.withAlpha(70),
        border: Border.all(color: Colors.white, width: 1.5),
      ),
      child: chosen
          ? Icon(Icons.check_rounded, size: size * 0.68, color: Colors.white)
          : null,
    );
  }
}

/// Marks a video, with how long it is.
class _Length extends StatelessWidget {
  const _Length(this.text, {required this.small});

  final String? text;
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
        height: small ? 16 : 20,
        padding: EdgeInsets.only(left: 3, right: text == null ? 3 : 7),
        decoration: ShapeDecoration(color: Colors.black.withAlpha(140), shape: const StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.play_arrow_rounded, size: small ? 12 : 15, color: Colors.white),
            if (text case final text?)
              Text(
                text,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  height: 1,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      );
}

class _Count extends StatelessWidget {
  const _Count(this.count, {required this.small});

  final int count;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 16.0 : 20.0;
    return Container(
      constraints: BoxConstraints(minWidth: size),
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: ShapeDecoration(color: Colors.black.withAlpha(140), shape: const StadiumBorder()),
      child: Text(
        '$count',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontSize: small ? 9.5 : 11.5,
          height: 1,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A picture that shows the best size there is at once, and a sharper one as
/// soon as that has arrived.
class LayeredPicture extends StatelessWidget {
  const LayeredPicture({
    super.key,
    required this.library,
    required this.id,
    required this.version,
    required this.size,
    this.fit = BoxFit.fill,
    this.background,
    this.also,
  });

  final PhotoLibrary library;
  final String id;
  final String version;
  final PictureSize size;
  final BoxFit fit;
  final Color? background;

  /// A sharper one on top of [size], once it is wanted.
  final PictureSize? also;

  @override
  Widget build(BuildContext context) {
    final wanted = PictureImage(library, id, version, size);
    final ready = PictureImage.ready(library, id, version, size);
    Widget layer(PictureImage image, {bool last = false}) => Image(
          key: ValueKey(image.size),
          image: image,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          frameBuilder: (_, child, frame, atOnce) => atOnce
              ? child
              : AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 140),
                  child: child,
                ),
          errorBuilder: (context, _, __) => last && ready == null
              ? Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: HarrborTheme.tokensOf(context).textMuted,
                  ),
                )
              : const SizedBox.shrink(),
        );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (background != null && ready == null) ColoredBox(color: background!),
        if (ready != null && ready != wanted) layer(ready),
        layer(wanted, last: true),
        if (also != null && also != size) layer(PictureImage(library, id, version, also!)),
      ],
    );
  }
}

/// A handle at the right edge, while scrolling, to go far at once.
class _DateHandle extends StatefulWidget {
  const _DateHandle({required this.controller, required this.label});

  final ScrollController controller;
  final String Function(double offset) label;

  @override
  State<_DateHandle> createState() => _DateHandleState();
}

class _DateHandleState extends State<_DateHandle> {
  static const double _tall = 52;

  Timer? _hide;
  bool _visible = false;
  bool _held = false;
  double _at = 0;
  String _label = '';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scrolled);
  }

  @override
  void dispose() {
    _hide?.cancel();
    widget.controller.removeListener(_scrolled);
    super.dispose();
  }

  bool get _long {
    if (!widget.controller.hasClients) return false;
    final p = widget.controller.position;
    return p.hasContentDimensions && p.maxScrollExtent > p.viewportDimension * 2;
  }

  void _scrolled() {
    // A size that changes while the page is laid out is not scrolling.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) return;
    if (!_long) return;
    final p = widget.controller.position;
    setState(() {
      _visible = true;
      _at = (p.pixels / p.maxScrollExtent).clamp(0.0, 1.0);
      _label = widget.label(p.pixels);
    });
    _later();
  }

  void _later() {
    _hide?.cancel();
    if (_held) return;
    _hide = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _drag(double y, double height) {
    final p = widget.controller.position;
    p.jumpTo(((y - _tall / 2) / math.max(1, height - _tall)).clamp(0.0, 1.0) * p.maxScrollExtent);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return LayoutBuilder(
      builder: (context, space) => Stack(
        children: [
          AnimatedPositioned(
            duration: _visible ? Duration.zero : const Duration(milliseconds: 160),
            right: _visible ? 0 : -48,
            top: _at * (space.maxHeight - _tall),
            height: _tall,
            child: Row(
              children: [
                if (_held)
                  Container(
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: ShapeDecoration(
                      color: t.menuFill.withAlpha(255),
                      shape: StadiumBorder(side: BorderSide(color: t.glassBorder)),
                    ),
                    child: Text(
                      _label,
                      style: TextStyle(color: t.textTitle, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                GestureDetector(
                  key: const ValueKey('photo_date_handle'),
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) => setState(() => _held = true),
                  onVerticalDragUpdate: (d) {
                    final box = context.findRenderObject()! as RenderBox;
                    _drag(box.globalToLocal(d.globalPosition).dy, space.maxHeight);
                  },
                  onVerticalDragEnd: (_) {
                    setState(() => _held = false);
                    _later();
                  },
                  onVerticalDragCancel: () {
                    setState(() => _held = false);
                    _later();
                  },
                  child: SizedBox(
                    width: 44,
                    height: _tall,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        margin: const EdgeInsets.only(right: 4),
                        width: _held ? 8 : 5,
                        height: 44,
                        decoration: ShapeDecoration(
                          color: _held ? t.accent : Colors.white.withAlpha(150),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
