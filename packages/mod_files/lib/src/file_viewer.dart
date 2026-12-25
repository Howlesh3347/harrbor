import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:pdfrx/pdfrx.dart';

import 'file_cache.dart';
import 'media_controls.dart';
import 'models.dart';

bool _mediaKitReady = false;

void _ensureMediaKit() {
  if (_mediaKitReady) return;
  MediaKit.ensureInitialized();
  _mediaKitReady = true;
}

/// Opens [entries] at [index] in the built-in viewer window.
Future<void> openFileViewer(
  BuildContext context, {
  required HarrborApiClient client,
  required List<DriveEntry> entries,
  required int index,
  required FileCache cache,
  void Function(DriveEntry entry)? onChanged,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (context, _, __) => HarrborFileViewer(
        client: client,
        entries: entries,
        initialIndex: index,
        cache: cache,
        onChanged: onChanged,
      ),
      transitionsBuilder: (context, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
}

/// Full-window viewer for images, video, audio, PDF, Office, text, Markdown,
/// CSV and archives, with previous / next, download and "open in another app".
class HarrborFileViewer extends StatefulWidget {
  const HarrborFileViewer({
    super.key,
    required this.client,
    required this.entries,
    required this.initialIndex,
    required this.cache,
    this.onChanged,
  });

  final HarrborApiClient client;
  final List<DriveEntry> entries;
  final int initialIndex;
  final FileCache cache;
  final void Function(DriveEntry entry)? onChanged;

  @override
  State<HarrborFileViewer> createState() => _HarrborFileViewerState();
}

class _HarrborFileViewerState extends State<HarrborFileViewer> {
  late final List<DriveEntry> _files =
      widget.entries.where((e) => !e.isFolder).toList(growable: false);
  late int _index;
  final FocusNode _focus = FocusNode();
  double? _downloadProgress;

  DriveEntry get _entry => _files[_index];

  @override
  void initState() {
    super.initState();
    final target = widget.entries[widget.initialIndex];
    _index = _files.indexWhere((e) => e.fullPath == target.fullPath);
    if (_index < 0) _index = 0;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= _files.length) return;
    setState(() => _index = next);
  }

  Future<File?> _fetchToCache() async {
    final cached = widget.cache.lookup(_entry.fullPath, _entry.modifiedLabel);
    if (cached != null) return cached;
    setState(() => _downloadProgress = 0);
    try {
      final file = await widget.client.downloadFile(
        _entry.fullPath,
        widget.cache.fileFor(_entry.fullPath, _entry.modifiedLabel, _entry.name),
        onProgress: (received, total) {
          if (!mounted || total == null || total == 0) return;
          setState(() => _downloadProgress = received / total);
        },
      );
      widget.cache.record(file);
      return file;
    } catch (err) {
      if (mounted) {
        showHarrborToast(
          context,
          title: 'Download failed',
          message: '$err',
          icon: Icons.error_outline,
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _downloadProgress = null);
    }
  }

  Future<void> _openWithOtherApp() async {
    final file = await _fetchToCache();
    if (file == null) return;
    final result = await openWithSystem(file);
    if (!mounted || result == null) return;
    showHarrborToast(
      context,
      title: 'Could not open ${_entry.name}',
      message: result,
      icon: Icons.info_outline,
    );
  }

  Future<void> _saveCopy() async {
    final file = await _fetchToCache();
    if (file == null || !mounted) return;
    final saved = await saveToDownloads(file, _entry.name);
    if (!mounted) return;
    showHarrborToast(
      context,
      title: saved == null ? 'Could not save' : 'Saved to Downloads',
      message: saved ?? '',
      icon: saved == null ? Icons.error_outline : Icons.download_done_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final phone = MediaQuery.sizeOf(context).width < HarrborTheme.mobileBreakpoint;
    final kind = viewerKindFor(_entry.name);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
      },
      child: Focus(
        autofocus: true,
        focusNode: _focus,
        child: Scaffold(
          backgroundColor: const Color(0xFF09090C),
          body: SafeArea(
            child: Column(
              children: [
                _ViewerBar(
                  title: _entry.name,
                  subtitle: _files.length > 1
                      ? '${_index + 1} of ${_files.length} · ${_entry.sizeLabel}'
                      : _entry.sizeLabel,
                  phone: phone,
                  onClose: () => Navigator.of(context).maybePop(),
                  onPrevious: _index > 0 ? () => _step(-1) : null,
                  onNext: _index < _files.length - 1 ? () => _step(1) : null,
                  onOpenWith: _openWithOtherApp,
                  onSave: _saveCopy,
                ),
                if (_downloadProgress != null)
                  LinearProgressIndicator(
                    value: _downloadProgress,
                    minHeight: 2,
                    color: t.brandLightest,
                    backgroundColor: Colors.transparent,
                  ),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey(_entry.fullPath),
                    child: _buildBody(kind),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(FileViewerKind kind) {
    final c = widget.client;
    final path = _entry.fullPath;
    return switch (kind) {
      FileViewerKind.image => _ImageView(
          url: c.fileDownloadUri(path).toString(),
          headers: c.authHeaders,
          onSwipe: _step,
        ),
      FileViewerKind.video || FileViewerKind.audio => _MediaView(
          url: c.fileDownloadUri(path).toString(),
          headers: c.authHeaders,
          audioOnly: kind == FileViewerKind.audio,
          title: _entry.name,
        ),
      FileViewerKind.pdf => PdfViewer.uri(
          c.fileDownloadUri(path),
          headers: c.authHeaders,
          preferRangeAccess: true,
        ),
      FileViewerKind.office => _OfficeView(client: c, path: path),
      FileViewerKind.text ||
      FileViewerKind.markdown ||
      FileViewerKind.csv =>
        _TextView(
          client: c,
          path: path,
          kind: kind,
          readOnly: _entry.readOnly,
          onSaved: () => widget.onChanged?.call(_entry),
        ),
      FileViewerKind.archive => _ArchiveView(
          client: c,
          entry: _entry,
          onExtracted: () => widget.onChanged?.call(_entry),
        ),
      FileViewerKind.other => _NoPreview(
          entry: _entry,
          onOpenWith: _openWithOtherApp,
          onSave: _saveCopy,
        ),
    };
  }
}

class _ViewerBar extends StatelessWidget {
  const _ViewerBar({
    required this.title,
    required this.subtitle,
    required this.phone,
    required this.onClose,
    required this.onPrevious,
    required this.onNext,
    required this.onOpenWith,
    required this.onSave,
  });

  final String title;
  final String subtitle;
  final bool phone;
  final VoidCallback onClose;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onOpenWith;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: t.spaceMd, vertical: t.spaceSm),
      child: Row(
        children: [
          HarrborIconButton(
            icon: phone ? Icons.arrow_back_rounded : Icons.close_rounded,
            label: phone ? 'Back' : 'Close',
            onPressed: onClose,
          ),
          SizedBox(width: t.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  style: TextStyle(color: t.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (!phone) ...[
            HarrborIconButton(
              icon: Icons.chevron_left_rounded,
              label: 'Previous',
              onPressed: onPrevious,
            ),
            HarrborIconButton(
              icon: Icons.chevron_right_rounded,
              label: 'Next',
              onPressed: onNext,
            ),
            SizedBox(width: t.spaceSm),
          ],
          HarrborIconButton(
            icon: Icons.download_rounded,
            label: 'Save to Downloads',
            onPressed: onSave,
          ),
          HarrborIconButton(
            icon: Icons.open_in_new_rounded,
            label: 'Open in another app',
            onPressed: onOpenWith,
          ),
        ],
      ),
    );
  }
}

class _ImageView extends StatelessWidget {
  const _ImageView({
    required this.url,
    required this.headers,
    required this.onSwipe,
  });

  final String url;
  final Map<String, String> headers;
  final void Function(int delta) onSwipe;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 400) onSwipe(v < 0 ? 1 : -1);
      },
      child: InteractiveViewer(
        minScale: 1,
        maxScale: 8,
        child: Center(
          child: Image.network(
            url,
            headers: headers,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : Center(
                    child: CircularProgressIndicator(
                      color: t.brandLightest,
                      value: progress.expectedTotalBytes == null
                          ? null
                          : progress.cumulativeBytesLoaded /
                              progress.expectedTotalBytes!,
                    ),
                  ),
            errorBuilder: (context, _, __) => const HarrborEmptyState(
              icon: Icons.broken_image_outlined,
              title: 'Could not show this image',
              message: 'Use Open in another app to view it.',
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaView extends StatefulWidget {
  const _MediaView({
    required this.url,
    required this.headers,
    required this.audioOnly,
    required this.title,
  });

  final String url;
  final Map<String, String> headers;
  final bool audioOnly;
  final String title;

  @override
  State<_MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends State<_MediaView> {
  late final Player _player;
  late final VideoController _controller;

  @override
  void initState() {
    super.initState();
    _ensureMediaKit();
    _player = Player();
    _controller = VideoController(_player);
    _player.open(Media(widget.url, httpHeaders: widget.headers));
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final video = HarrborMediaControls(
      accent: t.brandLightest,
      child: Video(controller: _controller),
    );
    if (!widget.audioOnly) return video;
    return Stack(
      children: [
        Positioned.fill(child: video),
        IgnorePointer(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.music_note_rounded, size: 72, color: t.textMuted),
                SizedBox(height: t.spaceMd),
                Text(
                  widget.title,
                  style: TextStyle(color: t.textSecondary, fontSize: 15),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OfficeView extends StatelessWidget {
  const _OfficeView({required this.client, required this.path});

  final HarrborApiClient client;
  final String path;

  @override
  Widget build(BuildContext context) {
    return PdfViewer.uri(
      client.filePreviewUri(path),
      headers: client.authHeaders,
    );
  }
}

class _TextView extends StatefulWidget {
  const _TextView({
    required this.client,
    required this.path,
    required this.kind,
    required this.readOnly,
    required this.onSaved,
  });

  final HarrborApiClient client;
  final String path;
  final FileViewerKind kind;
  final bool readOnly;
  final VoidCallback onSaved;

  @override
  State<_TextView> createState() => _TextViewState();
}

class _TextViewState extends State<_TextView> {
  final TextEditingController _controller = TextEditingController();
  String? _original;
  double? _modified;
  String? _error;
  bool _editing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final doc = await widget.client.readTextFile(widget.path);
      if (!mounted) return;
      setState(() {
        _original = '${doc['text'] ?? ''}';
        _controller.text = _original!;
        _modified = (doc['modified'] as num?)?.toDouble();
      });
    } catch (err) {
      if (mounted) setState(() => _error = '$err');
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final res = await widget.client.writeTextFile(
        widget.path,
        _controller.text,
        expectedModified: _modified,
      );
      if (!mounted) return;
      setState(() {
        _original = _controller.text;
        _modified = (res['modified'] as num?)?.toDouble();
        _editing = false;
      });
      showHarrborToast(context, title: 'Saved');
      widget.onSaved();
    } catch (err) {
      if (!mounted) return;
      showHarrborToast(
        context,
        title: 'Could not save',
        message: '$err'.contains('409')
            ? 'The file changed on another device. Reopen it to see the latest version.'
            : '$err',
        icon: Icons.error_outline,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    if (_error != null) {
      return HarrborEmptyState(
        icon: Icons.description_outlined,
        title: 'Could not open this file',
        message: _error!,
      );
    }
    if (_original == null) {
      return Center(child: CircularProgressIndicator(color: t.brandLightest));
    }

    final Widget body;
    if (_editing) {
      body = TextField(
        controller: _controller,
        maxLines: null,
        expands: true,
        autofocus: true,
        style: TextStyle(
          color: t.textPrimary,
          fontFamily: 'monospace',
          fontSize: 13.5,
          height: 1.5,
        ),
        decoration: const InputDecoration(border: InputBorder.none),
      );
    } else if (widget.kind == FileViewerKind.markdown) {
      body = Markdown(
        data: _original!,
        selectable: true,
        // Built directly: the Markdown package uses Flutter's own ThemeData,
        // which differs from material_ui's.
        styleSheet: MarkdownStyleSheet(
          p: TextStyle(color: t.textSecondary, fontSize: 15, height: 1.55),
          h1: TextStyle(color: t.textTitle, fontSize: 28, fontWeight: FontWeight.w700),
          h2: TextStyle(color: t.textTitle, fontSize: 22, fontWeight: FontWeight.w700),
          h3: TextStyle(color: t.textPrimary, fontSize: 18, fontWeight: FontWeight.w600),
          a: TextStyle(color: t.brandLightest),
          listBullet: TextStyle(color: t.textSecondary, fontSize: 15),
          blockquote: TextStyle(color: t.textMuted, fontSize: 15),
          code: TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            backgroundColor: t.groupFill,
            color: t.textPrimary,
          ),
          tableHead: TextStyle(color: t.textTitle, fontSize: 14, fontWeight: FontWeight.w600),
          tableBody: TextStyle(color: t.textSecondary, fontSize: 14),
          tableBorder: TableBorder.all(color: t.borderSubtle),
          tableCellsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
      );
    } else if (widget.kind == FileViewerKind.csv) {
      body = _CsvTable(text: _original!, tab: widget.path.toLowerCase().endsWith('.tsv'));
    } else {
      // Full width so the text sits where it does in edit mode.
      body = SingleChildScrollView(
        child: SizedBox(
          width: double.infinity,
          child: SelectableText(
            _original!,
            style: TextStyle(
              color: t.textPrimary,
              fontFamily: 'monospace',
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
        ),
      );
    }

    final canEdit = !widget.readOnly && widget.kind != FileViewerKind.csv;
    return Column(
      children: [
        if (canEdit)
          Padding(
            padding: EdgeInsets.fromLTRB(t.spaceMd, 0, t.spaceMd, t.spaceSm),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_editing) ...[
                  HarrborButton(
                    label: 'Cancel',
                    onPressed: () => setState(() {
                      _controller.text = _original!;
                      _editing = false;
                    }),
                  ),
                  SizedBox(width: t.spaceSm),
                  HarrborButton(
                    label: 'Save',
                    variant: HarrborButtonVariant.primary,
                    busy: _saving,
                    onPressed: _save,
                  ),
                ] else
                  HarrborButton(
                    label: 'Edit',
                    icon: Icons.edit_outlined,
                    onPressed: () => setState(() => _editing = true),
                  ),
              ],
            ),
          ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: t.spaceLg),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: body,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CsvTable extends StatelessWidget {
  const _CsvTable({required this.text, required this.tab});

  final String text;
  final bool tab;

  List<List<String>> _parse() {
    final sep = tab ? '\t' : ',';
    final rows = <List<String>>[];
    for (final line in text.split(RegExp(r'\r?\n')).take(2000)) {
      if (line.trim().isEmpty) continue;
      final cells = <String>[];
      final buf = StringBuffer();
      var quoted = false;
      for (var i = 0; i < line.length; i++) {
        final ch = line[i];
        if (ch == '"') {
          if (quoted && i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            quoted = !quoted;
          }
        } else if (ch == sep && !quoted) {
          cells.add(buf.toString());
          buf.clear();
        } else {
          buf.write(ch);
        }
      }
      cells.add(buf.toString());
      rows.add(cells);
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final rows = _parse();
    if (rows.isEmpty) {
      return const HarrborEmptyState(
        icon: Icons.table_chart_outlined,
        title: 'Empty table',
        message: 'This file has no rows.',
      );
    }
    final width = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder(
            horizontalInside: BorderSide(color: t.borderSubtle),
          ),
          children: [
            for (var r = 0; r < rows.length; r++)
              TableRow(
                children: [
                  for (var c = 0; c < width; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Text(
                        c < rows[r].length ? rows[r][c] : '',
                        style: TextStyle(
                          color: r == 0 ? t.textPrimary : t.textSecondary,
                          fontWeight: r == 0 ? FontWeight.w600 : FontWeight.w400,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ArchiveView extends StatefulWidget {
  const _ArchiveView({
    required this.client,
    required this.entry,
    required this.onExtracted,
  });

  final HarrborApiClient client;
  final DriveEntry entry;
  final VoidCallback onExtracted;

  @override
  State<_ArchiveView> createState() => _ArchiveViewState();
}

class _ArchiveViewState extends State<_ArchiveView> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  bool _extracting = false;

  @override
  void initState() {
    super.initState();
    widget.client.listArchive(widget.entry.fullPath).then((res) {
      if (!mounted) return;
      setState(() => _items = (res['entries'] as List).cast<Map<String, dynamic>>());
    }).catchError((Object err) {
      if (mounted) setState(() => _error = '$err');
    });
  }

  Future<void> _extract() async {
    setState(() => _extracting = true);
    try {
      final res = await widget.client.extractArchive(
        widget.entry.fullPath,
        widget.entry.parentPath,
      );
      // Refresh the folder even if the viewer was closed while extracting.
      widget.onExtracted();
      if (!mounted) return;
      showHarrborToast(
        context,
        title: 'Extracted',
        message: '${res['path']}'.split('/').last,
        icon: Icons.unarchive_outlined,
      );
    } catch (err) {
      if (mounted) {
        showHarrborToast(
          context,
          title: 'Could not extract',
          message: '$err',
          icon: Icons.error_outline,
        );
      }
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    if (_error != null) {
      return HarrborEmptyState(
        icon: Icons.folder_zip_outlined,
        title: 'Could not read this archive',
        message: _error!,
      );
    }
    final items = _items;
    if (items == null) {
      return Center(child: CircularProgressIndicator(color: t.brandLightest));
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.all(t.spaceMd),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${items.length} items',
                      style: TextStyle(color: t.textSecondary, fontSize: 13),
                    ),
                  ),
                  if (!widget.entry.readOnly)
                    HarrborButton(
                      label: 'Extract here',
                      icon: Icons.unarchive_outlined,
                      variant: HarrborButtonVariant.primary,
                      busy: _extracting,
                      onPressed: _extract,
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final item = items[i];
                  final isDir = item['is_dir'] == true;
                  return HarrborSettingsRow(
                    leading: Icon(
                      isDir ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
                      size: 18,
                      color: t.textMuted,
                    ),
                    title: '${item['name']}',
                    subtitle: isDir ? null : formatBytes((item['size_bytes'] as num?)?.toInt() ?? 0),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoPreview extends StatelessWidget {
  const _NoPreview({
    required this.entry,
    required this.onOpenWith,
    required this.onSave,
  });

  final DriveEntry entry;
  final VoidCallback onOpenWith;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborEmptyState(
      icon: Icons.insert_drive_file_outlined,
      title: entry.name,
      message: 'Harrbor can’t preview this type of file.',
      action: Wrap(
        spacing: t.spaceSm,
        children: [
          HarrborButton(
            label: 'Open in another app',
            variant: HarrborButtonVariant.primary,
            onPressed: onOpenWith,
          ),
          HarrborButton(label: 'Save to Downloads', onPressed: onSave),
        ],
      ),
    );
  }
}

/// Human-readable size such as `4.2 MB`.
String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return unit == 0 ? '$bytes B' : '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}
