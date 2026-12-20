import 'dart:convert';
import 'dart:io';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'src/models.dart';

export 'src/models.dart';

/// Swappable file explorer module layered on top of Layer 0 [StorageProvider].
class FilesModule extends HarrborModule {
  const FilesModule({
    this.repository = const SampleDriveRepository(),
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

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _loadDiskCache();
    widget.connection.addListener(_refreshIfConnected);
    _refreshIfConnected();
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
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New folder'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Folder name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(ctrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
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

  IconData _iconFor(DriveEntryKind kind) => switch (kind) {
        DriveEntryKind.folder => Icons.folder_outlined,
        DriveEntryKind.document => Icons.description_outlined,
        DriveEntryKind.image => Icons.image_outlined,
        DriveEntryKind.archive => Icons.archive_outlined,
        DriveEntryKind.other => Icons.insert_drive_file_outlined,
      };

  Future<void> _openWithSystem(String path) async {
    final result = await widget.storage.openLocation(path);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.message)),
    );
  }

  void _handleTapEntry(DriveEntry entry, bool isDesktop) {
    if (entry.isFolder) {
      _navigateTo(entry.fullPath);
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

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final entries = _visibleEntries;
    final usedTb = _liveUsedTb ?? widget.repository.usedTb;
    final totalTb = _liveTotalTb ?? widget.repository.totalTb;
    final isLive = _liveEntries != null;
    final isCached = !isLive && _cachedByPath.containsKey(_currentPath);
    final statusBadgeLabel = isLive
        ? 'Live Drive'
        : (isCached
            ? 'Cached'
            : (widget.connection.isConnected ? 'Syncing' : 'Preview'));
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
                        ? _breadcrumbs[i]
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
            SegmentedButton<bool>(
              key: const ValueKey('files_view_toggle'),
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.view_list_outlined, size: 18),
                  label: Text('List'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.grid_view_outlined, size: 18),
                  label: Text('Grid'),
                ),
              ],
              selected: {_gridMode},
              onSelectionChanged: (set) =>
                  setState(() => _gridMode = set.first),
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
            if (widget.connection.isConnected && !_root.isReadOnly)
              OutlinedButton.icon(
                onPressed: _loading ? null : _promptNewFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 17),
                label: const Text('New folder'),
              ),
            if (widget.connection.isConnected)
              IconButton(
                tooltip: 'Refresh folder',
                onPressed: _loading ? null : _refreshIfConnected,
                icon: const Icon(Icons.refresh, size: 19),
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
                        action: OutlinedButton(
                          onPressed: _refreshIfConnected,
                          child: const Text('Retry'),
                        ),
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
                          final isSelected = _selected?.id == entry.id;
                          return InkWell(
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
                                      color: t.brandLighter,
                                      glyph: _folderGlyph(entry.name),
                                    )
                                  else
                                    Container(
                                      width: 68,
                                      height: 58,
                                      decoration: BoxDecoration(
                                        color: const Color(0x14FFFFFF),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: const Color(0x1FFFFFFF),
                                        ),
                                      ),
                                      child: Icon(
                                        _iconFor(entry.kind),
                                        size: 28,
                                        color: Colors.white,
                                      ),
                                    ),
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
                          );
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
                      return HarrborSettingsRow(
                        leading: entry.isFolder
                            ? SizedBox(
                                width: 32,
                                height: 28,
                                child: _UmbrelFolderTile(
                                  color: t.brandLighter,
                                  glyph: _folderGlyph(entry.name),
                                  compact: true,
                                ),
                              )
                            : HarrborIconTile(icon: _iconFor(entry.kind)),
                        title: entry.name,
                        subtitle:
                            '${entry.kind.label} · ${entry.sizeLabel} · Modified ${entry.modifiedLabel}',
                        badge: entry.readOnly
                            ? const HarrborStatusBadge(
                                label: 'Read-only',
                                tone: HarrborBadgeTone.warning,
                              )
                            : null,
                        trailing: Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: t.textMuted,
                        ),
                        onTap: () => _handleTapEntry(entry, isDesktop),
                      );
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
                    toolbar,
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
                    child: explorerBody,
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
                        label: '/Personal-Harrbor',
                        selected: _root == DriveRootScope.personal,
                        onTap: () => _selectRoot(DriveRootScope.personal),
                      ),
                      const SizedBox(height: 4),
                      HarrborSidebarNavItem(
                        icon: Icons.visibility_outlined,
                        label: '/Work-Nextcloud',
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
              VerticalDivider(width: 1, color: t.borderSubtle),
              SizedBox(
                width: 260,
                child: Padding(
                  padding: EdgeInsets.all(t.spaceMd),
                  child: _selected == null
                      ? HarrborEmptyState(
                          icon: Icons.info_outline,
                          title: 'Inspector',
                          message:
                              'Select a file to inspect metadata or open it with the system handler.',
                          action: OutlinedButton(
                            onPressed: () => _openWithSystem(_currentPath),
                            child: const Text('Open folder'),
                          ),
                        )
                      : _buildInspectorContent(t, _selected!),
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(t.spaceMd, t.spaceSm, t.spaceMd, 0),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('/Personal-Harrbor'),
                      selected: _root == DriveRootScope.personal,
                      onSelected: (_) => _selectRoot(DriveRootScope.personal),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('/Work-Nextcloud'),
                      selected: _root == DriveRootScope.workReadOnly,
                      onSelected: (_) =>
                          _selectRoot(DriveRootScope.workReadOnly),
                    ),
                  ],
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
              Icon(_iconFor(entry.kind), size: 38, color: t.accent),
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
        FilledButton.icon(
          onPressed: () => _openWithSystem(entry.fullPath),
          icon: const Icon(Icons.open_in_new, size: 17),
          label: const Text('Open with system handler'),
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
