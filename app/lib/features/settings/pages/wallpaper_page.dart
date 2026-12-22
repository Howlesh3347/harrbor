import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../../../services/wallpaper_manager.dart';
import '../../look/look_controls.dart';
import '../../look/look_editor.dart';
import '../settings_page.dart';

/// Gallery, rotation and look of the wallpaper.
class WallpaperPage extends StatelessWidget {
  const WallpaperPage({
    super.key,
    required this.runtime,
    required this.onAdjust,
    this.beside = false,
  });

  final HarrborRuntime runtime;
  final ValueChanged<HarrborWallpaperItem> onAdjust;
  final bool beside;

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Add wallpapers',
      type: FileType.image,
    );
    final files = [
      for (final f in picked)
        if (f.path != null) File(f.path!),
    ];
    if (files.isEmpty) return;
    try {
      final n = await runtime.wallpapers.upload(files);
      runtime.notifications.show(
        title: n == 1 ? 'Wallpaper added' : '$n wallpapers added',
        message: 'Kept in original quality on your Drive.',
        icon: Icons.wallpaper_outlined,
      );
    } catch (err) {
      runtime.notifications.show(
        title: 'Could not add the wallpaper',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  Future<void> _remove(BuildContext context, HarrborWallpaperItem item) async {
    final sure = await showHarrborDialog<bool>(
      context: context,
      title: 'Delete ${item.name}?',
      message: 'It moves to Trash in Files, where you can restore it for 30 days.',
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Delete',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
    );
    if (sure != true) return;
    try {
      await runtime.wallpapers.remove(item);
    } catch (err) {
      runtime.notifications.show(
        title: 'Could not delete the wallpaper',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wp = runtime.wallpapers;
    return ListenableBuilder(
      listenable: Listenable.merge([wp, runtime.settings, runtime.connection]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final columns = box.maxWidth >= 560 ? 3 : 2;
          final tiles = <Widget>[
            for (final item in wp.collection)
              _GalleryTile(
                key: ValueKey('wallpaper_${item.id}'),
                manager: wp,
                item: item,
                onUse: () => wp.selectWallpaper(item.id),
                onAdjust: item.localFile == null ? null : () => onAdjust(item),
                onDelete: item.group == 'yours' && item.paths.isNotEmpty
                    ? () => _remove(context, item)
                    : null,
              ),
            if (runtime.connection.isConnected)
              _UploadTile(busy: wp.isUploading, onTap: _upload),
          ];
          return SettingsPageBody(
            title: SettingsPage.wallpaper.title,
            beside: beside,
            children: [
              SettingsGroup(
                children: [
                  HarrborSettingsRow(
                    icon: Icons.schedule_outlined,
                    highlighted: wp.rotationMinutes > 0,
                    title: 'Rotate wallpapers',
                    subtitle: wp.rotationMinutes > 0
                        ? 'All your devices show the same picture. Choose one below to stop.'
                        : 'Changes the picture by itself, the same on all your devices.',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MinutesField(
                          value: wp.rotationEvery,
                          onSaved: (m) {
                            if (wp.rotationMinutes > 0) {
                              wp.setRotation(m);
                            } else {
                              runtime.settings.setShared<int>(
                                HarrborSettingKeys.wallpaperRotationEvery,
                                m,
                              );
                            }
                          },
                        ),
                        const SizedBox(width: 10),
                        Switch(
                          key: const ValueKey('wallpaper_rotate'),
                          value: wp.rotationMinutes > 0,
                          onChanged: (on) =>
                              wp.setRotation(on ? wp.rotationEvery : 0),
                        ),
                      ],
                    ),
                  ),
                  HarrborSettingsRow(
                    icon: Icons.collections_outlined,
                    title: 'Collection',
                    subtitle: 'Pictures to show below and to rotate through.',
                    trailing: HarrborSegmented<String>(
                      options: const [
                        HarrborOption(value: 'yours', label: 'Yours'),
                        HarrborOption(value: 'umbrel', label: 'Umbrel'),
                        HarrborOption(value: 'all', label: 'All'),
                      ],
                      value: wp.activeGroup,
                      onChanged: (v) => runtime.settings.setShared<String>(
                        HarrborSettingKeys.wallpaperGroup,
                        v,
                      ),
                    ),
                  ),
                ],
              ),
              if (tiles.isEmpty)
                const HarrborEmptyState(
                  icon: Icons.wallpaper_outlined,
                  title: 'No wallpapers yet',
                  message: 'Sign in to load your wallpapers from Drive.',
                ),
              // One list entry per line, so far-away pictures are not loaded.
              for (var i = 0; i < tiles.length; i += columns)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var c = 0; c < columns; c++) ...[
                        if (c > 0) const SizedBox(width: 14),
                        Expanded(
                          child: i + c < tiles.length
                              ? tiles[i + c]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              SettingsGroup(
                title: 'On the home screen',
                children: [
                  SettingsBlock(
                    child: LookSliderList(
                      editor: LookEditor(
                        settings: runtime.settings,
                        device: runtime.defaultDeviceKind,
                      ),
                      sliders: HomeElement.wallpaper.sliders,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    super.key,
    required this.manager,
    required this.item,
    required this.onUse,
    required this.onAdjust,
    required this.onDelete,
  });

  final WallpaperManager manager;
  final HarrborWallpaperItem item;
  final VoidCallback onUse;
  final VoidCallback? onAdjust;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final showing = manager.activeItem?.id == item.id;
    final framed = !manager.frameFor(item.id, DeviceKind.desktop).isDefault ||
        !manager.frameFor(item.id, DeviceKind.android).isDefault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          selected: showing,
          label: 'Use ${item.name}',
          child: GestureDetector(
            onTap: onUse,
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(t.radiusMd),
                  border: Border.all(
                    color: showing ? t.brandLightest : t.cardBorder,
                    width: showing ? 2 : 0.8,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(t.radiusMd),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: t.groupFill),
                      WallpaperThumb(manager: manager, item: item),
                      if (showing)
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: t.menuFill,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              child: Text(
                                manager.rotationMinutes > 0
                                    ? 'Showing now'
                                    : 'In use',
                                style: TextStyle(
                                  color: t.brandLightest,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: HarrborButton(
                label: framed ? 'Adjusted' : 'Adjust',
                compact: true,
                expand: true,
                onPressed: onAdjust,
              ),
            ),
            if (onDelete != null) ...[
              const SizedBox(width: 4),
              HarrborIconButton(
                icon: Icons.delete_outline_rounded,
                label: 'Delete ${item.name}',
                onPressed: onDelete,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Small preview: from this device when the picture is here, otherwise the
/// server's preview, so the gallery is complete without downloading it all.
class WallpaperThumb extends StatelessWidget {
  const WallpaperThumb({super.key, required this.manager, required this.item});

  final WallpaperManager manager;
  final HarrborWallpaperItem item;

  @override
  Widget build(BuildContext context) {
    Widget missing(BuildContext _, Object __, StackTrace? ___) =>
        const Center(child: Icon(Icons.image_outlined, size: 22));
    final local = item.localFile;
    if (local != null) {
      return Image.file(
        local,
        cacheWidth: 480,
        fit: BoxFit.cover,
        errorBuilder: missing,
      );
    }
    return Image.network(
      manager.thumbUrlFor(item),
      headers: manager.authHeaders,
      cacheWidth: 480,
      fit: BoxFit.cover,
      errorBuilder: missing,
    );
  }
}

class _UploadTile extends StatelessWidget {
  const _UploadTile({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return AspectRatio(
      aspectRatio: 16 / 10,
      child: HarrborCard(
        variant: HarrborCardVariant.inset,
        padding: EdgeInsets.zero,
        onTap: busy ? null : onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(Icons.add_rounded, color: t.textSecondary),
              const SizedBox(height: 6),
              Text(
                busy ? 'Uploading' : 'Upload',
                style: TextStyle(color: t.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Every __ min": 1 minute to 7 days.
class _MinutesField extends StatefulWidget {
  const _MinutesField({required this.value, required this.onSaved});

  final int value;
  final ValueChanged<int> onSaved;

  @override
  State<_MinutesField> createState() => _MinutesFieldState();
}

class _MinutesFieldState extends State<_MinutesField> {
  late final _controller = TextEditingController(text: '${widget.value}');

  @override
  void didUpdateWidget(covariant _MinutesField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) _controller.text = '${widget.value}';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final minutes = (int.tryParse(_controller.text) ?? 0).clamp(0, 10080);
    if (minutes < 1) {
      _controller.text = '${widget.value}';
      return;
    }
    _controller.text = '$minutes';
    if (minutes != widget.value) widget.onSaved(minutes);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final style = TextStyle(color: t.textMuted, fontSize: 13);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Every', style: style),
        const SizedBox(width: 8),
        SizedBox(
          width: 68,
          child: Focus(
            onFocusChange: (focused) {
              if (!focused) _save();
            },
            child: HarrborField(
              key: const ValueKey('wallpaper_minutes'),
              controller: _controller,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ],
              onSubmitted: (_) => _save(),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text('min', style: style),
      ],
    );
  }
}

/// Chooses which part of one picture the desktop and the phone show.
class WallpaperAdjustPage extends StatefulWidget {
  const WallpaperAdjustPage({
    super.key,
    required this.manager,
    required this.item,
    required this.onDone,
    this.beside = false,
  });

  final WallpaperManager manager;
  final HarrborWallpaperItem item;
  final VoidCallback onDone;
  final bool beside;

  @override
  State<WallpaperAdjustPage> createState() => _WallpaperAdjustPageState();
}

class _WallpaperAdjustPageState extends State<WallpaperAdjustPage> {
  late final Map<DeviceKind, WallpaperFrame> _frames = {
    for (final d in DeviceKind.values) d: widget.manager.frameFor(widget.item.id, d),
  };

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return SettingsPageBody(
      title: 'Adjust ${widget.item.name}',
      beside: widget.beside,
      children: [
        Text(
          'Drag the picture to choose the part you see.',
          style: TextStyle(color: t.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 24,
          runSpacing: 24,
          children: [
            _frame(DeviceKind.desktop, 'Desktop', const Size(384, 240)),
            _frame(DeviceKind.android, 'Phone', const Size(150, 325)),
          ],
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            HarrborButton(
              key: const ValueKey('save_frames'),
              label: 'Save',
              variant: HarrborButtonVariant.primary,
              onPressed: () {
                widget.manager.saveFrames(widget.item.id, _frames);
                widget.onDone();
              },
            ),
            HarrborButton(label: 'Cancel', onPressed: widget.onDone),
          ],
        ),
      ],
    );
  }

  Widget _frame(DeviceKind device, String label, Size size) {
    final frame = _frames[device]!;
    void update(WallpaperFrame next) => setState(() => _frames[device] = next);
    return LayoutBuilder(
      builder: (context, box) {
        final scale =
            box.maxWidth < size.width ? box.maxWidth / size.width : 1.0;
        final w = size.width * scale;
        return SizedBox(
          width: w < 240 ? (box.maxWidth < 240 ? box.maxWidth : 240) : w,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HarrborSectionHeader(
                title: label,
                trailing: HarrborButton(
                  label: 'Reset',
                  compact: true,
                  variant: HarrborButtonVariant.ghost,
                  onPressed: frame.isDefault
                      ? null
                      : () => update(const WallpaperFrame()),
                ),
              ),
              Center(
                child: FrameCanvas(
                  key: ValueKey('frame_${device.name}'),
                  file: widget.item.localFile!,
                  size: size * scale,
                  frame: frame,
                  onChanged: update,
                ),
              ),
              const SizedBox(height: 12),
              HarrborSegmented<bool>(
                expand: true,
                options: const [
                  HarrborOption(value: false, label: 'Fill screen'),
                  HarrborOption(value: true, label: 'Whole picture'),
                ],
                value: frame.whole,
                onChanged: (v) => update(frame.copyWith(whole: v)),
              ),
              const SizedBox(height: 12),
              HarrborSlider(
                label: 'Zoom',
                value: frame.zoom,
                min: 1,
                max: WallpaperFrame.maxZoom,
                divisions: 40,
                format: (v) => '${(v * 100).round()}%',
                onChanged:
                    frame.whole ? null : (v) => update(frame.copyWith(zoom: v)),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A small screen showing the picture; dragging moves the picture with the
/// finger, however far it is zoomed in.
class FrameCanvas extends StatefulWidget {
  const FrameCanvas({
    super.key,
    required this.file,
    required this.size,
    required this.frame,
    required this.onChanged,
  });

  final File file;
  final Size size;
  final WallpaperFrame frame;
  final ValueChanged<WallpaperFrame> onChanged;

  /// Moves [frame] by a drag of [delta] on a [screen], for a picture with
  /// [aspect] (width / height).
  static WallpaperFrame dragged(
    WallpaperFrame frame,
    Offset delta, {
    required Size screen,
    required double aspect,
  }) {
    final cover = aspect > screen.aspectRatio
        ? Size(screen.height * aspect, screen.height)
        : Size(screen.width, screen.width / aspect);
    final spareX = cover.width * frame.zoom - screen.width;
    final spareY = cover.height * frame.zoom - screen.height;
    return frame.copyWith(
      x: spareX > 1 ? frame.x - delta.dx / spareX * 100 : frame.x,
      y: spareY > 1 ? frame.y - delta.dy / spareY * 100 : frame.y,
    );
  }

  @override
  State<FrameCanvas> createState() => _FrameCanvasState();
}

class _FrameCanvasState extends State<FrameCanvas> {
  double _aspect = 1.6;
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    (info, _) {
      final aspect = info.image.width / info.image.height;
      info.dispose();
      if (mounted && aspect != _aspect) setState(() => _aspect = aspect);
    },
    onError: (_, __) {},
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream?.removeListener(_listener);
    _stream = ResizeImage(FileImage(widget.file), width: 480)
        .resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final whole = widget.frame.whole;
    return MouseRegion(
      cursor: whole ? SystemMouseCursors.basic : SystemMouseCursors.move,
      child: GestureDetector(
        // Claims the drag before the page starts to scroll.
        onPanDown: (_) {},
        onPanUpdate: whole
            ? null
            : (d) => widget.onChanged(
                  FrameCanvas.dragged(
                    widget.frame,
                    d.delta,
                    screen: widget.size,
                    aspect: _aspect,
                  ),
                ),
        child: Container(
          width: widget.size.width,
          height: widget.size.height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(t.radiusMd),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(t.radiusMd),
            border: Border.all(color: t.borderStrong),
          ),
          child: HarrborWallpaperBackdrop(
            wallpaperId: '',
            photoFile: widget.file,
            frame: widget.frame,
            softVignette: false,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
