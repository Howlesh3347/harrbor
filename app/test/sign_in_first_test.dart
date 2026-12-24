import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_app/services/session_store.dart';
import 'package:harrbor_core/harrbor_core.dart';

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
          settings ? <String, Object?>{} : {'status': 'ok', 'db_ok': true},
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
