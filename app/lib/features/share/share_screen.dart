import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_files/mod_files.dart';

import '../../services/share_inbox.dart';
import '../settings/settings_page.dart';

/// Where to put what was shared from another app on the phone. What can be done
/// with a picture comes from the server, so it changes with Foto Scale.
class ShareScreen extends StatefulWidget {
  const ShareScreen({
    super.key,
    required this.files,
    required this.client,
    required this.onDone,
    this.known,
    this.choice,
    this.album = '',
    this.onAlbum,
    this.onAnswer,
    this.onSending,
    this.onUsed,
    this.onSent,
  });

  final List<SharedFile> files;
  final HarrborApiClient client;

  /// The server's last answer, to start with.
  final Map<String, dynamic>? known;

  /// Already chosen, in the share menu itself: starts at once.
  final String? choice;

  /// The album used last time, and the one used now.
  final String album;
  final ValueChanged<String>? onAlbum;

  final ValueChanged<Map<String, dynamic>>? onAnswer;
  final ValueChanged<bool>? onSending;
  final ValueChanged<String>? onUsed;

  /// The numbers they got in Foto Scale.
  final ValueChanged<List<int>>? onSent;

  /// Everything was sent; says where.
  final ValueChanged<String> onDone;

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  late final List<SharedFile> _left = [...widget.files];
  late final int _count = widget.files.length;
  late final bool _pictures = widget.files.every((f) => f.isPicture);

  Map<String, dynamic>? _targets;
  late String _album = widget.album;
  final List<int> _jobs = [];

  /// What is being sent and where. Null while nothing has been chosen.
  Future<void> Function(SharedFile file, void Function(double part) progress)? _send;
  String _where = '';
  double _part = 0;
  bool _busy = false;
  String? _problem;

  static const _icons = {
    'save': Icons.photo_library_outlined,
    'upscale': Icons.auto_awesome_outlined,
    'upscale_reduce': Icons.auto_awesome_motion_outlined,
    'reduce': Icons.compress_rounded,
  };

  List<Map<Object?, Object?>> get _ways =>
      (_targets?['choices'] as List? ?? const []).whereType<Map>().toList();

  List<HarrborOption<String>> get _albums => [
        for (final a in (_targets?['albums'] as List? ?? const []).whereType<Map>())
          HarrborOption(value: '${a['id']}', label: '${a['name']}'),
      ];

  /// None once the album is no longer in Immich.
  String get _albumNow => _albums.any((a) => a.value == _album) ? _album : '';

  @override
  void initState() {
    super.initState();
    _targets = widget.known;
    unawaited(_ask());
  }

  Future<void> _ask() async {
    if (!_pictures) return;
    try {
      final got = await widget.client.shareTargets();
      widget.onAnswer?.call(got);
      if (!mounted) return;
      setState(() => _targets = got);
      final chosen = _ways.where((w) => w['id'] == widget.choice).firstOrNull;
      if (chosen != null && got['ready'] == true && _send == null) {
        _toImmich(chosen);
      }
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
    widget.onSending?.call(true);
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
          widget.onSending?.call(false);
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
    if (_jobs.isNotEmpty) widget.onSent?.call(_jobs);
    widget.onDone('${_things(_count)} sent to $where');
  }

  String _things(int n) {
    final one = _pictures ? 'picture' : 'file';
    return n == 1 ? '1 $one' : '$n ${one}s';
  }

  void _toImmich(Map<Object?, Object?> way) {
    final id = '${way['id']}';
    final album = _albumNow;
    widget.onUsed?.call(id);
    widget.onAlbum?.call(_album);
    unawaited(_start(
      '${way['to'] ?? 'Immich'}',
      (f, _) async {
        final job = await widget.client.sharePicture(
          f.file,
          name: f.name,
          choice: id,
          album: album,
        );
        if (job != null) _jobs.add(job);
      },
    ));
  }

  Future<void> _toFiles() async {
    final folder = await pickFolder(
      context,
      client: widget.client,
      title: 'Save to',
      startPath: DriveRootScope.personal.path,
    );
    if (folder == null || !mounted) return;
    await _start(
      folder == DriveRootScope.personal.path ? 'My files' : folder.split('/').last,
      (f, progress) async => widget.client.uploadFile(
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
    return HarrborPage(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        HarrborWindowHeader(title: 'Share', subtitle: _things(_count)),
        const SizedBox(height: 18),
        if (_pictures) ...[_previews(context), const SizedBox(height: 22)],
        if (_send == null) ..._choices() else _progress(context),
      ],
    );
  }

  Widget _previews(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    const most = 12;
    final wide = (72 * MediaQuery.devicePixelRatioOf(context)).round();
    final more = _count - most;
    Widget tile(Widget child) => Padding(
          padding: const EdgeInsets.only(right: 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radiusToast),
            child: Container(
              width: 72,
              height: 72,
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
              width: 72,
              height: 72,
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
    final targets = _targets;
    final ready = targets?['ready'] == true;
    final albums = _albums;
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
                  value: _albumNow,
                  options: [
                    const HarrborOption(value: '', label: 'None'),
                    ...albums,
                  ],
                  onChanged: (v) => setState(() => _album = v),
                ),
              ),
            if (ready)
              for (final way in _ways)
                HarrborSettingsRow(
                  key: ValueKey('share_${way['id']}'),
                  icon: _icons[way['id']] ?? Icons.photo_outlined,
                  title: '${way['title']}',
                  subtitle: way['about'] as String?,
                  opensPage: true,
                  onTap: () => _toImmich(way),
                )
            else
              HarrborSettingsRow(
                key: const ValueKey('share_not_ready'),
                icon: Icons.photo_library_outlined,
                title: targets == null ? 'Asking your server' : 'Not available now',
                subtitle: targets == null ? null : '${targets['problem']}',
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
            subtitle: 'On your Google Drive',
            opensPage: true,
            onTap: _toFiles,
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
              value: _count == 1 && _part == 0 && _busy && _left.isNotEmpty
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
