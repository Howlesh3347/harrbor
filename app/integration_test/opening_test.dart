import 'dart:ui' show FramePhase;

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
      double drawn() => tester
          .widget<HarrborBrandMark>(find.descendant(
            of: find.byType(HarrborBootOverlay),
            matching: find.byType(HarrborBrandMark),
          ))
          .progress;
      final end = DateTime.now().add(const Duration(seconds: 12));
      bool playing() =>
          find.byType(HarrborBootOverlay).evaluate().isNotEmpty &&
          DateTime.now().isBefore(end);
      // Drawing the logo starts at nothing, after the rehearsal.
      final since = Stopwatch()..start();
      while (playing() && !(since.elapsedMilliseconds > 100 && drawn() > 0 && _visible(tester))) {
        await tester.pump(const Duration(milliseconds: 4));
      }
      final waited = since.elapsedMilliseconds;
      void collect(List<FrameTiming> some) => frames.addAll(some);
      await Future<void>.delayed(Duration.zero);
      final from = DateTime.now().microsecondsSinceEpoch;
      binding.addTimingsCallback(collect);
      while (playing()) {
        await tester.pump(const Duration(milliseconds: 4));
      }
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      binding.removeTimingsCallback(collect);
      frames.removeWhere(
        (f) => f.timestampInMicroseconds(FramePhase.rasterFinishWallTime) < from,
      );
      final draw = [for (final f in frames) f.rasterDuration.inMicroseconds]..sort();
      final typical = draw[draw.length ~/ 2] / 1000;
      final late = [
        for (final (i, f) in frames.indexed)
          if (f.rasterDuration.inMilliseconds > 16 || f.buildDuration.inMilliseconds > 16)
            '$i: build ${f.buildDuration.inMilliseconds} draw ${f.rasterDuration.inMilliseconds}',
      ];
      debugPrint('opening still=$still: began after $waited ms, ${frames.length} pictures, '
          'typical $typical ms, slowest ${draw.last / 1000} ms, late: $late');
      await tester.pumpWidget(const SizedBox());
      runtime.dispose();
      return typical;
    }

    await play(still: true); // as after a fresh start
    final before = await play(still: false);
    final now = await play(still: true);
    expect(now, lessThan(before * 1.1));
  });
}

/// Whether the logo can be seen, not only rehearsed.
bool _visible(WidgetTester tester) {
  final mark = tester.widget<HarrborBrandMark>(find.descendant(
    of: find.byType(HarrborBootOverlay),
    matching: find.byType(HarrborBrandMark),
  ));
  return mark.color.a > 0.5;
}
