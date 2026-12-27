import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'umbrel_primitives.dart';

/// How the opening animation went, to find out where it was not smooth.
class HarrborOpeningTimings {
  const HarrborOpeningTimings({
    required this.frames,
    required this.waited,
    required this.startedAt,
  });

  /// The pictures of the animation only, without those before and after it.
  final List<FrameTiming> frames;

  /// How long it took until drawing was steady.
  final Duration waited;

  /// On the clock of [FrameTiming.timestampInMicroseconds].
  final int startedAt;
}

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
    this.onStart,
    this.onTimings,
    this.ready,
    this.duration = const Duration(milliseconds: 2100),
    this.label = 'Harrbor',
    this.markId = 'night',
  });

  /// Longest wait for [ready]; a slow picture must not hold up the app.
  static const Duration patience = Duration(milliseconds: 1500);

  final VoidCallback onCompleted;

  /// Everything behind the animation is on screen now, and may be swapped for a
  /// still picture until [onCompleted].
  final VoidCallback? onStart;

  /// How long every picture of the animation took, once it has played whole.
  final ValueChanged<HarrborOpeningTimings>? onTimings;
  final Future<void>? ready;
  final Duration duration;
  final String label;
  final String markId;

  @override
  State<HarrborBootOverlay> createState() => _HarrborBootOverlayState();
}

class _HarrborBootOverlayState extends State<HarrborBootOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  late final Ticker _player = createTicker(_step);
  bool _notified = false;

  /// How far the circle has opened. Kept apart from the logo so the full-screen
  /// background is painted once and then only while it opens.
  final _reveal = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )
      ..addListener(() {
        _reveal.value = const Cubic(0.6, 0, 0.2, 1)
            .transform(((_controller.value - 0.70) / 0.30).clamp(0.0, 1.0));
      })
      ..addStatusListener((status) {
        if (status != AnimationStatus.completed) return;
        _endedAt = _clock;
        _report();
        _finish();
      });
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// The most one picture moves the animation on. When the computer stops for a
  /// moment, the logo waits there and goes on, instead of jumping ahead.
  static const Duration _longestStep = Duration(milliseconds: 34);
  Duration _lastTick = Duration.zero;

  /// Steps by hand, which also plays it whole when Windows' "Animation effects"
  /// are off or Android removes animations.
  void _step(Duration now) {
    final took = now - _lastTick;
    _lastTick = now;
    if (_startedAt == null) {
      _startedAt = _clock;
      return;
    }
    final step = took > _longestStep ? _longestStep : took;
    _controller.value += step.inMicroseconds / widget.duration.inMicroseconds;
    if (_controller.isCompleted) _player.stop();
  }

  int? _startedAt;
  int? _endedAt;
  int get _clock =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;

  Future<void> _start() async {
    final ready = widget.ready;
    if (ready != null) {
      await Future.any([
        ready.catchError((Object _) {}),
        Future<void>.delayed(HarrborBootOverlay.patience),
      ]);
    }
    if (!mounted || _notified) return;
    widget.onStart?.call();
    // The still picture is taken now, before anything moves.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _settle();
      if (!mounted || _notified) return;
      if (widget.onTimings != null) {
        _collecting = true;
        SchedulerBinding.instance.addTimingsCallback(_collect);
      }
      unawaited(_player.start());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// The logo is drawn once in every state, too faint to see, while pictures
  /// are still slow. After a fresh start the first ones take many times longer:
  /// the graphics card prepares each shape and letter when it first meets it.
  double? _rehearsal;
  Ticker? _warmUp;

  /// Waits until every picture came on time for a while, or [_longest]. On time
  /// depends on the screen: at 240 Hz a picture is due every 4 ms.
  Future<void> _settle() async {
    if (!mounted) return;
    final steady = Completer<void>();
    final hz = View.of(context).display.refreshRate;
    final onTime = Duration(microseconds: (1600000 / (hz < 30 ? 60 : hz)).round());
    var last = Duration.zero;
    var goodSince = Duration.zero;
    var count = 0;
    _warmUp = createTicker((now) {
      final took = now - last;
      last = now;
      if (count == 0 || took > onTime) goodSince = now;
      count++;
      if (now >= _longest || (now - goodSince >= _steady && count >= 10)) {
        _waited = now;
        if (!steady.isCompleted) steady.complete();
        return;
      }
      setState(() => _rehearsal = (count % 10 + 1) / 10);
    });
    unawaited(_warmUp!.start());
    await steady.future;
    _warmUp?.dispose();
    _warmUp = null;
    if (mounted) setState(() => _rehearsal = null);
  }

  static const Duration _steady = Duration(milliseconds: 120);
  static const Duration _longest = Duration(milliseconds: 1000);
  Duration _waited = Duration.zero;

  final List<FrameTiming> _timings = [];
  bool _collecting = false;

  void _collect(List<FrameTiming> some) => _timings.addAll(some);

  void _report() {
    final report = widget.onTimings;
    if (report == null) return;
    // The engine hands them over in groups, up to a second later.
    Timer(const Duration(milliseconds: 1200), () {
      SchedulerBinding.instance.removeTimingsCallback(_collect);
      final from = _startedAt ?? 0;
      final until = _endedAt ?? 0;
      final during = [
        for (final f in _timings)
          if (f.timestampInMicroseconds(FramePhase.vsyncStart) >= from &&
              f.timestampInMicroseconds(FramePhase.vsyncStart) <= until)
            f,
      ];
      if (during.isEmpty) return;
      report(HarrborOpeningTimings(
        frames: during,
        waited: _waited,
        startedAt: from,
      ));
    });
  }

  void _finish() {
    if (_notified) return;
    _notified = true;
    widget.onCompleted();
  }

  @override
  void dispose() {
    // Skipped by a tap: half an animation says nothing.
    if (_collecting && !_controller.isCompleted) {
      SchedulerBinding.instance.removeTimingsCallback(_collect);
    }
    _warmUp?.dispose();
    _player.dispose();
    _controller.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _CurtainPainter(_reveal))),
          Center(
            child: RepaintBoundary(
              child: AnimatedBuilder(animation: _controller, builder: _logo),
            ),
          ),
        ],
      ),
    );
  }

  /// Fades by colour: an Opacity layer costs an extra full pass per frame.
  Widget _logo(BuildContext context, Widget? _) {
    final v = _controller.value;
    final rehearsal = _rehearsal;
    final draw = rehearsal ??
        Curves.easeInOutCubic.transform((v / 0.58).clamp(0.0, 1.0));
    const faint = 0.004;
    final shown = rehearsal != null
        ? faint
        : 1.0 - ((v - 0.66) / 0.14).clamp(0.0, 1.0);
    final label = rehearsal != null
        ? faint
        : (draw * 1.4 - 0.3).clamp(0.0, 1.0) * shown;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        HarrborBrandMark(
          markId: widget.markId,
          size: 72,
          progress: draw,
          color: Colors.white.withValues(alpha: shown),
        ),
        const SizedBox(height: 18),
        Text(
          widget.label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: label),
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
      ],
    );
  }
}

