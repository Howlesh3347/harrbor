# AGENTS.md — Contributor & AI Handbook

This guide defines the architecture rules, conventions, and verification workflow for humans and AI assistants working on **Harrbor Native**.

## 1. Core Architecture Rules

1. **4-Layer Separation:**
   - **Layer 0 (`app/`, `packages/harrbor_core`, `packages/harrbor_design`):** Core shell, navigation, auth, settings sync, module registry, design system, and non-removable `StorageProvider`. Must never depend on optional Layer 1 feature internals.
   - **Layer 1 (`packages/mod_*`):** Swappable feature modules implementing `HarrborModule`. Modules may depend on `harrbor_core` and `harrbor_design`, never directly on another `mod_*` package unless explicitly declared as an adapter interface in `harrbor_core`.
   - **Layer 2 (External Adapters):** OS-specific integrations (Windows Topaz Gigapixel runner, portable EXE launcher, Android `PackageInstaller`). Keep platform-specific logic isolated from shared Flutter UI.
   - **Layer 3 (Storage & No-KVM Server):** Google Drive for originals/files, Immich on VPS SSD for DB/thumbnails, lean `harrbor-api` for auth/settings sync/workers, and standalone Team Nextcloud. Do **not** assume KVM is available on the VPS.

2. **Hard Personal / Work Isolation:**
   - Harrbor is personal-only.
   - Nextcloud and ONLYOFFICE Desktop are separate standalone apps for work (including on Android; do not use or depend on Android Work Profile).
   - Shared storage uses one-way isolation: Nextcloud accesses `/Work-Nextcloud` only; Harrbor reads/writes `/Personal-Harrbor` and may browse `/Work-Nextcloud`.

3. **`StorageProvider` Safety Invariant:**
   - `mod_files` and `mod_photos` are **removable** Layer 1 modules (`isCoreProtected: false`).
   - Core workflows and other modules must use `StorageProvider` from `harrbor_core` so uninstalling `mod_files` degrades gracefully to `SystemFallbackStorageProvider` (Windows Explorer / Android Files) without crashing or stranding users.

## 2. Systems & Behaviors (Never Hardcode)

### Work in categories: one base per kind of thing

Everything on screen belongs to a category, and each category has exactly **one base** in `harrbor_design`. Screens reuse the base; they never build their own version of it. Size and content may vary freely, and variety is welcome (storage as a ring, load as a trend line), but two things of the same kind must visibly share the same roots.

