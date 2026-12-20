import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'module_contract.dart';
import 'settings_store.dart';

/// User-installed external Desktop/Android app launcher displayed on the dial.
@immutable
class InstalledAppEntry {
  const InstalledAppEntry({
    required this.id,
    required this.name,
    this.description = '',
    this.windowsTarget = '',
    this.androidPackage = '',
    this.iconKey = 'apps',
    this.showInDial = true,
  });

  final String id;
  final String name;
  final String description;
  final String windowsTarget;
  final String androidPackage;
  final String iconKey;
  final bool showInDial;

  bool isSupportedOn(DeviceKind device) {
    return switch (device) {
      DeviceKind.desktop => windowsTarget.trim().isNotEmpty,
      DeviceKind.android => androidPackage.trim().isNotEmpty,
    };
  }

  String platformBadgeLabel() {
    final hasWin = windowsTarget.trim().isNotEmpty;
    final hasAnd = androidPackage.trim().isNotEmpty;
    if (hasWin && hasAnd) return 'Desktop & Android';
    if (hasWin) return 'Desktop only';
    if (hasAnd) return 'Android only';
    return 'Unconfigured';
  }

  InstalledAppEntry copyWith({
    String? id,
    String? name,
    String? description,
    String? windowsTarget,
    String? androidPackage,
    String? iconKey,
    bool? showInDial,
  }) {
    return InstalledAppEntry(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      windowsTarget: windowsTarget ?? this.windowsTarget,
      androidPackage: androidPackage ?? this.androidPackage,
      iconKey: iconKey ?? this.iconKey,
      showInDial: showInDial ?? this.showInDial,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'windows_target': windowsTarget,
        'android_package': androidPackage,
        'icon_key': iconKey,
        'show_in_dial': showInDial,
      };

  factory InstalledAppEntry.fromJson(Map<String, dynamic> json) {
    return InstalledAppEntry(
      id: '${json['id'] ?? ''}'.trim(),
      name: '${json['name'] ?? ''}'.trim(),
      description: '${json['description'] ?? ''}'.trim(),
      windowsTarget: '${json['windows_target'] ?? ''}'.trim(),
      androidPackage: '${json['android_package'] ?? ''}'.trim(),
      iconKey: '${json['icon_key'] ?? 'apps'}'.trim(),
      showInDial: json['show_in_dial'] != false,
    );
  }
}

/// Manages custom Desktop & Android app launchers stored inside [SettingsStore].
class InstalledAppsStore extends ChangeNotifier {
  InstalledAppsStore({required this.settings}) {
    settings.addListener(_onSettingsChanged);
  }

  static const String settingsKey = 'apps.custom_launchers';

  final SettingsStore settings;

  static const List<InstalledAppEntry> defaultEntries = [
    InstalledAppEntry(
      id: 'app_nextcloud',
      name: 'Nextcloud',
      description: 'Work files and Deck Kanban on urbanscape.space.',
      windowsTarget: 'nextcloud',
      androidPackage: 'com.nextcloud.client',
      iconKey: 'cloud',
      showInDial: true,
    ),
    InstalledAppEntry(
      id: 'app_onlyoffice',
      name: 'ONLYOFFICE',
      description: 'Local document editor synced through Nextcloud.',
      windowsTarget: 'DesktopEditors',
      androidPackage: 'com.onlyoffice.documents',
      iconKey: 'layers',
      showInDial: true,
    ),
    InstalledAppEntry(
      id: 'app_gigapixel',
      name: 'Topaz Gigapixel',
      description: 'Desktop AI upscaler for high-res photo exports.',
      windowsTarget: 'Topaz Gigapixel AI',
      androidPackage: '',
      iconKey: 'image',
      showInDial: true,
    ),
  ];

  void _onSettingsChanged() => notifyListeners();

  List<InstalledAppEntry> get apps {
    final raw = settings.resolve<String>(
      settingsKey,
      device: DeviceKind.desktop,
      fallback: '',
    );
    if (raw.trim().isEmpty) {
      return List<InstalledAppEntry>.from(defaultEntries);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final list = decoded
            .whereType<Map>()
            .map((m) => InstalledAppEntry.fromJson(Map<String, dynamic>.from(m)))
            .where((e) => e.id.isNotEmpty && e.name.isNotEmpty)
            .toList(growable: false);
        if (list.isNotEmpty) return list;
      }
    } catch (_) {
      // Fall back to defaults if JSON is malformed.
    }
    return List<InstalledAppEntry>.from(defaultEntries);
  }

  List<InstalledAppEntry> get dialApps =>
      apps.where((a) => a.showInDial).toList(growable: false);

  InstalledAppEntry? byId(String id) {
    for (final app in apps) {
      if (app.id == id) return app;
    }
    return null;
  }

  void _save(List<InstalledAppEntry> list) {
    settings.setShared<String>(
      settingsKey,
      jsonEncode(list.map((e) => e.toJson()).toList(growable: false)),
    );
    notifyListeners();
  }

  void addApp(InstalledAppEntry entry) {
    final next = List<InstalledAppEntry>.from(apps);
    next.removeWhere((e) => e.id == entry.id);
    next.add(entry);
    _save(next);
  }

  void updateApp(InstalledAppEntry entry) {
    final next = [
      for (final item in apps) item.id == entry.id ? entry : item,
    ];
    _save(next);
  }

  void removeApp(String id) {
    final next = apps.where((e) => e.id != id).toList(growable: false);
    settings.setShared<String>(
      settingsKey,
      jsonEncode(next.map((e) => e.toJson()).toList(growable: false)),
    );
    notifyListeners();
  }

  void toggleInDial(String id, bool show) {
    final next = [
      for (final item in apps)
        item.id == id ? item.copyWith(showInDial: show) : item,
    ];
    _save(next);
  }

  @override
  void dispose() {
    settings.removeListener(_onSettingsChanged);
    super.dispose();
  }
}
