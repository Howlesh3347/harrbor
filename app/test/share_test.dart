import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/share/share_screen.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';
import 'support/fake_share_inbox.dart';

void main() {
  late FakeServerApps server;
  late FakeShareInbox inbox;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.android,
      connection: server.connection,
    );
    addTearDown(runtime.dispose);
    await tester.pumpWidget(
      HarrborApp(runtime: runtime, showBootOverlay: false, shared: inbox),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    server = FakeServerApps();
    inbox = FakeShareInbox();
  });

  testWidgets('pictures go to Immich, into the album you choose', (tester) async {
    inbox.waiting = [sharedFile('a.jpg'), sharedFile('b.png', type: 'image/png')];
    await open(tester);
    expect(find.text('2 pictures'), findsOneWidget);
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trips').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share_keep')));
    await tester.pumpAndSettle();
    expect(server.pictures, ['a.jpg keep a1', 'b.png keep a1']);
    expect(find.byType(ShareScreen), findsNothing);
    expect(find.text('2 pictures sent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a failed one is tried again, without sending others twice', (tester) async {
    await open(tester);
    expect(find.byType(ShareScreen), findsNothing);
    server.shareFails = true;
    inbox.share([sharedFile('a.jpg')]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share_enlarge')));
    await tester.pumpAndSettle();
    expect(find.textContaining('was not sent'), findsOneWidget);
    // More arrives meanwhile and waits for its turn.
    inbox.share([sharedFile('later.jpg')]);
    server.shareFails = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(server.pictures, ['a.jpg enlarge ']);
    expect(find.text('1 picture'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('says why Foto Scale cannot take it; other files only go to Files',
      (tester) async {
    server.shareTargets = {'ready': false, 'problem': 'Add an Immich key first.', 'albums': []};
    inbox.waiting = [sharedFile('a.jpg')];
    await open(tester);
    expect(find.text('Add an Immich key first.'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('share_keep')));
    await tester.pumpAndSettle();
    expect(server.pictures, isEmpty);
    expect(find.byKey(const ValueKey('share_files')), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    inbox.share([sharedFile('report.pdf', type: 'application/pdf')]);
    await tester.pumpAndSettle();
    expect(find.text('1 file'), findsOneWidget);
    expect(find.byKey(const ValueKey('share_keep')), findsNothing);
    expect(find.byKey(const ValueKey('share_files')), findsOneWidget);
  });
}
