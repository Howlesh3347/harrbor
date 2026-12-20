import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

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

File _pendingUpdateFile() =>
    File('${_harrborBaseDataDir()}\\logs\\pending_update.json');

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

/// Checks if a previous Windows update attempt did not complete so the shell
/// can notify the user instead of failing silently.
Future<String?> checkPendingUpdateFailure(String currentVersion) async {
  if (!Platform.isWindows) return null;
  final file = _pendingUpdateFile();
  if (!await file.exists()) return null;
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map) {
      await file.delete();
      return null;
    }
    final target = '${decoded['target_version'] ?? ''}'.trim();
    if (target.isEmpty || compareSemVer(currentVersion, target) >= 0) {
      await file.delete();
      return null;
    }
    await file.delete();
    return target;
  } catch (_) {
    try {
      await file.delete();
    } catch (_) {}
    return null;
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

  final baseDir = _harrborBaseDataDir();
  final workDir = '$baseDir\\update';
  final stagingDir = '$workDir\\staging';
  final logsDir = '$baseDir\\logs';
  final zipPath = '$workDir\\harrbor-windows-x64.zip';
  final installDir = File(executablePath).parent.path;

  await Directory(workDir).create(recursive: true);
  await Directory(logsDir).create(recursive: true);
  await _appendUpdateLog('Starting update to v${release.version} in $installDir');

  onProgress(0.0, 'Downloading v${release.version} for Windows...');
  await HarrborUpdateController.downloadFile(
    url: url,
    destinationPath: zipPath,
    onProgress: (p) {
      final pct = p == null ? '' : ' (${(p * 100).round()}%)';
      onProgress(p, 'Downloading v${release.version}$pct...');
    },
  );
  await _appendUpdateLog('Downloaded archive to $zipPath');

  // Extract BEFORE closing Harrbor using Windows' built-in signed tar.exe.
  onProgress(null, 'Extracting update...');
  final staging = Directory(stagingDir);
  if (await staging.exists()) {
    await staging.delete(recursive: true);
  }
  await staging.create(recursive: true);

  final extractResult = await Process.run(
    'tar.exe',
    ['-xf', zipPath, '-C', stagingDir],
  );
  if (extractResult.exitCode != 0) {
    final msg = 'Extraction failed (exit ${extractResult.exitCode}): ${extractResult.stderr}';
    await _appendUpdateLog(msg);
    return const HarrborUpdateInstallResult(
      ok: false,
      message: 'Could not extract update archive. Check update.log for details.',
    );
  }

  final stagedExe = File('$stagingDir\\Harrbor.exe');
  if (!await stagedExe.exists()) {
    await _appendUpdateLog('Harrbor.exe missing from staging dir after extraction.');
    return const HarrborUpdateInstallResult(
      ok: false,
      message: 'Update archive is incomplete (Harrbor.exe not found).',
    );
  }

  // Record pending update marker so next launch can report if apply failed.
  final pendingFile = _pendingUpdateFile();
  await pendingFile.parent.create(recursive: true);
  await pendingFile.writeAsString(
    jsonEncode({
      'target_version': release.version,
      'started_at': DateTime.now().toUtc().toIso8601String(),
    }),
  );

  // Use standard cmd.exe batch + robocopy (no PowerShell ExecutionPolicy Bypass).
  final logPath = _updateLogFile().path;
  final scriptFile = File('$workDir\\apply_update.cmd');
  await scriptFile.writeAsString('''
@echo off
setlocal enableextensions
set "LOG=$logPath"
set "STAGING=$stagingDir"
set "TARGET=$installDir"
set "BACKUP=$workDir\\rollback"
echo [%DATE% %TIME%] Waiting for Harrbor (PID $pid) to exit...>>"%LOG%"
for /L %%I in (1,1,40) do (
  tasklist /FI "PID eq $pid" 2>NUL | find /I "$pid" >NUL
  if errorlevel 1 goto :exited
  ping -n 1 -w 250 127.0.0.1 >NUL
)
:exited
if exist "%BACKUP%" rmdir /S /Q "%BACKUP%" >NUL 2>&1
mkdir "%BACKUP%" >NUL 2>&1
if exist "%TARGET%\\Harrbor.exe" copy /Y "%TARGET%\\Harrbor.exe" "%BACKUP%\\Harrbor.exe" >NUL 2>&1
echo [%DATE% %TIME%] Applying staged files to "%TARGET%"...>>"%LOG%"
robocopy "%STAGING%" "%TARGET%" /E /IS /IT /R:5 /W:1 /NP /NFL /NDL >>"%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if %RC% GEQ 8 (
  echo [%DATE% %TIME%] Robocopy failed with exit %RC%. Restoring rollback executable...>>"%LOG%"
  if exist "%BACKUP%\\Harrbor.exe" copy /Y "%BACKUP%\\Harrbor.exe" "%TARGET%\\Harrbor.exe" >NUL 2>&1
  goto :launch
)
echo [%DATE% %TIME%] Update applied successfully (robocopy exit %RC%).>>"%LOG%"
rmdir /S /Q "%STAGING%" >NUL 2>&1
del /Q "$zipPath" >NUL 2>&1
:launch
if exist "%TARGET%\\harrbor_app.exe" del /Q "%TARGET%\\harrbor_app.exe" >NUL 2>&1
echo [%DATE% %TIME%] Relaunching Harrbor.exe...>>"%LOG%"
start "" /D "%TARGET%" "%TARGET%\\Harrbor.exe"
exit /b 0
''');

  onProgress(null, 'Applying update and relaunching...');
  await _appendUpdateLog('Launching apply_update.cmd');
  await Process.start(
    'cmd.exe',
    ['/c', scriptFile.path],
    mode: ProcessStartMode.detached,
  );
  await Future<void>.delayed(const Duration(milliseconds: 250));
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
