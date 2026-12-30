import 'dart:async';

import 'package:aves_magnifier/aves_magnifier.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'photo_grid.dart';
import 'photo_viewer.dart';
import 'sharp_parts.dart';

enum CompareMode {
  slider('Slider'),
  beside('Both'),
  one('One');

  const CompareMode(this.label);

  final String label;
}

/// Opens the versions of a picture for comparing.
Future<void> openComparison(
  BuildContext context, {
  required PhotoLibrary library,
  required List<PictureFile> files,
  required double ratio,
}) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (_, __, ___) => CompareView(library: library, files: files, ratio: ratio),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );

/// Two versions of a picture, zoomed and moved as one.
class CompareView extends StatefulWidget {
  const CompareView({super.key, required this.library, required this.files, required this.ratio});

  final PhotoLibrary library;

  /// The one on top first.
  final List<PictureFile> files;
  final double ratio;

  @override
  State<CompareView> createState() => _CompareViewState();
}

class _CompareViewState extends State<CompareView> {
  final _zoom = AvesMagnifierController();
  final _focus = FocusNode();

  // The one on top is usually the newest: it goes on the right.
  late PictureFile _a = widget.files.last;
  late PictureFile _b = widget.files.first;
  bool _choosingA = true;

  CompareMode _mode = CompareMode.slider;
  double _split = 0.5;
  bool _showsB = false;

  @override
  void dispose() {
    _zoom.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _choose(PictureFile file) => setState(() {
        if (file.id == _a.id || file.id == _b.id) return;
        if (_choosingA) {
          _a = file;
        } else {
          _b = file;
        }
      });

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
    } else if (event.logicalKey == LogicalKeyboardKey.space && _mode == CompareMode.one) {
      setState(() => _showsB = !_showsB);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _picture(PictureFile file, {VoidCallback? onTap}) => LayoutBuilder(
        builder: (context, space) => Listener(
          onPointerSignal: (event) => zoomWithWheel(_zoom, event, space.biggest),
          child: AvesMagnifier(
            key: ValueKey('compared_${file.id}'),
            controller: _zoom,
            // The same size for both, whatever their files are.
            contentSize: magnifiedSize(context, space.biggest, widget.ratio),
            maxScale: const ScaleLevel(ref: ScaleReference.contained, factor: closest),
            minScale: const ScaleLevel(ref: ScaleReference.contained),
            scaleStateCycle: twiceTapped,
            onTap: onTap == null ? null : (_, __, ___, ____) => onTap(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                LayeredPicture(
                  library: widget.library,
                  id: file.id,
                  version: file.version,
                  size: PictureSize.screen,
                  also: PictureSize.large,
                ),
                // Every pixel of both, or a large one looks like a small one.
                SharpParts(
                  library: widget.library,
                  controller: _zoom,
                  id: file.id,
                  version: file.version,
                  width: file.width,
                  height: file.height,
                ),
              ],
            ),
          ),
        ),
      );

  Widget _label(String letter, PictureFile file) => IgnorePointer(
        child: Container(
          margin: const EdgeInsets.all(10),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: ShapeDecoration(
            color: Colors.black.withAlpha(150),
            shape: const StadiumBorder(),
          ),
          child: Text(
            file.facts.isEmpty ? letter : '$letter  ${file.facts.split(', ').skip(1).join(', ')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      );

  Widget _slider() => LayoutBuilder(
        builder: (context, space) {
          final x = space.maxWidth * _split;
          return Stack(
            fit: StackFit.expand,
            children: [
              _picture(_a),
              ClipRect(
                clipper: _RightOf(_split),
                child: IgnorePointer(child: _picture(_b)),
              ),
              Positioned(
                left: x - 26,
                top: 0,
                bottom: 0,
                width: 52,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    key: const ValueKey('compare_handle'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) => setState(
                      () => _split = (_split + d.delta.dx / space.maxWidth).clamp(0.0, 1.0),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(width: 2, color: Colors.white.withAlpha(220)),
                        const DecoratedBox(
                          decoration: ShapeDecoration(color: Colors.white, shape: CircleBorder()),
                          child: Padding(
                            padding: EdgeInsets.all(7),
                            child: Icon(Icons.code_rounded, size: 20, color: Colors.black),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Align(alignment: Alignment.topLeft, child: _label('A', _a)),
              Align(alignment: Alignment.topRight, child: _label('B', _b)),
            ],
          );
        },
      );

  Widget _beside() {
    Widget half(String letter, PictureFile file) => Expanded(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _picture(file),
                Align(alignment: Alignment.topLeft, child: _label(letter, file)),
              ],
            ),
          ),
        );
    return LayoutBuilder(
      builder: (context, space) => Flex(
        // Whichever leaves more of the picture.
        direction: space.maxWidth > space.maxHeight * widget.ratio ? Axis.horizontal : Axis.vertical,
        spacing: 2,
        children: [half('A', _a), half('B', _b)],
      ),
    );
  }

  Widget _one() {
    void swap() => setState(() => _showsB = !_showsB);
    return Stack(
      fit: StackFit.expand,
      children: [
        _picture(_a, onTap: swap),
        // Both stay ready, so they change without a moment in between.
        IgnorePointer(
          ignoring: !_showsB,
          child: Opacity(opacity: _showsB ? 1 : 0, child: _picture(_b, onTap: swap)),
        ),
        Align(
          alignment: Alignment.topLeft,
          child: _showsB ? _label('B', _b) : _label('A', _a),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final edges = MediaQuery.paddingOf(context);
    final chooses = widget.files.length > 2;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _key,
      child: Material(
        color: Colors.black,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(8, (edges.top < 8 ? 8 : edges.top) + 4, 12, 8),
              child: Row(
                children: [
                  HarrborIconButton(
                    key: const ValueKey('compare_back'),
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    onPressed: () => unawaited(Navigator.of(context).maybePop()),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: HarrborSegmented<CompareMode>(
                        options: [
                          for (final m in CompareMode.values)
                            HarrborOption(value: m, label: m.label),
                        ],
                        value: _mode,
                        onChanged: (mode) => setState(() => _mode = mode),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ClipRect(
                child: MagnifierGestureDetectorScope(
                  axis: const [Axis.horizontal, Axis.vertical],
                  child: switch (_mode) {
                    CompareMode.slider => _slider(),
                    CompareMode.beside => _beside(),
                    CompareMode.one => _one(),
                  },
                ),
              ),
            ),
            if (chooses)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 12,
                  children: [
                    HarrborSegmented<bool>(
                      options: const [
                        HarrborOption(value: true, label: 'A'),
                        HarrborOption(value: false, label: 'B'),
                      ],
                      value: _choosingA,
                      onChanged: (a) => setState(() => _choosingA = a),
                    ),
                    Flexible(
                      child: VersionStrip(
                        library: widget.library,
                        files: widget.files,
                        ratio: widget.ratio,
                        isChosen: (f) => f.id == (_choosingA ? _a : _b).id,
                        mark: (f) => f.id == _a.id ? 'A' : (f.id == _b.id ? 'B' : null),
                        onTap: _choose,
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(height: edges.bottom + 10),
          ],
        ),
      ),
    );
  }
}

class _RightOf extends CustomClipper<Rect> {
  const _RightOf(this.part);

  final double part;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(size.width * part, 0, size.width, size.height);

  @override
  bool shouldReclip(_RightOf old) => old.part != part;
}
