import 'dart:convert';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'src/file_actions.dart';
import 'src/file_cache.dart';
import 'src/file_viewer.dart';
import 'src/models.dart';
import 'src/trash_view.dart';

export 'src/file_actions.dart' show FileActions, UploadQueue;
export 'src/file_cache.dart' show FileCache;
export 'src/file_viewer.dart' show openFileViewer;
export 'src/models.dart';
export 'src/trash_view.dart' show TrashList, showTrash;

/// Swappable file explorer module layered on top of Layer 0 [StorageProvider].
class FilesModule extends HarrborModule {
  const FilesModule({
    this.repository = const SignedOutDriveRepository(),
    this.cacheFilePath,
  });

  final DriveRepository repository;
  final String? cacheFilePath;

  @override
  String get id => 'mod_files';

  @override
  String get displayName => 'Files';

  @override
  String get description =>
      'Unified browser for personal Google Drive files and work reference view.';

  @override
  ModuleCategory get category => ModuleCategory.files;

  @override
  IconData get icon => Icons.folder_outlined;

  @override
  Set<DeviceKind> get supportedDevices =>
      const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => false;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    return _FilesExplorerView(
      repository: repository,
      storage: host.storage,
      connection: host.connection,
      cacheFilePath: cacheFilePath,
    );
  }
}

class _FilesExplorerView extends StatefulWidget {
  const _FilesExplorerView({
    required this.repository,
    required this.storage,
    required this.connection,
    this.cacheFilePath,
  });

  final DriveRepository repository;
  final StorageProvider storage;
  final HarrborConnectionController connection;
  final String? cacheFilePath;

  @override
  State<_FilesExplorerView> createState() => _FilesExplorerViewState();
}

class _FilesExplorerViewState extends State<_FilesExplorerView> {
  DriveRootScope _root = DriveRootScope.personal;
  String _currentPath = DriveRootScope.personal.path;
  String _query = '';
  bool _gridMode = false;
  DriveEntry? _selected;
  late final TextEditingController _searchController;

  List<DriveEntry>? _liveEntries;
  final Map<String, List<DriveEntry>> _cachedByPath = {};
  String? _errorMessage;
  double? _liveUsedTb;
  double? _liveTotalTb;
  bool _loading = false;

  final FileCache _cache = FileCache();
  final UploadQueue _uploads = UploadQueue();
  bool _selectMode = false;
  final Set<String> _selectedPaths = {};
  List<DriveEntry>? _searchResults;
  bool _searching = false;
  bool _dragOver = false;

  FileActions? get _actions {
    final client = widget.connection.client;
    if (client == null) return null;
    return FileActions(
      context: context,
      client: client,
      refresh: _refreshIfConnected,
      uploads: _uploads,
      onRemoved: (items) {
        if (!mounted) return;
        final gone = {for (final e in items) e.fullPath};
        setState(() {
          final live = _liveEntries;
          if (live != null) {
            _liveEntries = [for (final e in live) if (!gone.contains(e.fullPath)) e];
          }
          _searchResults = _searchResults == null
              ? null
              : [for (final e in _searchResults!) if (!gone.contains(e.fullPath)) e];
        });
      },
    );
  }

