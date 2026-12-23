import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

import '../version.dart';
import 'update_apply.dart';

const MethodChannel _androidUpdaterChannel =
    MethodChannel('com.harrbor.harrbor_app/updater');

String _harrborBaseDataDir() {
  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) {
      return '$local\\Harrbor';
    }
  }
  return '${Directory.systemTemp.path}\\Harrbor';
}

File _updateResultFile() =>
    File('${_harrborBaseDataDir()}\\logs\\update_result.json');

File _updateLogFile() =>
    File('${_harrborBaseDataDir()}\\logs\\update.log');

Future<void> _appendUpdateLog(String message) async {
  try {
    final file = _updateLogFile();
    await file.parent.create(recursive: true);
    final line = '[${DateTime.now().toUtc().toIso8601String()}] $message\r\n';
    await file.writeAsString(line, mode: FileMode.append);
  } catch (_) {}
}

/// Reads how the last update went (once), and clears what it left behind.
/// Returns null when no update ran since the last start.
Future<UpdateOutcome?> takeLastUpdateOutcome() async {
  if (Platform.isAndroid) unawaited(_discardInstalledPackage());
  if (!Platform.isWindows) return null;
  final file = _updateResultFile();
  UpdateOutcome? outcome;
  try {
    if (await file.exists()) {
      outcome = UpdateOutcome.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
      await file.delete();
    }
  } catch (_) {}
  // The installer step may still be closing, so give it a moment.
  Future<void>.delayed(
    const Duration(seconds: 8),
    () => cleanUpAfterUpdate(
      workDir: '${_harrborBaseDataDir()}\\update',
      installDir: File(Platform.resolvedExecutable).parent.path,
      finished: outcome?.ok ?? false,
      runningVersion: kHarrborAppVersion,
    ),
  );
  return outcome;
}

/// Removes what an update leaves behind: the download, the unpacked files and
/// the previous version kept for going back.
///
/// Only an update that did not finish keeps its download, so trying again is
/// quick. There is never more than one.
Future<void> cleanUpAfterUpdate({
  required String workDir,
  required String installDir,
  required bool finished,
  required String runningVersion,
}) async {
  final sep = Platform.pathSeparator;
  Future<void> remove(FileSystemEntity entry) async {
    try {
      if (await entry.exists()) await entry.delete(recursive: true);
    } on FileSystemException {
      // Still in use; the next start removes it.
    }
  }

  await remove(Directory('$installDir$sep$kRollbackFolder'));
  final work = Directory(workDir);
  if (finished) return remove(work);
  await remove(Directory('$workDir${sep}staging'));
  if (await work.exists()) {
    await for (final entry in work.list()) {
      final name = entry.uri.pathSegments.last;
      if (entry is File && name.contains('v$runningVersion-')) {
        await remove(entry);
      }
    }
  }
}

/// Android: frees the space of the package this version came from.
Future<void> _discardInstalledPackage() async {
  try {
    final dir =
        await _androidUpdaterChannel.invokeMethod<String>('getUpdateDir');
    if (dir == null || dir.isEmpty) return;
    await cleanUpAfterUpdate(
      workDir: dir,
      installDir: dir,
      finished: false,
      runningVersion: kHarrborAppVersion,
    );
    // An app you installed from a file; Android has its own copy by now.
    final picked = File('$dir/picked.apk');
    if (await picked.exists()) await picked.delete();
  } catch (_) {
    // Android clears this folder itself when space runs low.
  }
}

/// Checks a download against the SHA256SUMS.txt published with the release.
bool matchesChecksum(String sums, String fileName, String actualSha256) {
  for (final line in const LineSplitter().convert(sums)) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    final name = parts.sublist(1).join(' ').replaceFirst('*', '');
    if (name == fileName) return parts.first.toLowerCase() == actualSha256;
  }
  return false;
}

// Background work lives in functions of its own. A closure written inside the
// install function would also carry that function's callbacks, and with them the
// whole window, which cannot be sent to another isolate.
Future<String> _sha256Of(String path) => Isolate.run(
      () async => (await sha256.bind(File(path).openRead()).first).toString(),
    );

