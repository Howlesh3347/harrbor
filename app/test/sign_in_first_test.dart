import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/auth/sign_in_screen.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_app/services/session_store.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// A sign-in kept in memory.
class MemorySession extends SessionPersistence {
  MemorySession([this.saved]) : super(overridePath: 'unused');

  HarrborServerConfig? saved;

  @override
  Future<HarrborServerConfig?> load() async => saved;
  @override
  Future<void> save(HarrborServerConfig config) async => saved = config;
  @override
  Future<void> clear() async => saved = null;
}

const _session =
    HarrborServerConfig(baseUrl: 'https://api.example.com', apiToken: 'abc');

void main() {
  Future<HarrborRuntime> open(WidgetTester tester, MemorySession session) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.desktop,
      sessionPersistence: session,
    );
    addTearDown(runtime.dispose);
    if (session.saved != null) runtime.connection.updateConfig(session.saved!);
    await tester.pumpWidget(
      HarrborApp(runtime: runtime, showBootOverlay: false),
    );
    await tester.pumpAndSettle();
    return runtime;
  }

  final hub = find.byKey(const ValueKey('hub'));
  final signIn = find.byKey(const ValueKey('sign_in'));

  testWidgets('without a sign-in there is nothing but the sign-in screen',
      (tester) async {
    await open(tester, MemorySession());
    expect(signIn, findsOneWidget);
    expect(hub, findsNothing);
    expect(find.text('Continue offline'), findsNothing);

    // The keys that open and close things do not lead past it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('window_settings')), findsNothing);
    expect(signIn, findsOneWidget);
  });

  testWidgets('a saved sign-in opens Harrbor, also when the server is away',
      (tester) async {
    final runtime = await open(tester, MemorySession(_session));
    expect(runtime.connection.isConnected, isFalse);
    expect(hub, findsOneWidget);
    expect(signIn, findsNothing);
  });

  testWidgets('signing out closes what is open and asks to sign in',
      (tester) async {
    final session = MemorySession(_session);
    final runtime = await open(tester, session);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('window_settings')), findsOneWidget);

    await runtime.forgetSession();
    await tester.pumpAndSettle();
    expect(session.saved, isNull);
    expect(signIn, findsOneWidget);
    expect(find.byKey(const ValueKey('window_settings')), findsNothing);

    runtime.connection.updateConfig(_session);
    await tester.pumpAndSettle();
    expect(hub, findsOneWidget);
    expect(find.byKey(const ValueKey('window_settings')), findsNothing);
  });

  testWidgets('a recovery code signs in without the authenticator app',
      (tester) async {
    HttpOverrides.global = null;
    final asked = <Map<String, Object?>>[];
    Future<void> respond(HttpRequest request) async {
      final body = await utf8.decoder.bind(request).join();
      Object answer = {'ok': true, 'db_ok': true};
      switch (request.uri.path) {
        case '/api/v1/auth/status':
          answer = {'password_set': true};
        case '/api/v1/auth/login':
          final right = body.contains('secret password');
          request.response.statusCode = right ? 200 : 401;
          answer = right
              ? {'requires_2fa': true, 'challenge_id': 'ch_1'}
              : {'detail': 'Incorrect password.'};
        case '/api/v1/auth/verify-2fa':
          final sent = jsonDecode(body) as Map<String, Object?>;
          asked.add(sent);
          final right = sent['code'] == 'abcd2345';
          request.response.statusCode = right ? 200 : 401;
          answer = right
              ? {'token': 'new', 'used_recovery_code': true}
              : {'detail': 'Invalid 6-digit or recovery code.'};
      }
      request.response.write(jsonEncode(answer));
      await request.response.close();
    }

    // Listens in real time; in the time of the test it would never answer.
    final server = (await tester.runAsync(() async {
      final it = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      it.listen(respond);
      return it;
    }))!;
    final session = MemorySession();
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.android,
      sessionPersistence: session,
    );
    runtime.connection.updateConfig(
      HarrborServerConfig(baseUrl: 'http://127.0.0.1:${server.port}'),
    );
    var signedIn = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    /// The server is a real one, so each step takes real time.
    Future<void> step(Future<void> Function() what) async {
      await tester.runAsync(() async {
        await what();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pump(const Duration(milliseconds: 400));
    }

    Finder key(String name) => find.byKey(ValueKey(name));
    await step(() => tester.pumpWidget(MaterialApp(
          theme: HarrborTheme.dark(),
          home: Scaffold(
            body: SignInScreen(
              runtime: runtime,
              brandMarkId: 'umbrella',
              wallpaperId: 'midnight_anchor',
              onSignedIn: () => signedIn++,
            ),
          ),
        )));
    await tester.enterText(key('signin_password_field'), 'something else');
    await step(() => tester.tap(key('signin_submit_btn')));
    expect(find.text('Incorrect password.'), findsOneWidget);
    await tester.enterText(key('signin_password_field'), 'secret password');
    await step(() => tester.tap(key('signin_submit_btn')));
    expect(find.text('Authenticate'), findsOneWidget);
    await step(() => tester.tap(key('signin_use_recovery')));
    expect(key('otp_box_0'), findsNothing);

    await tester.enterText(key('signin_recovery_field'), 'abcd');
    await step(() => tester.tap(key('signin_submit_btn')));
    expect(find.text('A recovery code has 8 letters and digits.'), findsOneWidget);
    expect(asked, isEmpty);

    await tester.enterText(key('signin_recovery_field'), 'zzzz-zzzz');
    await step(() => tester.tap(key('signin_submit_btn')));
    expect(find.text('Invalid 6-digit or recovery code.'), findsOneWidget);
    expect(key('signin_recovery_field'), findsOneWidget);

    await tester.enterText(key('signin_recovery_field'), ' abcd - 2345 ');
    await step(() => tester.tap(key('signin_submit_btn')));
    expect(asked.last, {'challenge_id': 'ch_1', 'code': 'abcd2345'});
    expect(signedIn, 1);
    expect(session.saved!.apiToken, 'new');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      runtime.dispose();
      await server.close(force: true);
    });
  });

  group('with a server', () {
    late HttpServer server;
    var status = 200;

    setUp(() async {
      // Widget tests above answer every request themselves; this one is real.
      HttpOverrides.global = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        final settings = request.uri.path == '/api/v1/settings';
        request.response.statusCode = settings ? status : 200;
        request.response.write(jsonEncode(
          settings ? <String, Object?>{} : {'ok': true, 'db_ok': true},
        ));
        request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    Future<HarrborRuntime> connect(MemorySession session) async {
      final runtime = bootstrapHarrbor(
        deviceKind: DeviceKind.desktop,
        sessionPersistence: session,
      );
      addTearDown(runtime.dispose);
      runtime.connection.updateConfig(session.saved!);
      await runtime.connect();
      return runtime;
    }

    MemorySession saved() => MemorySession(HarrborServerConfig(
          baseUrl: 'http://127.0.0.1:${server.port}',
          apiToken: 'abc',
        ));

    test('a session ended on another device signs this one out', () async {
      status = 401;
      final session = saved();
      final runtime = await connect(session);
      expect(runtime.needsSignIn, isTrue);
      expect(session.saved, isNull);
    });

    test('a server with a problem does not sign anyone out', () async {
      status = 500;
      final session = saved();
      final runtime = await connect(session);
      expect(runtime.needsSignIn, isFalse);
      expect(session.saved, isNotNull);
    });
  });

  test('the sign-in survives being saved again and an interrupted save',
      () async {
    final dir = await Directory.systemTemp.createTemp('harrbor_session');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}${Platform.pathSeparator}session.json';
    final store = SessionPersistence(overridePath: path);
    await store.save(_session);
    await store.save(_session);
    expect((await store.load())!.apiToken, 'abc');
    // What a version before 0.14.1 left when it was closed half-way.
    await File(path).rename('$path.tmp');
    final next = SessionPersistence(overridePath: path);
    expect((await next.load())!.apiToken, 'abc');
    await next.clear();
    expect(await next.load(), isNull);
    expect(dir.listSync(), isEmpty);
  });
}
