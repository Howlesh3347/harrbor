import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'server_apps.dart';
import 'settings_store.dart';

/// Connection details for a self-hosted `harrbor-api` instance.
class HarrborServerConfig {
  const HarrborServerConfig({
    required this.baseUrl,
    this.apiToken = '',
  });

  final String baseUrl;
  final String apiToken;

  String get normalizedBaseUrl {
    final trimmed = baseUrl.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  bool get isConfigured => normalizedBaseUrl.startsWith('http');
}

/// Response returned from `GET /health`.
class HarrborApiHealth {
  const HarrborApiHealth({
    required this.ok,
    required this.version,
    required this.kvmRequired,
    required this.immichRequired,
    required this.dbOk,
    this.errorMessage,
  });

  final bool ok;
  final String version;
  final bool kvmRequired;
  final bool immichRequired;
  final bool dbOk;
  final String? errorMessage;

  factory HarrborApiHealth.failure(String message) {
    return HarrborApiHealth(
      ok: false,
      version: '',
      kvmRequired: false,
      immichRequired: false,
      dbOk: false,
      errorMessage: message,
    );
  }
}

/// Reactive controller holding the active `harrbor-api` session so all Layer 1
/// modules automatically switch between live server data and local fallback.
class HarrborConnectionController extends ChangeNotifier {
  HarrborConnectionController({
    HarrborServerConfig? initialConfig,
    HarrborApiHealth? initialHealth,
  })  : _config = initialConfig ??
            const HarrborServerConfig(baseUrl: 'https://api.harrbor.com'),
        _health = initialHealth;

  HarrborServerConfig _config;
  HarrborApiHealth? _health;

  /// The last answers of the server, for pages to start with. They then change
  /// in place instead of starting empty each time they open.
  final LastKnown lastKnown = LastKnown();

  HarrborServerConfig get config => _config;
  HarrborApiHealth? get health => _health;

  bool get isConnected =>
      _health?.ok == true && _config.isConfigured;

  HarrborApiClient? get client =>
      isConnected ? HarrborApiClient(config: _config) : null;

  Map<String, String> get authHeaders {
    final token = _config.apiToken.trim();
    if (token.isEmpty) return const {};
    return {HttpHeaders.authorizationHeader: 'Bearer $token'};
  }

  void updateConfig(HarrborServerConfig config, {HarrborApiHealth? health}) {
    _config = config;
    if (health != null) {
      _health = health;
    }
    notifyListeners();
  }

  void setHealth(HarrborApiHealth? health) {
    _health = health;
    notifyListeners();
  }

  void disconnect() {
    _health = null;
    lastKnown.clear();
    notifyListeners();
  }
}

/// Remembers one value per name, in memory only.
class LastKnown {
  final Map<String, Object> _values = {};

  T? get<T extends Object>(String name) => switch (_values[name]) {
        final T value => value,
        _ => null,
      };

  /// Returns [value], so it can be kept and used in one go.
  T keep<T extends Object>(String name, T value) {
    _values[name] = value;
    return value;
  }

  void clear() => _values.clear();
}

/// Lightweight HTTP client for `harrbor-api` using standard `dart:io`.
class HarrborApiClient {
  HarrborApiClient({
    required this.config,
    this.timeout = const Duration(seconds: 8),
    this.maxAttempts = 2,
  });

  final HarrborServerConfig config;
  final Duration timeout;
  final int maxAttempts;

