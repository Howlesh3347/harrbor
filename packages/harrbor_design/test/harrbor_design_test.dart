import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_design/harrbor_design.dart';

void main() {
  testWidgets('HarrborTheme and window/surface variants render cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: const Scaffold(
          body: HarrborWindowFrame(
            title: 'Sample panel',
            subtitle: 'Reusable frame behavior',
            variant: HarrborSurfaceVariant.framedAccent,
            child: HarrborStatusBadge(
              label: 'Healthy',
              tone: HarrborBadgeTone.healthy,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Sample panel'), findsOneWidget);
    expect(find.text('Reusable frame behavior'), findsOneWidget);
    expect(find.text('Healthy'), findsOneWidget);
  });
}
