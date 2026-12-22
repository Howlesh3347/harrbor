import 'dart:async';

import 'package:flutter/widgets.dart';

/// Repeats a request while something is on screen.
///
/// Never runs two at once, pauses while the app is in the background, and
/// slows down while requests fail.
class HarrborPoller with WidgetsBindingObserver {
  HarrborPoller({required this.every, required this.run});

  final Duration every;
  final Future<void> Function() run;

  Timer? _timer;
  bool _running = false;
  bool _visible = true;
  bool _stopped = true;
  int _failures = 0;

  /// Runs once now and keeps going.
  void start() {
    if (!_stopped) return;
    _stopped = false;
    WidgetsBinding.instance.addObserver(this);
    now();
  }

  /// Runs now instead of waiting for the next turn.
  void now() {
    if (!_stopped) unawaited(_tick());
  }

  Future<void> _tick() async {
    if (_running || _stopped || !_visible) return;
    _running = true;
    _timer?.cancel();
    try {
      await run();
      _failures = 0;
    } catch (_) {
      if (_failures < 5) _failures++;
    }
    _running = false;
    if (!_stopped && _visible) _timer = Timer(every * (1 << _failures), now);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (visible == _visible) return;
    _visible = visible;
    if (visible) {
      now();
    } else {
      _timer?.cancel();
    }
  }

  void dispose() {
    _stopped = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}
