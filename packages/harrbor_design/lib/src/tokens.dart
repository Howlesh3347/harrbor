import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Semantic design tokens for Harrbor Native following the UmbrelOS 2.0 dark-glass
/// language (`umbrel-tokens.json`).
///
/// Screens consume these tokens via `HarrborTheme.tokensOf(context)` rather than
/// hardcoding colors, borders, radii, or spacing inline.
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
    this.brandLighter = const Color(0xFF009DA8),
    this.brandLightest = const Color(0xFF00C3D1),
    this.windowFill = const Color(0xF2090A0D),
    this.windowBorder = const Color(0x1FFFFFFF),
    this.cardBorder = const Color(0x12FFFFFF),
    this.logFill = const Color(0xFF020203),
    this.dialogFill = const Color(0xFF16171C),
    this.menuFill = const Color(0xF2141418),
    this.meterTrack = const Color(0x1AFFFFFF),
    this.dockButton = const Color(0xB80C0C10),
    this.appIconFill = const Color(0xD81B1D24),
    this.textTitle = const Color(0xE6FFFFFF),
    this.textHeading = const Color(0xBFFFFFFF),
    this.textLabel = const Color(0x73FFFFFF),
    this.iconTileBorder = const Color(0x40FFFFFF),
    this.buttonFill = const Color(0x1AFFFFFF),
    this.tabBarFill = const Color(0x0FFFFFFF),
    this.groupFill = const Color(0x0AFFFFFF),
    this.edgeFill = const Color(0x08FFFFFF),
    this.radiusSheet = 40.0,
    this.radiusWindow = 24.0,
    this.radiusToast = 18.0,
    this.radiusIconTile = 8.0,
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

  // UmbrelOS 2.0 extended tokens.
  final Color brandLighter;
  final Color brandLightest;
  final Color windowFill;
  final Color windowBorder;
  final Color cardBorder;
  final Color logFill;
  final Color dialogFill;
  final Color menuFill;
  final Color meterTrack;
  final Color dockButton;
  final Color appIconFill;
  final Color textTitle;
  final Color textHeading;
  final Color textLabel;
  final Color iconTileBorder;
  final Color buttonFill;
  final Color tabBarFill;
  final Color groupFill;
  final Color edgeFill;
  final double radiusSheet;
  final double radiusWindow;
  final double radiusToast;
  final double radiusIconTile;

  static const HarrborThemeTokens darkDefaults = HarrborThemeTokens(
    canvas: Color(0xFF07070A),
    surface: Color(0xB3000000),
    surfaceElevated: Color(0x0AFFFFFF),
    surfaceSubtle: Color(0x08FFFFFF),
    borderSubtle: Color(0x14FFFFFF),
    borderStrong: Color(0x33FFFFFF),
    accentFrameBorder: Color(0xFF009DA8),
    accent: Color(0xFF007780),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xBFFFFFFF),
    textMuted: Color(0x66FFFFFF),
    statusHealthy: Color(0xFF34C759),
    statusWarning: Color(0xFFF5A623),
    statusError: Color(0xFFE03E3E),
    glassFill: Color(0xB3000000),
    glassFillLite: Color(0xE60C0C10),
    glassBorder: Color(0x1AFFFFFF),
    glassHighlight: Color(0x14FFFFFF),
    scrimTop: Color(0x4D000000),
    scrimBottom: Color(0x66000000),
    glassBlurSigma: 20.0,
    spaceXs: 4,
    spaceSm: 8,
    spaceMd: 16,
    spaceLg: 24,
    spaceXl: 32,
    radiusSm: 8,
    radiusMd: 16,
    radiusLg: 24,
    motionFast: Duration(milliseconds: 180),
    motionNormal: Duration(milliseconds: 300),
    motionSlow: Duration(milliseconds: 700),
    brandLighter: Color(0xFF009DA8),
    brandLightest: Color(0xFF00C3D1),
    dockButton: Color(0xB80C0C10),
    textTitle: Color(0xE6FFFFFF),
    textHeading: Color(0xBFFFFFFF),
    textLabel: Color(0x73FFFFFF),
    iconTileBorder: Color(0x40FFFFFF),
    buttonFill: Color(0x1AFFFFFF),
    tabBarFill: Color(0x0FFFFFFF),
    groupFill: Color(0x0AFFFFFF),
    edgeFill: Color(0x08FFFFFF),
    radiusSheet: 40.0,
    radiusWindow: 24.0,
    radiusToast: 18.0,
    radiusIconTile: 8.0,
  );

  /// Derives a complete token set using [brand], steering red/orange hues to
  /// Harrbor's teal so alerts/errors keep unambiguous red contrast, and using
  /// readable lightness values (40%, 48%, and 62%) on dark glass surfaces.
  HarrborThemeTokens withBrand(Color brand) {
    var hsl = HSLColor.fromColor(brand);
    if (hsl.hue < 28.0 || hsl.hue > 335.0) {
      hsl = HSLColor.fromColor(const Color(0xFF0E7C86));
    }
    final sat = hsl.saturation.clamp(0.45, 0.78);
    final base = hsl.withSaturation(sat).withLightness(0.40).toColor();
    final lighter = hsl.withSaturation(sat).withLightness(0.48).toColor();
    final lightest = hsl.withSaturation(sat).withLightness(0.62).toColor();
    return copyWith(
      accent: base,
      accentFrameBorder: lighter,
      brandLighter: lighter,
      brandLightest: lightest,
    );
  }

  /// Applies how see-through windows and menus are (0 clear, 1 solid).
  HarrborThemeTokens withGlass({required double window, required double menu}) =>
      copyWith(
        windowFill: windowFill.withAlpha((window * 255).round()),
        menuFill: menuFill.withAlpha((menu * 255).round()),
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
    Color? brandLighter,
    Color? brandLightest,
    Color? windowFill,
    Color? windowBorder,
    Color? cardBorder,
    Color? logFill,
    Color? dialogFill,
    Color? menuFill,
    Color? meterTrack,
    Color? dockButton,
    Color? appIconFill,
    Color? textTitle,
    Color? textHeading,
    Color? textLabel,
    Color? iconTileBorder,
    Color? buttonFill,
    Color? tabBarFill,
    Color? groupFill,
    Color? edgeFill,
    double? radiusSheet,
    double? radiusWindow,
    double? radiusToast,
    double? radiusIconTile,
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
      brandLighter: brandLighter ?? this.brandLighter,
      brandLightest: brandLightest ?? this.brandLightest,
      windowFill: windowFill ?? this.windowFill,
      windowBorder: windowBorder ?? this.windowBorder,
      cardBorder: cardBorder ?? this.cardBorder,
      logFill: logFill ?? this.logFill,
      dialogFill: dialogFill ?? this.dialogFill,
      menuFill: menuFill ?? this.menuFill,
      meterTrack: meterTrack ?? this.meterTrack,
      dockButton: dockButton ?? this.dockButton,
      appIconFill: appIconFill ?? this.appIconFill,
      textTitle: textTitle ?? this.textTitle,
      textHeading: textHeading ?? this.textHeading,
      textLabel: textLabel ?? this.textLabel,
      iconTileBorder: iconTileBorder ?? this.iconTileBorder,
      buttonFill: buttonFill ?? this.buttonFill,
      tabBarFill: tabBarFill ?? this.tabBarFill,
      groupFill: groupFill ?? this.groupFill,
      edgeFill: edgeFill ?? this.edgeFill,
      radiusSheet: radiusSheet ?? this.radiusSheet,
      radiusWindow: radiusWindow ?? this.radiusWindow,
      radiusToast: radiusToast ?? this.radiusToast,
      radiusIconTile: radiusIconTile ?? this.radiusIconTile,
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
      brandLighter: Color.lerp(brandLighter, other.brandLighter, t)!,
      brandLightest: Color.lerp(brandLightest, other.brandLightest, t)!,
      windowFill: Color.lerp(windowFill, other.windowFill, t)!,
      windowBorder: Color.lerp(windowBorder, other.windowBorder, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      logFill: Color.lerp(logFill, other.logFill, t)!,
      dialogFill: Color.lerp(dialogFill, other.dialogFill, t)!,
      menuFill: Color.lerp(menuFill, other.menuFill, t)!,
      meterTrack: Color.lerp(meterTrack, other.meterTrack, t)!,
      dockButton: Color.lerp(dockButton, other.dockButton, t)!,
      appIconFill: Color.lerp(appIconFill, other.appIconFill, t)!,
      textTitle: Color.lerp(textTitle, other.textTitle, t)!,
      textHeading: Color.lerp(textHeading, other.textHeading, t)!,
      textLabel: Color.lerp(textLabel, other.textLabel, t)!,
      iconTileBorder: Color.lerp(iconTileBorder, other.iconTileBorder, t)!,
      buttonFill: Color.lerp(buttonFill, other.buttonFill, t)!,
      tabBarFill: Color.lerp(tabBarFill, other.tabBarFill, t)!,
      groupFill: Color.lerp(groupFill, other.groupFill, t)!,
      edgeFill: Color.lerp(edgeFill, other.edgeFill, t)!,
      radiusSheet: lerpDouble(radiusSheet, other.radiusSheet, t)!,
      radiusWindow: lerpDouble(radiusWindow, other.radiusWindow, t)!,
      radiusToast: lerpDouble(radiusToast, other.radiusToast, t)!,
      radiusIconTile: lerpDouble(radiusIconTile, other.radiusIconTile, t)!,
    );
  }
}

