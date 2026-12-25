import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/services/notices.dart';
import 'package:harrbor_core/harrbor_core.dart';

ServerNotice notice(int minute) => ServerNotice(
      id: '$minute',
      app: 'wealthfolio:harrbor',
      title: 'n$minute',
      message: '',
      at: '2026-12-23T10:${'$minute'.padLeft(2, '0')}:00Z',
    );

void main() {
  late Directory folder;
  late File seen;
  late List<ServerNotice> server;
  late List<String> shown;
  var online = true;

  NoticeWatcher watcher() => NoticeWatcher(
        seenFile: seen,
        fetch: () async => online ? server : throw const SocketException('no'),
        show: (n) async => shown.add(n.title),
      );

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('notices');
    seen = File('${folder.path}/a/notices.json');
    server = [];
    shown = [];
    online = true;
  });
  tearDown(() => folder.delete(recursive: true));

  test('shows only what is new, oldest first, also after a restart', () async {
    server = [notice(5)];
    await watcher().check();
    expect(shown, isEmpty, reason: 'from before Harrbor was installed');
    server = [notice(7), notice(6), notice(5)];
    await watcher().check();
    expect(shown, ['n6', 'n7']);
    await watcher().check();
    expect(shown, hasLength(2));
  });

  test('the very first message is shown when there was none before', () async {
    await watcher().check();
    server = [notice(1)];
    await watcher().check();
    expect(shown, ['n1']);
  });

  test('never floods, and survives no connection or a damaged file', () async {
    await watcher().check();
    online = false;
    await watcher().check();
    online = true;
    server = [for (var i = 9; i > 0; i--) notice(i)];
    await watcher().check();
    expect(shown, ['n7', 'n8', 'n9']);
    await seen.writeAsString('{');
    await watcher().check();
    expect(shown, hasLength(3));
  });
}
