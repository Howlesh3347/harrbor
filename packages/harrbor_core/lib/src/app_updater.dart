import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Compares two semantic versions (ignoring a leading `v` and `+build`).
///
/// A test build such as `0.10.0-beta.2` is newer than `0.10.0-beta.1` and older
/// than the finished `0.10.0`.
///
/// Returns `< 0` when [a] < [b], `0` when equal, and `> 0` when [a] > [b].
int compareSemVer(String a, String b) {
  (List<int>, List<String>) parse(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }
    cleaned = cleaned.split('+').first;
    final dash = cleaned.indexOf('-');
    final pre = dash < 0 ? '' : cleaned.substring(dash + 1);
    final parts = (dash < 0 ? cleaned : cleaned.substring(0, dash)).split('.');
    return (
      List<int>.generate(
        3,
        (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
      ),
      pre.isEmpty ? const [] : pre.split('.'),
    );
  }

  final (na, pa) = parse(a);
  final (nb, pb) = parse(b);
  for (var i = 0; i < 3; i++) {
    if (na[i] != nb[i]) return na[i].compareTo(nb[i]);
  }
  if (pa.isEmpty || pb.isEmpty) {
    if (pa.isEmpty && pb.isEmpty) return 0;
    return pa.isEmpty ? 1 : -1;
  }
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final x = int.tryParse(pa[i]);
    final y = int.tryParse(pb[i]);
    final c = x != null && y != null ? x.compareTo(y) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

/// Metadata parsed from a GitHub Release payload.
class HarrborAppRelease {
  const HarrborAppRelease({
    required this.tagName,
    required this.version,
    required this.releaseNotes,
    required this.htmlUrl,
    this.windowsAssetUrl,
    this.androidAssetUrl,
    this.checksumsUrl,
    this.isTestBuild = false,
    this.publishedAt,
  });

  final String tagName;
  final String version;
  final String releaseNotes;
  final String htmlUrl;
  final String? windowsAssetUrl;
  final String? androidAssetUrl;

  /// SHA256SUMS.txt published with the release, if any.
  final String? checksumsUrl;
  final bool isTestBuild;
  final DateTime? publishedAt;

  factory HarrborAppRelease.fromGitHubJson(Map<String, dynamic> json) {
    final tag = '${json['tag_name'] ?? ''}'.trim();
    final version = tag.startsWith('v') || tag.startsWith('V')
        ? tag.substring(1)
        : tag;
    String? windowsUrl;
    String? androidUrl;
    String? checksumsUrl;
    final rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final item in rawAssets) {
        if (item is! Map) continue;
        final name = '${item['name'] ?? ''}'.toLowerCase();
        final url = '${item['browser_download_url'] ?? ''}'.trim();
        if (url.isEmpty) continue;
        if (name == 'sha256sums.txt') {
          checksumsUrl = url;
        } else if (windowsUrl == null &&
            name.endsWith('.zip') &&
            name.contains('windows')) {
          windowsUrl = url;
        } else if (androidUrl == null &&
            name.endsWith('.apk') &&
            name.contains('android')) {
          androidUrl = url;
        }
      }
      // Fallback: match purely by extension if asset naming varies.
      for (final item in rawAssets) {
        if (item is! Map) continue;
        final name = '${item['name'] ?? ''}'.toLowerCase();
        final url = '${item['browser_download_url'] ?? ''}'.trim();
        if (url.isEmpty) continue;
        if (windowsUrl == null && name.endsWith('.zip')) {
          windowsUrl = url;
        } else if (androidUrl == null && name.endsWith('.apk')) {
          androidUrl = url;
        }
      }
    }
    return HarrborAppRelease(
      tagName: tag,
      version: version,
      releaseNotes: '${json['body'] ?? ''}'.trim(),
      htmlUrl: '${json['html_url'] ?? ''}'.trim(),
      windowsAssetUrl: windowsUrl,
      androidAssetUrl: androidUrl,
      checksumsUrl: checksumsUrl,
      isTestBuild: json['prerelease'] == true,
      publishedAt: DateTime.tryParse('${json['published_at'] ?? ''}'),
    );
  }
}

/// Lifecycle state for the in-app updater.
enum HarrborUpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  installing,
  error,
}

/// Result returned by a platform-specific update installer.
class HarrborUpdateInstallResult {
  const HarrborUpdateInstallResult({
    required this.ok,
    required this.message,
    this.requiresRetry = false,
  });

  final bool ok;
  final String message;
  final bool requiresRetry;
}

/// Platform installer callback supplied by `app/` so `harrbor_core` stays UI/OS agnostic.
typedef HarrborUpdateInstallCallback = Future<HarrborUpdateInstallResult>
    Function(
  HarrborAppRelease release,
  void Function(double? progress, String stage) onProgress,
);

/// Checks GitHub Releases for newer Harrbor builds and coordinates platform installs.
class HarrborUpdateController extends ChangeNotifier {
  HarrborUpdateController({
    required this.currentVersion,
    this.repoSlug = 'Howlesh3347/harrbor',
    this.latestReleaseUriOverride,
    this.timeout = const Duration(seconds: 10),
    this.installer,
  });

