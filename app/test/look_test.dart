import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/features/look/look_editor.dart';
import 'package:harrbor_app/features/settings/pages/apps_page.dart';
import 'package:harrbor_app/features/settings/pages/wallpaper_page.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

Future<HarrborRuntime> _hub(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  DeviceKind device = DeviceKind.android,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final runtime = bootstrapHarrbor(deviceKind: device);
  addTearDown(runtime.dispose);
  await tester.pumpWidget(HarrborApp(runtime: runtime, showBootOverlay: false));
  await tester.pumpAndSettle();
  return runtime;
}

/// Drags the knob of [slider], as a finger has to.
Future<void> _dragKnob(WidgetTester tester, Finder slider, Offset by) async {
  final box = tester.getRect(slider);
  final w = tester.widget<Slider>(slider);
  final share = (w.value - w.min) / (w.max - w.min);
  final knob = Offset(box.left + 8 + (box.width - 16) * share, box.center.dy);
  await tester.dragFrom(knob, by);
  await tester.pumpAndSettle();
}

Future<void> _openEditor(WidgetTester tester) => _openSettingsRow(tester, 'home');

Future<void> _openSettingsRow(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('half_dial__settings')));
  await tester.pumpAndSettle();
  final row = find.byKey(ValueKey('open_$name'));
  await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

