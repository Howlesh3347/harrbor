import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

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
  Future<void>.delayed(const Duration(seconds: 8), () async {
    final installDir = File(Platform.resolvedExecutable).parent.path;
    for (final dir in [
      Directory('${_harrborBaseDataDir()}\\update'),
      Directory('$installDir\\$kRollbackFolder'),
    ]) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }
  });
  return outcome;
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

Future<void> _verifyDownload(
  HarrborAppRelease release,
  String assetUrl,
  File file,
  String workDir,
) async {
  final sumsUrl = release.checksumsUrl;
  if (sumsUrl == null) return;
  final sums = await HarrborUpdateController.downloadFile(
    url: sumsUrl,
    destinationPath: '$workDir${Platform.pathSeparator}SHA256SUMS.txt',
  );
  final path = file.path;
  final digest = await Isolate.run(
    () async => (await sha256.bind(File(path).openRead()).first).toString(),
  );
  final name = Uri.decodeComponent(Uri.parse(assetUrl).pathSegments.last);
  if (!matchesChecksum(await sums.readAsString(), name, digest)) {
    await file.delete();
    throw const FormatException(
      'the download does not match its published checksum, so it was discarded',
    );
  }
}

/// Downloads and launches an in-place update on Windows or Android.
Future<HarrborUpdateInstallResult> installHarrborUpdate(
  HarrborAppRelease release,
  void Function(double? progress, String stage) onProgress,
) async {
  if (Platform.isWindows) {
    return _installWindowsUpdate(release, onProgress);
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
  final stagingDir = '$workDir\\staging';
  final zipPath = '$workDir\\harrbor-windows-x64.zip';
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

  final work = Directory(workDir);
  if (await work.exists()) await work.delete(recursive: true);
  await work.create(recursive: true);
  await _appendUpdateLog('Starting update to v${release.version} in $installDir');

  onProgress(0.0, 'Downloading v${release.version}...');
  final zip = await HarrborUpdateController.downloadFile(
    url: url,
    destinationPath: zipPath,
    onProgress: (p) {
      final pct = p == null ? '' : ' ${(p * 100).round()}%';
      onProgress(p, 'Downloading v${release.version}$pct');
    },
  );
  onProgress(null, 'Checking the download...');
  await _verifyDownload(release, url, zip, workDir);

  // Unpacked inside the app: starting tar, cmd or PowerShell would each open a
  // console window.
  onProgress(null, 'Unpacking v${release.version}...');
  await Isolate.run(() => extractFileToDisk(zipPath, stagingDir));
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

  final apkPath = '$updateDir/harrbor-update.apk';
  onProgress(0.0, 'Downloading v${release.version} for Android...');
  await HarrborUpdateController.downloadFile(
    url: url,
    destinationPath: apkPath,
    onProgress: (p) {
      final pct = p == null ? '' : ' (${(p * 100).round()}%)';
      onProgress(p, 'Downloading v${release.version}$pct...');
    },
  );

  onProgress(null, 'Checking the download...');
  await _verifyDownload(release, url, File(apkPath), updateDir);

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
          'Allow "Install unknown apps" for Harrbor in Android Settings, then tap Download & install again.',
    );
  }
  return HarrborUpdateInstallResult(
    ok: true,
    message: 'Installer opened. Tap Update to finish installing v${release.version}.',
  );
}
