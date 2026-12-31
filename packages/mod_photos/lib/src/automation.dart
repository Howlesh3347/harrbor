import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'server_calls.dart';

enum WorkView {
  todo('To do', 'Nothing to do'),
  finished('Finished', 'Nothing finished yet'),
  failed('Failed', 'Nothing failed');

  const WorkView(this.label, this.nothing);

  final String label;
  final String nothing;
}

enum WorkStepState { todo, now, done, bad }

/// A picture that is upscaled or made smaller, and how far it is.
@immutable
class WorkJob {
  WorkJob.fromJson(Map<String, Object?> j)
      : id = j['id']! as int,
        name = '${j['name'] ?? ''}',
        state = '${j['state']}',
        mode = '${j['mode']}',
        label = '${j['label'] ?? ''}',
        album = '${j['album'] ?? ''}',
        note = '${j['note'] ?? ''}',
        error = '${j['error'] ?? ''}',
        hasThumb = j['thumb'] == true,
        _wasRead = j['read'] == true,
        _inQueue = j['queued_there'] == true,
        _from = (j['from_mb'] as num?)?.toDouble(),
        _to = (j['to_mb'] as num?)?.toDouble(),
        picture = '${j['picture'] ?? ''}';

  final int id;
  final String name;
  final String state;
  final String mode;

  /// What is done with it, in words.
  final String label;
  final String album;
  final String note;
  final String error;
  final bool hasThumb;
  final bool _wasRead;

  /// Waiting inside Gigapixel.
  final bool _inQueue;
  final double? _from;
  final double? _to;

  /// Its place in the library, or empty.
  final String picture;

  bool get failed => state == 'failed';

  static const _steps = {
    'upscale': ['save', 'upscale', 'finish'],
    'upscale_reduce': ['save', 'upscale', 'reduce', 'finish'],
    'reduce': ['read', 'reduce', 'finish'],
  };
  // To do, now, done, bad.
  static const _words = {
    'save': ['Save', 'Saving', 'Saved', 'Not saved'],
    'read': ['Read', 'Reading', 'Read', 'Not read'],
    'upscale': ['Upscale', 'Upscaling', 'Upscaled', 'Not upscaled'],
    'reduce': ['Reduce size', 'Reducing size', 'Reduced', 'Not reduced'],
    'finish': ['Finish', 'Finishing', 'Finished', 'Not finished'],
  };

  /// Every step says what is true now.
  List<({String text, WorkStepState state})> get steps {
    final names = _steps[mode] ?? const ['save'];
    final int at;
    if (failed) {
      // At the first step (never read), at Gigapixel, or while finishing.
      at = !_wasRead ? 0 : (_to != null ? names.indexOf('finish') : 1).clamp(0, names.length - 1);
    } else if (state == 'finished') {
      at = names.length;
    } else if (state == 'upscaled' && _to == null && names.contains('reduce')) {
      at = names.indexOf('reduce');
    } else {
      at = names
          .indexOf(
            const {'waiting': 'upscale', 'upscaling': 'upscale', 'upscaled': 'finish'}[state] ??
                names.first,
          )
          .clamp(0, names.length - 1);
    }
    return [
      for (final (n, name) in names.indexed)
        () {
          final step = n < at
              ? WorkStepState.done
              : n > at
                  ? WorkStepState.todo
                  : failed
                      ? WorkStepState.bad
                      : WorkStepState.now;
          var text = _words[name]![step.index];
          if (name == 'upscale' && step == WorkStepState.now) {
            if (state == 'waiting') text = 'Waiting to upscale';
            if (_inQueue) text = "In Gigapixel's queue";
          }
          if (name == 'reduce' && step == WorkStepState.done) {
            if (_to case final to?) {
              final from = _from == null ? '' : 'from ${_from.toStringAsFixed(1)} MB ';
              text = 'Reduced ${from}to ${to.toStringAsFixed(1)} MB';
            } else if (note.startsWith('Already small')) {
              text = 'Already small';
            }
          }
          return (text: text, state: step);
        }(),
    ];
  }
}

@immutable
class WorkStatus {
  WorkStatus.fromJson(Map<String, Object?> j)
      : view = WorkView.values.byName('${j['view']}'),
        page = j['page']! as int,
        pages = j['pages']! as int,
        paused = j['paused'] == true,
        counts = {
          for (final v in WorkView.values) v: (j['counts']! as Map)[v.name] as int? ?? 0,
        },
        waiting = (j['counts']! as Map)['waiting'] as int? ?? 0,
        pcHere = (j['pc']! as Map)['here'] == true,
        pcSeen = (j['pc']! as Map)['seen'] as int? ?? 0,
        pcProblem = '${(j['pc']! as Map)['problem'] ?? ''}',
        jobs = [
          for (final one in j['jobs']! as List) WorkJob.fromJson(one as Map<String, Object?>),
        ];