void main() {
  group('back button', () {
    testWidgets('closes submenu, window and dial before leaving the app',
        (tester) async {
      var left = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.pop') left++;
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await _hub(tester);
      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
      await tester.pumpAndSettle();
      await back();
      expect(find.byKey(const ValueKey('half_dial__settings')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('half_dial__settings')));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('open_themes'));
      await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('page_back')), findsOneWidget);

      await back();
      expect(find.byKey(const ValueKey('page_back')), findsNothing);
      expect(find.byKey(const ValueKey('settings_search')), findsOneWidget);
      await back();
      expect(find.byKey(const ValueKey('settings_search')), findsNothing);
      expect(left, 0, reason: 'only windows were closed so far');
      await back();
      expect(left, 1);
    });
  });

  group('live editor', () {
    testWidgets('holding the dock button opens its panel, and sliders apply at once',
        (tester) async {
      final runtime = await _hub(tester);
      await tester.longPress(find.byKey(const ValueKey('dock_dial_trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('look_panel_dock')), findsOneWidget);

      final before = tester.getSize(find.byKey(const ValueKey('dock_dial_trigger')));
      final slider = find.descendant(
        of: find.byKey(const ValueKey('slider_hub.dock_scale')),
        matching: find.byType(Slider),
      );
      await _dragKnob(tester, slider, const Offset(400, 0));
      expect(
        tester.getSize(find.byKey(const ValueKey('dock_dial_trigger'))).width,
        greaterThan(before.width),
      );
      expect(HomeLook.of(runtime.settings, DeviceKind.android)(LookSliders.dockSize), 1.5);
      // Only this device changes.
      expect(HomeLook.of(runtime.settings, DeviceKind.desktop)(LookSliders.dockSize), 1);

      await tester.tap(find.byTooltip('Reset'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('dock_dial_trigger'))), before);
    });

    testWidgets('touching a slider while scrolling past changes nothing',
        (tester) async {
      final runtime = await _hub(tester);
      await tester.longPress(find.byKey(const ValueKey('dock_dial_trigger')));
      await tester.pumpAndSettle();
      final slider = find.descendant(
        of: find.byKey(const ValueKey('slider_hub.dock_x')),
        matching: find.byType(Slider),
      );
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      final box = tester.getRect(slider);
      final touch = Offset(box.left + box.width * 0.8, box.center.dy);
      // A finger that rests a moment, then scrolls, and a plain tap.
      final finger = await tester.startGesture(touch);
      await tester.pump(const Duration(milliseconds: 300));
      await finger.moveBy(const Offset(0, -40));
      await finger.up();
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getRect(slider).centerRight - const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(HomeLook.of(runtime.settings, DeviceKind.android)(LookSliders.dockSide), 0);
    });

    testWidgets('right-click on desktop opens the same panel as holding on the phone',
        (tester) async {
      for (final (size, device) in const [
        (Size(390, 844), DeviceKind.android),
        (Size(1440, 900), DeviceKind.desktop),
      ]) {
        final runtime = await _hub(tester, size: size, device: device);
        Future<void> ask(Finder part, String panel) async {
          if (device == DeviceKind.desktop) {
            await tester.tap(
              part,
              buttons: kSecondaryMouseButton,
              kind: PointerDeviceKind.mouse,
            );
          } else {
            await tester.longPress(part);
          }
          await tester.pumpAndSettle();
          expect(
            find.byKey(ValueKey('look_panel_$panel')),
            findsOneWidget,
            reason: '$panel on ${device.name}',
          );
          expect(find.byType(Slider).evaluate().isNotEmpty || panel == 'icons', isTrue);
          await tester.tap(find.byTooltip('Close panel'));
          await tester.pumpAndSettle();
        }

        final dock = find.byKey(const ValueKey('dock_dial_trigger'));
        await ask(find.byType(HarrborBrandMark), 'logo');
        await ask(find.byType(HarrborUnderlineMorphText), 'greeting');
        await ask(dock, 'dock');
        await tester.tap(dock);
        await tester.pumpAndSettle();
        await ask(dock, 'dial');
        if (find.byKey(const ValueKey('half_dial__settings')).evaluate().isEmpty) {
          await tester.tap(dock);
          await tester.pumpAndSettle();
        }
        await ask(find.byKey(const ValueKey('half_dial__settings')), 'icons');

        // Empty space opens the wallpaper menu.
        LookEditor(settings: runtime.settings, device: device)
            .write(HarrborSettingKeys.hubLauncherLayout, 'grid');
        await tester.pumpAndSettle();
        final empty = Offset(12, size.height * 0.85);
        if (device == DeviceKind.desktop) {
          await tester.tapAt(empty, buttons: kSecondaryMouseButton);
        } else {
          await tester.longPressAt(empty);
        }
        await tester.pumpAndSettle();
        expect(find.text('Edit home screen'), findsOneWidget);
        await tester.tap(find.text('Adjust wallpaper'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('look_panel_wallpaper')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('an app goes to the ring chosen for it', (tester) async {
      final runtime = await _hub(tester);
      final dock = find.byKey(const ValueKey('dock_dial_trigger'));
      final photos = find.byKey(const ValueKey('half_dial_mod_photos'));
      await tester.tap(dock);
      await tester.pumpAndSettle();
      double away() => (tester.getCenter(photos) - tester.getCenter(dock)).distance;
      HomeLook look(DeviceKind device) => HomeLook.of(runtime.settings, device);
      await tester.longPress(photos);
      await tester.pumpAndSettle();
      Future<void> choose(String name) async {
        final it = find.descendant(
          of: find.byKey(const ValueKey('app_ring')),
          matching: find.text(name),
        );
        await tester.ensureVisible(it);
        await tester.pumpAndSettle();
        await tester.tap(it);
        await tester.pumpAndSettle();
      }

      final before = away();
      await choose('1st');
      final first = away();
      expect(first, lessThan(before));
      await choose('3rd');
      expect(away(), greaterThan(before));
      expect(look(DeviceKind.android).itemRings, {'mod_photos': 3});
      expect(look(DeviceKind.desktop).itemRings, isEmpty, reason: 'each device has its own');
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.byTooltip('Reset'));
      await tester.tap(find.byTooltip('Reset'));
      await tester.pumpAndSettle();
      expect(look(DeviceKind.android).itemRings, isEmpty);
      expect(away(), closeTo(before, 1));
    });

    testWidgets('the editor brings hidden parts back and arranges apps',
        (tester) async {
      final runtime = await _hub(tester);
      final editor = LookEditor(settings: runtime.settings, device: DeviceKind.android)
        ..write(HarrborSettingKeys.hubShowLogo, false)
        ..write(HarrborSettingKeys.hubGreetingMode, 'hidden');
      await tester.pumpAndSettle();
      await _openEditor(tester);
      // A hidden part cannot be held, so it comes back from here.
      for (final part in ['logo', 'greeting']) {
        await tester.tap(find.byKey(ValueKey('show_$part')));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('show_$part')), findsNothing);
      }
      expect(editor.look.showLogo, isTrue);
      expect(editor.look.greetingMode, HubGreetingMode.timeOfDay);

      final style = find.byKey(const ValueKey('style_grid'));
      await tester.ensureVisible(style);
      await tester.tap(style);
      await tester.pumpAndSettle();
      expect(editor.look.layout, HubLauncherLayout.grid);
      final toggle = find.descendant(
        of: find.byKey(const ValueKey('arrange_mod_files')),
        matching: find.byType(Switch),
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(editor.look.hiddenItems, contains('mod_files'));
      expect(toggle, findsOneWidget, reason: 'still listed, to bring it back');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Settings has no slider that a home screen panel also has',
        (tester) async {
      final onHome = {
        for (final e in HomeElement.values)
          for (final s in e.sliders) 'slider_${s.key}',
      };
      for (final page in ['wallpaper', 'themes']) {
        await _hub(tester, size: const Size(1440, 2400), device: DeviceKind.desktop);
        await _openSettingsRow(tester, page);
        for (final e in find.byType(HarrborSlider).evaluate()) {
          final key = (e.widget.key! as ValueKey<String>).value;
          expect(onHome, isNot(contains(key)), reason: 'on the $page page');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('right-clicking the logo changes it everywhere', (tester) async {
      final runtime = await _hub(
        tester,
        size: const Size(1440, 900),
        device: DeviceKind.desktop,
      );
      await tester.tap(find.byType(HarrborBrandMark), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('logo_anchor')));
      await tester.pumpAndSettle();
      for (final device in DeviceKind.values) {
        expect(HomeLook.of(runtime.settings, device).logoId, 'anchor');
      }
    });

    testWidgets('every slider at its lowest and highest keeps the screen intact',
        (tester) async {
      for (final size in const [Size(320, 568), Size(390, 844), Size(1440, 900)]) {
        final phone = size.width < 600;
        final device = phone ? DeviceKind.android : DeviceKind.desktop;
        final runtime = await _hub(tester, size: size, device: device);
        for (var i = 0; i < 12; i++) {
          runtime.installedApps.addApp(InstalledAppEntry(
            id: 'a$i',
            name: 'App number $i',
            androidPackage: 'x.y.z$i',
            windowsTarget: 'x$i.exe',
          ));
        }
        final editor = LookEditor(settings: runtime.settings, device: device);
        for (final layout in HubLauncherLayout.values) {
          editor.write(HarrborSettingKeys.hubLauncherLayout, layout.name);
          for (final highest in [false, true]) {
            for (final element in HomeElement.values) {
              for (final s in element.sliders) {
                editor.write(s.key, highest ? s.max : s.min);
              }
            }
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$size $layout $highest');
            if (layout == HubLauncherLayout.dial) {
              final screen = Offset.zero & size;
              final dock = tester.getRect(find.byKey(const ValueKey('dock_dial_trigger')));
              expect(screen.contains(dock.center), isTrue);
              await tester.tapAt(dock.center);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              await tester.tapAt(dock.center);
              await tester.pumpAndSettle();
            }
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('Install APK opens the file picker, not a box to type a path in',
      (tester) async {
    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.android);
    addTearDown(runtime.dispose);
    var asked = 0;
    String? answer;
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: Scaffold(
        body: AppsPage(
          runtime: runtime,
          onLaunchApp: (_) {},
          pickFile: () async {
            asked++;
            return answer;
          },
        ),
      ),
    ));
    final shown = <String>[];
    runtime.notifications.addListener(
      () => shown.addAll(runtime.notifications.toasts.map((n) => n.title)),
    );
    final button = find.byKey(const ValueKey('install_apk'));
    await tester.tap(button);
    await tester.pump();
    expect(asked, 1);
    expect(find.byType(HarrborField), findsNothing);
    expect(shown, isEmpty, reason: 'cancelling says nothing');

    answer = '/cache/holiday.jpg';
    await tester.tap(button);
    await tester.pump();
    expect(shown, contains('That is not an app file'));
    await tester.pump(const Duration(seconds: 10));
  });

  group('phone Settings', () {
    testWidgets('no text is squeezed into a narrow column on any page',
        (tester) async {
      for (final size in const [Size(320, 640), Size(360, 800)]) {
        await _hub(tester, size: size);
        await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('half_dial__settings')));
        await tester.pumpAndSettle();
        for (final page in ['wallpaper', 'themes', 'apps', 'account', 'updates', 'advanced']) {
          final row = find.byKey(ValueKey('open_$page'));
          for (var i = 0; i < 20 && row.evaluate().isEmpty; i++) {
            await tester.drag(find.byType(Scrollable).last, const Offset(0, -200));
            await tester.pumpAndSettle();
          }
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
          for (final e in find.byType(HarrborTextAndControl).evaluate()) {
            for (final text in find
                .descendant(of: find.byWidget(e.widget), matching: find.byType(Text))
                .evaluate()) {
              final box = text.renderObject! as RenderBox;
              final label = (text.widget as Text).data ?? '';
              expect(
                box.size.height < 80 || box.size.width > 120,
                isTrue,
                reason: '"$label" is ${box.size} on $page at $size',
              );
            }
          }
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('wallpapers', () {
    test('dragging moves the picture with the finger and stops at its edges', () {
      const screen = Size(150, 325);
      // A 16:10 picture on a phone is 520 wide: 370 to spare.
      var f = FrameCanvas.dragged(const WallpaperFrame(), const Offset(-37, 50),
          screen: screen, aspect: 1.6);
      expect(f.x, closeTo(60, 0.1));
      expect(f.y, 50, reason: 'nothing to spare up and down');
      f = FrameCanvas.dragged(f, const Offset(-9999, 0), screen: screen, aspect: 1.6);
      expect(f.x, 100);
      f = FrameCanvas.dragged(const WallpaperFrame(zoom: 2), const Offset(0, -65),
          screen: screen, aspect: 1.6);
      expect(f.y, closeTo(70, 0.1));
    });
  });

  test('home items follow the chosen order, style and hidden list', () {
    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);
    final editor = LookEditor(settings: runtime.settings, device: DeviceKind.desktop);
    List<HubItem> items() => hubItems(
          modules: runtime.registry.modules,
          apps: const [],
          look: editor.look,
        );
    expect(items().map((i) => i.id), ['mod_system', 'mod_files', 'mod_photos', '_settings', '_store']);
    editor.moveItem([for (final i in items()) i.id], '_settings', 'mod_photos');
    expect(items().map((i) => i.id), ['mod_system', 'mod_files', '_settings', 'mod_photos', '_store']);
    editor.setItemStyle('mod_files', const ItemStyle(icon: 'star', color: '2F6FDE'));
    final files = items().firstWhere((i) => i.id == 'mod_files');
    expect(files.icon, iconForAppKey('star'));
    expect(files.color, const Color(0xFF2F6FDE));
    editor.setHidden('mod_files', true);
    editor.setHidden('_settings', true);
    expect(items().map((i) => i.id), ['mod_system', '_settings', 'mod_photos', '_store'],
        reason: 'Settings can never be hidden');
  });
}
