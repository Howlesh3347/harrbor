import 'dart:async';

import 'package:aves_magnifier/aves_magnifier.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';

/// Every pixel of a picture larger than [largePixels], for the part of it that
/// is on screen, once it is enlarged enough to see them.
class SharpParts extends StatefulWidget {
  const SharpParts({
    super.key,
    required this.library,
    required this.controller,
    required this.id,
    required this.version,
    required this.width,
    required this.height,
  });

  final PhotoLibrary library;
  final AvesMagnifierController controller;
  final String id;
  final String version;

  /// In pixels. 0 when it is not known.
  final int width;
  final int height;

  @override
  State<SharpParts> createState() => _SharpPartsState();
}

class _SharpPartsState extends State<SharpParts> {
  late final StreamSubscription<MagnifierState> _watch;
  Timer? _wait;
  Set<(int, int)> _parts = const {};

  @override
  void initState() {
    super.initState();
    // Only once it has come to rest: not for everything on the way.
    _watch = widget.controller.stateStream.listen((_) {
      _wait?.cancel();
      _wait = Timer(const Duration(milliseconds: 180), _look);
    });
  }

  @override
  void didUpdateWidget(SharpParts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.width != widget.width) {
      _parts = const {};
      _wait?.cancel();
      _wait = Timer(const Duration(milliseconds: 180), _look);
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    unawaited(_watch.cancel());
    super.dispose();
  }

  void _look() {
    if (!mounted) return;
    final edges = widget.controller.scaleBoundaries;
    final scale = widget.controller.scale;
    final longest = widget.width > widget.height ? widget.width : widget.height;
    if (edges == null || scale == null || longest <= largePixels) return;
    final content = edges.contentSize;
    final drawn = content.longestSide * scale * MediaQuery.devicePixelRatioOf(context);
    var parts = const <(int, int)>{};
    if (drawn > largePixels * 1.05) {
      final view = edges.viewportSize / scale;
      final centre = content.center(Offset.zero) - widget.controller.position / scale;
      final seen = Rect.fromCenter(center: centre, width: view.width, height: view.height)
          .intersect(Offset.zero & content);
      final perPixel = widget.width / content.width;
      int part(double at, int pixels) =>
          (at * perPixel / partPixels).floor().clamp(0, (pixels - 1) ~/ partPixels);
      if (!seen.isEmpty) {
        parts = {
          for (var x = part(seen.left, widget.width); x <= part(seen.right, widget.width); x++)
            for (var y = part(seen.top, widget.height); y <= part(seen.bottom, widget.height); y++)
              (x, y),
        };
      }
    }
    if (parts.length != _parts.length || !parts.containsAll(_parts)) setState(() => _parts = parts);
  }

  @override
  Widget build(BuildContext context) {
    if (_parts.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, space) {
        final unit = space.maxWidth / widget.width;
        return Stack(
          children: [
            for (final (x, y) in _parts)
              Positioned(
                key: ValueKey('part_${widget.id}_${x}_$y'),
                left: x * partPixels * unit,
                top: y * partPixels * unit,
                width: (widget.width - x * partPixels).clamp(0, partPixels) * unit,
                height: (widget.height - y * partPixels).clamp(0, partPixels) * unit,
                child: Image(
                  image: PictureImage(
                    widget.library,
                    widget.id,
                    widget.version,
                    PictureSize.part,
                    part: (x, y),
                  ),
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  // The picture below it is still there.
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
          ],
        );
      },
    );
  }
}
