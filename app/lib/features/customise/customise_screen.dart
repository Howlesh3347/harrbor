import 'dart:math' as math;

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';
import '../hub/hub_screen.dart';
import '../look/look_editor.dart';
import '../look/look_panel.dart';
import '../settings/pages/themes_page.dart';

/// Live editor: the real home screen for the desktop or the phone, scaled to
/// fit, with the panel of whatever you tap beside it.
class CustomiseScreen extends StatefulWidget {
  const CustomiseScreen({
    super.key,
    required this.runtime,
    required this.initialDevice,
    required this.onClose,
    required this.onOpenWallpapers,
  });

  final HarrborRuntime runtime;
  final DeviceKind initialDevice;
  final VoidCallback onClose;
  final VoidCallback onOpenWallpapers;

  @override
  State<CustomiseScreen> createState() => _CustomiseScreenState();
}

class _CustomiseScreenState extends State<CustomiseScreen> {
  late DeviceKind _device = widget.initialDevice;

  /// Null shows the themes.
  HubTarget? _target;
  bool _dialOpen = false;
  final List<Map<String, Object?>> _undo = [];
  final List<Map<String, Object?>> _redo = [];

  static const int _undoSteps = 50;

  SettingsStore get _settings => widget.runtime.settings;

  LookEditor get _editor => LookEditor(
        settings: _settings,
        device: _device,
        onBeforeChange: _remember,
      );

  void _remember() {
    _undo.add(_settings.exportSnapshot());
    if (_undo.length > _undoSteps) _undo.removeAt(0);
    _redo.clear();
  }

  void _step(List<Map<String, Object?>> from, List<Map<String, Object?>> to) {
    if (from.isEmpty) return;
    to.add(_settings.exportSnapshot());
    _settings.importSnapshot(from.removeLast());
    setState(() {});
  }

  void _select(HubTarget? target) => setState(() {
        _target = target;
        _dialOpen = target != null &&
            (target.element == HomeElement.dial ||
                (target.itemId != null &&
                    _editor.look.layout == HubLauncherLayout.dial));
      });

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborBackHandler(
      onBack: () {
        if (_target == null) return false;
        _select(null);
        return true;
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([
          _settings,
          widget.runtime.wallpapers,
          widget.runtime.registry,
          widget.runtime.installedApps,
        ]),
        builder: (context, _) => ColoredBox(
          color: t.canvas,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 900;
                final canvas = Padding(
                  padding: EdgeInsets.all(wide ? 24 : 12),
                  child: _canvas(t),
                );
                final side = _side(t);
                return Column(
                  children: [
                    _toolbar(t, wide),
                    Expanded(
                      child: wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: canvas),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(0, 12, 24, 24),
                                  child: SizedBox(
                                    width: 330,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: side,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                Expanded(flex: 5, child: canvas),
                                Expanded(
                                  flex: 5,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: side,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolbar(HarrborThemeTokens t, bool wide) {
    final device = HarrborSegmented<DeviceKind>(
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
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HarrborIconButton(
          key: const ValueKey('customise_undo'),
          icon: Icons.undo_rounded,
          label: 'Undo',
          onPressed: _undo.isEmpty ? null : () => _step(_undo, _redo),
        ),
        HarrborIconButton(
          key: const ValueKey('customise_redo'),
          icon: Icons.redo_rounded,
          label: 'Redo',
          onPressed: _redo.isEmpty ? null : () => _step(_redo, _undo),
        ),
        const SizedBox(width: 8),
        HarrborButton(
          key: const ValueKey('customise_done'),
          label: 'Done',
          variant: HarrborButtonVariant.primary,
          onPressed: widget.onClose,
        ),
      ],
    );
    final title = Text(
      'Edit home screen',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: t.textHeading,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 24 : 14, 12, wide ? 24 : 14, 4),
      child: wide
          ? Row(children: [
              Expanded(child: Align(alignment: Alignment.centerLeft, child: title)),
              device,
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: actions),
              ),
            ])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [Expanded(child: title), actions]),
                const SizedBox(height: 8),
                Center(child: device),
              ],
            ),
    );
  }

  List<HubItem> get _items => hubItems(
        modules: widget.runtime.registry.enabledModulesFor(_device),
        apps: widget.runtime.installedApps.dialApps,
        look: _editor.look,
      );

  Widget _canvas(HarrborThemeTokens t) {
    final phone = _device == DeviceKind.android;
    final here = MediaQuery.sizeOf(context);
    // This device's own shape when editing it, so the preview is exact.
    final screen = _device == widget.initialDevice &&
            (here.width < here.height) == phone
        ? here
        : (phone ? const Size(390, 844) : const Size(1440, 900));
    final wp = widget.runtime.wallpapers;
    final radius = BorderRadius.circular(phone ? 44 : 28);
    return Center(
      child: FittedBox(
        child: Container(
          width: screen.width,
          height: screen.height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: radius),
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: t.borderStrong,
              width: math.max(1, screen.width / 700),
            ),
          ),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: screen,
              padding: EdgeInsets.zero,
              viewPadding: EdgeInsets.zero,
              viewInsets: EdgeInsets.zero,
            ),
            child: HubScreen(
              look: _editor.look,
              items: _items,
              photoFile: wp.activePhotoFile,
              frame: wp.frameFor(wp.activeItem?.id, _device),
              editing: true,
              selected: _target,
              isDialOpen: _dialOpen,
              onToggleDial: () => _select(
                HubTarget(_dialOpen ? HomeElement.dock : HomeElement.dial),
              ),
              onContext: (target, _) => _select(target),
              onDragGreetingStart: () {
                _remember();
                _select(const HubTarget(HomeElement.greeting));
              },
              onDragGreeting: (share) => _editor.write(
                LookSliders.greetingHeight.key,
                (_editor.look(LookSliders.greetingHeight) + share).clamp(
                  LookSliders.greetingHeight.min,
                  LookSliders.greetingHeight.max,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _side(HarrborThemeTokens t) {
    final target = _target;
    if (target != null) {
      return LookPanel(
        editor: _editor,
        target: target,
        items: _items,
        onClose: () => _select(null),
        onNextWallpaper: widget.runtime.wallpapers.nextWallpaper,
        onOpenWallpapers: widget.onOpenWallpapers,
        onSelect: _select,
      );
    }
    return HarrborPanel(
      title: 'Themes',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tap the logo, greeting, dock button or wallpaper to change it. '
            'Drag the greeting to move it.',
            style: TextStyle(color: t.textMuted, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 14),
          ThemeGallery(
            runtime: widget.runtime,
            compact: true,
            onBeforeApply: _remember,
          ),
        ],
      ),
    );
  }
}
