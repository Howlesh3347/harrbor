import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_logo.dart';
import 'tokens.dart';

/// An app on one of the rings of [HarrborHalfDial].
@immutable
class HarrborHalfDialItem {
  const HarrborHalfDialItem({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    this.isInner = false,
    this.ring,
    this.iconBgColor,
    this.isExternal = false,
    this.isSupportedHere = true,
    this.image,
  });

  final String id;
  final String label;
  final String subtitle;
  final IconData icon;

  /// Belongs on the ring next to the button, unless [ring] says otherwise.
  final bool isInner;

  /// The ring chosen for it, 1 next to the button. Null: placed by itself.
  final int? ring;
  final Color? iconBgColor;
  final bool isExternal;
  final bool isSupportedHere;

  /// The app's own logo, shown instead of [icon].
  final ImageProvider? image;
}

/// Size, spacing and glass of the dock button and its dial.
@immutable
class HarrborDialStyle {
  const HarrborDialStyle({
    this.buttonScale = 1,
    this.buttonOpacity = 0.95,
    this.buttonBlur = 0,
    this.buttonSide = 0,
    this.buttonLift = 0,
    this.iconScale = 1,
    this.maxRings = 2,
    this.perRing = 7,
    this.gap = 1,
    this.inner = 1,
    this.opacity = 0.72,
    this.nameBubble = true,
    this.nameUnderIcons = false,
    this.round = true,
    this.vibrate = true,
  });

  final double buttonScale;
  final double buttonOpacity;
  final double buttonBlur;

  /// Share of the screen width, 0 in the middle.
  final double buttonSide;

  /// Share of the screen height above the usual place.
  final double buttonLift;
  final double iconScale;

  /// App rings around the inner ring.
  final int maxRings;
  final int perRing;
  final double gap;
  final double inner;
  final double opacity;
  final bool nameBubble;
  final bool nameUnderIcons;
  final bool round;
  final bool vibrate;
}

/// Where everything on the dial goes for one screen size. Kept apart from the
/// widget so tests can check that nothing overlaps or leaves the screen.
@immutable
class HarrborDialGeometry {
  const HarrborDialGeometry._({
    required this.disc,
    required this.radii,
    required this.icon,
    required this.button,
    required this.center,
  });

  factory HarrborDialGeometry.forScreen(
    Size screen, {
    required HarrborDialStyle style,
    required int rings,
    double bottomPadding = 0,
  }) {
    final wide = screen.width >= HarrborTheme.desktopBreakpoint;
    final base = wide
        ? (screen.width * 0.25).clamp(245.0, 290.0)
        : (screen.width * 0.49).clamp(150.0, 225.0);
    final button = 74.0 * style.buttonScale;
    var icon = (wide ? 56.0 : 48.0) * style.iconScale;
    final names = style.nameUnderIcons ? 16.0 : 0.0;
    final first = math.max(
      base * 0.5 * style.inner,
      button / 2 + icon * 0.62 + 6 + names,
    );
    final step = math.max(base * 0.31 * style.gap, icon * 1.1 + names);
    var radii = [for (var i = 0; i < rings; i++) first + step * i];
    var disc = radii.last + icon / 2 + base * 0.09 + names / 2;

    final lift = screen.height * style.buttonLift;
    final centerY = 29.0 + bottomPadding + lift + button / 2;
    // Never larger than the screen: everything shrinks together.
    final room = math.min(
      screen.width / 2 - 2,
      math.max(120.0, screen.height - centerY - 24),
    );
    if (disc > room) {
      final k = room / disc;
      icon *= k;
      disc = room;
      radii = [for (final r in radii) r * k];
    }
    final reach = math.max(0.0, screen.width / 2 - math.max(button / 2 + 8, 0));
    return HarrborDialGeometry._(
      disc: disc,
      radii: radii,
      icon: icon,
      button: button,
      center: Offset(
        screen.width / 2 +
            (screen.width * style.buttonSide).clamp(-reach, reach),
        screen.height - centerY,
      ),
    );
  }

  final double disc;
  final List<double> radii;
  final double icon;
  final double button;

  /// Middle of the dock button, which is also the middle of the dial.
  final Offset center;

  static const double startAngle = math.pi * 1.1;
  static const double endAngle = math.pi * 1.9;

