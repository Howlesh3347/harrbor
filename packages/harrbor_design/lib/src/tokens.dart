import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Semantic design tokens for Harrbor Native.
///
/// Screens consume these tokens via `HarrborTheme.tokensOf(context)` rather
/// than hardcoding colors, borders, radii, or spacing inline.
@immutable
class HarrborThemeTokens extends ThemeExtension<HarrborThemeTokens> {
  const HarrborThemeTokens({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSubtle,
    required this.borderSubtle,
    required this.borderStrong,
    required this.accentFrameBorder,
    required this.accent,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.statusHealthy,
    required this.statusWarning,
    required this.statusError,
    required this.glassFill,
    required this.glassFillLite,
    required this.glassBorder,
    required this.glassHighlight,
    required this.scrimTop,
    required this.scrimBottom,
    required this.glassBlurSigma,
    required this.spaceXs,
    required this.spaceSm,
    required this.spaceMd,
    required this.spaceLg,
    required this.spaceXl,
    required this.radiusSm,
    required this.radiusMd,
    required this.radiusLg,
    required this.motionFast,
    required this.motionNormal,
    required this.motionSlow,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceSubtle;
  final Color borderSubtle;
  final Color borderStrong;
  final Color accentFrameBorder;
  final Color accent;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color statusHealthy;
  final Color statusWarning;
  final Color statusError;
  final Color glassFill;
  final Color glassFillLite;
  final Color glassBorder;
  final Color glassHighlight;
  final Color scrimTop;
  final Color scrimBottom;
  final double glassBlurSigma;
  final double spaceXs;
  final double spaceSm;
  final double spaceMd;
  final double spaceLg;
  final double spaceXl;
  final double radiusSm;
  final double radiusMd;
  final double radiusLg;
  final Duration motionFast;
  final Duration motionNormal;
  final Duration motionSlow;

  static const HarrborThemeTokens darkDefaults = HarrborThemeTokens(
    canvas: Color(0xFF0A0B0D),
    surface: Color(0xFF14161A),
    surfaceElevated: Color(0xFF1C1F25),
    surfaceSubtle: Color(0xFF101216),
    borderSubtle: Color(0xFF262A33),
    borderStrong: Color(0xFF383E4B),
    accentFrameBorder: Color(0xFFD4AF37),
    accent: Color(0xFFD4AF37),
    textPrimary: Color(0xFFF3F4F6),
    textSecondary: Color(0xFFB4BAC6),
    textMuted: Color(0xFF7D8596),
    statusHealthy: Color(0xFF34C759),
    statusWarning: Color(0xFFF5A623),
    statusError: Color(0xFFFF5A5F),
    glassFill: Color(0xA312141A),
    glassFillLite: Color(0xED12141A),
    glassBorder: Color(0x2EFFFFFF),
    glassHighlight: Color(0x1AFFFFFF),
    scrimTop: Color(0x99080A0E),
    scrimBottom: Color(0xCC080A0E),
    glassBlurSigma: 18.0,
    spaceXs: 4,
    spaceSm: 8,
    spaceMd: 16,
    spaceLg: 24,
    spaceXl: 32,
    radiusSm: 8,
    radiusMd: 12,
    radiusLg: 16,
    motionFast: Duration(milliseconds: 150),
    motionNormal: Duration(milliseconds: 240),
    motionSlow: Duration(milliseconds: 420),
  );

  @override
  HarrborThemeTokens copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceSubtle,
    Color? borderSubtle,
    Color? borderStrong,
    Color? accentFrameBorder,
    Color? accent,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? statusHealthy,
    Color? statusWarning,
    Color? statusError,
    Color? glassFill,
    Color? glassFillLite,
    Color? glassBorder,
    Color? glassHighlight,
    Color? scrimTop,
    Color? scrimBottom,
    double? glassBlurSigma,
    double? spaceXs,
    double? spaceSm,
    double? spaceMd,
    double? spaceLg,
    double? spaceXl,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    Duration? motionFast,
    Duration? motionNormal,
    Duration? motionSlow,
  }) {
    return HarrborThemeTokens(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      accentFrameBorder: accentFrameBorder ?? this.accentFrameBorder,
      accent: accent ?? this.accent,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      statusHealthy: statusHealthy ?? this.statusHealthy,
      statusWarning: statusWarning ?? this.statusWarning,
      statusError: statusError ?? this.statusError,
      glassFill: glassFill ?? this.glassFill,
      glassFillLite: glassFillLite ?? this.glassFillLite,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      scrimTop: scrimTop ?? this.scrimTop,
      scrimBottom: scrimBottom ?? this.scrimBottom,
      glassBlurSigma: glassBlurSigma ?? this.glassBlurSigma,
      spaceXs: spaceXs ?? this.spaceXs,
      spaceSm: spaceSm ?? this.spaceSm,
      spaceMd: spaceMd ?? this.spaceMd,
      spaceLg: spaceLg ?? this.spaceLg,
      spaceXl: spaceXl ?? this.spaceXl,
      radiusSm: radiusSm ?? this.radiusSm,
      radiusMd: radiusMd ?? this.radiusMd,
      radiusLg: radiusLg ?? this.radiusLg,
      motionFast: motionFast ?? this.motionFast,
      motionNormal: motionNormal ?? this.motionNormal,
      motionSlow: motionSlow ?? this.motionSlow,
    );
  }

