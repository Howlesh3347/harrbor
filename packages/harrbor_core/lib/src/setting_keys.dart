/// Launcher presentation mode on the Hub home screen.
enum HubLauncherLayout {
  dial,
  grid;

  String get label => switch (this) {
        HubLauncherLayout.dial => 'Dial',
        HubLauncherLayout.grid => 'Grid',
      };

  static HubLauncherLayout fromStorage(String? value) {
    return HubLauncherLayout.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => HubLauncherLayout.dial,
    );
  }
}

/// Greeting visibility and copy mode on the Hub home screen.
enum HubGreetingMode {
  timeOfDay,
  custom,
  hidden;

  String get label => switch (this) {
        HubGreetingMode.timeOfDay => 'Time of day',
        HubGreetingMode.custom => 'Custom',
        HubGreetingMode.hidden => 'Hidden',
      };

  static HubGreetingMode fromStorage(String? value) {
    return HubGreetingMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => HubGreetingMode.timeOfDay,
    );
  }
}

/// Canonical typed keys stored in [SettingsStore] for Layer 0 Hub behavior.
class HarrborSettingKeys {
  const HarrborSettingKeys._();

  static const String hubDisplayName = 'hub.display_name';
  static const String hubGreetingMode = 'hub.greeting_mode';
  static const String hubCustomGreeting = 'hub.custom_greeting';
  static const String hubWallpaperId = 'hub.wallpaper_id';
  static const String hubLauncherLayout = 'hub.launcher_layout';
  static const String hubBootAnimation = 'hub.boot_animation';
  static const String hubBrandMark = 'hub.brand_mark';
  static const String hubGreetingOffset = 'hub.greeting_offset';
  static const String hubGlassStyle = 'hub.glass_style';
  static const String hubDockScale = 'hub.dock_scale';
  static const String hubDockOpacity = 'hub.dock_opacity';
  static const String hubGlassBlur = 'hub.glass_blur';
  static const String hubHiddenItems = 'hub.hidden_items';
  static const String hubShowLogo = 'hub.show_logo';
  static const String hubDialLabels = 'hub.dial_labels';
  static const String hubVibrate = 'hub.vibrate';
  static const String hubRoundIcons = 'hub.round_icons';
  static const String hubIconNames = 'hub.icon_names';
  static const String hubSortByName = 'hub.sort_by_name';
  static const String hubItemOrder = 'hub.item_order';
  static const String hubItemStyles = 'hub.item_styles';
  static const String hubItemRings = 'hub.item_rings';
  static const String lookLiteEffects = 'look.lite_effects';
  static const String lookThemes = 'look.themes';
  static const String lookSchedule = 'look.schedule';
  static const String lookScheduleApplied = 'look.schedule_applied';
  static const String wallpaperCurrent = 'look.wallpaper_current';
  static const String wallpaperRotationEvery = 'look.wallpaper_rotation_every';
  static const String wallpaperFrames = 'look.wallpaper_frames';
  static const String wallpaperRotationMinutes = 'look.wallpaper_rotation_minutes';
  /// Your collections: `[{id, name, items: [wallpaper id]}]`.
  static const String wallpaperCollections = 'look.wallpaper_collections';

  /// Id of the collection in use; empty means all pictures.
  static const String wallpaperCollection = 'look.wallpaper_collection';

  /// Read once to turn the fixed groups of 0.9.0 into a collection.
  static const String oldWallpaperGroup = 'look.wallpaper_group';

  /// Whether apps fill the screen instead of opening in a window. Per device.
  static const String appsFull = 'apps.full';

  /// Whether Topaz Gigapixel on this PC upscales what waits in Automation:
  /// `ask`, `always` or `off`.
  static const String appsGigapixel = 'apps.gigapixel_when';

  /// Where the tab of a full-screen app is, as `HarrborEdgePlace` writes it.
  static const String appsTab = 'apps.tab';
  static const String updateCheckMinutes = 'updates.check_minutes';
  static const String syncServerUrl = 'sync.server_url';
  static const String syncEnabled = 'sync.enabled';

  static const String defaultDisplayName = 'Howlesh';
  static const String defaultGreetingMode = 'timeOfDay';
  static const String defaultCustomGreeting = '';
  static const String defaultWallpaperId = 'midnight_anchor';
  static const String defaultLauncherLayout = 'dial';
  static const bool defaultBootAnimation = true;
  static const String defaultBrandMark = 'night';
  static const double defaultGreetingOffset = 0.16;
  static const String defaultGlassStyle = 'solid';
  static const double defaultDockScale = 1.0;
  static const double defaultDockOpacity = 0.95;
  static const double defaultGlassBlur = 20.0;
  static const String defaultHiddenItems = '[]';
  static const int defaultWallpaperRotationMinutes = 30;
  static const int defaultUpdateCheckMinutes = 360;
  static const String defaultSyncServerUrl = 'https://api.harrbor.com';
  static const bool defaultSyncEnabled = false;
}
