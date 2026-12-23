// The part of an update that runs inside the open app: download, check, unpack.
// Kept apart from widget tests, which replace the network with a stub.

import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/services/platform_updater.dart';
import 'package:harrbor_core/harrbor_core.dart';

void main() {
  late Directory tmp;
  late HttpServer server;
  late List<int> zip;
  late HarrborAppRelease release;
  late String url;
  var downloads = 0;
  const name = 'harrbor-v9.9.9-windows-x64.zip';

  setUp(() async {
    downloads = 0;
    tmp = await Directory.systemTemp.createTemp('hb-stage');
    final archive = Archive()
      ..addFile(ArchiveFile.string('Harrbor.exe', 'new'))
      ..addFile(ArchiveFile.string('data/app.so', 'new'));
    zip = ZipEncoder().encode(archive);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path.endsWith('.txt')) {
        request.response.write('${sha256.convert(zip)}  $name\n');
      } else {
        downloads++;
        request.response.add(zip);
      }
      await request.response.close();
    });
    final base = 'http://${server.address.host}:${server.port}';
    url = '$base/$name';
    release = HarrborAppRelease(
      tagName: 'v9.9.9',
      version: '9.9.9',
      releaseNotes: '',
      htmlUrl: '',
      windowsAssetUrl: url,
      checksumsUrl: '$base/SHA256SUMS.txt',
    );
  });
  tearDown(() async {
    await server.close(force: true);
    await tmp.delete(recursive: true);
  });

  test('unpacks while the app reports progress to its window', () async {
    // Like the real window: a running timer cannot be sent to another isolate.
    final timer = Timer.periodic(const Duration(seconds: 1), (_) {});
    addTearDown(timer.cancel);
    final stages = <String>[];
    final staging = await stageWindowsUpdate(
      release,
      url: url,
      workDir: tmp.path,
      onProgress: (_, stage) {
        if (timer.isActive) stages.add(stage);
      },
    );
    expect(File('${staging.path}/Harrbor.exe').readAsStringSync(), 'new');
    expect(File('${staging.path}/data/app.so').existsSync(), isTrue);
    expect(stages.last, contains('Unpacking'));
  });

  test('a second try uses the file already downloaded', () async {
    Future<void> run() => stageWindowsUpdate(
          release,
          url: url,
          workDir: tmp.path,
          onProgress: (_, __) {},
        );
    await run();
    await run();
    expect(downloads, 1);

    // A damaged copy is not trusted.
    File('${tmp.path}/$name').writeAsStringSync('broken');
    await run();
    expect(downloads, 2);

    // A newer version clears the older package.
    File('${tmp.path}/harrbor-v9.9.8-windows-x64.zip').writeAsStringSync('old');
    await run();
    expect(downloads, 2);
    expect(File('${tmp.path}/harrbor-v9.9.8-windows-x64.zip').existsSync(), isFalse);
  });

  test('nothing of a finished update stays; an unfinished one keeps its download',
      () async {
    final work = Directory('${tmp.path}/update');
    final install = Directory('${tmp.path}/app');
    final zip = File('${work.path}/harrbor-v9.9.9-windows-x64.zip');
    void leaveBehind() {
      Directory('${work.path}/staging').createSync(recursive: true);
      Directory('${install.path}/.harrbor-rollback').createSync(recursive: true);
      zip.writeAsStringSync('zip');
    }

    Future<void> clean({required bool finished, required String running}) =>
        cleanUpAfterUpdate(
          workDir: work.path,
          installDir: install.path,
          finished: finished,
          runningVersion: running,
        );

    leaveBehind();
    await clean(finished: false, running: '9.9.8');
    expect(zip.existsSync(), isTrue, reason: 'the next try uses it');
    expect(work.listSync().length, 1);
    expect(install.listSync(), isEmpty);

    leaveBehind();
    await clean(finished: false, running: '9.9.9');
    expect(zip.existsSync(), isFalse, reason: 'already running it');

    leaveBehind();
    await clean(finished: true, running: '9.9.9');
    expect(work.existsSync(), isFalse);
    expect(install.listSync(), isEmpty);
  });
}
