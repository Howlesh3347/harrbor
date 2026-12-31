import 'dart:convert';

import 'module_contract.dart';
import 'setting_keys.dart';
import 'settings_store.dart';

/// How a [LookSlider] value is shown next to its slider.
enum LookUnit { percent, pixels, count }

/// One number of the look that a slider can change.
///
/// Every slider in the live editor and in Settings comes from this list, so a
/// new adjustable value is one entry here plus the place that draws it.
class LookSlider {
  const LookSlider(
    this.key,
    this.label, {
    required this.min,
    required this.max,
    required this.fallback,
    this.unit = LookUnit.percent,
    this.inverted = false,
  });

  final String key;
  final String label;
  final double min;
  final double max;
  final double fallback;
  final LookUnit unit;

  /// Shown the other way round: stored as opacity, shown as transparency.
  final bool inverted;

  /// Steps small enough to feel continuous, large enough to land on.
  int get divisions => switch (unit) {
        LookUnit.percent => ((max - min) * 100).round(),
        LookUnit.pixels => ((max - min) * 2).round(),
        LookUnit.count => (max - min).round(),
      };

  String format(double value) => switch (unit) {
        LookUnit.percent => '${(value * 100).round()}%',
        LookUnit.pixels =>
          '${value == value.roundToDouble() ? value.round() : value.toStringAsFixed(1)} px',
        LookUnit.count => '${value.round()}',
      };
}

/// Every adjustable number, by the thing it belongs to.
class LookSliders {
  const LookSliders._();

  static const logoSize = LookSlider('hub.logo_scale', 'Size',
      min: 0.5, max: 2, fallback: 1);
  static const logoOpacity = LookSlider('hub.logo_opacity', 'Opacity',
      min: 0.2, max: 1, fallback: 1);

  static const greetingSize = LookSlider('hub.greeting_scale', 'Size',
      min: 0.6, max: 1.6, fallback: 1);
  static const greetingHeight = LookSlider(
      HarrborSettingKeys.hubGreetingOffset, 'Height on screen',
      min: 0.02, max: 0.6, fallback: HarrborSettingKeys.defaultGreetingOffset);
  static const greetingOpacity = LookSlider('hub.greeting_opacity', 'Opacity',
      min: 0.2, max: 1, fallback: 1);

  static const dockSize = LookSlider(HarrborSettingKeys.hubDockScale, 'Size',
      min: 0.7, max: 1.5, fallback: HarrborSettingKeys.defaultDockScale);
  static const dockTransparency = LookSlider(
      HarrborSettingKeys.hubDockOpacity, 'Transparency',
      min: 0,
      max: 1,
      fallback: HarrborSettingKeys.defaultDockOpacity,
      inverted: true);
  static const dockBlur = LookSlider('hub.dock_blur', 'Blur',
      min: 0, max: 30, fallback: 0, unit: LookUnit.pixels);
  static const dockSide = LookSlider('hub.dock_x', 'Left or right',
      min: -0.4, max: 0.4, fallback: 0);
  static const dockHeight = LookSlider('hub.dock_y', 'Height on screen',
      min: 0, max: 0.5, fallback: 0);

  static const dialIconSize = LookSlider('hub.dial_icon_scale', 'Icon size',
      min: 0.6, max: 1.5, fallback: 1);
  static const dialRings = LookSlider('hub.dial_rings', 'App rings',
      min: 1, max: 3, fallback: 2, unit: LookUnit.count);
  static const dialPerRing = LookSlider('hub.dial_per_ring', 'Apps per ring',
      min: 2, max: 16, fallback: 7, unit: LookUnit.count);
  static const dialGap = LookSlider('hub.dial_gap', 'Ring spacing',
      min: 0.7, max: 1.6, fallback: 1);
  static const dialInner = LookSlider('hub.dial_inner', 'Button spacing',
      min: 0.7, max: 2, fallback: 1);
  static const dialTransparency = LookSlider('hub.dial_opacity', 'Transparency',
      min: 0, max: 1, fallback: 0.72, inverted: true);

  static const gridIconSize = LookSlider('hub.grid_icon_scale', 'Icon size',
      min: 0.6, max: 1.4, fallback: 1);
  static const gridSpacing = LookSlider('hub.grid_spacing', 'Spacing',
      min: 0.4, max: 2, fallback: 1);

