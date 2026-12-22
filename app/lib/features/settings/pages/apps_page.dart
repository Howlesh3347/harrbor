import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../../../services/app_launcher.dart';
import '../../hub/app_icons.dart';
import '../settings_page.dart';

/// Built-in modules and the apps you added.
class AppsPage extends StatefulWidget {
  const AppsPage({
    super.key,
    required this.runtime,
    required this.onLaunchApp,
    this.beside = false,
  });

  final HarrborRuntime runtime;
  final ValueChanged<InstalledAppEntry> onLaunchApp;
  final bool beside;

  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  Future<void> _confirmUninstall(HarrborModule module) async {
    final confirmed = await showHarrborDialog<bool>(
      context: context,
      title: 'Remove ${module.displayName}?',
      message: module.id == 'mod_files'
          ? 'Harrbor will use ${widget.runtime.storage.name} for files instead.'
          : 'You can add it back later in Settings.',
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Remove',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
    );
    if (confirmed == true) {
      widget.runtime.registry.uninstall(module.id);
    }
  }

  Future<void> _showAppEditor({InstalledAppEntry? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final winCtrl = TextEditingController(text: existing?.windowsTarget ?? '');
    final andCtrl = TextEditingController(text: existing?.androidPackage ?? '');
    var iconKey = existing?.iconKey ?? 'apps';
    var showInDial = existing?.showInDial ?? true;

    final saved = await showHarrborDialog<bool>(
      context: context,
      title: existing == null ? 'Add app' : 'Edit ${existing.name}',
      content: StatefulBuilder(
        builder: (context, setDialogState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HarrborField(
                controller: nameCtrl,
                label: 'Name',
                hint: 'Aves Gallery',
                autofocus: existing == null,
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: descCtrl,
                label: 'Description (optional)',
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: winCtrl,
                label: 'Windows program',
                hint: r'C:\Program Files\App\App.exe',
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: andCtrl,
                label: 'Android app ID',
                hint: 'deckers.thibault.aves',
              ),
              const SizedBox(height: 12),
              HarrborSettingsRow(
                title: 'Icon',
                trailing: HarrborSelect<String>(
                  semanticLabel: 'Icon',
                  value: iconKey,
                  options: [
                    for (final e in kAppSymbols.entries)
                      HarrborOption(
                        value: e.key,
                        label: '${e.key[0].toUpperCase()}${e.key.substring(1)}',
                        icon: e.value,
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => iconKey = v),
                ),
              ),
              HarrborSettingsRow(
                title: 'Show in the dial',
                trailing: Switch(
                  value: showInDial,
                  onChanged: (v) => setDialogState(() => showInDial = v),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Save',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      final entry = InstalledAppEntry(
        id: existing?.id ?? 'app_${DateTime.now().millisecondsSinceEpoch}',
        name: nameCtrl.text.trim(),
        description: descCtrl.text.trim(),
        windowsTarget: winCtrl.text.trim(),
        androidPackage: andCtrl.text.trim(),
        iconKey: iconKey,
        showInDial: showInDial,
      );
      if (existing == null) {
        widget.runtime.installedApps.addApp(entry);
      } else {
        widget.runtime.installedApps.updateApp(entry);
      }
    }
    nameCtrl.dispose();
    descCtrl.dispose();
    winCtrl.dispose();
    andCtrl.dispose();
  }

  Future<void> _showInstallApkDialog() async {
    final pathCtrl = TextEditingController();
    final go = await showHarrborDialog<bool>(
      context: context,
      title: 'Install APK',
      content: HarrborField(
        controller: pathCtrl,
        label: 'APK file on this phone',
        hint: '/storage/emulated/0/Download/app.apk',
        autofocus: true,
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Install',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
    );
    if (go == true) {
      final res = await installLocalApk(pathCtrl.text);
      widget.runtime.notifications.show(
        title: 'APK Installer',
        message: res.message,
        icon: Icons.android_outlined,
      );
    }
    pathCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final device = runtime.defaultDeviceKind;
    return ListenableBuilder(
      listenable: Listenable.merge([runtime.registry, runtime.installedApps]),
      builder: (context, _) {
        final apps = runtime.installedApps.apps;
        return SettingsPageBody(
          title: SettingsPage.apps.title,
          beside: widget.beside,
          children: [
            SettingsGroup(
              title: 'Your apps',
              children: [
                if (apps.isEmpty)
                  const HarrborSettingsRow(
                    title: 'No apps added yet.',
                    subtitle: 'Add any Windows program or Android app to open it from the dial.',
                  ),
                for (final app in apps)
                  HarrborSettingsRow(
                    icon: iconForAppKey(app.iconKey),
                    title: app.name,
                    subtitle: [
                      app.platformBadgeLabel(),
                      if (app.description.isNotEmpty) app.description,
                    ].join('. '),
                    trailing: Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        HarrborButton(
                          label: 'Open',
                          compact: true,
                          onPressed: () => widget.onLaunchApp(app),
                        ),
                        HarrborIconButton(
                          icon: Icons.edit_outlined,
                          label: 'Edit ${app.name}',
                          onPressed: () => _showAppEditor(existing: app),
                        ),
                        HarrborIconButton(
                          icon: Icons.delete_outline_rounded,
                          label: 'Remove ${app.name}',
                          onPressed: () => runtime.installedApps.removeApp(app.id),
                        ),
                      ],
                    ),
                  ),
                SettingsBlock(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      HarrborButton(
                        key: const ValueKey('add_custom_app'),
                        label: 'Add app',
                        icon: Icons.add_rounded,
                        variant: HarrborButtonVariant.primary,
                        onPressed: () => _showAppEditor(),
                      ),
                      if (device == DeviceKind.android)
                        HarrborButton(
                          label: 'Install APK',
                          icon: Icons.android_outlined,
                          onPressed: _showInstallApkDialog,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: 'Built in',
              children: [
                for (final m in runtime.registry.modules)
                  HarrborSettingsRow(
                    icon: m.icon,
                    highlighted: runtime.registry.isEnabled(m.id, device),
                    title: m.displayName,
                    subtitle: m.description,
                    trailing: m.isCoreProtected
                        ? null
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              HarrborIconButton(
                                icon: Icons.delete_outline_rounded,
                                label: 'Remove ${m.displayName}',
                                onPressed: () => _confirmUninstall(m),
                              ),
                              Switch(
                                key: ValueKey('toggle_${m.id}'),
                                value: runtime.registry.isEnabled(m.id, device),
                                onChanged: (v) =>
                                    runtime.registry.setEnabled(m.id, v),
                              ),
                            ],
                          ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