  /// Angle of item [index] of [count] on a ring that shows [visible] at once.
  static double angleOf(int index, int count, int visible, [double turn = 0]) {
    if (count <= 1) return (startAngle + endAngle) / 2;
    if (count <= visible) {
      // Few icons sit closer together instead of spreading to the ends.
      final span = math.min(endAngle - startAngle, 0.72 * (count - 1));
      final from = (startAngle + endAngle - span) / 2;
      return from + span * index / (count - 1);
    }
    final gap = (endAngle - startAngle) / math.max(1, visible - 1);
    return startAngle + gap * index + turn;
  }
}

/// Dock button at the bottom of the home screen that opens a half-circle dial
/// of apps. Rings with more apps than fit turn by dragging or with the wheel.
class HarrborHalfDial extends StatefulWidget {
  const HarrborHalfDial({
    super.key,
    required this.items,
    required this.isOpen,
    required this.onToggleOpen,
    required this.onSelect,
    this.style = const HarrborDialStyle(),
    this.onContext,
  });

  /// In the order they are shown.
  final List<HarrborHalfDialItem> items;
  final bool isOpen;
  final VoidCallback onToggleOpen;
  final ValueChanged<String> onSelect;
  final HarrborDialStyle style;

  /// Right-click or press-and-hold. The id is null for the dock button.
  final void Function(String? itemId, Offset position)? onContext;

  /// Who goes on which ring. Apps with a chosen ring go there. The others go to
  /// the ring next to the button, or fill the rings around it, where the last
  /// ring takes whatever is left and turns when that is more than fits. Within
  /// a ring the order of [items] stays.
  static List<List<HarrborHalfDialItem>> ringsOf(
    List<HarrborHalfDialItem> items,
    HarrborDialStyle style,
  ) {
    final per = math.max(1, style.perRing);
    final rings = [for (var i = 0; i <= style.maxRings; i++) <HarrborHalfDialItem>{}];
    final last = rings.length - 1;
    for (final item in items) {
      if (item.ring case final ring?) rings[(ring - 1).clamp(0, last)].add(item);
    }
    final chosen = rings.any((r) => r.isNotEmpty);
    for (final item in items) {
      if (item.ring != null) continue;
      var ring = item.isInner ? 0 : 1;
      while (ring > 0 && ring < last && rings[ring].length >= per) {
        ring++;
      }
      rings[ring].add(item);
    }
    final sorted = [
      for (final ring in rings) [for (final item in items) if (ring.contains(item)) item],
    ];
    while (sorted.length > 1 && sorted.last.isEmpty) {
      sorted.removeLast();
    }
    // Nothing belongs next to the button: the others move in.
    if (!chosen && sorted.length > 1 && sorted.first.isEmpty) sorted.removeAt(0);
    return sorted;
  }

  @override
  State<HarrborHalfDial> createState() => _HarrborHalfDialState();
}

