import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/features/look/look_editor.dart';
import 'package:harrbor_app/features/settings/pages/wallpaper_page.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_app/services/wallpaper_manager.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// 1x1 PNG.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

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
      await tester.drag(slider, const Offset(400, 0));
      await tester.pumpAndSettle();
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
    test('one steady picture while a slow first sync runs', () async {
      final dir = await Directory.systemTemp.createTemp('hb-wall');
      addTearDown(() => dir.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final served = <String>[];
      server.listen((request) async {
        final path = request.uri.path;
        if (path == '/api/v1/look/wallpapers') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({
            'wallpapers': [
              for (var i = 0; i < 6; i++)
                {
                  'id': 'yours/$i.png',
                  'group': 'yours',
                  'name': 'Picture $i',
                  'url': '/img/$i.png',
                  'accent_hex': '#007780',
                },
              {'id': 'umbrel/1.jpg', 'group': 'umbrel', 'name': 'U', 'url': '/img/u.png'},
            ],
          }));
        } else {
          served.add(path);
          await Future<void>.delayed(const Duration(milliseconds: 25));
          request.response.add(_pixel);
        }
        await request.response.close();
      });

      final settings = SettingsStore();
      final connection = HarrborConnectionController();
      // Turn 4 of a 30 minute rotation: picture 4 of 6.
      final now = DateTime.fromMillisecondsSinceEpoch(30 * 60000 * 604, isUtc: true);
      final manager = WallpaperManager(
        settings: settings,
        connection: connection,
        deviceKind: DeviceKind.android,
        cacheDir: dir.path,
        clock: () => now,
      );
      final seen = <String>[];
      manager.addListener(() {
        final id = manager.activeItem?.id;
        if (id != null && (seen.isEmpty || seen.last != id)) seen.add(id);
      });
      await manager.initFromCache();
      connection.updateConfig(
        HarrborServerConfig(
          baseUrl: 'http://${server.address.host}:${server.port}',
          apiToken: 't',
        ),
        health: const HarrborApiHealth(
          ok: true,
          version: '0.9.0',
          kvmRequired: false,
          immichRequired: false,
          dbOk: true,
        ),
      );
      for (var i = 0; i < 200 && (manager.isSyncing || served.length < 6); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(served.length, 6, reason: 'only the chosen collection is downloaded');
      expect(served.first, '/img/4.png', reason: 'the wanted picture comes first');
      expect(seen, ['yours/4.png'], reason: 'the picture never swaps during a sync');

      // Next holds until the next turn; choosing one stops rotation.
      manager.nextWallpaper();
      expect(manager.activeItem!.id, 'yours/5.png');
      manager.selectWallpaper('yours/2.png');
      expect(manager.activeItem!.id, 'yours/2.png');
      expect(manager.rotationMinutes, 0);

      // A restart shows the same picture before any network.
      manager.dispose();
      final again = WallpaperManager(
        settings: settings,
        connection: HarrborConnectionController(),
        deviceKind: DeviceKind.android,
        cacheDir: dir.path,
      );
      addTearDown(again.dispose);
      await again.initFromCache();
      expect(again.activeItem!.id, 'yours/2.png');
      expect(again.activePhotoFile!.existsSync(), isTrue);
    });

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
