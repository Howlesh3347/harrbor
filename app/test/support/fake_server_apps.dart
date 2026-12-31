import 'dart:convert';
import 'dart:io';

import 'package:harrbor_core/harrbor_core.dart';

/// A server with Runtipi on it, kept in memory.
class FakeServerApps {
  FakeServerApps({this.connected = true});

  bool connected;
  final List<Map<String, Object?>> installed = [
    {
      'urn': 'notes:shop',
      'name': 'Notes',
      'status': 'running',
      'url': 'https://notes.example.com',
    },
    {'urn': 'music:shop', 'name': 'Music', 'status': 'stopped', 'url': 'https://music.example.com'},
  ];
  final List<String> calls = [];
  Map<String, Object?>? lastBody;

  /// Statuses the next task goes through.
  List<String> task = ['succeeded'];
  String taskMessage = '';

  /// The shared sign-in: what each app asks for.
  final Map<String, Map<String, Object?>> signIns = {
    'foto-scale': {'name': 'Foto Scale', 'mode': 'both', 'choices': ['both', 'password']},
    'immich': {
      'name': 'Immich',
      'mode': 'own',
      'choices': ['both', 'password', 'own'],
      'connected': false,
      'own_password': true,
      'worked': false,
    },
    'runtipi': {'name': 'Runtipi', 'mode': 'both', 'choices': ['both']},
  };
  bool codes = true;

  /// Foto Scale, for pictures shared from the phone.
  Map<String, dynamic> shareTargets = {
    'ready': true,
    'problem': '',
    'choices': [
      {'id': 'save', 'title': 'Save', 'about': 'As it is'},
      {'id': 'upscale', 'title': 'Upscale', 'about': 'Keeps the full file', 'to': 'Automation'},
      {'id': 'upscale_reduce', 'title': 'Upscale and reduce size', 'to': 'Automation'},
    ],
    'albums': [
      {'id': 'a1', 'name': 'Trips'},
    ],
  };
  bool shareFails = false;
  final List<String> pictures = [];

  /// What Harrbor adds to Immich, and whether it is on. Null: an older server.
  Map<String, bool>? features;

  Map<String, dynamic> answerFeatures(String method, String path, Map<String, Object?>? body) {
    calls.add('$method app-features$path');
    if (body != null) lastBody = body;
    if (features == null) throw const HttpException('HTTP 404');
    if (method == 'PUT') features![path.split('/').last] = body!['on'] == true;
    final app = {
      'app': 'immich',
      'name': 'Immich',
      'note': '',
      'features': [
        for (final e in features!.entries)
          {'id': e.key, 'title': 'Feature ${e.key}', 'about': 'What it does.', 'on': e.value, 'ready': true},
      ],
    };
    return method == 'PUT' ? {'app': app} : {'apps': [app]};
  }

  Map<String, dynamic> answerSignIn(String method, String path, Map<String, Object?>? body) {
    calls.add('$method sign-in$path');
    if (body != null) lastBody = body;
    if (path == '/ticket') {
      return {'url': 'https://api.example.com/sign-in/enter?ticket=1'};
    }
    if (path == '/immich') {
      if (body!['key'] != 'good') {
        throw const HttpException('HTTP 409: {"detail":"Immich did not accept this key."}');
      }
      signIns['immich']!['connected'] = true;
      return {};
    }
    if (method == 'PUT') {
      signIns[path.split('/').last]!.addAll(body!);
    }
    return {
      'two_factor': codes,
      'apps': [
        for (final e in signIns.entries) {'app': e.key, ...e.value},
      ],
    };
  }

  late final HarrborConnectionController connection = _Connection(this);

