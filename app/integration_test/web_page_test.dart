import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/features/web/web_app_view.dart';
import 'package:harrbor_app/features/web/web_page.dart';
import 'package:harrbor_app/services/page_holes.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_win_floating/webview_win_floating.dart';

/// Runs on Windows with the real web engine.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> show(WidgetTester tester, WebPage page) async {
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
      home: Scaffold(body: WebAppView(name: 'Page', page: page)),
    ));
    // The very first page on a PC sets up the web engine.
    final end = DateTime.now().add(const Duration(seconds: 90));
    while (page.loading && page.problem == null && DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('a page opens, closes, and another one opens after it', (tester) async {
    for (final address in ['https://example.com', 'https://www.example.org']) {
      final page = makeWebPage(Uri.parse(address));
      await show(tester, page);
      expect(page.problem, isNull);
      expect(page.loading, isFalse);
      expect(find.byType(Texture), findsNothing, reason: 'nothing is copied');
      await tester.pumpWidget(const SizedBox());
      page.dispose();
    }
  });

  testWidgets('the first visit takes the signed-in link', (tester) async {
    final outside = <String>[];
    final before = WebPage.openOutside;
    WebPage.openOutside = (address) async {
      outside.add(address);
      return true;
    };
    addTearDown(() => WebPage.openOutside = before);
    final page = makeWebPage(
      // The same site as the link, as the sign-in and the apps are.
      Uri.parse('https://nothing-here.example.com'),
      start: Future.delayed(
        const Duration(milliseconds: 700),
        () => Uri.parse('https://example.com'),
      ),
    );
    await show(tester, page);
    expect(page.problem, isNull, reason: 'the link was opened, not the app');
    expect(outside, isEmpty);
    expect(page.loading, isFalse);
    await tester.pumpWidget(const SizedBox());
    page.dispose();
  });

  testWidgets('opening an app right after closing another always works',
      (tester) async {
    for (var i = 0; i < 25; i++) {
      final page = makeWebPage(Uri.parse('data:text/html,<p>$i</p>'));
      final watch = Stopwatch()..start();
      await show(tester, page);
      debugPrint('page $i: ${watch.elapsedMilliseconds} ms');
      expect(page.problem, isNull);
      expect(page.loading, isFalse);
      await tester.pumpWidget(const SizedBox());
      page.dispose();
      // From at once to long enough for the web engine to be closing.
      await tester.pump(Duration(milliseconds: (i % 8) * 60));
    }
  });

  testWidgets('links inside an app load, links to other sites open outside',
      (tester) async {
    final outside = <String>[];
    final before = WebPage.openOutside;
    WebPage.openOutside = (address) async {
      outside.add(address);
      return true;
    };
    addTearDown(() => WebPage.openOutside = before);
    Future<void> wait(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(seconds: 1));
    }

    // A page that follows a link by itself, ten times over.
    for (var i = 0; i < 10; i++) {
      final page = makeWebPage(Uri.parse(
        'data:text/html,<script>setTimeout(()=>{location.href="https://example.com/$i"},300)</script>',
      ));
      await show(tester, page);
      await wait(() => outside.length > i);
      expect(outside, hasLength(i + 1));
      expect(outside.last, 'https://example.com/$i');
      expect(page.problem, isNull);
      expect(page.loading, isFalse);
      await tester.pumpWidget(const SizedBox());
      page.dispose();
    }
  });

  /// Colours on the screen itself, as Windows shows it.
  Future<List<String>> pixels(List<Offset> points) async {
    final at = points.map((p) => '${p.dx.round()},${p.dy.round()}').join(';');
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      '''
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
\$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
\$m = New-Object System.Drawing.Bitmap \$b.Width, \$b.Height
[System.Drawing.Graphics]::FromImage(\$m).CopyFromScreen(0, 0, 0, 0, \$m.Size)
'$at'.Split(';') | % { \$p = \$_.Split(','); '{0:X6}' -f (\$m.GetPixel([int]\$p[0], [int]\$p[1]).ToArgb() -band 0xFFFFFF) }
''',
    ]);
    return '${result.stdout}'.trim().split(RegExp(r'\s+'));
  }

  testWidgets('Windows draws the page exactly where Harrbor leaves room for it',
      (tester) async {
    final page = makeWebPage(Uri.parse(
      'data:text/html,<body style="margin:0;background:%23ff00ff"></body>',
    ));
    Future<void> showIn({required bool full}) async {
      await tester.pumpWidget(MaterialApp(
        theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
        home: Scaffold(
          body: HarrborWindow(
            size: HarrborWindowSize.large,
            full: full,
            onToggleFull: () {},
            onClose: () {},
            child: WebAppView(name: 'Page', page: page),
          ),
        ),
      ));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final full in [false, true]) {
      await showIn(full: full);
      expect(page.problem, isNull);
      final area = tester.getRect(find.byType(WinWebViewWidget));
      final scale = tester.view.devicePixelRatio;
      final seen = await pixels([
        for (final p in [
          area.center,
          area.topLeft + const Offset(6, 6),
          area.bottomRight - const Offset(6, 6),
          if (!full) area.topCenter - const Offset(0, 12),
        ])
          p * scale,
      ]);
      debugPrint('full: $full, area: $area, seen: $seen');
      expect(seen.take(3), everyElement('FF00FF'));
      if (!full) expect(seen.last, isNot('FF00FF'));
    }
    await tester.pumpWidget(const SizedBox());
    page.dispose();
  });

  testWidgets('Harrbor shows through a hole in the page',
      (tester) async {
    final page = makeWebPage(Uri.parse(
      'data:text/html,<body style="margin:0;background:%23ff00ff"></body>',
    ));
    addTearDown(() => PageHoles.set('test', null));
    const hole = Rect.fromLTWH(300, 200, 120, 200);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Stack(
        children: [
          Positioned.fill(
            child: ListenableBuilder(
              listenable: page,
              builder: (context, _) => page.build(context),
            ),
          ),
          Positioned.fromRect(
            rect: hole,
            child: const ColoredBox(color: Color(0xFF00FF00)),
          ),
        ],
      ),
    ));
    Future<void> wait() async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (var i = 0; i < 400 && page.loading; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await wait();
    final scale = tester.view.devicePixelRatio;
    final spots = [
      hole.center * scale,
      (hole.topLeft + const Offset(2, 2)) * scale,
      (hole.centerLeft - const Offset(6, 0)) * scale,
      (hole.centerRight + const Offset(6, 0)) * scale,
    ];
    expect(await pixels(spots), everyElement('FF00FF'));
    PageHoles.set('test', RRect.fromRectAndRadius(hole, const Radius.circular(20)));
    await wait();
    var seen = await pixels(spots);
    debugPrint('hole open: $seen');
    expect(seen, ['00FF00', 'FF00FF', 'FF00FF', 'FF00FF']);
    PageHoles.set('test', null);
    await wait();
    seen = await pixels(spots);
    debugPrint('hole closed: $seen');
    expect(seen, everyElement('FF00FF'));
    await tester.pumpWidget(const SizedBox());
    page.dispose();
  });

  testWidgets('says so when an address does not exist', (tester) async {
    // Windows does not give the same reason every time.
    for (var n = 0; n < 8; n++) {
      final page = makeWebPage(Uri.parse('https://nothing-here.invalid'));
      await show(tester, page);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Try again'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
      page.dispose();
    }
  });
}
