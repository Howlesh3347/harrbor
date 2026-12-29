import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';
import '../../services/share_inbox.dart';
import 'share_screen.dart';

/// The share sheet as an app of its own: one small window, and around it the
/// app you are sharing from.
class ShareApp extends StatefulWidget {
  const ShareApp({
    super.key,
    required this.runtime,
    this.inbox = const ShareInbox(),
    this.client,
  });

  final HarrborRuntime runtime;
  final ShareInbox inbox;

  /// Defaults to the saved sign-in.
  final HarrborApiClient? client;

  @override
  State<ShareApp> createState() => _ShareAppState();
}

class _ShareAppState extends State<ShareApp> {
  List<SharedFile>? _files;
  String? _choice;
  Map<String, dynamic>? _known;
  String _album = '';
  bool _sending = false;

  late final bool _signedOut = widget.runtime.needsSignIn;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final known = widget.inbox.known();
    final choice = widget.inbox.choice();
    final album = widget.inbox.album();
    final files = await widget.inbox.take();
    if (files.isEmpty) {
      await widget.inbox.close('Harrbor can take pictures and files, not links.');
      return;
    }
    _known = await known;
    _choice = await choice;
    _album = await album;
    if (mounted) setState(() => _files = files);
  }

  void _close() => unawaited(widget.inbox.close());

  @override
  Widget build(BuildContext context) {
    final files = _files;
    return MaterialApp(
      title: 'Harrbor',
      debugShowCheckedModeBanner: false,
      theme: HarrborTheme.dark(harrborTokens(widget.runtime)),
      home: PopScope(
        canPop: !_sending,
        child: Material(
          type: MaterialType.transparency,
          child: files == null
              ? const SizedBox.shrink()
              : HarrborWindow(
                  size: HarrborWindowSize.small,
                  // Nothing may show through: another app is behind it.
                  overWindow: true,
                  onClose: _close,
                  onTapOutside: _sending ? () {} : _close,
                  child: _signedOut ? _signInFirst() : _choices(files),
                ),
        ),
      ),
    );
  }

  Widget _choices(List<SharedFile> files) => ShareScreen(
        files: files,
        client: widget.client ??
            HarrborApiClient(config: widget.runtime.connection.config),
        known: _known,
        choice: _choice,
        album: _album,
        onAlbum: (id) => unawaited(widget.inbox.keepAlbum(id)),
        onAnswer: (answer) => unawaited(widget.inbox.keep(answer)),
        onSending: (sending) => setState(() => _sending = sending),
        onUsed: (choice) => unawaited(widget.inbox.used(choice)),
        onSent: (jobs) => unawaited(widget.inbox.sent(jobs)),
        onDone: (say) => unawaited(widget.inbox.close(say)),
      );

  Widget _signInFirst() => HarrborPage(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        children: [
          const HarrborWindowHeader(
            title: 'Share',
            subtitle: 'Sign in to Harrbor first, then share again.',
          ),
          const SizedBox(height: 22),
          HarrborButton(
            label: 'Open Harrbor',
            onPressed: () async {
              await widget.inbox.openHarrbor();
              await widget.inbox.close();
            },
          ),
        ],
      );
}