class _HarrborHalfDialState extends State<HarrborHalfDial>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  HarrborHalfDialItem? _hovered;
  bool _dockHovered = false;
  bool _dockPressed = false;

  /// How far each ring is turned, and the one being dragged.
  final Map<int, double> _turns = {};
  int? _dragged;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 200),
      value: widget.isOpen ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant HarrborHalfDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isOpen == oldWidget.isOpen) return;
    if (widget.isOpen) {
      _controller.forward();
    } else {
      _hovered = null;
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<List<HarrborHalfDialItem>> get _rings =>
      HarrborHalfDial.ringsOf(widget.items, widget.style);

  int _visibleOn(List<List<HarrborHalfDialItem>> rings, int ring) =>
      ring == 0 && rings.first.any((i) => i.isInner || i.ring != null)
          ? 9
          : widget.style.perRing;

  double _gapOn(int visible) =>
      (HarrborDialGeometry.endAngle - HarrborDialGeometry.startAngle) /
      math.max(1, visible - 1);

  double _turnOf(List<List<HarrborHalfDialItem>> rings, int ring) {
    final visible = _visibleOn(rings, ring);
    final extra = rings[ring].length - visible;
    if (extra <= 0) return 0;
    return (_turns[ring] ?? 0).clamp(-_gapOn(visible) * extra, 0.0);
  }

  /// The ring that turns at [at]: of those with more apps than fit, the nearest.
  int? _ringAt(Offset at, HarrborDialGeometry g) {
    final rings = _rings;
    final away = (at - Offset(g.disc, g.disc)).distance;
    int? nearest;
    for (var ring = 0; ring < rings.length; ring++) {
      if (rings[ring].length <= _visibleOn(rings, ring)) continue;
      if (nearest == null ||
          (g.radii[ring] - away).abs() < (g.radii[nearest] - away).abs()) {
        nearest = ring;
      }
    }
    return nearest;
  }

  void _turnBy(int? ring, double radians) {
    final rings = _rings;
    if (ring == null || ring >= rings.length) return;
    final visible = _visibleOn(rings, ring);
    final extra = rings[ring].length - visible;
    if (extra <= 0) return;
    final gap = _gapOn(visible);
    final now = _turnOf(rings, ring);
    final next = (now + radians).clamp(-gap * extra, 0.0);
    if (next == now) return;
    if (widget.style.vibrate && (next / gap).round() != (now / gap).round()) {
      HapticFeedback.selectionClick();
    }
    setState(() => _turns[ring] = next);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final style = widget.style;
    final rings = _rings;

    return LayoutBuilder(
      builder: (context, box) {
        final g = HarrborDialGeometry.forScreen(
          box.biggest,
          style: style,
          rings: rings.length,
          bottomPadding: bottomPad,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final raw = _controller.value;
                if (raw <= 0.001) return const SizedBox.shrink();
                final scale = widget.isOpen
                    ? Curves.easeOutBack.transform(raw)
                    : Curves.easeInCubic.transform(raw);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // Tap anywhere else to close. The wallpaper stays bright.
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onToggleOpen,
                    ),
                    Positioned(
                      left: g.center.dx - g.disc,
                      top: g.center.dy - g.disc,
                      width: g.disc * 2,
                      height: g.disc * 2,
                      child: Transform.scale(
                        scale: scale.clamp(0.0, 1.08),
                        child: Opacity(
                          opacity: raw.clamp(0.0, 1.0),
                          child: _disc(t, g, rings, raw),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            Positioned(
              left: g.center.dx - g.button / 2,
              top: g.center.dy - g.button / 2,
              width: g.button,
              height: g.button,
              child: _dockButton(t),
            ),
          ],
        );
      },
    );
  }

  Widget _disc(
    HarrborThemeTokens t,
    HarrborDialGeometry g,
    List<List<HarrborHalfDialItem>> rings,
    double progress,
  ) {
    (double, double)? active;
    final nodes = <Widget>[];
    for (var ring = 0; ring < rings.length; ring++) {
      final items = rings[ring];
      final turn = _turnOf(rings, ring);
      for (var i = 0; i < items.length; i++) {
        final angle = HarrborDialGeometry.angleOf(
          i,
          items.length,
          _visibleOn(rings, ring),
          turn,
        );
        // Turned out of the half circle.
        if (angle < HarrborDialGeometry.startAngle - 0.12 ||
            angle > HarrborDialGeometry.endAngle + 0.12) {
          continue;
        }
        if (_hovered?.id == items[i].id) active = (angle, g.radii[ring]);
        final wait = (ring * 0.12 + i * 0.03).clamp(0.0, 0.55);
        final local = ((progress - wait) / (1 - wait)).clamp(0.0, 1.0);
        final r = g.radii[ring] * Curves.easeOutCubic.transform(local);
        nodes.add(
          Positioned(
            left: g.disc + r * math.cos(angle) - g.icon / 2,
            top: g.disc + r * math.sin(angle) - g.icon / 2,
            width: g.icon,
            height: g.icon,
            child: _node(t, items[i], g.icon),
          ),
        );
      }
    }

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          _turnBy(_ringAt(event.localPosition, g), -event.scrollDelta.dy * 0.003);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onPanStart: (d) => _dragged = _ringAt(d.localPosition, g),
        onPanUpdate: (d) {
          if (_dragged case final ring?) _turnBy(ring, d.delta.dx / g.radii[ring]);
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _HalfDialPainter(
                  disc: g.disc,
                  radii: g.radii,
                  discColor: Colors.black
                      .withAlpha((widget.style.opacity * 255).round()),
                  accentColor: t.brandLightest,
                  activeAngle: active?.$1,
                  activeRadius: active?.$2,
                ),
              ),
            ),
            ...nodes,
            if (widget.style.nameBubble && _hovered != null)
              Positioned(
                left: g.disc - 120,
                width: 240,
                top: g.disc - g.button * 0.5 - 44,
                child: IgnorePointer(child: Center(child: _bubble(t, _hovered!))),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(HarrborThemeTokens t, HarrborHalfDialItem item) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: t.menuFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.borderStrong),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: t.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
          if (!item.isSupportedHere)
            Text(
              'Other platform',
              style: TextStyle(color: t.statusWarning, fontSize: 10),
            ),
        ],
      ),
    );
  }

  Widget _node(HarrborThemeTokens t, HarrborHalfDialItem item, double size) {
    final hovered = _hovered?.id == item.id;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = item),
      onExit: (_) {
        if (_hovered?.id == item.id) setState(() => _hovered = null);
      },
      child: GestureDetector(
        key: ValueKey('half_dial_${item.id}'),
        onTap: () {
          if (widget.style.vibrate) HapticFeedback.lightImpact();
          widget.onSelect(item.id);
        },
        onSecondaryTapUp: widget.onContext == null
            ? null
            : (d) => widget.onContext!(item.id, d.globalPosition),
        onLongPressStart: (d) => widget.onContext == null
            ? setState(() => _hovered = item)
            : widget.onContext!(item.id, d.globalPosition),
        child: Semantics(
          button: true,
          label: item.label,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              AnimatedScale(
                scale: hovered ? 1.12 : 1.0,
                duration: const Duration(milliseconds: 120),
                child: HarrborAppIcon(
                  icon: item.icon,
                  size: size,
                  color: item.iconBgColor,
                  round: widget.style.round,
                  highlighted: hovered,
                  supported: item.isSupportedHere,
                  image: item.image,
                ),
              ),
              if (widget.style.nameUnderIcons)
                Positioned(
                  top: size + 3,
                  left: -14,
                  right: -14,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.textSecondary, fontSize: 10.5),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dockButton(HarrborThemeTokens t) {
    final style = widget.style;
    Widget face = DecoratedBox(
      decoration: BoxDecoration(
        color: t.dockButton.withAlpha((style.buttonOpacity * 255).round()),
        shape: BoxShape.circle,
        border: Border.all(
          color: widget.isOpen ? t.brandLightest.withAlpha(140) : t.glassBorder,
          width: 0.9,
        ),
      ),
      child: Center(
        child: SizedBox(
          width: 26 * style.buttonScale,
          height: 20 * style.buttonScale,
          child: FittedBox(
            child: CustomPaint(
              size: const Size(26, 20),
              painter: HarrborDialIconPainter(
                color: t.textPrimary,
                isOpen: widget.isOpen,
              ),
            ),
          ),
        ),
      ),
    );
    if (style.buttonBlur > 0) {
      face = ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: style.buttonBlur,
            sigmaY: style.buttonBlur,
          ),
          child: face,
        ),
      );
    }
    return Semantics(
      button: true,
      label: widget.isOpen ? 'Close the dial' : 'Open the dial',
      child: MouseRegion(
        onEnter: (_) => setState(() => _dockHovered = true),
        onExit: (_) => setState(() => _dockHovered = false),
        child: GestureDetector(
          key: const ValueKey('dock_dial_trigger'),
          onTapDown: (_) => setState(() => _dockPressed = true),
          onTapCancel: () => setState(() => _dockPressed = false),
          onTapUp: (_) {
            setState(() => _dockPressed = false);
            if (style.vibrate) HapticFeedback.selectionClick();
            widget.onToggleOpen();
          },
          onSecondaryTapUp: widget.onContext == null
              ? null
              : (d) => widget.onContext!(null, d.globalPosition),
          onLongPressStart: widget.onContext == null
              ? null
              : (d) => widget.onContext!(null, d.globalPosition),
          child: AnimatedScale(
            scale: _dockPressed ? 0.95 : (_dockHovered ? 1.05 : 1.0),
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            child: face,
          ),
        ),
      ),
    );
  }
}

