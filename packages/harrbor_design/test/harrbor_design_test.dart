import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('HarrborTheme and window/surface variants render cleanly',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: const Scaffold(
          body: HarrborSectionCard(
            title: 'Sample panel',
            subtitle: 'Reusable frame behavior',
            variant: HarrborCardVariant.accent,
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

  test('withBrand avoids red/orange error hues and keeps readable lightness', () {
    final tokens = HarrborThemeTokens.darkDefaults.withBrand(
      const Color(0xFFD93025),
    );
    final hsl = HSLColor.fromColor(tokens.accent);
    expect(hsl.hue >= 28.0 && hsl.hue <= 335.0, isTrue);
    expect(hsl.lightness, greaterThanOrEqualTo(0.38));
    expect(HSLColor.fromColor(tokens.brandLightest).lightness,
        greaterThanOrEqualTo(0.58));
  });

  testWidgets('HarrborWallpaperBackdrop switches preset cleanly',
      (tester) async {
    expect(HarrborWallpapers.byId('unknown').id, 'midnight_anchor');
    expect(
      HarrborWallpapers.nextAfter('midnight_anchor').id,
      'obsidian_gold',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: const Scaffold(
          body: HarrborWallpaperBackdrop(
            wallpaperId: 'obsidian_gold',
            child: Center(child: Text('Foreground')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Foreground'), findsOneWidget);
  });

  testWidgets('HarrborUnderlineMorphText transitions to updated text',
      (tester) async {
    Widget buildFor(String name) => MaterialApp(
          theme: HarrborTheme.dark(),
          home: Scaffold(
            body: Center(child: HarrborUnderlineMorphText(text: name)),
          ),
        );

    await tester.pumpWidget(buildFor('Howlesh'));
    expect(find.text('Howlesh'), findsOneWidget);

    await tester.pumpWidget(buildFor('Talha'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Talha'), findsOneWidget);
    expect(find.text('Howlesh'), findsNothing);
  });

  testWidgets('HarrborBootOverlay animates and triggers completion callback',
      (tester) async {
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(
          body: HarrborBootOverlay(
            onCompleted: () => done = true,
            duration: const Duration(milliseconds: 300),
          ),
        ),
      ),
    );

    expect(find.text('Harrbor'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('the opening waits for the screen behind it before it moves',
      (tester) async {
    final ready = Completer<void>();
    final events = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: HarrborBootOverlay(
        ready: ready.future,
        onStart: () => events.add('start'),
        onCompleted: () => events.add('done'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    expect(events, isEmpty);
    ready.complete();
    await tester.pumpAndSettle();
    expect(events, ['start', 'done']);
  });

  testWidgets('Settings primitives render and fire callbacks', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var query = '';
    var navTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(
          body: Column(
            children: [
              const HarrborSectionHeader(title: 'Appearance'),
              HarrborSearchField(
                controller: controller,
                onChanged: (v) => query = v,
              ),
              HarrborSidebarNavItem(
                icon: Icons.palette_outlined,
                label: 'Appearance',
                selected: true,
                badgeCount: 2,
                onTap: () => navTapped = true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('APPEARANCE'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'wall');
    expect(query, 'wall');

    await tester.tap(find.text('Appearance'));
    expect(navTapped, isTrue);
  });

  testWidgets('Telemetry gauge card and log console filter and copy',
      (tester) async {
    var copied = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                const HarrborMetricGaugeCard(
                  title: 'CPU',
                  value: '32%',
                  subtitle: '4 vCPU',
                  progress: 0.32,
                  icon: Icons.memory,
                ),
                HarrborLogConsole(
                  entries: const [
                    HarrborConsoleLogEntry(
                      timestamp: '10:00:01',
                      source: 'api',
                      severity: HarrborLogSeverity.info,
                      message: 'Started listener',
                    ),
                    HarrborConsoleLogEntry(
                      timestamp: '10:01:12',
                      source: 'backup',
                      severity: HarrborLogSeverity.error,
                      message: 'Timeout reaching remote',
                    ),
                  ],
                  onCopyLog: (text) => copied = text,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('CPU'), findsOneWidget);
    // A normal reading stays quiet; only trouble gets a label.
    expect(find.text('High'), findsNothing);

    await tester.tap(find.text('ERROR'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Timeout reaching remote'), findsOneWidget);
    expect(find.textContaining('Started listener'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('copy_logs_button')));
    expect(copied, contains('ERROR backup'));
  });

  testWidgets('a meter near its limit says so in words, not only in colour',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: const Scaffold(
        body: HarrborMetricGaugeCard(
          title: 'Disk',
          value: '95 GB',
          subtitle: 'of 100 GB',
          progress: 0.95,
          visual: HarrborMeterVisual.ring,
        ),
      ),
    ));
    expect(find.text('High'), findsOneWidget);
    expect(find.text('95%'), findsOneWidget);
  });
}
