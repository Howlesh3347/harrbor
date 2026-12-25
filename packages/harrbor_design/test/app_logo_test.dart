import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

const _s = 256.0;

/// The three kinds of logo server apps come with.
void _dark(Canvas c) {
  c.drawRect(const Rect.fromLTWH(0, 0, _s, _s), Paint()..color = const Color(0xFF14161F));
  c.drawRRect(
    RRect.fromLTRBR(80, 40, 215, 175, const Radius.circular(26)),
    Paint()
      ..color = const Color(0xFFF7A94A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14,
  );
}

void _loose(Canvas c) {
  c.drawRect(const Rect.fromLTWH(0, 0, _s, _s), Paint()..color = Colors.white);
  const colors = [Color(0xFFFA2921), Color(0xFFFFB400), Color(0xFF18C249), Color(0xFF1E83F7)];
  for (var i = 0; i < 4; i++) {
    c.drawCircle(
      Offset(128 + (i.isEven ? 0 : (i == 1 ? 52 : -52)), 128 + (i.isOdd ? 0 : (i == 0 ? -52 : 52))),
      34,
      Paint()..color = colors[i],
    );
  }
}

void _tile(Canvas c) {
  c.drawRect(const Rect.fromLTWH(0, 0, _s, _s), Paint()..color = Colors.white);
  c.drawRRect(
    RRect.fromLTRBR(26, 26, 230, 230, const Radius.circular(46)),
    Paint()..color = const Color(0xFF3D3420),
  );
  // Light, and a good part of the tile, like Wealthfolio's.
  c.drawCircle(const Offset(128, 128), 66, Paint()..color = const Color(0xFFFAF4E8));
}

Future<ui.Image> _draw(void Function(Canvas) what) {
  final recorder = ui.PictureRecorder();
  what(Canvas(recorder));
  return recorder.endRecording().toImage(_s.toInt(), _s.toInt());
}

Future<({Uint8List? pixels, Rect part, bool isTile, Color? fill})> _cut(
  void Function(Canvas) what,
) async {
  final image = await _draw(what);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  return HarrborLogo.cutOut(data!.buffer.asUint8List(), image.width, image.height);
}

void main() {
  testWidgets('the plain background of a logo goes, a tile of its own stays',
      (tester) async {
    await tester.runAsync(() async {
      final dark = await _cut(_dark);
      expect(dark.isTile, isTrue);
      expect(dark.pixels, isNull, reason: 'left as it is');
      expect(dark.fill, const Color(0xFF14161F));

      final loose = await _cut(_loose);
      expect(loose.isTile, isFalse);
      expect(loose.pixels![3], 0, reason: 'the white corner is gone');
      expect(loose.pixels![(128 * 256 + 128) * 4 + 3], 0,
          reason: 'and the white between the petals');
      expect(loose.part.width, closeTo(172, 6));

      final tile = await _cut(_tile);
      expect(tile.isTile, isTrue);
      expect(tile.pixels![3], 0);
      expect(tile.part.left, closeTo(26, 2));
      expect(tile.pixels![(128 * 256 + 128) * 4 + 3], 255);
    });
  });

  testWidgets('a white symbol on nothing, and an empty picture', (tester) async {
    await tester.runAsync(() async {
      final white = await _cut((c) =>
          c.drawCircle(const Offset(128, 128), 60, Paint()..color = Colors.white));
      expect(white.isTile, isFalse);
      expect(white.part.width, closeTo(120, 3));
      final empty = await _cut((c) {});
      expect(empty.pixels, isNull);
    });
  });

  testWidgets('app icons golden: the same rim on every kind of logo', (tester) async {
    tester.view.physicalSize = const Size(640, 220);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final logos = <ImageProvider>[];
    await tester.runAsync(() async {
      for (final what in [_dark, _loose, _tile]) {
        final png = await (await _draw(what)).toByteData(format: ui.ImageByteFormat.png);
        final logo = MemoryImage(png!.buffer.asUint8List());
        expect(await HarrborLogo.of(logo), isNotNull);
        expect(HarrborLogo.ready(logo), isNotNull);
        logos.add(logo);
      }
    });
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: HarrborTheme.dark(),
      home: Material(
        color: const Color(0xFFB8762F),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final lit in [false, true])
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  HarrborAppIcon(icon: Icons.folder_outlined, size: 84, highlighted: lit),
                  for (final logo in logos)
                    HarrborAppIcon(
                      icon: Icons.apps,
                      size: 84,
                      image: logo,
                      highlighted: lit,
                    ),
                  HarrborAppIcon(
                    icon: Icons.apps,
                    size: 84,
                    image: logos.last,
                    highlighted: lit,
                    round: false,
                  ),
                ],
              ),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Column).first,
      matchesGoldenFile('goldens/app_icons.png'),
    );
  });

  testWidgets('a logo that cannot be loaded leaves the plain symbol', (tester) async {
    final broken = MemoryImage(Uint8List.fromList([1, 2, 3]));
    await tester.runAsync(() async => expect(await HarrborLogo.of(broken), isNull));
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: HarrborAppIcon(icon: Icons.apps, size: 84, image: broken),
    ));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.apps), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the place of the tab is remembered as text', () {
    const place = HarrborEdgePlace(left: true, at: 0.25);
    final back = HarrborEdgePlace.parse('$place');
    expect((back.left, back.at), (true, 0.25));
    for (final odd in ['', 'left', 'right:x', 'right:NaN']) {
      expect(HarrborEdgePlace.parse(odd).at, const HarrborEdgePlace().at);
    }
    expect(HarrborEdgePlace.parse('right:7').at, 1);
  });

  testWidgets('the panel fits a low screen and closes when the mouse leaves',
      (tester) async {
    tester.view.physicalSize = const Size(800, 380);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shapes = <RRect?>[];
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: Material(
        child: Stack(
          children: [
            HarrborEdgePanel(
              place: const HarrborEdgePlace(at: 1),
              onMoved: (_) {},
              onShape: shapes.add,
              apps: [
                for (var i = 0; i < 12; i++)
                  HarrborEdgeApp(id: '$i', label: 'App $i', icon: Icons.apps),
              ],
              actions: [
                HarrborEdgeAction(
                  id: 'window',
                  label: 'Window',
                  icon: Icons.close_fullscreen,
                  onTap: () {},
                ),
              ],
              onHome: () {},
              onSelect: (_) {},
              onCloseApp: (_) {},
            ),
          ],
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('edge_tab')));
    await tester.pumpAndSettle();
    final panel = tester.getRect(find.byKey(const ValueKey('edge_panel')));
    expect(panel.top, greaterThanOrEqualTo(0));
    expect(panel.bottom, lessThanOrEqualTo(380));
    expect(shapes.last!.outerRect, panel);
    expect(tester.takeException(), isNull);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: panel.center);
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(const Offset(100, 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('edge_panel')), findsOneWidget);
    await mouse.moveTo(panel.center);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('edge_panel')), findsOneWidget);
    await mouse.moveTo(const Offset(100, 100));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edge_panel')), findsNothing);
  });
}
