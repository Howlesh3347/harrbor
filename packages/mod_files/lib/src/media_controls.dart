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
  });

  final Color accent;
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
