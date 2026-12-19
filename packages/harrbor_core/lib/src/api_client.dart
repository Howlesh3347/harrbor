import 'dart:convert';
import 'dart:io';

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

/// Lightweight HTTP client for `harrbor-api` using standard `dart:io`.
class HarrborApiClient {
  HarrborApiClient({
    required this.config,
    this.timeout = const Duration(seconds: 6),
  });

  final HarrborServerConfig config;
  final Duration timeout;

  Uri _uri(String path) => Uri.parse('${config.normalizedBaseUrl}$path');

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, Object?>? body,
    bool includeAuth = true,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.openUrl(method, _uri(path)).timeout(timeout);
      request.headers.contentType = ContentType.json;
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
      final raw = await response.transform(utf8.decoder).join().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'HTTP ${response.statusCode}: ${raw.isEmpty ? 'Request failed' : raw}',
          uri: _uri(path),
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw const FormatException('Expected JSON object response');
    } finally {
      client.close(force: true);
    }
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

  /// Fetches cached upstream Umbrel release/commit tracking entries.
  Future<Map<String, dynamic>> fetchUmbrelReleases() {
    return _requestJson('GET', '/api/v1/system/umbrel-releases');
  }
}