  final WorkView view;
  final int page;
  final int pages;
  final bool paused;
  final Map<WorkView, int> counts;

  /// For Gigapixel on the PC.
  final int waiting;
  final bool pcHere;

  /// Seconds since 1970, or 0.
  final int pcSeen;
  final String pcProblem;
  final List<WorkJob> jobs;
}

/// "Whatever is put in this album".
typedef WorkRule = ({String id, String albumName, String label});

typedef WorkSettings = ({Map<String, Object?> values, List<String> models, List<int> factors});

/// Upscaling and making smaller, by itself. The only thing Photos knows about it.
abstract class Automation {
  Future<WorkStatus> status(WorkView view, int page);
  Future<List<({DateTime at, String text})>> events(int job);
  ImageProvider thumb(int job);
  Future<void> retry(int job);
  Future<void> remove(int job);

  /// A picture or post on the web. [mode] is empty for only adding it.
  Future<void> addLink(String url, {String mode = '', String album = ''});
  Future<WorkSettings> settings();
  Future<WorkSettings> change(Map<String, Object?> values);
  Future<List<WorkRule>> rules();
  Future<List<WorkRule>> addRule(String album, String mode);
  Future<List<WorkRule>> removeRule(String rule);

  /// The browser extension: "chrome" or "firefox".
  Future<void> extension(String kind, File to);

  /// What the extension asks for once, to belong to this server.
  Future<String> connection();
}

class ServerAutomation implements Automation {
  ServerAutomation(this._server);

  final ServerCalls _server;

  Future<Map<String, Object?>> _ask(String path, [String method = 'GET', Map<String, Object?>? body]) =>
      _server.json('automation$path', method: method, body: body);

  @override
  Future<WorkStatus> status(WorkView view, int page) async =>
      WorkStatus.fromJson(await _ask('?view=${view.name}&page=$page'));

  @override
  Future<List<({DateTime at, String text})>> events(int job) async => [
        for (final e in ((await _ask('/jobs/$job'))['events']! as List).cast<Map<String, Object?>>())
          (at: DateTime.fromMillisecondsSinceEpoch((e['at']! as int) * 1000), text: '${e['text']}'),
      ];

  @override
  ImageProvider thumb(int job) => NetworkImage(
        '${_server.connection.config.normalizedBaseUrl}/api/v1/automation/jobs/$job/thumb',
        headers: _server.connection.authHeaders,
      );

  @override
  Future<void> retry(int job) => _ask('/jobs/$job/retry', 'POST');

  @override
  Future<void> remove(int job) => _ask('/jobs/$job', 'DELETE');

  @override
  Future<void> addLink(String url, {String mode = '', String album = ''}) =>
      _ask('/links', 'POST', {'url': url, 'mode': mode.isEmpty ? 'save' : mode, 'album': album});

  static WorkSettings _settings(Map<String, Object?> j) => (
        values: j['settings']! as Map<String, Object?>,
        models: (j['models']! as List).cast<String>(),
        factors: (j['factors']! as List).cast<int>(),
      );

  @override
  Future<WorkSettings> settings() async => _settings(await _ask('/settings'));

  @override
  Future<WorkSettings> change(Map<String, Object?> values) async =>
      _settings(await _ask('/settings', 'PUT', values));

  static List<WorkRule> _rules(Map<String, Object?> j) => [
        for (final r in (j['rules']! as List).cast<Map<String, Object?>>())
          (id: '${r['id']}', albumName: '${r['name']}', label: '${r['label']}'),
      ];

  @override
  Future<List<WorkRule>> rules() async => _rules(await _ask('/rules'));

  @override
  Future<List<WorkRule>> addRule(String album, String mode) async =>
      _rules(await _ask('/rules', 'POST', {'album': album, 'mode': mode}));

  @override
  Future<List<WorkRule>> removeRule(String rule) async => _rules(await _ask('/rules/$rule', 'DELETE'));

  @override
  Future<void> extension(String kind, File to) async {
    final response = await _server.open('automation/extension/$kind');
    await to.writeAsBytes(await ServerCalls.bytes(response));
  }

  @override
  Future<String> connection() async => '${(await _ask('/connection'))['code']}';
}