  final String currentVersion;
  final String repoSlug;
  final Uri? latestReleaseUriOverride;
  final Duration timeout;
  final HarrborUpdateInstallCallback? installer;

  /// Also offer test builds (GitHub pre-releases).
  bool includeTestBuilds = false;

  HarrborUpdateStatus _status = HarrborUpdateStatus.idle;
  HarrborAppRelease? _availableRelease;
  double? _progress;
  String? _statusMessage;
  String? _errorMessage;
  DateTime? _lastCheckedAt;
  final List<String> _log = [];

  /// What the last install did, line by line, with any error in full.
  List<String> get log => List.unmodifiable(_log);

  static const int _maxLogLines = 400;

  void _addToLog(String text) {
    final at = DateTime.now().toIso8601String().substring(11, 19);
    final lines = const LineSplitter().convert(text.trim());
    for (var i = 0; i < lines.length && _log.length < _maxLogLines; i++) {
      _log.add(i == 0 ? '$at  ${lines[i]}' : lines[i]);
    }
  }

  HarrborUpdateStatus get status => _status;
  HarrborAppRelease? get availableRelease => _availableRelease;
  double? get progress => _progress;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  DateTime? get lastCheckedAt => _lastCheckedAt;

  bool get hasUpdate =>
      _availableRelease != null &&
      compareSemVer(_availableRelease!.version, currentVersion) > 0;

  /// Whether an automatic check should run now. [everyMinutes] of 0 means the
  /// user turned automatic checks off.
  bool isCheckDue(int everyMinutes, {DateTime? now}) {
    if (everyMinutes <= 0) return false;
    final last = _lastCheckedAt;
    if (last == null) return true;
    return (now ?? DateTime.now()).difference(last).inMinutes >= everyMinutes;
  }

  Uri get _latestReleaseUri =>
      latestReleaseUriOverride ??
      Uri.parse(
        includeTestBuilds
            ? 'https://api.github.com/repos/$repoSlug/releases?per_page=20'
            : 'https://api.github.com/repos/$repoSlug/releases/latest',
      );

  /// The newest usable release in a GitHub release list.
  static Map<String, dynamic> newestRelease(List<dynamic> releases) {
    Map<String, dynamic>? best;
    for (final r in releases.whereType<Map<String, dynamic>>()) {
      if (r['draft'] == true) continue;
      // A release appears before its files finish uploading.
      if (r['assets'] is! List || (r['assets'] as List).isEmpty) continue;
      if (best == null ||
          compareSemVer('${r['tag_name']}', '${best['tag_name']}') > 0) {
        best = r;
      }
    }
    if (best == null) throw const FormatException('No releases published yet');
    return best;
  }

  /// Checks the latest GitHub Release tag against [currentVersion].
  ///
  /// When [silent] is true, offline/network errors leave status as `idle` so
  /// startup never displays a noisy error banner.
  Future<void> checkForUpdates({bool silent = false}) async {
    if (_status == HarrborUpdateStatus.checking ||
        _status == HarrborUpdateStatus.downloading ||
        _status == HarrborUpdateStatus.installing) {
      return;
    }

    if (!silent) {
      _status = HarrborUpdateStatus.checking;
      _errorMessage = null;
      _statusMessage = 'Checking for updates...';
      notifyListeners();
    }

    try {
      final json = await _fetchLatestReleaseJson();
      final release = HarrborAppRelease.fromGitHubJson(json);
      _lastCheckedAt = DateTime.now();
      _errorMessage = null;

      if (release.version.isNotEmpty &&
          compareSemVer(release.version, currentVersion) > 0) {
        _availableRelease = release;
        _status = HarrborUpdateStatus.available;
        _statusMessage = 'Version ${release.version} is available.';
      } else {
        _availableRelease = null;
        _status = HarrborUpdateStatus.upToDate;
        _statusMessage = 'You are on the latest version (v$currentVersion).';
      }
      notifyListeners();
    } catch (err) {
      _lastCheckedAt = DateTime.now();
      if (silent) {
        _status = HarrborUpdateStatus.idle;
        _errorMessage = null;
      } else {
        _status = HarrborUpdateStatus.error;
        _errorMessage = 'Could not check for updates: $err';
        _statusMessage = null;
      }
      notifyListeners();
    }
  }

  /// Offers [release] without asking GitHub, for tests.
  void offerForTest(HarrborAppRelease release) {
    _availableRelease = release;
    _status = HarrborUpdateStatus.available;
    _statusMessage = 'Version ${release.version} is available.';
    notifyListeners();
  }