/// The dark background with a growing round hole in it.
///
/// Drawn as one ring shape, which graphics cards handle directly. Clipping the
/// whole screen to a new path on every frame is far slower on large windows.
class _CurtainPainter extends CustomPainter {
  _CurtainPainter(this.reveal) : super(repaint: reveal);

  final ValueNotifier<double> reveal;

  static const _gradient = RadialGradient(
    radius: 0.95,
    colors: [Color(0xFF1D1630), Color(0xFF0C0B12), Color(0xFF07070A)],
    stops: [0.0, 0.60, 1.0],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    final paint = Paint()..shader = _gradient.createShader(all);
    final open = reveal.value;
    if (open <= 0.001) {
      // The graphics card prepares a shape the first time it is drawn, which
      // takes longer than one frame. Better now, under the background.
      _ring(canvas, const Rect.fromLTWH(0, 0, 48, 48), 0.5, paint);
      canvas.drawRect(all, paint);
      return;
    }
    if (open >= 1) return;
    _ring(canvas, all, open, paint);
  }

  void _ring(Canvas canvas, Rect all, double open, Paint paint) {
    final full =
        math.sqrt(all.width * all.width + all.height * all.height) * 0.55;
    final hole = Rect.fromCircle(center: all.center, radius: full * open);
    canvas
      ..save()
      ..clipRect(all)
      ..drawDRRect(
        RRect.fromRectAndRadius(all.inflate(full), Radius.zero),
        RRect.fromRectAndRadius(hole, Radius.circular(full * open)),
        paint,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _CurtainPainter old) => old.reveal != reveal;
}
