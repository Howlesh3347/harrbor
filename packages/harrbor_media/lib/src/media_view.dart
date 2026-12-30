import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'media_controls.dart';

bool _mediaKitReady = false;

void _ensureMediaKit() {
  if (_mediaKitReady) return;
  MediaKit.ensureInitialized();
  _mediaKitReady = true;
}

/// Plays a video or a sound file from an address.
class HarrborMediaView extends StatefulWidget {
  const HarrborMediaView({
    super.key,
    required this.url,
    this.headers = const {},
    this.audioOnly = false,
    this.title = '',
  });

  final String url;
  final Map<String, String> headers;
  final bool audioOnly;
  final String title;

  @override
  State<HarrborMediaView> createState() => _HarrborMediaViewState();
}

class _HarrborMediaViewState extends State<HarrborMediaView> {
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
