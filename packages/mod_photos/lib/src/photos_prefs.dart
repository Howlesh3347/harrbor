import 'package:harrbor_core/harrbor_core.dart';

enum PhotoDates {
  auto('By size'),
  day('Day'),
  month('Month'),
  none('None');

  const PhotoDates(this.label);

  final String label;
}

enum ViewerBackground {
  black('Black'),
  harrbor('Like Harrbor'),
  white('White');

  const ViewerBackground(this.label);

  final String label;
}

enum SlideChange {
  fade('Fade'),
  zoom('Slow zoom'),
  none('None');

  const SlideChange(this.label);

  final String label;
}

enum VideoLoop {
  never('Never'),
  short('Short ones'),
  always('Always');

  const VideoLoop(this.label);

  final String label;
}

/// How Photos looks and behaves. What depends on the screen is kept for each
/// device, the rest is the same everywhere.
class PhotosPrefs {
  const PhotosPrefs(this.store, this.device);

  final SettingsStore store;
  final DeviceKind device;

  T _get<T>(String key, T usual) =>
      store.resolve<T>('photos.$key', device: device, fallback: usual);

  T _of<T extends Enum>(String key, List<T> all, T usual) =>
      all.asNameMap()[_get<String>(key, usual.name)] ?? usual;

  void _set(String key, Object value) => store.setShared<Object>('photos.$key', value);
  void _setHere(String key, Object value) =>
      store.setDeviceOverride<Object>('photos.$key', device, value);

  /// Which of `gridSizes`, null for the usual one.
  int? get gridSize {
    final size = _get('grid_size', -1);
    return size < 0 ? null : size;
  }

  set gridSize(int? size) => _setHere('grid_size', size ?? -1);

  bool get panelOpen => _get('panel_open', true);
  set panelOpen(bool open) => _setHere('panel_open', open);

  PhotoDates get dates => _of('dates', PhotoDates.values, PhotoDates.auto);
  set dates(PhotoDates v) => _set('dates', v.name);

  bool get oldestFirst => _get('oldest_first', false);
  set oldestFirst(bool v) => _set('oldest_first', v);

  bool get showCount => _get('show_count', true);
  set showCount(bool v) => _set('show_count', v);

  bool get showHeart => _get('show_heart', true);
  set showHeart(bool v) => _set('show_heart', v);

  bool get showLength => _get('show_length', true);
  set showLength(bool v) => _set('show_length', v);

  /// The buttons, as soon as a picture opens.
  bool get showButtons => _get('show_buttons', true);
  set showButtons(bool v) => _set('show_buttons', v);

  bool get showFacts => _get('show_facts', false);
  set showFacts(bool v) => _set('show_facts', v);

  bool get tapEdges => _get('tap_edges', false);
  set tapEdges(bool v) => _set('tap_edges', v);

  ViewerBackground get background =>
      _of('background', ViewerBackground.values, ViewerBackground.black);
  set background(ViewerBackground v) => _set('background', v.name);

  bool get bright => _get('bright', false);
  set bright(bool v) => _setHere('bright', v);

  bool get awake => _get('awake', false);
  set awake(bool v) => _setHere('awake', v);

  bool get askDelete => _get('ask_delete', false);
  set askDelete(bool v) => _set('ask_delete', v);

  int get slideSeconds => _get('slide_seconds', 5).clamp(1, 600);
  set slideSeconds(int v) => _set('slide_seconds', v);

  bool get slideShuffle => _get('slide_shuffle', false);
  set slideShuffle(bool v) => _set('slide_shuffle', v);

  bool get slideRepeat => _get('slide_repeat', true);
  set slideRepeat(bool v) => _set('slide_repeat', v);

  bool get slideFill => _get('slide_fill', false);
  set slideFill(bool v) => _set('slide_fill', v);

  SlideChange get slideChange => _of('slide_change', SlideChange.values, SlideChange.fade);
  set slideChange(SlideChange v) => _set('slide_change', v.name);

  bool get videoAuto => _get('video_auto', true);
  set videoAuto(bool v) => _set('video_auto', v);

  bool get videoMuted => _get('video_muted', false);
  set videoMuted(bool v) => _set('video_muted', v);

  VideoLoop get videoLoop => _of('video_loop', VideoLoop.values, VideoLoop.short);
  set videoLoop(VideoLoop v) => _set('video_loop', v.name);

  bool get videoResume => _get('video_resume', true);
  set videoResume(bool v) => _set('video_resume', v);

  /// Up and down at the sides of a video: brightness and volume.
  bool get videoSwipe => _get('video_swipe', true);
  set videoSwipe(bool v) => _setHere('video_swipe', v);

  bool get videoOriginal => _get('video_original', false);
  set videoOriginal(bool v) => _setHere('video_original', v);
}
