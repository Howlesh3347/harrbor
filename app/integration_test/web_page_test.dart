import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/features/web/web_app_view.dart';
import 'package:harrbor_app/features/web/web_page.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Runs on Windows with the real web engine.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> show(WidgetTester tester, WebPage page) async {
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
      home: Scaffold(body: WebAppView(name: 'Page', page: page)),
    ));
    final end = DateTime.now().add(const Duration(seconds: 40));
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
      expect(find.byType(Texture), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      page.dispose();
    }
  });

  testWidgets('says so when an address does not exist', (tester) async {
    final page = makeWebPage(Uri.parse('https://nothing-here.invalid'));
    await show(tester, page);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Try again'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    page.dispose();
  });
}
