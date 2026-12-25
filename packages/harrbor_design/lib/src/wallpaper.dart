import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Definition of a built-in ambient dark wallpaper preset used as fallback
/// before Google Drive wallpapers have synced to the device.
@immutable
class HarrborWallpaperPreset {
  const HarrborWallpaperPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.gradientColors,
    required this.orbPrimary,
    required this.orbSecondary,
    required this.orbPrimaryAlignment,
    required this.orbSecondaryAlignment,
  });

  final String id;
  final String name;
  final String description;
  final List<Color> gradientColors;
  final Color orbPrimary;
  final Color orbSecondary;
  final Alignment orbPrimaryAlignment;
  final Alignment orbSecondaryAlignment;
}

/// Curated local fallback gradients tuned for dark glassmorphism contrast.
class HarrborWallpapers {
  const HarrborWallpapers._();

  static const List<HarrborWallpaperPreset> presets = [
    HarrborWallpaperPreset(
      id: 'midnight_anchor',
      name: 'Midnight Anchor',
      description: 'Deep charcoal base with subtle teal ambient depth.',
      gradientColors: [
        Color(0xFF06070B),
        Color(0xFF0B141A),
        Color(0xFF07070A),
      ],
      orbPrimary: Color(0x4D007780),
      orbSecondary: Color(0x331B1633),
      orbPrimaryAlignment: Alignment(-0.55, -0.50),
      orbSecondaryAlignment: Alignment(0.65, 0.45),
    ),
    HarrborWallpaperPreset(
      id: 'obsidian_gold',
      name: 'Obsidian',
      description: 'Pure dark glass backdrop with soft warm refraction.',
      gradientColors: [
        Color(0xFF07070A),
        Color(0xFF141112),
        Color(0xFF060608),
      ],
      orbPrimary: Color(0x389D6D38),
      orbSecondary: Color(0x2E38283B),
      orbPrimaryAlignment: Alignment(0.55, -0.45),
      orbSecondaryAlignment: Alignment(-0.65, 0.55),
    ),
    HarrborWallpaperPreset(
      id: 'deep_nebula',
      name: 'Deep Nebula',
      description: 'Slate indigo base with restrained violet and cyan glow.',
      gradientColors: [
        Color(0xFF070712),
        Color(0xFF131128),
        Color(0xFF07090F),
      ],
      orbPrimary: Color(0x555B4B9E),
      orbSecondary: Color(0x44007780),
      orbPrimaryAlignment: Alignment(-0.55, -0.35),
      orbSecondaryAlignment: Alignment(0.65, 0.35),
    ),
    HarrborWallpaperPreset(
      id: 'slate_horizon',
      name: 'Slate Horizon',
      description: 'Minimal blue-grey gradient built for quiet focus.',
      gradientColors: [
        Color(0xFF090C11),
        Color(0xFF121A24),
        Color(0xFF07080B),
      ],
      orbPrimary: Color(0x443B6488),
      orbSecondary: Color(0x332D4A5E),
      orbPrimaryAlignment: Alignment(0.0, -0.75),
      orbSecondaryAlignment: Alignment(0.55, 0.65),
    ),
  ];

  static HarrborWallpaperPreset byId(String id) {
    return presets.firstWhere(
      (preset) => preset.id == id,
      orElse: () => presets.first,
    );
  }

  static HarrborWallpaperPreset nextAfter(String id) {
    final index = presets.indexWhere((preset) => preset.id == id);
    if (index < 0) return presets.first;
    return presets[(index + 1) % presets.length];
  }
}

/// Which part of a picture one kind of screen shows.
@immutable
class WallpaperFrame {
  const WallpaperFrame({this.x = 50, this.y = 50, this.zoom = 1, this.whole = false});

  /// Point kept in view, 0 to 100 across and down.
  final double x;
  final double y;

  /// 1 fills the screen, 3 is three times closer.
  final double zoom;

  /// Shows the whole picture, with a blurred copy filling the edges.
  final bool whole;

  static const double maxZoom = 3;

  Alignment get alignment => Alignment(x / 50 - 1, y / 50 - 1);

  bool get isDefault => x == 50 && y == 50 && zoom == 1 && !whole;

