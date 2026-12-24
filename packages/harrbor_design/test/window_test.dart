import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

const _wallpaper = Color(0xFF3366CC);

Future<void> _pump(WidgetTester tester, Widget child, {Size size = const Size(1440, 900)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: HarrborTheme.dark(),
    home: Scaffold(backgroundColor: _wallpaper, body: child),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final size in HarrborWindowSize.values) {
    testWidgets('${size.name} window rises from the bottom and never dims the wallpaper',
        (tester) async {
      var closed = 0;
      await _pump(
        tester,
        HarrborWindow(
          size: size,
          onClose: () => closed++,
          child: const SizedBox.expand(key: ValueKey('content')),
        ),
      );
      final card = tester.getRect(find.byKey(const ValueKey('content')));
      expect(card.bottom, 900);
      expect(card.width, lessThanOrEqualTo(size.maxWidth));
      expect(card.center.dx, 720);
      // Nothing outside the card paints a dark layer.
      expect(find.byType(ModalBarrier).evaluate().where((e) {
        final color = (e.widget as ModalBarrier).color;
        return color != null && color.a > 0;
      }), isEmpty);
      expect(
        find.descendant(
          of: find.byType(HarrborWindow),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
      );
      await tester.tapAt(const Offset(5, 5));
      expect(closed, 1);
      await tester.tap(find.byTooltip('Close'));
      expect(closed, 2);
    });
  }

  testWidgets('a full window covers the screen and still leads home',
      (tester) async {
    var home = 0;
    var toggled = 0;
    late double corner;
    await _pump(
      tester,
      HarrborWindow(
        full: true,
        onToggleFull: () => toggled++,
        onTapOutside: () => home++,
        onClose: () {},
        child: Builder(builder: (context) {
          corner = HarrborWindow.cornerSpace(context);
          expect(HarrborWindow.isFull(context), isTrue);
          return const SizedBox.expand(key: ValueKey('content'));
        }),
      ),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('content'))),
      const Rect.fromLTWH(0, 0, 1440, 900),
    );
    final first = tester.getRect(find.byTooltip('Home'));
    expect(first.left, greaterThanOrEqualTo(1440 - corner - 10));
    expect(first.top, greaterThanOrEqualTo(8), reason: 'the top edge belongs to the window bar');
    await tester.tap(find.byTooltip('Home'));
    await tester.tap(find.byTooltip('Show in a window'));
    expect((home, toggled), (1, 1));
  });

  testWidgets('log panel leaves the wheel to the page until it is clicked',
      (tester) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    await _pump(
      tester,
      ListView(
        controller: page,
        children: [
          HarrborLogPanel(
            itemCount: 60,
            itemBuilder: (_, i) => Text('line $i', style: kHarrborMonoStyle),
          ),
          const SizedBox(height: 3000),
        ],
      ),
    );
    final panel = find.byType(HarrborLogPanel);
    double logOffset() => tester
        .state<ScrollableState>(
          find.descendant(of: panel, matching: find.byType(Scrollable)),
        )
        .position
        .pixels;
    Color border() => ((tester
                .widget<AnimatedContainer>(
                  find.descendant(of: panel, matching: find.byType(AnimatedContainer)),
                )
                .decoration! as BoxDecoration)
            .border! as Border)
        .top
        .color;
    final tokens = HarrborTheme.tokensOf(tester.element(panel));
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    Future<void> wheel(double dy) async {
      mouse.hover(tester.getCenter(panel));
      await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
      await tester.pumpAndSettle();
    }

    await wheel(40);
    expect(page.offset, 40, reason: 'the page scrolls');
    expect(logOffset(), 0, reason: 'the log does not');
    expect(border(), isNot(tokens.brandLightest));

    await tester.tap(panel);
    await tester.pumpAndSettle();
    expect(border(), tokens.brandLightest);
    await wheel(40);
    expect(page.offset, 40, reason: 'now the page stays');
    expect(logOffset(), 40, reason: 'and the log scrolls');

    await tester.tapAt(const Offset(700, 600));
    await tester.pumpAndSettle();
    expect(border(), isNot(tokens.brandLightest));
    await wheel(40);
    expect(page.offset, 80);
    expect(logOffset(), 40);
  });
}