Future<void> _unpack(String zipPath, String targetDir) =>
    Isolate.run(() => extractFileToDisk(zipPath, targetDir));

/// Deletes downloaded packages in [dir] except [fileName].
Future<void> keepOnlyPackage(String dir, String? fileName) async {
  final folder = Directory(dir);
  if (!await folder.exists()) return;
  await for (final entry in folder.list()) {
    if (entry is! File) continue;
    final name = entry.uri.pathSegments.last;
    final package = name.endsWith('.zip') ||
        name.endsWith('.apk') ||
        name.endsWith('.part');
    if (!package || name == fileName) continue;
    try {
      await entry.delete();
    } on FileSystemException {
      // Still in use; removed next time.
    }
  }
}

/// Returns the package for [release], downloading it only when a good copy is
/// not already in [dir].
///
/// A kept copy counts as good when it matches the checksum published with the
/// release. Without a checksum it is downloaded again.
Future<File> fetchPackage(
  HarrborAppRelease release, {
  required String url,
  required String dir,
  required void Function(double? progress, String stage) onProgress,
}) async {
  await Directory(dir).create(recursive: true);
  final name = Uri.decodeComponent(Uri.parse(url).pathSegments.last);
  final file = File('$dir${Platform.pathSeparator}$name');
  await keepOnlyPackage(dir, name);

  String? sums;
  final sumsUrl = release.checksumsUrl;
  if (sumsUrl != null) {
    final sumsFile = await HarrborUpdateController.downloadFile(
      url: sumsUrl,
      destinationPath: '$dir${Platform.pathSeparator}SHA256SUMS.txt',
    );
    sums = await sumsFile.readAsString();
  }

  if (sums != null && await file.exists()) {
    onProgress(null, 'Checking the copy already downloaded...');
    if (matchesChecksum(sums, name, await _sha256Of(file.path))) {
      onProgress(null, 'Already downloaded, using that copy');
      return file;
    }
  }

  onProgress(0, 'Downloading v${release.version}');
  await HarrborUpdateController.downloadFile(
    url: url,
    destinationPath: file.path,
    onProgress: (p) => onProgress(
      p,
      'Downloading v${release.version}'
      '${p == null ? '' : ' ${(p * 100).round()}%'}',
    ),
  );
  if (sums != null) {
    onProgress(null, 'Checking the download...');
    if (!matchesChecksum(sums, name, await _sha256Of(file.path))) {
      await file.delete();
      throw const FormatException(
        'the download does not match its published checksum, so it was discarded',
      );
    }
  }
  return file;
}

/// Gets [release] and unpacks it into the returned folder, ready to install.
Future<Directory> stageWindowsUpdate(
  HarrborAppRelease release, {
  required String url,
  required String workDir,
  required void Function(double? progress, String stage) onProgress,
}) async {
  final zip = await fetchPackage(
    release,
    url: url,
    dir: workDir,
    onProgress: onProgress,
  );
  // Unpacked inside the app: starting tar, cmd or PowerShell would each open a
  // console window.
  onProgress(null, 'Unpacking v${release.version}...');
  final staging = Directory('$workDir${Platform.pathSeparator}staging');
  if (await staging.exists()) await staging.delete(recursive: true);
  await _unpack(zip.path, staging.path);
  return staging;
}

/// Downloads and launches an in-place update on Windows or Android.
Future<HarrborUpdateInstallResult> installHarrborUpdate(
  HarrborAppRelease release,
  void Function(double? progress, String stage) onProgress,
) async {
  if (Platform.isWindows) {
    try {
      return await _installWindowsUpdate(release, onProgress);
    } catch (err) {
      await _appendUpdateLog('Failed: $err');
      rethrow;
    }
  }
  if (Platform.isAndroid) {
    return _installAndroidUpdate(release, onProgress);
  }
  return const HarrborUpdateInstallResult(
    ok: false,
    message: 'In-app installation is supported on Windows and Android.',
  );
}