| Category | Base | How it may vary |
|---|---|---|
| Window (Settings, Live Usage, Files, Backups, Remote access) | `HarrborWindow` | `HarrborWindowSize`, `footer`, `overWindow`; apps can be `full` |
| Web app in a window | `WebAppView` + `WebPage` (`app/lib/features/web`) | name, logo; `HarrborWindowSize.large`. The page is drawn by the system, never copied into a texture; on Windows Harrbor shows on top of it only through `PageHoles` |
| What an app asks for when it opens | `AppSignInGroup`, `packages/harrbor_core/lib/src/app_sign_in.dart`; server: `sign_in.py` (page and check), `oidc.py` (Immich) | mode per app; the page takes the app's logo and colours (`LOOKS`) |
| What Harrbor adds to a server app | `AppFeaturesGroup`, `app_features.dart`; server: `features.py`; the changes themselves: `server/immich`, `server/wealthfolio` | every added feature has a switch here, and says what it relies on |
| Controls of a full-screen app | `HarrborEdgePanel` | side and height of its tab; Home, open apps, Reload, Window and nothing more |
| What other apps share with Harrbor | `ShareApp` (started by `shareMain`, beside Harrbor), `ShareScreen`, `ShareInbox`, `ShareSheetActivity.kt`, `ShareShortcuts.kt`; pictures sent without asking: `ShareActivity.kt`, `Outbox.kt`; server: `share.py` | where it can go; the choices, and whether to ask, come from the photos worker. `.ShareActivity` keeps its name: Android remembers its place in the share menu by it |
| Notification on the phone | `Notifications.show` (`Notifications.kt`), filled by `NoticeJob`, `PictureNews`, `UpdateNews`; server: `notices.py`, `news.py` | its kind, picture and buttons. Tapping leads through `_openNoticeApp` |
| Another program on the PC that Harrbor works | `Gigapixel` (`gigapixel.cpp` looks, presses and opens by name, never with the mouse) and `UpscaleWorker`; server: `upscale.py` | the program and what is pressed. Your window stays in front, and nothing is pressed while you use the program yourself |
| App icon | `HarrborAppIcon`, logos through `HarrborLogo` | symbol, colour, logo; the rim and the highlight are always the same |
| Window title | `HarrborWindowHeader` | subtitle, trailing controls; shows a back arrow inside `HarrborSubpage` |
| Page inside a window | `HarrborSubpage` + `HarrborPage` | its content |
| Group of rows | `HarrborGroup` | title, rows |
| Row | `HarrborSettingsRow` | icon, value, control, `opensPage` |
| Text beside a control | `HarrborTextAndControl` | moves the control below when space is short |
| Slider | `HarrborSlider`, values listed in `LookSliders` | unit, range |
| App icon | `HarrborAppIcon` | round or square, colour, size |
| Right-click menu, floating panel | `showHarrborMenu`, `HarrborPanel` | items, controls |
| Card | `HarrborCard` | `HarrborCardVariant`, padding |
| Card with a title | `HarrborSectionCard` | subtitle, trailing controls |
| Card of rows | `HarrborGroupedCard` | its rows |
| Meter | `HarrborMetricGaugeCard` | `HarrborMeterVisual` bar, ring or trend; `.dense` |
| Log | `HarrborLogConsole` / `HarrborLogPanel` | height, title |
| Search box | `HarrborSearchField` | width, hint |
| Picture, grid of pictures | `LayeredPicture`, `PhotoGrid`, `PhotoViewer`, `CompareView` in `mod_photos`; zooming by `aves_magnifier` (from Aves, kept like the original) | `PhotoLibrary` is all the app knows of where pictures are kept, `Library` in `photos.py` the same on the server. Nothing else may name Immich |
| Something new in Photos | a `PhotosSection` in `PhotosPanel` | icon, name, its page. Not a second app |
| Work done by itself on pictures | `Automation`, `AutomationView` in `mod_photos`, `automation.py` on the server | the program behind it (`harrbor-photos-worker`) is named nowhere in the app |
| Uploads into Photos | `Uploads`, `PhotoLibrary.upload` | what to do, album; in pieces, goes on after a break |
| Setting of Photos | `PhotosPrefs`, `PhotosSettings` | key, usual value |
| Something done with pictures | `PhotoActions` in `mod_photos`, the same from the grid, its menu and the viewer; server: the changes in `Library` | deleting can be undone; for good only from the trash, after asking |
| Video and sound | `HarrborMediaView`, `HarrborMediaControls` in `harrbor_media` | address, sound only, start, loop, buttons above |
| Out of Harrbor: share, save | `SendOut` in `harrbor_core`, `SendOut.kt` | files, share or keep |
| Message in Harrbor | `HarrborToastHost`, shown with `showHarrborToast` | icon, one action; can always be pushed away |
| Dialog, message, controls | `showHarrborDialog`, `showHarrborToast`, `controls.dart` | their variants |

Before building something new:

1. Find its category. If the base nearly fits, add a size or variant **to the base**.
2. Only if no category fits, add a new base to `harrbor_design`, list it here, and move every existing look-alike onto it in the same change.
3. Fix a flaw in the base, never in one screen.

Fixed behaviour of the bases:

- Windows rise from the bottom edge. **Nothing dims the screen** behind a window, dialog or dial.
- On Windows there is no title bar. `WindowFrame` shows the window buttons only while the mouse is at the top edge; keep the top 8 pixels free of controls.
- Settings pages open **inside** the Settings window, one level at a time. The back arrow, the phone's back button and Esc all go through `HarrborBackHandler`, so they always agree.
- **Nothing opens empty twice.** A page that shows answers of the server starts with `connection.lastKnown` and changes in place. Logos stay on the device (`ServerLogo`) and are prepared before the dial opens.
- A dropdown in a row is plain text at the right edge on a phone (`HarrborInRow`), so rows line up whatever their names. A choice of one shows a lock.
- While the opening animation plays, the home screen is one still picture (`SnapshotWidget` in `main.dart`); put nothing else under it that redraws.
- Anything on the home screen can be right-clicked or held to change it. A new adjustable number is one entry in `LookSliders`, not a new slider on one screen.
- No live blur over content that scrolls: `HarrborWallpaperBackdrop` blurs the picture once.
- A log ignores the scroll wheel until it is clicked, then shows an accent border and scrolls. Clicking elsewhere lets go.

### No console programs

Never start `cmd`, `powershell`, `tar`, `start` or any other console tool from the app: on Windows each one opens its own terminal window. Open files and programs with `openWithWindowsShell`, and do file work in Dart. `tests/test_app_rules.py` checks this.

