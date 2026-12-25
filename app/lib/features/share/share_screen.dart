import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_files/mod_files.dart';

import '../../bootstrap.dart';
import '../../services/share_inbox.dart';
import '../settings/settings_page.dart';

/// Where to put what was shared from another app on the phone.
class ShareScreen extends StatefulWidget {
  const ShareScreen({
    super.key,
    required this.runtime,
    required this.files,
    required this.onDone,
  });

  final HarrborRuntime runtime;
  final List<SharedFile> files;
  final VoidCallback onDone;

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  late final List<SharedFile> _left = [...widget.files];
  late final int _count = widget.files.length;
  late final bool _pictures = widget.files.every((f) => f.isPicture);

  Map<String, dynamic>? _targets;
  String _album = '';

  /// What is being sent and where. Null while nothing has been chosen.
  Future<void> Function(SharedFile file, void Function(double part) progress)? _send;
  String _where = '';
  double _part = 0;
  bool _busy = false;
  String? _problem;

  HarrborApiClient? get _client => widget.runtime.connection.client;

  @override
  void initState() {
    super.initState();
    widget.runtime.connection.addListener(_ask);
    _targets = widget.runtime.connection.lastKnown.get('share');
    _ask();
  }

  @override
  void dispose() {
    widget.runtime.connection.removeListener(_ask);
    for (final f in _left) {
      _forget(f);
    }
    super.dispose();
  }

  /// Harrbor may only just have opened, and still be connecting.
  Future<void> _ask() async {
    final client = _client;
    if (client == null || !_pictures) return;
    try {
      final got = await client.shareTargets();
      widget.runtime.connection.lastKnown.keep('share', got);
      if (mounted) setState(() => _targets = got);
    } catch (_) {
      if (mounted) {
        setState(() => _targets ??= const {
              'ready': false,
              'problem': 'Your server did not answer.',
            });
      }
    }
  }

  void _forget(SharedFile f) =>
      f.file.parent.delete(recursive: true).ignore();

