import 'dart:io';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'app_icons.dart';

export 'app_icons.dart';

/// What was right-clicked or held on the home screen.
class HubTarget {
  const HubTarget(this.element, {this.itemId});

  final HomeElement element;

  /// Set for one app; null for the element itself.
  final String? itemId;

  @override
  bool operator ==(Object other) =>
      other is HubTarget && other.element == element && other.itemId == itemId;

  @override
  int get hashCode => Object.hash(element, itemId);
}

/// The home screen: wallpaper, logo, greeting, and the dock button with its
/// dial, or a grid of apps.
///
/// The live editor shows this same widget, so what you see there is what you
/// get.
class HubScreen extends StatelessWidget {
  const HubScreen({
    super.key,
    required this.look,
    required this.items,
    required this.photoFile,
    this.frame = const WallpaperFrame(),
    this.isDialOpen = false,
    this.onToggleDial,
    this.onOpenItem,
    this.onContext,
    this.onDragGreeting,
    this.onDragGreetingStart,
    this.selected,
    this.editing = false,
    this.showOfflinePill = false,
    this.onRetryConnection,
    this.showUpdateBadge = false,
    this.onOpenUpdates,
    this.foregroundVisible = true,
  });

  final HomeLook look;
  final List<HubItem> items;
  final File? photoFile;
  final WallpaperFrame frame;
  final bool isDialOpen;
  final VoidCallback? onToggleDial;
  final ValueChanged<String>? onOpenItem;

  /// Right-click, or press and hold, on a part of the screen. While [editing]
  /// a plain tap does the same.
  final void Function(HubTarget target, Offset position)? onContext;

  /// Vertical drag of the greeting, as a share of the screen height.
  final ValueChanged<double>? onDragGreeting;
  final VoidCallback? onDragGreetingStart;

  /// Outlined while its panel is open.
  final HubTarget? selected;
  final bool editing;
  final bool showOfflinePill;
  final VoidCallback? onRetryConnection;
  final bool showUpdateBadge;
  final VoidCallback? onOpenUpdates;

  /// False while a window covers the home screen: logo, greeting and dock fade
  /// out so they never show through it.
  final bool foregroundVisible;

  /// Source of the current time. Screenshot tests pin it.
  static DateTime Function() clock = DateTime.now;

  /// "Good morning," / "Good afternoon," / "Good evening," for the time of day.
  static String greetingPrefix([DateTime? at]) {
    final hour = (at ?? clock()).hour;
    if (hour < 12) return 'Good morning,';
    if (hour < 17) return 'Good afternoon,';
    return 'Good evening,';
  }

