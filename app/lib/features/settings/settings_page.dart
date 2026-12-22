import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// Pages reached from Settings. [keywords] is what the search box matches.
enum SettingsPage {
  wallpaper('Wallpaper', Icons.wallpaper_outlined),
  themes('Themes and glass', Icons.palette_outlined),
  home('Home screen', Icons.dashboard_customize_outlined),
  apps('Apps', Icons.apps_rounded),
  account('Account', Icons.lock_outline),
  backups('Backups', Icons.backup_outlined),
  remoteAccess('Remote access', Icons.hub_outlined),
  updates('Updates', Icons.system_update_alt),
  advanced('Advanced', Icons.settings_suggest_outlined);

  const SettingsPage(this.title, this.icon);

  final String title;
  final IconData icon;
}

/// Everything that can be found by searching: the setting's name, extra words
/// people might type, and the page it lives on.
const List<(String, String, SettingsPage)> kSettingsIndex = [
  ('Wallpaper gallery', 'background photo picture upload add delete', SettingsPage.wallpaper),
  ('Wallpaper rotation', 'rotate schedule interval timer minutes change', SettingsPage.wallpaper),
  ('Wallpaper collection', 'folder group album select choose tick', SettingsPage.wallpaper),
  ('Adjust a wallpaper', 'crop frame zoom position fit phone desktop', SettingsPage.wallpaper),
  ('Dim and blur the wallpaper', 'dark brightness soft', SettingsPage.wallpaper),
  ('Themes', 'look preset save clear frosted midnight', SettingsPage.themes),
  ('Day and night themes', 'schedule time automatic dark evening', SettingsPage.themes),
  ('Window background', 'glass blur solid transparency opacity', SettingsPage.themes),
  ('Dock, dial and menu transparency', 'glass opacity slider see-through', SettingsPage.themes),
  ('Lighter effects', 'performance battery smooth speed lite', SettingsPage.themes),
  ('Edit the home screen', 'customise customize live editor drag', SettingsPage.home),
  ('Greeting', 'name text message hello display', SettingsPage.home),
  ('Logo', 'mark brand icon umbrella anchor app launcher', SettingsPage.home),
  ('Home style', 'dock menu dial grid layout', SettingsPage.home),
  ('Dial', 'rings icon size spacing names vibrate button', SettingsPage.home),
  ('Arrange apps', 'order hide show sort reorder', SettingsPage.home),
  ('Opening animation', 'boot intro launch start splash', SettingsPage.home),
  ('Modules', 'files live usage enable disable remove', SettingsPage.apps),
  ('Your apps', 'add app launcher install apk desktop android', SettingsPage.apps),
  ('Sign in or out', 'login password session', SettingsPage.account),
  ('Two-factor authentication', '2fa authenticator code recovery security', SettingsPage.account),
  ('Signed-in devices', 'sessions revoke security', SettingsPage.account),
  ('Backups', 'restore snapshot restic hetzner s3 b2 storage', SettingsPage.backups),
  ('Remote access', 'mcp claude token connection kill switch activity', SettingsPage.remoteAccess),
  ('App updates', 'version release install check download', SettingsPage.updates),
  ('Check for updates automatically', 'timer interval hourly daily', SettingsPage.updates),
  ('Test builds', 'beta early prerelease', SettingsPage.updates),
  ('Server connection', 'url address token api sync', SettingsPage.advanced),
  ('Module checks', 'diagnostics health test', SettingsPage.advanced),
  ('Copy all settings', 'snapshot export json', SettingsPage.advanced),
];

/// Title, back arrow and scrolling content of one Settings page.
class SettingsPageBody extends StatelessWidget {
  const SettingsPageBody({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.pinned,
    this.beside = false,
  });

  final String title;
  final Widget? trailing;

  /// Stays in place above the scrolling content.
  final Widget? pinned;
  final List<Widget> children;

  /// True next to the profile column, which already has the outer padding.
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final side = beside ? 0.0 : 18.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, beside ? 4 : 14, side, 14),
          child: HarrborWindowHeader(title: title, trailing: trailing),
        ),
        if (pinned != null)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 14),
            child: pinned,
          ),
        Expanded(
          child: HarrborPage(
            padding: EdgeInsets.fromLTRB(side, 0, side, 40),
            children: children,
          ),
        ),
      ],
    );
  }
}

/// A titled group of rows, spaced from the next one.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children, this.trailing});

  final String? title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) HarrborSectionHeader(title: title!, trailing: trailing),
          HarrborGroupedCard(children: children),
        ],
      ),
    );
  }
}

/// Padding for controls placed directly in a [SettingsGroup].
class SettingsBlock extends StatelessWidget {
  const SettingsBlock({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 16), child: child);
}
