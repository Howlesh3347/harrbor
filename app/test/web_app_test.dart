import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/frame/window_frame.dart';
import 'package:harrbor_app/features/web/web_page.dart';
import 'package:harrbor_app/main.dart';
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
      final before = tester.getRect(text);
      await tester.tap(find.byKey(const ValueKey('card_full')));
      await tester.pumpAndSettle();
      expect(tester.element(text), same(page), reason: 'the page is not restarted');
      final after = tester.getRect(text);
      expect(after.left, 0);
      expect(after.top, 30 + HarrborWindow.slimBar + 2);
      expect(after.top, lessThan(before.top));
      expect(after.bottomRight, Offset(size.width, size.height));

      // Home leaves the app open; the next one fills the screen too.
      await tester.tap(find.byKey(const ValueKey('card_home')));
      await tester.pumpAndSettle();
      expect(FakeWebPage.made.single.closed, isFalse);
      expect(find.byKey(const ValueKey('dock_dial_trigger')), findsOneWidget);
      await tapInDial(tester, 'server:music:shop');
      expect(tester.getRect(find.text('page music.example.com')).left, 0);
      await tester.tap(find.byKey(const ValueKey('card_full')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('card_home')), findsNothing);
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
  }

  testWidgets('a page drawn by Windows waits for the window and leaves room for messages',
      (tester) async {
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
    final top = tester.getRect(text).top;

    runtime.notifications.show(title: 'Hello', message: 'There');
    await tester.pump();
    await tester.pump();
    final toast = tester.getRect(find.text('There'));
    expect(tester.getRect(text).top, greaterThan(toast.bottom));
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(tester.getRect(text).top, top);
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
