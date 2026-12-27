import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'module_contract.dart';
import 'settings_store.dart';

/// An app running on your server, installed through Runtipi.
@immutable
class ServerApp {
  const ServerApp({
    required this.urn,
    required this.name,
    this.status = 'running',
    this.url = '',
    this.update = '',
  });

  factory ServerApp.fromJson(Map<String, dynamic> j) => ServerApp(
        urn: '${j['urn'] ?? ''}',
        name: '${j['name'] ?? ''}',
        status: '${j['status'] ?? ''}',
        url: '${j['url'] ?? ''}',
        update: '${j['update'] ?? ''}',
      );

  final String urn;
  final String name;
  final String status;

  /// Where it opens. Empty when the app has no page of its own.
  final String url;

  /// The newer version that can be installed. Empty when there is none.
  final String update;

  bool get isRunning => status == 'running';

  Map<String, Object?> toJson() =>
      {'urn': urn, 'name': name, 'status': status, 'url': url, 'update': update};
}

/// Server apps whose makers also have an Android app: app id to package name.
/// Only packages checked against the maker's own site.
const Map<String, String> kPhoneApps = {
  'immich': 'app.alextran.immich',
  'jellyfin': 'org.jellyfin.mobile',
  'nextcloud': 'com.nextcloud.client',
};

/// The Android package that belongs to a server app, or null.
String? phoneAppFor(String urn) => kPhoneApps[urn.split(':').first];

/// Google Play pages. Android opens them in the Play Store itself.
String playStorePage(String package) =>
    '${Uri.https('play.google.com', '/store/apps/details', {'id': package})}';
String playStoreSearch(String words) =>
    '${Uri.https('play.google.com', '/store/search', {'q': words, 'c': 'apps'})}';

/// A message from an app on the server, such as a price alert.
@immutable
class ServerNotice {
  const ServerNotice({
    required this.id,
    required this.app,
    required this.title,
    required this.message,
    required this.at,
  });

  factory ServerNotice.fromJson(Map<String, dynamic> j) => ServerNotice(
        id: '${j['id'] ?? ''}',
        app: '${j['app'] ?? ''}',
        title: '${j['title'] ?? ''}',
        message: '${j['message'] ?? ''}',
        at: '${j['at'] ?? ''}',
      );

  final String id;

  /// The app it came from, as in [ServerApp.urn].
  final String app;
  final String title;
  final String message;

  /// When, in a fixed form that sorts as text.
  final String at;
}

/// One app that can be installed.
@immutable
class ServerAppListing {
  const ServerAppListing({
    required this.urn,
    required this.name,
    this.summary = '',
    this.compatible = true,
  });

  final String urn;
  final String name;
  final String summary;
  final bool compatible;
}

/// A question an app asks before it is installed.
@immutable
class ServerAppField {
  const ServerAppField({
    required this.id,
    required this.label,
    this.type = 'text',
    this.hint = '',
    this.isRequired = false,
    this.initial,
    this.options = const {},
  });

  factory ServerAppField.fromJson(Map<String, dynamic> j) => ServerAppField(
        id: '${j['id']}',
        label: '${j['label']}',
        type: '${j['type']}',
        hint: '${j['hint'] ?? ''}'.isNotEmpty
            ? '${j['hint']}'
            : '${j['placeholder'] ?? ''}',
        isRequired: j['required'] == true,
        initial: j['default'],
        options: {
          for (final o in (j['options'] as List? ?? const []).whereType<Map>())
            '${o['value']}': '${o['label']}',
        },
      );

  final String id;
  final String label;
  final String type;
  final String hint;
  final bool isRequired;
  final Object? initial;

  /// Value to label, for a fixed choice.
  final Map<String, String> options;
}

@immutable
class ServerAppDetails {
  ServerAppDetails.fromJson(Map<String, dynamic> j)
      : urn = '${j['urn']}',
        name = '${j['name']}',
        summary = '${j['summary'] ?? ''}',
        version = '${j['version'] ?? ''}',
        author = '${j['author'] ?? ''}',
        compatible = j['compatible'] != false,
        hasAddress = j['has_address'] == true,
        address = '${j['address'] ?? ''}',
        domain = '${j['domain'] ?? ''}',
        mustProtect = j['must_protect'] == true,
        description = '${j['description'] ?? ''}',
        website = '${j['website'] ?? ''}',
        updateAvailable = j['update_available'] == true,
        newVersion = '${j['new_version'] ?? ''}',
        fields = [
          for (final f in (j['fields'] as List? ?? const []).whereType<Map>())
            ServerAppField.fromJson(Map<String, dynamic>.from(f)),
        ];

