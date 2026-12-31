import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

/// Keeps the screen on, or at full brightness, while something is looked at.
abstract final class ScreenHold {
  static const _channel = MethodChannel('com.harrbor.harrbor_app/screen');

  /// Until it is called again. [brightness] is 0 to 1, null leaves it to the
  /// phone. On a PC use [stay] now and then.
  static Future<void> keep({bool awake = false, double? brightness}) async {
    if (!Platform.isAndroid) return stay();
    try {
      await _channel.invokeMethod<void>('keep', {'awake': awake, 'brightness': brightness});
    } on Exception {
      // The screen does what it always does.
    }
  }

  /// Windows: as if a key had been pressed, so the screen does not go off yet.
  static void stay() {
    if (!Platform.isWindows) return;
    _setState?.call(0x1 | 0x2); // The system and the display are needed.
  }

  static final int Function(int)? _setState = () {
    try {
      return DynamicLibrary.open('kernel32.dll')
          .lookupFunction<Uint32 Function(Uint32), int Function(int)>('SetThreadExecutionState');
    } on ArgumentError {
      return null;
    }
  }();
}
