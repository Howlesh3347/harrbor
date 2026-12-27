import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget child, {Size size = const Size(390, 844)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: HarrborTheme.dark(), home: Scaffold(body: child)));
}

void main() {
  testWidgets('a row moves its control below the text when space is short', (tester) async {
    Widget row(double width) => Center(
          child: SizedBox(
            width: width,
            child: HarrborSettingsRow(
              icon: Icons.devices_outlined,
              title: 'Profile scope',
              subtitle: 'Saving changes shared across devices.',
              trailing: HarrborSegmented<bool>(
                options: const [
                  HarrborOption(value: false, label: 'All devices'),
                  HarrborOption(value: true, label: 'This android'),
                ],
                value: false,
                onChanged: (_) {},
              ),
            ),
          ),
        );
    await _pump(tester, row(360));
    final title = find.text('Profile scope');
    final control = find.byType(HarrborSegmented<bool>);
    expect(tester.getRect(control).top, greaterThan(tester.getRect(title).bottom));
    expect(tester.getSize(find.textContaining('Saving')).width, greaterThan(180));
    expect(tester.getRect(control).right, lessThanOrEqualTo(375));

    await _pump(tester, row(700), size: const Size(1000, 600));
    expect(tester.getRect(control).left, greaterThan(tester.getRect(title).right));
    expect(tester.takeException(), isNull);
  });

  testWidgets('dropdowns of a list line up on a phone, whatever the names', (tester) async {
    for (final width in [320.0, 360.0, 412.0]) {
      await _pump(
        tester,
        Column(
          children: [
            for (final (name, choices) in [
              ('Foto Scale', 2),
              ('Immich', 3),
              ('Wealthfolio', 2),
              ('Runtipi', 1),
            ])
              HarrborSettingsRow(
                title: name,
                trailing: HarrborSelect<int>(
                  value: 0,
                  options: [
                    for (var i = 0; i < choices; i++)
                      HarrborOption(value: i, label: 'Password and code'),
                  ],
                  onChanged: (_) {},
                ),
              ),
            HarrborSettingsRow(
              title: 'Also accept its own password',
              trailing: Switch(value: true, onChanged: (_) {}),
            ),
          ],
        ),
        size: Size(width, 700),
      );
      final right = {
        for (final e in find.byType(HarrborSelect<int>).evaluate())
          tester.getRect(find.byWidget(e.widget)).right.round(),
        tester.getRect(find.byType(Switch)).right.round(),
      };
      expect(right, {(width - 18).round()}, reason: 'one edge at $width');
      for (final name in ['Foto Scale', 'Immich', 'Wealthfolio', 'Runtipi']) {
        final row = find.ancestor(of: find.text(name), matching: find.byType(HarrborSettingsRow));
        final value = find.descendant(of: row, matching: find.text('Password and code'));
        expect(tester.getCenter(value).dy, closeTo(tester.getCenter(find.text(name)).dy, 1),
            reason: '$name beside its value at $width');
      }
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a full-width switch never leaves the screen', (tester) async {
    await _pump(
      tester,
      Padding(
        padding: const EdgeInsets.all(18),
        child: HarrborSegmented<int>(
          expand: true,
          options: const [
            HarrborOption(value: 0, label: 'My files'),
            HarrborOption(value: 1, label: 'Work (read-only)'),
          ],
          value: 1,
          onChanged: (_) {},
        ),
      ),
      size: const Size(320, 568),
    );
    expect(tester.getRect(find.byType(HarrborSegmented<int>)).right, 302);
    expect(tester.getRect(find.text('Work (read-only)')).right, lessThan(302));
  });

  testWidgets('the mouse wheel glides instead of jumping', (tester) async {
    await _pump(
      tester,
      HarrborPage(children: [for (var i = 0; i < 80; i++) SizedBox(height: 60, child: Text('$i'))]),
    );
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(200, 400));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(position.pixels, inExclusiveRange(0, 100), reason: 'on its way');
    // A second notch adds to where the first was going.
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(position.pixels, 200);
  });

  testWidgets('the opening animation plays in full with system animations off', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    var done = false;
    final wallpaper = Completer<void>();
    await _pump(
      tester,
      HarrborBootOverlay(ready: wallpaper.future, onCompleted: () => done = true),
    );
    await tester.pump(const Duration(milliseconds: 1000));
    double drawn() => tester.widget<HarrborBrandMark>(find.byType(HarrborBrandMark)).progress;
    expect(drawn(), 0, reason: 'waits for the wallpaper');
    wallpaper.complete();
    await tester.pump();
    await tester.pump();
    // Then until pictures come on time, for a moment at most.
    await tester.pump();
    Future<void> play(int ms) async {
      for (var i = 0; i < ms ~/ 16; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await play(800);
    final before = drawn();
    expect(before, inExclusiveRange(0, 1));
    // The computer stops for a moment: the logo goes on from where it was.
    await tester.pump(const Duration(milliseconds: 500));
    expect(drawn(), inExclusiveRange(before, before + 0.12));
    expect(done, isFalse);
    await play(2400);
    expect(done, isTrue);
  });

  testWidgets('the opening waits until pictures come as fast as the screen shows them',
      (tester) async {
    tester.view.display.refreshRate = 240;
    addTearDown(tester.view.display.reset);
    await _pump(tester, HarrborBootOverlay(onCompleted: () {}));
    await tester.pump();
    await tester.pump();
    double drawn() => tester.widget<HarrborBrandMark>(find.byType(HarrborBrandMark)).progress;
    Color color() => tester.widget<HarrborBrandMark>(find.byType(HarrborBrandMark)).color;
    // Four times slower than the screen: still rehearsing, too faint to see.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(color().a, lessThan(0.01));
    }
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 4));
    }
    expect(color().a, 1);
    expect(drawn(), inExclusiveRange(0, 0.5));
    await tester.pumpAndSettle();
  });

  test('the dial stays on screen and icons never overlap', () {
    for (final screen in const [Size(320, 568), Size(390, 844), Size(1440, 900), Size(2560, 1440)]) {
      for (final icon in [0.6, 1.0, 1.5]) {
        for (final gap in [0.7, 1.6]) {
          for (final inner in [0.7, 2.0]) {
            for (final lift in [0.0, 0.5]) {
              final g = HarrborDialGeometry.forScreen(
                screen,
                rings: 4,
                style: HarrborDialStyle(
                  iconScale: icon,
                  gap: gap,
                  inner: inner,
                  buttonLift: lift,
                  buttonSide: 0.4,
                ),
              );
              final why = '$screen icon $icon gap $gap inner $inner lift $lift';
              expect(g.disc * 2, lessThanOrEqualTo(screen.width), reason: why);
              expect(g.center.dy - g.disc, greaterThanOrEqualTo(-1), reason: why);
              expect((Offset.zero & screen).contains(g.center), isTrue, reason: why);
              for (var i = 1; i < g.radii.length; i++) {
                expect(g.radii[i] - g.radii[i - 1], greaterThanOrEqualTo(g.icon), reason: why);
              }
            }
          }
        }
      }
    }
  });

  testWidgets('back asks the newest handler first', (tester) async {
    final stack = HarrborBackStack();
    final asked = <String>[];
    await _pump(
      tester,
      HarrborBackScope(
        stack: stack,
        child: HarrborBackHandler(
          onBack: () {
            asked.add('window');
            return true;
          },
          child: HarrborBackHandler(
            onBack: () {
              asked.add('page');
              return asked.length == 1;
            },
            child: const SizedBox(),
          ),
        ),
      ),
    );
    expect(stack.handleBack(), isTrue);
    expect(asked, ['page']);
    expect(stack.handleBack(), isTrue);
    expect(asked, ['page', 'page', 'window']);
    await tester.pumpWidget(const SizedBox());
    expect(stack.handleBack(), isFalse);
  });

  test('a wallpaper frame survives saving and ignores nonsense', () {
    const f = WallpaperFrame(x: 42.5, y: 10, zoom: 1.5, whole: true);
    expect(WallpaperFrame.fromJson(f.toJson()), f);
    expect(WallpaperFrame.fromJson({'x': 900, 'z': -4}), const WallpaperFrame(x: 100));
    expect(WallpaperFrame.fromJson('x'), const WallpaperFrame());
  });

  testWidgets('an edit panel hides what is behind it', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: HarrborPanel(title: 'Dock', child: SizedBox())),
      ),
    );
    final surface = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(HarrborPanel),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(surface.color!.a, 1);
    expect(surface.elevation, 0);
  });
}
