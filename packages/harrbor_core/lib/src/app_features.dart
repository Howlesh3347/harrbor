import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// Something Harrbor adds to an app on the server.
@immutable
class AppFeature {
  AppFeature.fromJson(Map<String, dynamic> j)
      : id = '${j['id']}',
        title = '${j['title']}',
        about = '${j['about'] ?? ''}',
        on = j['on'] == true,
        ready = j['ready'] != false;

  final String id;
  final String title;
  final String about;
  final bool on;

  /// False while it is being made for a new version of the app.
  final bool ready;
}

@immutable
class AppWithFeatures {
  AppWithFeatures.fromJson(Map<String, dynamic> j)
      : app = '${j['app']}',
        name = '${j['name']}',
        note = '${j['note'] ?? ''}',
        features = [
          for (final f in (j['features'] as List? ?? const []).whereType<Map>())
            AppFeature.fromJson(Map<String, dynamic>.from(f)),
        ];

  final String app;
  final String name;

  /// Something to know about all of them, or empty.
  final String note;
  final List<AppFeature> features;

  int get on => features.where((f) => f.on).length;
}

extension AppFeatureCalls on HarrborApiClient {
  Future<List<AppWithFeatures>> appsWithFeatures() async => [
        for (final a in ((await appFeatures('GET', ''))['apps'] as List? ?? const []).whereType<Map>())
          AppWithFeatures.fromJson(Map<String, dynamic>.from(a)),
      ];

  Future<AppWithFeatures> switchAppFeature(String app, String feature, {required bool on}) async =>
      AppWithFeatures.fromJson(Map<String, dynamic>.from(
        (await appFeatures('PUT', '/$app/$feature', body: {'on': on}))['app'] as Map,
      ));
}