  /// Downloads and launches installation of [availableRelease] using [installer].
  ///
  /// [using] replaces [installer], for tests.
  Future<void> installAvailableUpdate({
    HarrborUpdateInstallCallback? using,
  }) async {
    final release = _availableRelease;
    final installFn = using ?? installer;
    if (release == null || installFn == null) return;
    if (_status == HarrborUpdateStatus.downloading ||
        _status == HarrborUpdateStatus.installing) {
      return;
    }

    _status = HarrborUpdateStatus.downloading;
    _progress = null;
    _errorMessage = null;
    _statusMessage = 'Getting v${release.version} ready...';
    _log.clear();
    _addToLog('Updating from v$currentVersion to v${release.version}');
    notifyListeners();

    // A download reports many times a second; the log gets each stage once.
    String withoutPercent(String stage) =>
        stage.replaceAll(RegExp(r'\s*\(?\d+%\)?'), '');
    var lastStage = '';
    try {
      final result = await installFn(release, (progress, stage) {
        _progress = progress;
        _statusMessage = stage;
        final plain = withoutPercent(stage);
        if (plain != lastStage) {
          lastStage = plain;
          _addToLog(plain);
        }
        if (stage.toLowerCase().contains('install')) {
          _status = HarrborUpdateStatus.installing;
        } else {
          _status = HarrborUpdateStatus.downloading;
        }
        notifyListeners();
      });

      _progress = null;
      _addToLog(result.message);
      if (result.ok) {
        _status = HarrborUpdateStatus.readyToInstall;
        _statusMessage = result.message;
        _errorMessage = null;
      } else if (result.requiresRetry) {
        _status = HarrborUpdateStatus.readyToInstall;
        _statusMessage = result.message;
        _errorMessage = null;
      } else {
        _status = HarrborUpdateStatus.error;
        _errorMessage = result.message;
        _statusMessage = null;
      }
      notifyListeners();
    } catch (err) {
      _progress = null;
      _status = HarrborUpdateStatus.error;
      _errorMessage = 'The update could not be installed. '
          'Try again, or see what happened below.';
      _addToLog('Failed: $err');
      _statusMessage = null;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> _fetchLatestReleaseJson() async {
    for (var attempt = 1; attempt <= 2; attempt++) {
      final client = HttpClient()..connectionTimeout = timeout;
      late final int statusCode;
      late final String raw;
      try {
        final req = await client.getUrl(_latestReleaseUri).timeout(timeout);
        req.headers.set(
          HttpHeaders.acceptHeader,
          'application/vnd.github+json',
        );
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'Harrbor-Native/$currentVersion',
        );
        final resp = await req.close().timeout(timeout);
        raw = await resp.transform(utf8.decoder).join().timeout(timeout);
        statusCode = resp.statusCode;
      } on TimeoutException {
        if (attempt >= 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } on SocketException {
        if (attempt >= 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } on HandshakeException {
        if (attempt >= 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } on HttpException {
        if (attempt >= 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      } finally {
        client.close(force: true);
      }

      if (statusCode == HttpStatus.forbidden || statusCode == 429) {
        throw const HttpException(
          'GitHub is limiting requests right now. Try again in an hour',
        );
      }
      if (statusCode < 200 || statusCode >= 300) {
        throw HttpException(
          'GitHub returned HTTP $statusCode',
          uri: _latestReleaseUri,
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is List) return newestRelease(decoded);
      throw const FormatException('Unexpected GitHub release payload');
    }
    throw StateError('Unreachable');
  }

  /// Streams [url] atomically to [destinationPath] (via `.part`), following redirects.
  static Future<File> downloadFile({
    required String url,
    required String destinationPath,
    void Function(double? progress)? onProgress,
    Duration timeout = const Duration(minutes: 5),
  }) async {
    final destFile = File(destinationPath);
    await destFile.parent.create(recursive: true);
    final partFile = File('$destinationPath.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      var uri = Uri.parse(url);
      HttpClientResponse? response;
      for (var redirects = 0; redirects < 6; redirects++) {
        final req = await client.getUrl(uri).timeout(const Duration(seconds: 30));
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, 'Harrbor-Native-Updater');
        final res = await req.close().timeout(timeout);
        if (res.isRedirect) {
          final location = res.headers.value(HttpHeaders.locationHeader);
          if (location == null || location.isEmpty) {
            throw HttpException('Redirect without Location header', uri: uri);
          }
          await res.drain<void>();
          uri = uri.resolve(location);
          continue;
        }
        response = res;
        break;
      }
      if (response == null) {
        throw const HttpException('Too many redirects while downloading update');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Download failed (HTTP ${response.statusCode})',
          uri: uri,
        );
      }

      final totalBytes = response.contentLength;
      var received = 0;
      final sink = partFile.openWrite();
      try {
        await for (final chunk in response.timeout(timeout)) {
          sink.add(chunk);
          received += chunk.length;
          if (totalBytes > 0) {
            onProgress?.call((received / totalBytes).clamp(0.0, 1.0));
          } else {
            onProgress?.call(null);
          }
        }
      } finally {
        await sink.close();
      }

      if (await destFile.exists()) {
        await destFile.delete();
      }
      return await partFile.rename(destFile.path);
    } catch (_) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}