/// The one app icon: a symbol on a circle or rounded square, on the dial and
/// on the home screen grid alike.
class HarrborAppIcon extends StatefulWidget {
  const HarrborAppIcon({
    super.key,
    required this.icon,
    required this.size,
    this.color,
    this.round = true,
    this.highlighted = false,
    this.supported = true,
    this.image,
  });

  final IconData icon;
  final double size;

  /// Own background colour. The symbol turns dark on light colours.
  final Color? color;
  final bool round;
  final bool highlighted;

  /// False for an app that only runs on the other device.
  final bool supported;

  /// The app's own logo, see [HarrborLogo]. [icon] stands in until it is
  /// loaded, or when it cannot be.
  final ImageProvider? image;

  @override
  State<HarrborAppIcon> createState() => _HarrborAppIconState();
}

class _HarrborAppIconState extends State<HarrborAppIcon> {
  HarrborLogo? _logo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(HarrborAppIcon old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _load();
  }

  Future<void> _load() async {
    final image = widget.image;
    _logo = image == null ? null : HarrborLogo.ready(image);
    if (image == null || _logo != null) return;
    final made = await HarrborLogo.of(image);
    if (mounted && widget.image == image) setState(() => _logo = made);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final HarrborAppIcon(
      :icon,
      :size,
      :round,
      :highlighted,
      :supported,
      color: own,
    ) = widget;
    final symbol = own != null && own.computeLuminance() > 0.45
        ? t.canvas
        : t.textPrimary;
    final side = BorderSide(
      color: highlighted ? t.brandLightest : t.borderStrong,
      width: highlighted ? 1.8 : 0.9,
    );
    final logo = _logo;
    ShapeBorder shape([BorderSide side = BorderSide.none]) => round
        ? CircleBorder(side: side)
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(size * 0.28),
            side: side,
          );
    return Container(
      width: size,
      height: size,
      clipBehavior: logo == null ? Clip.none : Clip.antiAlias,
      decoration: ShapeDecoration(color: own ?? t.appIconFill, shape: shape()),
      // On top of the logo, so the rim looks the same on every app.
      foregroundDecoration: ShapeDecoration(shape: shape(side)),
      child: Stack(
        children: [
          if (logo == null)
            Center(
              child: Icon(
                icon,
                size: size * 0.44,
                color: supported ? symbol : symbol.withAlpha(136),
              ),
            )
          else
            Positioned.fill(
              child: CustomPaint(painter: HarrborLogoPainter(logo)),
            ),
          if (!supported)
            Positioned(
              right: size * 0.05,
              bottom: size * 0.05,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: t.statusWarning,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.desktop_windows, size: 8, color: t.canvas),
              ),
            ),
        ],
      ),
    );
  }
}