  WallpaperFrame copyWith({double? x, double? y, double? zoom, bool? whole}) =>
      WallpaperFrame(
        x: (x ?? this.x).clamp(0, 100),
        y: (y ?? this.y).clamp(0, 100),
        zoom: (zoom ?? this.zoom).clamp(1, maxZoom),
        whole: whole ?? this.whole,
      );

  Map<String, Object?> toJson() => {'x': x, 'y': y, 'z': zoom, 'whole': whole};

  static WallpaperFrame fromJson(Object? json) {
    if (json is! Map) return const WallpaperFrame();
    double number(String key, double fallback) =>
        json[key] is num ? (json[key] as num).toDouble() : fallback;
    return const WallpaperFrame().copyWith(
      x: number('x', 50),
      y: number('y', 50),
      zoom: number('z', 1),
      whole: json['whole'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WallpaperFrame &&
      other.x == x &&
      other.y == y &&
      other.zoom == zoom &&
      other.whole == whole;

  @override
  int get hashCode => Object.hash(x, y, zoom, whole);
}

/// A picture file decoded at just the size needed to cover [cover], optionally
/// blurred once while loading.
///
/// Decoding a 5K picture at full size for a phone wastes memory, and a live
/// blur has to be redone on every frame. Doing both once here keeps scrolling
/// smooth however strong the blur is.
@immutable
class HarrborCoverImage extends ImageProvider<HarrborCoverImage> {
  HarrborCoverImage(this.file, {required Size cover, this.blur = 0})
      : cover = Size(_step(cover.width), _step(cover.height));

  final File file;

  /// Physical pixels to cover, rounded up so resizing a window a little does
  /// not decode the picture again.
  final Size cover;

  /// Blur radius in physical pixels.
  final double blur;

  static double _step(double v) => math.max(1, (v / 256).ceil()) * 256.0;

  @override
  Future<HarrborCoverImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    HarrborCoverImage key,
    ImageDecoderCallback decode,
  ) =>
      OneFrameImageStreamCompleter(_load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
    // A blurred picture has no fine detail, so it can be made much smaller.
    final shrink = blur <= 0 ? 1.0 : (blur / 3).clamp(1.0, 16.0);
    final codec = await decode(
      buffer,
      getTargetSize: (width, height) {
        final fill = math.max(cover.width / width, cover.height / height);
        final scale = math.min(1.0, fill) / shrink;
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    if (blur <= 0) return ImageInfo(image: image);

    final size = Size(image.width.toDouble(), image.height.toDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..saveLayer(
        Offset.zero & size,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: blur / shrink,
            sigmaY: blur / shrink,
            tileMode: TileMode.clamp,
          ),
      )
      ..drawImage(image, Offset.zero, Paint())
      ..restore();
    assert(canvas.getSaveCount() == 1);
    final picture = recorder.endRecording();
    final blurred = await picture.toImage(image.width, image.height);
    picture.dispose();
    image.dispose();
    return ImageInfo(image: blurred);
  }

  @override
  bool operator ==(Object other) =>
      other is HarrborCoverImage &&
      other.file.path == file.path &&
      other.cover == cover &&
      other.blur == blur;

  @override
  int get hashCode => Object.hash(file.path, cover, blur);
}

/// The wallpaper: your picture when there is one, otherwise a quiet gradient.
class HarrborWallpaperBackdrop extends StatefulWidget {
  const HarrborWallpaperBackdrop({
    super.key,
    required this.wallpaperId,
    required this.child,
    this.photoFile,
    this.frame = const WallpaperFrame(),
    this.dim = 0,
    this.blur = 0,
    this.softVignette = true,
    this.loadAs,
  });

  /// Uses the picture as already loaded for a screen of this size. A small
  /// preview then shows at once instead of loading its own copy.
  final Size? loadAs;

  /// Gradient shown without a picture.
  final String wallpaperId;
  final File? photoFile;
  final WallpaperFrame frame;

  /// 0 to 1.
  final double dim;

  /// Logical pixels.
  final double blur;
  final bool softVignette;
  final Widget child;

  /// The picture exactly as the backdrop will ask for it, so it can be loaded
  /// before the first frame.
  static ImageProvider providerFor(
    File file, {
    required Size physicalSize,
    WallpaperFrame frame = const WallpaperFrame(),
    double physicalBlur = 0,
  }) =>
      HarrborCoverImage(
        file,
        cover: physicalSize * (frame.whole ? 1 : frame.zoom),
        blur: physicalBlur,
      );

  @override
  State<HarrborWallpaperBackdrop> createState() => _HarrborWallpaperBackdropState();
}

class _HarrborWallpaperBackdropState extends State<HarrborWallpaperBackdrop> {
  /// The picture on screen. A new one takes over only once it has loaded, so
  /// there is never an empty moment between two wallpapers.
  File? _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.photoFile;
  }

  @override
  void didUpdateWidget(covariant HarrborWallpaperBackdrop old) {
    super.didUpdateWidget(old);
    final next = widget.photoFile;
    if (next?.path == _shown?.path) return;
    final size = context.size;
    if (next == null || _shown == null || size == null) {
      _shown = next;
      return;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    precacheImage(
      HarrborWallpaperBackdrop.providerFor(
        next,
        physicalSize: size * dpr,
        frame: widget.frame,
        physicalBlur: widget.blur * dpr,
      ),
      context,
      onError: (_, __) {},
    ).then((_) {
      if (mounted && widget.photoFile?.path == next.path) {
        setState(() => _shown = next);
      }
    });
  }

  Widget _picture(File file, Size size, double dpr, HarrborWallpaperPreset preset) {
    final frame = widget.frame;
    Widget layer(BoxFit fit, double blur, {double zoom = 1}) => Image(
          image: HarrborCoverImage(
            file,
            cover: size * dpr * zoom,
            blur: blur * dpr,
          ),
          fit: fit,
          alignment: fit == BoxFit.cover ? frame.alignment : Alignment.center,
          width: double.infinity,
          height: double.infinity,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _WallpaperLayer(preset: preset),
        );
    if (frame.whole) {
      return Stack(
        fit: StackFit.expand,
        children: [
          layer(BoxFit.cover, math.max(24, widget.blur)),
          layer(BoxFit.contain, widget.blur),
        ],
      );
    }
    return ClipRect(
      child: Transform.scale(
        scale: frame.zoom,
        alignment: frame.alignment,
        child: layer(BoxFit.cover, widget.blur, zoom: frame.zoom),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final preset = HarrborWallpapers.byId(widget.wallpaperId);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final file = _shown;

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, box) => AnimatedSwitcher(
              duration: t.motionSlow,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              child: file == null
                  ? _WallpaperLayer(key: ValueKey(preset.id), preset: preset)
                  : KeyedSubtree(
                      key: ValueKey(file.path),
                      child: _picture(
                        file,
                        widget.loadAs ?? box.biggest,
                        dpr,
                        preset,
                      ),
                    ),
            ),
          ),
        ),
        if (widget.softVignette || widget.dim > 0)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withAlpha((widget.dim * 255).round()),
                gradient: !widget.softVignette
                    ? null
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          for (final a in const [0.24, 0.0, 0.0, 0.32])
                            Colors.black.withAlpha(
                              ((a + widget.dim * (1 - a)) * 255).round(),
                            ),
                        ],
                        stops: const [0.0, 0.25, 0.72, 1.0],
                      ),
              ),
            ),
          ),
        widget.child,
      ],
    );
  }
}

class _WallpaperLayer extends StatelessWidget {
  const _WallpaperLayer({super.key, required this.preset});

  final HarrborWallpaperPreset preset;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: preset.gradientColors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _AmbientOrb(
            alignment: preset.orbPrimaryAlignment,
            color: preset.orbPrimary,
            radius: 0.95,
          ),
          _AmbientOrb(
            alignment: preset.orbSecondaryAlignment,
            color: preset.orbSecondary,
            radius: 0.85,
          ),
        ],
      ),
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  const _AmbientOrb({
    required this.alignment,
    required this.color,
    required this.radius,
  });

  final Alignment alignment;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: alignment,
          radius: radius,
          colors: [color, Colors.transparent],
        ),
      ),
    );
  }
}
