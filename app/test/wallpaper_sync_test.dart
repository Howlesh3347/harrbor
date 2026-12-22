// Kept apart from widget tests: those replace the network with a stub, and
// this one talks to a small server of its own.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/services/wallpaper_manager.dart';
import 'package:harrbor_core/harrbor_core.dart';

/// 1x1 PNG.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  test('one steady picture while a slow first sync runs', () async {
    final dir = await Directory.systemTemp.createTemp('hb-wall');
    addTearDown(() => dir.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final served = <String>[];
    server.listen((request) async {
      final path = request.uri.path;
      if (path == '/api/v1/look/wallpapers') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'wallpapers': [
            for (var i = 0; i < 6; i++)
              {
                'id': 'yours/$i.png',
                'group': 'yours',
                'name': 'Picture $i',
                'url': '/img/$i.png',
                'accent_hex': '#007780',
              },
            {'id': 'umbrel/1.jpg', 'group': 'umbrel', 'name': 'U', 'url': '/img/u.png'},
          ],
        }));
      } else {
        served.add(path);
        await Future<void>.delayed(const Duration(milliseconds: 25));
        request.response.add(_pixel);
      }
      await request.response.close();
    });

    // 0.9.0 kept "yours" and "umbrel" apart. That choice becomes a collection.
    final settings = SettingsStore()
      ..setShared<String>(HarrborSettingKeys.oldWallpaperGroup, 'yours');
    final connection = HarrborConnectionController();
    // Turn 4 of a 30 minute rotation: picture 4 of 6.
    final now = DateTime.fromMillisecondsSinceEpoch(30 * 60000 * 604, isUtc: true);
    final manager = WallpaperManager(
      settings: settings,
      connection: connection,
      deviceKind: DeviceKind.android,
      cacheDir: dir.path,
      clock: () => now,
    );
    final seen = <String>[];
    manager.addListener(() {
      final id = manager.activeItem?.id;
      if (id != null && (seen.isEmpty || seen.last != id)) seen.add(id);
    });
    await manager.initFromCache();
    connection.updateConfig(
      HarrborServerConfig(
        baseUrl: 'http://${server.address.host}:${server.port}',
        apiToken: 't',
      ),
      health: const HarrborApiHealth(
        ok: true,
        version: '0.9.0',
        kvmRequired: false,
        immichRequired: false,
        dbOk: true,
      ),
    );
    for (var i = 0; i < 200 && (manager.isSyncing || served.length < 6); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(served.length, 6, reason: 'only the collection in use is downloaded');
    expect(manager.items.length, 7, reason: 'the gallery lists every picture');
    expect(manager.activeCollection!.items.length, 6);
    expect(settings.exportSnapshot().toString(), isNot(contains('wallpaper_group')));
    expect(served.first, '/img/4.png', reason: 'the wanted picture comes first');
    expect(seen, ['yours/4.png'], reason: 'the picture never swaps during a sync');

    // Next holds until the next turn; choosing one stops rotation.
    manager.nextWallpaper();
    expect(manager.activeItem!.id, 'yours/5.png');
    manager.selectWallpaper('yours/2.png');
    expect(manager.activeItem!.id, 'yours/2.png');
    expect(manager.rotationMinutes, 0);

    // A collection of your own, with any mix of pictures.
    manager.setRotation(30);
    manager.createCollection('Night cats');
    expect(manager.activeCollection!.items, isEmpty);
    expect(manager.inRotation.length, 7, reason: 'nothing ticked yet');
    final umbrel = manager.items.firstWhere((i) => i.id == 'umbrel/1.jpg');
    manager.setInCollection(umbrel, true);
    manager.setInCollection(manager.items.first, true);
    expect(manager.inRotation.map((i) => i.id), ['yours/0.png', 'umbrel/1.jpg']);
    manager.setInCollection(umbrel, false);
    expect(manager.inRotation.map((i) => i.id), ['yours/0.png']);
    manager.renameCollection(manager.activeCollection!, 'Day cats');
    expect(manager.collections.map((c) => c.name), ['My collection', 'Day cats']);
    manager.deleteCollection(manager.activeCollection!);
    expect(manager.activeCollection, isNull);
    expect(manager.items.length, 7);
    manager.selectWallpaper('yours/2.png');
    while (manager.isSyncing) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    // A restart shows the same picture before any network.
    manager.dispose();
    final again = WallpaperManager(
      settings: settings,
      connection: HarrborConnectionController(),
      deviceKind: DeviceKind.android,
      cacheDir: dir.path,
    );
    addTearDown(again.dispose);
    await again.initFromCache();
    expect(again.activeItem!.id, 'yours/2.png');
    expect(again.activePhotoFile!.existsSync(), isTrue);
  });
}
