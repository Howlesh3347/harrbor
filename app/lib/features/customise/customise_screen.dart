import 'dart:convert';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';
import '../hub/hub_screen.dart';

enum _CanvasSelection { general, wallpaper, greeting, dock }

/// Live drag-and-drop Customise canvas matching `customise-screen-mockup.png`.
///
/// Users edit a scaled live copy of their home screen directly: drag the greeting
/// vertically with snap guides, toggle the dial, hide/restore items via the
/// "Not shown" tray, right-click the dock for Glass / Opacity / Blur sliders,
/// switch between Desktop and Phone frames, apply theme presets, and Undo/Redo.
class CustomiseScreen extends StatefulWidget {
  const CustomiseScreen({
    super.key,
    required this.runtime,
    required this.initialDevice,
    required this.onClose,
    required this.onPreviewBoot,
  });

  final HarrborRuntime runtime;
  final DeviceKind initialDevice;
  final VoidCallback onClose;
  final VoidCallback onPreviewBoot;

  @override
  State<CustomiseScreen> createState() => _CustomiseScreenState();
}

class _CustomiseScreenState extends State<CustomiseScreen> {
  late DeviceKind _canvasDevice;
  _CanvasSelection _selection = _CanvasSelection.general;
  bool _dialPreviewOpen = false;
  bool _showGlassPopover = false;

  final List<Map<String, dynamic>> _undoStack = [];
  final List<Map<String, dynamic>> _redoStack = [];

  @override
  void initState() {
    super.initState();
    _canvasDevice = widget.initialDevice;
  }

  SettingsStore get _settings => widget.runtime.settings;