  final String urn;
  final String name;
  final String summary;
  final String version;
  final String author;
  final bool compatible;
  final bool hasAddress;

  /// Suggested first part of its address: the app's own name.
  final String address;
  final String domain;
  /// True for an app with no sign-in of its own.
  final bool mustProtect;

  /// Markdown, as its makers wrote it.
  final String description;
  final String website;
  final bool updateAvailable;
  final String newVersion;
  final List<ServerAppField> fields;
}

/// Something went wrong, in words for the person using the app.
class ServerAppsException implements Exception {
  const ServerAppsException(this.message, {this.code = 'failed'});

  final String message;
  final String code;

  @override
  String toString() => message;
}

/// Whether Harrbor can manage the server's apps right now.
enum ServerAppsLink { unknown, connected, signedOut, notConnected, keyRejected, offline }

/// Apps installed on the server, and everything you can do with them.
///
/// The last known list is kept in the synced settings, so the home screen has
/// its apps before the server has answered.
class ServerAppsStore extends ChangeNotifier {
  ServerAppsStore({
    required this.settings,
    required this.connection,
    this.pollEvery = const Duration(seconds: 2),
  }) {
    settings.addListener(notifyListeners);
  }

  static const String settingsKey = 'apps.server';

  final SettingsStore settings;
  final HarrborConnectionController connection;
  final Duration pollEvery;

  ServerAppsLink _link = ServerAppsLink.unknown;
  ServerAppsLink get link => _link;

  String _problem = '';

  /// Why [link] is not connected, in words. Empty when all is well.
  String get problem => _problem;

  final Map<String, String> _busy = {};
  bool _disposed = false;

  /// What is happening to an app right now, such as "Installing". Null when
  /// nothing is.
  String? busyWith(String urn) => _busy[urn];

  /// Apps being installed that are not in [apps] yet, by name.
  Map<String, String> get installing => {
        for (final e in _names.entries)
          if (_busy.containsKey(e.key) && !apps.any((a) => a.urn == e.key))
            e.key: e.value,
      };
  final Map<String, String> _names = {};

