import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../hub/hub_screen.dart';
import 'look_controls.dart';
import 'look_editor.dart';

/// What belongs to the home screen as a whole, shown in the editor while no
/// part is selected: its style, the order of apps, hidden parts and the opening
/// animation. Everything else is in the panel of the part itself.
class HomeOptions extends StatelessWidget {
  const HomeOptions({
    super.key,
    required this.editor,
    required this.items,
    required this.onPlayOpening,
  });

  final LookEditor editor;

  /// Every app, including hidden ones.
  final List<HubItem> items;
  final VoidCallback onPlayOpening;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final look = editor.look;
    // Something hidden cannot be tapped, so it comes back from here.
    final hidden = [
      if (!look.showLogo)
        ('Logo', () => editor.change(HarrborSettingKeys.hubShowLogo, true)),
      if (look.greetingMode == HubGreetingMode.hidden)
        (
          'Greeting',
          () => editor.change(
                HarrborSettingKeys.hubGreetingMode,
                HubGreetingMode.timeOfDay.name,
              ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Tap a part of the picture to change it. Drag the greeting to move it.',
          style: TextStyle(color: t.textMuted, fontSize: 12.5, height: 1.4),
        ),
        const SizedBox(height: 16),
        for (final (name, show) in hidden)
          LookLine(
            label: '$name is hidden',
            control: HarrborButton(
              key: ValueKey('show_${name.toLowerCase()}'),
              label: 'Show again',
              compact: true,
              onPressed: show,
            ),
          ),
        if (hidden.isNotEmpty) const SizedBox(height: 16),
        _StylePicker(editor: editor),
        const HarrborSectionHeader(title: 'Apps'),
        AppArranger(editor: editor, items: items),
        const SizedBox(height: 14),
        LookLine(
          label: 'Opening animation',
          control: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HarrborIconButton(
                icon: Icons.play_arrow_rounded,
                label: 'Play the opening animation',
                onPressed: onPlayOpening,
              ),
              Switch(
                key: const ValueKey('opening_animation'),
                value: look.openingAnimation,
                onChanged: (v) =>
                    editor.change(HarrborSettingKeys.hubBootAnimation, v),
              ),
            ],
          ),
        ),
      ],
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