- Do **not** hardcode hex colors, border widths, corner radii, or one-off window styles inside module screens.
- Add semantic tokens to `HarrborThemeTokens` in `packages/harrbor_design/lib/src/tokens.dart`.
- Express visual roles as reusable variants (`HarrborCardVariant`, `HarrborWindowSize`). If a screen needs a card that stands out, use `HarrborCard(variant: HarrborCardVariant.accent)` — or define a new semantic variant in `harrbor_design` so every screen using that role stays consistent.
- Follow adaptive layout rules:
  - Desktop (`>= 900px`): side navigation rail, multi-column grids/cards.
  - Mobile (`< 600px`): bottom navigation bar, single-column stacked cards, Back exits viewers directly.

- Build every control from the shared set in `harrbor_design` (`HarrborButton`, `HarrborIconButton`, `HarrborChip`, `HarrborSegmented`, `HarrborSelect`, `HarrborField`, `showHarrborDialog`, `showHarrborToast`). Do not use Material `AlertDialog`, `SnackBar`, `DropdownButton`, `SegmentedButton`, or outlined/notched `InputDecoration` in screens.

### Third-Party Packages ("build the base, install the rest")

Use a maintained package instead of hand-writing hard problems (video/audio playback, PDF rendering, secure storage, OS notifications, file pickers). A package may be added when it:

1. Supports both Windows and Android.
2. Has a release in the last 12 months and an active issue tracker.
3. Has a permissive or LGPL licence compatible with distributing Harrbor builds.
4. Is pinned with a caret version in the package's `pubspec.yaml` and listed in `docs/technical/DEPENDENCIES.md` with why it is used.

Keep Layer 0 (`harrbor_core`, `harrbor_design`) free of heavy media dependencies; put them in the module that needs them.

Harrbor opens only for someone who is signed in: while `HarrborRuntime.needsSignIn` is true the shell builds nothing but `SignInScreen`. A saved sign-in opens Harrbor without the server.

Small files kept on a device are written with `SafeFile`, never in place, so closing Harrbor half-way cannot empty them.

The Windows window takes its final size before Flutter starts and must not change size in `Show()`: a resize during the first frame leaves a stretched or empty picture (`tests/windows_start_picture.ps1`).

### Golden Screenshot Tests

Every screen and shared control has golden tests at phone (390×844), tablet (820×1180) and desktop (1440×900) using `package:harrbor_design/testing.dart`. A layout overflow or a shifted control fails CI. To accept an intended visual change, push a commit whose message contains `[update-goldens]`; the **Update goldens** workflow regenerates the images on the pinned Flutter version and commits them to the branch. Review the changed images in the pull request before merging.

## 3. Copy & Tone Standard

- Keep every visible string concise, neutral, and factual.
- Describe what a button or setting does directly. Avoid overly personal remarks, jokes, emojis in system UI, or internal debug terminology.

## 4. How to Add, Edit, or Remove a Layer 1 Module

### Adding a Module
1. Create `packages/mod_<name>/` with `pubspec.yaml`, `analysis_options.yaml`, and `lib/mod_<name>.dart`.
2. Depend on `flutter`, `harrbor_core`, `harrbor_design`, and any third-party packages allowed under **Third-Party Packages** in section 2.
3. Implement `HarrborModule` with:
   - stable `id` (e.g., `mod_notes`)
   - concise `displayName` and `description`
   - `category`, `icon`, `supportedDevices`, `enabledByDefault`, and `isCoreProtected` (`false` unless strictly required for boot)
   - `buildHome(BuildContext context, ModuleHost host)`
   - optional `buildSettings(BuildContext context, ModuleHost host)`
   - `runHealthCheck()`
4. Add the path dependency in `app/pubspec.yaml` and register the module in `app/lib/bootstrap.dart`.
5. Add unit/widget tests inside the module package and update `docs/technical/MODULES.md` and `CHANGELOG.md`.

### Removing a Module
1. Unregister it in `app/lib/bootstrap.dart` and remove its path dependency from `app/pubspec.yaml`.
2. Verify `app/test/widget_test.dart` passes and `StorageProvider` fallback remains intact.

## 5. Mandatory Verification Before Pushing

Because this repository is **public**, run all checks before committing or pushing:

```powershell
# 1. Secret scan (must exit 0)
py -3 tests\test_no_secrets.py

# 2. Analyze and test every modified package and app
flutter analyze
flutter test
```

Never commit `.env`, `settings.json`, `key.properties`, `google-services.json`, `*.jks`, `*.keystore`, `client_secret*.json`, tokens, or private keys.
