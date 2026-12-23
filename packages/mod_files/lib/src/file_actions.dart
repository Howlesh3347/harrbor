import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';

/// File actions shared by the list, grid, context menu and selection bar.
/// Every action confirms with a toast; destructive ones offer Undo.
class FileActions {
  FileActions({
    required this.context,
    required this.client,
    required this.refresh,
    required this.uploads,
    this.onRemoved,
  });

  final BuildContext context;
  final HarrborApiClient client;
  final Future<void> Function() refresh;
  final UploadQueue uploads;

  /// Removes entries from the visible list right away, before the server re-list.
  final void Function(List<DriveEntry> items)? onRemoved;

  void _toast(String title, {String message = '', IconData icon = Icons.check_circle_outline_rounded, String? actionLabel, VoidCallback? onAction}) {
    if (!context.mounted) return;
    showHarrborToast(
      context,
      title: title,
      message: message,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  String _describe(List<DriveEntry> items) =>
      items.length == 1 ? items.first.name : '${items.length} items';

  Future<void> _guard(String failTitle, Future<void> Function() body) async {
    try {
      await body();
    } catch (err) {
      _toast(failTitle, message: '$err', icon: Icons.error_outline);
    }
  }

  Future<void> rename(DriveEntry entry) async {
    final ctrl = TextEditingController(text: entry.name);
    final ok = await showHarrborDialog<bool>(
      context: context,
      title: 'Rename',
      content: HarrborField(controller: ctrl, label: 'Name', autofocus: true),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Rename',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
    );
    final name = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true || name.isEmpty || name == entry.name) return;
    await _guard('Could not rename', () async {
      await client.renameFile(entry.fullPath, name);
      await refresh();
      _toast('Renamed', message: name, icon: Icons.drive_file_rename_outline);
    });
  }

  Future<void> delete(List<DriveEntry> items) async {
    if (items.isEmpty) return;
    // Hide right away; moving files on Drive can take a couple of seconds.
    // The refresh below brings them back if the server refused.
    onRemoved?.call(items);
    await _guard('Could not delete', () async {
      final res = await client.deleteFiles([for (final e in items) e.fullPath]);
      final ids = [
        for (final t in (res['trashed'] as List? ?? const []))
          '${(t as Map)['id']}',
      ];
      _toast(
        'Moved to Trash',
        message: _describe(items),
        icon: Icons.delete_outline_rounded,
        actionLabel: 'Undo',
        onAction: () => unawaited(_guard('Could not undo', () async {
          await client.restoreFromTrash(ids);
          await refresh();
        })),
      );
    });
    unawaited(refresh());
  }

  Future<void> transfer(List<DriveEntry> items, {required bool copy}) async {
    if (items.isEmpty) return;
    final destination = await pickFolder(
      context,
      client: client,
      title: copy ? 'Copy to' : 'Move to',
      startPath: items.first.parentPath.startsWith('/Work-Nextcloud')
          ? DriveRootScope.personal.path
          : items.first.parentPath,
    );
    if (destination == null) return;
    await _guard(copy ? 'Could not copy' : 'Could not move', () async {
      final paths = [for (final e in items) e.fullPath];
      if (copy) {
        await client.copyFiles(paths, destination);
      } else {
        await client.moveFiles(paths, destination);
      }
      await refresh();
      _toast(
        copy ? 'Copied' : 'Moved',
        message: '${_describe(items)} to ${destination.split('/').last}',
        icon: copy ? Icons.copy_rounded : Icons.drive_file_move_outline,
      );
    });
  }

  /// Picks files with the system picker and uploads them into [folder].
  Future<void> pickAndUpload(String folder) async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Upload to Harrbor');
    if (files.isEmpty) return;
    for (final f in files) {
      final path = f.path;
      if (path == null) continue;
      uploads.add(UploadJob(folder: folder, file: File(path), name: f.name));
    }
    uploads.start(client, onFinished: _onUploadFinished);
  }

  /// Uploads local files dropped onto the window.
  void uploadLocal(String folder, List<File> files) {
    for (final f in files) {
      uploads.add(UploadJob(folder: folder, file: f, name: f.uri.pathSegments.last));
    }
    uploads.start(client, onFinished: _onUploadFinished);
  }

