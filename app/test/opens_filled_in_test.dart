import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/settings/server_meters.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_app/services/server_logo.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';

/// Nothing in Harrbor starts empty and fills in when it was seen before.
void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('harrbor_logos'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<List<int>> png() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 64, 64),
      Paint()..color = const Color(0xFF3366CC),
    );
    final image = await recorder.endRecording().toImage(64, 64);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  test('a logo is fetched once and then stays on this device', () async {
    var asked = 0;
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      server.listen((r) {
        asked++;
        expect(r.headers.value('authorization'), 'Bearer x');
        r.response
          ..add([1, 2, 3])
          ..close();
      });
      ServerLogo logo() => ServerLogo(
            'notes:shop',
            address: Uri.parse('http://127.0.0.1:$port/logo'),
            headers: const {'authorization': 'Bearer x'},
            folder: folder,
          );
      expect(logo().isKept, isFalse);
      expect(await logo().bytes(), [1, 2, 3]);
      await server.close(force: true);
      expect(logo().isKept, isTrue);
      expect(await logo().bytes(), [1, 2, 3], reason: 'also without the server');
      expect(asked, 1);
      expect(logo(), logo());
      expect(
        ServerLogo('../../x', address: Uri(), folder: folder).file!.parent.path,
        folder.path,
      );
    }, _Real());
  });

  testWidgets('the dial opens with the logos in it', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeServerApps();
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.desktop,
      connection: server.connection,
      persistence: JsonFileSettingsPersistence('${folder.path}/settings.json'),
    );
    addTearDown(runtime.dispose);
    await tester.runAsync(() async {
      await runtime.serverApps.refresh();
      final file = runtime.serverLogo(runtime.serverApps.apps.first).file!;
      expect(file.parent.path, '${folder.path}${Platform.pathSeparator}logos');
      file.parent.createSync();
      file.writeAsBytesSync(await png());
      await runtime.prepareLogos(keptOnly: true);
    });
    await tester.pumpWidget(HarrborApp(runtime: runtime, showBootOverlay: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final notes = find.byKey(ValueKey('half_dial_server:${runtime.serverApps.apps.first.urn}'));
    expect(
      find.descendant(
        of: notes,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is HarrborLogoPainter,
        ),
      ),
      findsOneWidget,
      reason: 'in the very first picture',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('server figures are there when Settings opens again', (tester) async {
    final connection = HarrborConnectionController(
      initialConfig: const HarrborServerConfig(baseUrl: 'https://x.invalid', apiToken: 'x'),
      initialHealth: const HarrborApiHealth(
        ok: true, version: '1', kvmRequired: false, immichRequired: false, dbOk: true),
    );
    addTearDown(connection.dispose);
    connection.lastKnown
      ..keep<Map<String, dynamic>>('telemetry', {
        'disk_used_gb': 77, 'disk_total_gb': 145,
        'memory_used_gb': 3, 'memory_total_gb': 11, 'cpu_percent': 7,
      })
      ..keep<Map<String, dynamic>>('drive_quota', {'used_tb': 1.5, 'total_tb': 5});
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: Scaffold(body: ServerMeters(connection: connection)),
    ));
    expect(find.text('Loading'), findsNothing);
    expect(find.text('7%'), findsOneWidget);
    expect(find.textContaining('1.50 TB'), findsOneWidget);
    connection.disconnect();
    await tester.pump();
    expect(find.text('7%'), findsNothing, reason: 'signed out: nothing is kept');
    await tester.pumpWidget(const SizedBox());
  });
}

/// Real connections; tests normally have none.
class _Real extends HttpOverrides {}
