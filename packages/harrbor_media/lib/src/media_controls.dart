import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Playback controls for every video and sound file, in a window and full
/// screen alike.
///
/// The player's own seek bar is a thin line on the very edge of the screen,
/// where a phone's swipe gestures are. This one sits above that edge, with a
/// knob the size of a fingertip and the buttons in a row of their own.
class HarrborMediaControls extends StatelessWidget {
  const HarrborMediaControls({
    super.key,
    required this.accent,
    required this.child,
    this.top = const [],
    this.onVolume,
    this.onBrightness,
    this.initialVolume = 1,
  });

  final Color accent;

  /// Buttons above the picture.
  final List<Widget> top;

  /// Swiping up and down on a phone, at the right and the left side. Null: off.
  final ValueChanged<double>? onVolume;
  final ValueChanged<double>? onBrightness;
  final double initialVolume;
  final Widget child;

  /// Space between the screen edge and the area that reacts to touch.
  static const double edge = 32;

  /// Height of that area. The visible line is in its middle.
  static const double touchHeight = 48;
  static const double knob = 20;

  @override
  Widget build(BuildContext context) {
    final track = accent.withValues(alpha: 0.28);
    final phone = MaterialVideoControlsThemeData(
      seekBarMargin: const EdgeInsets.fromLTRB(24, 0, 24, edge),
      seekBarContainerHeight: touchHeight,
      seekBarAlignment: Alignment.center,
      seekBarHeight: 5,
      seekBarThumbSize: knob,
      seekBarThumbColor: const Color(0xFFFFFFFF),
      seekBarPositionColor: accent,
      seekBarBufferColor: track,
      bottomButtonBarMargin:
          const EdgeInsets.fromLTRB(24, 0, 12, edge + touchHeight),
      seekOnDoubleTap: true,
      speedUpOnLongPress: true,
      volumeGesture: onVolume != null,
      onVolumeChanged: onVolume,
      initialVolume: initialVolume,
      brightnessGesture: onBrightness != null,
      onBrightnessChanged: onBrightness,
      topButtonBar: top,
      topButtonBarMargin: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      visibleOnMount: true,
    );
    final desktop = MaterialDesktopVideoControlsThemeData(
      seekBarMargin: const EdgeInsets.symmetric(horizontal: 28),
      seekBarContainerHeight: touchHeight,
      seekBarHeight: 5,
      seekBarHoverHeight: 8,
      seekBarThumbSize: 16,
      seekBarThumbColor: const Color(0xFFFFFFFF),
      seekBarPositionColor: accent,
      seekBarBufferColor: track,
      bottomButtonBarMargin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      topButtonBar: top,
      topButtonBarMargin: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      visibleOnMount: true,
    );
    return MaterialVideoControlsTheme(
      normal: phone,
      fullscreen: phone,
      child: MaterialDesktopVideoControlsTheme(
        normal: desktop,
        fullscreen: desktop,
        child: child,
      ),
    );
  }
}
