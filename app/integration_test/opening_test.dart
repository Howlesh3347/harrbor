import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// How long the graphics take per picture while Harrbor opens, with and without
/// the home screen being drawn again under the animation.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the opening draws the home screen once', (tester) async {
    await tester.binding.setSurfaceSize(null);
    Future<double> play({required bool still}) async {
      final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
      final frames = <FrameTiming>[];
      await tester.pumpWidget(HarrborApp(key: UniqueKey(), runtime: runtime));
      if (!still) {
        final all = tester.widget<SnapshotWidget>(find
            .ancestor(
              of: find.byKey(const ValueKey('hub')),
              matching: find.byType(SnapshotWidget),
            )
            .first);
        all.controller.addListener(() => all.controller.allowSnapshotting = false);
      }
      binding.addTimingsCallback(frames.addAll);
      final end = DateTime.now().add(const Duration(seconds: 12));
      while (find.byType(HarrborBootOverlay).evaluate().isNotEmpty &&
          DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 4));
      }
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      binding.removeTimingsCallback(frames.addAll);
      final draw = [for (final f in frames) f.rasterDuration.inMicroseconds]..sort();
      final typical = draw[draw.length ~/ 2] / 1000;
      debugPrint('opening still=$still: ${frames.length} pictures, typical $typical ms, '
          'slowest ${draw.last / 1000} ms, build ${frames.map((f) => f.buildDuration.inMicroseconds).reduce((a, b) => a > b ? a : b) / 1000} ms');
      await tester.pumpWidget(const SizedBox());
      runtime.dispose();
      return typical;
    }

    await play(still: true); // warms up
    final before = await play(still: false);
    final now = await play(still: true);
    expect(now, lessThan(before * 1.1));
  });
}
