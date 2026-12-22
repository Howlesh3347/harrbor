import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'umbrel_primitives.dart';

/// Opening animation: draws the chosen logo, then opens in a growing circle
/// onto the home screen. Tap to skip.
///
/// It waits for [ready] (the wallpaper) and for the first frame to be on
/// screen before it starts, so it is never half over when it first shows.
/// It plays even when the system reduces animations, because Harrbor has its
/// own switch for it.
class HarrborBootOverlay extends StatefulWidget {
  const HarrborBootOverlay({
    super.key,
    required this.onCompleted,
    this.ready,
    this.duration = const Duration(milliseconds: 2100),
    this.label = 'Harrbor',
    this.markId = 'night',
  });

  /// Longest wait for [ready]; a slow picture must not hold up the app.
  static const Duration patience = Duration(milliseconds: 1500);

  final VoidCallback onCompleted;
  final Future<void>? ready;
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
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      // Without this, Windows' "Animation effects: off" and Android's "Remove
      // animations" play the whole thing in a twentieth of the time.
      animationBehavior: AnimationBehavior.preserve,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _finish();
      });
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final ready = widget.ready;
    if (ready != null) {
      await Future.any([
        ready.catchError((Object _) {}),
        Future<void>.delayed(HarrborBootOverlay.patience),
      ]);
    }
    if (mounted && !_notified) unawaited(_controller.forward());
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final v = _controller.value;
          final draw =
              Curves.easeInOutCubic.transform((v / 0.58).clamp(0.0, 1.0));
          final reveal = const Cubic(0.6, 0, 0.2, 1)
              .transform(((v - 0.70) / 0.30).clamp(0.0, 1.0));
          final markFade = 1.0 - ((v - 0.66) / 0.14).clamp(0.0, 1.0);
          return ClipPath(
            clipper: _InverseCircleRevealClipper(progress: reveal),
            child: _backdrop(draw: draw, markOpacity: markFade),
          );
        },
      ),
    );
  }

  Widget _backdrop({required double draw, required double markOpacity}) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          radius: 0.95,
          colors: [Color(0xFF1D1630), Color(0xFF0C0B12), Color(0xFF07070A)],
          stops: [0.0, 0.60, 1.0],
        ),
      ),
      child: Center(
        child: Opacity(
          opacity: markOpacity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HarrborBrandMark(markId: widget.markId, size: 72, progress: draw),
              const SizedBox(height: 18),
              Opacity(
                opacity: (draw * 1.4 - 0.3).clamp(0.0, 1.0),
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
    final maxR =
        math.sqrt(size.width * size.width + size.height * size.height) * 0.55;
    final hole = Path()
      ..addOval(
        Rect.fromCircle(center: size.center(Offset.zero), radius: maxR * progress),
      );
    return Path.combine(PathOperation.difference, full, hole);
  }

  @override
  bool shouldReclip(covariant _InverseCircleRevealClipper old) =>
      old.progress != progress;
}