  static const wallpaperDim = LookSlider('look.wallpaper_dim', 'Dim',
      min: 0, max: 0.8, fallback: 0);
  static const wallpaperBlur = LookSlider('look.wallpaper_blur', 'Blur',
      min: 0, max: 30, fallback: 0, unit: LookUnit.pixels);

  static const windowTransparency = LookSlider(
      'look.window_opacity', 'Window transparency',
      min: 0.3, max: 1, fallback: 0.95, inverted: true);
  static const windowBlur = LookSlider(HarrborSettingKeys.hubGlassBlur, 'Window blur',
      min: 0,
      max: 40,
      fallback: HarrborSettingKeys.defaultGlassBlur,
      unit: LookUnit.pixels);
  static const menuTransparency = LookSlider('look.menu_opacity', 'Menu transparency',
      min: 0.3, max: 1, fallback: 0.98, inverted: true);
}

/// Parts of the home screen that open their own panel in the live editor.
enum HomeElement {
  logo('Logo', [LookSliders.logoSize, LookSliders.logoOpacity]),
  greeting('Greeting', [
    LookSliders.greetingSize,
    LookSliders.greetingHeight,
    LookSliders.greetingOpacity,
  ]),
  dock('Dock button', [
    LookSliders.dockSize,
    LookSliders.dockTransparency,
    LookSliders.dockBlur,
    LookSliders.dockHeight,
    LookSliders.dockSide,
  ]),
  dial('Dial', [
    LookSliders.dialIconSize,
    LookSliders.dialRings,
    LookSliders.dialPerRing,
    LookSliders.dialGap,
    LookSliders.dialInner,
    LookSliders.dialTransparency,
  ]),
  icons('Home icons', [LookSliders.gridIconSize, LookSliders.gridSpacing]),
  wallpaper('Wallpaper', [LookSliders.wallpaperDim, LookSliders.wallpaperBlur]);

  const HomeElement(this.label, this.sliders);

  final String label;
  final List<LookSlider> sliders;
}

/// Your own symbol and colour for one app.
class ItemStyle {
  const ItemStyle({this.icon, this.color});

  /// Key understood by the app's icon list, or null for the app's own symbol.
  final String? icon;

  /// `RRGGBB`, or null for the standard dark circle.
  final String? color;

  bool get isDefault => icon == null && color == null;

  Map<String, Object?> toJson() => {
        if (icon != null) 'icon': icon,
        if (color != null) 'color': color,
      };

  static ItemStyle fromJson(Object? json) => json is Map
      ? ItemStyle(
          icon: json['icon'] is String ? json['icon'] as String : null,
          color: json['color'] is String ? json['color'] as String : null,
        )
      : const ItemStyle();
}

/// Names shown on the dial.
enum DialLabels {
  center('Name bubble'),
  all('Under every icon'),
  none('None');

  const DialLabels(this.label);
  final String label;

  static DialLabels fromStorage(String value) => DialLabels.values
      .firstWhere((e) => e.name == value, orElse: () => DialLabels.center);
}

/// Where the lighter, faster look applies.
enum LiteEffects {
  off('Off'),
  phone('Phone only'),
  all('Everywhere');

  const LiteEffects(this.label);
  final String label;

  static LiteEffects fromStorage(String value) => LiteEffects.values
      .firstWhere((e) => e.name == value, orElse: () => LiteEffects.off);
}

/// The whole home screen look for one device, read from settings.
class HomeLook {
  HomeLook.of(this._settings, this.device);

  final SettingsStore _settings;
  final DeviceKind device;

  double call(LookSlider s) {
    final raw = _settings.resolve<num>(s.key, device: device, fallback: s.fallback);
    return raw.toDouble().clamp(s.min, s.max);
  }

  String _text(String key, String fallback) =>
      _settings.resolve<String>(key, device: device, fallback: fallback);
  bool _flag(String key, bool fallback) =>
      _settings.resolve<bool>(key, device: device, fallback: fallback);

