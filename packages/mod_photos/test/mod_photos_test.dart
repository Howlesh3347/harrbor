import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:harrbor_design/testing.dart';
import 'package:harrbor_media/harrbor_media.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_photos/mod_photos.dart';

import 'fake_library.dart';

void main() {
  late FakeLibrary library;
  late SettingsStore settings;
  late FakeOutlet outlet;
  late FakeAutomation automation;
  late PhotosModule module;
  List<File> picked = const [];

  /// Pictures are decoded in real time, which a test has to wait for.
  Future<void> settle(WidgetTester tester) async {
    for (var n = 0; n < 3; n++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> open(WidgetTester tester, {Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(library.draw);
    final device = size.width < 900 ? DeviceKind.android : DeviceKind.desktop;
    outlet = FakeOutlet(device == DeviceKind.android);
    final messages = HarrborNotificationController();
    addTearDown(messages.dispose);
    module = PhotosModule(
      library: library,
      automation: automation,
      outlet: outlet,
      pickFiles: ({required bool phone}) async => picked,
    );
    final host = ModuleHost(
      deviceKind: device,
      settings: settings,
      storage: const SystemFallbackStorageProvider(),
      openModule: (_) {},
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
        builder: (_, child) => HarrborToastScope(
          controller: messages,
          child: HarrborToastHost(controller: messages, child: child!),
        ),
        home: Scaffold(
          backgroundColor: HarrborThemeTokens.darkDefaults.canvas,
          body: Builder(builder: (context) => module.buildHome(context, host)),
        ),
      ),
    );
    await settle(tester);
  }

  setUpAll(() async {
    await loadHarrborTestFonts();
    HarrborMediaView.standIn = (view) => Material(
          child: Column(
            children: [
              Row(children: [...view.leading, ...view.trailing]),
              Text('plays ${view.url}${view.loop ? ' again and again' : ''}'),
            ],
          ),
        );
  });

  setUp(() {
    PaintingBinding.instance.imageCache.clear();
    library = FakeLibrary();
    automation = FakeAutomation();
    picked = const [];
    settings = SettingsStore();
  });

  Finder tile(int n) => find.byKey(ValueKey('picture_p$n'));
  Finder pageOf(int n) => find.byKey(ValueKey('page_p$n'));
  final pages = find.byKey(const ValueKey('photo_pages'));

  double shownWidth(WidgetTester tester, int n) => tester
      .getRect(find.descendant(of: pageOf(n), matching: find.byType(Hero)))
      .width;

  Future<void> pinch(WidgetTester tester, Offset middle, double from, double to) async {
    final a = await tester.startGesture(middle - Offset(from, 0), pointer: 7);
    final b = await tester.startGesture(middle + Offset(from, 0), pointer: 8);
    for (var n = 1; n <= 10; n++) {
      final now = from + (to - from) * n / 10;
      await a.moveTo(middle - Offset(now, 0));
      await b.moveTo(middle + Offset(now, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  }

  group('layout', () {
    test('rows are full, in order, and never overlap', () {
      for (final height in [60.0, 150.0, 330.0, 600.0]) {
        final layout = GridLayout(library.all, width: 390, rowHeight: height);
        var next = 0;
        var top = 0.0;
        for (final row in layout.rows) {
          expect(row.top, closeTo(top, 0.01));
          top += row.height;
          if (row.count == 0) continue;
          expect(row.first, next);
          next += row.count;
          expect(row.lefts.last + row.widths.last, lessThanOrEqualTo(390.01));
        }
        expect(next, library.all.length);
        expect(top, closeTo(layout.height, 0.01));
        for (var n = 0; n < library.all.length; n += 7) {
          expect(layout.pictureAt(layout.rectOf(n).center), n);
        }
      }
    });

    test('dates are days, and months when the pictures are small', () {
      expect(GridLayout(library.all, width: 390, rowHeight: 215).rows.first.title, 'Wed, 30 December 2026');
      expect(GridLayout(library.all, width: 390, rowHeight: 62).rows.first.title, 'December 2026');
      expect(GridLayout(const [], width: 390, rowHeight: 62).rows, isEmpty);
    });

    test('fifty thousand pictures are laid out in a moment', () {
      final many = FakeLibrary(count: 50000).all;
      final watch = Stopwatch()..start();
      GridLayout(many, width: 390, rowHeight: 100);
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });
  });

  testWidgets('two fingers change the size, and the picture under them stays', (tester) async {
    await open(tester);
    final before = tester.getSize(tile(1)).height;
    final middle = tester.getCenter(tile(1));
    await pinch(tester, middle, 40, 110);
    expect(tester.getSize(tile(1)).height, greaterThan(before * 1.5));
    expect(tester.getRect(tile(1)).inflate(30).contains(middle), isTrue);
    expect(find.byKey(const ValueKey('photo_pages')), findsNothing, reason: 'nothing opened');
    final kept = settings.resolve<int>('photos.grid_size', device: DeviceKind.android, fallback: -1);
    expect(kept, greaterThan(3));
    await pinch(tester, tester.getCenter(tile(1)), 150, 20);
    expect(tester.getSize(tile(1)).height, lessThan(before * 0.6));
    // One finger still scrolls afterwards.
    await tester.drag(find.byKey(const ValueKey('photo_grid')), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.text('Photos').hitTestable(), findsNothing);
  });

  testWidgets('Ctrl and the wheel do the same on a PC', (tester) async {
    await open(tester, size: const Size(1200, 800));
    final before = tester.getSize(tile(1)).height;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: tester.getCenter(tile(1)), scrollDelta: const Offset(0, -100)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(tester.getSize(tile(1)).height, greaterThan(before * 1.2));
  });

  testWidgets('swipes from picture to picture, a little is not enough', (tester) async {
    await open(tester);
    await tester.tap(tile(0));
    await settle(tester);
    expect(pageOf(0).hitTestable(), findsOneWidget);
    final finger = await tester.startGesture(tester.getCenter(pages));
    for (var n = 0; n < 6; n++) {
      await finger.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getCenter(pageOf(0)).dx, lessThan(150), reason: 'follows the finger');
    expect(pageOf(1), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(pageOf(0)).dx, closeTo(195, 1));
    await tester.fling(pages, const Offset(-200, 0), 1500);
    await settle(tester);
    expect(tester.getCenter(pageOf(1)).dx, closeTo(195, 1));
  });

  testWidgets('zoom: tapping twice, two fingers, moving around, and out again', (tester) async {
    await open(tester);
    await tester.tap(tile(0));
    await settle(tester);
    final whole = shownWidth(tester, 0);
    final at = tester.getCenter(pages);

    Future<void> tapTwice() async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      await settle(tester);
    }

    await tapTwice();
    expect(shownWidth(tester, 0), closeTo(whole * 3, whole * 0.05));
    expect(library.asked, contains('p0 large'), reason: 'sharper once it is enlarged');
    // Moves the picture, not to the next one.
    await tester.drag(pages, const Offset(-80, 60));
    await tester.pumpAndSettle();
    expect(tester.getCenter(pageOf(0)).dx, closeTo(195, 1));
    await tapTwice();
    expect(shownWidth(tester, 0), closeTo(whole, 1));

    // Two fingers, again and again: it never gets stuck.
    for (var round = 0; round < 3; round++) {
      await pinch(tester, at, 40, 120);
      expect(shownWidth(tester, 0), greaterThan(whole * 2));
      await pinch(tester, at, 150, 20);
      expect(shownWidth(tester, 0), closeTo(whole, 1));
    }
    await tester.fling(pages, const Offset(-200, 0), 1500);
    await settle(tester);
    expect(tester.getCenter(pageOf(1)).dx, closeTo(195, 1), reason: 'and swiping still works');
  });

  testWidgets('the wheel zooms towards the mouse on a PC, and the arrows go on', (tester) async {
    await open(tester, size: const Size(1200, 800));
    await tester.tap(tile(0));
    await settle(tester);
    final whole = shownWidth(tester, 0);
    for (final by in [-400.0, 400.0, 400.0]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: tester.getCenter(pages), scrollDelta: Offset(0, by)),
      );
      await tester.pumpAndSettle();
      if (by < 0) expect(shownWidth(tester, 0), greaterThan(whole * 2));
    }
    expect(shownWidth(tester, 0), closeTo(whole, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(pageOf(1).hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(pages, findsNothing);
  });

  testWidgets('pulled down it closes, and the grid shows where you were', (tester) async {
    await open(tester);
    await tester.tap(tile(0));
    await settle(tester);
    await tester.drag(pages, const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(pages, findsOneWidget, reason: 'a little is not enough');
    for (var n = 0; n < 11; n++) {
      await tester.fling(pages, const Offset(-200, 0), 1500);
      await settle(tester);
    }
    await tester.drag(pages, const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(pages, findsNothing);
    expect(tile(11).hitTestable(), findsOneWidget);
  });

  testWidgets('Back leaves the info first, then the picture', (tester) async {
    await open(tester);
    await tester.tap(tile(1));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('photo_info')));
    await tester.pumpAndSettle();
    expect(find.text('p1.png').hitTestable(), findsOneWidget);
    expect(find.text('A Scene to Remember').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('p1.png').hitTestable(), findsNothing);
    expect(pages, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(pages, findsNothing);
  });

  testWidgets('versions of a picture: the strip, and comparing them', (tester) async {
    await open(tester);
    await tester.tap(tile(3));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('version_p3.1')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('photo_compare')));
    await settle(tester);
    Rect shown(String id) => tester.getRect(
          find.descendant(of: find.byKey(ValueKey('compared_$id')), matching: find.byType(CustomSingleChildLayout)).first,
        );
    // The original on the left, the one on top on the right.
    await tester.drag(find.byKey(const ValueKey('compare_handle')), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byKey(const ValueKey('compare_handle'))).dx, lessThan(130));
    final before = shown('p3');
    await pinch(tester, const Offset(195, 300), 40, 120);
    expect(shown('p3').width, greaterThan(before.width * 1.8));
    expect(shown('p3.2'), shown('p3'), reason: 'both move as one');

    await tester.tap(find.text('Both'));
    await settle(tester);
    expect(find.byKey(const ValueKey('compared_p3')), findsOneWidget);
    await tester.tap(find.text('One'));
    await settle(tester);
    // Another version for A.
    await tester.tap(find.byKey(const ValueKey('version_p3.1')).last);
    await settle(tester);
    expect(find.byKey(const ValueKey('compared_p3.1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('compare_back')));
    await tester.pumpAndSettle();
    expect(pages, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  /// Messages go by themselves after a while.
  Future<void> forget(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
  }

  Finder button(String key) => find.byKey(ValueKey(key));

  /// To another place, through the list that a phone opens first.
  Future<void> go(WidgetTester tester, PhotosSection section) async {
    if (button('photos_places').evaluate().isNotEmpty) {
      await tester.tap(button('photos_places'));
      await settle(tester);
    }
    await tester.tap(button('section_${section.name}'));
    await settle(tester);
  }

  testWidgets('every pixel of a large picture, only where you look', (tester) async {
    await open(tester);
    await tester.tap(tile(3));
    await settle(tester);
    final at = tester.getCenter(pages);
    await pinch(tester, at, 30, 90);
    await settle(tester);
    expect(library.asked.where((a) => a.contains('part')), isEmpty, reason: 'not yet needed');
    for (var n = 0; n < 3; n++) {
      await pinch(tester, at, 30, 90);
    }
    await settle(tester);
    final parts = library.asked.where((a) => a.startsWith('p3 part')).toList();
    expect(parts, contains('p3 part 4 4'), reason: 'the middle of 9000 pixels');
    expect(parts, isNot(contains('p3 part 0 0')));
    // It lies exactly where it belongs: 1024 of 9000 pixels.
    final whole = shownWidth(tester, 3);
    final part = tester.getRect(find.byKey(const ValueKey('part_p3_4_4')));
    expect(part.width, closeTo(whole * 1024 / 9000, 0.5));
    final picture = tester.getRect(find.descendant(of: pageOf(3), matching: find.byType(Hero)));
    expect(part.left, closeTo(picture.left + whole * 4096 / 9000, 0.5));
    // One of 3000 pixels has nothing more to show.
    await tester.tap(find.byKey(const ValueKey('version_p3.1')));
    await settle(tester);
    expect(library.asked.where((a) => a.startsWith('p3.1 part')), isEmpty);
  });

  testWidgets('holding chooses, moving on takes the ones on the way', (tester) async {
    await open(tester);
    final finger = await tester.startGesture(tester.getCenter(tile(0)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(button('chosen_bar'), findsOneWidget);
    await finger.moveTo(tester.getCenter(tile(3)));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.descendant(of: button('chosen_bar'), matching: find.text('4')), findsOneWidget);
    // A tap now chooses, and does not open.
    await tester.tap(tile(1));
    await tester.pumpAndSettle();
    expect(pages, findsNothing);
    await tester.tap(button('chosen_stack'));
    await tester.pumpAndSettle();
    expect(library.done, ['stack [p0, p2, p3]']);
    expect(button('chosen_bar'), findsNothing);
    await forget(tester);
  });

  testWidgets('a date chooses its day, and the cross ends it', (tester) async {
    await open(tester);
    await tester.longPress(tile(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wed, 30 December 2026'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: button('chosen_bar'), matching: find.text('3')), findsOneWidget);
    await tester.tap(button('chosen_done'));
    await tester.pumpAndSettle();
    expect(button('chosen_bar'), findsNothing);
  });

  testWidgets('deletes, and takes it back', (tester) async {
    await open(tester);
    await tester.longPress(tile(1));
    await tester.pumpAndSettle();
    await tester.tap(button('chosen_delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tile(1), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(library.done, ['trash [p1] whole', 'restore [p1] [[p1, p1.1]]']);
    expect(tile(1), findsOneWidget);
    await forget(tester);
  });

  testWidgets('says so when deleting did not work', (tester) async {
    await open(tester);
    await tester.longPress(tile(1));
    await tester.pumpAndSettle();
    library.fails = const PhotosException('Restarting.');
    await tester.tap(button('chosen_delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Not deleted'), findsOneWidget);
    expect(tile(1), findsOneWidget);
    expect(button('chosen_bar'), findsOneWidget, reason: 'to try again');
    await forget(tester);
  });

  testWidgets('deleting in the viewer goes on to the next one', (tester) async {
    await open(tester);
    await tester.tap(tile(0));
    await settle(tester);
    await tester.tap(button('photo_delete'));
    await settle(tester);
    expect(library.done, ['trash [p0] whole']);
    expect(pageOf(1).hitTestable(), findsOneWidget);
    // That one is a stack: it asks which.
    await tester.tap(button('photo_delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only this version'));
    await settle(tester);
    expect(library.done.last, 'trash [p1] only');
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(library.done, hasLength(2));
    await forget(tester);
  });

  testWidgets('the last one deleted closes the viewer', (tester) async {
    library.all = library.all.take(1).toList();
    await open(tester);
    await tester.tap(tile(0));
    await settle(tester);
    await tester.tap(button('photo_delete'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(pages, findsNothing);
    expect(find.text('No pictures yet'), findsOneWidget);
    await forget(tester);
  });

  testWidgets('versions: on top, out of the stack, apart', (tester) async {
    await open(tester);
    await tester.tap(tile(3));
    await settle(tester);
    await tester.tap(button('photo_more'));
    await tester.pumpAndSettle();
    expect(find.text('Put on top'), findsNothing, reason: 'it is');
    await tester.tapAt(const Offset(5, 400));
    await tester.pumpAndSettle();
    for (final (label, did) in [
      ('Put on top', 'top p3.1'),
      ('Take out of the stack', 'unstack p3.1 only'),
      ('Take the stack apart', 'unstack p3 all'),
    ]) {
      await tester.tap(find.byKey(const ValueKey('version_p3.1')));
      await settle(tester);
      await tester.tap(button('photo_more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await settle(tester);
      expect(library.done.last, did);
      await forget(tester);
    }
  });

  testWidgets('sharing on the phone, saving on the PC', (tester) async {
    await open(tester);
    await tester.tap(tile(3));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('version_p3.1')));
    await settle(tester);
    await tester.tap(button('photo_send'));
    await settle(tester);
    expect(outlet.sent, ['share [p3.1.png]'], reason: 'the version on screen');
    expect(library.done, ['download p3.1']);
    await tester.tap(button('photo_more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share as a smaller JPEG'));
    await settle(tester);
    expect(outlet.sent.last, 'share [p3.1.jpg]');
    await tester.tap(button('photo_more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to this phone'));
    await settle(tester);
    expect(outlet.sent.last, 'save [p3.1.png]');
    await forget(tester);
  });

  testWidgets('Automate: what to do and where it goes', (tester) async {
    await open(tester);
    await tester.longPress(tile(1));
    await tester.pumpAndSettle();
    await tester.tap(button('chosen_automate'));
    await tester.pumpAndSettle();
    await tester.tap(button('work_album'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A Scene to Remember').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(library.done, ['work [p1] upscale_reduce "A Scene to Remember" whole']);
    await forget(tester);

    await tester.longPress(tile(1));
    await tester.pumpAndSettle();
    await tester.tap(button('chosen_automate'));
    await tester.pumpAndSettle();
    await tester.tap(button('work_drop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(library.done.last, 'work [p1] upscale_reduce "" whole drop');
    await forget(tester);
  });

  testWidgets('albums: adding, making, renaming, deleting', (tester) async {
    await open(tester);
    await tester.tap(tile(0));
    await settle(tester);
    await tester.tap(button('photo_album'));
    await settle(tester);
    await tester.tap(button('choose_album_a2'));
    await settle(tester);
    await tester.tap(button('photo_album'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'empty');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await settle(tester);
    await tester.tap(button('photo_album'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Lights');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(library.done, ['into a2 [p0]', 'into a2 [p0]', 'album Lights [p0]']);
    await forget(tester);
    await tester.tap(button('photo_back'));
    await settle(tester);

    await go(tester, PhotosSection.albums);
    await tester.longPress(button('open_album_a2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Full');
    await tester.tap(find.text('Rename').last);
    await tester.pumpAndSettle();
    expect(library.done.last, 'rename a2 Full');
    await tester.longPress(button('open_album_a2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete album'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete album').last);
    await tester.pumpAndSettle();
    expect(library.done.last, 'delete album a2');
    await forget(tester);
  });

  testWidgets('the trash, and back out of it', (tester) async {
    await open(tester);
    await tester.tap(tile(2));
    await settle(tester);
    await tester.tap(button('photo_favourite'));
    await settle(tester);
    expect(find.byIcon(Icons.favorite_rounded).hitTestable(), findsWidgets);
    await tester.tap(button('photo_delete'));
    await settle(tester);
    await forget(tester);
    await tester.tap(button('photo_back'));
    await settle(tester);
    await go(tester, PhotosSection.trash);
    await tester.longPress(tile(2));
    await tester.pumpAndSettle();
    await tester.tap(button('chosen_delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot be undone'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(library.done.last, 'trash [p2] whole');
    await tester.tap(button('chosen_restore'));
    await settle(tester);
    expect(library.done.last, 'restore [p2] []');
    expect(find.text('The trash is empty'), findsOneWidget);
    await forget(tester);
  });

  testWidgets('on a PC: Ctrl, Shift and the right button', (tester) async {
    await open(tester, size: const Size(1200, 800));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(tile(0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(tile(4));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.descendant(of: button('chosen_bar'), matching: find.text('5')), findsOneWidget);
    await tester.tap(tile(1), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to Downloads'));
    await settle(tester);
    expect(outlet.sent.single, startsWith('save [p0.png, p1.png'));
    await forget(tester);
  });

  testWidgets('albums, and back', (tester) async {
    await open(tester);
    await go(tester, PhotosSection.albums);
    await tester.tap(find.byKey(const ValueKey('open_album_a1')));
    await settle(tester);
    expect(library.asked, contains('pictures a1'));
    expect(tile(3), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page_back')));
    await settle(tester);
    expect(find.text('Empty'), findsOneWidget);
    expect(find.text('New album'), findsOneWidget);
  });

  testWidgets('says why there is nothing, and tries again', (tester) async {
    library.fails = const PhotosException('Your server did not answer. Try again.');
    await open(tester);
    expect(find.textContaining('did not answer'), findsOneWidget);
    library.fails = null;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(tile(0), findsOneWidget);
  });

  testWidgets('places: a list over the page on a phone', (tester) async {
    await open(tester);
    await tester.tap(button('photos_places'));
    await settle(tester);
    expect(button('section_automation').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(370, 400));
    await settle(tester);
    expect(button('section_automation').hitTestable(), findsNothing);
    expect(button('photo_pages'), findsNothing, reason: 'the picture there was not opened');
    await go(tester, PhotosSection.videos);
    expect(tile(5), findsOneWidget);
    expect(tile(0), findsNothing);
    expect(find.text('1:12'), findsOneWidget);
  });

  testWidgets('places: folded to icons on a PC, and that is kept', (tester) async {
    await open(tester, size: const Size(1200, 800));
    expect(find.text('Automation'), findsOneWidget);
    final before = tester.getTopLeft(tile(0)).dx;
    await tester.tap(button('panel_fold'));
    await settle(tester);
    expect(find.text('Automation'), findsNothing);
    expect(tester.getTopLeft(tile(0)).dx, lessThan(before - 100));
    expect(PhotosPrefs(settings, DeviceKind.desktop).panelOpen, isFalse);
    await go(tester, PhotosSection.favourites);
    expect(find.text('No favourites yet'), findsOneWidget);
    module.section.value = PhotosSection.automation;
    await settle(tester);
    expect(button('job_2'), findsOneWidget, reason: 'as from a notification');
  });

  testWidgets('automation: how far each picture is', (tester) async {
    await open(tester);
    await go(tester, PhotosSection.automation);
    expect(find.text("In Gigapixel's queue"), findsOneWidget);
    expect(find.text('Waiting to upscale'), findsOneWidget);
    expect(find.text('Reading'), findsOneWidget);
    expect(find.textContaining('1 picture waits for Gigapixel'), findsOneWidget);
    await tester.tap(find.text('Finished 1'));
    await settle(tester);
    expect(find.text('Reduced from 88.9 MB to 3.0 MB'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Next page'));
    await tester.tap(find.byTooltip('Next page'));
    await settle(tester);
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.tap(find.text('Failed 1'));
    await settle(tester);
    expect(find.text('Not upscaled'), findsOneWidget);
    await tester.tap(button('retry_6'));
    await settle(tester);
    await tester.tap(button('remove_6'));
    await settle(tester);
    await tester.tap(button('work_pause'));
    await settle(tester);
    expect(automation.done, ['retry 6', 'remove 6', 'change {paused: true}']);
    expect(find.text('Nothing failed'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    await tester.tap(find.text('To do 3'));
    await settle(tester);
    await tester.tap(button('job_3'));
    await settle(tester);
    expect(find.text('Saved the original'), findsOneWidget);
    await tester.tap(find.text('Open picture'));
    await settle(tester);
    expect(pageOf(3), findsOneWidget);
  });

  testWidgets('automation: says so when it cannot be reached', (tester) async {
    automation.fails = const PhotosException('Automation is not running on your server.');
    await open(tester);
    await go(tester, PhotosSection.automation);
    expect(find.text('Automation is not running on your server.'), findsOneWidget);
  });

  testWidgets('automation: its settings, and a rule for an album', (tester) async {
    await open(tester, size: const Size(1200, 1600));
    await go(tester, PhotosSection.automation);
    await tester.tap(button('work_settings'));
    await settle(tester);
    await tester.tap(button('work_stack_original'));
    await settle(tester);
    await tester.tap(button('work_upscale_factor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 times').last);
    await settle(tester);
    expect(automation.done, ['change {stack_original: false}', 'change {upscale_factor: 4}']);
    await tester.tap(button('rule_add'));
    await tester.pumpAndSettle();
    await tester.tap(button('rule_mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reduce size').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add rule').last);
    await settle(tester);
    expect(automation.done.last, 'rule a1 reduce');
    expect(find.text('Reduce size, for everything new'), findsOneWidget);
    await tester.tap(button('rule_r1'));
    await settle(tester);
    expect(find.text('No rules yet'), findsOneWidget);
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text']);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.ensureVisible(button('extension_code'));
    await settle(tester);
    await tester.tap(button('extension_code'));
    await settle(tester);
    expect(copied, ['https://api.example.com#hp_1']);
    await forget(tester);
    await tester.tap(button('page_back'));
    await settle(tester);
    expect(button('job_2'), findsOneWidget);
  });

  testWidgets('adds files, with an album and something to do', (tester) async {
    picked = [File('/tmp/new.png'), File('/tmp/known.png'), File('/tmp/notes.txt')];
    library.refused = {'notes.txt'};
    final hold = library.holds = Completer<void>();
    await open(tester);
    await tester.tap(button('photos_add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From this phone'));
    await tester.pumpAndSettle();
    expect(find.text('Add 3 files'), findsOneWidget);
    await tester.tap(button('work_mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reduce size').last);
    await tester.pumpAndSettle();
    await tester.tap(button('work_album'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A Scene to Remember').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').last);
    await settle(tester);
    expect(find.text('Adding 1 of 3, new.png'), findsOneWidget);
    hold.complete();
    await settle(tester);
    expect(button('upload_bar'), findsNothing);
    expect(library.done, ['upload new.png "reduce" "a1"', 'upload known.png "reduce" "a1"']);
    expect(find.text('1 picture not added'), findsOneWidget);
    expect(
      find.text('This kind of file is not a picture or video. The other 2 are in Photos.'),
      findsOneWidget,
    );
    await forget(tester);
  });

  testWidgets('an upload can be stopped, and a link goes to Automation', (tester) async {
    picked = [File('/tmp/a.png'), File('/tmp/b.png')];
    final hold = library.holds = Completer<void>();
    await open(tester);
    await tester.tap(button('photos_add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From this phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').last);
    await settle(tester);
    await tester.tap(button('upload_stop'));
    hold.complete();
    await settle(tester);
    expect(button('upload_bar'), findsNothing);
    expect(library.done, isEmpty);
    await tester.tap(button('photos_add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From a link'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'https://x.com/a/status/1');
    await tester.tap(find.text('Next'));
    await settle(tester);
    await tester.tap(find.text('Add').last);
    await settle(tester);
    expect(automation.done, ['link https://x.com/a/status/1 "" ""']);
    await forget(tester);
  });

  testWidgets('search', (tester) async {
    await open(tester);
    await tester.tap(button('photos_search'));
    await settle(tester);
    expect(find.text('Find pictures'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'red');
    await settle(tester);
    await settle(tester);
    expect(tile(1), findsOneWidget);
    expect(tile(2), findsNothing);
    await tester.enterText(find.byType(EditableText), 'blue');
    await settle(tester);
    await settle(tester);
    expect(find.text('Nothing found'), findsOneWidget);
    expect(library.asked.where((a) => a.startsWith('search')), ['search red', 'search blue']);
  });

  testWidgets('settings change the grid', (tester) async {
    await open(tester, size: const Size(1200, 1800));
    expect(find.text('Wed, 30 December 2026'), findsOneWidget);
    await go(tester, PhotosSection.settings);
    await tester.tap(button('photos_dates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Month').last);
    await tester.pumpAndSettle();
    await tester.tap(button('photos_order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first').last);
    await tester.pumpAndSettle();
    await go(tester, PhotosSection.all);
    expect(find.text('December 2026'), findsOneWidget);
    expect(tile(59), findsOneWidget);
    expect(tester.getTopLeft(tile(59)).dy, lessThan(tester.getTopLeft(tile(50)).dy));
  });

  testWidgets('settings change the viewer: sides, facts, asking first', (tester) async {
    await open(tester);
    PhotosPrefs(settings, DeviceKind.android)
      ..tapEdges = true
      ..showFacts = true
      ..askDelete = true;
    await tester.tap(tile(2));
    await settle(tester);
    expect(find.textContaining('p2.png, '), findsOneWidget);
    await tester.tapAt(const Offset(370, 420));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    expect(find.textContaining('p3.png, '), findsOneWidget);
    await tester.tapAt(const Offset(20, 420));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    expect(find.textContaining('p2.png, '), findsOneWidget);
    await tester.tap(button('photo_delete'));
    await tester.pumpAndSettle();
    expect(library.done, isEmpty);
    await tester.tap(find.text('Move to Trash').last);
    await settle(tester);
    expect(library.done, ['trash [p2] whole']);
    await forget(tester);
  });

  testWidgets('a video plays when it is opened, and its buttons are one tap away', (tester) async {
    await open(tester);
    PhotosPrefs(settings, DeviceKind.android).videoLoop = VideoLoop.always;
    await tester.tap(tile(4));
    await settle(tester);
    expect(find.textContaining('plays'), findsNothing);
    await tester.fling(pages, const Offset(-300, 0), 1500);
    await settle(tester);
    expect(find.text('plays p5 again and again'), findsOneWidget);
    expect(button('photo_delete').hitTestable(), findsNothing);
    await tester.tap(button('video_stop'));
    await settle(tester);
    expect(find.textContaining('plays'), findsNothing);
    expect(button('photo_delete').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(195, 420));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    await tester.tap(button('video_back'));
    await settle(tester);
    expect(tile(5), findsOneWidget);
  });

  testWidgets('a slideshow goes on by itself, without the videos', (tester) async {
    await open(tester);
    await tester.tap(tile(4));
    await settle(tester);
    await tester.tap(button('photo_more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slideshow'));
    await settle(tester);
    Finder slide(int n) => find.byWidgetPredicate(
          (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('slide_p${n}_'),
        );
    expect(slide(4), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await settle(tester);
    expect(slide(6), findsOneWidget, reason: 'the fifth is a video');
    await tester.tapAt(const Offset(195, 420));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(button('slides_play'));
    await tester.pump(const Duration(seconds: 12));
    expect(slide(6), findsOneWidget, reason: 'paused');
    await tester.tap(button('slides_back'));
    await settle(tester);
    expect(pageOf(4), findsOneWidget);
  });

  for (final golden in [HarrborGoldenSize.phone, HarrborGoldenSize.desktop]) {
    testWidgets('looks: ${golden.name}', (tester) async {
      Future<void> matches(String name) => expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/photos_${name}_${golden.name}.png'),
          );
      await open(tester, size: golden.size);
      await matches('grid');
      await tester.tap(tile(3));
      await settle(tester);
      await matches('viewer');
      await tester.tap(find.byKey(const ValueKey('photo_info')));
      await settle(tester);
      await matches('info');
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('photo_compare')));
      await settle(tester);
      await matches('compare');
      await tester.tap(find.byKey(const ValueKey('compare_back')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('photo_back')));
      await settle(tester);
      await go(tester, PhotosSection.albums);
      await matches('albums');
      await go(tester, PhotosSection.all);
      await tester.longPress(tile(0));
      await tester.pumpAndSettle();
      await tester.tap(tile(1));
      await tester.pumpAndSettle();
      await matches('chosen');
      await tester.tap(button('chosen_done'));
      await tester.pumpAndSettle();
      if (golden == HarrborGoldenSize.phone) {
        await tester.tap(button('photos_places'));
        await settle(tester);
        await matches('places');
        await tester.tap(button('panel_fold'));
        await settle(tester);
      }
      await go(tester, PhotosSection.automation);
      await matches('automation');
      await tester.tap(button('work_settings'));
      await settle(tester);
      await matches('automation_settings');
      await tester.tap(button('page_back'));
      await settle(tester);
      await go(tester, PhotosSection.settings);
      await matches('settings');
    });
  }
}
