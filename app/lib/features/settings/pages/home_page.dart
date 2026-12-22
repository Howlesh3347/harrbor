import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../../hub/hub_screen.dart';
import '../../look/home_preview.dart';
import '../../look/look_controls.dart';
import '../../look/look_editor.dart';
import '../../look/look_panel.dart';
import '../settings_page.dart';

/// A live preview of the home screen on top. Whatever you tap or hold in it
/// shows its controls right below.
class HomeScreenPage extends StatefulWidget {
  const HomeScreenPage({
    super.key,
    required this.runtime,
    required this.onOpenEditor,
    required this.onPlayOpening,
    required this.onOpenWallpapers,
    this.beside = false,
  });

  final HarrborRuntime runtime;
  final VoidCallback onOpenEditor;
  final VoidCallback onPlayOpening;
  final VoidCallback onOpenWallpapers;
  final bool beside;

  @override
  State<HomeScreenPage> createState() => _HomeScreenPageState();
}

class _HomeScreenPageState extends State<HomeScreenPage> {
  late DeviceKind _device = widget.runtime.defaultDeviceKind;
  HubTarget _target = const HubTarget(HomeElement.greeting);

  void _select(HubTarget target) => setState(() => _target = target);

  /// The target as it exists now: switching between Dock and Menu, or hiding
  /// an app, can remove what was selected.
  HubTarget _present(HomeLook look, List<HubItem> items) {
    final id = _target.itemId;
    if (id != null) {
      if (items.any((i) => i.id == id)) return _target;
    } else if (_elements(look).contains(_target.element)) {
      return _target;
    }
    return const HubTarget(HomeElement.greeting);
  }

  static List<HomeElement> _elements(HomeLook look) => [
        HomeElement.logo,
        HomeElement.greeting,
        if (look.layout == HubLauncherLayout.dial) ...[
          HomeElement.dock,
          HomeElement.dial,
        ] else
          HomeElement.icons,
        HomeElement.wallpaper,
      ];

  Widget _viewer(LookEditor editor, HubTarget target) {
    final t = HarrborTheme.tokensOf(context);
    final runtime = widget.runtime;
    final screen = HomePreview.screenFor(context, runtime, _device);
    final parts = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final e in _elements(editor.look))
          HarrborButton(
            key: ValueKey('part_${e.name}'),
            label: e.label,
            compact: true,
            variant: target.itemId == null && target.element == e
                ? HarrborButtonVariant.primary
                : HarrborButtonVariant.secondary,
            onPressed: () => _select(HubTarget(e)),
          ),
      ],
    );
    final hint = Text(
      'Tap or hold a part to change it. Holding works on your real home '
      'screen too.',
      style: TextStyle(color: t.textMuted, fontSize: 12.5, height: 1.35),
    );
    final device = HarrborSegmented<DeviceKind>(
      key: const ValueKey('home_device'),
      options: const [
        HarrborOption(value: DeviceKind.desktop, label: 'Desktop'),
        HarrborOption(value: DeviceKind.android, label: 'Phone'),
      ],
      value: _device,
      onChanged: (v) => setState(() => _device = v),
    );
    final full = HarrborButton(
      key: const ValueKey('open_customise_canvas'),
      label: 'Full screen',
      icon: Icons.open_in_full_rounded,
      compact: true,
      onPressed: widget.onOpenEditor,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final tall = screen.width < screen.height;
        final maxHeight =
            MediaQuery.sizeOf(context).height * (tall ? 0.42 : 0.36);
        final height = tall
            ? maxHeight.clamp(200.0, 420.0)
            : (box.maxWidth * screen.height / screen.width)
                .clamp(120.0, maxHeight);
        final preview = SizedBox(
          key: const ValueKey('home_preview'),
          height: height,
          width: height * screen.width / screen.height,
          child: HomePreview(
            runtime: runtime,
            editor: editor,
            target: target,
            onSelect: _select,
          ),
        );
        if (tall) {
          return Row(
            children: [
              preview,
              const SizedBox(width: 14),
              Expanded(
                child: SizedBox(
                  height: height,
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(fit: BoxFit.scaleDown, child: device),
                        const SizedBox(height: 12),
                        parts,
                        const SizedBox(height: 12),
                        hint,
                        const SizedBox(height: 10),
                        full,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: preview),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [device, full],
            ),
            const SizedBox(height: 8),
            parts,
            if (box.maxWidth >= 560) ...[const SizedBox(height: 8), hint],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    return ListenableBuilder(
      listenable: Listenable.merge([
        runtime.settings,
        runtime.registry,
        runtime.installedApps,
        runtime.wallpapers,
      ]),
      builder: (context, _) {
        final editor = LookEditor(settings: runtime.settings, device: _device);
        final look = editor.look;
        final items = HomePreview.itemsFor(runtime, editor);
        final target = _present(look, items);
        return SettingsPageBody(
          title: SettingsPage.home.title,
          beside: widget.beside,
          pinned: _viewer(editor, target),
          children: [
            LookPanel(
              embedded: true,
              editor: editor,
              target: target,
              items: items,
              onClose: null,
              onNextWallpaper: runtime.wallpapers.nextWallpaper,
              onOpenWallpapers: widget.onOpenWallpapers,
              onSelect: _select,
            ),
            _StylePicker(editor: editor),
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
            SettingsGroup(
              children: [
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
                        onChanged: (v) => editor.change(
                            HarrborSettingKeys.hubBootAnimation, v),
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
