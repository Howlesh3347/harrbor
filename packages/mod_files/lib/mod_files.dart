import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'src/models.dart';

export 'src/models.dart';

/// Swappable file explorer module layered on top of Layer 0 [StorageProvider].
class FilesModule extends HarrborModule {
  const FilesModule({
    this.repository = const SampleDriveRepository(),
  });

  final DriveRepository repository;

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
    );
  }
}

class _FilesExplorerView extends StatefulWidget {
  const _FilesExplorerView({
    required this.repository,
    required this.storage,
  });

  final DriveRepository repository;
  final StorageProvider storage;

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

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _selectRoot(DriveRootScope root) {
    setState(() {
      _root = root;
      _currentPath = root.path;
      _selected = null;
      _query = '';
      _searchController.clear();
    });
  }

  void _navigateTo(String path) {
    setState(() {
      _currentPath = path;
      _selected = null;
    });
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
    final items = widget.repository.listChildren(_currentPath);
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
            if (_root.isReadOnly)
              const HarrborStatusBadge(
                label: 'Read-only',
                tone: HarrborBadgeTone.warning,
              ),
          ],
        );

        final explorerBody = entries.isEmpty
            ? HarrborEmptyState(
                icon: Icons.folder_open_outlined,
                title: 'Folder is empty',
                message: _query.trim().isEmpty
                    ? 'No items found in $_currentPath.'
                    : 'No items match "$_query".',
              )
            : (_gridMode
                ? GridView.builder(
                    padding: EdgeInsets.all(t.spaceMd),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 200,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1.05,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final isSelected = _selected?.id == entry.id;
                      return HarrborSurface(
                        variant: isSelected
                            ? HarrborSurfaceVariant.framedAccent
                            : HarrborSurfaceVariant.standard,
                        onTap: () => _handleTapEntry(entry, isDesktop),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _iconFor(entry.kind),
                              size: 30,
                              color: entry.isFolder ? t.accent : t.textPrimary,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              entry.name,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: t.textPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              entry.sizeLabel,
                              style: TextStyle(color: t.textMuted, fontSize: 11),
                            ),
                          ],
                        ),
                      );
                    },
                  )
                : ListView.separated(
                    padding: EdgeInsets.symmetric(vertical: t.spaceXs),
                    itemCount: entries.length,
                    separatorBuilder: (context, index) =>
                        Divider(height: 1, color: t.borderSubtle),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return HarrborSettingsRow(
                        leading: Icon(
                          _iconFor(entry.kind),
                          color: entry.isFolder ? t.accent : t.textSecondary,
                        ),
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

        final centerPane = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.all(t.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  breadcrumbRow,
                  const SizedBox(height: 8),
                  toolbar,
                ],
              ),
            ),
            Divider(height: 1, color: t.borderSubtle),
            Expanded(child: explorerBody),
          ],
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
                              'Google Drive',
                              style: TextStyle(
                                color: t.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${widget.repository.usedTb.toStringAsFixed(2)} TB / ${widget.repository.totalTb.toStringAsFixed(1)} TB',
                              style:
                                  TextStyle(color: t.textMuted, fontSize: 11),
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: widget.repository.usedTb /
                                    widget.repository.totalTb,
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
}
