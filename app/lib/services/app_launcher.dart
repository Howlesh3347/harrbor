import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

const MethodChannel _nativeChannel =
    MethodChannel('com.harrbor.harrbor_app/updater');

enum AppLaunchStatus {
  launched,
  unsupportedPlatform,
  notInstalled,

  /// Android first needs your permission; its screen for that is open.
  permissionNeeded,
  failed,
}

class AppLaunchOutcome {
  const AppLaunchOutcome({
    required this.status,
    required this.message,
  });

  final AppLaunchStatus status;
  final String message;

  bool get ok => status == AppLaunchStatus.launched;
}

/// Launches a user-installed Desktop or Android app paired in [InstalledAppEntry].
Future<AppLaunchOutcome> launchInstalledApp(
  InstalledAppEntry app,
  DeviceKind currentDevice,
) async {
  if (currentDevice == DeviceKind.desktop) {
    final target = app.windowsTarget.trim();
    if (target.isEmpty) {
      return AppLaunchOutcome(
        status: AppLaunchStatus.unsupportedPlatform,
        message: '${app.name} is Android-only. Open it on Harrbor Mobile.',
      );
    }
    if (!Platform.isWindows) {
      return AppLaunchOutcome(
        status: AppLaunchStatus.launched,
        message: 'Opened ${app.name}.',
      );
    }
    try {
      final f = File(target);
      final opened = openWithWindowsShell(
        target,
        workingDirectory: f.existsSync() ? f.parent.path : null,
      );
      if (!opened) {
        return AppLaunchOutcome(
          status: AppLaunchStatus.failed,
          message: 'Windows could not open ${app.name}. Check its path in Settings.',
        );
      }
      return AppLaunchOutcome(
        status: AppLaunchStatus.launched,
        message: 'Launching ${app.name}...',
      );
    } catch (err) {
      return AppLaunchOutcome(
        status: AppLaunchStatus.failed,
        message: 'Could not launch ${app.name}: $err',
      );
    }
  }

  // Android launcher path.
  final pkg = app.androidPackage.trim();
  if (pkg.isEmpty) {
    return AppLaunchOutcome(
      status: AppLaunchStatus.unsupportedPlatform,
      message: '${app.name} is desktop-only. Open it on Harrbor Desktop.',
    );
  }
  if (!Platform.isAndroid) {
    return AppLaunchOutcome(
      status: AppLaunchStatus.unsupportedPlatform,
      message: '${app.name} is Android-only. Open it on Harrbor Mobile.',
    );
  }
  try {
    final result = await _nativeChannel.invokeMethod<String>(
      'launchApp',
      {'package': pkg},
    );
    if (result == 'launched') {
      return AppLaunchOutcome(
        status: AppLaunchStatus.launched,
        message: 'Opening ${app.name}...',
      );
    }
    return AppLaunchOutcome(
      status: AppLaunchStatus.notInstalled,
      message: '${app.name} ($pkg) is not installed on this device yet.',
    );
  } catch (err) {
    return AppLaunchOutcome(
      status: AppLaunchStatus.failed,
      message: 'Could not open ${app.name}: $err',
    );
  }
}

/// Whether an Android app is on this phone. Always false on a PC.
Future<bool> isPhoneAppInstalled(String package) async {
  if (!Platform.isAndroid) return false;
  try {
    return await _nativeChannel
            .invokeMethod<bool>('canLaunchApp', {'package': package}) ??
        false;
  } catch (_) {
    return false;
  }
}

/// Opens an Android app. False when it is not on this phone.
Future<bool> openPhoneApp(String package) async {
  if (!Platform.isAndroid) return false;
  try {
    return await _nativeChannel
            .invokeMethod<String>('launchApp', {'package': package}) ==
        'launched';
  } catch (_) {
    return false;
  }
}

/// Opens a secure web address in the browser. Anything else is refused: the
/// address comes from the server.
Future<bool> openWebAddress(String address) async {
  final uri = Uri.tryParse(address);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
  if (Platform.isWindows) return openWithWindowsShell('$uri');
  if (!Platform.isAndroid) return true;
  try {
    return await _nativeChannel.invokeMethod<bool>('openWeb', {'url': '$uri'}) ??
        false;
  } catch (_) {
    return false;
  }
}

/// Opens Android's own installer for an APK picked on this phone.
Future<AppLaunchOutcome> installLocalApk(String apkPath) async {
  if (!Platform.isAndroid) {
    return const AppLaunchOutcome(
      status: AppLaunchStatus.unsupportedPlatform,
      message: 'APK installation is available on Android devices.',
    );
  }
  try {
    // Android's installer may only read files from this folder of Harrbor's.
    final dir = await _nativeChannel.invokeMethod<String>('getUpdateDir');
    final path = '$dir/picked.apk';
    if (apkPath != path) await File(apkPath).copy(path);
    final outcome = await _nativeChannel.invokeMethod<String>(
      'installApk',
      {'path': path},
    );
    if (outcome == 'permission_required') {
      return const AppLaunchOutcome(
        status: AppLaunchStatus.permissionNeeded,
        message: 'Allow Harrbor to install apps in the screen that opened.',
      );
    }
    return const AppLaunchOutcome(
      status: AppLaunchStatus.launched,
      message: 'Android installer opened.',
    );
  } catch (err) {
    return AppLaunchOutcome(
      status: AppLaunchStatus.failed,
      message: 'Could not open APK installer: $err',
    );
  }
}
