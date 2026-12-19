import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Definition of a built-in ambient dark wallpaper preset.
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

/// Curated local wallpaper presets tuned for dark glassmorphism contrast.
class HarrborWallpapers {
  const HarrborWallpapers._();

  static const List<HarrborWallpaperPreset> presets = [
    HarrborWallpaperPreset(
      id: 'midnight_anchor',
      name: 'Midnight Anchor',
      description: 'Deep navy base with muted teal and warm amber glow.',
      gradientColors: [
        Color(0xFF060911),
        Color(0xFF0C1524),
        Color(0xFF090B10),
      ],
      orbPrimary: Color(0x551F6F8B),
      orbSecondary: Color(0x44D4AF37),
      orbPrimaryAlignment: Alignment(-0.7, -0.55),
      orbSecondaryAlignment: Alignment(0.75, 0.45),
    ),
    HarrborWallpaperPreset(
      id: 'obsidian_gold',
      name: 'Obsidian Gold',
      description: 'Charcoal backdrop with soft brass light refraction.',
      gradientColors: [
        Color(0xFF09090B),
        Color(0xFF141210),
        Color(0xFF08080A),
      ],
      orbPrimary: Color(0x4DD4AF37),
      orbSecondary: Color(0x336C5220),
      orbPrimaryAlignment: Alignment(0.55, -0.45),
      orbSecondaryAlignment: Alignment(-0.65, 0.55),
    ),
    HarrborWallpaperPreset(
      id: 'deep_nebula',
      name: 'Deep Nebula',
      description: 'Slate indigo base with restrained violet and cyan accents.',
      gradientColors: [
        Color(0xFF070712),
        Color(0xFF131128),
        Color(0xFF07090F),
      ],
      orbPrimary: Color(0x555B4B9E),
      orbSecondary: Color(0x441B7A96),
      orbPrimaryAlignment: Alignment(-0.55, -0.35),
      orbSecondaryAlignment: Alignment(0.65, 0.35),
    ),
    HarrborWallpaperPreset(
      id: 'slate_horizon',
      name: 'Slate Horizon',
      description: 'Minimal blue-grey gradient built for quiet focus.',
      gradientColors: [
        Color(0xFF0A0E14),
        Color(0xFF161E29),
        Color(0xFF090C10),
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

/// Full-bleed ambient wallpaper layer with smooth crossfade and legibility scrims.
class HarrborWallpaperBackdrop extends StatelessWidget {
  const HarrborWallpaperBackdrop({
    super.key,
    required this.wallpaperId,
    required this.child,
  });

  final String wallpaperId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final preset = HarrborWallpapers.byId(wallpaperId);

    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: t.motionSlow,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          child: _WallpaperLayer(
            key: ValueKey(preset.id),
            preset: preset,
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  t.scrimTop,
                  Colors.transparent,
                  Colors.transparent,
                  t.scrimBottom,
                ],
                stops: const [0.0, 0.28, 0.68, 1.0],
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