  String get displayName =>
      _text(HarrborSettingKeys.hubDisplayName, HarrborSettingKeys.defaultDisplayName);
  HubGreetingMode get greetingMode => HubGreetingMode.fromStorage(
      _text(HarrborSettingKeys.hubGreetingMode, HarrborSettingKeys.defaultGreetingMode));
  String get customGreeting => _text(
      HarrborSettingKeys.hubCustomGreeting, HarrborSettingKeys.defaultCustomGreeting);
  String get logoId =>
      _text(HarrborSettingKeys.hubBrandMark, HarrborSettingKeys.defaultBrandMark);
  bool get showLogo => _flag(HarrborSettingKeys.hubShowLogo, true);
  String get fallbackWallpaperId =>
      _text(HarrborSettingKeys.hubWallpaperId, HarrborSettingKeys.defaultWallpaperId);
  HubLauncherLayout get layout => HubLauncherLayout.fromStorage(
      _text(HarrborSettingKeys.hubLauncherLayout, HarrborSettingKeys.defaultLauncherLayout));
  bool get openingAnimation => _flag(
      HarrborSettingKeys.hubBootAnimation, HarrborSettingKeys.defaultBootAnimation);
  DialLabels get dialLabels =>
      DialLabels.fromStorage(_text(HarrborSettingKeys.hubDialLabels, 'center'));
  bool get vibrate => _flag(HarrborSettingKeys.hubVibrate, true);
  bool get roundIcons => _flag(HarrborSettingKeys.hubRoundIcons, true);
  bool get iconNames => _flag(HarrborSettingKeys.hubIconNames, true);
  bool get sortByName => _flag(HarrborSettingKeys.hubSortByName, false);

  LiteEffects get liteEffects =>
      LiteEffects.fromStorage(_text(HarrborSettingKeys.lookLiteEffects, 'off'));

  /// True when blur is replaced by plain colour on this device.
  bool get isLite => switch (liteEffects) {
        LiteEffects.off => false,
        LiteEffects.phone => device == DeviceKind.android,
        LiteEffects.all => true,
      };

  /// Windows show a softly blurred copy of the wallpaper behind them.
  bool get blurWindows =>
      !isLite &&
      _text(HarrborSettingKeys.hubGlassStyle, HarrborSettingKeys.defaultGlassStyle) !=
          'solid' &&
      this(LookSliders.windowBlur) > 0;

  double get dockBlur => isLite ? 0 : this(LookSliders.dockBlur);

  List<String> _ids(String key) {
    try {
      final decoded = jsonDecode(_text(key, '[]'));
      if (decoded is List) return decoded.map((e) => '$e').toList();
    } on FormatException {
      // Unreadable list: treat as empty.
    }
    return const [];
  }

  List<String> get hiddenItems => _ids(HarrborSettingKeys.hubHiddenItems);
  List<String> get itemOrder => _ids(HarrborSettingKeys.hubItemOrder);

  Map<String, ItemStyle> get itemStyles {
    try {
      final decoded = jsonDecode(_text(HarrborSettingKeys.hubItemStyles, '{}'));
      if (decoded is Map) {
        return {
          for (final e in decoded.entries) '${e.key}': ItemStyle.fromJson(e.value),
        };
      }
    } on FormatException {
      // Unreadable: every app keeps its own symbol.
    }
    return const {};
  }

  /// The ring of the dial chosen for an app, 1 next to the button.
  Map<String, int> get itemRings {
    try {
      final decoded = jsonDecode(_text(HarrborSettingKeys.hubItemRings, '{}'));
      if (decoded is Map) {
        return {
          for (final e in decoded.entries)
            if (e.value case final int ring when ring > 0) '${e.key}': ring,
        };
      }
    } on FormatException {
      // Unreadable: every app finds its own place.
    }
    return const {};
  }

  /// [items] in the chosen order. Apps never moved keep their place at the end.
  List<T> arrange<T>(
    Iterable<T> items, {
    required String Function(T) id,
    required String Function(T) name,
  }) {
    final list = items.toList();
    if (sortByName) {
      return list
        ..sort((a, b) => name(a).toLowerCase().compareTo(name(b).toLowerCase()));
    }
    final order = itemOrder;
    final start = {for (var i = 0; i < list.length; i++) id(list[i]): i};
    int rank(T item) {
      final i = order.indexOf(id(item));
      return i >= 0 ? i : order.length + start[id(item)]!;
    }

    return list..sort((a, b) => rank(a).compareTo(rank(b)));
  }
}

/// A saved look: wallpaper, glass and icons switched together.
class LookTheme {
  const LookTheme({
    required this.id,
    required this.name,
    required this.values,
    this.description = '',
  });

  final String id;
  final String name;
  final String description;
  final Map<String, Object?> values;

  bool get isReadyMade => id.startsWith('preset-');

