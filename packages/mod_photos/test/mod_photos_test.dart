import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:harrbor_design/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_photos/mod_photos.dart';

import 'fake_library.dart';

void main() {
  late FakeLibrary library;
  late SettingsStore settings;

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
    await loadHarrborTestFonts();
    await tester.runAsync(library.draw);
    final device = size.width < 900 ? DeviceKind.android : DeviceKind.desktop;
    final module = PhotosModule(library: library);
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
        home: Scaffold(
          backgroundColor: HarrborThemeTokens.darkDefaults.canvas,
          body: Builder(builder: (context) => module.buildHome(context, host)),
        ),
      ),
    );
    await settle(tester);
  }

  setUp(() {
    PaintingBinding.instance.imageCache.clear();
    library = FakeLibrary();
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

    await tester.tap(find.text('Side by side'));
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

  testWidgets('albums, and back', (tester) async {
    await open(tester);
    await tester.tap(find.text('Albums'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('open_album_a1')));
    await settle(tester);
    expect(library.asked, contains('pictures a1'));
    expect(tile(3), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page_back')));
    await settle(tester);
    expect(find.text('Empty'), findsOneWidget);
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

  test('keeps the list and the pictures on the device', () async {
    final folder = await Directory.systemTemp.createTemp('photos-test');
    addTearDown(() => folder.delete(recursive: true));
    final seen = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var down = false;
    server.listen((request) async {
      seen.add('${request.uri}');
      expect(request.headers.value('authorization'), 'Bearer t');
      if (down) {
        request.response.statusCode = 503;
        request.response.write(jsonEncode({'detail': 'Restarting.'}));
      } else if (request.uri.path.endsWith('/tile')) {
        request.response.add([1, 2, 3]);
      } else if (request.headers.value('if-none-match') == '"1"') {
        request.response.statusCode = 304;
      } else {
        request.response.headers.set('etag', '"1"');
        request.response.write(jsonEncode({
          'pictures': [
            ['a', 0.75, 1798678800, 0, 2, false, 'v1'],
          ],
        }));
      }
      await request.response.close();
    });
    await HttpOverrides.runZoned(() async {
      final connection = HarrborConnectionController(
        initialConfig: HarrborServerConfig(baseUrl: 'http://127.0.0.1:${server.port}', apiToken: 't'),
      );
      ServerPhotoLibrary make() => ServerPhotoLibrary(connection, folder: folder);
      expect(await make().keptPictures(), isNull);
      expect((await make().pictures()).single.stack, 2);
      expect((await make().pictures()).single.id, 'a', reason: 'unchanged, so the kept one');
      expect(await make().image('a', 'v1', PictureSize.tile), [1, 2, 3]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      down = true;
      expect(await make().image('a', 'v1', PictureSize.tile), [1, 2, 3]);
      expect(seen.where((s) => s.contains('/tile')), hasLength(1));
      expect((await make().keptPictures())!.single.when, DateTime.utc(2026, 12, 31, 1));
      await expectLater(
        make().pictures(),
        throwsA(isA<PhotosException>().having((e) => e.message, 'message', 'Restarting.')),
      );
    }, createHttpClient: (context) => HttpClient(context: context));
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
      await tester.tap(find.text('Albums'));
      await settle(tester);
      await matches('albums');
    });
  }
}
