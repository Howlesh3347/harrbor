import 'dart:convert';
import 'dart:io';

/// Command-line flag that makes a freshly downloaded Harrbor.exe install itself
/// over the old copy instead of opening a window.
const String kApplyUpdateFlag = '--apply-update';

/// Folder inside the install folder that keeps the previous files until the
/// new version has started.
const String kRollbackFolder = '.harrbor-rollback';

/// Everything the installer step needs, passed as a small JSON file.
class UpdateJob {
  const UpdateJob({
    required this.version,
    required this.stagingDir,
    required this.targetDir,
    required this.logPath,
    required this.resultPath,
  });

  factory UpdateJob.fromJson(Map<String, dynamic> json) => UpdateJob(
        version: '${json['version'] ?? ''}',
        stagingDir: '${json['staging_dir'] ?? ''}',
        targetDir: '${json['target_dir'] ?? ''}',
        logPath: '${json['log_path'] ?? ''}',
        resultPath: '${json['result_path'] ?? ''}',
      );

  final String version;
  final String stagingDir;
  final String targetDir;
  final String logPath;
  final String resultPath;

  Map<String, dynamic> toJson() => {
        'version': version,
        'staging_dir': stagingDir,
        'target_dir': targetDir,
        'log_path': logPath,
        'result_path': resultPath,
      };
}

/// What happened during an update, read by the next Harrbor start.
class UpdateOutcome {
  const UpdateOutcome({required this.ok, required this.version, this.message = ''});

  factory UpdateOutcome.fromJson(Map<String, dynamic> json) => UpdateOutcome(
        ok: json['ok'] == true,
        version: '${json['version'] ?? ''}',
        message: '${json['message'] ?? ''}',
      );

  final bool ok;
  final String version;
  final String message;

  Map<String, dynamic> toJson() => {'ok': ok, 'version': version, 'message': message};
}

/// True while the running program still holds [exe]. Windows refuses to open a
/// running program for writing, so this needs no process list and no console.
bool isProgramInUse(File exe) {
  if (!exe.existsSync()) return false;
  try {
    exe.openSync(mode: FileMode.append).closeSync();
    return false;
  } on FileSystemException {
    return true;
  }
}

/// Replaces the files in [UpdateJob.targetDir] with the staged ones once the
/// old Harrbor has closed. Either every file is replaced, or the old files are
/// put back.
Future<UpdateOutcome> applyUpdate(
  UpdateJob job, {
  Duration waitLimit = const Duration(seconds: 60),
  Duration pollEvery = const Duration(milliseconds: 250),
  bool Function(File exe) inUse = isProgramInUse,
}) async {
  final sep = Platform.pathSeparator;
  final log = File(job.logPath);
  void note(String text) {
    try {
      log.parent.createSync(recursive: true);
      log.writeAsStringSync(
        '[${DateTime.now().toIso8601String()}] $text\n',
        mode: FileMode.append,
      );
    } catch (_) {}
  }

  UpdateOutcome finish(UpdateOutcome outcome) {
    note(outcome.ok ? 'Updated to v${outcome.version}.' : 'Not updated: ${outcome.message}');
    try {
      final file = File(job.resultPath);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(outcome.toJson()));
    } catch (_) {}
    return outcome;
  }

  UpdateOutcome fail(String message) =>
      finish(UpdateOutcome(ok: false, version: job.version, message: message));

  final staging = Directory(job.stagingDir);
  final target = Directory(job.targetDir);
  if (!staging.existsSync() || !target.existsSync()) {
    return fail('The downloaded files are missing.');
  }

  final exe = File('${target.path}${sep}Harrbor.exe');
  final deadline = DateTime.now().add(waitLimit);
  while (inUse(exe)) {
    if (DateTime.now().isAfter(deadline)) {
      return fail('Harrbor did not close in time.');
    }
    await Future<void>.delayed(pollEvery);
  }

  final root = staging.absolute.path;
  final relative = [
    for (final f in staging.absolute.listSync(recursive: true).whereType<File>())
      f.path.substring(root.length + 1),
  ];
  if (!relative.contains('Harrbor.exe')) {
    return fail('The downloaded files are incomplete.');
  }

  final rollback = Directory('${target.path}$sep$kRollbackFolder');
  final moved = <String>[];
  final written = <String>[];
  try {
    if (rollback.existsSync()) rollback.deleteSync(recursive: true);
    rollback.createSync();
    for (final rel in relative) {
      final current = File('${target.path}$sep$rel');
      if (!current.existsSync()) continue;
      final kept = File('${rollback.path}$sep$rel');
      kept.parent.createSync(recursive: true);
      await _retry(() => current.renameSync(kept.path));
      moved.add(rel);
    }
    for (final rel in relative) {
      final dest = File('${target.path}$sep$rel');
      dest.parent.createSync(recursive: true);
      written.add(rel);
      await _retry(() => File('$root$sep$rel').copySync(dest.path));
    }
  } catch (err) {
    note('Putting the previous version back after: $err');
    for (final rel in written) {
      try {
        File('${target.path}$sep$rel').deleteSync();
      } catch (_) {}
    }
    for (final rel in moved) {
      try {
        File('${rollback.path}$sep$rel').renameSync('${target.path}$sep$rel');
      } catch (restoreErr) {
        note('Could not restore $rel: $restoreErr');
      }
    }
    return fail('Some files could not be replaced. The previous version was kept.');
  }
  return finish(UpdateOutcome(ok: true, version: job.version));
}

/// Antivirus scanners often hold a file for a moment after it is written.
Future<void> _retry(void Function() action) async {
  for (var attempt = 1;; attempt++) {
    try {
      action();
      return;
    } on FileSystemException {
      if (attempt >= 8) rethrow;
      await Future<void>.delayed(Duration(milliseconds: 120 * attempt));
    }
  }
}

/// Entry point for `Harrbor.exe --apply-update <job.json>`. Never opens a
/// window: Harrbor's window only appears once the app draws, which this skips.
Future<void> runApplyUpdate(List<String> args) async {
  final at = args.indexOf(kApplyUpdateFlag);
  if (at < 0 || at + 1 >= args.length) return;
  final UpdateJob job;
  try {
    job = UpdateJob.fromJson(
      jsonDecode(File(args[at + 1]).readAsStringSync()) as Map<String, dynamic>,
    );
  } catch (_) {
    return;
  }
  final outcome = await applyUpdate(job);
  final exe = File('${job.targetDir}${Platform.pathSeparator}Harrbor.exe');
  // If the old copy never closed it is still open; a second one is not needed.
  if (outcome.ok || !isProgramInUse(exe)) {
    await Process.start(
      exe.path,
      const [],
      workingDirectory: job.targetDir,
      mode: ProcessStartMode.detached,
    );
  }
}
