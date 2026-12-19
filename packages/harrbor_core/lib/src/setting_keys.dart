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
  static const String hubGlassLiteMode = 'hub.glass_lite_mode';
  static const String hubLauncherLayout = 'hub.launcher_layout';
  static const String hubBootAnimation = 'hub.boot_animation';
  static const String syncServerUrl = 'sync.server_url';
  static const String syncEnabled = 'sync.enabled';

  static const String defaultDisplayName = 'Howlesh';
  static const String defaultGreetingMode = 'timeOfDay';
  static const String defaultCustomGreeting = '';
  static const String defaultWallpaperId = 'midnight_anchor';
  static const bool defaultGlassLiteMode = false;
  static const String defaultLauncherLayout = 'dial';
  static const bool defaultBootAnimation = true;
  static const String defaultSyncServerUrl = 'https://api.harrbor.com';
  static const bool defaultSyncEnabled = false;
}
