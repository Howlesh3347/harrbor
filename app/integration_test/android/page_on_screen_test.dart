import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/features/web/web_app_view.dart';
import 'package:harrbor_app/features/web/web_page.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a page on a phone for a while. `tests/android_page.sh` looks at the
/// screen meanwhile: the page is drawn by Android, where Flutter cannot see it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a page in a full window, then in a small one', (tester) async {
    final page = makeWebPage(Uri.parse(
      'data:text/html,<body style="margin:0;background:%23ff00ff"></body>',
    ));
    for (final full in [true, false]) {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
        home: Scaffold(
          backgroundColor: const Color(0xFF00FF00),
          body: HarrborWindow(
            size: HarrborWindowSize.large,
            full: full,
            onToggleFull: () {},
            onClose: () {},
            child: WebAppView(name: 'Page', page: page),
          ),
        ),
      ));
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(page.problem, isNull);
      expect(page.loading, isFalse);
      debugPrint('shown full=$full');
    }
    await tester.pumpWidget(const SizedBox());
    page.dispose();
  });
}
