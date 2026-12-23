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
      'update_available': false,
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

  // Nothing else in these tests may reach a network.
  @override
  Future<Map<String, dynamic>> fetchTelemetry() async =>
      throw const HttpException('offline');
}
