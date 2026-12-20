import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'umbrel_primitives.dart';

/// Studio-style opening animation: animates the chosen [markId] over a deep
/// radial backdrop (`#1D1630 -> #0C0B12 -> #07070A`), then opens out to reveal
/// the home screen with a growing circular cutout. Tap anywhere to skip.
class HarrborBootOverlay extends StatefulWidget {
  const HarrborBootOverlay({
    super.key,
    required this.onCompleted,
    this.duration = const Duration(milliseconds: 1450),
    this.label = 'Harrbor',
    this.markId = 'night',
  });

  final VoidCallback onCompleted;
  final Duration duration;
  final String label;
  final String markId;

  @override
  State<HarrborBootOverlay> createState() => _HarrborBootOverlayState();
}

class _HarrborBootOverlayState extends State<HarrborBootOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _finish();
        }
      })
      ..forward();
  }

  void _finish() {
    if (_notified) return;
    _notified = true;
    widget.onCompleted();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final v = _controller.value;
          if (reduceMotion) {
            final fade = (1.0 - ((v - 0.5) / 0.5).clamp(0.0, 1.0));
            return Opacity(
              opacity: fade,
              child: _backdrop(markProgress: 1.0, markOpacity: 1.0),
            );
          }

          final drawProgress = Curves.easeInOutCubic.transform(
            (v / 0.62).clamp(0.0, 1.0),
          );
          final revealT = const Cubic(0.6, 0, 0.2, 1).transform(
            ((v - 0.68) / 0.32).clamp(0.0, 1.0),
          );
          final markFade = (1.0 - ((v - 0.62) / 0.18).clamp(0.0, 1.0));

          return ClipPath(
            clipper: _InverseCircleRevealClipper(progress: revealT),
            child: _backdrop(
              markProgress: drawProgress,
              markOpacity: markFade,
            ),
          );
        },
      ),
    );
  }

  Widget _backdrop({required double markProgress, required double markOpacity}) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          radius: 0.95,
          colors: [
            Color(0xFF1D1630),
            Color(0xFF0C0B12),
            Color(0xFF07070A),
          ],
          stops: [0.0, 0.60, 1.0],
        ),
      ),
      child: Center(
        child: Opacity(
          opacity: markOpacity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HarrborBrandMark(
                markId: widget.markId,
                size: 64,
                color: Colors.white,
                progress: markProgress,
              ),
              const SizedBox(height: 18),
              Opacity(
                opacity: (markProgress * 1.4 - 0.3).clamp(0.0, 1.0),
                child: Text(
                  widget.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InverseCircleRevealClipper extends CustomClipper<Path> {
  const _InverseCircleRevealClipper({required this.progress});

  final double progress;

  @override
  Path getClip(Size size) {
    final full = Path()..addRect(Offset.zero & size);
    if (progress <= 0.001) return full;
    final maxR = math.sqrt(size.width * size.width + size.height * size.height) * 0.55;
    final hole = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(size.width / 2, size.height / 2),
          radius: maxR * progress,
        ),
      );
    return Path.combine(PathOperation.difference, full, hole);
  }

  @override
  bool shouldReclip(covariant _InverseCircleRevealClipper old) =>
      old.progress != progress;
}