  /// The greeting as one line, for previews. Null when it is turned off.
  static String? greetingLine(HomeLook look) => switch (look.greetingMode) {
        HubGreetingMode.hidden => null,
        HubGreetingMode.custom => look.customGreeting.trim().isEmpty
            ? 'Harrbor'
            : look.customGreeting.trim(),
        HubGreetingMode.timeOfDay => '${greetingPrefix()} ${look.displayName}.',
      };

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborWallpaperBackdrop(
      wallpaperId: look.fallbackWallpaperId,
      photoFile: photoFile,
      frame: frame,
      dim: look(LookSliders.wallpaperDim),
      blur: look(LookSliders.wallpaperBlur),
      child: IgnorePointer(
        ignoring: !foregroundVisible,
        child: AnimatedOpacity(
          opacity: foregroundVisible ? 1 : 0,
          duration: t.motionFast,
          child: LayoutBuilder(builder: _foreground),
        ),
      ),
    );
  }

  Widget _target(HubTarget target, Widget child, {VoidCallback? onTap}) {
    final open = onContext;
    return _Outlined(
      active: selected == target,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: editing && open != null
            ? (d) => open(target, d.globalPosition)
            : (onTap == null ? null : (_) => onTap()),
        onSecondaryTapUp:
            open == null ? null : (d) => open(target, d.globalPosition),
        onLongPressStart:
            open == null ? null : (d) => open(target, d.globalPosition),
        child: child,
      ),
    );
  }

  Widget _foreground(BuildContext context, BoxConstraints box) {
    final wide = box.maxWidth >= HarrborTheme.desktopBreakpoint;
    final open = onContext;
    const background = HubTarget(HomeElement.wallpaper);

    final grid = look.layout == HubLauncherLayout.grid;
    final top = box.maxHeight * look(LookSliders.greetingHeight);
    return GestureDetector(
      // Around everything, so empty space between things counts too. Parts
      // with their own panel answer first.
      behavior: HitTestBehavior.opaque,
      onTapUp: editing && open != null
          ? (d) => open(background, d.globalPosition)
          : null,
      onSecondaryTapUp:
          open == null ? null : (d) => open(background, d.globalPosition),
      onLongPressStart:
          open == null ? null : (d) => open(background, d.globalPosition),
      child: Stack(
      fit: StackFit.expand,
      children: [
        SafeArea(
          child: SingleChildScrollView(
            // Only a full page of apps scrolls.
            physics: grid ? null : const NeverScrollableScrollPhysics(),
            child: Column(
              children: [
                SizedBox(height: top),
                _header(context, box, wide),
                if (grid) ...[
                  SizedBox(height: box.maxHeight * 0.07),
                  _grid(context, wide),
                ],
              ],
            ),
          ),
        ),
        if (showOfflinePill)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 16,
            left: 20,
            child: _pill(
              context,
              label: 'Offline',
              dot: HarrborTheme.tokensOf(context).statusWarning,
              onTap: onRetryConnection,
            ),
          ),
        if (look.layout == HubLauncherLayout.dial)
          HarrborHalfDial(
            innerItems: [
              for (final i in items)
                if (i.isInner) i.toDialItem(),
            ],
            outerItems: [
              for (final i in items)
                if (!i.isInner) i.toDialItem(),
            ],
            isOpen: isDialOpen,
            onToggleOpen: () => onToggleDial?.call(),
            onSelect: (id) {
              if (!editing) onOpenItem?.call(id);
            },
            onContext: open == null
                ? null
                : (id, at) => open(
                      id == null
                          ? HubTarget(isDialOpen ? HomeElement.dial : HomeElement.dock)
                          : HubTarget(HomeElement.icons, itemId: id),
                      at,
                    ),
            style: dialStyleOf(look),
          ),
      ],
      ),
    );
  }

  /// The dial and dock settings in [look], ready for the dial to draw.
  static HarrborDialStyle dialStyleOf(HomeLook look) => HarrborDialStyle(
        buttonScale: look(LookSliders.dockSize),
        buttonOpacity: look(LookSliders.dockTransparency),
        buttonBlur: look.dockBlur,
        buttonSide: look(LookSliders.dockSide),
        buttonLift: look(LookSliders.dockHeight),
        iconScale: look(LookSliders.dialIconSize),
        maxRings: look(LookSliders.dialRings).round(),
        perRing: look(LookSliders.dialPerRing).round(),
        gap: look(LookSliders.dialGap),
        inner: look(LookSliders.dialInner),
        opacity: look(LookSliders.dialTransparency),
        nameBubble: look.dialLabels == DialLabels.center,
        nameUnderIcons: look.dialLabels == DialLabels.all,
        round: look.roundIcons,
        vibrate: look.vibrate,
      );

  Widget _header(BuildContext context, BoxConstraints box, bool wide) {
    final t = HarrborTheme.tokensOf(context);
    final size = (wide ? 48.0 : 22.0) * look(LookSliders.greetingSize);
    final style = TextStyle(
      color: t.textPrimary,
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.48,
      height: 1.05,
      shadows: const [Shadow(color: Color(0x66000000), blurRadius: 18)],
    );
    final greeting = switch (look.greetingMode) {
      HubGreetingMode.hidden => null,
      HubGreetingMode.custom => Text(
          greetingLine(look)!,
          textAlign: TextAlign.center,
          style: style,
        ),
      HubGreetingMode.timeOfDay => Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${greetingPrefix()} ', style: style),
            HarrborUnderlineMorphText(text: '${look.displayName}.', style: style),
          ],
        ),
    };
    final drag = onDragGreeting;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: GestureDetector(
        onVerticalDragStart:
            drag == null ? null : (_) => onDragGreetingStart?.call(),
        onVerticalDragUpdate: drag == null
            ? null
            : (d) => drag(d.delta.dy / box.maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (look.showLogo)
              _target(
                const HubTarget(HomeElement.logo),
                Opacity(
                  opacity: look(LookSliders.logoOpacity),
                  child: HarrborBrandMark(
                    markId: look.logoId,
                    size: (wide ? 48 : 38) * look(LookSliders.logoSize),
                  ),
                ),
              ),
            if (look.showLogo && greeting != null) const SizedBox(height: 12),
            if (greeting != null)
              _target(
                const HubTarget(HomeElement.greeting),
                Opacity(
                  opacity: look(LookSliders.greetingOpacity),
                  child: greeting,
                ),
              ),
            if (showUpdateBadge) ...[
              const SizedBox(height: 12),
              _pill(
                context,
                label: 'An update is ready',
                dot: t.brandLightest,
                onTap: onOpenUpdates,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pill(
    BuildContext context, {
    required String label,
    required Color dot,
    VoidCallback? onTap,
  }) {
    final t = HarrborTheme.tokensOf(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: t.menuFill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: t.glassBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, bool wide) {
    final t = HarrborTheme.tokensOf(context);
    final scale = look(LookSliders.gridIconSize);
    final spacing = look(LookSliders.gridSpacing);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: (wide ? 28 : 18) * spacing,
            runSpacing: (wide ? 24 : 18) * spacing,
            children: [
              for (final item in items)
                _target(
                  HubTarget(HomeElement.icons, itemId: item.id),
                  SizedBox(
                    key: ValueKey('grid_${item.id}'),
                    width: 82 * scale,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HarrborAppIcon(
                          icon: item.icon,
                          size: 64 * scale,
                          color: item.color,
                          round: look.roundIcons,
                          supported: item.isSupportedHere,
                          image: item.image,
                        ),
                        if (look.iconNames) ...[
                          const SizedBox(height: 8),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: t.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              shadows: const [
                                Shadow(color: Color(0xAA000000), blurRadius: 8),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  onTap: () => onOpenItem?.call(item.id),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Accent outline around the part whose panel is open. Takes no space, so
/// nothing moves when it appears.
class _Outlined extends StatelessWidget {
  const _Outlined({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    final t = HarrborTheme.tokensOf(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: -10,
          right: -10,
          top: -8,
          bottom: -8,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(t.radiusMd),
                border: Border.all(color: t.brandLightest, width: 1.5),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
