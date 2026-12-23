import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';

/// Switches between the day and night theme at the chosen times.
class ThemeClock {
  ThemeClock({
    required this.settings,
    required this.device,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SettingsStore settings;
  final DeviceKind device;
  final DateTime Function() _clock;
  Timer? _timer;

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => check());
    check();
  }

  void check() => LookThemes(settings).applyScheduled(_clock(), device);

  void dispose() => _timer?.cancel();
}
