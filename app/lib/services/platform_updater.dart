import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

const MethodChannel _androidUpdaterChannel =
    MethodChannel('com.harrbor.harrbor_app/updater');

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

  final workDir = '${Directory.systemTemp.path}\\harrbor-update';
  final zipPath = '$workDir\\harrbor-windows-x64.zip';
  final installDir = File(executablePath).parent.path;

  onProgress(0.0, 'Downloading v${release.version} for Windows...');
  await HarrborUpdateController.downloadFile(
    url: url,
    destinationPath: zipPath,
    onProgress: (p) {
      final pct = p == null ? '' : ' (${(p * 100).round()}%)';
      onProgress(p, 'Downloading v${release.version}$pct...');
    },
  );

  onProgress(null, 'Preparing installer...');
  final escapedZip = zipPath.replaceAll("'", "''");
  final escapedInstallDir = installDir.replaceAll("'", "''");
  final escapedExe = executablePath.replaceAll("'", "''");
  final escapedStaging = '$workDir\\staging'.replaceAll("'", "''");

  final scriptFile = File('$workDir\\apply_update.ps1');
  await scriptFile.writeAsString('''
\$ErrorActionPreference = "Stop"
\$appPid = $pid
for (\$i = 0; \$i -lt 40; \$i++) {
  if (-not (Get-Process -Id \$appPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 250
}
if (Test-Path '$escapedStaging') {
  Remove-Item '$escapedStaging' -Recurse -Force -ErrorAction SilentlyContinue
}
Expand-Archive -Path '$escapedZip' -DestinationPath '$escapedStaging' -Force
Copy-Item -Path '$escapedStaging\\*' -Destination '$escapedInstallDir' -Recurse -Force
Remove-Item '$escapedStaging' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item '$escapedZip' -Force -ErrorAction SilentlyContinue
\$targetExe = Join-Path '$escapedInstallDir' 'Harrbor.exe'
\$legacyExe = Join-Path '$escapedInstallDir' 'harrbor_app.exe'
if (Test-Path \$targetExe) {
  if (Test-Path \$legacyExe) {
    Remove-Item \$legacyExe -Force -ErrorAction SilentlyContinue
  }
  Start-Process -FilePath \$targetExe -WorkingDirectory '$escapedInstallDir'
} else {
  Start-Process -FilePath '$escapedExe' -WorkingDirectory '$escapedInstallDir'
}
''');

  onProgress(null, 'Installing and relaunching...');
  await Process.start(
    'powershell.exe',
    [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      scriptFile.path,
    ],
    mode: ProcessStartMode.detached,
  );
  await Future<void>.delayed(const Duration(milliseconds: 200));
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
