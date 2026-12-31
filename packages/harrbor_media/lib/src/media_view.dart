import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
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
    this.start = Duration.zero,
    this.loop = false,
    this.muted = false,
    this.leading = const [],
    this.trailing = const [],
    this.onVolumeSwipe = false,
    this.onBrightness,
    this.onLeft,
    this.onSwipe,
  });

  final String url;
  final Map<String, String> headers;
  final bool audioOnly;
  final String title;

  /// Where to begin.
  final Duration start;
  final bool loop;
  final bool muted;

  /// Buttons above the video, before and after the speed.
  final List<Widget> leading;
  final List<Widget> trailing;

  /// Volume by swiping at the right side, on a phone.
  final bool onVolumeSwipe;

  /// Brightness by swiping at the left side. Null: off.
  final ValueChanged<double>? onBrightness;

  /// Where it was, and how long it is, when it is left.
  final void Function(Duration position, Duration length)? onLeft;

  /// A swipe to the next (1) or the one before (-1).
  final ValueChanged<int>? onSwipe;

  /// Shown instead, as there is no player in tests.
  @visibleForTesting
  static Widget Function(HarrborMediaView view)? standIn;

  static const List<double> speeds = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3];

  @override
  State<HarrborMediaView> createState() => _HarrborMediaViewState();
}

class _HarrborMediaViewState extends State<HarrborMediaView> {
  Player? _player;
  VideoController? _controller;
  Offset? _down;

  @override
  void initState() {
    super.initState();
    if (HarrborMediaView.standIn != null) return;
    _ensureMediaKit();
    final player = _player = Player();
    _controller = VideoController(player);
    if (widget.muted) player.setVolume(0);
    if (widget.loop) player.setPlaylistMode(PlaylistMode.single);
    player.open(Media(widget.url, httpHeaders: widget.headers, start: widget.start));
  }

  @override
  void dispose() {
    if (_player case final player?) {
      widget.onLeft?.call(player.state.position, player.state.duration);
      player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (HarrborMediaView.standIn case final standIn?) return standIn(widget);
    final t = HarrborTheme.tokensOf(context);
    final player = _player!;
    Widget video = HarrborMediaControls(
      accent: t.brandLightest,
      top: [...widget.leading, const Spacer(), _Speed(player), ...widget.trailing],
      initialVolume: widget.muted ? 0 : 1,
      onVolume: widget.onVolumeSwipe ? (v) => player.setVolume(v * 100) : null,
      onBrightness: widget.onBrightness,
      child: Video(controller: _controller!),
    );
    if (widget.onSwipe case final onSwipe?) {
      // The player keeps every drag to itself, so this only looks on.
      video = Listener(
        onPointerDown: (e) => _down = e.kind == PointerDeviceKind.touch ? e.localPosition : null,
        onPointerUp: (e) {
          final from = _down;
          final box = context.findRenderObject() as RenderBox?;
          _down = null;
          if (from == null || box == null) return;
          // Not on the seek bar.
          if (from.dy > box.size.height - 150) return;
          final moved = e.localPosition - from;
          if (moved.dx.abs() > 70 && moved.dx.abs() > moved.dy.abs() * 2) {
            onSwipe(moved.dx < 0 ? 1 : -1);
          }
        },
        child: video,
      );
    }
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

/// How fast it plays.
class _Speed extends StatelessWidget {
  const _Speed(this.player);

  final Player player;

  static String _name(double speed) =>
      '${speed == speed.roundToDouble() ? speed.toStringAsFixed(0) : speed}x';

  @override
  Widget build(BuildContext context) => HarrborIconButton(
        key: const ValueKey('media_speed'),
        icon: Icons.speed_rounded,
        label: 'Speed',
        onPressed: () {
          final box = context.findRenderObject()! as RenderBox;
          showHarrborMenu(
            context,
            position: box.localToGlobal(box.size.bottomLeft(Offset.zero)),
            items: [
              for (final speed in HarrborMediaView.speeds)
                HarrborMenuItem(
                  label: _name(speed),
                  icon: player.state.rate == speed ? Icons.check_rounded : Icons.speed_rounded,
                  onSelected: () => player.setRate(speed),
                ),
            ],
          );
        },
      );
}
