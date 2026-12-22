import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/services/platform_updater.dart';
import 'package:harrbor_app/services/update_apply.dart';

void main() {
  late Directory tmp;
  late Directory target;
  late Directory staging;
  late UpdateJob job;

  void put(Directory dir, String rel, String text) => File('${dir.path}/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  String got(String rel) => File('${target.path}/$rel').readAsStringSync();

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hb-update');
    target = Directory('${tmp.path}/app')..createSync();
    staging = Directory('${tmp.path}/staging')..createSync();
    put(target, 'Harrbor.exe', 'old');
    put(target, 'data/app.so', 'old');
    put(target, 'mine.txt', 'untouched');
    put(staging, 'Harrbor.exe', 'new');
    put(staging, 'data/app.so', 'new');
    put(staging, 'data/added.txt', 'new');
    job = UpdateJob(
      version: '9.9.9',
      stagingDir: staging.path,
      targetDir: target.path,
      logPath: '${tmp.path}/logs/update.log',
      resultPath: '${tmp.path}/logs/result.json',
    );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('waits for Harrbor to close, then replaces every file', () async {
    var polls = 0;
    final outcome = await applyUpdate(
      job,
      pollEvery: const Duration(milliseconds: 1),
      inUse: (_) {
        if (polls < 3) expect(got('Harrbor.exe'), 'old');
        return polls++ < 3;
      },
    );
    expect(outcome.ok, isTrue);
    expect(polls, 4);
    expect(got('Harrbor.exe'), 'new');
    expect(got('data/app.so'), 'new');
    expect(got('data/added.txt'), 'new');
    expect(got('mine.txt'), 'untouched');
    final saved = UpdateOutcome.fromJson(
      jsonDecode(File(job.resultPath).readAsStringSync()) as Map<String, dynamic>,
    );
    expect(saved.ok, isTrue);
    expect(saved.version, '9.9.9');
  });

  test('gives up without touching anything if Harrbor never closes', () async {
    final outcome = await applyUpdate(
      job,
      waitLimit: const Duration(milliseconds: 20),
      pollEvery: const Duration(milliseconds: 5),
      inUse: (_) => true,
    );
    expect(outcome.ok, isFalse);
    expect(got('Harrbor.exe'), 'old');
    expect(File('${target.path}/data/added.txt').existsSync(), isFalse);
  });

  test('puts the old version back when a file cannot be replaced', () async {
    // A folder where the update wants to write a file makes that copy fail.
    Directory('${target.path}/data/added.txt/block').createSync(recursive: true);
    final outcome = await applyUpdate(job, inUse: (_) => false);
    expect(outcome.ok, isFalse);
    expect(got('Harrbor.exe'), 'old');
    expect(got('data/app.so'), 'old');
  });

  test('refuses an incomplete download', () async {
    File('${staging.path}/Harrbor.exe').deleteSync();
    final outcome = await applyUpdate(job, inUse: (_) => false);
    expect(outcome.ok, isFalse);
    expect(got('data/app.so'), 'old');
  });

  test('a download must match its published checksum', () {
    const sums = 'ABC123  harrbor-v1-windows-x64.zip\ndef456 *other.apk\n';
    expect(matchesChecksum(sums, 'harrbor-v1-windows-x64.zip', 'abc123'), isTrue);
    expect(matchesChecksum(sums, 'other.apk', 'def456'), isTrue);
    expect(matchesChecksum(sums, 'other.apk', 'abc123'), isFalse);
    expect(matchesChecksum(sums, 'missing.zip', 'abc123'), isFalse);
  });
}
