import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:mod_photos/mod_photos.dart';

// Apart from the others: tests of screens get no network.
void main() {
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
  });
}