  Future<void> _start(
    String where,
    Future<void> Function(SharedFile, void Function(double)) send,
  ) async {
    setState(() {
      _where = where;
      _send = send;
      _busy = true;
      _problem = null;
    });
    while (_left.isNotEmpty) {
      final file = _left.first;
      try {
        await send(file, (part) {
          if (mounted) setState(() => _part = part);
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _busy = false;
            _problem = '"${file.name}" was not sent. Check your connection.';
          });
        }
        return;
      }
      _forget(file);
      // Closed half-way: what is left stays unsent.
      if (!mounted) return;
      setState(() {
        _left.removeAt(0);
        _part = 0;
      });
    }
    widget.runtime.notifications.show(
      title: '${_things(_count)} sent',
      message: 'To $where.',
      icon: Icons.check_circle_outline,
    );
    widget.onDone();
  }

  String _things(int n) {
    final one = _pictures ? 'picture' : 'file';
    return n == 1 ? '1 $one' : '$n ${one}s';
  }

  void _toFotoScale({required bool enlarge}) {
    final client = _client;
    if (client == null) return;
    unawaited(_start(
      enlarge ? 'Foto Scale' : 'Immich',
      (f, _) => client.sharePicture(
        f.file,
        name: f.name,
        enlarge: enlarge,
        album: _album,
      ),
    ));
  }

  Future<void> _toFiles() async {
    final client = _client;
    if (client == null) return;
    final folder = await pickFolder(
      context,
      client: client,
      title: 'Save to',
      startPath: DriveRootScope.personal.path,
    );
    if (folder == null || !mounted) return;
    await _start(
      folder == DriveRootScope.personal.path ? 'My files' : folder.split('/').last,
      (f, progress) async => client.uploadFile(
        folder: folder,
        name: f.name,
        size: await f.file.length(),
        openRead: f.file.openRead,
        onProgress: (sent, total) => progress(total == 0 ? 0 : sent / total),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.runtime.connection,
      builder: (context, _) => HarrborPage(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        children: [
          HarrborWindowHeader(title: 'Share', subtitle: _things(_count)),
          const SizedBox(height: 18),
          if (_pictures) ...[_previews(context), const SizedBox(height: 22)],
          if (_send == null) ..._choices() else _progress(context),
        ],
      ),
    );
  }

  Widget _previews(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    const most = 12;
    final wide = (96 * MediaQuery.devicePixelRatioOf(context)).round();
    final more = _count - most;
    Widget tile(Widget child) => Padding(
          padding: const EdgeInsets.only(right: 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radiusToast),
            child: Container(
              width: 96,
              height: 96,
              color: t.buttonFill,
              alignment: Alignment.center,
              child: child,
            ),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final f in widget.files.take(most))
            tile(Image.file(
              f.file,
              width: 96,
              height: 96,
              fit: BoxFit.cover,
              cacheWidth: wide,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) =>
                  Icon(Icons.image_outlined, color: t.textLabel),
            )),
          if (more > 0)
            tile(Text('+$more', style: TextStyle(color: t.textSecondary))),
        ],
      ),
    );
  }

  List<Widget> _choices() {
    final online = _client != null;
    final targets = _targets;
    final ready = online && targets?['ready'] == true;
    final why = !online
        ? 'Connecting to your server.'
        : targets == null
            ? 'Asking your server.'
            : '${targets['problem'] ?? ''}';
    final albums = [
      for (final a in (targets?['albums'] as List? ?? const []).whereType<Map>())
        HarrborOption(value: '${a['id']}', label: '${a['name']}'),
    ];
    return [
      if (_pictures)
        SettingsGroup(
          title: 'Immich',
          children: [
            if (ready && albums.isNotEmpty)
              HarrborSettingsRow(
                title: 'Album',
                trailing: HarrborSelect<String>(
                  semanticLabel: 'Album',
                  value: _album,
                  options: [
                    const HarrborOption(value: '', label: 'None'),
                    ...albums,
                  ],
                  onChanged: (v) => setState(() => _album = v),
                ),
              ),
            HarrborSettingsRow(
              key: const ValueKey('share_keep'),
              icon: Icons.photo_library_outlined,
              title: 'Save as it is',
              subtitle: ready ? null : why,
              opensPage: ready,
              onTap: ready ? () => _toFotoScale(enlarge: false) : null,
            ),
            HarrborSettingsRow(
              key: const ValueKey('share_enlarge'),
              icon: Icons.auto_awesome_outlined,
              title: 'Enlarge with Foto Scale',
              subtitle: ready ? 'Saved in Immich when it is done' : why,
              opensPage: ready,
              onTap: ready ? () => _toFotoScale(enlarge: true) : null,
            ),
          ],
        ),
      SettingsGroup(
        title: 'Files',
        children: [
          HarrborSettingsRow(
            key: const ValueKey('share_files'),
            icon: Icons.folder_outlined,
            title: 'Save in a folder',
            subtitle: online ? 'On your Google Drive' : 'Connecting to your server.',
            opensPage: online,
            onTap: online ? _toFiles : null,
          ),
        ],
      ),
    ];
  }

  Widget _progress(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final done = _count - _left.length;
    return HarrborCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _problem ?? 'Sending ${done + (_left.isEmpty ? 0 : 1)} of $_count to $_where',
            style: TextStyle(color: t.textPrimary, fontSize: 14),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: _count == 1 && _part == 0 && _busy
                  ? null
                  : (done + _part) / _count,
              minHeight: 5,
              color: t.accent,
              backgroundColor: t.buttonFill,
            ),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 16),
            HarrborButton(
              label: 'Try again',
              onPressed: () => unawaited(_start(_where, _send!)),
            ),
          ],
        ],
      ),
    );
  }
}
