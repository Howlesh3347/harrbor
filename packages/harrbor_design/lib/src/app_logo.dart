import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// An app's own logo, made to fit Harrbor's icons.
///
/// Logos come on a white square, on nothing, or as a finished tile. The plain
/// background around them is taken off. A tile then fills the icon to its rim;
/// a loose symbol sits on the same dark disc as Harrbor's own symbols.
class HarrborLogo {
  HarrborLogo._(this.image, this.part, this.isTile, this.fill);

  final ui.Image image;

  /// The part of [image] with the logo in it.
  final Rect part;
  final bool isTile;

  /// The colour around a logo that is a plain coloured square. It fills the icon,
  /// so the drawing can keep clear of the rim.
  final Color? fill;

  /// Enough for any icon in Harrbor, and quick to work through.
  static const int size = 256;

  static final Map<Object, Future<HarrborLogo?>> _made = {};
  static final Map<Object, HarrborLogo> _ready = {};

  /// Null until [of] has finished for it once.
  static HarrborLogo? ready(ImageProvider logo) => _ready[logo];

  /// Null when it cannot be loaded; it is tried again next time.
  static Future<HarrborLogo?> of(ImageProvider logo) =>
      _made[logo] ??= _make(logo).then((made) {
        if (made == null) {
          _made.remove(logo);
        } else {
          _ready[logo] = made;
        }
        return made;
      });

  static Future<HarrborLogo?> _make(ImageProvider logo) async {
    final loaded = Completer<ui.Image?>();
    final stream = ResizeImage(
      logo,
      width: size,
      height: size,
      policy: ResizeImagePolicy.fit,
    ).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        if (!loaded.isCompleted) loaded.complete(info.image.clone());
        info.dispose();
      },
      onError: (_, __) {
        if (!loaded.isCompleted) loaded.complete(null);
      },
    );
    stream.addListener(listener);
    final image = await loaded.future;
    stream.removeListener(listener);
    if (image == null) return null;
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (bytes == null) return null;
    final cut = cutOut(
      bytes.buffer.asUint8List(),
      image.width,
      image.height,
    );
    if (cut.pixels == null) {
      return HarrborLogo._(image, cut.part, cut.isTile, cut.fill);
    }
    // Images are drawn from pixels that already carry their transparency.
    final pixels = cut.pixels!;
    for (var i = 0; i < pixels.length; i += 4) {
      final a = pixels[i + 3];
      if (a == 255) continue;
      for (var c = 0; c < 3; c++) {
        pixels[i + c] = pixels[i + c] * a ~/ 255;
      }
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      image.width,
      image.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    final result = HarrborLogo._(
      await done.future,
      cut.part,
      cut.isTile,
      cut.fill,
    );
    image.dispose();
    return result;
  }

  /// Takes the plain background off [pixels] (RGBA). `pixels` is null in the
  /// answer when there was none.
  @visibleForTesting
  static ({Uint8List? pixels, Rect part, bool isTile, Color? fill}) cutOut(
    Uint8List pixels,
    int width,
    int height,
  ) {
    final whole = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    int at(int x, int y) => (y * width + x) * 4;
    final corners = [
      at(0, 0),
      at(width - 1, 0),
      at(0, height - 1),
      at(width - 1, height - 1),
    ];
    final r = pixels[corners[0]];
    final g = pixels[corners[0] + 1];
    final b = pixels[corners[0] + 2];
    final clear = corners.every((c) => pixels[c + 3] < 16);
    final plain = corners.every((c) =>
        pixels[c + 3] > 240 &&
        (pixels[c] - r).abs() + (pixels[c + 1] - g).abs() + (pixels[c + 2] - b).abs() < 24);
    final light = plain && math.min(r, math.min(g, b)) > 228;
    // A dark or coloured square is the app's own tile.
    if (!clear && !light) {
      return (
        pixels: null,
        part: whole,
        isTile: true,
        fill: plain ? Color.fromARGB(255, r, g, b) : null,
      );
    }

    int away(int i) => clear
        ? pixels[i + 3]
        : math.max(
            (pixels[i] - r).abs(),
            math.max((pixels[i + 1] - g).abs(), (pixels[i + 2] - b).abs()),
          );

    // Everything plain that can be reached from the rim is background.
    final outside = Uint8List(width * height);
    final todo = <int>[];
    void visit(int x, int y) {
      if (x < 0 || y < 0 || x >= width || y >= height) return;
      final p = y * width + x;
      if (outside[p] != 0 || away(p * 4) > 26) return;
      outside[p] = 1;
      todo.add(p);
    }

    for (var x = 0; x < width; x++) {
      visit(x, 0);
      visit(x, height - 1);
    }
    for (var y = 0; y < height; y++) {
      visit(0, y);
      visit(width - 1, y);
    }
    while (todo.isNotEmpty) {
      final p = todo.removeLast();
      final x = p % width;
      final y = p ~/ width;
      visit(x + 1, y);
      visit(x - 1, y);
      visit(x, y + 1);
      visit(x, y - 1);
    }

    final out = Uint8List.fromList(pixels);
    var left = width, top = height, right = -1, bottom = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final p = y * width + x;
        final i = p * 4;
        if (outside[p] != 0) {
          out[i + 3] = 0;
          continue;
        }
        final edge = !clear &&
            ((x > 0 && outside[p - 1] != 0) ||
                (x < width - 1 && outside[p + 1] != 0) ||
                (y > 0 && outside[p - width] != 0) ||
                (y < height - 1 && outside[p + width] != 0));
        if (edge) {
          // A rim pixel is part logo, part background: take the light out.
          final a = (away(i) / 150).clamp(0.12, 1.0);
          out[i + 3] = (a * 255).round();
          for (var c = 0; c < 3; c++) {
            final back = c == 0 ? r : (c == 1 ? g : b);
            out[i + c] = ((pixels[i + c] - back * (1 - a)) / a).round().clamp(0, 255);
          }
        }
        // Faint shadows do not count towards the size.
        if (away(i) < 60) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    if (right < left) {
      return (pixels: null, part: whole, isTile: true, fill: null);
    }
    final part = Rect.fromLTRB(
      left.toDouble(),
      top.toDouble(),
      right + 1.0,
      bottom + 1.0,
    );
    // Light parts inside the outline belong to the logo as well.
    var filled = 0;
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        if (outside[y * width + x] == 0) filled++;
      }
    }
    final square = part.width / part.height;
    final isTile = square > 0.92 &&
        square < 1.09 &&
        filled / (part.width * part.height) > 0.9;
    return (pixels: out, part: part, isTile: isTile, fill: null);
  }
}

/// Draws a [HarrborLogo] into an icon of its own size.
class HarrborLogoPainter extends CustomPainter {
  const HarrborLogoPainter(this.logo);

  final HarrborLogo logo;

  @override
  void paint(Canvas canvas, Size size) {
    final part = logo.part;
    if (logo.fill case final fill?) canvas.drawColor(fill, BlendMode.srcOver);
    // The rim of a tile goes just outside the icon, so none of it shows.
    final share = logo.fill != null ? 0.84 : (logo.isTile ? 1.03 : 0.62);
    final room = size.shortestSide * share;
    final scale = room / (logo.isTile ? part.shortestSide : part.longestSide);
    canvas.drawImageRect(
      logo.image,
      part,
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: part.width * scale,
        height: part.height * scale,
      ),
      Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(HarrborLogoPainter old) => old.logo != logo;
}
