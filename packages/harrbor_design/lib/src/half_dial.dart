import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Item displayed on the inner or outer arc of [HarrborHalfDial].
@immutable
class HarrborHalfDialItem {
  const HarrborHalfDialItem({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    this.isCore = false,
    this.iconColor,
    this.iconBgColor,
    this.isExternal = false,
    this.isSupportedHere = true,
  });

  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
  final bool isCore;
  final Color? iconColor;
  final Color? iconBgColor;
  final bool isExternal;
  final bool isSupportedHere;
}

/// UmbrelOS 2.0 bottom half-circle fan dial anchored to a single 74px
/// liquid-glass dock button at the bottom centre.
class HarrborHalfDial extends StatefulWidget {
  const HarrborHalfDial({
    super.key,
    required this.innerItems,
    required this.outerItems,
    required this.isOpen,
    required this.onToggleOpen,
    required this.onSelect,
    this.dockButtonSize = 74,
    this.bottomOffset = 29,
    this.dockOpacity = 0.72,
  });

  final List<HarrborHalfDialItem> innerItems;
  final List<HarrborHalfDialItem> outerItems;
  final bool isOpen;
  final VoidCallback onToggleOpen;
  final ValueChanged<String> onSelect;
  final double dockButtonSize;
  final double bottomOffset;
  final double dockOpacity;

  @override
  State<HarrborHalfDial> createState() => _HarrborHalfDialState();
}

