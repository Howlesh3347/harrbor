import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

HarrborHalfDialItem _app(String id, {bool inner = false, int? ring}) => HarrborHalfDialItem(
      id: id,
      label: id,
      subtitle: '',
      icon: Icons.apps,
      isInner: inner,
      ring: ring,
    );

void main() {
  List<String> rings(List<HarrborHalfDialItem> items, {int perRing = 2, int maxRings = 2}) => [
        for (final ring in HarrborHalfDial.ringsOf(
          items,
          HarrborDialStyle(perRing: perRing, maxRings: maxRings),
        ))
          ring.map((i) => i.id).join(),
      ];

  test('apps find their own ring, and the last ring takes what is left', () {
    expect(rings([]), ['']);
    expect(rings([_app('a', inner: true), _app('b')]), ['a', 'b']);
    expect(
      rings([_app('a', inner: true), for (final i in 'bcdefg'.split('')) _app(i)]),
      ['a', 'bc', 'defg'],
    );
    expect(rings([_app('b'), _app('c'), _app('d')]), ['bc', 'd'], reason: 'nothing next to the button');
  });

  test('a chosen ring is kept, and the others make room', () {
    final a = _app('a', inner: true);
    expect(rings([a, _app('b', ring: 1), _app('c')]), ['ab', 'c']);
    expect(rings([a, _app('b'), _app('c', ring: 3)]), ['a', 'b', 'c']);
    expect(rings([a, _app('b', ring: 3)]), ['a', '', 'b'], reason: 'the ring between stays');
    expect(rings([_app('a', inner: true, ring: 2)]), ['', 'a']);
    expect(rings([a, _app('b'), _app('c'), _app('d', ring: 2)]), ['a', 'bd', 'c'],
        reason: 'd has its place first');
    expect(rings([a, _app('b', ring: 9)]), ['a', '', 'b'], reason: 'fewer rings than before');
    expect(rings([_app('z', ring: 1), a, _app('y', ring: 1)]), ['zay'], reason: 'the order stays');
  });

  testWidgets('each ring with too many apps turns by itself', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: Scaffold(
        body: HarrborHalfDial(
          items: [
            _app('home', inner: true),
            for (var i = 0; i < 6; i++) _app('m$i', ring: 2),
            for (var i = 0; i < 6; i++) _app('o$i', ring: 3),
          ],
          style: const HarrborDialStyle(perRing: 4),
          isOpen: true,
          onToggleOpen: () {},
          onSelect: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    Finder at(String id) => find.byKey(ValueKey('half_dial_$id'));
    expect(at('m5'), findsNothing);
    expect(at('o5'), findsNothing);
    final outer = tester.getCenter(at('o1'));

    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(tester.getCenter(at('m1'))));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 2000)));
    await tester.pumpAndSettle();
    expect(at('m5'), findsOneWidget);
    expect(at('o5'), findsNothing);
    expect(tester.getCenter(at('o1')), outer, reason: 'only the ring under the mouse');

    await tester.dragFrom(outer, const Offset(-900, 0));
    await tester.pumpAndSettle();
    expect(at('o5'), findsOneWidget);
    expect(at('m5'), findsOneWidget);
  });
}
