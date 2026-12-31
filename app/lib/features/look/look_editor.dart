import 'dart:convert';

import 'package:harrbor_core/harrbor_core.dart';

/// Changes the look of one device. Panels, the live editor and the Settings
/// pages all write through this, so they save the same way and share Undo.
class LookEditor {
  LookEditor({required this.settings, required this.device, this.onBeforeChange});

  final SettingsStore settings;
  final DeviceKind device;

  /// Called before a change, once per slider drag. The editor records Undo.
  final void Function()? onBeforeChange;

  /// The same on every device; everything else is set per device.
  static const Set<String> _everywhere = {
    HarrborSettingKeys.hubDisplayName,
    HarrborSettingKeys.hubBrandMark,
    HarrborSettingKeys.hubBootAnimation,
    HarrborSettingKeys.hubGlassStyle,
    HarrborSettingKeys.hubGlassBlur,
    HarrborSettingKeys.hubItemStyles,
    HarrborSettingKeys.hubRoundIcons,
  };

  static bool isShared(String key) =>
      key.startsWith('look.') || _everywhere.contains(key);

  HomeLook get look => HomeLook.of(settings, device);

  void beginChange() => onBeforeChange?.call();

  /// Saves without recording Undo, for the steps of one drag.
  void write(String key, Object value) {
    if (!isShared(key)) {
      settings.setDeviceOverride<Object>(key, device, value);
      return;
    }
    settings.batch(() {
      for (final d in DeviceKind.values) {
        settings.clearDeviceOverride(key, d);
      }
      settings.setShared<Object>(key, value);
    });
  }

  void change(String key, Object value) {
    beginChange();
    write(key, value);
  }

  void reset(Iterable<String> keys) {
    beginChange();
    settings.batch(() {
      for (final key in keys) {
        settings.clearDeviceOverride(key, device);
        settings.removeShared(key);
      }
    });
  }

  void setItemStyle(String id, ItemStyle style) {
    final styles = {...look.itemStyles};
    if (style.isDefault) {
      styles.remove(id);
    } else {
      styles[id] = style;
    }
    change(
      HarrborSettingKeys.hubItemStyles,
      jsonEncode({for (final e in styles.entries) e.key: e.value.toJson()}),
    );
  }

  /// Puts [id] on a ring of the dial, 1 next to the button. Null: by itself.
  void setRing(String id, int? ring) {
    final rings = {...look.itemRings}..remove(id);
    if (ring != null) rings[id] = ring;
    change(HarrborSettingKeys.hubItemRings, jsonEncode(rings));
  }

  /// Everything about one app back to how it came, except its order.
  void resetItem(String id) {
    beginChange();
    settings.batch(() {
      write(
        HarrborSettingKeys.hubItemStyles,
        jsonEncode({
          for (final e in look.itemStyles.entries)
            if (e.key != id) e.key: e.value.toJson(),
        }),
      );
      write(HarrborSettingKeys.hubItemRings, jsonEncode({...look.itemRings}..remove(id)));
    });
  }

  void setHidden(String id, bool hidden) {
    final ids = look.hiddenItems.where((e) => e != id).toList();
    if (hidden) ids.add(id);
    change(HarrborSettingKeys.hubHiddenItems, jsonEncode(ids));
  }

  /// Saves [ids] as the order of apps and turns off A to Z.
  void setOrder(List<String> ids) {
    beginChange();
    settings.batch(() {
      write(HarrborSettingKeys.hubSortByName, false);
      write(HarrborSettingKeys.hubItemOrder, jsonEncode(ids));
    });
  }

  /// Moves [id] to the place of [other] among [ids].
  void moveItem(List<String> ids, String id, String other) {
    final from = ids.indexOf(id);
    final to = ids.indexOf(other);
    if (from < 0 || to < 0 || to == from) return;
    final next = [...ids]
      ..removeAt(from)
      ..insert(to, id);
    setOrder(next);
  }
}