  void _onUploadFinished(UploadJob job) {
    unawaited(refresh());
    if (job.error != null) {
      _toast('Upload failed', message: '${job.name}: ${job.error}', icon: Icons.error_outline);
    } else {
      _toast('Uploaded', message: job.name, icon: Icons.cloud_done_outlined);
    }
  }
}

/// One file waiting to upload or uploading.
class UploadJob {
  UploadJob({required this.folder, required this.file, required this.name});

  final String folder;
  final File file;
  final String name;
  int sent = 0;
  int total = 0;
  bool done = false;
  Object? error;

  double get progress => total == 0 ? 0 : sent / total;
}

/// Uploads files one at a time, resuming each after connection drops.
class UploadQueue extends ChangeNotifier {
  final List<UploadJob> _jobs = [];
  bool _running = false;

  List<UploadJob> get active => _jobs.where((j) => !j.done).toList(growable: false);

  void add(UploadJob job) {
    _jobs.add(job);
    notifyListeners();
  }

  Future<void> start(
    HarrborApiClient client, {
    required void Function(UploadJob job) onFinished,
  }) async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        final next = _jobs.where((j) => !j.done).firstOrNull;
        if (next == null) break;
        try {
          next.total = await next.file.length();
          await client.uploadFile(
            folder: next.folder,
            name: next.name,
            size: next.total,
            openRead: (start) => next.file.openRead(start),
            onProgress: (sent, total) {
              next.sent = sent;
              notifyListeners();
            },
          );
        } catch (err) {
          next.error = err;
        }
        next.done = true;
        notifyListeners();
        onFinished(next);
      }
      _jobs.removeWhere((j) => j.done);
    } finally {
      _running = false;
      notifyListeners();
    }
  }
}

/// Dialog for choosing a destination folder in My files.
Future<String?> pickFolder(
  BuildContext context, {
  required HarrborApiClient client,
  required String title,
  required String startPath,
}) {
  return showHarrborDialog<String?>(
    context: context,
    title: title,
    content: _FolderPicker(client: client, startPath: startPath),
    actions: const [
      HarrborDialogAction(label: 'Cancel', result: null),
    ],
  );
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.client, required this.startPath});

  final HarrborApiClient client;
  final String startPath;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  late String _path = widget.startPath;
  List<String>? _folders;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _folders = null);
    try {
      final res = await widget.client.listFiles(_path);
      final folders = [
        for (final e in (res['entries'] as List? ?? const []))
          if ((e as Map)['kind'] == 'folder') '${e['name']}',
      ];
      if (mounted) setState(() => _folders = folders);
    } catch (_) {
      if (mounted) setState(() => _folders = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final isRoot = _path == DriveRootScope.personal.path;
    final label = isRoot ? DriveRootScope.personal.label : _path.split('/').last;
    return SizedBox(
      height: 320,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HarrborIconButton(
                icon: Icons.arrow_upward_rounded,
                label: 'Up one folder',
                onPressed: isRoot
                    ? null
                    : () {
                        _path = _path.substring(0, _path.lastIndexOf('/'));
                        _load();
                      },
              ),
              SizedBox(width: t.spaceSm),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              HarrborButton(
                label: 'Choose this folder',
                variant: HarrborButtonVariant.primary,
                onPressed: () => Navigator.of(context).pop(_path),
              ),
            ],
          ),
          SizedBox(height: t.spaceSm),
          Expanded(
            child: _folders == null
                ? Center(child: CircularProgressIndicator(color: t.brandLightest))
                : _folders!.isEmpty
                    ? Center(
                        child: Text(
                          'No folders here.',
                          style: TextStyle(color: t.textMuted, fontSize: 13),
                        ),
                      )
                    : ListView(
                        children: [
                          for (final name in _folders!)
                            HarrborSettingsRow(
                              leading: Icon(Icons.folder_outlined, size: 18, color: t.textMuted),
                              title: name,
                              trailing: Icon(Icons.chevron_right_rounded, size: 18, color: t.textMuted),
                              onTap: () {
                                _path = '$_path/$name';
                                _load();
                              },
                            ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}
