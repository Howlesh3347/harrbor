import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// What an app on the server asks for before it opens.
enum AppSignInMode {
  both('Password and code'),
  password('Password only'),

  /// The app's own account, apart from Harrbor.
  own('Its own password');

  const AppSignInMode(this.label);

  final String label;

  static AppSignInMode parse(Object? raw) =>
      values.firstWhere((m) => m.name == raw, orElse: () => both);
}

@immutable
class AppSignIn {
  AppSignIn.fromJson(Map<String, dynamic> j)
      : app = '${j['app']}',
        name = '${j['name']}',
        mode = AppSignInMode.parse(j['mode']),
        choices = [
          for (final c in j['choices'] as List? ?? const []) AppSignInMode.parse(c),
        ],
        connected = j['connected'] != false,
        ownPassword = j['own_password'] as bool?,
        worked = j['worked'] == true;

  final String app;
  final String name;
  final AppSignInMode mode;
  final List<AppSignInMode> choices;

  /// False while the app still needs a key before Harrbor can sign in to it.
  final bool connected;

  /// Whether its own password also works. Null when it has none.
  final bool? ownPassword;

  /// True once somebody signed in to it with Harrbor.
  final bool worked;
}

@immutable
class AppSignIns {
  AppSignIns.fromJson(Map<String, dynamic> j)
      : apps = [
          for (final a in (j['apps'] as List? ?? const []).whereType<Map>())
            AppSignIn.fromJson(Map<String, dynamic>.from(a)),
        ],
        twoFactor = j['two_factor'] == true;

  final List<AppSignIn> apps;

  /// Whether codes are on at all, in Settings > Account.
  final bool twoFactor;
}

/// The shared sign-in of the server's apps. Errors are sentences to show.
extension AppSignInCalls on HarrborApiClient {
  Future<Map<String, dynamic>> _ask(String method, String path, [Map<String, Object?>? body]) async {
    try {
      return await signIn(method, path, body: body);
    } on HttpException catch (err) {
      throw AppSignInException(_words(err.message));
    } catch (_) {
      throw const AppSignInException('Your server did not answer. Try again.');
    }
  }

  static String _words(String raw) {
    final at = raw.indexOf('{');
    try {
      final detail = (jsonDecode(raw.substring(at)) as Map)['detail'];
      return '${detail is Map ? detail['message'] : detail}';
    } catch (_) {
      return 'That did not work. Try again.';
    }
  }

  Future<AppSignIns> appSignIns() async =>
      AppSignIns.fromJson(await _ask('GET', '/apps'));

  Future<AppSignIns> setAppSignIn(String app, AppSignInMode mode, {bool? ownPassword}) async =>
      AppSignIns.fromJson(await _ask('PUT', '/apps/${Uri.encodeComponent(app)}', {
        'mode': mode.name,
        if (ownPassword != null) 'own_password': ownPassword,
      }));

  Future<void> connectImmich(String key) => _ask('PUT', '/immich', {'key': key.trim()});

  /// A link that opens [page] without its sign-in page. Works once, for a
  /// minute.
  Future<Uri> entrance(Uri page) async {
    final url = Uri.parse('${(await _ask('POST', '/ticket', {'to': '$page'}))['url']}');
    if (url.scheme != 'https') throw const AppSignInException('Not a safe address.');
    return url;
  }
}

class AppSignInException implements Exception {
  const AppSignInException(this.message);

  final String message;

  @override
  String toString() => message;
}