  void _pushUndo() {
    _undoStack.add(_settings.exportSnapshot());
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_settings.exportSnapshot());
    _settings.importSnapshot(_undoStack.removeLast());
    setState(() {});
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_settings.exportSnapshot());
    _settings.importSnapshot(_redoStack.removeLast());
    setState(() {});
  }

  void _setDeviceValue<T>(String key, T value) {
    _pushUndo();
    _settings.setDeviceOverride<T>(key, _canvasDevice, value);
    setState(() {});
  }

  void _setSharedValue<T>(String key, T value) {
    _pushUndo();
    _settings.setShared<T>(key, value);
    setState(() {});
  }

  void _applyThemePreset(String preset) {
    _pushUndo();
    switch (preset) {
      case 'umbrel':
        _settings.setDeviceOverride<String>(
          HarrborSettingKeys.hubGlassStyle,
          _canvasDevice,
          'frosted',
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubDockOpacity,
          _canvasDevice,
          0.72,
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubGlassBlur,
          _canvasDevice,
          20.0,
        );
        _settings.setDeviceOverride<String>(
          HarrborSettingKeys.hubBrandMark,
          _canvasDevice,
          'umbrella',
        );
        break;
      case 'clear':
        _settings.setDeviceOverride<String>(
          HarrborSettingKeys.hubGlassStyle,
          _canvasDevice,
          'clear',
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubDockOpacity,
          _canvasDevice,
          0.58,
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubGlassBlur,
          _canvasDevice,
          10.0,
        );
        break;
      case 'frosted':
        _settings.setDeviceOverride<String>(
          HarrborSettingKeys.hubGlassStyle,
          _canvasDevice,
          'frosted',
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubDockOpacity,
          _canvasDevice,
          0.82,
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubGlassBlur,
          _canvasDevice,
          26.0,
        );
        break;
      case 'midnight':
        _settings.setDeviceOverride<String>(
          HarrborSettingKeys.hubGlassStyle,
          _canvasDevice,
          'solid',
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubDockOpacity,
          _canvasDevice,
          0.95,
        );
        _settings.setDeviceOverride<double>(
          HarrborSettingKeys.hubGlassBlur,
          _canvasDevice,
          4.5,
        );
        _settings.setDeviceOverride<String>(
          HarrborSettingKeys.hubBrandMark,
          _canvasDevice,
          'night',
        );
        break;
    }
    setState(() {});
  }

  List<String> _hiddenIds() {
    final raw = _settings.resolve<String>(
      HarrborSettingKeys.hubHiddenItems,
      device: _canvasDevice,
      fallback: '[]',
    );
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => '$e').toList();
      }
    } catch (_) {}
    return [];
  }

  void _toggleHidden(String id) {
    _pushUndo();
    final list = _hiddenIds();
    if (list.contains(id)) {
      list.remove(id);
    } else {
      list.add(id);
    }
    _settings.setDeviceOverride<String>(
      HarrborSettingKeys.hubHiddenItems,
      _canvasDevice,
      jsonEncode(list),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final isWide = MediaQuery.of(context).size.width >= 900;

    final topStrip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xEE0B0C10),
        border: Border(bottom: BorderSide(color: t.borderSubtle, width: 0.6)),
      ),
      child: SafeArea(
        bottom: false,
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Customise',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                SegmentedButton<DeviceKind>(
                  segments: const [
                    ButtonSegment(
                      value: DeviceKind.desktop,
                      label: Text('Desktop'),
                      icon: Icon(Icons.desktop_windows_outlined, size: 16),
                    ),
                    ButtonSegment(
                      value: DeviceKind.android,
                      label: Text('Phone'),
                      icon: Icon(Icons.phone_android_outlined, size: 16),
                    ),
                  ],
                  selected: {_canvasDevice},
                  onSelectionChanged: (s) =>
                      setState(() => _canvasDevice = s.first),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('customise_undo'),
                  onPressed: _undoStack.isEmpty ? null : _undo,
                  icon: const Icon(Icons.undo, size: 16),
                  label: const Text('Undo'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('customise_redo'),
                  onPressed: _redoStack.isEmpty ? null : _redo,
                  icon: const Icon(Icons.redo, size: 16),
                  label: const Text('Redo'),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() {
                    _selection = _CanvasSelection.dock;
                    _showGlassPopover = !_showGlassPopover;
                  }),
                  icon: const Icon(Icons.tune, size: 16),
                  label: const Text('Glass'),
                ),
                FilledButton(
                  key: const ValueKey('customise_done'),
                  onPressed: widget.onClose,
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final canvasArea = _buildCanvas(t);
    final inspector = _buildInspector(t);

    return ColoredBox(
      color: const Color(0xF507070A),
      child: Column(
        children: [
          topStrip,
          Expanded(
            child: isWide
                ? Row(
                    children: [
                      Expanded(child: canvasArea),
                      Container(
                        width: 320,
                        decoration: BoxDecoration(
                          color: const Color(0xEE0B0C10),
                          border: Border(
                            left: BorderSide(color: t.borderSubtle, width: 0.6),
                          ),
                        ),
                        child: inspector,
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(flex: 5, child: canvasArea),
                      Expanded(
                        flex: 4,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xEE0B0C10),
                            border: Border(
                              top: BorderSide(color: t.borderSubtle, width: 0.6),
                            ),
                          ),
                          child: inspector,
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvas(HarrborThemeTokens t) {
    final displayName = _settings.resolve<String>(
      HarrborSettingKeys.hubDisplayName,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultDisplayName,
    );
    final brandMark = _settings.resolve<String>(
      HarrborSettingKeys.hubBrandMark,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultBrandMark,
    );
    final wallpaperId = _settings.resolve<String>(
      HarrborSettingKeys.hubWallpaperId,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultWallpaperId,
    );
    final greetingOffset = _settings.resolve<double>(
      HarrborSettingKeys.hubGreetingOffset,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultGreetingOffset,
    );
    final dockScale = _settings.resolve<double>(
      HarrborSettingKeys.hubDockScale,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultDockScale,
    );
    final dockOpacity = _settings.resolve<double>(
      HarrborSettingKeys.hubDockOpacity,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultDockOpacity,
    );
    final glassBlur = _settings.resolve<double>(
      HarrborSettingKeys.hubGlassBlur,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultGlassBlur,
    );
    final isPhoneFrame = _canvasDevice == DeviceKind.android;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final maxH = constraints.maxHeight;
            final double frameW;
            final double frameH;
            if (isPhoneFrame) {
              frameH = maxH.clamp(320.0, 660.0);
              frameW = (frameH * 0.48).clamp(240.0, maxW);
            } else {
              final targetW = maxW.clamp(320.0, 960.0);
              final targetH = targetW / 1.6;
              if (targetH > maxH) {
                frameH = maxH;
                frameW = maxH * 1.6;
              } else {
                frameW = targetW;
                frameH = targetH;
              }
            }

            final dockSize = (isPhoneFrame ? 50.0 : 58.0) * dockScale;

            return Container(
              width: frameW,
              height: frameH,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(isPhoneFrame ? 34 : 22),
                border: Border.all(
                  color: _selection == _CanvasSelection.wallpaper
                      ? t.brandLightest
                      : const Color(0x33FFFFFF),
                  width: _selection == _CanvasSelection.wallpaper ? 2 : 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0xAA000000),
                    blurRadius: 48,
                    offset: Offset(0, 16),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(isPhoneFrame ? 32 : 20),
                child: GestureDetector(
                  onTap: () => setState(() {
                    _selection = _CanvasSelection.wallpaper;
                    _showGlassPopover = false;
                  }),
                  child: HarrborWallpaperBackdrop(
                    wallpaperId: wallpaperId,
                    photoFile: widget.runtime.wallpapers.activePhotoFile,
                    cacheWidth: 1280,
                    child: Stack(
                      children: [
                        // Subtle snap guides when greeting is selected.
                        if (_selection == _CanvasSelection.greeting) ...[
                          for (final stop in [0.10, 0.16, 0.34])
                            Positioned(
                              top: frameH * stop,
                              left: 24,
                              right: 24,
                              child: const Divider(
                                height: 1,
                                color: Color(0x44FFFFFF),
                              ),
                            ),
                        ],

                        // Draggable brand mark & greeting block.
                        Positioned(
                          top: frameH * greetingOffset,
                          left: 20,
                          right: 20,
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _selection = _CanvasSelection.greeting;
                              _showGlassPopover = false;
                            }),
                            onVerticalDragStart: (_) => _pushUndo(),
                            onVerticalDragUpdate: (d) {
                              var next = greetingOffset + d.delta.dy / frameH;
                              for (final snap in [0.10, 0.16, 0.34]) {
                                if ((next - snap).abs() < 0.015) next = snap;
                              }
                              _settings.setDeviceOverride<double>(
                                HarrborSettingKeys.hubGreetingOffset,
                                _canvasDevice,
                                next.clamp(0.06, 0.44),
                              );
                              setState(
                                () => _selection = _CanvasSelection.greeting,
                              );
                            },
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color:
                                        _selection == _CanvasSelection.greeting
                                            ? t.brandLightest
                                            : Colors.transparent,
                                    width: 1.5,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    HarrborBrandMark(
                                      markId: brandMark,
                                      size: isPhoneFrame ? 24 : 34,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Good evening, $displayName.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: isPhoneFrame ? 15 : 26,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.4,
                                        shadows: const [
                                          Shadow(
                                            color: Color(0x88000000),
                                            blurRadius: 12,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Interactive preview hint.
                        if (_selection == _CanvasSelection.general)
                          const Positioned(
                            top: 12,
                            left: 14,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color(0x99000000),
                                borderRadius:
                                    BorderRadius.all(Radius.circular(999)),
                              ),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                child: Text(
                                  'Drag greeting · Tap dock · Right-click for Glass',
                                  style: TextStyle(
                                    color: Color(0xCCFFFFFF),
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                          ),

                        // Scaled dial fan preview when dock is clicked.
                        if (_dialPreviewOpen)
                          Positioned(
                            bottom: -frameH * 0.22,
                            left: (frameW - frameW * 0.56) / 2,
                            width: frameW * 0.56,
                            height: frameW * 0.56,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black.withAlpha(
                                    (dockOpacity * 190).round(),
                                  ),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0x28FFFFFF),
                                  ),
                                ),
                              ),
                            ),
                          ),

                        // Selectable dock button preview.
                        Positioned(
                          bottom: 22,
                          left: (frameW - dockSize) / 2,
                          width: dockSize,
                          height: dockSize,
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _selection = _CanvasSelection.dock;
                              _dialPreviewOpen = !_dialPreviewOpen;
                            }),
                            onSecondaryTap: () => setState(() {
                              _selection = _CanvasSelection.dock;
                              _showGlassPopover = !_showGlassPopover;
                            }),
                            onLongPress: () => setState(() {
                              _selection = _CanvasSelection.dock;
                              _showGlassPopover = !_showGlassPopover;
                            }),
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF0C0C10).withAlpha(
                                  (dockOpacity * 255).round(),
                                ),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _selection == _CanvasSelection.dock
                                      ? t.brandLightest
                                      : const Color(0x33FFFFFF),
                                  width: _selection == _CanvasSelection.dock
                                      ? 2
                                      : 1,
                                ),
                              ),
                              child: Center(
                                child: SizedBox(
                                  width: dockSize * 0.42,
                                  height: dockSize * 0.32,
                                  child: FittedBox(
                                    child: CustomPaint(
                                      size: const Size(26, 20),
                                      painter: HarrborDialIconPainter(
                                        color: Colors.white,
                                        isOpen: _dialPreviewOpen,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Compact floating right-click popover with the 2 sliders.
                        if (_showGlassPopover)
                          Positioned(
                            right: 16,
                            bottom: 16,
                            width: 240,
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xEB0E0F14),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: const Color(0x26FFFFFF),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Glass & Sliders',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => setState(
                                          () => _showGlassPopover = false,
                                        ),
                                        icon: const Icon(
                                          Icons.close,
                                          size: 16,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    'Dock opacity (${(dockOpacity * 100).round()}%)',
                                    style: TextStyle(
                                      color: t.textLabel,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                  Slider(
                                    value: dockOpacity.clamp(0.5, 1.0),
                                    min: 0.5,
                                    max: 1.0,
                                    onChanged: (v) => _setDeviceValue<double>(
                                      HarrborSettingKeys.hubDockOpacity,
                                      v,
                                    ),
                                  ),
                                  Text(
                                    'Window blur (${glassBlur.round()} px)',
                                    style: TextStyle(
                                      color: t.textLabel,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                  Slider(
                                    value: glassBlur.clamp(0.0, 30.0),
                                    min: 0.0,
                                    max: 30.0,
                                    onChanged: (v) => _setDeviceValue<double>(
                                      HarrborSettingKeys.hubGlassBlur,
                                      v,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildInspector(HarrborThemeTokens t) {
    final brandMark = _settings.resolve<String>(
      HarrborSettingKeys.hubBrandMark,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultBrandMark,
    );
    final dockScale = _settings.resolve<double>(
      HarrborSettingKeys.hubDockScale,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultDockScale,
    );
    final greetingOffset = _settings.resolve<double>(
      HarrborSettingKeys.hubGreetingOffset,
      device: _canvasDevice,
      fallback: HarrborSettingKeys.defaultGreetingOffset,
    );
    final layout = HubLauncherLayout.fromStorage(
      _settings.resolve<String>(
        HarrborSettingKeys.hubLauncherLayout,
        device: _canvasDevice,
        fallback: HarrborSettingKeys.defaultLauncherLayout,
      ),
    );
    final hidden = _hiddenIds();
    final wp = widget.runtime.wallpapers;
    final syncedWallpapers = wp.items.where((e) => e.localFile != null).toList();

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (sel, label) in const [
              (_CanvasSelection.general, 'Themes'),
              (_CanvasSelection.wallpaper, 'Wallpaper'),
              (_CanvasSelection.greeting, 'Greeting'),
              (_CanvasSelection.dock, 'Dock & Dial'),
            ])
              ChoiceChip(
                label: Text(label, style: const TextStyle(fontSize: 12)),
                selected: _selection == sel,
                onSelected: (_) => setState(() => _selection = sel),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_selection == _CanvasSelection.general) ...[
          _inspectorHeading('THEMES', t),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (id, label) in const [
                ('umbrel', 'Umbrel Original'),
                ('clear', 'Clear Glass'),
                ('frosted', 'Frosted'),
                ('midnight', 'Midnight'),
              ])
                OutlinedButton(
                  onPressed: () => _applyThemePreset(id),
                  child: Text(label),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _inspectorHeading('HOME STYLE', t),
          SegmentedButton<HubLauncherLayout>(
            segments: const [
              ButtonSegment(value: HubLauncherLayout.dial, label: Text('Dock')),
              ButtonSegment(value: HubLauncherLayout.grid, label: Text('Menu')),
            ],
            selected: {layout},
            onSelectionChanged: (s) => _setDeviceValue<String>(
              HarrborSettingKeys.hubLauncherLayout,
              s.first.name,
            ),
          ),
          const SizedBox(height: 18),
          _inspectorHeading('OPENING ANIMATION', t),
          OutlinedButton.icon(
            onPressed: widget.onPreviewBoot,
            icon: const Icon(Icons.play_arrow, size: 17),
            label: const Text('Play opening animation'),
          ),
        ],
        if (_selection == _CanvasSelection.wallpaper) ...[
          _inspectorHeading('WALLPAPER STRIP', t),
          if (syncedWallpapers.isEmpty)
            Text(
              'Sign in to sync your Google Drive wallpapers.',
              style: TextStyle(color: t.textMuted, fontSize: 12.5),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in syncedWallpapers)
                  GestureDetector(
                    onTap: () => wp.selectWallpaper(item.id),
                    child: Container(
                      width: 84,
                      height: 54,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: wp.activeItem?.id == item.id
                              ? t.brandLightest
                              : const Color(0x22FFFFFF),
                          width: wp.activeItem?.id == item.id ? 2 : 0.8,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          item.localFile!,
                          cacheWidth: 240,
                          filterQuality: FilterQuality.low,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          _inspectorHeading('ROTATION', t),
          Wrap(
            spacing: 6,
            children: [
              for (final (mins, label) in const [
                (0, 'Off'),
                (15, '15m'),
                (30, '30m'),
                (60, '60m'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: wp.rotationMinutes == mins,
                  onSelected: (_) => _setSharedValue<int>(
                    HarrborSettingKeys.wallpaperRotationMinutes,
                    mins,
                  ),
                ),
            ],
          ),
        ],
        if (_selection == _CanvasSelection.greeting) ...[
          _inspectorHeading('HEIGHT ON SCREEN', t),
          Wrap(
            spacing: 6,
            children: [
              for (final (stop, label) in const [
                (0.10, 'Top'),
                (0.16, 'Default'),
                (0.34, 'Middle'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: (greetingOffset - stop).abs() < 0.02,
                  onSelected: (_) => _setDeviceValue<double>(
                    HarrborSettingKeys.hubGreetingOffset,
                    stop,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _inspectorHeading('LOGO MARK', t),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (id, label) in HarrborBrandMark.options)
                ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 11.5)),
                  selected: brandMark == id,
                  onSelected: (_) => _setDeviceValue<String>(
                    HarrborSettingKeys.hubBrandMark,
                    id,
                  ),
                ),
            ],
          ),
        ],
        if (_selection == _CanvasSelection.dock) ...[
          _inspectorHeading('DOCK BUTTON SIZE', t),
          Wrap(
            spacing: 6,
            children: [
              for (final (scale, label) in const [
                (0.85, '100%'),
                (0.95, '110%'),
                (1.0, '120%'),
                (1.12, '130%'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: (dockScale - scale).abs() < 0.03,
                  onSelected: (_) => _setDeviceValue<double>(
                    HarrborSettingKeys.hubDockScale,
                    scale,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _inspectorHeading('SHOWN / NOT SHOWN TRAY', t),
          Text(
            'Tap any item to hide or restore it on the ${_canvasDevice.label} dial.',
            style: TextStyle(color: t.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in widget.runtime.registry.modules)
                if (!m.isCoreProtected)
                  FilterChip(
                    avatar: Icon(m.icon, size: 15),
                    label: Text(m.displayName),
                    selected: !hidden.contains(m.id),
                    onSelected: (_) => _toggleHidden(m.id),
                  ),
              for (final app in widget.runtime.installedApps.apps)
                FilterChip(
                  avatar: Icon(iconForAppKey(app.iconKey), size: 15),
                  label: Text(app.name),
                  selected: !hidden.contains('app:${app.id}'),
                  onSelected: (_) => _toggleHidden('app:${app.id}'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _inspectorHeading(String text, HarrborThemeTokens t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: t.textLabel,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}
