import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../../hub/hub_screen.dart';
import '../../look/look_controls.dart';
import '../../look/look_editor.dart';
import '../settings_page.dart';

/// Greeting, logo, dock or menu, and which apps show, for each device.
class HomeScreenPage extends StatefulWidget {
  const HomeScreenPage({
    super.key,
    required this.runtime,
    required this.onOpenEditor,
    required this.onPlayOpening,
    this.beside = false,
  });

  final HarrborRuntime runtime;
  final VoidCallback onOpenEditor;
  final VoidCallback onPlayOpening;
  final bool beside;

  @override
  State<HomeScreenPage> createState() => _HomeScreenPageState();
}

class _HomeScreenPageState extends State<HomeScreenPage> {
  late DeviceKind _device = widget.runtime.defaultDeviceKind;

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    return ListenableBuilder(
      listenable: Listenable.merge([
        runtime.settings,
        runtime.registry,
        runtime.installedApps,
      ]),
      builder: (context, _) {
        final editor = LookEditor(settings: runtime.settings, device: _device);
        final look = editor.look;
        final dial = look.layout == HubLauncherLayout.dial;
        return SettingsPageBody(
          title: SettingsPage.home.title,
          beside: widget.beside,
          children: [
            SettingsGroup(
              children: [
                HarrborSettingsRow(
                  icon: Icons.touch_app_outlined,
                  highlighted: true,
                  title: 'Edit on the home screen',
                  subtitle: 'Right-click or hold anything to change it there.',
                  trailing: HarrborButton(
                    key: const ValueKey('open_customise_canvas'),
                    label: 'Open editor',
                    variant: HarrborButtonVariant.primary,
                    onPressed: widget.onOpenEditor,
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: 'Logo',
              children: [
                SettingsBlock(
                  child: LogoPicker(
                    value: look.logoId,
                    onChanged: (v) =>
                        editor.change(HarrborSettingKeys.hubBrandMark, v),
                  ),
                ),
                HarrborSettingsRow(
                  title: 'Show on the home screen',
                  subtitle: 'The app icon and opening animation use this logo too.',
                  trailing: Switch(
                    value: look.showLogo,
                    onChanged: (v) =>
                        editor.change(HarrborSettingKeys.hubShowLogo, v),
                  ),
                ),
                HarrborSettingsRow(
                  title: 'Opening animation',
                  subtitle: 'Draws the logo when Harrbor starts.',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HarrborButton(
                        label: 'Play',
                        icon: Icons.play_arrow_rounded,
                        onPressed: widget.onPlayOpening,
                      ),
                      const SizedBox(width: 8),
                      Switch(
                        value: look.openingAnimation,
                        onChanged: (v) =>
                            editor.change(HarrborSettingKeys.hubBootAnimation, v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: HarrborSegmented<DeviceKind>(
                key: const ValueKey('home_device'),
                expand: true,
                options: const [
                  HarrborOption(
                    value: DeviceKind.desktop,
                    label: 'Desktop',
                    icon: Icons.desktop_windows_outlined,
                  ),
                  HarrborOption(
                    value: DeviceKind.android,
                    label: 'Phone',
                    icon: Icons.phone_android_outlined,
                  ),
                ],
                value: _device,
                onChanged: (v) => setState(() => _device = v),
              ),
            ),
            SettingsGroup(
              title: 'Greeting',
              children: [
                SettingsBlock(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GreetingControls(editor: editor),
                      const SizedBox(height: 6),
                      LookSliderList(
                        editor: editor,
                        sliders: HomeElement.greeting.sliders,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            _StylePicker(editor: editor),
            if (dial)
              SettingsGroup(
                title: 'Dock button and dial',
                children: [
                  SettingsBlock(
                    child: LookSliderList(
                      editor: editor,
                      sliders: const [
                        LookSliders.dockSize,
                        LookSliders.dockHeight,
                        LookSliders.dockSide,
                      ],
                    ),
                  ),
                  SettingsBlock(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LookSliderList(
                          editor: editor,
                          sliders: const [
                            LookSliders.dialIconSize,
                            LookSliders.dialRings,
                            LookSliders.dialPerRing,
                            LookSliders.dialGap,
                            LookSliders.dialInner,
                          ],
                        ),
                        DialChoices(editor: editor),
                      ],
                    ),
                  ),
                ],
              )
            else
              SettingsGroup(
                title: 'Icons',
                children: [
                  SettingsBlock(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LookSliderList(
                          editor: editor,
                          sliders: HomeElement.icons.sliders,
                        ),
                        IconShapeChoice(editor: editor),
                        LookLine(
                          label: 'App names',
                          control: Switch(
                            value: look.iconNames,
                            onChanged: (v) =>
                                editor.change(HarrborSettingKeys.hubIconNames, v),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            SettingsGroup(
              title: 'Arrange apps',
              children: [
                AppArranger(
                  editor: editor,
                  items: hubItems(
                    modules: runtime.registry.enabledModulesFor(_device),
                    apps: runtime.installedApps.dialApps,
                    look: look,
                    includeHidden: true,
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

/// Dock or Menu, chosen by what they look like.
class _StylePicker extends StatelessWidget {
  const _StylePicker({required this.editor});

  final LookEditor editor;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final current = editor.look.layout;
    Widget card(HubLauncherLayout layout, String name, String about, Widget picture) {
      final on = current == layout;
      return Expanded(
        child: HarrborCard(
          key: ValueKey('style_${layout.name}'),
          variant: on ? HarrborCardVariant.accent : HarrborCardVariant.standard,
          padding: const EdgeInsets.all(12),
          onTap: () =>
              editor.change(HarrborSettingKeys.hubLauncherLayout, layout.name),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 72,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: t.groupFill,
                  borderRadius: BorderRadius.circular(t.radiusSm),
                ),
                child: picture,
              ),
              const SizedBox(height: 10),
              Text(
                name,
                style: TextStyle(
                  color: t.textTitle,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(about, style: TextStyle(color: t.textMuted, fontSize: 12)),
            ],
          ),
        ),
      );
    }

    Widget dot() => Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(color: t.textSecondary, shape: BoxShape.circle),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HarrborSectionHeader(title: 'Style'),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                card(
                  HubLauncherLayout.dial,
                  'Dock',
                  'One button opens your apps on a dial.',
                  Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned(
                        bottom: -46,
                        child: Container(
                          width: 104,
                          height: 104,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: t.buttonFill,
                          ),
                        ),
                      ),
                      Positioned(bottom: 24, left: 0, right: 0, child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [dot(), const SizedBox(width: 30), dot()],
                      )),
                      Positioned(bottom: 38, child: dot()),
                      Positioned(bottom: 5, child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: t.brandLightest,
                          shape: BoxShape.circle,
                        ),
                      )),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                card(
                  HubLauncherLayout.grid,
                  'Menu',
                  'Your apps sit on the home screen.',
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 4; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          dot(),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
