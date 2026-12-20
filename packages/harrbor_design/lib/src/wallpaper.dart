import 'dart:io';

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

/// Full-bleed wallpaper layer showing a synced local photo ([photoFile]) when
/// available, or falling back gracefully to [wallpaperId]'s dark ambient gradient.
class HarrborWallpaperBackdrop extends StatelessWidget {
  const HarrborWallpaperBackdrop({
    super.key,
    required this.wallpaperId,
    required this.child,
    this.photoFile,
    this.softVignette = true,
    this.cacheWidth,
  });

  final String wallpaperId;
  final File? photoFile;
  final bool softVignette;
  final int? cacheWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final preset = HarrborWallpapers.byId(wallpaperId);
    final hasPhoto = photoFile != null && photoFile!.existsSync();

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: AnimatedSwitcher(
            duration: t.motionSlow,
            switchInCurve: Curves.ease,
            switchOutCurve: Curves.ease,
            child: hasPhoto
                ? SizedBox.expand(
                    key: ValueKey('photo_${photoFile!.path}_$cacheWidth'),
                    child: Image.file(
                      photoFile!,
                      fit: BoxFit.cover,
                      cacheWidth: cacheWidth,
                      filterQuality: cacheWidth != null
                          ? FilterQuality.low
                          : FilterQuality.medium,
                      gaplessPlayback: true,
                      errorBuilder: (context, error, stackTrace) =>
                          _WallpaperLayer(preset: preset),
                    ),
                  )
                : _WallpaperLayer(
                    key: ValueKey(preset.id),
                    preset: preset,
                  ),
          ),
        ),
        if (softVignette)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0x3D000000),
                    Colors.transparent,
                    Colors.transparent,
                    const Color(0x52000000),
                  ],
                  stops: const [0.0, 0.25, 0.72, 1.0],
                ),
              ),
            ),
          ),
        child,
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
