import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Logo of an app on the server, kept on this device. It is there at once the
/// next time Harrbor opens, instead of appearing a moment after its icon.
@immutable
class ServerLogo extends ImageProvider<ServerLogo> {
  const ServerLogo(this.urn, {required this.address, this.headers = const {}, this.folder});

  final String urn;
  final Uri address;
  final Map<String, String> headers;

  /// Null keeps nothing.
  final Directory? folder;

  /// An app may get a new logo with an update.
  static const Duration fresh = Duration(days: 7);

  File? get file => folder == null
      ? null
      : File('${folder!.path}${Platform.pathSeparator}'
          '${urn.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_')}.img');

  bool get isKept => file?.existsSync() ?? false;

  @override
  Future<ServerLogo> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(ServerLogo key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      return await decode(await ui.ImmutableBuffer.fromUint8List(await bytes()));
    } catch (_) {
      // Not remembered as broken, so it is tried again next time.
      PaintingBinding.instance.imageCache.evict(this);
      rethrow;
    }
  }

  /// From this device when it is there, else from the server.
  Future<Uint8List> bytes() async {
    final kept = file;
    if (kept != null && await kept.exists()) {
      final data = await kept.readAsBytes();
      if (data.isNotEmpty) {
        if (DateTime.now().difference(await kept.lastModified()) > fresh) {
          _fetch().ignore();
        }
        return data;
      }
    }
    return _fetch();
  }

  Future<Uint8List> _fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(address);
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}', uri: address);
      }
      final data = await consolidateHttpClientResponseBytes(response);
      if (data.isEmpty) throw HttpException('Empty logo', uri: address);
      await _keep(data);
      return data;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _keep(Uint8List data) async {
    final kept = file;
    if (kept == null) return;
    try {
      await kept.parent.create(recursive: true);
      final next = File('${kept.path}.new');
      await next.writeAsBytes(data, flush: true);
      await next.rename(kept.path);
    } on FileSystemException {
      // It is fetched again next time.
    }
  }

  @override
  bool operator ==(Object other) => other is ServerLogo && other.urn == urn;

  @override
  int get hashCode => urn.hashCode;
}