Future<HarrborUpdateInstallResult> _installWindowsUpdate(
  HarrborAppRelease release,
  void Function(double? progress, String stage) onProgress,
) async {
  final executablePath = Platform.resolvedExecutable;
  final lowerExe = executablePath.toLowerCase();
  if (!lowerExe.endsWith('harrbor.exe') &&
      !lowerExe.endsWith('harrbor_app.exe')) {
    return const HarrborUpdateInstallResult(
      ok: false,
      message: 'In-place update only runs from an installed Harrbor.exe build.',
    );
  }
  final url = release.windowsAssetUrl;
  if (url == null || url.isEmpty) {
    return const HarrborUpdateInstallResult(
      ok: false,
      message: 'This release does not include a Windows .zip package.',
    );
  }

  final workDir = '${_harrborBaseDataDir()}\\update';
  final installDir = File(executablePath).parent.path;

  // Find out now, not after closing, whether this folder can be changed.
  try {
    final probe = File('$installDir\\.harrbor-write-test');
    await probe.writeAsString('ok');
    await probe.delete();
  } catch (_) {
    return HarrborUpdateInstallResult(
      ok: false,
      message: 'Harrbor cannot change files in $installDir. '
          'Move the Harrbor folder somewhere you own, such as D:\\Harrbor.',
    );
  }

  await _appendUpdateLog('Starting update to v${release.version} in $installDir');
  final staging = await stageWindowsUpdate(
    release,
    url: url,
    workDir: workDir,
    onProgress: onProgress,
  );
  final stagingDir = staging.path;
  final stagedExe = File('$stagingDir\\Harrbor.exe');
  if (!await stagedExe.exists()) {
    await _appendUpdateLog('Harrbor.exe missing after unpacking.');
    return const HarrborUpdateInstallResult(
      ok: false,
      message: 'The update is incomplete: Harrbor.exe was not in it.',
    );
  }

  final job = UpdateJob(
    version: release.version,
    stagingDir: stagingDir,
    targetDir: installDir,
    logPath: _updateLogFile().path,
    resultPath: _updateResultFile().path,
  );
  final jobFile = File('$workDir\\job.json');
  await jobFile.writeAsString(jsonEncode(job.toJson()));

  onProgress(null, 'Installing v${release.version}. Harrbor will reopen by itself.');
  await _appendUpdateLog('Closing so the new version can take over');
  // The new version installs itself: no script, no console window.
  await Process.start(
    stagedExe.path,
    [kApplyUpdateFlag, jobFile.path],
    workingDirectory: stagingDir,
    mode: ProcessStartMode.detached,
  );
  await Future<void>.delayed(const Duration(milliseconds: 600));
  exit(0);
}

Future<HarrborUpdateInstallResult> _installAndroidUpdate(
  HarrborAppRelease release,
  void Function(double? progress, String stage) onProgress,
) async {
  final url = release.androidAssetUrl;
  if (url == null || url.isEmpty) {
    return const HarrborUpdateInstallResult(
      ok: false,
      message: 'This release does not include an Android .apk package.',
    );
  }

  final updateDir =
      await _androidUpdaterChannel.invokeMethod<String>('getUpdateDir');
  if (updateDir == null || updateDir.isEmpty) {
    return const HarrborUpdateInstallResult(
      ok: false,
      message: 'Could not access Android cache directory for updates.',
    );
  }

  final apk = await fetchPackage(
    release,
    url: url,
    dir: updateDir,
    onProgress: onProgress,
  );
  final apkPath = apk.path;

  onProgress(null, 'Opening Android installer...');
  final outcome = await _androidUpdaterChannel.invokeMethod<String>(
    'installApk',
    {'path': apkPath},
  );

  if (outcome == 'permission_required') {
    return const HarrborUpdateInstallResult(
      ok: false,
      requiresRetry: true,
      message:
          'Allow "Install unknown apps" for Harrbor in Android Settings, then press Update again. The download is kept.',
    );
  }
  return HarrborUpdateInstallResult(
    ok: true,
    message: 'Installer opened. Tap Update to finish installing v${release.version}.',
  );
}
