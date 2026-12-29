import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/share/share_app.dart';
import 'package:harrbor_app/features/share/share_screen.dart';
import 'package:harrbor_app/services/session_store.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';
import 'support/fake_share_inbox.dart';

void main() {
  late FakeServerApps server;

  setUp(() => server = FakeServerApps());

  Future<FakeShareInbox> open(
    WidgetTester tester,
    FakeShareInbox inbox, {
    SessionPersistence? session,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.android,
      sessionPersistence: session,
    );
    addTearDown(runtime.dispose);
    await tester.pumpWidget(ShareApp(
      runtime: runtime,
      inbox: inbox,
      client: server.connection.client,
    ));
    await tester.pumpAndSettle();
    return inbox;
  }

  testWidgets('pictures go to Immich, into the album you choose', (tester) async {
    final inbox = await open(
      tester,
      FakeShareInbox([sharedFile('a.jpg'), sharedFile('b.png', type: 'image/png')]),
    );
    expect(find.text('2 pictures'), findsOneWidget);
    // The app you share from stays in view above the sheet.
    expect(tester.getTopLeft(find.text('Share')).dy, greaterThan(200));
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trips').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share_save')));
    await tester.pumpAndSettle();
    expect(server.pictures, ['a.jpg save a1', 'b.png save a1']);
    expect(inbox.closed, ['2 pictures sent to Immich']);
    expect(inbox.uses, ['save']);
    expect(inbox.jobs, [1, 2], reason: 'followed by their notifications');
    expect(inbox.answer, server.shareTargets, reason: 'kept for next time');
  });

  testWidgets('the album used last time is chosen again', (tester) async {
    Future<FakeShareInbox> next(FakeShareInbox last, {String? chosen}) async {
      await tester.pumpWidget(const SizedBox());
      return open(
        tester,
        FakeShareInbox([sharedFile('a.jpg')], chosen: chosen, lastAlbum: last.lastAlbum),
      );
    }

    Future<void> save() async {
      await tester.tap(find.byKey(const ValueKey('share_save')));
      await tester.pumpAndSettle();
    }

    var inbox = await open(tester, FakeShareInbox([sharedFile('a.jpg')]));
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trips').last);
    await tester.pumpAndSettle();
    await save();
    inbox = await next(inbox);
    expect(find.text('Trips'), findsOneWidget);
    await save();
    // Also from the top row of the share menu, where no album is asked.
    inbox = await next(inbox, chosen: 'save');
    expect(server.pictures, List.filled(3, 'a.jpg save a1'));

    // None is remembered too.
    inbox = await next(inbox);
    await tester.tap(find.text('Trips'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None').last);
    await tester.pumpAndSettle();
    await save();
    expect((server.pictures.last, inbox.lastAlbum), ('a.jpg save ', ''));

    // An album that was deleted in Immich is not used.
    inbox = await next(FakeShareInbox(const [], lastAlbum: 'gone'));
    expect(find.text('None'), findsOneWidget);
    await save();
    expect(server.pictures.last, 'a.jpg save ');
  });

  testWidgets('offers what the server offers, with nothing chosen before it answers',
      (tester) async {
    await open(tester, FakeShareInbox([sharedFile('a.jpg')]));
    for (final way in ['Save', 'Upscale', 'Upscale and reduce size']) {
      expect(find.text(way), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('share_upscale_reduce')));
    await tester.pumpAndSettle();
    expect(server.pictures, ['a.jpg upscale_reduce ']);
  });

  testWidgets('a choice made in the share menu itself starts at once', (tester) async {
    final inbox = await open(tester, FakeShareInbox([sharedFile('a.jpg')], chosen: 'save'));
    expect(server.pictures, ['a.jpg save ']);
    expect(inbox.closed, ['1 picture sent to Immich']);
  });

  testWidgets('a failed one is tried again, without sending others twice', (tester) async {
    server.shareFails = true;
    final inbox = await open(tester, FakeShareInbox([sharedFile('a.jpg')]));
    await tester.tap(find.byKey(const ValueKey('share_upscale')));
    await tester.pumpAndSettle();
    expect(find.textContaining('was not sent'), findsOneWidget);
    expect(inbox.closed, isEmpty);
    server.shareFails = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(server.pictures, ['a.jpg upscale ']);
    expect(inbox.closed, ['1 picture sent to Foto Scale']);
  });

  testWidgets('says why Immich cannot be chosen; other files only go to Files',
      (tester) async {
    server.shareTargets = {'ready': false, 'problem': 'Add an Immich key first.', 'albums': []};
    await open(tester, FakeShareInbox([sharedFile('a.jpg')]));
    expect(find.text('Add an Immich key first.'), findsOneWidget);
    expect(find.byKey(const ValueKey('share_save')), findsNothing);
    expect(find.byKey(const ValueKey('share_files')), findsOneWidget);
  });

  testWidgets('a file that is no picture only goes to Files', (tester) async {
    final inbox = await open(
      tester,
      FakeShareInbox([sharedFile('report.pdf', type: 'application/pdf')]),
    );
    expect(find.text('1 file'), findsOneWidget);
    expect(find.text('Immich'), findsNothing);
    expect(find.byKey(const ValueKey('share_files')), findsOneWidget);
    // Beside the sheet is the other app: tapping there goes back to it.
    await tester.tapAt(const Offset(100, 60));
    expect(inbox.closed, [null]);
  });

  testWidgets('a link closes it again; signed out, it asks to sign in first', (tester) async {
    final link = await open(tester, FakeShareInbox(const []));
    expect(link.closed.single, contains('not links'));
    expect(find.byType(HarrborWindow), findsNothing);

    await tester.pumpWidget(const SizedBox());
    final signedOut = await open(
      tester,
      FakeShareInbox([sharedFile('a.jpg')]),
      session: SessionPersistence(overridePath: 'no_such_folder/session.json'),
    );
    expect(find.byType(ShareScreen), findsNothing);
    await tester.tap(find.text('Open Harrbor'));
    await tester.pumpAndSettle();
    expect((signedOut.opened, signedOut.closed.length), (1, 1));
  });
}
