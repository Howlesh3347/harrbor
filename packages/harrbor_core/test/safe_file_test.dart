import 'dart:io';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('safe_file'));
  tearDown(() => dir.delete(recursive: true));

  test('saves asked for at once end with the last one, and nothing left over',
      () async {
    final file = SafeFile('${dir.path}/deep/note.json');
    await Future.wait([for (var i = 0; i < 20; i++) file.write('$i' * 5000)]);
    expect(await file.read(), '19' * 5000);
    expect(Directory('${dir.path}/deep').listSync(), hasLength(1));
  });

  test('the old content is there until the new one is complete', () async {
    final file = SafeFile('${dir.path}/note.json');
    await file.write('old');
    final saving = file.write('new' * 100000);
    while (true) {
      final now = File(file.path).readAsStringSync();
      expect(now == 'old' || now.length == 300000, isTrue);
      if (now != 'old') break;
      await Future<void>.delayed(Duration.zero);
    }
    await saving;
  });

  test('nothing saved reads as nothing', () async {
    final file = SafeFile('${dir.path}/none.json');
    expect(await file.read(), isNull);
    await file.delete();
  });
}
