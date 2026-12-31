import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';

void main() {
  test('a whole number saved by the server still counts as a slider value', () {
    final s = SettingsStore()..setShared<Object>(LookSliders.dockSize.key, 1);
    s.setShared<Object>(LookSliders.windowBlur.key, 25);
    final look = HomeLook.of(s, DeviceKind.desktop);
    expect(look(LookSliders.dockSize), 1.0);
    expect(look(LookSliders.windowBlur), 25.0);
  });

  test('values outside a slider are pulled back in', () {
    final s = SettingsStore()..setShared<double>(LookSliders.logoSize.key, 99);
    expect(HomeLook.of(s, DeviceKind.android)(LookSliders.logoSize), 2);
  });

  test('batch tells listeners once', () {
    final s = SettingsStore();
    var calls = 0;
    s
      ..addListener(() => calls++)
      ..batch(() {
        s.setShared<int>('a', 1);
        s.setShared<int>('b', 2);
      });
    expect(calls, 1);
    s.batch(() {});
    expect(calls, 1);
  });

  test('a saved theme brings back the exact look; a ready-made one keeps the wallpaper', () {
    final s = SettingsStore();
    final themes = LookThemes(s);
    s
      ..setShared<String>(HarrborSettingKeys.wallpaperCurrent, 'yours/cat.jpg')
      ..setShared<double>('look.window_opacity', 0.6)
      ..setDeviceOverride<double>(LookSliders.dockSize.key, DeviceKind.desktop, 1.4);
    final mine = themes.saveCurrent('Mine', DeviceKind.desktop);

    themes.apply(LookTheme.readyMade.last);
    var look = HomeLook.of(s, DeviceKind.desktop);
    expect(look(LookSliders.wallpaperDim), 0.35);
    expect(look(LookSliders.windowTransparency), 1.0);
    expect(s.resolve<String>(HarrborSettingKeys.wallpaperCurrent,
        device: DeviceKind.desktop, fallback: ''), 'yours/cat.jpg');
    expect(look(LookSliders.dockSize), 1.4, reason: 'themes never move or resize things');

    themes.apply(themes.byId(mine.id)!);
    look = HomeLook.of(s, DeviceKind.desktop);
    expect(look(LookSliders.wallpaperDim), 0);
    expect(look(LookSliders.windowTransparency), 0.6);
  });

  test('day and night switch once at their time and leave changes alone in between', () {
    final s = SettingsStore();
    final themes = LookThemes(s)
      ..schedule = const LookSchedule(
        dayTheme: 'preset-clear',
        nightTheme: 'preset-midnight',
      );
    DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 22, h, m);
    expect(themes.applyScheduled(at(8), DeviceKind.desktop)?.id, 'preset-clear');
    s.setShared<double>('look.window_opacity', 0.8);
    expect(themes.applyScheduled(at(12), DeviceKind.desktop), isNull);
    expect(HomeLook.of(s, DeviceKind.desktop)(LookSliders.windowTransparency), 0.8);
    expect(themes.applyScheduled(at(18, 59), DeviceKind.desktop), isNull);
    expect(themes.applyScheduled(at(19), DeviceKind.desktop)?.id, 'preset-midnight');
    expect(themes.applyScheduled(at(3), DeviceKind.desktop), isNull);
    expect(themes.applyScheduled(at(7), DeviceKind.desktop)?.id, 'preset-clear');
  });

  test('deleting a theme also takes it off the schedule', () {
    final s = SettingsStore();
    final themes = LookThemes(s);
    final t = themes.saveCurrent('Evening', DeviceKind.desktop);
    themes.schedule = LookSchedule(dayTheme: 'preset-clear', nightTheme: t.id);
    themes.delete(t.id);
    expect(themes.saved, isEmpty);
    expect(themes.schedule.isOn, isFalse);
  });

  test('unreadable saved data never breaks the home screen', () {
    final s = SettingsStore();
    for (final key in [
      HarrborSettingKeys.hubItemStyles,
      HarrborSettingKeys.hubItemOrder,
      HarrborSettingKeys.hubItemRings,
      HarrborSettingKeys.hubHiddenItems,
      HarrborSettingKeys.lookThemes,
      HarrborSettingKeys.lookSchedule,
    ]) {
      s.setShared<String>(key, '{broken');
    }
    final look = HomeLook.of(s, DeviceKind.desktop);
    expect(look.itemStyles, isEmpty);
    expect(look.itemOrder, isEmpty);
    expect(look.itemRings, isEmpty);
    s.setShared<String>(HarrborSettingKeys.hubItemRings, '{"a":2,"b":0,"c":"3"}');
    expect(look.itemRings, {'a': 2});
    expect(look.hiddenItems, isEmpty);
    expect(LookThemes(s).saved, isEmpty);
    expect(LookThemes(s).schedule.isOn, isFalse);
  });

  testWidgets('poller never overlaps, slows down on failure and stops', (tester) async {
    var running = 0;
    var most = 0;
    var runs = 0;
    var fail = false;
    final poller = HarrborPoller(
      every: const Duration(seconds: 3),
      run: () async {
        runs++;
        running++;
        if (running > most) most = running;
        await Future<void>.delayed(const Duration(seconds: 1));
        running--;
        if (fail) throw Exception('offline');
      },
    )..start();
    poller.now();
    await tester.pump(const Duration(seconds: 1));
    expect((runs, most), (1, 1));
    await tester.pump(const Duration(seconds: 3));
    expect(runs, 2);
    fail = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    final soon = runs;
    await tester.pump(const Duration(seconds: 3));
    expect(runs, soon, reason: 'waits longer after a failure');
    poller.dispose();
    await tester.pump(const Duration(minutes: 5));
    expect(runs, soon);
  });
}