  Uri _uri(String path) => Uri.parse('${config.normalizedBaseUrl}$path');

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, Object?>? body,
    bool includeAuth = true,
  }) async {
    final attempts = maxAttempts < 1 ? 1 : maxAttempts;
    for (var attempt = 1; attempt <= attempts; attempt++) {
      final client = HttpClient()..connectionTimeout = timeout;
      late final int statusCode;
      late final String raw;
      try {
        final request =
            await client.openUrl(method, _uri(path)).timeout(timeout);
        if (body != null) {
          request.headers.contentType = ContentType.json;
        }
        if (includeAuth && config.apiToken.trim().isNotEmpty) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer ${config.apiToken.trim()}',
          );
        }
        if (body != null) {
          request.add(utf8.encode(jsonEncode(body)));
        }
        final response = await request.close().timeout(timeout);
        raw = await response.transform(utf8.decoder).join().timeout(timeout);
        statusCode = response.statusCode;
      } on TimeoutException {
        if (attempt >= attempts) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } on SocketException {
        if (attempt >= attempts) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } on HandshakeException {
        if (attempt >= attempts) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } on HttpException {
        if (attempt >= attempts) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } finally {
        client.close(force: true);
      }

      if (statusCode < 200 || statusCode >= 300) {
        throw HttpException(
          'HTTP $statusCode: ${raw.isEmpty ? 'Request failed' : raw}',
          uri: _uri(path),
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw const FormatException('Expected JSON object response');
    }
    throw StateError('Unreachable');
  }

  /// Checks `GET /health` without requiring auth.
  Future<HarrborApiHealth> checkHealth() async {
    if (!config.isConfigured) {
      return HarrborApiHealth.failure('Enter a valid http:// or https:// URL.');
    }
    try {
      final json = await _requestJson('GET', '/health', includeAuth: false);
      return HarrborApiHealth(
        ok: json['ok'] == true,
        version: '${json['version'] ?? ''}',
        kvmRequired: json['kvm_required'] == true,
        immichRequired: json['immich_required'] == true,
        dbOk: json['db_ok'] == true,
      );
    } catch (err) {
      return HarrborApiHealth.failure(err.toString());
    }
  }

  /// Calls the server apps part of the API. Sent once and given time: starting
  /// an install twice would be worse than reporting a slow answer.
  Future<Map<String, dynamic>> serverApps(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) =>
      HarrborApiClient(
        config: config,
        timeout: Duration(seconds: method == 'GET' ? 20 : 60),
        maxAttempts: method == 'GET' ? 2 : 1,
      )._requestJson(method, '/api/v1/apps$path', body: body);

  /// The shared sign-in of the server apps, see `app_sign_in.dart`.
  Future<Map<String, dynamic>> signIn(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) =>
      HarrborApiClient(
        config: config,
        timeout: const Duration(seconds: 30),
        maxAttempts: method == 'GET' ? 2 : 1,
      )._requestJson(method, '/api/v1/sign-in$path', body: body);

  /// What Harrbor adds to the server apps, see `app_features.dart`.
  Future<Map<String, dynamic>> appFeatures(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) =>
      HarrborApiClient(
        config: config,
        timeout: const Duration(seconds: 20),
        maxAttempts: method == 'GET' ? 2 : 1,
      )._requestJson(method, '/api/v1/app-features$path', body: body);

  /// Messages from server apps, newest first.
  Future<List<ServerNotice>> notices() async {
    final json = await _requestJson('GET', '/api/v1/notices');
    return [
      for (final n in (json['notices'] as List? ?? const []).whereType<Map>())
        ServerNotice.fromJson(Map<String, dynamic>.from(n)),
    ];
  }

  /// Pulls the synced preference snapshot into [store].
  Future<void> pullSettingsInto(SettingsStore store) async {
    final json = await _requestJson('GET', '/api/v1/settings');
    store.importSnapshot(json);
  }

  /// Pushes the current preference snapshot from [store] to the server.
  Future<void> pushSettings(SettingsStore store) async {
    await _requestJson(
      'PUT',
      '/api/v1/settings',
      body: store.exportSnapshot(),
    );
  }

  /// Fetches live host telemetry JSON.
  Future<Map<String, dynamic>> fetchTelemetry() {
    return _requestJson('GET', '/api/v1/system/telemetry');
  }

  /// Fetches structured server logs.
  Future<List<Map<String, dynamic>>> fetchLogs({int limit = 50}) async {
    final json = await _requestJson('GET', '/api/v1/system/logs?limit=$limit');
    final raw = json['logs'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    return const [];
  }

  /// Fetches cached upstream Umbrel release/commit tracking entries.
  Future<List<Map<String, dynamic>>> fetchUmbrelReleases() async {
    final json = await _requestJson('GET', '/api/v1/system/umbrel-releases');
    final raw = json['releases'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    return const [];
  }

  /// Lists files inside `/Personal-Harrbor` or `/Work-Nextcloud`.
  Future<Map<String, dynamic>> listFiles(String logicalPath) {
    final encoded = Uri.encodeQueryComponent(logicalPath);
    return _requestJson('GET', '/api/v1/files/list?path=$encoded');
  }

  /// Creates a directory inside `/Personal-Harrbor`.
  Future<Map<String, dynamic>> createFolder(String logicalPath) {
    return _requestJson('POST', '/api/v1/files/mkdir', body: {'path': logicalPath});
  }

  /// Fetches Google Drive mount quota telemetry.
  Future<Map<String, dynamic>> fetchDriveQuota() {
    return _requestJson('GET', '/api/v1/files/quota');
  }

  /// Fetches indexed photo metadata from SQLite.
  Future<List<Map<String, dynamic>>> fetchPhotos() async {
    final json = await _requestJson('GET', '/api/v1/photos');
    final raw = json['photos'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    return const [];
  }

  String photoThumbUrl(String photoId) =>
      '${config.normalizedBaseUrl}/api/v1/photos/$photoId/thumb';

  String photoFileUrl(String photoId, {bool upscaled = false}) =>
      '${config.normalizedBaseUrl}/api/v1/photos/$photoId/file?variant=${upscaled ? 'upscaled' : 'original'}';

  /// Fetches cross-platform Foto Scale queue jobs.
  Future<List<Map<String, dynamic>>> fetchFotoJobs() async {
    final json = await _requestJson('GET', '/api/v1/fotosuper/jobs');
    final raw = json['jobs'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    return const [];
  }

  Future<Map<String, dynamic>> enqueueFotoJob({
    required String fileName,
    required String action,
    required String model,
    required String scale,
    String? dimensionsLabel,
  }) {
    return _requestJson(
      'POST',
      '/api/v1/fotosuper/jobs',
      body: {
        'file_name': fileName,
        'action': action,
        'model': model,
        'scale': scale,
        if (dimensionsLabel != null) 'dimensions_label': dimensionsLabel,
      },
    );
  }

  Future<Map<String, dynamic>> updateFotoJob(
    String jobId, {
    required String status,
    double? progress,
    String? errorMessage,
  }) {
    return _requestJson(
      'PATCH',
      '/api/v1/fotosuper/jobs/$jobId',
      body: {
        'status': status,
        if (progress != null) 'progress': progress,
        if (errorMessage != null) 'error_message': errorMessage,
      },
    );
  }

  Future<Map<String, dynamic>> clearCompletedFotoJobs() {
    return _requestJson('POST', '/api/v1/fotosuper/jobs/clear-completed');
  }

  // --- Password & Optional TOTP 2FA Auth ---

  Future<Map<String, dynamic>> fetchAuthStatus() {
    return _requestJson('GET', '/api/v1/auth/status', includeAuth: false);
  }

  Future<Map<String, dynamic>> setupPassword({
    required String password,
    String bootstrapToken = '',
    String deviceName = 'Harrbor',
  }) {
    return _requestJson(
      'POST',
      '/api/v1/auth/setup',
      includeAuth: true,
      body: {
        'password': password,
        'device_name': deviceName,
        if (bootstrapToken.trim().isNotEmpty)
          'bootstrap_token': bootstrapToken.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> loginWithPassword({
    required String password,
    String deviceName = 'Harrbor',
  }) {
    return _requestJson(
      'POST',
      '/api/v1/auth/login',
      includeAuth: false,
      body: {'password': password, 'device_name': deviceName},
    );
  }

  Future<Map<String, dynamic>> verifyTwoFactor({
    required String challengeId,
    required String code,
  }) {
    return _requestJson(
      'POST',
      '/api/v1/auth/verify-2fa',
      includeAuth: false,
      body: {'challenge_id': challengeId, 'code': code},
    );
  }

  Future<Map<String, dynamic>> enrollTwoFactor() {
    return _requestJson('POST', '/api/v1/auth/2fa/enroll');
  }

  Future<Map<String, dynamic>> enableTwoFactor(String code) {
    return _requestJson(
      'POST',
      '/api/v1/auth/2fa/enable',
      body: {'code': code},
    );
  }

  Future<Map<String, dynamic>> disableTwoFactor(String password, String code) {
    return _requestJson(
      'POST',
      '/api/v1/auth/2fa/disable',
      body: {'password': password, 'code': code},
    );
  }

  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) {
    return _requestJson(
      'POST',
      '/api/v1/auth/password',
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      },
    );
  }

  Future<List<Map<String, dynamic>>> fetchSessions() async {
    final json = await _requestJson('GET', '/api/v1/auth/sessions');
    final raw = json['sessions'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    return const [];
  }

  Future<Map<String, dynamic>> revokeSession(String sessionId) {
    return _requestJson('DELETE', '/api/v1/auth/sessions/$sessionId');
  }

  Future<Map<String, dynamic>> logout() {
    return _requestJson('POST', '/api/v1/auth/logout');
  }

  Future<Map<String, dynamic>> fetchBackupStatus() {
    return _requestJson('GET', '/api/v1/backups/status');
  }

  Future<Map<String, dynamic>> updateBackupConfig({
    required String targetName,
    required String providerType,
    required String schedule,
    required int keepDaily,
    required int keepWeekly,
    required int keepMonthly,
  }) {
    return _requestJson(
      'PUT',
      '/api/v1/backups/config',
      body: {
        'target_name': targetName,
        'provider_type': providerType,
        'schedule': schedule,
        'keep_daily': keepDaily,
        'keep_weekly': keepWeekly,
        'keep_monthly': keepMonthly,
      },
    );
  }

  Future<Map<String, dynamic>> triggerBackupNow() {
    return _requestJson('POST', '/api/v1/backups/run');
  }

  // ---------------------------------------------------------------- Files

  /// Headers to send with direct file URLs (images, video, PDF viewers).
  Map<String, String> get authHeaders => config.apiToken.trim().isEmpty
      ? const {}
      : {HttpHeaders.authorizationHeader: 'Bearer ${config.apiToken.trim()}'};

  Uri _filesUri(String endpoint, Map<String, String> query) => Uri.parse(
        '${config.normalizedBaseUrl}/api/v1/files/$endpoint',
      ).replace(queryParameters: query);

  /// Streams a file; supports HTTP Range for seeking.
  Uri fileDownloadUri(String logicalPath, {bool inline = true}) =>
      _filesUri('download', {'path': logicalPath, 'inline': '$inline'});

  /// Cached WebP thumbnail (images, video frames, PDF first pages).
  Uri fileThumbUri(String logicalPath, {int size = 256}) =>
      _filesUri('thumb', {'path': logicalPath, 'size': '$size'});

  /// Read-only PDF preview of an Office document.
  Uri filePreviewUri(String logicalPath) =>
      _filesUri('preview', {'path': logicalPath});

  String _q(String value) => Uri.encodeQueryComponent(value);

  Future<Map<String, dynamic>> statFile(String path) =>
      _requestJson('GET', '/api/v1/files/stat?path=${_q(path)}');

  Future<Map<String, dynamic>> readTextFile(String path) =>
      _requestJson('GET', '/api/v1/files/text?path=${_q(path)}');

  Future<Map<String, dynamic>> writeTextFile(
    String path,
    String text, {
    double? expectedModified,
  }) =>
      _requestJson('PUT', '/api/v1/files/text', body: {
        'path': path,
        'text': text,
        if (expectedModified != null) 'expected_modified': expectedModified,
      });

  Future<Map<String, dynamic>> renameFile(String path, String newName) =>
      _requestJson('POST', '/api/v1/files/rename',
          body: {'path': path, 'new_name': newName});

  Future<Map<String, dynamic>> moveFiles(List<String> paths, String destination) =>
      _requestJson('POST', '/api/v1/files/move',
          body: {'paths': paths, 'destination': destination});

  Future<Map<String, dynamic>> copyFiles(List<String> paths, String destination) =>
      _requestJson('POST', '/api/v1/files/copy',
          body: {'paths': paths, 'destination': destination});

  /// Moves items to Trash (kept 30 days). Returns `trashed: [{id, path}]`.
  Future<Map<String, dynamic>> deleteFiles(List<String> paths) =>
      _requestJson('POST', '/api/v1/files/delete', body: {'paths': paths});

  Future<Map<String, dynamic>> listTrash() =>
      _requestJson('GET', '/api/v1/files/trash');

  Future<Map<String, dynamic>> restoreFromTrash(List<String> ids) =>
      _requestJson('POST', '/api/v1/files/trash/restore', body: {'ids': ids});

  Future<Map<String, dynamic>> emptyTrash({List<String>? ids}) =>
      _requestJson('POST', '/api/v1/files/trash/empty',
          body: {if (ids != null) 'ids': ids});

  Future<Map<String, dynamic>> searchFiles(String query, {String? root}) =>
      _requestJson(
        'GET',
        '/api/v1/files/search?q=${_q(query)}${root == null ? '' : '&root=${_q(root)}'}',
      );

  Future<Map<String, dynamic>> listArchive(String path) =>
      _requestJson('GET', '/api/v1/files/archive?path=${_q(path)}');

  Future<Map<String, dynamic>> extractArchive(String path, String destination) =>
      _requestJson('POST', '/api/v1/files/archive/extract',
          body: {'path': path, 'destination': destination});

  /// Where a picture shared from the phone can go: Foto Scale and its albums.
  Future<Map<String, dynamic>> shareTargets() =>
      _requestJson('GET', '/api/v1/share');

  /// Hands a picture to Foto Scale. [choice] is one of those [shareTargets]
  /// names.
  /// Returns its number there, to follow it with [pictureNews].
  Future<int?> sharePicture(
    File file, {
    required String name,
    required String choice,
    String album = '',
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.openUrl(
        'POST',
        _uri('/api/v1/share/pictures?name=${_q(name)}'
            '&mode=${_q(choice)}&album=${_q(album)}'),
      );
      request.headers.contentType = ContentType.binary;
      request.contentLength = await file.length();
      authHeaders.forEach(request.headers.set);
      await request.addStream(file.openRead());
      final response = await request.close().timeout(const Duration(minutes: 5));
      final raw = await response.transform(utf8.decoder).join();
      if (response.statusCode != 201) {
        throw HttpException('HTTP ${response.statusCode}: $raw');
      }
      return ((jsonDecode(raw) as Map)['job'] as num?)?.toInt();
    } finally {
      client.close(force: true);
    }
  }

  /// How pictures are getting on in Foto Scale: number to state. `finished`
  /// means that it is in Immich, `gone` that Foto Scale knows it no more.
  Future<Map<int, String>> pictureNews(Iterable<int> ids) async {
    final json = await _requestJson('GET', '/api/v1/news/pictures?ids=${ids.join(',')}');
    return {
      for (final p in (json['pictures'] as List? ?? const []).whereType<Map>())
        (p['id'] as num).toInt(): '${p['state']}',
    };
  }

  /// Foto Scale's queue for the PC with Gigapixel.
  Future<Map<String, dynamic>> upscale(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) =>
      _requestJson(method, '/api/v1/upscale$path', body: body);

  /// The picture of a job taken from that queue.
  Future<void> upscalePicture(int job, File destination) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request =
          await client.getUrl(_uri('/api/v1/upscale/$job/picture')).timeout(timeout);
      authHeaders.forEach(request.headers.set);
      final response = await request.close().timeout(const Duration(minutes: 1));
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      await response.timeout(const Duration(minutes: 1)).pipe(destination.openWrite());
    } finally {
      client.close(force: true);
    }
  }

  /// Brings the finished picture back in pieces, and goes on where it stopped
  /// when the connection breaks.
  Future<void> upscaleResult(
    int job,
    File file, {
    int pieceSize = 16 * 1024 * 1024,
    int maxRetries = 5,
  }) async {
    final total = await file.length();
    final open = await file.open();
    try {
      var offset = 0;
      var retries = 0;
      while (true) {
        await open.setPosition(offset);
        final piece = await open.read(pieceSize);
        try {
          final now = await _putBytes(
            '/api/v1/upscale/$job/result?offset=$offset&total=$total',
            piece,
          );
          if (now['done'] == true) return;
          offset = (now['offset'] as num).toInt();
        } on HttpException {
          // The server gave a reason; asking again would not change it.
          rethrow;
        } on Exception {
          if (++retries > maxRetries) rethrow;
          await Future<void>.delayed(Duration(seconds: retries * 2));
        }
      }
    } finally {
      await open.close();
    }
  }

  /// Tells the server how smooth the opening animation was.
  Future<void> reportOpening(Map<String, Object?> numbers) =>
      _requestJson('POST', '/api/v1/app/opening', body: numbers);

  /// Uploads a file in 8 MB chunks. If the connection drops, it asks the
  /// server how much arrived and continues from there (up to [maxRetries]).
  Future<Map<String, dynamic>> uploadFile({
    required String folder,
    required String name,
    required int size,
    required Stream<List<int>> Function(int start) openRead,
    void Function(int sent, int total)? onProgress,
    int chunkSize = 8 * 1024 * 1024,
    int maxRetries = 8,
  }) async {
    final started = await _requestJson('POST', '/api/v1/files/uploads',
        body: {'folder': folder, 'name': name, 'size': size});
    final id = '${started['id']}';
    var offset = 0;
    var retries = 0;
    while (offset < size) {
      try {
        await for (final chunk in _chunked(openRead(offset), chunkSize)) {
          final res = await _putBytes('/api/v1/files/uploads/$id?offset=$offset', chunk);
          offset = (res['offset'] as num).toInt();
          onProgress?.call(offset, size);
        }
      } on Exception {
        if (++retries > maxRetries) rethrow;
        await Future<void>.delayed(Duration(seconds: retries * 2));
        final status = await _requestJson('GET', '/api/v1/files/uploads/$id');
        offset = (status['offset'] as num).toInt();
      }
    }
    return _requestJson('POST', '/api/v1/files/uploads/$id/complete');
  }

  Stream<List<int>> _chunked(Stream<List<int>> source, int size) async* {
    var buffer = BytesBuilder(copy: false);
    await for (final part in source) {
      buffer.add(part);
      while (buffer.length >= size) {
        final all = buffer.takeBytes();
        yield all.sublist(0, size);
        buffer = BytesBuilder(copy: false)..add(all.sublist(size));
      }
    }
    if (buffer.length > 0) yield buffer.takeBytes();
  }

  Future<Map<String, dynamic>> _putBytes(String path, List<int> bytes) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.openUrl('PUT', _uri(path)).timeout(timeout);
      request.headers.contentType = ContentType.binary;
      request.contentLength = bytes.length;
      authHeaders.forEach(request.headers.set);
      request.add(bytes);
      final response = await request.close().timeout(const Duration(minutes: 5));
      final raw = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}: $raw', uri: _uri(path));
      }
      return jsonDecode(raw) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads a file to [destination], reporting progress.
  Future<File> downloadFile(
    String logicalPath,
    File destination, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client
          .getUrl(fileDownloadUri(logicalPath, inline: false))
          .timeout(timeout);
      authHeaders.forEach(request.headers.set);
      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}',
            uri: fileDownloadUri(logicalPath));
      }
      await destination.parent.create(recursive: true);
      final tmp = File('${destination.path}.part');
      final sink = tmp.openWrite();
      var received = 0;
      final total = response.contentLength >= 0 ? response.contentLength : null;
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.close();
      return await tmp.rename(destination.path);
    } finally {
      client.close(force: true);
    }
  }

  // --- Remote Access (harrbor-mcp) Control Bridge ---

  Future<Map<String, dynamic>> fetchMcpStatus() {
    return _requestJson('GET', '/api/v1/mcp/status');
  }

  Future<Map<String, dynamic>> startMcpServer() {
    return _requestJson('POST', '/api/v1/mcp/start');
  }

  Future<Map<String, dynamic>> stopMcpServer() {
    return _requestJson('POST', '/api/v1/mcp/stop');
  }

  Future<Map<String, dynamic>> revokeAllMcpTokens() {
    return _requestJson('POST', '/api/v1/mcp/revoke-all');
  }

  Future<Map<String, dynamic>> createMcpConnectionToken({
    required String label,
    required int ttlHours,
  }) {
    return _requestJson(
      'POST',
      '/api/v1/mcp/tokens',
      body: {
        'label': label,
        'ttl_hours': ttlHours,
      },
    );
  }

  Future<Map<String, dynamic>> revokeMcpConnectionToken(String tokenId) {
    return _requestJson('DELETE', '/api/v1/mcp/tokens/$tokenId');
  }
}