class _HalfDialPainter extends CustomPainter {
  const _HalfDialPainter({
    required this.disc,
    required this.radii,
    required this.discColor,
    required this.accentColor,
    this.activeAngle,
    this.activeRadius,
  });

  final double disc;
  final List<double> radii;
  final Color discColor;
  final Color accentColor;
  final double? activeAngle;
  final double? activeRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(disc, disc);
    canvas.drawCircle(center, disc, Paint()..color = discColor);
    final line = Paint()
      ..color = const Color(0x16FFFFFF)
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, disc, line);
    for (final r in radii) {
      canvas.drawCircle(center, r, line);
    }
    if (activeAngle != null && activeRadius != null) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: activeRadius!),
        activeAngle! - 0.16,
        0.32,
        false,
        Paint()
          ..color = accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HalfDialPainter old) =>
      old.activeAngle != activeAngle ||
      old.activeRadius != activeRadius ||
      old.accentColor != accentColor ||
      old.discColor != discColor ||
      old.disc != disc ||
      !listEquals(old.radii, radii);
}

/// Shared painter for the signature half-dial icon inside the dock button.
class HarrborDialIconPainter extends CustomPainter {
  const HarrborDialIconPainter({required this.color, required this.isOpen});

  final Color color;
  final bool isOpen;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round;
    final cx = size.width / 2;
    final baseY = size.height * 0.85;
    if (isOpen) {
      // Clean X icon when open.
      canvas.drawLine(
        Offset(cx - 7, size.height * 0.22),
        Offset(cx + 7, size.height * 0.80),
        p,
      );
      canvas.drawLine(
        Offset(cx + 7, size.height * 0.22),
        Offset(cx - 7, size.height * 0.80),
        p,
      );
      return;
    }
    // Signature half-dial icon inside the Umbrel dock button.
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, baseY), radius: 11),
      math.pi,
      math.pi,
      false,
      p,
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, baseY), radius: 5.5),
      math.pi,
      math.pi,
      false,
      p,
    );
    canvas.drawLine(Offset(cx - 12, baseY), Offset(cx + 12, baseY), p);
    for (final a in [math.pi * 1.25, math.pi * 1.5, math.pi * 1.75]) {
      canvas.drawLine(
        Offset(cx + 5.5 * math.cos(a), baseY + 5.5 * math.sin(a)),
        Offset(cx + 11 * math.cos(a), baseY + 11 * math.sin(a)),
        p..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant HarrborDialIconPainter old) =>
      old.isOpen != isOpen || old.color != color;
}
