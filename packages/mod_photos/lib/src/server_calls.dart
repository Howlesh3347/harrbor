import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:harrbor_core/harrbor_core.dart';

class PhotosException implements Exception {
  const PhotosException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Asks Harrbor's server, and says in plain words when that did not work.
class ServerCalls {
  ServerCalls(this.connection);

  final HarrborConnectionController connection;

  // One client, so a grid of pictures shares a few open connections.
  late final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 40)
    ..maxConnectionsPerHost = 16;

  /// [path] starts below /api/v1/. Sends [body] as JSON, or a [piece] of a file.
  Future<HttpClientResponse> open(
    String path, {
    String? etag,
    String method = 'GET',
    Map<String, Object?>? body,
    ({File file, int from, int to})? piece,
    Duration patience = const Duration(seconds: 40),
  }) async {
    try {
      final request = await _http.openUrl(
        method,
        Uri.parse('${connection.config.normalizedBaseUrl}/api/v1/$path'),
      );
      connection.authHeaders.forEach(request.headers.set);
      if (etag != null) request.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      if (piece != null) {
        request.contentLength = piece.to - piece.from;
        await request.addStream(piece.file.openRead(piece.from, piece.to)).timeout(patience);
      }
      final response = await request.close().timeout(patience);
      if (response.statusCode < 400) return response;
      final said = await response.transform(utf8.decoder).join();
      String? why;
      try {
        why = (jsonDecode(said) as Map)['detail'] as String?;
      } catch (_) {
        // Not from Harrbor's server.
      }
      throw PhotosException(why ?? 'Your server did not answer. Try again.');
    } on PhotosException {
      rethrow;
    } catch (_) {
      throw const PhotosException('Your server did not answer. Try again.');
    }
  }

  static Future<Uint8List> bytes(HttpClientResponse response) async {
    final all = BytesBuilder(copy: false);
    try {
      await response.forEach(all.add);
    } catch (_) {
      throw const PhotosException('The answer did not arrive completely. Try again.');
    }
    return all.takeBytes();
  }

  Future<Map<String, Object?>> json(
    String path, {
    String method = 'GET',
    Map<String, Object?>? body,
    ({File file, int from, int to})? piece,
    Duration patience = const Duration(seconds: 40),
  }) async =>
      jsonDecode(
        utf8.decode(
          await bytes(
            await open(path, method: method, body: body, piece: piece, patience: patience),
          ),
        ),
      ) as Map<String, Object?>;
}