  /// Settings a theme carries. Position and size of things are layout, not
  /// theme, so switching themes never moves anything.
  static const List<String> keys = [
    HarrborSettingKeys.wallpaperCurrent,
    HarrborSettingKeys.wallpaperRotationMinutes,
    HarrborSettingKeys.wallpaperCollection,
    'look.wallpaper_dim',
    'look.wallpaper_blur',
    HarrborSettingKeys.hubGlassStyle,
    HarrborSettingKeys.hubGlassBlur,
    'look.window_opacity',
    'look.menu_opacity',
    HarrborSettingKeys.hubDockOpacity,
    'hub.dock_blur',
    'hub.dial_opacity',
    HarrborSettingKeys.hubItemStyles,
    HarrborSettingKeys.hubRoundIcons,
  ];

  static const List<LookTheme> readyMade = [
    LookTheme(
      id: 'preset-harrbor',
      name: 'Harrbor',
      description: 'Dark windows, no blur. The lightest on battery.',
      values: {
        HarrborSettingKeys.hubGlassStyle: 'solid',
        'look.window_opacity': 0.95,
        'look.menu_opacity': 0.98,
        HarrborSettingKeys.hubDockOpacity: 0.95,
        'hub.dock_blur': 0.0,
        'hub.dial_opacity': 0.72,
      },
    ),
    LookTheme(
      id: 'preset-clear',
      name: 'Clear glass',
      description: 'Very see-through, light blur.',
      values: {
        HarrborSettingKeys.hubGlassStyle: 'frosted',
        HarrborSettingKeys.hubGlassBlur: 14.0,
        'look.window_opacity': 0.55,
        'look.menu_opacity': 0.7,
        HarrborSettingKeys.hubDockOpacity: 0.25,
        'hub.dock_blur': 12.0,
        'hub.dial_opacity': 0.45,
      },
    ),
    LookTheme(
      id: 'preset-frosted',
      name: 'Frosted',
      description: 'Soft, milky blur everywhere.',
      values: {
        HarrborSettingKeys.hubGlassStyle: 'frosted',
        HarrborSettingKeys.hubGlassBlur: 32.0,
        'look.window_opacity': 0.72,
        'look.menu_opacity': 0.85,
        HarrborSettingKeys.hubDockOpacity: 0.45,
        'hub.dock_blur': 24.0,
        'hub.dial_opacity': 0.6,
      },
    ),
    LookTheme(
      id: 'preset-midnight',
      name: 'Midnight',
      description: 'Dark and calm, good for the night.',
      values: {
        HarrborSettingKeys.hubGlassStyle: 'solid',
        'look.window_opacity': 1.0,
        'look.menu_opacity': 1.0,
        HarrborSettingKeys.hubDockOpacity: 1.0,
        'hub.dock_blur': 0.0,
        'hub.dial_opacity': 0.9,
        'look.wallpaper_dim': 0.35,
      },
    ),
  ];

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'values': values};
}

/// Day and night themes and the times they switch at.
class LookSchedule {
  const LookSchedule({
    this.dayTheme = '',
    this.nightTheme = '',
    this.dayAt = 7 * 60,
    this.nightAt = 19 * 60,
  });

  final String dayTheme;
  final String nightTheme;

  /// Minutes after midnight.
  final int dayAt;
  final int nightAt;

  bool get isOn => dayTheme.isNotEmpty && nightTheme.isNotEmpty;

  bool isDay(DateTime now) {
    final m = now.hour * 60 + now.minute;
    if (dayAt == nightAt) return true;
    return dayAt < nightAt
        ? m >= dayAt && m < nightAt
        : !(m >= nightAt && m < dayAt);
  }

  String themeAt(DateTime now) => isDay(now) ? dayTheme : nightTheme;

  LookSchedule copyWith({
    String? dayTheme,
    String? nightTheme,
    int? dayAt,
    int? nightAt,
  }) =>
      LookSchedule(
        dayTheme: dayTheme ?? this.dayTheme,
        nightTheme: nightTheme ?? this.nightTheme,
        dayAt: dayAt ?? this.dayAt,
        nightAt: nightAt ?? this.nightAt,
      );

  Map<String, Object?> toJson() =>
      {'day': dayTheme, 'night': nightTheme, 'day_at': dayAt, 'night_at': nightAt};
}

/// Saves, applies and schedules [LookTheme]s in a [SettingsStore].
class LookThemes {
  const LookThemes(this.settings);

  final SettingsStore settings;

  String _text(String key, String fallback) => settings.resolve<String>(key,
      device: DeviceKind.desktop, fallback: fallback);

