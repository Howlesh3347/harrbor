import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../hub/hub_screen.dart';
import '../settings/settings_page.dart';
import 'look_controls.dart';
import 'look_editor.dart';

/// Controls for one part of the home screen. The home screen opens it beside
/// the part you right-clicked or held, the live editor keeps it at the side, and
/// the Home screen page shows it under its preview.
class LookPanel extends StatelessWidget {
  const LookPanel({
    super.key,
    required this.editor,
    required this.target,
    required this.items,
    required this.onClose,
    required this.onNextWallpaper,
    required this.onOpenWallpapers,
    required this.onSelect,
    this.embedded = false,
  });

  /// Part of a page that scrolls by itself, instead of a floating panel.
  final bool embedded;
  final LookEditor editor;
  final HubTarget target;
  final List<HubItem> items;
  final VoidCallback? onClose;
  final VoidCallback onNextWallpaper;
  final VoidCallback onOpenWallpapers;
  final ValueChanged<HubTarget> onSelect;

  HubItem? get _item {
    for (final i in items) {
      if (i.id == target.itemId) return i;
    }
    return null;
  }

  Iterable<String> get _keys => [
        for (final s in target.element.sliders) s.key,
        ...switch (target.element) {
          HomeElement.logo => const [
              HarrborSettingKeys.hubBrandMark,
              HarrborSettingKeys.hubShowLogo,
            ],
          HomeElement.greeting => const [HarrborSettingKeys.hubGreetingMode],
          HomeElement.dial => const [
              HarrborSettingKeys.hubDialLabels,
              HarrborSettingKeys.hubRoundIcons,
              HarrborSettingKeys.hubVibrate,
            ],
          HomeElement.icons => const [
              HarrborSettingKeys.hubIconNames,
              HarrborSettingKeys.hubRoundIcons,
            ],
          _ => const <String>[],
        },
      ];

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final key = ValueKey('look_panel_${target.element.name}');
    final title = item?.label ?? target.element.label;
    void reset() => item == null
        ? editor.reset(_keys)
        : editor.setItemStyle(item.id, const ItemStyle());
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: item == null ? _element(context) : _app(item),
    );
    if (!embedded) {
      return HarrborPanel(
        key: key,
        title: title,
        onClose: onClose,
        onReset: reset,
        child: controls,
      );
    }
    return SettingsGroup(
      key: key,
      title: title,
      trailing: HarrborButton(
        key: const ValueKey('reset_element'),
        label: 'Reset',
        compact: true,
        variant: HarrborButtonVariant.ghost,
        onPressed: reset,
      ),
      children: [SettingsBlock(child: controls)],
    );
  }

  List<Widget> _app(HubItem item) => [
        AppIconControls(
          editor: editor,
          item: item,
          order: [for (final i in items) i.id],
          onHidden: onClose,
        ),
        const SizedBox(height: 12),
        HarrborButton(
          label: 'All icons',
          icon: Icons.tune_rounded,
          onPressed: () => onSelect(HubTarget(
            editor.look.layout == HubLauncherLayout.grid
                ? HomeElement.icons
                : HomeElement.dial,
          )),
        ),
      ];

  List<Widget> _element(BuildContext context) {
    final look = editor.look;
    final sliders = LookSliderList(
      editor: editor,
      sliders: target.element.sliders,
    );
    return switch (target.element) {
      HomeElement.logo => [
          LogoPicker(
            value: look.logoId,
            onChanged: (v) => editor.change(HarrborSettingKeys.hubBrandMark, v),
          ),
          LookLine(
            label: 'Show the logo',
            control: Switch(
              value: look.showLogo,
              onChanged: (v) => editor.change(HarrborSettingKeys.hubShowLogo, v),
            ),
          ),
          sliders,
        ],
      HomeElement.greeting => [GreetingControls(editor: editor), sliders],
      HomeElement.dock => [
          sliders,
          const SizedBox(height: 12),
          HarrborButton(
            label: 'Dial settings',
            icon: Icons.donut_large_rounded,
            onPressed: () => onSelect(const HubTarget(HomeElement.dial)),
          ),
        ],
      HomeElement.dial => [sliders, DialChoices(editor: editor)],
      HomeElement.icons => [
          sliders,
          IconShapeChoice(editor: editor),
          LookLine(
            label: 'App names',
            control: Switch(
              value: look.iconNames,
              onChanged: (v) => editor.change(HarrborSettingKeys.hubIconNames, v),
            ),
          ),
        ],
      HomeElement.wallpaper => [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              HarrborButton(
                label: 'Next',
                icon: Icons.skip_next_rounded,
                onPressed: onNextWallpaper,
              ),
              HarrborButton(
                label: 'All wallpapers',
                icon: Icons.collections_outlined,
                onPressed: onOpenWallpapers,
              ),
            ],
          ),
          sliders,
        ],
    };
  }
}
