import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:mod_files/src/media_controls.dart';

void main() {
  testWidgets('the seek bar is above the edge and large enough for a finger',
      (tester) async {
    late BuildContext inside;
    await tester.pumpWidget(
      HarrborMediaControls(
        accent: const Color(0xFF2F6BFF),
        child: Builder(builder: (context) {
          inside = context;
          return const SizedBox();
        }),
      ),
    );
    final phone = MaterialVideoControlsTheme.maybeOf(inside)!;
    for (final c in [phone.normal, phone.fullscreen]) {
      // Android's home swipe starts in the lowest 24 or so.
      expect(c.seekBarMargin.bottom, greaterThanOrEqualTo(24));
      expect(c.seekBarContainerHeight, greaterThanOrEqualTo(48));
      expect(c.seekBarThumbSize, greaterThanOrEqualTo(18));
      expect(
        c.bottomButtonBarMargin.bottom,
        greaterThanOrEqualTo(c.seekBarMargin.bottom + c.seekBarContainerHeight),
        reason: 'the buttons must not cover the seek bar',
      );
    }
    final desktop = MaterialDesktopVideoControlsTheme.maybeOf(inside)!;
    for (final c in [desktop.normal, desktop.fullscreen]) {
      expect(c.bottomButtonBarMargin.bottom, greaterThanOrEqualTo(16));
      expect(c.seekBarThumbSize, greaterThanOrEqualTo(16));
    }
  });
}