  bool get _canWrite => widget.connection.isConnected && !_root.isReadOnly;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _loadDiskCache();
    widget.connection.addListener(_refreshIfConnected);
    _uploads.addListener(_onUploadsChanged);
    _refreshIfConnected();
  }

  void _onUploadsChanged() {
    if (mounted) setState(() {});
  }

  void _loadDiskCache() {
    final path = widget.cacheFilePath;
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) {
        final paths = decoded['paths'];
        if (paths is Map) {
          paths.forEach((key, value) {
            if (value is List) {
              _cachedByPath['$key'] = value
                  .whereType<Map>()
                  .map((e) => DriveEntry(
                        id: '${e['id'] ?? ''}',
                        name: '${e['name'] ?? ''}',
                        parentPath: '${e['parent_path'] ?? key}',
                        kind: _parseKind('${e['kind'] ?? 'other'}'),
                        sizeLabel: '${e['size_label'] ?? '—'}',
                        modifiedLabel: '${e['modified_label'] ?? ''}',
                        readOnly: e['read_only'] == true,
                      ))
                  .toList(growable: false);
            }
          });
        }
        _liveUsedTb = (decoded['used_tb'] as num?)?.toDouble();
        _liveTotalTb = (decoded['total_tb'] as num?)?.toDouble();
      }
    } catch (_) {
      // Ignore unreadable cache file cleanly.
    }
  }

  void _saveDiskCache() {
    final path = widget.cacheFilePath;
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      final payload = {
        'used_tb': _liveUsedTb,
        'total_tb': _liveTotalTb,
        'paths': {
          for (final entry in _cachedByPath.entries)
            entry.key: [
              for (final item in entry.value)
                {
                  'id': item.id,
                  'name': item.name,
                  'parent_path': item.parentPath,
                  'kind': item.kind.name,
                  'size_label': item.sizeLabel,
                  'modified_label': item.modifiedLabel,
                  'read_only': item.readOnly,
                },
            ],
        },
      };
      file.writeAsStringSync(jsonEncode(payload));
    } catch (_) {
      // Best-effort offline cache.
    }
  }

  @override
  void dispose() {
    widget.connection.removeListener(_refreshIfConnected);
    _uploads.removeListener(_onUploadsChanged);
    _uploads.dispose();
    _searchController.dispose();
    super.dispose();
  }

  DriveEntryKind _parseKind(String value) => switch (value) {
        'folder' => DriveEntryKind.folder,
        'document' => DriveEntryKind.document,
        'image' => DriveEntryKind.image,
        'archive' => DriveEntryKind.archive,
        _ => DriveEntryKind.other,
      };

  Future<void> _refreshIfConnected() async {
    final client = widget.connection.client;
    if (client == null) return;
    final requestedPath = _currentPath;
    if (mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }
    try {
      final results = await Future.wait([
        client.listFiles(requestedPath),
        client.fetchDriveQuota(),
      ]);
      final listJson = results[0];
      final quotaJson = results[1];
      final rawEntries = listJson['entries'];
      final parsed = rawEntries is List
          ? rawEntries
              .whereType<Map<String, dynamic>>()
              .map(
                (e) => DriveEntry(
                  id: '${e['id'] ?? ''}',
                  name: '${e['name'] ?? ''}',
                  parentPath: '${e['parent_path'] ?? requestedPath}',
                  kind: _parseKind('${e['kind'] ?? 'other'}'),
                  sizeLabel: '${e['size_label'] ?? '—'}',
                  modifiedLabel: '${e['modified_label'] ?? ''}',
                  readOnly: e['read_only'] == true,
                ),
              )
              .toList(growable: false)
          : const <DriveEntry>[];

      _cachedByPath[requestedPath] = parsed;
      _liveUsedTb = (quotaJson['used_tb'] as num?)?.toDouble();
      _liveTotalTb = (quotaJson['total_tb'] as num?)?.toDouble();
      _saveDiskCache();

      if (!mounted || requestedPath != _currentPath) return;
      setState(() {
        _liveEntries = parsed;
        _errorMessage = null;
        _loading = false;
      });
    } catch (err) {
      if (!mounted || requestedPath != _currentPath) return;
      setState(() {
        _errorMessage = '$err';
        _loading = false;
      });
    }
  }

  void _selectRoot(DriveRootScope root) {
    setState(() {
      _searchResults = null;
      _selectedPaths.clear();
      _selectMode = false;
      _root = root;
      _currentPath = root.path;
      _selected = null;
      _query = '';
      _liveEntries = null;
      _errorMessage = null;
      _searchController.clear();
    });
    _refreshIfConnected();
  }

  void _navigateTo(String path) {
    setState(() {
      _searchResults = null;
      _selectedPaths.clear();
      _currentPath = path;
      _selected = null;
      _liveEntries = null;
      _errorMessage = null;
    });
    _refreshIfConnected();
  }

  Future<void> _promptNewFolder() async {
    final client = widget.connection.client;
    if (client == null || _root.isReadOnly) return;
    final ctrl = TextEditingController();
    final create = await showHarrborDialog<bool>(
      context: context,
      title: 'New folder',
      content: HarrborField(
        controller: ctrl,
        label: 'Name',
        autofocus: true,
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Create',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
    );
    final name = ctrl.text.trim();
    ctrl.dispose();
    if (create != true || name.isEmpty) return;
    await client.createFolder('$_currentPath/$name');
    await _refreshIfConnected();
  }

  List<String> get _breadcrumbs {
    final segments = _currentPath
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    final paths = <String>[];
    var acc = '';
    for (final seg in segments) {
      acc = '$acc/$seg';
      paths.add(acc);
    }
    return paths;
  }

  List<DriveEntry> get _visibleEntries {
    final q = _query.trim().toLowerCase();
    final List<DriveEntry> items;
    if (_liveEntries != null) {
      items = _liveEntries!;
    } else if (_cachedByPath.containsKey(_currentPath)) {
      items = _cachedByPath[_currentPath]!;
    } else if (widget.connection.isConnected) {
      // Never show fabricated sample files when signed in and connected.
      items = const <DriveEntry>[];
    } else {
      items = widget.repository.listChildren(_currentPath);
    }
    if (q.isEmpty) return items;
    return items
        .where((entry) => entry.name.toLowerCase().contains(q))
        .toList(growable: false);
  }

  /// Icon only on phones, so the actions fit on one row.
  Widget _toolbarAction({
    required bool compact,
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
  }) =>
      compact
          ? HarrborIconButton(icon: icon, label: label, onPressed: onPressed)
          : HarrborButton(icon: icon, label: label, onPressed: onPressed);

  IconData _iconFor(DriveEntry entry) {
    if (entry.kind == DriveEntryKind.folder) return Icons.folder_outlined;
    return switch (viewerKindFor(entry.name)) {
      FileViewerKind.image => Icons.image_outlined,
      FileViewerKind.video => Icons.movie_outlined,
      FileViewerKind.audio => Icons.music_note_outlined,
      FileViewerKind.pdf => Icons.picture_as_pdf_outlined,
      FileViewerKind.office => Icons.description_outlined,
      FileViewerKind.markdown => Icons.notes_rounded,
      FileViewerKind.csv => Icons.table_chart_outlined,
      FileViewerKind.text => Icons.article_outlined,
      FileViewerKind.archive => Icons.folder_zip_outlined,
      FileViewerKind.other => Icons.insert_drive_file_outlined,
    };
  }

  void _handleTapEntry(DriveEntry entry, bool isDesktop) {
    if (_selectMode) {
      setState(() {
        if (!_selectedPaths.remove(entry.fullPath)) {
          _selectedPaths.add(entry.fullPath);
        }
      });
      return;
    }
    if (entry.isFolder) {
      _navigateTo(entry.fullPath);
      return;
    }
    final client = widget.connection.client;
    if (client != null) {
      final list = _searchResults ?? _visibleEntries;
      openFileViewer(
        context,
        client: client,
        entries: list,
        index: list.indexOf(entry),
        cache: _cache,
        onChanged: (_) => _refreshIfConnected(),
      );
      return;
    }
    setState(() => _selected = entry);
    if (!isDesktop) {
      showModalBottomSheet<void>(
        context: context,
        builder: (context) => Padding(
          padding: const EdgeInsets.all(16),
          child: _buildInspectorContent(
            HarrborTheme.tokensOf(context),
            entry,
          ),
        ),
      );
    }
  }

  List<DriveEntry> get _selectedEntries => [
        for (final e in (_searchResults ?? _visibleEntries))
          if (_selectedPaths.contains(e.fullPath)) e,
      ];

  Future<void> _showEntryMenu(DriveEntry entry, Offset position) async {
    final actions = _actions;
    if (actions == null) return;
    final writable = !entry.readOnly;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx, position.dy),
      color: const Color(0xF2141418),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        const PopupMenuItem(value: 'open', child: Text('Open')),
        if (writable) const PopupMenuItem(value: 'rename', child: Text('Rename')),
        if (writable) const PopupMenuItem(value: 'move', child: Text('Move to…')),
        const PopupMenuItem(value: 'copy', child: Text('Copy to…')),
        const PopupMenuItem(value: 'select', child: Text('Select')),
        if (writable)
          const PopupMenuItem(
            value: 'delete',
            child: Text('Move to Trash', style: TextStyle(color: Color(0xFFFF8A80))),
          ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'open':
        _handleTapEntry(entry, true);
      case 'rename':
        await actions.rename(entry);
      case 'move':
        await actions.transfer([entry], copy: false);
      case 'copy':
        await actions.transfer([entry], copy: true);
      case 'select':
        setState(() {
          _selectMode = true;
          _selectedPaths.add(entry.fullPath);
        });
      case 'delete':
        await actions.delete([entry]);
    }
  }

  Future<void> _openTrash() async {
    final client = widget.connection.client;
    if (client == null) return;
    await showTrash(context, client: client);
    if (mounted) await _refreshIfConnected();
  }

  Future<void> _searchEverywhere() async {
    final client = widget.connection.client;
    final q = _query.trim();
    if (client == null || q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final res = await client.searchFiles(q);
      final results = [
        for (final r in (res['results'] as List? ?? const []))
          DriveEntry(
            id: '${(r as Map)['path']}',
            name: '${r['name']}',
            parentPath: '${r['parent']}',
            kind: r['is_dir'] == true
                ? DriveEntryKind.folder
                : _parseKind('${r['kind'] == 'pdf' || r['kind'] == 'text' || r['kind'] == 'office' ? 'document' : r['kind']}'),
            sizeLabel: r['is_dir'] == true ? '' : formatBytes((r['size_bytes'] as num?)?.toInt() ?? 0),
            modifiedLabel: '',
            readOnly: r['read_only'] == true,
          ),
      ];
      if (mounted) setState(() => _searchResults = results);
    } catch (err) {
      if (mounted) {
        showHarrborToast(context, title: 'Search failed', message: '$err', icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Widget _withEntryGestures(DriveEntry entry, Widget child) {
    if (!widget.connection.isConnected) return child;
    return GestureDetector(
      onSecondaryTapDown: (d) => _showEntryMenu(entry, d.globalPosition),
      onLongPressStart: (d) => _showEntryMenu(entry, d.globalPosition),
      child: child,
    );
  }

  Widget _buildSelectionBar(HarrborThemeTokens t) {
    final actions = _actions;
    final selected = _selectedEntries;
    final writable = selected.isNotEmpty && selected.every((e) => !e.readOnly);
    return Wrap(
      spacing: t.spaceSm,
      runSpacing: t.spaceSm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${selected.length} selected',
          style: TextStyle(color: t.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
        ),
        if (writable)
          HarrborButton(
            label: 'Move to…',
            icon: Icons.drive_file_move_outline,
            onPressed: actions == null ? null : () => actions.transfer(selected, copy: false),
          ),
        HarrborButton(
          label: 'Copy to…',
          icon: Icons.copy_rounded,
          onPressed: actions == null || selected.isEmpty ? null : () => actions.transfer(selected, copy: true),
        ),
        if (writable)
          HarrborButton(
            label: 'Move to Trash',
            icon: Icons.delete_outline_rounded,
            variant: HarrborButtonVariant.destructive,
            onPressed: actions == null
                ? null
                : () async {
                    await actions.delete(selected);
                    if (mounted) setState(_selectedPaths.clear);
                  },
          ),
        HarrborButton(
          label: 'Done',
          variant: HarrborButtonVariant.ghost,
          onPressed: () => setState(() {
            _selectMode = false;
            _selectedPaths.clear();
          }),
        ),
      ],
    );
  }

  Widget _buildUploadStrip(HarrborThemeTokens t) {
    final active = _uploads.active;
    if (active.isEmpty) return const SizedBox.shrink();
    final current = active.first;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(Icons.cloud_upload_outlined, size: 16, color: t.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active.length == 1
                      ? 'Uploading ${current.name}'
                      : 'Uploading ${current.name} and ${active.length - 1} more',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: current.total == 0 ? null : current.progress,
                    minHeight: 4,
                    color: t.brandLightest,
                    backgroundColor: t.groupFill,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumbOrIcon(DriveEntry entry, HarrborThemeTokens t) {
    final client = widget.connection.client;
    final fallback = Container(
      width: 68,
      height: 58,
      decoration: BoxDecoration(
        color: t.buttonFill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(_iconFor(entry), size: 28, color: t.textSecondary),
    );
    if (client == null || !hasThumbnail(entry.name)) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        client.fileThumbUri(entry.fullPath, size: 256).toString(),
        headers: client.authHeaders,
        width: 120,
        height: 84,
        cacheWidth: 240,
        fit: BoxFit.cover,
        errorBuilder: (context, _, __) => fallback,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final entries = _searchResults ?? _visibleEntries;
    final usedTb = _liveUsedTb ?? widget.repository.usedTb;
    final totalTb = _liveTotalTb ?? widget.repository.totalTb;
    final isLive = _liveEntries != null;
    final isCached = !isLive && _cachedByPath.containsKey(_currentPath);
    final statusBadgeLabel = isLive
        ? 'Live Drive'
        : (isCached
            ? 'Cached'
            : (widget.connection.isConnected ? 'Syncing' : 'Offline'));
    final statusBadgeTone = isLive
        ? HarrborBadgeTone.healthy
        : (isCached ? HarrborBadgeTone.warning : HarrborBadgeTone.neutral);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop =
            constraints.maxWidth >= HarrborTheme.desktopBreakpoint;

        final breadcrumbRow = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < _breadcrumbs.length; i++) ...[
                if (i > 0)
                  Icon(Icons.chevron_right, size: 16, color: t.textMuted),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => _navigateTo(_breadcrumbs[i]),
                  child: Text(
                    i == 0
                        ? _root.label
                        : _breadcrumbs[i].split('/').last,
                    style: TextStyle(
                      color: i == _breadcrumbs.length - 1
                          ? t.textPrimary
                          : t.textSecondary,
                      fontWeight: i == _breadcrumbs.length - 1
                          ? FontWeight.w600
                          : FontWeight.w400,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

        final isPhone = constraints.maxWidth < HarrborTheme.mobileBreakpoint;
        final toolbar = Wrap(
          spacing: t.spaceSm,
          runSpacing: t.spaceSm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: isDesktop ? 260 : double.infinity,
              child: HarrborSearchField(
                controller: _searchController,
                hintText: 'Filter current folder',
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            HarrborSegmented<bool>(
              key: const ValueKey('files_view_toggle'),
              options: const [
                HarrborOption(
                  value: false,
                  icon: Icons.view_list_outlined,
                  label: 'List',
                ),
                HarrborOption(
                  value: true,
                  icon: Icons.grid_view_outlined,
                  label: 'Grid',
                ),
              ],
              value: _gridMode,
              onChanged: (v) => setState(() => _gridMode = v),
            ),
            HarrborStatusBadge(
              label: statusBadgeLabel,
              tone: statusBadgeTone,
            ),
            if (_root.isReadOnly)
              const HarrborStatusBadge(
                label: 'Read-only',
                tone: HarrborBadgeTone.warning,
              ),
            if (widget.connection.isConnected && _query.trim().isNotEmpty)
              HarrborButton(
                key: const ValueKey('files_search_all'),
                label: _searchResults == null ? 'Search all files' : 'Show this folder',
                icon: Icons.manage_search_rounded,
                busy: _searching,
                onPressed: _searchResults == null
                    ? _searchEverywhere
                    : () => setState(() => _searchResults = null),
              ),
            if (_canWrite)
              HarrborButton(
                key: const ValueKey('files_upload'),
                label: 'Upload',
                icon: Icons.upload_rounded,
                variant: HarrborButtonVariant.primary,
                onPressed: () => _actions?.pickAndUpload(_currentPath),
              ),
            if (widget.connection.isConnected && !_selectMode)
              _toolbarAction(
                compact: isPhone,
                label: 'Select',
                icon: Icons.checklist_rounded,
                onPressed: () => setState(() => _selectMode = true),
              ),
            if (widget.connection.isConnected && !_root.isReadOnly)
              _toolbarAction(
                compact: isPhone,
                label: 'New folder',
                icon: Icons.create_new_folder_outlined,
                onPressed: _loading ? null : _promptNewFolder,
              ),
            if (widget.connection.isConnected && !_root.isReadOnly)
              HarrborIconButton(
                key: const ValueKey('files_open_trash'),
                icon: Icons.delete_outline_rounded,
                label: 'Trash',
                onPressed: _openTrash,
              ),
            if (widget.connection.isConnected)
              HarrborIconButton(
                icon: Icons.refresh_rounded,
                label: 'Refresh',
                onPressed: _loading ? null : _refreshIfConnected,
              ),
          ],
        );

        final explorerBody = entries.isEmpty
            ? (_loading && widget.connection.isConnected
                ? const Center(child: CircularProgressIndicator())
                : (_errorMessage != null && widget.connection.isConnected
                    ? HarrborEmptyState(
                        icon: Icons.cloud_off_outlined,
                        title: 'Could not load folder',
                        message: _errorMessage!,
                        action: HarrborButton(
                          label: 'Try again',
                          onPressed: _refreshIfConnected,
                        ),
                      )
                    : !widget.connection.isConnected && _query.trim().isEmpty
                        ? const HarrborEmptyState(
                            icon: Icons.cloud_off_outlined,
                            title: 'Sign in to see your files',
                            message:
                                'Open Settings and choose Sign in to connect to your server.',
                          )
                        : HarrborEmptyState(
                        icon: Icons.folder_open_outlined,
                        title: 'Folder is empty',
                        message: _query.trim().isEmpty
                            ? 'No items found in $_currentPath.'
                            : 'No items match "$_query".',
                      )))
            : (_gridMode
                ? Stack(
                    children: [
                      GridView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 44),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 170,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 16,
                          childAspectRatio: 0.92,
                        ),
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final isSelected = _selected?.id == entry.id ||
                              _selectedPaths.contains(entry.fullPath);
                          return _withEntryGestures(entry, InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => _handleTapEntry(entry, isDesktop),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0x16FFFFFF)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: isSelected
                                      ? t.brandLightest
                                      : Colors.transparent,
                                  width: 1.4,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (entry.isFolder)
                                    _UmbrelFolderTile(
                                      color: isSelected
                                          ? t.brandLighter
                                          : const Color(0xFF9AA3AE),
                                      glyph: _folderGlyph(entry.name),
                                    )
                                  else
                                    _thumbOrIcon(entry, t),
                                  const SizedBox(height: 10),
                                  Text(
                                    entry.name,
                                    maxLines: 1,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    entry.sizeLabel,
                                    style: TextStyle(
                                      color: t.textMuted,
                                      fontSize: 11,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ));
                        },
                      ),
                      Positioned(
                        right: 18,
                        bottom: 12,
                        child: Text(
                          '${entries.length} ${entries.length == 1 ? 'item' : 'items'}',
                          style: TextStyle(
                            color: t.textLabel,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: entries.length,
                    separatorBuilder: (context, index) => Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: t.borderSubtle,
                    ),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final picked = _selectedPaths.contains(entry.fullPath);
                      return _withEntryGestures(entry, HarrborSettingsRow(
                        leading: entry.isFolder
                            ? SizedBox(
                                width: 32,
                                height: 28,
                                child: _UmbrelFolderTile(
                                  color: _selected?.id == entry.id
                                      ? t.brandLighter
                                      : const Color(0xFF9AA3AE),
                                  glyph: _folderGlyph(entry.name),
                                  compact: true,
                                ),
                              )
                            : HarrborIconTile(icon: _iconFor(entry)),
                        title: entry.name,
                        subtitle: _searchResults != null
                            ? entry.parentPath
                                .replaceFirst(DriveRootScope.personal.path, DriveRootScope.personal.label)
                                .replaceFirst(DriveRootScope.workReadOnly.path, DriveRootScope.workReadOnly.label)
                            : entry.isFolder
                            ? (entry.modifiedLabel.isNotEmpty
                                ? 'Folder · Modified ${entry.modifiedLabel}'
                                : 'Folder')
                            : '${entry.kind.label} · ${entry.sizeLabel}${entry.modifiedLabel.isNotEmpty ? ' · Modified ${entry.modifiedLabel}' : ''}',
                        badge: entry.readOnly
                            ? const HarrborStatusBadge(
                                label: 'Read-only',
                                tone: HarrborBadgeTone.warning,
                              )
                            : null,
                        trailing: _selectMode
                            ? Icon(
                                picked
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 20,
                                color: picked ? t.brandLightest : t.textMuted,
                              )
                            : (entry.isFolder
                                ? Icon(Icons.chevron_right, size: 18, color: t.textMuted)
                                : null),
                        onTap: () => _handleTapEntry(entry, isDesktop),
                      ));
                    },
                  ));

        final centerPane = Padding(
          padding: EdgeInsets.fromLTRB(
            isDesktop ? 8 : t.spaceMd,
            isDesktop ? 16 : 8,
            isDesktop ? 12 : t.spaceMd,
            isDesktop ? 16 : t.spaceMd,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    breadcrumbRow,
                    const SizedBox(height: 8),
                    if (_selectMode) _buildSelectionBar(t) else toolbar,
                    _buildUploadStrip(t),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: t.groupFill,
                    borderRadius: BorderRadius.circular(t.radiusWindow),
                    border: Border.all(
                      color: const Color(0x0DFFFFFF),
                      width: 0.6,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(t.radiusWindow),
                    child: !_canWrite
                        ? explorerBody
                        : DropTarget(
                            onDragEntered: (_) => setState(() => _dragOver = true),
                            onDragExited: (_) => setState(() => _dragOver = false),
                            onDragDone: (details) {
                              setState(() => _dragOver = false);
                              final files = <File>[
                                for (final item in details.files)
                                  if (FileSystemEntity.isFileSync(item.path))
                                    File(item.path),
                              ];
                              if (files.isNotEmpty) {
                                _actions?.uploadLocal(_currentPath, files);
                              }
                            },
                            child: Stack(
                              children: [
                                Positioned.fill(child: explorerBody),
                                if (_dragOver)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: t.accent.withAlpha(40),
                                          border: Border.all(color: t.brandLightest, width: 2),
                                          borderRadius: BorderRadius.circular(t.radiusWindow),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'Drop to upload',
                                          style: TextStyle(
                                            color: t.textPrimary,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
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
            ],
          ),
        );

        if (isDesktop) {
          return Row(
            children: [
              SizedBox(
                width: 230,
                child: Container(
                  padding: EdgeInsets.all(t.spaceMd),
                  decoration: BoxDecoration(
                    color: t.surfaceSubtle,
                    border: Border(right: BorderSide(color: t.borderSubtle)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Files',
                        style: TextStyle(
                          color: t.textHeading,
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.9,
                          height: 1.0,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const HarrborSectionHeader(title: 'Drive roots'),
                      HarrborSidebarNavItem(
                        icon: Icons.folder_special_outlined,
                        label: DriveRootScope.personal.label,
                        selected: _root == DriveRootScope.personal,
                        onTap: () => _selectRoot(DriveRootScope.personal),
                      ),
                      const SizedBox(height: 4),
                      HarrborSidebarNavItem(
                        icon: Icons.visibility_outlined,
                        label: DriveRootScope.workReadOnly.label,
                        selected: _root == DriveRootScope.workReadOnly,
                        onTap: () => _selectRoot(DriveRootScope.workReadOnly),
                      ),
                      const Spacer(),
                      HarrborSurface(
                        variant: HarrborSurfaceVariant.subtle,
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Google Drive (Encrypted)',
                              style: TextStyle(
                                color: t.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${usedTb.toStringAsFixed(2)} TB / ${totalTb.toStringAsFixed(1)} TB',
                              style:
                                  TextStyle(color: t.textMuted, fontSize: 11),
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: totalTb == 0 ? 0 : usedTb / totalTb,
                                minHeight: 5,
                                backgroundColor: t.canvas,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(t.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: centerPane),
              if (_selected != null) ...[
                VerticalDivider(width: 1, color: t.borderSubtle),
                SizedBox(
                  width: 260,
                  child: Padding(
                    padding: EdgeInsets.all(t.spaceMd),
                    child: _buildInspectorContent(t, _selected!),
                  ),
                ),
              ],
            ],
          );
        }

        return Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(t.spaceMd, t.spaceSm, t.spaceMd, 0),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: HarrborSegmented<DriveRootScope>(
                  options: [
                    for (final root in DriveRootScope.values)
                      HarrborOption(value: root, label: root.label),
                  ],
                  value: _root,
                  onChanged: _selectRoot,
                ),
              ),
            ),
            Expanded(child: centerPane),
          ],
        );
      },
    );
  }

  Widget _buildInspectorContent(HarrborThemeTokens t, DriveEntry entry) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HarrborSectionHeader(title: 'Details'),
        HarrborSurface(
          variant: HarrborSurfaceVariant.subtle,
          padding: EdgeInsets.all(t.spaceMd),
          child: Column(
            children: [
              Icon(_iconFor(entry), size: 38, color: t.accent),
              const SizedBox(height: 10),
              Text(
                entry.name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              HarrborStatusBadge(
                label: entry.readOnly ? 'Read-only' : 'Read / Write',
                tone: entry.readOnly
                    ? HarrborBadgeTone.warning
                    : HarrborBadgeTone.healthy,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        HarrborSettingsRow(title: 'Type', subtitle: entry.kind.label),
        HarrborSettingsRow(title: 'Size', subtitle: entry.sizeLabel),
        HarrborSettingsRow(title: 'Modified', subtitle: entry.modifiedLabel),
        HarrborSettingsRow(title: 'Path', subtitle: entry.fullPath),
        const SizedBox(height: 12),
        Text(
          'File download & "Open with" are coming in the next Files update.',
          textAlign: TextAlign.center,
          style: TextStyle(color: t.textMuted, fontSize: 12),
        ),
      ],
    );
  }

  IconData _folderGlyph(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('photo') || lower.contains('image')) {
      return Icons.photo_library_outlined;
    }
    if (lower.contains('doc')) return Icons.description_outlined;
    if (lower.contains('download')) return Icons.download_outlined;
    if (lower.contains('video')) return Icons.movie_outlined;
    if (lower.contains('project')) return Icons.layers_outlined;
    return Icons.folder_outlined;
  }
}

/// Brand-tinted Umbrel-style folder icon with subtle front symbol.
class _UmbrelFolderTile extends StatelessWidget {
  const _UmbrelFolderTile({
    required this.color,
    required this.glyph,
    this.compact = false,
  });

  final Color color;
  final IconData glyph;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final w = compact ? 32.0 : 72.0;
    final h = compact ? 26.0 : 58.0;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _FolderPainter(color: color)),
          ),
          if (!compact)
            Align(
              alignment: const Alignment(0, 0.25),
              child: Icon(
                glyph,
                size: 22,
                color: Colors.black.withAlpha(90),
              ),
            ),
        ],
      ),
    );
  }
}

class _FolderPainter extends CustomPainter {
  const _FolderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final back = Path()
      ..moveTo(0, h * 0.22)
      ..quadraticBezierTo(0, h * 0.08, h * 0.14, h * 0.08)
      ..lineTo(w * 0.36, h * 0.08)
      ..quadraticBezierTo(w * 0.42, h * 0.08, w * 0.48, h * 0.20)
      ..lineTo(w - h * 0.12, h * 0.20)
      ..quadraticBezierTo(w, h * 0.20, w, h * 0.32)
      ..lineTo(w, h - h * 0.12)
      ..quadraticBezierTo(w, h, w - h * 0.12, h)
      ..lineTo(h * 0.12, h)
      ..quadraticBezierTo(0, h, 0, h - h * 0.12)
      ..close();
    canvas.drawPath(back, Paint()..color = color.withAlpha(210));

    final front = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, h * 0.24, w, h * 0.76),
      Radius.circular(h * 0.14),
    );
    canvas.drawRRect(
      front,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, Color.lerp(color, Colors.black, 0.22)!],
        ).createShader(Rect.fromLTWH(0, h * 0.24, w, h * 0.76)),
    );
  }

  @override
  bool shouldRepaint(covariant _FolderPainter old) => old.color != color;
}