  List<LookTheme> get saved {
    try {
      final decoded = jsonDecode(_text(HarrborSettingKeys.lookThemes, '[]'));
      if (decoded is List) {
        return [
          for (final e in decoded)
            if (e is Map && e['id'] is String && e['values'] is Map)
              LookTheme(
                id: e['id'] as String,
                name: '${e['name'] ?? 'Theme'}',
                values: Map<String, Object?>.from(e['values'] as Map),
              ),
        ];
      }
    } on FormatException {
      // Unreadable: no saved themes.
    }
    return const [];
  }

  LookTheme? byId(String id) {
    for (final theme in [...LookTheme.readyMade, ...saved]) {
      if (theme.id == id) return theme;
    }
    return null;
  }

  void _store(List<LookTheme> themes) => settings.setShared<String>(
        HarrborSettingKeys.lookThemes,
        jsonEncode([for (final t in themes) t.toJson()]),
      );

  Map<String, Object?> _current(DeviceKind device) => {
        for (final key in LookTheme.keys)
          key: settings.resolve<Object?>(key, device: device, fallback: null),
      }..removeWhere((_, value) => value == null);

  LookTheme saveCurrent(String name, DeviceKind device) {
    final theme = LookTheme(
      id: 'theme-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      values: _current(device),
    );
    _store([...saved, theme]);
    return theme;
  }

  void _replace(String id, LookTheme Function(LookTheme) change) =>
      _store([for (final t in saved) t.id == id ? change(t) : t]);

  void rename(String id, String name) => _replace(
      id, (t) => LookTheme(id: t.id, name: name.trim(), values: t.values));

  void updateFromCurrent(String id, DeviceKind device) => _replace(
      id, (t) => LookTheme(id: t.id, name: t.name, values: _current(device)));

  void delete(String id) {
    settings.batch(() {
      _store(saved.where((t) => t.id != id).toList());
      final s = schedule;
      if (s.dayTheme == id || s.nightTheme == id) {
        schedule = s.copyWith(
          dayTheme: s.dayTheme == id ? '' : null,
          nightTheme: s.nightTheme == id ? '' : null,
        );
      }
    });
  }

  /// Applies [theme] on every device. A saved theme restores the look exactly,
  /// so settings it does not mention go back to standard. A ready-made one
  /// only changes glass and keeps your wallpaper and icons.
  void apply(LookTheme theme) {
    settings.batch(() {
      for (final key in LookTheme.keys) {
        final has = theme.values.containsKey(key);
        if (!has && theme.isReadyMade && key != 'look.wallpaper_dim') continue;
        for (final device in DeviceKind.values) {
          settings.clearDeviceOverride(key, device);
        }
        if (has) {
          settings.setShared<Object?>(key, theme.values[key]);
        } else {
          settings.removeShared(key);
        }
      }
    });
  }

  LookSchedule get schedule {
    try {
      final d = jsonDecode(_text(HarrborSettingKeys.lookSchedule, '{}'));
      if (d is Map) {
        int minutes(Object? v, int fallback) =>
            v is int && v >= 0 && v < 24 * 60 ? v : fallback;
        return LookSchedule(
          dayTheme: d['day'] is String ? d['day'] as String : '',
          nightTheme: d['night'] is String ? d['night'] as String : '',
          dayAt: minutes(d['day_at'], 7 * 60),
          nightAt: minutes(d['night_at'], 19 * 60),
        );
      }
    } on FormatException {
      // Unreadable: no schedule.
    }
    return const LookSchedule();
  }

  set schedule(LookSchedule value) => settings.setShared<String>(
      HarrborSettingKeys.lookSchedule, jsonEncode(value.toJson()));

  /// Switches theme when the time crosses into day or night. Between switches
  /// your own changes are left alone. Returns the theme it applied, if any.
  LookTheme? applyScheduled(DateTime now, DeviceKind device) {
    final s = schedule;
    if (!s.isOn) return null;
    final slot = '${s.isDay(now) ? 'day' : 'night'}:${s.themeAt(now)}';
    if (_text(HarrborSettingKeys.lookScheduleApplied, '') == slot) return null;
    final theme = byId(s.themeAt(now));
    if (theme == null) return null;
    settings.batch(() {
      apply(theme);
      settings.setShared<String>(HarrborSettingKeys.lookScheduleApplied, slot);
    });
    return theme;
  }
}