  @override
  HarrborThemeTokens lerp(ThemeExtension<HarrborThemeTokens>? other, double t) {
    if (other is! HarrborThemeTokens) return this;
    return HarrborThemeTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      accentFrameBorder:
          Color.lerp(accentFrameBorder, other.accentFrameBorder, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      statusHealthy: Color.lerp(statusHealthy, other.statusHealthy, t)!,
      statusWarning: Color.lerp(statusWarning, other.statusWarning, t)!,
      statusError: Color.lerp(statusError, other.statusError, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassFillLite: Color.lerp(glassFillLite, other.glassFillLite, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      glassHighlight: Color.lerp(glassHighlight, other.glassHighlight, t)!,
      scrimTop: Color.lerp(scrimTop, other.scrimTop, t)!,
      scrimBottom: Color.lerp(scrimBottom, other.scrimBottom, t)!,
      glassBlurSigma: lerpDouble(glassBlurSigma, other.glassBlurSigma, t)!,
      spaceXs: spaceXs,
      spaceSm: spaceSm,
      spaceMd: spaceMd,
      spaceLg: spaceLg,
      spaceXl: spaceXl,
      radiusSm: radiusSm,
      radiusMd: radiusMd,
      radiusLg: radiusLg,
      motionFast: motionFast,
      motionNormal: motionNormal,
      motionSlow: motionSlow,
    );
  }
}

/// Theme factory for Harrbor Native.
class HarrborTheme {
  const HarrborTheme._();

  static const double desktopBreakpoint = 900;
  static const double mobileBreakpoint = 600;

  static ThemeData dark([
    HarrborThemeTokens tokens = HarrborThemeTokens.darkDefaults,
  ]) {
    final scheme = ColorScheme.dark(
      surface: tokens.surface,
      primary: tokens.accent,
      onPrimary: tokens.canvas,
      secondary: tokens.surfaceElevated,
      onSecondary: tokens.textPrimary,
      onSurface: tokens.textPrimary,
      error: tokens.statusError,
      onError: tokens.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: tokens.canvas,
      dividerColor: tokens.borderSubtle,
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: tokens.surfaceSubtle,
        indicatorColor: tokens.surfaceElevated,
        selectedIconTheme: IconThemeData(color: tokens.accent),
        unselectedIconTheme: IconThemeData(color: tokens.textSecondary),
        selectedLabelTextStyle: TextStyle(
          color: tokens.textPrimary,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: tokens.textMuted,
          fontSize: 12,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tokens.surfaceSubtle,
        indicatorColor: tokens.surfaceElevated,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            color: selected ? tokens.textPrimary : tokens.textMuted,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            fontSize: 12,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? tokens.accent : tokens.textSecondary,
          );
        }),
      ),
      extensions: [tokens],
    );
  }

  static HarrborThemeTokens tokensOf(BuildContext context) {
    return Theme.of(context).extension<HarrborThemeTokens>() ??
        HarrborThemeTokens.darkDefaults;
  }
}