/// Theme factory for Harrbor Native.
class HarrborTheme {
  const HarrborTheme._();

  static const double desktopBreakpoint = 768;
  static const double mobileBreakpoint = 600;

  static ThemeData dark([
    HarrborThemeTokens tokens = HarrborThemeTokens.darkDefaults,
  ]) {
    final scheme = ColorScheme.dark(
      surface: const Color(0xFF0D0D10),
      primary: tokens.accent,
      onPrimary: tokens.textPrimary,
      secondary: tokens.brandLighter,
      onSecondary: tokens.textPrimary,
      onSurface: tokens.textPrimary,
      error: tokens.statusError,
      onError: tokens.textPrimary,
    );

    final baseText = ThemeData.dark().textTheme.apply(
          fontFamily: 'Inter',
          bodyColor: tokens.textPrimary,
          displayColor: tokens.textPrimary,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Inter',
      colorScheme: scheme,
      scaffoldBackgroundColor: tokens.canvas,
      dividerColor: tokens.borderSubtle,
      textTheme: baseText,
      switchTheme: SwitchThemeData(
        // Its right edge lines up with the other controls.
        padding: EdgeInsets.zero,
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.accent;
          }
          return const Color(0x26FFFFFF);
        }),
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.textPrimary,
          backgroundColor: tokens.buttonFill,
          side: BorderSide(color: tokens.borderStrong, width: 0.75),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.2,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.accent,
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xF00D0D11),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusWindow),
          side: BorderSide(color: tokens.glassBorder),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: const Color(0xCC0A0A0D),
        indicatorColor: tokens.accent,
        selectedIconTheme: const IconThemeData(color: Colors.white),
        unselectedIconTheme: IconThemeData(color: tokens.textSecondary),
        selectedLabelTextStyle: TextStyle(
          color: tokens.textPrimary,
          fontFamily: 'Inter',
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: tokens.textMuted,
          fontFamily: 'Inter',
          fontSize: 12,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xCC0A0A0D),
        indicatorColor: tokens.accent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            color: selected ? tokens.textPrimary : tokens.textMuted,
            fontFamily: 'Inter',
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            fontSize: 12,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? Colors.white : tokens.textSecondary,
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
