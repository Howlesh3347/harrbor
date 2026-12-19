import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Reusable translucent dark-glass container with optional lite fallback.
class HarrborGlassSurface extends StatefulWidget {
  const HarrborGlassSurface({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius,
    this.liteMode = false,
    this.accentBorder = false,
    this.onTap,
    this.onHoverChanged,
    this.shadowEnabled = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;
  final bool liteMode;
  final bool accentBorder;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onHoverChanged;
  final bool shadowEnabled;

  @override
  State<HarrborGlassSurface> createState() => _HarrborGlassSurfaceState();
}

class _HarrborGlassSurfaceState extends State<HarrborGlassSurface> {
  bool _hovered = false;

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
    widget.onHoverChanged?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final radius = widget.borderRadius ?? BorderRadius.circular(t.radiusLg);
    final fill = widget.liteMode ? t.glassFillLite : t.glassFill;
    final borderColor = widget.accentBorder
        ? t.accentFrameBorder
        : (_hovered && widget.onTap != null
            ? t.borderStrong
            : t.glassBorder);
    final borderWidth = widget.accentBorder ? 1.5 : 1.0;

    final inner = AnimatedContainer(
      duration: t.motionFast,
      padding: widget.padding ?? EdgeInsets.all(t.spaceMd),
      decoration: BoxDecoration(
        color: _hovered && widget.onTap != null
            ? Color.alphaBlend(t.glassHighlight, fill)
            : fill,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: widget.child,
    );

    final Widget content = widget.liteMode
        ? inner
        : ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: t.glassBlurSigma,
                sigmaY: t.glassBlurSigma,
              ),
              child: inner,
            ),
          );

    final framed = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: widget.shadowEnabled
            ? const [
                BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 28,
                  offset: Offset(0, 12),
                ),
              ]
            : null,
      ),
      child: content,
    );

    if (widget.onTap == null) {
      if (widget.onHoverChanged == null) return framed;
      return MouseRegion(
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: framed,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: widget.onTap,
          child: framed,
        ),
      ),
    );
  }
}
