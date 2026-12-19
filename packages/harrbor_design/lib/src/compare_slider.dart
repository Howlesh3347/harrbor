import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Interactive before/after comparison slider for stacked original vs. upscaled media.
class HarrborCompareSlider extends StatefulWidget {
  const HarrborCompareSlider({
    super.key,
    required this.before,
    required this.after,
    this.beforeLabel = 'Original',
    this.afterLabel = 'Upscaled',
    this.initialFraction = 0.5,
  });

  final Widget before;
  final Widget after;
  final String beforeLabel;
  final String afterLabel;
  final double initialFraction;

  @override
  State<HarrborCompareSlider> createState() => _HarrborCompareSliderState();
}

class _HarrborCompareSliderState extends State<HarrborCompareSlider> {
  late double _fraction;

  @override
  void initState() {
    super.initState();
    _fraction = widget.initialFraction.clamp(0.05, 0.95);
  }

  void _updateFromDx(double dx, double width) {
    if (width <= 0) return;
    setState(() {
      _fraction = (dx / width).clamp(0.05, 0.95);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final dividerX = width * _fraction;

        return ClipRRect(
          borderRadius: BorderRadius.circular(t.radiusMd),
          child: GestureDetector(
            key: const ValueKey('compare_slider_gesture'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (details) =>
                _updateFromDx(details.localPosition.dx, width),
            onTapDown: (details) =>
                _updateFromDx(details.localPosition.dx, width),
            child: Stack(
              fit: StackFit.expand,
              children: [
                widget.after,
                ClipRect(
                  clipper: _LeftSplitClipper(fraction: _fraction),
                  child: widget.before,
                ),
                Positioned(
                  left: 12,
                  top: 12,
                  child: _SplitLabel(label: widget.beforeLabel),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: _SplitLabel(label: widget.afterLabel),
                ),
                Positioned(
                  left: dividerX - 1,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(width: 2, color: t.accent),
                  ),
                ),
                Positioned(
                  left: dividerX - 18,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: t.canvas.withAlpha(225),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: t.accentFrameBorder,
                          width: 1.5,
                        ),
                      ),
                      child: Icon(
                        Icons.compare_arrows,
                        size: 18,
                        color: t.accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  const _LeftSplitClipper({required this.fraction});

  final double fraction;

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(0, 0, size.width * fraction, size.height);
  }

  @override
  bool shouldReclip(covariant _LeftSplitClipper oldClipper) {
    return oldClipper.fraction != fraction;
  }
}

class _SplitLabel extends StatelessWidget {
  const _SplitLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: t.canvas.withAlpha(205),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.glassBorder),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: t.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