class _HarrborHalfDialState extends State<HarrborHalfDial>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  HarrborHalfDialItem? _hoveredItem;
  bool _dockHovered = false;
  bool _dockPressed = false;
  double _outerScrollOffset = 0.0;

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
    if (widget.isOpen != oldWidget.isOpen) {
      if (widget.isOpen) {
        _controller.forward();
      } else {
        _hoveredItem = null;
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleScroll(double delta) {
    if (widget.outerItems.length <= 7) return;
    setState(() {
      _outerScrollOffset = (_outerScrollOffset + delta * 0.004).clamp(-0.6, 0.6);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final mq = MediaQuery.of(context);
    final bottomPad = mq.padding.bottom;
    final screenW = mq.size.width;
    final isDesktop = screenW >= HarrborTheme.desktopBreakpoint;
    final discRadius = isDesktop
        ? (screenW * 0.25).clamp(245.0, 290.0)
        : (screenW * 0.49).clamp(178.0, 225.0);
    final innerRadius = discRadius * 0.50;
    final outerRadius = discRadius * 0.80;
    final iconSize = isDesktop ? 56.0 : 48.0;
    final dockBottom = widget.bottomOffset + bottomPad;
    final dockCenterYFromBottom = dockBottom + widget.dockButtonSize / 2;

    return Listener(
      onPointerSignal: (event) {
        if (widget.isOpen && event is PointerScrollEvent) {
          _handleScroll(event.scrollDelta.dy);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Tap outside scrim when open.
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              if (_controller.value <= 0.001) return const SizedBox.shrink();
              return Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onToggleOpen,
                  child: ColoredBox(
                    color: Colors.black.withAlpha((_controller.value * 48).round()),
                  ),
                ),
              );
            },
          ),

          // Half-circle dark-glass fan + rings + icons.
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final raw = _controller.value;
              if (raw <= 0.001) return const SizedBox.shrink();
              final curve = widget.isOpen
                  ? Curves.easeOutBack.transform(raw)
                  : Curves.easeInCubic.transform(raw);
              final clampedScale = curve.clamp(0.0, 1.08);
              final discSize = discRadius * 2;
              final activeAngle = _angleForHovered(
                innerRadius: innerRadius,
                outerRadius: outerRadius,
              );

              return Positioned(
                left: (screenW - discSize) / 2,
                bottom: dockCenterYFromBottom - discRadius,
                width: discSize,
                height: discSize,
                child: Transform.scale(
                  scale: clampedScale,
                  child: Opacity(
                    opacity: raw.clamp(0.0, 1.0),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Dark glass fan disc + concentric guides + accent arc.
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _HalfDialPainter(
                              discRadius: discRadius,
                              innerRadius: innerRadius,
                              outerRadius: outerRadius,
                              discColor: t.dialDisc,
                              accentColor: t.brandLightest,
                              activeAngle: activeAngle?.$1,
                              activeRadius: activeAngle?.$2,
                            ),
                          ),
                        ),

                        // Inner ring icons.
                        ..._buildRingNodes(
                          items: widget.innerItems,
                          radius: innerRadius,
                          discRadius: discRadius,
                          iconSize: iconSize,
                          startAngle: math.pi * 1.12,
                          endAngle: math.pi * 1.88,
                          scrollOffset: 0.0,
                          progress: raw,
                          staggerBase: 0.0,
                          t: t,
                        ),

                        // Outer ring icons.
                        ..._buildRingNodes(
                          items: widget.outerItems,
                          radius: outerRadius,
                          discRadius: discRadius,
                          iconSize: iconSize,
                          startAngle: math.pi * 1.08,
                          endAngle: math.pi * 1.92,
                          scrollOffset: _outerScrollOffset,
                          progress: raw,
                          staggerBase: 0.14,
                          t: t,
                        ),

                        // Floating preview pill right above the dock button.
                        if (_hoveredItem != null)
                          Positioned(
                            left: discRadius - 120,
                            width: 240,
                            top: discRadius - widget.dockButtonSize * 0.96 - 48,
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xF50B0C10),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0x45FFFFFF),
                                      width: 1.0,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x88000000),
                                        blurRadius: 14,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _hoveredItem!.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                      if (!_hoveredItem!.isSupportedHere)
                                        Text(
                                          'Other platform',
                                          style: TextStyle(
                                            color: t.statusWarning,
                                            fontSize: 10,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

          // Signature 74px liquid-glass dock button anchored bottom centre.
          Positioned(
            bottom: dockBottom,
            left: (screenW - widget.dockButtonSize) / 2,
            width: widget.dockButtonSize,
            height: widget.dockButtonSize,
            child: MouseRegion(
              onEnter: (_) => setState(() => _dockHovered = true),
              onExit: (_) => setState(() => _dockHovered = false),
              child: GestureDetector(
                key: const ValueKey('dock_dial_trigger'),
                onTapDown: (_) => setState(() => _dockPressed = true),
                onTapCancel: () => setState(() => _dockPressed = false),
                onTapUp: (_) {
                  setState(() => _dockPressed = false);
                  HapticFeedback.selectionClick();
                  widget.onToggleOpen();
                },
                child: AnimatedScale(
                  scale: _dockPressed ? 0.95 : (_dockHovered ? 1.05 : 1.0),
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOut,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0C0C10).withAlpha(
                        (widget.dockOpacity.clamp(0.45, 1.0) * 255).round(),
                      ),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.isOpen
                            ? t.brandLightest.withAlpha(140)
                            : const Color(0x1AFFFFFF),
                        width: 0.9,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x8F000000),
                          blurRadius: 24,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Container(
                      margin: const EdgeInsets.all(1),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0x24FFFFFF),
                          width: 1,
                        ),
                      ),
                      child: Center(
                        child: CustomPaint(
                          size: const Size(26, 20),
                          painter: HarrborDialIconPainter(
                            color: Colors.white,
                            isOpen: widget.isOpen,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  (double, double)? _angleForHovered({
    required double innerRadius,
    required double outerRadius,
  }) {
    final item = _hoveredItem;
    if (item == null) return null;
    final iIdx = widget.innerItems.indexWhere((e) => e.id == item.id);
    if (iIdx >= 0) {
      final angle = _itemAngle(
        index: iIdx,
        count: widget.innerItems.length,
        start: math.pi * 1.12,
        end: math.pi * 1.88,
        scroll: 0.0,
      );
      return (angle, innerRadius);
    }
    final oIdx = widget.outerItems.indexWhere((e) => e.id == item.id);
    if (oIdx >= 0) {
      final angle = _itemAngle(
        index: oIdx,
        count: widget.outerItems.length,
        start: math.pi * 1.08,
        end: math.pi * 1.92,
        scroll: _outerScrollOffset,
      );
      return (angle, outerRadius);
    }
    return null;
  }

  double _itemAngle({
    required int index,
    required int count,
    required double start,
    required double end,
    required double scroll,
  }) {
    if (count <= 1) return (start + end) / 2;
    return start + ((end - start) * (index / (count - 1))) + scroll;
  }

  List<Widget> _buildRingNodes({
    required List<HarrborHalfDialItem> items,
    required double radius,
    required double discRadius,
    required double iconSize,
    required double startAngle,
    required double endAngle,
    required double scrollOffset,
    required double progress,
    required double staggerBase,
    required HarrborThemeTokens t,
  }) {
    final widgets = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final angle = _itemAngle(
        index: i,
        count: items.length,
        start: startAngle,
        end: endAngle,
        scroll: scrollOffset,
      );
      final staggerStart = (staggerBase + i * 0.03).clamp(0.0, 0.55);
      final localT =
          ((progress - staggerStart) / (1.0 - staggerStart)).clamp(0.0, 1.0);
      final r = radius * Curves.easeOutCubic.transform(localT);
      final x = discRadius + r * math.cos(angle) - iconSize / 2;
      final y = discRadius + r * math.sin(angle) - iconSize / 2;
      final isHovered = _hoveredItem?.id == item.id;

      widgets.add(
        Positioned(
          left: x,
          top: y,
          width: iconSize,
          height: iconSize,
          child: MouseRegion(
            onEnter: (_) => setState(() => _hoveredItem = item),
            onExit: (_) {
              if (_hoveredItem?.id == item.id) {
                setState(() => _hoveredItem = null);
              }
            },
            child: GestureDetector(
              key: ValueKey('half_dial_${item.id}'),
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onSelect(item.id);
              },
              onLongPress: () => setState(() => _hoveredItem = item),
              child: AnimatedScale(
                scale: isHovered ? 1.12 : 1.0,
                duration: const Duration(milliseconds: 120),
                child: Tooltip(
                  message: item.label,
                  child: Container(
                    decoration: BoxDecoration(
                      color: item.iconBgColor ??
                          (item.isCore
                              ? const Color(0xD820222A)
                              : const Color(0xD81B1D24)),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isHovered
                            ? t.brandLightest
                            : const Color(0x2EFFFFFF),
                        width: isHovered ? 1.8 : 0.9,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Center(
                          child: Icon(
                            item.icon,
                            color: item.iconColor ??
                                (item.isSupportedHere
                                    ? Colors.white
                                    : const Color(0x88FFFFFF)),
                            size: iconSize * 0.44,
                          ),
                        ),
                        if (!item.isSupportedHere)
                          Positioned(
                            right: 3,
                            bottom: 3,
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: t.statusWarning,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.black,
                                  width: 1.5,
                                ),
                              ),
                              child: const Icon(
                                Icons.desktop_windows,
                                size: 8,
                                color: Colors.black,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }
}

class _HalfDialPainter extends CustomPainter {
  const _HalfDialPainter({
    required this.discRadius,
    required this.innerRadius,
    required this.outerRadius,
    required this.discColor,
    required this.accentColor,
    this.activeAngle,
    this.activeRadius,
  });

  final double discRadius;
  final double innerRadius;
  final double outerRadius;
  final Color discColor;
  final Color accentColor;
  final double? activeAngle;
  final double? activeRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(discRadius, discRadius);
    canvas.drawCircle(
      center,
      discRadius,
      Paint()..color = discColor,
    );
    canvas.drawCircle(
      center,
      discRadius,
      Paint()
        ..color = const Color(0x18FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    final guidePaint = Paint()
      ..color = const Color(0x14FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, innerRadius, guidePaint);
    canvas.drawCircle(center, outerRadius, guidePaint);

    if (activeAngle != null && activeRadius != null) {
      final arcPaint = Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: activeRadius!),
        activeAngle! - 0.16,
        0.32,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HalfDialPainter old) {
    return old.activeAngle != activeAngle ||
        old.activeRadius != activeRadius ||
        old.accentColor != accentColor ||
        old.discColor != discColor;
  }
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