  List<ServerApp> get apps {
    final raw = settings.resolve<String>(
      settingsKey,
      device: DeviceKind.desktop,
      fallback: '',
    );
    if (raw.isEmpty) return const [];
    try {
      return [
        for (final m in (jsonDecode(raw) as List).whereType<Map>())
          ServerApp.fromJson(Map<String, dynamic>.from(m)),
      ].where((a) => a.urn.isNotEmpty && a.name.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  ServerApp? byUrn(String urn) {
    for (final a in apps) {
      if (a.urn == urn) return a;
    }
    return null;
  }

  Uri logoUri(String urn) => Uri.parse(
        '${connection.config.normalizedBaseUrl}/api/v1/apps/$urn/logo',
      );

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  void _setLink(ServerAppsLink link, [String problem = '']) {
    if (_link == link && _problem == problem) return;
    _link = link;
    _problem = problem;
    notifyListeners();
  }

  Future<Map<String, dynamic>> _call(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final client = connection.client;
    if (client == null) {
      _setLink(ServerAppsLink.signedOut);
      throw const ServerAppsException('Sign in to Harrbor first.', code: 'signed_out');
    }
    try {
      return await client.serverApps(method, path, body: body);
    } on HttpException catch (err) {
      final problem = _explain(err.message);
      switch (problem.code) {
        case 'not_connected':
          _setLink(ServerAppsLink.notConnected);
        case 'key_rejected':
          _setLink(ServerAppsLink.keyRejected, problem.message);
        case 'offline':
          _setLink(ServerAppsLink.offline, problem.message);
      }
      throw problem;
    } catch (_) {
      throw const ServerAppsException(
        'Your server did not answer. Check the connection and try again.',
        code: 'offline',
      );
    }
  }

  static ServerAppsException _explain(String raw) {
    final at = raw.indexOf('{');
    if (at >= 0) {
      try {
        final detail = (jsonDecode(raw.substring(at)) as Map)['detail'];
        if (detail is Map) {
          return ServerAppsException('${detail['message']}', code: '${detail['code']}');
        }
      } catch (_) {
        // Not one of our answers.
      }
    }
    return raw.startsWith('HTTP 404')
        ? const ServerAppsException('Your server needs an update for this.')
        : const ServerAppsException('That did not work. Try again.');
  }

  /// Reads the installed apps again. Never throws.
  Future<void> refresh() async {
    try {
      final json = await _call('GET', '');
      final list = [
        for (final m in (json['apps'] as List? ?? const []).whereType<Map>())
          ServerApp.fromJson(Map<String, dynamic>.from(m)),
      ];
      final next = jsonEncode([for (final a in list) a.toJson()]);
      final now = jsonEncode([for (final a in apps) a.toJson()]);
      // Every change is synced to the other devices, so only real ones count.
      if (next != now) settings.setShared<String>(settingsKey, next);
      _setLink(ServerAppsLink.connected);
    } on ServerAppsException {
      // [link] and [problem] say what is wrong.
    }
  }

  Future<void> connect(String key) async {
    await _call('PUT', '/connection', {'key': key.trim()});
    await refresh();
  }

  Future<void> disconnect() async {
    await _call('DELETE', '/connection');
    settings.setShared<String>(settingsKey, '');
    _setLink(ServerAppsLink.notConnected);
  }

  Future<({List<ServerAppListing> apps, String cursor})> search(
    String query, {
    String cursor = '',
    String category = '',
  }) async {
    final q = Uri.encodeQueryComponent(query);
    final c = Uri.encodeQueryComponent(cursor);
    final json = await _call('GET', '/search?q=$q&cursor=$c&category=$category');
    return (
      apps: [
        for (final m in (json['apps'] as List? ?? const []).whereType<Map>())
          ServerAppListing(
            urn: '${m['urn']}',
            name: '${m['name']}',
            summary: '${m['summary'] ?? ''}',
            compatible: m['compatible'] != false,
          ),
      ],
      cursor: '${json['cursor'] ?? ''}',
    );
  }

  Future<ServerAppDetails> details(String urn) async =>
      ServerAppDetails.fromJson(await _call('GET', '/$urn'));

  /// Installs an app and finishes when it is ready.
  Future<void> install(
    ServerAppDetails app, {
    required String address,
    required bool protect,
    required Map<String, Object?> values,
  }) {
    _names[app.urn] = app.name;
    return _run(app.urn, 'Installing', '/${app.urn}/install', {
      'address': address,
      'protect': protect,
      'values': values,
    });
  }

  static const Map<String, String> actions = {
    'start': 'Starting',
    'stop': 'Stopping',
    'restart': 'Restarting',
    'update': 'Updating',
    'uninstall': 'Removing',
  };

  Future<void> act(String urn, String action) =>
      _run(urn, actions[action]!, '/$urn/$action', const {});

  Future<void> _run(
    String urn,
    String label,
    String path,
    Map<String, Object?> body,
  ) async {
    if (_busy.containsKey(urn)) return;
    _busy[urn] = label;
    notifyListeners();
    try {
      final started = await _call('POST', path, body);
      await _finished('${started['operation']}');
    } finally {
      _busy.remove(urn);
      await refresh();
      notifyListeners();
    }
  }

  Future<void> _finished(String operation) async {
    var misses = 0;
    while (!_disposed) {
      await Future<void>.delayed(pollEvery);
      final Map<String, dynamic> now;
      try {
        now = await _call('GET', '/operations/$operation');
        misses = 0;
      } on ServerAppsException {
        // A dropped connection does not stop the work on the server.
        if (++misses >= 5) rethrow;
        continue;
      }
      switch (now['status']) {
        case 'succeeded':
          return;
        case 'failed' || 'cancelled' || 'unknown':
          final message = '${now['message'] ?? ''}';
          throw ServerAppsException(
            message.isEmpty ? 'It did not finish. Try again.' : message,
          );
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    settings.removeListener(notifyListeners);
    super.dispose();
  }
}
