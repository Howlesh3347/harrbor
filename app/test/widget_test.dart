import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/auth/sign_in_screen.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'Desktop Hub runs boot reveal, opens half dial, opens Settings sheet, and launches modules',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);

    await tester.pumpWidget(HarrborApp(runtime: runtime));
    expect(find.byType(HarrborBootOverlay), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.byType(HarrborBootOverlay), findsNothing);
    expect(find.text('Howlesh.'), findsOneWidget);
    expect(find.byKey(const ValueKey('dock_dial_trigger')), findsOneWidget);

    // Open half-circle dial and open Files sheet.
    await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('half_dial_mod_files')), findsOneWidget);
    expect(find.byKey(const ValueKey('half_dial__settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('half_dial_mod_portfolio')), findsOneWidget);
    expect(find.byKey(const ValueKey('half_dial_mod_system')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('half_dial_mod_files')));
    await tester.pumpAndSettle();
    expect(find.text('/Personal-Harrbor'), findsWidgets);

    // Return from Files module window via OpenModulesBar Home button.
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dock_dial_trigger')), findsOneWidget);

    // Open Settings sheet from dial.
    await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('half_dial__settings')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text("Howlesh's Harrbor", findRichText: true), findsOneWidget);

    // Switch to Apps tab to confirm custom Desktop & Android app manager.
    await tester.tap(find.text('Apps'));
    await tester.pumpAndSettle();
    expect(find.text('DESKTOP & ANDROID APPS'), findsOneWidget);
    expect(find.text('No custom apps added yet.'), findsOneWidget);

    // Switch to System tab to verify App updates, Backups sub-view, and health checks.
    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(find.text('App updates'), findsOneWidget);
    expect(find.byKey(const ValueKey('check_app_updates')), findsOneWidget);
    expect(find.byKey(const ValueKey('open_backups_sheet')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open_backups_sheet')));
    await tester.pumpAndSettle();
    expect(find.text('TARGET & RETENTION'), findsOneWidget);
    final provDropdown = find.byKey(const ValueKey('backup_provider_dropdown'));
    await tester.ensureVisible(provDropdown);
    await tester.tap(provDropdown);
    await tester.pumpAndSettle();
    expect(find.text('Backblaze B2'), findsOneWidget);
    expect(find.text('S3 Compatible (AWS / R2 / MinIO)'), findsOneWidget);
    await tester.tap(find.text('Backblaze B2').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('SNAPSHOTS & RESTORE'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('SNAPSHOTS & RESTORE'), findsOneWidget);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();

    // Open Remote Access (MCP) control sheet from System tab.
    expect(find.byKey(const ValueKey('open_mcp_control_sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open_mcp_control_sheet')));
    await tester.pumpAndSettle();
    expect(find.text('CONNECTION TOKENS'), findsOneWidget);
    expect(find.byKey(const ValueKey('mcp_token_ttl_dropdown')), findsOneWidget);
    expect(find.byKey(const ValueKey('mcp_generate_token_btn')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('AUDIT LOG'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('AUDIT LOG'), findsOneWidget);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();

    // Expand Advanced group to run module health checks.
    final advHeader = find.text('ADVANCED');
    await tester.ensureVisible(advHeader);
    await tester.tap(advHeader);
    await tester.pumpAndSettle();

    final checkBtn = find.byKey(const ValueKey('run_health_checks'));
    await tester.ensureVisible(checkBtn);
    await tester.tap(checkBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('healthy.'), findsOneWidget);

    // Verify row-level search finds "rotation" and handles empty results with Clear.
    await tester.enterText(find.byType(TextField).first, 'rotation');
    await tester.pumpAndSettle();
    expect(find.text('Wallpaper rotation'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'zzzznonexistent');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clear_settings_search')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('clear_settings_search')));
    await tester.pumpAndSettle();

    // Open Customise canvas from Look tab and verify controls.
    await tester.tap(find.text('Look'));
    await tester.pumpAndSettle();
    final customiseBtn = find.byKey(const ValueKey('open_customise_canvas'));
    await tester.ensureVisible(customiseBtn);
    await tester.tap(customiseBtn);
    await tester.pumpAndSettle();
    expect(find.text('Customise'), findsOneWidget);
    expect(find.byKey(const ValueKey('customise_undo')), findsOneWidget);
    expect(find.byKey(const ValueKey('customise_done')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('customise_done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dock_dial_trigger')), findsOneWidget);
  });

  testWidgets('SignInScreen renders Umbrel 6-digit 2FA Authenticate step',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);

    var dismissed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(
          body: SignInScreen(
            runtime: runtime,
            brandMarkId: 'umbrella',
            wallpaperId: 'midnight_anchor',
            initialForceTwoFactor: true,
            onSignedIn: () {},
            onContinueOffline: () => dismissed = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Authenticate'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(ValueKey('otp_box_$i')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('continue_offline_btn')));
    expect(dismissed, isTrue);
  });

  testWidgets('Mobile shows unsupported-platform toast for desktop-only app on dial',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.android);
    addTearDown(runtime.dispose);
    runtime.installedApps.addApp(
      const InstalledAppEntry(
        id: 'app_desktop_only',
        name: 'Desktop Utility',
        windowsTarget: 'utility.exe',
        iconKey: 'terminal',
      ),
    );

    await tester.pumpWidget(
      HarrborApp(runtime: runtime, showBootOverlay: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('half_dial_app:app_desktop_only')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Desktop Utility'), findsOneWidget);
    expect(find.textContaining('desktop-only'), findsOneWidget);
  });

  testWidgets('Device-specific Hub layout overrides stay independent',
      (tester) async {
    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);

    runtime.settings.setShared<String>(
      HarrborSettingKeys.hubLauncherLayout,
      HubLauncherLayout.dial.name,
    );
    runtime.settings.setDeviceOverride<String>(
      HarrborSettingKeys.hubLauncherLayout,
      DeviceKind.desktop,
      HubLauncherLayout.grid.name,
    );

    expect(
      runtime.settings.resolve<String>(
        HarrborSettingKeys.hubLauncherLayout,
        device: DeviceKind.desktop,
        fallback: 'dial',
      ),
      'grid',
    );
    expect(
      runtime.settings.resolve<String>(
        HarrborSettingKeys.hubLauncherLayout,
        device: DeviceKind.android,
        fallback: 'dial',
      ),
      'dial',
    );
  });
}
