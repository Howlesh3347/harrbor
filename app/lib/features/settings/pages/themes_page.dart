import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../../look/look_controls.dart';
import '../../look/look_editor.dart';
import '../settings_page.dart';

/// Themes, day and night, and how see-through everything is.
class ThemesPage extends StatelessWidget {
  const ThemesPage({super.key, required this.runtime, this.beside = false});

  final HarrborRuntime runtime;
  final bool beside;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: runtime.settings,
      builder: (context, _) {
        final editor = LookEditor(
          settings: runtime.settings,
          device: runtime.defaultDeviceKind,
        );
        final look = editor.look;
        final blurred = look.blurWindows;
        return SettingsPageBody(
          title: SettingsPage.themes.title,
          beside: beside,
          children: [
            ThemeGallery(runtime: runtime),
            _DayAndNight(runtime: runtime),
            SettingsGroup(
              title: 'Windows',
              children: [
                HarrborSettingsRow(
                  icon: Icons.blur_on_outlined,
                  title: 'Window background',
                  subtitle: blurred
                      ? 'Your wallpaper, softly blurred, shows through windows.'
                      : 'Plain dark windows. The lightest on battery.',
                  trailing: HarrborSegmented<bool>(
                    options: const [
                      HarrborOption(value: false, label: 'Dark'),
                      HarrborOption(value: true, label: 'Soft blur'),
                    ],
                    value: blurred,
                    onChanged: look.isLite
                        ? null
                        : (on) => runtime.settings.batch(() {
                              editor.write(
                                HarrborSettingKeys.hubGlassStyle,
                                on ? 'frosted' : 'solid',
                              );
                              // A blur nobody can see would look broken.
                              if (on && look(LookSliders.windowTransparency) > 0.85) {
                                editor.write(LookSliders.windowTransparency.key, 0.72);
                              }
                              if (on && look(LookSliders.windowBlur) == 0) {
                                editor.write(LookSliders.windowBlur.key, 20.0);
                              }
                            }),
                  ),
                ),
                SettingsBlock(
                  child: LookSliderList(
                    editor: editor,
                    sliders: [
                      LookSliders.windowTransparency,
                      if (blurred) LookSliders.windowBlur,
                    ],
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: 'Dock button',
              children: [
                SettingsBlock(
                  child: LookSliderList(
                    editor: editor,
                    sliders: [
                      LookSliders.dockTransparency,
                      if (!look.isLite) LookSliders.dockBlur,
                    ],
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: 'Dial',
              children: [
                SettingsBlock(
                  child: LookSliderList(
                    editor: editor,
                    sliders: const [LookSliders.dialTransparency],
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: 'Menus and panels',
              children: [
                SettingsBlock(
                  child: LookSliderList(
                    editor: editor,
                    sliders: const [LookSliders.menuTransparency],
                  ),
                ),
              ],
            ),
            SettingsGroup(
              children: [
                HarrborSettingsRow(
                  icon: Icons.bolt_outlined,
                  title: 'Lighter effects',
                  subtitle: 'Turns blur off for smoother scrolling and longer battery.',
                  trailing: HarrborSelect<LiteEffects>(
                    semanticLabel: 'Lighter effects',
                    value: look.liteEffects,
                    options: [
                      for (final l in LiteEffects.values)
                        HarrborOption(value: l, label: l.label),
                    ],
                    onChanged: (v) =>
                        editor.change(HarrborSettingKeys.lookLiteEffects, v.name),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Theme cards: ready-made ones and yours.
class ThemeGallery extends StatelessWidget {
  const ThemeGallery({
    super.key,
    required this.runtime,
    this.compact = false,
    this.onBeforeApply,
  });

  final HarrborRuntime runtime;

  /// Only the cards, for the live editor's narrow side.
  final bool compact;

  /// Lets the editor record Undo.
  final VoidCallback? onBeforeApply;

  LookThemes get _themes => LookThemes(runtime.settings);

  Future<String?> _askName(BuildContext context, String title, String value) async {
    final name = TextEditingController(text: value);
    final ok = await showHarrborDialog<bool>(
      context: context,
      title: title,
      content: HarrborField(
        controller: name,
        label: 'Name',
        hint: 'Night',
        autofocus: true,
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Save',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
    );
    final text = name.text.trim();
    // The dialog is still closing and uses the field for a moment longer.
    Future<void>.delayed(const Duration(seconds: 1), name.dispose);
    return ok == true && text.isNotEmpty ? text : null;
  }

  Future<void> _save(BuildContext context) async {
    final name = await _askName(context, 'Save this look', '');
    if (name != null) _themes.saveCurrent(name, runtime.defaultDeviceKind);
  }

  void _more(BuildContext context, LookTheme theme, Offset at) {
    showHarrborMenu(
      context,
      position: at,
      items: [
        HarrborMenuItem(
          label: 'Update to the current look',
          icon: Icons.sync_rounded,
          onSelected: () => _themes.updateFromCurrent(
            theme.id,
            runtime.defaultDeviceKind,
          ),
        ),
        HarrborMenuItem(
          label: 'Rename',
          icon: Icons.edit_outlined,
          onSelected: () async {
            final name = await _askName(context, 'Rename theme', theme.name);
            if (name != null) _themes.rename(theme.id, name);
          },
        ),
        HarrborMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          destructive: true,
          onSelected: () {
            final before = runtime.settings.exportSnapshot();
            _themes.delete(theme.id);
            runtime.notifications.show(
              title: '${theme.name} deleted',
              message: 'Your wallpapers and icons are untouched.',
              icon: Icons.palette_outlined,
              actionLabel: 'Undo',
              onAction: () => runtime.settings.importSnapshot(before),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = [..._themes.saved, ...LookTheme.readyMade];
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= 640 ? 4 : 2;
        const gap = 12.0;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact)
                HarrborSectionHeader(
                  title: 'Themes',
                  trailing: HarrborButton(
                    key: const ValueKey('save_theme'),
                    label: 'Save this look',
                    icon: Icons.add_rounded,
                    compact: true,
                    onPressed: () => _save(context),
                  ),
                ),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final theme in all)
                    SizedBox(
                      width: width,
                      child: _ThemeCard(
                        runtime: runtime,
                        theme: theme,
                        onApply: () {
                          onBeforeApply?.call();
                          _themes.apply(theme);
                        },
                        onMore: theme.isReadyMade || compact
                            ? null
                            : (at) => _more(context, theme, at),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.runtime,
    required this.theme,
    required this.onApply,
    required this.onMore,
  });

  final HarrborRuntime runtime;
  final LookTheme theme;
  final VoidCallback onApply;
  final ValueChanged<Offset>? onMore;

  double _value(LookSlider s) {
    final v = theme.values[s.key];
    return v is num ? v.toDouble().clamp(s.min, s.max) : s.fallback;
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final wallpapers = runtime.wallpapers;
    return HarrborCard(
      key: ValueKey('theme_${theme.id}'),
      padding: EdgeInsets.zero,
      onTap: onApply,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 10,
            // A tiny home screen: your wallpaper with this theme's window,
            // dock button and dimming.
            child: HarrborWallpaperBackdrop(
              wallpaperId: '',
              photoFile: wallpapers.activePhotoFile,
              dim: _value(LookSliders.wallpaperDim),
              softVignette: false,
              child: Stack(
                children: [
                  Positioned(
                    left: 14,
                    right: 14,
                    top: 14,
                    bottom: 30,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: t.windowFill.withAlpha(
                          (_value(LookSliders.windowTransparency) * 255).round(),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: t.windowBorder),
                      ),
                    ),
                  ),
                  Align(
                    alignment: const Alignment(0, 0.9),
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: t.dockButton.withAlpha(
                          (_value(LookSliders.dockTransparency) * 255).round(),
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(color: t.borderStrong),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: theme.description,
                    child: Text(
                      theme.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.textTitle, fontSize: 13),
                    ),
                  ),
                ),
                if (onMore != null)
                  GestureDetector(
                    onTapUp: (d) => onMore!(d.globalPosition),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        Icons.more_horiz_rounded,
                        size: 18,
                        color: t.textLabel,
                        semanticLabel: 'More for ${theme.name}',
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 34),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayAndNight extends StatelessWidget {
  const _DayAndNight({required this.runtime});

  final HarrborRuntime runtime;

  @override
  Widget build(BuildContext context) {
    final themes = LookThemes(runtime.settings);
    final schedule = themes.schedule;
    void save(LookSchedule next) {
      themes.schedule = next;
      runtime.themeClock.check();
    }

    final options = [
      const HarrborOption(value: '', label: 'Not set'),
      for (final t in [...themes.saved, ...LookTheme.readyMade])
        HarrborOption(value: t.id, label: t.name),
    ];
    String known(String id) => options.any((o) => o.value == id) ? id : '';
    String clock(int m) =>
        '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

    Widget row({
      required String title,
      required IconData icon,
      required String theme,
      required int at,
      required ValueChanged<String> onTheme,
      required ValueChanged<int> onTime,
    }) =>
        HarrborSettingsRow(
          icon: icon,
          highlighted: schedule.isOn,
          title: title,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              HarrborSelect<String>(
                semanticLabel: '$title theme',
                value: known(theme),
                options: options,
                onChanged: onTheme,
              ),
              HarrborSelect<int>(
                semanticLabel: '$title starts at',
                value: at,
                options: [
                  for (var m = 0; m < 24 * 60; m += 60)
                    HarrborOption(value: m, label: clock(m)),
                  if (at % 60 != 0) HarrborOption(value: at, label: clock(at)),
                ],
                onChanged: onTime,
              ),
            ],
          ),
        );

    return SettingsGroup(
      title: 'Day and night',
      children: [
        row(
          title: 'Day',
          icon: Icons.light_mode_outlined,
          theme: schedule.dayTheme,
          at: schedule.dayAt,
          onTheme: (v) => save(schedule.copyWith(dayTheme: v)),
          onTime: (v) => save(schedule.copyWith(dayAt: v)),
        ),
        row(
          title: 'Night',
          icon: Icons.dark_mode_outlined,
          theme: schedule.nightTheme,
          at: schedule.nightAt,
          onTheme: (v) => save(schedule.copyWith(nightTheme: v)),
          onTime: (v) => save(schedule.copyWith(nightAt: v)),
        ),
        if (!schedule.isOn)
          const HarrborSettingsRow(
            title: 'Off',
            subtitle: 'Choose a theme for both day and night to switch by itself.',
          ),
      ],
    );
  }
}
