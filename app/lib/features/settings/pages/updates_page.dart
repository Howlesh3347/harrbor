import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../settings_page.dart';

/// New versions: check, install, and how often to look.
class UpdatesPage extends StatelessWidget {
  const UpdatesPage({super.key, required this.runtime, this.beside = false});

  final HarrborRuntime runtime;
  final bool beside;

  static const Map<int, String> _updateIntervals = {
    0: 'Off',
    60: 'Every hour',
    360: 'Every 6 hours',
    1440: 'Every day',
    10080: 'Every week',
  };

  String _lastChecked(HarrborUpdateController updater) {
    final at = updater.lastCheckedAt;
    if (at == null || updater.status == HarrborUpdateStatus.checking) return '';
    final minutes = DateTime.now().difference(at).inMinutes;
    if (minutes < 1) return ' Checked just now.';
    if (minutes < 60) return ' Checked $minutes min ago.';
    return ' Checked ${minutes ~/ 60} h ago.';
  }

  @override
  Widget build(BuildContext context) {
    final updater = runtime.updater;
    final settings = runtime.settings;
    return ListenableBuilder(
      listenable: Listenable.merge([updater, settings]),
      builder: (context, _) {
        final minutes = settings.resolve<int>(
          HarrborSettingKeys.updateCheckMinutes,
          device: runtime.defaultDeviceKind,
          fallback: HarrborSettingKeys.defaultUpdateCheckMinutes,
        );
        final testBuilds = settings.resolve<bool>(
          HarrborSettingKeys.updateTestBuilds,
          device: runtime.defaultDeviceKind,
          fallback: HarrborSettingKeys.defaultUpdateTestBuilds,
        );
        final working = updater.status == HarrborUpdateStatus.downloading ||
            updater.status == HarrborUpdateStatus.installing;
        final checking = updater.status == HarrborUpdateStatus.checking;
        final busy = working || checking;
        final notes = updater.availableRelease?.releaseNotes.trim() ?? '';
        return SettingsPageBody(
          title: SettingsPage.updates.title,
          beside: beside,
          children: [
            SettingsGroup(
              children: [
                HarrborSettingsRow(
                  icon: Icons.system_update_alt,
                  highlighted: updater.hasUpdate,
                  title: 'Harrbor v${updater.currentVersion}',
                  subtitle: updater.errorMessage ??
                      '${updater.statusMessage ?? 'Not checked yet.'}${_lastChecked(updater)}',
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      HarrborButton(
                        key: const ValueKey('check_app_updates'),
                        label: 'Check now',
                        busy: checking,
                        onPressed: busy ? null : () => updater.checkForUpdates(),
                      ),
                      if (updater.hasUpdate)
                        HarrborButton(
                          key: const ValueKey('install_app_update'),
                          label: updater.status == HarrborUpdateStatus.error
                              ? 'Try again'
                              : 'Update to v${updater.availableRelease!.version}',
                          variant: HarrborButtonVariant.primary,
                          onPressed: busy
                              ? null
                              : () => updater.installAvailableUpdate(),
                        ),
                    ],
                  ),
                ),
                if (working)
                  SettingsBlock(
                    child: LinearProgressIndicator(value: updater.progress),
                  ),
                if (updater.log.isNotEmpty)
                  SettingsBlock(
                    child: _TextWindow(
                      key: const ValueKey('update_log'),
                      title: 'Update log',
                      text: updater.log.join('\n'),
                      onCopied: () => runtime.notifications.show(
                        title: 'Update log copied',
                        message: 'Paste it anywhere.',
                        icon: Icons.copy_rounded,
                      ),
                    ),
                  ),
                if (updater.hasUpdate && notes.isNotEmpty)
                  SettingsBlock(
                    child: _TextWindow(title: 'What is new', text: notes),
                  ),
              ],
            ),
            SettingsGroup(
              children: [
                HarrborSettingsRow(
                  icon: Icons.schedule_outlined,
                  title: 'Check automatically',
                  subtitle: 'How often Harrbor looks for a new version.',
                  trailing: HarrborSelect<int>(
                    key: const ValueKey('update_check_interval'),
                    semanticLabel: 'Check for updates',
                    value: _updateIntervals.containsKey(minutes)
                        ? minutes
                        : HarrborSettingKeys.defaultUpdateCheckMinutes,
                    options: [
                      for (final e in _updateIntervals.entries)
                        HarrborOption(value: e.key, label: e.value),
                    ],
                    onChanged: (v) => settings.setShared<int>(
                      HarrborSettingKeys.updateCheckMinutes,
                      v,
                    ),
                  ),
                ),
                HarrborSettingsRow(
                  icon: Icons.science_outlined,
                  title: 'Test builds',
                  subtitle: 'Also offer early versions that are still being tested.',
                  trailing: Switch(
                    key: const ValueKey('update_test_builds'),
                    value: testBuilds,
                    onChanged: busy
                        ? null
                        : (v) {
                            settings.setShared<bool>(
                              HarrborSettingKeys.updateTestBuilds,
                              v,
                            );
                            updater.includeTestBuilds = v;
                            updater.checkForUpdates();
                          },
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

/// Long text in a window of its own that scrolls after a click, so the page
/// keeps its length.
class _TextWindow extends StatelessWidget {
  const _TextWindow({
    super.key,
    required this.title,
    required this.text,
    this.onCopied,
  });

  final String title;
  final String text;

  /// Shows a Copy button when set.
  final VoidCallback? onCopied;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final lines = const LineSplitter().convert(text);
    final copied = onCopied;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HarrborTextAndControl(
          text: Text(
            title,
            style: TextStyle(color: t.textSecondary, fontSize: 13),
          ),
          control: copied == null
              ? const SizedBox.shrink()
              : HarrborButton(
                  label: 'Copy',
                  compact: true,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: text));
                    copied();
                  },
                ),
        ),
        const SizedBox(height: 8),
        HarrborLogPanel(
          maxHeight: 180,
          itemCount: lines.length,
          itemBuilder: (_, i) => Text(
            lines[i],
            style: TextStyle(color: t.textMuted, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}
