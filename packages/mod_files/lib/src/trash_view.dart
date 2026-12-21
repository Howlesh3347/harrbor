import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'file_viewer.dart' show formatBytes;

/// Opens Trash: items deleted from My files, kept for 30 days.
Future<void> showTrash(BuildContext context, {required HarrborApiClient client}) =>
    showHarrborDialog<void>(
      context: context,
      title: 'Trash',
      content: TrashList(client: client),
      actions: const [HarrborDialogAction<void>(label: 'Done', result: null)],
    );

class TrashList extends StatefulWidget {
  const TrashList({super.key, required this.client});

  final HarrborApiClient client;

  @override
  State<TrashList> createState() => _TrashListState();
}

class _TrashListState extends State<TrashList> {
  List<Map<String, dynamic>> _items = const [];
  int _retentionDays = 30;
  bool _loading = true;
  String? _error;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.client.listTrash();
      if (!mounted) return;
      setState(() {
        _items = [
          for (final i in (res['items'] as List? ?? const []))
            Map<String, dynamic>.from(i as Map),
        ];
        _retentionDays = (res['retention_days'] as num?)?.toInt() ?? 30;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = '$err';
        _loading = false;
      });
    }
  }

  Future<void> _run(String id, Future<void> Function() body, {bool restore = false}) async {
    setState(() => _busyId = id);
    try {
      await body();
      await _load();
    } catch (err) {
      if (mounted) {
        showHarrborToast(context,
            title: restore ? 'Could not restore' : 'Could not delete',
            message: '$err',
            icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _emptyAll() async {
    final ok = await showHarrborDialog<bool>(
      context: context,
      title: 'Empty Trash?',
      message: '${_items.length} items will be deleted permanently. This cannot be undone.',
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Empty Trash',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
    );
    if (ok == true) await _run('*', () => widget.client.emptyTrash());
  }

  String _daysLeft(num? expiresAt) {
    if (expiresAt == null) return '';
    final left = DateTime.fromMillisecondsSinceEpoch((expiresAt * 1000).toInt())
        .difference(DateTime.now())
        .inDays;
    return left <= 0 ? 'Deleted today' : '$left days left';
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final Widget body;
    if (_loading && _items.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (_error != null) {
      body = HarrborEmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load Trash',
        message: _error!,
      );
    } else if (_items.isEmpty) {
      body = HarrborEmptyState(
        icon: Icons.delete_outline_rounded,
        title: 'Trash is empty',
        message: 'Deleted files stay here for $_retentionDays days.',
      );
    } else {
      body = ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: _items.length,
          separatorBuilder: (_, __) => Divider(height: 1, color: t.borderSubtle),
          itemBuilder: (context, i) {
            final item = _items[i];
            final id = '${item['id']}';
            final isDir = item['is_dir'] == true;
            final meta = [
              if (!isDir) formatBytes((item['size_bytes'] as num?)?.toInt() ?? 0),
              _daysLeft(item['expires_at'] as num?),
            ].where((s) => s.isNotEmpty).join(', ');
            return Padding(
              key: ValueKey('trash_item_$id'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(isDir ? Icons.folder_rounded : Icons.insert_drive_file_outlined,
                      size: 20, color: t.textMuted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${item['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: t.textTitle, fontSize: 13.5)),
                        Text('${item['original_path']}${meta.isEmpty ? '' : ' · $meta'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: t.textMuted, fontSize: 11.5)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  HarrborButton(
                    key: ValueKey('trash_restore_$id'),
                    label: 'Restore',
                    compact: true,
                    busy: _busyId == id,
                    onPressed: _busyId != null
                        ? null
                        : () => _run(id, () => widget.client.restoreFromTrash([id]), restore: true),
                  ),
                  HarrborIconButton(
                    icon: Icons.delete_forever_outlined,
                    label: 'Delete permanently',
                    onPressed: _busyId != null
                        ? null
                        : () => _run(id, () => widget.client.emptyTrash(ids: [id])),
                  ),
                ],
              ),
            );
          },
        ),
      );
    }

    return SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            if (_items.isNotEmpty) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: HarrborButton(
                  key: const ValueKey('trash_empty_all'),
                  label: 'Empty Trash',
                  icon: Icons.delete_sweep_outlined,
                  variant: HarrborButtonVariant.destructive,
                  busy: _busyId == '*',
                  onPressed: _busyId != null ? null : _emptyAll,
                ),
              ),
            ],
          ],
        ),
    );
  }
}
