import 'package:file_picker/file_picker.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../../../services/app_launcher.dart';
import '../../../services/gigapixel.dart';
import '../../hub/app_icons.dart';
import '../settings_page.dart';
import 'app_sign_in_group.dart';

/// Built-in modules and the apps you added.
class AppsPage extends StatefulWidget {
  const AppsPage({
    super.key,
    required this.runtime,
    required this.onLaunchApp,
    this.beside = false,
    this.pickFile = _pickAnyFile,
  });

  /// Returns the path of a file chosen on this device, or null.
  final Future<String?> Function() pickFile;

  static Future<String?> _pickAnyFile() async {
    final picked = await FilePicker.pickFiles(dialogTitle: 'Choose an APK');
    for (final f in picked) {
      if (f.path != null) return f.path;
    }
    return null;
  }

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

  /// The phone's own file picker, then Android's installer.
  Future<void> _installApk() async {
    void say(String title, String message) => widget.runtime.notifications.show(
          title: title,
          message: message,
          icon: Icons.android_outlined,
        );
    final String? path;
    try {
      path = await widget.pickFile();
    } catch (err) {
      return say('Could not open the file', '$err');
    }
    if (path == null) return;
    // Every file can be picked: many download apps do not label an APK as one,
    // and Android would then grey it out.
    if (!path.toLowerCase().endsWith('.apk')) {
      return say(
        'That is not an app file',
        '${path.split('/').last} does not end in .apk. Pick another file.',
      );
    }
    var result = await installLocalApk(path);
    while (result.status == AppLaunchStatus.permissionNeeded) {
      if (!mounted) return;
      final again = await showHarrborDialog<bool>(
        context: context,
        title: 'Allow installing apps',
        message: 'Turn on the permission for Harrbor in the screen that '
            'opened, come back, and press Install.',
        actions: const [
          HarrborDialogAction(label: 'Cancel', result: false),
          HarrborDialogAction(
            label: 'Install',
            result: true,
            variant: HarrborButtonVariant.primary,
          ),
        ],
      );
      if (again != true) return;
      result = await installLocalApk(path);
    }
    if (result.status != AppLaunchStatus.launched) {
      say('Could not install the app', result.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final device = runtime.defaultDeviceKind;
    return ListenableBuilder(
      listenable: Listenable.merge(
          [runtime.registry, runtime.installedApps, runtime.settings]),
      builder: (context, _) {
        final apps = runtime.installedApps.apps;
        return SettingsPageBody(
          title: SettingsPage.apps.title,
          beside: widget.beside,
          children: [
            SettingsGroup(
              children: [
                HarrborSettingsRow(
                  title: 'Open apps in',
                  subtitle: 'The button in the corner of an app does the same.',
                  trailing: HarrborSegmented<bool>(
                    key: const ValueKey('apps_full'),
                    options: const [
                      HarrborOption(value: false, label: 'Window'),
                      HarrborOption(value: true, label: 'Full screen'),
                    ],
                    value: runtime.settings.resolve<bool>(
                      HarrborSettingKeys.appsFull,
                      device: device,
                      fallback: false,
                    ),
                    onChanged: (v) => runtime.settings.setDeviceOverride(
                      HarrborSettingKeys.appsFull,
                      device,
                      v,
                    ),
                  ),
                ),
                if (device == DeviceKind.desktop)
                  HarrborSettingsRow(
                    title: 'Upscale with Gigapixel on this PC',
                    subtitle: 'What waits in Foto Scale, in the background.',
                    trailing: HarrborSelect<String>(
                      key: const ValueKey('apps_gigapixel'),
                      semanticLabel: 'Upscale with Gigapixel',
                      value: UpscaleWhen.of(runtime.settings.resolve<String>(
                        HarrborSettingKeys.appsGigapixel,
                        device: device,
                        fallback: UpscaleWhen.ask.name,
                      )).name,
                      options: [
                        for (final w in UpscaleWhen.values)
                          HarrborOption(value: w.name, label: w.label),
                      ],
                      onChanged: (v) => runtime.settings.setDeviceOverride(
                        HarrborSettingKeys.appsGigapixel,
                        device,
                        v,
                      ),
                    ),
                  ),
                if (runtime.upscaling case final upscaling?)
                  ListenableBuilder(
                    listenable: upscaling,
                    builder: (context, _) => upscaling.waiting == 0 || (upscaling.isApproved && !upscaling.isResting)
                        ? const SizedBox.shrink()
                        : HarrborSettingsRow(
                            key: const ValueKey('upscale_waiting'),
                            title: upscaling.waiting == 1
                                ? '1 picture waits'
                                : '${upscaling.waiting} pictures wait',
                            subtitle: upscaling.isResting ? upscaling.problem : null,
                            trailing: HarrborButton(
                              label: upscaling.isResting ? 'Try again' : 'Upscale now',
                              compact: true,
                              onPressed: () => upscaling.process(),
                            ),
                          ),
                  ),
              ],
            ),
            AppSignInGroup(runtime: runtime),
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
                          key: const ValueKey('install_apk'),
                          label: 'Install APK',
                          icon: Icons.android_outlined,
                          onPressed: _installApk,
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
