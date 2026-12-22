import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/features/look/look_editor.dart';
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

Future<void> _openHomePage(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('half_dial__settings')));
  await tester.pumpAndSettle();
  final row = find.byKey(const ValueKey('open_home'));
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

    testWidgets('the Home screen page previews live and shows controls of what you hold',
        (tester) async {
      for (final (size, device) in const [
        (Size(390, 844), DeviceKind.android),
        (Size(1440, 900), DeviceKind.desktop),
      ]) {
        final runtime = await _hub(tester, size: size, device: device);
        await _openHomePage(tester);
        final preview = find.byKey(const ValueKey('home_preview'));
        Finder inPreview(Finder f) => find.descendant(of: preview, matching: f);
        final dock = inPreview(find.byKey(const ValueKey('dock_dial_trigger')));

        await tester.longPress(dock);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('look_panel_dock')), findsOneWidget);
        final before = tester.getRect(dock);
        final slider = find.descendant(
          of: find.byKey(const ValueKey('slider_hub.dock_scale')),
          matching: find.byType(Slider),
        );
        await _dragKnob(tester, slider, const Offset(400, 0));
        expect(tester.getRect(dock).width, greaterThan(before.width));
        expect(
          tester.getRect(preview).bottom,
          lessThan(tester.getRect(slider).top),
          reason: 'the preview stays in view above the sliders',
        );
        await tester.tap(find.byKey(const ValueKey('reset_element')));
        await tester.pumpAndSettle();
        expect(tester.getRect(dock), before);

        for (final part in ['logo', 'greeting', 'dial', 'wallpaper']) {
          final chip = find.byKey(ValueKey('part_$part'));
          await tester.ensureVisible(chip);
          await tester.tap(chip);
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey('look_panel_$part')), findsOneWidget);
        }
        // Dock parts disappear with the Menu style; the page must follow.
        await tester.ensureVisible(find.byKey(const ValueKey('part_dial')));
        await tester.tap(find.byKey(const ValueKey('part_dial')));
        await tester.pumpAndSettle();
        LookEditor(settings: runtime.settings, device: device)
            .write(HarrborSettingKeys.hubLauncherLayout, 'grid');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('look_panel_greeting')), findsOneWidget);
        expect(tester.takeException(), isNull);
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

  group('phone Settings', () {
    testWidgets('no text is squeezed into a narrow column on any page',
        (tester) async {
      for (final size in const [Size(320, 640), Size(360, 800)]) {
        await _hub(tester, size: size);
        await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('half_dial__settings')));
        await tester.pumpAndSettle();
        for (final page in ['wallpaper', 'themes', 'home', 'apps', 'account', 'updates', 'advanced']) {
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
    expect(items().map((i) => i.id), ['mod_system', 'mod_files', '_settings']);
    editor.moveItem([for (final i in items()) i.id], '_settings', -1);
    expect(items().map((i) => i.id), ['mod_system', '_settings', 'mod_files']);
    editor.setItemStyle('mod_files', const ItemStyle(icon: 'star', color: '2F6FDE'));
    expect(items().last.icon, iconForAppKey('star'));
    expect(items().last.color, const Color(0xFF2F6FDE));
    editor.setHidden('mod_files', true);
    editor.setHidden('_settings', true);
    expect(items().map((i) => i.id), ['mod_system', '_settings'],
        reason: 'Settings can never be hidden');
  });
}
