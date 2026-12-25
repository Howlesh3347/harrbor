import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

/// Shows messages from server apps on this device.
///
/// On Windows Harrbor asks the server itself while it is open, minimised too.
/// On Android the phone does it, so messages also arrive with Harrbor closed:
/// see `NoticeJob.kt`.
class NoticeWatcher {
  NoticeWatcher({
    required this.fetch,
    required this.show,
    required this.seenFile,
    this.every = const Duration(minutes: 5),
  });

  final Future<List<ServerNotice>> Function() fetch;
  final Future<void> Function(ServerNotice notice) show;

  /// Remembers up to when messages were shown on this device.
  final File? seenFile;
  final Duration every;

  Timer? _timer;
  bool _busy = false;

  /// More at once would be a wall of messages after a long time away.
  static const int most = 3;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(every, (_) => check());
    unawaited(check());
  }

  void dispose() => _timer?.cancel();

  Future<void> check() async {
    if (_busy) return;
    _busy = true;
    try {
      final notices = await fetch();
      final seen = await _seen();
      if (notices.isEmpty) {
        // From now on, everything is new.
        if (seen == null) await _remember('0');
        return;
      }
      final newest = notices
          .map((n) => n.at)
          .reduce((a, b) => a.compareTo(b) > 0 ? a : b);
      if (seen != null && newest.compareTo(seen) <= 0) return;
      // Remembered first: a message is better missed once than repeated.
      await _remember(newest);
      // The first time, what happened before is not news.
      if (seen == null) return;
      final fresh = notices.where((n) => n.at.compareTo(seen) > 0).take(most);
      for (final notice in fresh.toList().reversed) {
        await show(notice);
      }
    } catch (_) {
      // No connection. The next turn tries again.
    } finally {
      _busy = false;
    }
  }

  Future<String?> _seen() async {
    final file = seenFile;
    if (file == null || !await file.exists()) return null;
    try {
      return '${(jsonDecode(await file.readAsString()) as Map)['until']}';
    } catch (_) {
      return null;
    }
  }

  Future<void> _remember(String until) async {
    final file = seenFile;
    if (file == null) return;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({'until': until}));
  }
}

const MethodChannel _channel = MethodChannel('com.harrbor.harrbor_app/notices');

/// The system's own notifications.
class SystemNotices {
  const SystemNotices();

  /// Calls [open] with the app a tapped message came from.
  void onOpened(void Function(String app) open) {
    _channel.setMethodCallHandler((call) async {
      final app = '${call.arguments ?? ''}';
      if (call.method == 'opened' && app.isNotEmpty) open(app);
    });
  }

  /// The app whose message opened Harrbor, once. Null when it was opened in
  /// another way.
  Future<String?> takeOpened() => _ask<String>('takeOpened');

  /// Shows a Windows notification. False when Harrbor is in front, where its
  /// own message is better.
  Future<bool> show(ServerNotice notice) async =>
      await _ask<bool>('show', {
        'title': notice.title,
        'message': notice.message,
        'app': notice.app,
      }) ??
      false;

  /// Lets the phone look for messages, also while Harrbor is closed. Asks for
  /// permission the first time.
  Future<void> watchOnPhone() => _ask<void>('watch');

  Future<T?> _ask<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } catch (_) {
      return null;
    }
  }
}

File? noticesSeenFile() {
  final local = Platform.environment['LOCALAPPDATA'];
  if (!Platform.isWindows || local == null || local.isEmpty) return null;
  return File('$local\\Harrbor\\notices.json');
}
