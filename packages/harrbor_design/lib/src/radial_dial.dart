import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'glass.dart';
import 'tokens.dart';

/// Descriptor rendered as one node on [HarrborRadialDial].
@immutable
class HarrborDialItem {
  const HarrborDialItem({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.categoryLabel,
    required this.icon,
    this.isFeatured = false,
  });

  final String id;
  final String label;
  final String subtitle;
  final String categoryLabel;
  final IconData icon;
  final bool isFeatured;
}

/// Interactive dark-glass radial app dial with smooth reflow when items change.
class HarrborRadialDial extends StatefulWidget {
  const HarrborRadialDial({
    super.key,
    required this.items,
    required this.onSelect,
    this.liteMode = false,
    this.idleTitle = 'App Dial',
  });

  final List<HarrborDialItem> items;
  final ValueChanged<String> onSelect;
  final bool liteMode;
  final String idleTitle;

  @override
  State<HarrborRadialDial> createState() => _HarrborRadialDialState();
}

class _HarrborRadialDialState extends State<HarrborRadialDial> {
  String? _activeId;

  HarrborDialItem? get _activeItem {
    if (_activeId == null) return null;
    for (final item in widget.items) {
      if (item.id == _activeId) return item;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxSide = math.min(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 440.0,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 440.0,
        );
        final diameter = maxSide.clamp(280.0, 440.0);
        final center = diameter / 2;
        final isCompact = diameter < 350;
        final nodeSize = isCompact ? 54.0 : 62.0;
        final orbitRadius = (diameter / 2) - (nodeSize * 0.72) - 18.0;
        final hubSize = isCompact ? 128.0 : 164.0;
        final active = _activeItem;

        final activeIndex = active == null
            ? -1
            : widget.items.indexWhere((it) => it.id == active.id);
        final count = widget.items.length;
        final activeAngle = (activeIndex >= 0 && count > 0)
            ? (-math.pi / 2) + (2 * math.pi * activeIndex / count)
            : null;

        return Center(
          child: SizedBox(
            width: diameter,
            height: diameter,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Concentric subtle glass ring guides and active arc.
                Positioned.fill(
                  child: CustomPaint(
                    painter: _DialRingPainter(
                      orbitRadius: orbitRadius,
                      innerRadius: hubSize / 2 + 10,
                      ringColor: t.glassBorder,
                      accentColor: t.accent,
                      activeAngle: activeAngle,
                      sweepPerItem:
                          count > 0 ? (2 * math.pi / count) * 0.55 : 0,
                    ),
                  ),
                ),

                // Center status hub.
                Positioned(
                  left: center - (hubSize / 2),
                  top: center - (hubSize / 2),
                  width: hubSize,
                  height: hubSize,
                  child: HarrborGlassSurface(
                    liteMode: widget.liteMode,
                    accentBorder: active?.isFeatured ?? false,
                    borderRadius: BorderRadius.circular(hubSize / 2),
                    padding: EdgeInsets.all(isCompact ? 10 : 16),
                    child: AnimatedSwitcher(
                      duration: t.motionFast,
                      child: active == null
                          ? Column(
                              key: const ValueKey('dial_idle'),
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.anchor,
                                  color: t.accent,
                                  size: isCompact ? 24 : 30,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  widget.idleTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: t.textPrimary,
                                    fontSize: isCompact ? 13 : 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$count ${count == 1 ? 'module' : 'modules'}',
                                  style: TextStyle(
                                    color: t.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              key: ValueKey('dial_${active.id}'),
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  active.icon,
                                  color: active.isFeatured
                                      ? t.accent
                                      : t.textPrimary,
                                  size: isCompact ? 22 : 26,
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  active.label,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: t.textPrimary,
                                    fontSize: isCompact ? 13 : 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (!isCompact) ...[
                                  const SizedBox(height: 4),
                                  HarrborStatusBadge(
                                    label: active.categoryLabel,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    active.subtitle,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: t.textSecondary,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ),
                ),

                // Module nodes placed evenly on the orbit ring.
                for (int i = 0; i < count; i++)
                  _buildNode(
                    item: widget.items[i],
                    index: i,
                    count: count,
                    center: center,
                    orbitRadius: orbitRadius,
                    nodeSize: nodeSize,
                    isCompact: isCompact,
                    t: t,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNode({
    required HarrborDialItem item,
    required int index,
    required int count,
    required double center,
    required double orbitRadius,
    required double nodeSize,
    required bool isCompact,
    required HarrborThemeTokens t,
  }) {
    final angle = (-math.pi / 2) + (2 * math.pi * index / count);
    final nodeX = center + orbitRadius * math.cos(angle) - (nodeSize / 2);
    final nodeY = center + orbitRadius * math.sin(angle) - (nodeSize / 2);
    final isActive = _activeId == item.id;
    final labelWidth = isCompact ? 76.0 : 92.0;

    return AnimatedPositioned(
      key: ValueKey('dial_node_${item.id}'),
      duration: t.motionNormal,
      curve: Curves.easeOutCubic,
      left: nodeX - ((labelWidth - nodeSize) / 2),
      top: nodeY,
      width: labelWidth,
      child: AnimatedOpacity(
        duration: t.motionFast,
        opacity: 1.0,
        child: Focus(
          onFocusChange: (hasFocus) {
            if (hasFocus) {
              setState(() => _activeId = item.id);
            } else if (_activeId == item.id) {
              setState(() => _activeId = null);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onSelect(item.id),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: nodeSize,
                  height: nodeSize,
                  child: Tooltip(
                    message: item.label,
                    child: HarrborGlassSurface(
                      liteMode: widget.liteMode,
                      accentBorder: isActive || item.isFeatured,
                      borderRadius: BorderRadius.circular(nodeSize / 2),
                      padding: EdgeInsets.zero,
                      onHoverChanged: (hovering) {
                        if (hovering) {
                          setState(() => _activeId = item.id);
                        } else if (_activeId == item.id) {
                          setState(() => _activeId = null);
                        }
                      },
                      onTap: () => widget.onSelect(item.id),
                      child: Center(
                        child: Icon(
                          item.icon,
                          color: (isActive || item.isFeatured)
                              ? t.accent
                              : t.textPrimary,
                          size: isCompact ? 22 : 26,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: t.canvas.withAlpha(180),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: isActive ? t.borderStrong : Colors.transparent,
                    ),
                  ),
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isActive ? t.textPrimary : t.textSecondary,
                      fontSize: 11,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DialRingPainter extends CustomPainter {
  const _DialRingPainter({
    required this.orbitRadius,
    required this.innerRadius,
    required this.ringColor,
    required this.accentColor,
    required this.activeAngle,
    required this.sweepPerItem,
  });

  final double orbitRadius;
  final double innerRadius;
  final Color ringColor;
  final Color accentColor;
  final double? activeAngle;
  final double sweepPerItem;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    final trackPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawCircle(center, orbitRadius, trackPaint);
    canvas.drawCircle(
      center,
      innerRadius,
      trackPaint..color = ringColor.withAlpha(110),
    );

    // Subtle cardinal tick marks.
    final tickPaint = Paint()
      ..color = ringColor.withAlpha(150)
      ..strokeWidth = 1.2;
    for (int i = 0; i < 12; i++) {
      final angle = i * (math.pi / 6);
      final p1 = center +
          Offset(
            (orbitRadius - 5) * math.cos(angle),
            (orbitRadius - 5) * math.sin(angle),
          );
      final p2 = center +
          Offset(
            (orbitRadius + 5) * math.cos(angle),
            (orbitRadius + 5) * math.sin(angle),
          );
      canvas.drawLine(p1, p2, tickPaint);
    }

    if (activeAngle != null && sweepPerItem > 0) {
      final arcPaint = Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;

      final rect = Rect.fromCircle(center: center, radius: orbitRadius);
      canvas.drawArc(
        rect,
        activeAngle! - (sweepPerItem / 2),
        sweepPerItem,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DialRingPainter oldDelegate) {
    return oldDelegate.orbitRadius != orbitRadius ||
        oldDelegate.innerRadius != innerRadius ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.activeAngle != activeAngle ||
        oldDelegate.sweepPerItem != sweepPerItem;
  }
}
