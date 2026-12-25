import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/frame/window_frame.dart';
import 'package:harrbor_app/features/web/web_page.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_app/services/page_holes.dart';
import 'package:harrbor_app/version.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';
import 'support/fake_web_page.dart';

void main() {
  test('the sign-in page stays inside, other sites do not', () {
    final home = Uri.parse('https://notes.example.com');
    bool inside(String url) => staysInside(home, Uri.parse(url));
    expect(inside('https://notes.example.com/a?b=c'), isTrue);
    expect(inside('https://example.com/login?redirect_url=x'), isTrue);
    expect(inside('blob:https://notes.example.com/1'), isTrue);
    expect(inside('https://example.org'), isFalse);
    expect(inside('https://badexample.com'), isFalse);
    expect(inside('http://notes.example.com'), isFalse);
    expect(inside('file:///etc/passwd'), isFalse);
  });

  test('an aborted visit is a download only when a page is already there', () {
    expect(windowsVisitFailed(9, pageShown: true), isFalse);
    expect(windowsVisitFailed(9, pageShown: false), isTrue);
    expect(windowsVisitFailed(13, pageShown: true), isTrue);
  });

  test('the message after an update is about this version', () {
    expect(kWhatsNew.version, kHarrborAppVersion);
    expect(kWhatsNew.text.length, inInclusiveRange(15, 110));
  });

  Future<HarrborRuntime> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FakeWebPage.made.clear();
    final server = FakeServerApps();
    server.installed.last['status'] = 'running';
    final runtime = bootstrapHarrbor(
      deviceKind: size.width < 600 ? DeviceKind.android : DeviceKind.desktop,
      connection: server.connection,
    );
    addTearDown(runtime.dispose);
    await runtime.serverApps.refresh();
    await tester.pumpWidget(HarrborApp(
      runtime: runtime,
      showBootOverlay: false,
      webPages: FakeWebPage.new,
    ));
    await tester.pumpAndSettle();
    return runtime;
  }

  Future<void> tapInDial(WidgetTester tester, String id) async {
    final item = find.byKey(ValueKey('half_dial_$id'));
    if (item.evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
      await tester.pumpAndSettle();
    }
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('a server app opens in a Harrbor window at ${size.width}', (tester) async {
      await open(tester, size);
      await tapInDial(tester, 'server:notes:shop');
      expect(find.byType(HarrborWindow), findsOneWidget);
      expect(find.text('page notes.example.com'), findsOneWidget);
      final notes = FakeWebPage.made.single;
      expect(notes.calls, ['shown']);

      // Back first goes back inside the page.
      notes.set(back: true);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('web_back')));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(notes.calls, ['shown', 'back', 'back']);
      notes.set(back: false, error: 'The page could not be reached.');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try again'));
      expect(notes.calls.last, 'reload');
      notes.set();
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(HarrborWindow), findsNothing);
      expect(notes.closed, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an app left open keeps its page, and closing frees it', (tester) async {
    await open(tester, const Size(1280, 800));
    await tapInDial(tester, 'server:notes:shop');
    await tester.tapAt(const Offset(10, 300)); // beside the window
    await tester.pumpAndSettle();
    expect(find.byType(HarrborWindow), findsNothing);
    final notes = FakeWebPage.made.single;
    expect(notes.calls, ['shown', 'hidden']);
    expect(notes.closed, isFalse);

    await tapInDial(tester, 'server:music:shop');
    expect(FakeWebPage.made, hasLength(2));
    expect(find.byType(HarrborOpenModulesBar), findsOneWidget);
    await tester.tap(find.descendant(
      of: find.byType(HarrborOpenModulesBar),
      matching: find.text('Notes'),
    ));
    await tester.pumpAndSettle();
    expect(FakeWebPage.made, hasLength(2), reason: 'the same page returns');
    expect(find.text('page notes.example.com'), findsOneWidget);

    await tester.tap(find.byTooltip('Close').first);
    await tester.pumpAndSettle();
    expect(notes.closed, isTrue);
    expect(find.text('page music.example.com'), findsOneWidget);
  });

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('an app can fill the screen at ${size.width}', (tester) async {
      final runtime = await open(tester, size);
      tester.view.padding = const FakeViewPadding(top: 30);
      await tapInDial(tester, 'server:notes:shop');
      final text = find.text('page notes.example.com');
      final page = tester.element(text);
      await tester.tap(find.byKey(const ValueKey('card_full')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(tester.element(text), same(page), reason: 'the page is not restarted');
      expect(
        tester.getRect(text),
        Rect.fromLTRB(0, 30, size.width, size.height),
        reason: 'nothing but the page, below the status bar',
      );

      Future<void> inPanel(String key) async {
        await tester.tap(find.byKey(const ValueKey('edge_tab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('edge_panel')), findsNothing);
      }

      final notes = FakeWebPage.made.single;
      await inPanel('edge_reload');
      expect(notes.calls.last, 'reload');

      // Only Home, Reload, Window and the apps that are open.
      final inThere = find.descendant(
        of: find.byKey(const ValueKey('edge_panel')),
        matching: find.byType(InkWell),
      );
      await tester.tap(find.byKey(const ValueKey('edge_tab')));
      await tester.pumpAndSettle();
      expect(inThere, findsNWidgets(4));
      await tester.tap(find.byKey(const ValueKey('edge_home')));
      await tester.pumpAndSettle();
      await tapInDial(tester, 'server:music:shop');
      expect(tester.getRect(find.text('page music.example.com')).left, 0);
      await tester.tap(find.byKey(const ValueKey('edge_tab')));
      await tester.pumpAndSettle();
      expect(inThere, findsNWidgets(5));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(HarrborOpenModulesBar), findsNothing);
      await inPanel('edge_app_server:notes:shop');
      expect(text, findsOneWidget);
      expect(FakeWebPage.made, hasLength(2), reason: 'the same page returns');
      await inPanel('edge_close_server:music:shop');
      expect(FakeWebPage.made.last.closed, isTrue);
      expect(text, findsOneWidget);

      // Esc closes the panel first, not the app.
      await tester.tap(find.byKey(const ValueKey('edge_tab')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edge_panel')), findsNothing);
      expect(text, findsOneWidget);

      await inPanel('edge_home');
      expect(notes.closed, isFalse);
      expect(find.byKey(const ValueKey('edge_tab')), findsNothing);
      expect(find.byKey(const ValueKey('dock_dial_trigger')), findsOneWidget);

      await tapInDial(tester, 'server:notes:shop');
      await inPanel('edge_window');
      expect(find.byKey(const ValueKey('card_full')), findsOneWidget);
      expect(
        runtime.settings.resolve<bool>(
          HarrborSettingKeys.appsFull,
          device: runtime.defaultDeviceKind,
          fallback: true,
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the tab stays where it is dragged at ${size.width}', (tester) async {
      final runtime = await open(tester, size);
      runtime.settings.setDeviceOverride(
          HarrborSettingKeys.appsFull, runtime.defaultDeviceKind, true);
      await tapInDial(tester, 'server:notes:shop');
      final tab = find.byKey(const ValueKey('edge_tab'));
      expect(tester.getRect(tab).right, size.width);
      await tester.dragFrom(tester.getCenter(tab), Offset(30 - size.width, 200));
      await tester.pumpAndSettle();
      expect(tester.getRect(tab).left, 0);
      final at = tester.getRect(tab);

      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const ValueKey('edge_panel'))).left, 8);
      await tester.tap(find.byKey(const ValueKey('edge_home')));
      await tester.pumpAndSettle();
      await tapInDial(tester, 'server:music:shop');
      expect(tester.getRect(tab), at, reason: 'the same for every app');

      // Past the ends it stops at the ends.
      await tester.dragFrom(tester.getCenter(tab), Offset(0, size.height * 2));
      await tester.pumpAndSettle();
      expect(tester.getRect(tab).bottom, lessThanOrEqualTo(size.height));
      await tester.dragFrom(tester.getCenter(tab), Offset(0, -size.height * 2));
      await tester.pumpAndSettle();
      expect(tester.getRect(tab).top, greaterThanOrEqualTo(0));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('where Windows draws the page, Harrbor has holes in it', (tester) async {
    final runtime = await open(tester, const Size(1280, 800));
    FakeWebPage.onTop = true;
    addTearDown(() => FakeWebPage.onTop = false);
    runtime.settings.setDeviceOverride(
        HarrborSettingKeys.appsFull, DeviceKind.desktop, true);
    await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('half_dial_server:notes:shop')));
    final text = find.text('page notes.example.com');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.byType(HarrborWindow), findsOneWidget);
    expect(text, findsNothing, reason: 'the window is still moving');
    await tester.pumpAndSettle();

    final tab = tester.getRect(find.byKey(const ValueKey('edge_tab')));
    final hole = PageHoles.open['edge']!;
    expect(hole.left, tab.left);
    expect(hole.top, tab.top);
    expect(hole.right, greaterThan(1280), reason: 'round only on the inside');

    await tester.tap(find.byKey(const ValueKey('edge_tab')));
    await tester.pumpAndSettle();
    expect(
      PageHoles.open['edge']!.outerRect,
      tester.getRect(find.byKey(const ValueKey('edge_panel'))),
    );

    runtime.notifications.show(title: 'Hello', message: 'There');
    await tester.pump();
    await tester.pump();
    final toast = tester.getRect(find.text('There'));
    expect(PageHoles.open['messages']!.outerRect.contains(toast.center), isTrue);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(PageHoles.open.containsKey('messages'), isFalse);

    if (find.byKey(const ValueKey('edge_tab')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('edge_tab')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('edge_home')));
    await tester.pumpAndSettle();
    expect(PageHoles.open.containsKey('edge'), isFalse);
  });

  testWidgets('the window buttons show only at the top edge', (tester) async {
    final asked = <String>[];
    var maximised = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      WindowFrame.channel,
      (call) async {
        asked.add(call.method);
        if (call.method == 'maximise') maximised = !maximised;
        return maximised;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFrame.channel, null));
    var below = 0;
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
      builder: (_, child) => WindowFrame(child: child!),
      home: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => below++,
        child: const SizedBox.expand(),
      ),
    ));
    await tester.pumpAndSettle();
    final close = find.byKey(const ValueKey('window_close'));
    expect(close, findsNothing);
    await tester.tapAt(const Offset(780, 20));
    expect(below, 1, reason: 'the hidden bar covers nothing');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(400, 300));
    await mouse.moveTo(const Offset(400, 5));
    await tester.pump(const Duration(milliseconds: 50));
    expect(close, findsNothing, reason: 'passing by does not show it');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(close, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('window_minimise')));
    await tester.tap(close);
    await tester.dragFrom(const Offset(300, 20), const Offset(40, 40));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(asked, ['state', 'minimise', 'close', 'drag']);

    await mouse.moveTo(const Offset(400, 200));
    await tester.pumpAndSettle();
    expect(close, findsNothing);
    await tester.tapAt(const Offset(300, 1));
    expect(asked.last, 'resizeTop');
  });
}
