import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'photos_prefs.dart';

/// How Photos looks and behaves.
class PhotosSettings extends StatelessWidget {
  const PhotosSettings({super.key, required this.prefs, required this.header});

  final PhotosPrefs prefs;
  final Widget header;

  @override
  Widget build(BuildContext context) {
    final phone = prefs.device == DeviceKind.android;
    Widget yesNo(String key, String title, bool value, ValueChanged<bool> set, {String? about}) =>
        HarrborSettingsRow(
          title: title,
          subtitle: about,
          trailing: Switch(key: ValueKey('photos_$key'), value: value, onChanged: set),
        );
    Widget choose<T extends Object>(
      String key,
      String title,
      List<T> all,
      String Function(T) label,
      T value,
      ValueChanged<T> set, {
      String? about,
    }) =>
        HarrborSettingsRow(
          title: title,
          subtitle: about,
          trailing: HarrborSelect<T>(
            key: ValueKey('photos_$key'),
            semanticLabel: title,
            options: [
              for (final one in [...all, if (!all.contains(value)) value])
                HarrborOption(value: one, label: label(one)),
            ],
            value: value,
            onChanged: set,
          ),
        );
    return ListenableBuilder(
      listenable: prefs.store,
      builder: (context, _) => LayoutBuilder(
        builder: (context, space) {
          final side = HarrborWindow.contentPadding(space.maxWidth).left;
          return HarrborPage(
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
            children: [
              header,
              for (final group in [
                HarrborGroup(
                  title: 'Grid',
                  children: [
                    choose(
                      'dates',
                      'Dates between the pictures',
                      PhotoDates.values,
                      (d) => d.label,
                      prefs.dates,
                      (d) => prefs.dates = d,
                      about: 'By size: days, and months when the pictures are small.',
                    ),
                    choose(
                      'order',
                      'Order',
                      const [false, true],
                      (oldest) => oldest ? 'Oldest first' : 'Newest first',
                      prefs.oldestFirst,
                      (v) => prefs.oldestFirst = v,
                    ),
                    yesNo('show_count', 'Number of versions', prefs.showCount,
                        (v) => prefs.showCount = v),
                    yesNo('show_heart', 'Heart on favourites', prefs.showHeart,
                        (v) => prefs.showHeart = v),
                    yesNo('show_length', 'Length of videos', prefs.showLength,
                        (v) => prefs.showLength = v),
                  ],
                ),
                HarrborGroup(
                  title: 'Looking at a picture',
                  children: [
                    yesNo(
                      'show_buttons',
                      'Buttons when it opens',
                      prefs.showButtons,
                      (v) => prefs.showButtons = v,
                      about: 'Tapping the picture shows and hides them.',
                    ),
                    yesNo('show_facts', 'Name and size below the date', prefs.showFacts,
                        (v) => prefs.showFacts = v),
                    yesNo('tap_edges', 'Tap the sides for the one before or after', prefs.tapEdges,
                        (v) => prefs.tapEdges = v),
                    choose(
                      'background',
                      'Background',
                      ViewerBackground.values,
                      (b) => b.label,
                      prefs.background,
                      (b) => prefs.background = b,
                    ),
                    if (phone) ...[
                      yesNo('bright', 'Full brightness', prefs.bright, (v) => prefs.bright = v),
                      yesNo('awake', 'Keep the screen on', prefs.awake, (v) => prefs.awake = v),
                    ],
                  ],
                ),
                HarrborGroup(
                  title: 'Videos',
                  children: [
                    yesNo('video_auto', 'Play when opened', prefs.videoAuto,
                        (v) => prefs.videoAuto = v),
                    yesNo('video_muted', 'Start without sound', prefs.videoMuted,
                        (v) => prefs.videoMuted = v),
                    choose(
                      'video_loop',
                      'Play again at the end',
                      VideoLoop.values,
                      (l) => l.label,
                      prefs.videoLoop,
                      (l) => prefs.videoLoop = l,
                      about: 'Short ones are up to 30 seconds.',
                    ),
                    yesNo('video_resume', 'Go on where you stopped', prefs.videoResume,
                        (v) => prefs.videoResume = v),
                    if (phone)
                      yesNo(
                        'video_swipe',
                        'Swipe up and down',
                        prefs.videoSwipe,
                        (v) => prefs.videoSwipe = v,
                        about: 'Brightness on the left side, volume on the right.',
                      ),
                    yesNo(
                      'video_original',
                      'Always play the original file',
                      prefs.videoOriginal,
                      (v) => prefs.videoOriginal = v,
                      about: 'Off: a lighter copy, where your server made one.',
                    ),
                  ],
                ),
                HarrborGroup(
                  title: 'Slideshow',
                  children: [
                    choose(
                      'slide_seconds',
                      'Each picture',
                      const [3, 5, 8, 15, 30, 60],
                      (s) => '$s seconds',
                      prefs.slideSeconds,
                      (s) => prefs.slideSeconds = s,
                    ),
                    choose(
                      'slide_change',
                      'Movement',
                      SlideChange.values,
                      (c) => c.label,
                      prefs.slideChange,
                      (c) => prefs.slideChange = c,
                    ),
                    yesNo('slide_fill', 'Fill the screen', prefs.slideFill,
                        (v) => prefs.slideFill = v, about: 'Cuts off what does not fit.'),
                    yesNo('slide_shuffle', 'Mixed order', prefs.slideShuffle,
                        (v) => prefs.slideShuffle = v),
                    yesNo('slide_repeat', 'Start again at the end', prefs.slideRepeat,
                        (v) => prefs.slideRepeat = v),
                  ],
                ),
                HarrborGroup(
                  title: 'Deleting',
                  children: [
                    yesNo(
                      'ask_delete',
                      'Ask before moving to Trash',
                      prefs.askDelete,
                      (v) => prefs.askDelete = v,
                      about: 'Undo is always there for a moment, and Trash after that.',
                    ),
                  ],
                ),
              ])
                Padding(padding: EdgeInsets.symmetric(horizontal: side), child: group),
            ],
          );
        },
      ),
    );
  }
}