  Never _refuse(int status, String code, String message) => throw HttpException(
        'HTTP $status: ${jsonEncode({
              'detail': {'code': code, 'message': message},
            })}',
      );

  Map<String, dynamic> answer(String method, String path, Map<String, Object?>? body) {
    calls.add('$method $path');
    if (body != null) lastBody = body;
    if (path == '/connection') {
      if (method == 'DELETE') connected = false;
      if (method == 'PUT') {
        if (body!['key'] != 'good') _refuse(400, 'invalid', 'That is not a Runtipi access key.');
        connected = true;
      }
      return {'connected': connected};
    }
    if (!connected) _refuse(409, 'not_connected', 'Connect Runtipi first.');
    if (path == '') return {'apps': installed};
    if (path.startsWith('/search')) {
      return {
        'apps': [
          {'urn': 'notes:shop', 'name': 'Notes', 'summary': 'Write things down', 'compatible': true},
          {'urn': 'photos:shop', 'name': 'Photos', 'summary': 'Your pictures, on your own server', 'compatible': true},
          {'urn': 'old:shop', 'name': 'Old', 'summary': 'Needs something newer', 'compatible': false},
        ],
        'cursor': '',
      };
    }
    if (path.startsWith('/operations/')) {
      final status = task.length > 1 ? task.removeAt(0) : task.first;
      return {'status': status, 'message': taskMessage};
    }
    if (method == 'POST') {
      if (path == '/photos:shop/install') {
        installed.add({
          'urn': 'photos:shop',
          'name': 'Photos',
          'status': 'running',
          'url': 'https://${body!['address']}.example.com',
        });
      }
      if (path == '/notes:shop/uninstall') {
        installed.removeWhere((a) => a['urn'] == 'notes:shop');
      }
      return {'operation': '1'};
    }
    return {
      'urn': path.substring(1),
      'name': switch (path) {
        '/notes:shop' => 'Notes',
        '/old:shop' => 'Old',
        _ => 'Photos',
      },
      'compatible': path != '/old:shop',
      'must_protect': path == '/notes:shop',
      'description': '# About\n\nKeeps things on *your* server.\n\n![x](https://example.com/x.png)',
      'author': 'Someone',
      'version': '2.0',
      'summary': 'Your pictures, on your own server',
      'has_address': true,
      'address': 'photos',
      'domain': 'example.com',
      'update_available': installed.any(
        (a) => a['urn'] == path.substring(1) && '${a['update'] ?? ''}'.isNotEmpty,
      ),
      'new_version': installed
              .where((a) => a['urn'] == path.substring(1))
              .firstOrNull?['update'] ??
          '',
      'fields': [
        {'id': 'MAIL', 'label': 'Email', 'type': 'email', 'required': true},
        {'id': 'DARK', 'label': 'Dark look', 'type': 'boolean', 'default': true},
        {
          'id': 'SIZE',
          'label': 'Size',
          'type': 'text',
          'default': 'm',
          'options': [
            {'value': 's', 'label': 'Small'},
            {'value': 'm', 'label': 'Medium'},
          ],
        },
      ],
    };
  }
}

class _Connection extends HarrborConnectionController {
  _Connection(this.fake)
      : super(initialHealth: const HarrborApiHealth(
          ok: true,
          version: '1',
          kvmRequired: false,
          immichRequired: false,
          dbOk: true,
        ));

  final FakeServerApps fake;

  @override
  HarrborApiClient? get client => isConnected ? _Client(fake, config) : null;
}

class _Client extends HarrborApiClient {
  _Client(this.fake, HarrborServerConfig config) : super(config: config);

  final FakeServerApps fake;

  @override
  Future<Map<String, dynamic>> serverApps(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async =>
      fake.answer(method, path, body);

  @override
  Future<Map<String, dynamic>> signIn(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async =>
      fake.answerSignIn(method, path, body);

  @override
  Future<Map<String, dynamic>> appFeatures(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async =>
      fake.answerFeatures(method, path, body);

  @override
  Future<Map<String, dynamic>> shareTargets() async => fake.shareTargets;

  @override
  Future<int?> sharePicture(
    File file, {
    required String name,
    required String choice,
    String album = '',
  }) async {
    if (fake.shareFails) throw const HttpException('HTTP 503');
    fake.pictures.add('$name $choice $album');
    return fake.pictures.length;
  }

  // Nothing else in these tests may reach a network.
  @override
  Future<Map<String, dynamic>> fetchTelemetry() async =>
      throw const HttpException('offline');
}
