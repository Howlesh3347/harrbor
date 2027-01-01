# Changelog

All notable changes to Harrbor Native are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Restore everything on a new server, with Nextcloud and Strata: double-click Restore Harrbor and answer its questions. A trial makes a separate copy to look at first (`server/restore`).
- The nightly backup holds the server apps that are made on the server.

## [0.30.0] - 2026-12-31

### Added
- Sign in with a recovery code when the phone with your authenticator app is not at hand: Use a recovery code, below the 6 digits. Each code works once.

### Fixed
- A wrong password or code is told in plain words when signing in.

## [0.29.0] - 2026-12-31

### Added
- Choose the ring of the dial an app goes on: right-click or hold it, then Ring. Auto leaves it to Harrbor. Each device has its own rings.
- Every ring with more apps than fit turns by itself, not only the outer one.

### Changed
- Earlier and Later move an app along its own ring, so every press shows.
- The photos worker and its browser extension are part of this repository (`server/photos-worker`).

### Removed
- The server's address of the old upscaling app.

## [0.28.0] - 2026-12-31

### Changed
- Photos uses the library of your own server only.

### Removed
- Everything made for Immich: its sign-in through Harrbor, its switches in Settings > Apps, its pages, its link to Google Drive and the copying from it.
- The old upscaling app from the store.

## [0.27.0] - 2026-12-31

### Added
- The server has a library of its own for Photos: ordinary files on Google Drive, in a folder for each month, with albums, stacks, favourites, trash, dates and previews. It follows Immich, which stays in use until you change over.
- Automate: delete the original afterwards.
- One code connects the browser extension, copied from the settings of Automation.

### Changed
- The program on the server that enlarges and reduces pictures is part of Photos now, `harrbor-photos-worker`. It has no page and no name of its own, and gets pictures from Photos instead of from Immich.
- Tags in Immich no longer start work. Use Automate in Photos, or a rule for an album.

### Removed
- The first photo and upscaling lists of the server, which nothing used any more.

## [0.26.0] - 2026-12-31

### Added
- Photos has a list of places at the left: Photos, Albums, Favourites, Videos, Search, Automation, Trash and Settings. It folds to icons on a PC and opens over the page on a phone.
- Automation takes the place of Foto Scale, which is no longer an app of its own in Harrbor: what waits, is finished or failed with the steps of each picture, trying again, pausing, its settings and the browser extension.
- Rules: everything new in an album is upscaled or reduced by itself.
- Adding pictures and videos to Photos: files from this device, dropped onto the window on a PC, or a link to a picture or post. With an album and something to do at once. Large files go on where they stopped.
- Search by file name, album, tag, date, camera and place.
- Settings of Photos, after those of Aves: dates and order in the grid, what is shown on the pictures, buttons and facts in the viewer, tapping the sides, background, brightness, keeping the screen on, videos, slideshow, asking before deleting.
- Slideshow, with mixed order, fading or a slow zoom.
- Videos: their length in the grid, playing when opened, playing again, going on where you stopped, speed, twice as fast while holding, and swiping up and down for brightness and volume.

### Changed
- Notifications about pictures open Photos and Automation in Harrbor.

## [0.25.0] - 2026-12-31

### Added
- Photos shows every pixel. Until now it stopped at 4096 on the longest side, so a picture of 100 megapixels looked like one of 14. Zoomed in, the part on screen is now loaded in full, in the viewer and when comparing.
- Photos: hold a picture to choose several, or use Ctrl, Shift and the right button on a PC. Then share or save them, add them to an album, send them to Foto Scale, stack or delete them.
- Deleting can be undone, and there is a trash beside the albums. New albums, renaming and deleting them, and favourites.
- The versions of a picture: put another one on top, take one out, or take the stack apart. Deleting asks whether you mean one version or all.
- Videos play in Photos, with the same player as in Files.

## [0.24.0] - 2026-12-31

### Added
- Photos: your pictures in Harrbor itself instead of a web page. A grid in their own shapes with sizes by two fingers (Ctrl and the mouse wheel on a PC), a handle to go far at once, albums, zooming and swiping as in Aves, pulling down to close, the versions of a picture below it, comparing two of them, and info. What you have seen stays on the device, so it opens at once.
- It uses the same library as Immich. Changing things (deleting, sharing, making albums, sending to Foto Scale) still happens in Immich for now.

## [0.23.0] - 2026-12-30

### Added
- Settings > Apps lists what Harrbor adds to Immich and Wealthfolio, each with a switch.
- Immich: larger pictures in the grid (pinch, or Ctrl and the mouse wheel), pictures and videos that follow your finger or the mouse from one to the next, without the arrows beside them, small numbers on stacks, stacks in albums, and previews of the newest pictures first.
- A notification can be pushed away, to either side or up.

### Fixed
- Immich on the phone: the buttons of a picture's info no longer lie on top of each other, and Back returns to the picture.

## [0.22.2] - 2026-12-30

### Fixed
- "Cloud render could not be pressed" no longer stops the queue. Gigapixel hides the button for a moment when it works out the time again; Harrbor now waits for it. If it still cannot be pressed, the message says why, and the next try is after one minute instead of five.

## [0.22.1] - 2026-12-30

### Fixed
- Pictures that Gigapixel had taken were marked as failed: "did not send this picture to Cloud render", or "could not be pressed". While it is minimised, the number beside Cloud queue has no place the first time it shows up, and Harrbor did not find it.
- A picture that is tried again gets a new name in Gigapixel. Under its old name Gigapixel sent the result to the picture before it.
- "Cannot open file" in Gigapixel no longer holds up the queue.
- Immich keeps running while it reads several very large pictures at once. It had half of the memory it needs for that.

### Removed
- Cancelling in Gigapixel's cloud queue. The cross there does not stop a picture; it is rendered anyway. The result of a picture you removed is thrown away.

## [0.22.0] - 2026-12-30

### Added
- All pictures that wait go into Gigapixel's own queue, one after another, in the order Foto Scale shows. Harrbor then only brings the results back.
- When Gigapixel, Harrbor or the PC is closed in the middle, Harrbor says how many pictures were in Gigapixel and how many were still to be queued, and goes on with one press.
- A picture removed in Foto Scale is cancelled in Gigapixel's cloud queue. If that does not work, its result is thrown away.
- On the phone: a reminder when pictures are left and nothing moved for the time set in Foto Scale, and a clear message when some failed.

### Fixed
- Gigapixel no longer comes to the front while Harrbor works it, so nothing flickers and what you type stays where you type it. Its list is cleared when all is done and you are away from the PC, because it asks about every picture.
- Gigapixel may start minimised. It then has "Cloud render" and "Export" on the same spot until its window has been up, so the wrong one was pressed and nothing was sent. Harrbor notices, and lets the window arrange itself unseen.
- The Scale factor is always taken, also while Gigapixel is minimised. It then says it is in a different place than it is.
- A picture that does not come back while later ones do is tried again.

## [0.21.6] - 2026-12-30

### Fixed
- The Scale factor also reaches Gigapixel when its window came up or went down a moment before. Some pictures were sent at 2x instead.
- A picture is never sent with a smaller scale than Foto Scale asks for. If Gigapixel does not take it, the picture is tried again later.

## [0.21.5] - 2026-12-30

### Fixed
- A large picture is sent to Cloud render once. Harrbor went by the result file, which Gigapixel only writes minutes later, and sent the picture again. It now goes by the number beside Cloud queue, and remembers what was sent, also after a restart.
- A result that is still being downloaded is not taken for the finished one.
- A problem from before Harrbor was started again no longer stays on Foto Scale's page.

## [0.21.4] - 2026-12-30

### Fixed
- A picture that is alone in Gigapixel's list, or the last one there, is recognised. Harrbor went by the box around its line, for which Gigapixel tells no size then, and asked for Wonder 4 although it was chosen.

### Added
- When upscaling stopped at a problem, Settings, Apps says which one and has "Try again".

## [0.21.3] - 2026-12-29

### Fixed
- Pictures that Harrbor opens in Gigapixel get Cloud render. Gigapixel took itself for a plug-in of Harrbor, with "Export to Harrbor" and no Cloud render, whatever the size of the picture. Windows now opens them, as when you do it yourself.
- A picture that was taken but never sent goes back to the queue at once, not after 45 minutes.
- If the Scale factor is not taken while Gigapixel is minimised, its window comes up behind the others for a moment.

### Added
- Foto Scale shows the scale each picture was sent with.

## [0.21.2] - 2026-12-29

### Fixed
- Large pictures are sent to Cloud render: Harrbor writes the scale that Foto Scale works out for 100 megapixels, such as 4.94, into Gigapixel's Scale factor. At 6x Gigapixel did not offer Cloud render for them, and the whole queue stood still.
- A picture that Gigapixel does not render no longer holds up the others. After a problem with Gigapixel itself Harrbor waits five minutes before it tries again, or until you press Upscale now.

## [0.21.1] - 2026-12-29

### Fixed
- Topaz Gigapixel is found while it is closed, also when its installer did not write down the folder: through its shortcut in the Start menu, and from then on by the place it had.

## [0.21.0] - 2026-12-29

### Changed
- **Pressing Harrbor in the phone's share menu sends pictures at once**, without a sheet, into the album chosen in Foto Scale (Settings > Sharing from the phone). "Choose where" in the top row still opens the sheet, and so do other files.
- Pictures shared without a connection wait on the phone and are sent later.

## [0.20.1] - 2026-12-29

### Fixed
- Sharing a picture on the phone starts with the album you used last time, also from the top row of the share menu.

## [0.20.0] - 2026-12-27

### Added
- **Notifications on the phone**, also with Harrbor closed: pictures you sent, with a preview, until they are in Immich or upscaled; a new Harrbor, with Download and Download and install; updates of server apps, with Update.

### Changed
- Pictures for Gigapixel: Harrbor on the PC says that they wait and starts when you agree. Settings > Apps: Ask first, By itself or Off.
- The files on the PC are deleted when the result is in Immich, not when it was sent.

## [0.19.0] - 2026-12-27

### Added
- App store: an app with a newer version says so on its card, with an Update button.
- **Gigapixel on the PC runs by itself:** pictures that wait in Foto Scale go to Topaz Gigapixel in the background, with cloud render, and come back to Immich. Gigapixel may stay minimised, and your window stays in front. Settings > Apps turns it off.

## [0.18.1] - 2026-12-27

### Changed
- **Sharing on the phone** opens a small sheet over the app you share from. Harrbor itself does not open. What can be done with a picture comes from Foto Scale.
- "Save to Immich" and "Upscale" are offered to Android for the top row of its share menu. Holding Harrbor's icon shows them too, to send pictures from your gallery.
- The opening animation waits until pictures come as fast as the screen shows them, 240 a second on a 240 Hz screen, and goes on from where it was when the computer stops for a moment.

### Fixed
- The opening report counted the second after the animation too. It now says where in the animation the longest stops were.

## [0.18.0] - 2026-12-25

### Added
- **Harrbor in Android's share menu:** pictures go to Immich, as they are or enlarged by Foto Scale, and any file to a folder in Files.

### Changed
- The side panel of a full-screen app has Home, Reload, Window and the apps that are open. Back and Browser are gone.
- The home screen is drawn once for the opening animation instead of again under every step of it.
- App logos stay on the device, and Settings and Live Usage open with what they showed last, so nothing blinks in.
- Values in settings lists line up on phones.

## [0.17.0] - 2026-12-25

### Added
- **One sign-in for every server app.** The Harrbor password and authenticator code also open Foto Scale, Wealthfolio, Immich and Runtipi. Apps opened inside Harrbor do not ask again; in a browser they show a sign-in page in their own look.
- Settings > Apps chooses per app: password and code, password only, or (Immich) its own password. Runtipi always needs both.

### Changed
- Turning off two-factor sign-in also needs a current code.
- Changing the password signs out browsers that used the old one.

## [0.16.0] - 2026-12-25

### Added
- **Full screen without a bar:** a small tab on the edge opens Home, your apps, Back, Reload, Browser and Window. It can be dragged along either side.

### Changed
- Logos of other apps sit in the same icon as Harrbor's own, with one rim and one even highlight.

## [0.14.0] - 2026-12-24

### Added
- **Phone apps:** the App store links to an app's own Android app on Google Play, such as Immich. Once it is installed, the phone's dial opens it instead of the web version, which stays available on the app's page in the store.
- Searching the App store also offers the same search on Google Play.
- **Immich and Foto Scale** on Harrbor's server.

## [0.13.0] - 2026-12-23

### Added
- **Notifications from server apps**, starting with Wealthfolio's dip alerts. The phone checks about every 15 minutes, also with Harrbor closed. The PC checks every 5 minutes while Harrbor is open or minimised. Tapping one opens the app it came from.
- **Harrbor's features for Wealthfolio**, in its own Settings under Harrbor features, each with a switch: gold by the tola with a local adjustment, dip alerts, a monthly deposit split in the rebalancing worksheet, and price updates every few minutes.

## [0.12.0] - 2026-12-23

### Added
- **Server apps open inside Harrbor**, in their own window, on Windows and Android. The sign-in is kept, an app you leave open is still there when you return, and links to other sites open in the browser.
- The message after an update says in a few words what is new.

### Changed
- **Windows:** the title bar is gone. Move the mouse to the top edge to show the window buttons and to drag the window.

### Fixed
- **Windows:** Harrbor opens with the size, position and state it had last time, also after an update.
- `harrbor.com` no longer shows the previous dashboard's stored pages in browsers that had it open before.

## [0.11.0] - 2026-12-23

### Added
- **App store:** its own window, opened from the dial. Search, browse by category, and open a page for each app to install, start, stop, update or remove it. It replaces the Server apps page in Settings.
- Harrbor's own app store for Runtipi, with Wealthfolio.

## [0.10.0] - 2026-12-23

### Added
- **Server apps:** install, open, start, stop, update and remove the apps on your server from Settings. They appear on the home screen with their own logos, and each one opens at its own name, such as `wealthfolio.harrbor.com`.
- New apps ask for the Runtipi sign-in first, so nobody else can reach them. No ports are opened on the server.

## [0.9.2] - 2026-12-23

### Fixed
- Video and sound controls sit above the bottom edge of the screen, with a larger knob and a seek bar that is easy to grab.

## [0.9.1] - 2026-12-23

The first regular version since 0.8.0. It includes everything listed under 0.9.0 and its test builds.

### Added
- Harrbor adds itself to the Start menu, so Windows search finds it.

### Changed
- **Opening animation:** the background is drawn far more cheaply, and signing in, syncing and loading pictures wait until it is over.
- **Settings:** anything you can change by holding or right-clicking it on the home screen is gone from Settings. Style, app order, hidden parts and the opening animation moved into the home screen editor.
- **Updates:** there is one kind of version. The Test builds switch is gone.

### Fixed
- Everything an update downloads or unpacks is removed once it is installed. An update that did not finish keeps its one download for the next try.

## [0.9.1-beta.3] - 2026-12-22

### Changed
- **Home screen page:** only what the home screen itself cannot do is left: style, app order, hidden parts, the opening animation and the editor for the other device. Everything else is changed by holding a part, or right-clicking it on desktop.
- **Install APK** opens the phone's file picker.

## [0.9.1-beta.2] - 2026-12-22

### Added
- **Wallpaper collections:** make a collection, name it, and tick the pictures that belong to it. The fixed Yours and Umbrel groups are gone; the one in use becomes your first collection.
- **Home screen page:** a live preview stays on top. Tap or hold a part of it and its sliders appear right below.

### Fixed
- Windows updates stopped after the download with a long technical error. They now install and reopen Harrbor.
- An update that did not finish keeps its download, and the next try uses it after checking it.
- Update details sit in a small log window instead of stretching the page.
- On the phone, touching a slider while scrolling past no longer changes it. This had moved the dock button.

## [0.9.1-beta.1] - 2026-12-22

First test build offered by the built-in updater. Same features as 0.9.0 below.

### Changed
- Edit panels are solid, so the thing being changed no longer shows through them.
- Wallpaper names leave out the file numbering and codes.

## [0.9.0] - 2026-12-22

### Added
- **Change anything where it is:** right-click, or press and hold, the logo, greeting, dock button, an app or the wallpaper to open its panel. The full editor shows the real home screen for the desktop or the phone, with Undo and Redo.
- **Wallpaper page:** gallery, upload, delete, rotation every 1 to 10,080 minutes, dim and blur, and Adjust to choose the visible part for the desktop and the phone.
- **Themes:** save, rename and update your own, four ready-made ones, and a day and night theme with times.
- Transparency for windows, menus, dock button and dial; blur for windows and dock button; Lighter effects for the phone or everywhere.
- Dial rings, apps per ring, spacing, position, names and vibration. A symbol and colour for each app, round or square icons, and your own order.
- The app icon follows the logo chosen in Settings.
- **Updates from inside the app:** choose how often Harrbor checks (off, hourly, 6 hours, daily, weekly) or press Check now. Downloads are verified against the published checksum. Test builds can be switched on.
- **Files is a full file manager:** built-in viewers for images, video, audio, PDF, Word/Excel/PowerPoint (converted by Gotenberg), text, Markdown, CSV and archives; thumbnails; upload with resume and drag-and-drop; rename, move, copy; search across all files; Trash with 30-day restore and Undo.
- Files API in `harrbor-api` (`files_api.py`) with every write to the Work root refused.
- Shared controls (`HarrborButton`, `HarrborSegmented`, `HarrborSelect`, `HarrborField`, dialogs, toasts) used across the app, with golden screenshot tests at phone, tablet and desktop sizes.
- CI runs server tests, Windows and Android builds on every working branch.

### Changed
- **One window for everything:** Settings, Live Usage, Files, Backups and Remote access share the same card, rising from the bottom.
- Opening a window, dialog or the dial no longer darkens the wallpaper.
- Logs share one black panel. It only scrolls after a click and shows an accent border while active.
- Storage is drawn as a ring and CPU load as a trend line.
- Signed out, Files says "Sign in to see your files" instead of listing sample files.
- **Settings is a short list of pages** that open inside the window. Search finds a setting on any page.
- Server meters refresh every 3 seconds, and CPU shows what is happening now instead of a one-minute average.
- Undo messages stay up for 10 seconds.

### Removed
- The Portfolio module and its server endpoints.

### Fixed
- The back button closes the submenu, window or dial instead of the app.
- Wallpapers no longer swap while they download, and are shown in original quality.
- The opening animation waits for the first frame and the wallpaper, and plays when the system has animations turned off.
- Text in Settings no longer breaks into one letter per line beside wide controls.
- Smoother scrolling: the mouse wheel glides, long pages build as you scroll, blur is made once, and Android runs at the screen's full refresh rate.
- **Windows updates** no longer open a stream of console windows and hang. The new version replaces the old one by itself and puts it back if anything goes wrong.
- Settings showed "—" for server memory, disk and CPU while online.
- Opening a file or program no longer flashes a console window.
- Test APKs are signed with the release key, so they can update an installed Harrbor.
- Android uses the Harrbor launcher icon at full size.
- The greeting in the Settings and Customise previews follows the time of day.
- The home greeting no longer shows through open windows.
- Messages such as "Saved to Downloads" and errors show above file viewers and dialogs instead of behind them.

## [0.8.0] - 2026-12-21

### Added
- Remote access: `harrbor-mcp` server and the in-app panel to turn it on or off, create and revoke tokens, and view activity.

## [0.7.0] - 2026-12-20

### Security & Data Safety
- Added `/home/ubuntu/.config/rclone/rclone.conf` (Drive crypt keys), `rclone-gdrive.service`, and all 3 `docker-compose.yml` files to `server/backups/nightly-backup.sh` and ran snapshot `0ae8e584` live to Hetzner Storage Box.
- Replaced global login rate limit with per-IP limiting (`CF-Connecting-IP` / `X-Forwarded-For` / client host) in `harrbor-api` `v0.7.0`.
- Added 8 one-time SHA-256-hashed 2FA recovery codes generated when enabling 2FA and shown once in Settings with a copy action; `POST /api/v1/auth/verify-2fa` consumes a recovery code on use.
- Disabled leftover removed-module endpoints (`/api/v1/photos*`, `/api/v1/fotosuper/jobs*`) behind `HARRBOR_ENABLE_LEGACY_MEDIA=1` (returning HTTP 410 Gone by default).
- Added a first-run confirmation guard before launching synced Windows app targets (`%LOCALAPPDATA%\Harrbor\approved_launchers.json`).
- Added `SHA256SUMS.txt` checksum publishing to `.github/workflows/release.yml`.

### Fixed
- **Windows self-updater (`platform_updater.dart`):** Replaced hidden PowerShell `-ExecutionPolicy Bypass` with signed `tar.exe` extraction (before exiting) + `cmd.exe`/`robocopy` swap with rollback copy, persistent `%LOCALAPPDATA%\Harrbor\logs\update.log`, and `pending_update.json` failure notice on next launch.
- **Periodic update notices:** Checks on launch, resume, and every 6 hours, raising a toast in `HarrborNotificationDeck` and showing release notes under Settings → System.
- **Settings sync & Android persistence:** Added Android `settings.json` local persistence via `getPrivateDir`, pulls server settings on launch (before enabling auto-push) and on app resume.
- **Row-level Settings search:** Matches space-separated words loosely per row (finding `rotation`, `2fa`, `password`, etc.), adds empty state + Clear button, `Ctrl+F` shortcut, `Esc` to clear, plain human labels, and a collapsible **Advanced** group.
- **UI/UX fixes:** Steered red/orange wallpaper accents to teal with readable lightness (`0.40` / `0.48` / `0.62`), added neutral `showThresholdStatus: false` mode on `HarrborMetricGaugeCard` so Portfolio net worth never shows a red `"High"` badge, formatted Portfolio quotes with commas and no stray decimals, used neutral folder icons and hidden empty Inspector / non-functional Open button in `mod_files`, added translucent dark glass behind module windows, and added bottom clearance for `HarrborModalWindow`'s close button.

## [0.6.0] - 2026-12-20

### Added
- Provider-neutral encrypted backups backend (`harrbor-api` `v0.6.0`): `GET /api/v1/backups/status`, `PUT /api/v1/backups/config`, and `POST /api/v1/backups/run` supporting any `restic` target (`sftp`, `s3`, `b2`, `local`, `rest`), credential-free masked repository labels, snapshot listing, and retention policy overrides.
- Upgraded `server/backups/nightly-backup.sh` with `--status-only`, optional policy JSON overrides, and atomic `backup_status.json` updates (still 100% compatible with existing `/opt/harrbor/backups/.env`).
- Added `server/backups/restore-backup.sh` (non-destructive restore + automatic SQLite `PRAGMA integrity_check` & non-empty `nextcloud.sql` check; verified against live Hetzner snapshot `3d55e526`) and `server/backups/harrbor-backup-trigger.sh` (`flock`-guarded manual run helper).
- Added clean Umbrel-style **Backups** sub-view (`app/lib/features/settings/backups_sheet.dart`) opened from **Settings → System → Backups**, plus live backup status & **Back up now** action inside `mod_system`.

## [0.5.0] - 2026-12-20

### Removed
- Removed `mod_photos`, `mod_fotosuper`, and `tools/gigapixel_worker` (still recoverable from Git history when needed incrementally).
- Cleared default external app launchers (`Nextcloud`, `ONLYOFFICE`, `Topaz Gigapixel`) from `InstalledAppsStore.defaultEntries` so custom apps can be added incrementally in Settings → Apps.
- Removed fabricated per-service CPU breakdown rows and synthetic sparkline points from `mod_system`.

### Added
- Automatic debounced (2s) background `pushSettings` sync in `HarrborRuntime` whenever signed in and online, plus `pullSettingsQuietly` guard to prevent sync loops.
- Offline real-listing cache in `mod_files` (in-memory + local JSON cache at `%LOCALAPPDATA%\Harrbor\cache\files_cache.json` / `~/.cache/harrbor/files_cache.json`), showing `"Cached"` offline and never showing sample files when signed in and connected.
- Clear `"Sample data"` badge on `mod_portfolio` until real holdings are persisted.
- Real multi-size Harrbor Windows app icon (`app/windows/runner/resources/app_icon.ico`, 16–256px) generated from `harrbor-app-icon.svg`.

### Fixed
- Eliminated Settings scrolling jank by downsampling wallpaper thumbnails (`cacheWidth: 240`) and profile preview (`cacheWidth: 640`), adding `RepaintBoundary` + `cacheExtent: 600` to Settings scroll views, wrapping `HarrborWallpaperBackdrop` in `RepaintBoundary`, and capping `BackdropFilter` blur sigma at `16` when Blur glass is enabled.
- Unified window models: `Settings` opens in `HarrborSheetScaffold`, `System` opens in `HarrborModalWindow` without entering `HarrborOpenModulesBar`, and `Files` + `Portfolio` open in the full module window with `HarrborOpenModulesBar`.
- Reused shared `HarrborDialIconPainter` inside `CustomiseScreen`'s dock button preview, lightened `HarrborHalfDial`'s open backdrop scrim, and sharpened the hover/focus label pill.

## [0.4.0] - 2026-12-20

### Added
- Password + optional 6-digit TOTP 2FA authentication in `harrbor-api` `v0.5.0` (pure stdlib `scrypt` + RFC 6238 TOTP + SQLite device sessions + revocation + login rate limiting).
- Umbrel-styled `SignInScreen` (`app/lib/features/auth/sign_in_screen.dart`) with blurred wallpaper backdrop, initial password setup, password login, 6-box authenticator code entry (auto-advance & paste), `Continue offline`, and persistent device-local `SessionPersistence` (Settings → Sign-in & 2FA, optional 2FA toggle, and Signed-in devices revocation).
- Live drag-and-drop **Customise** canvas (`app/lib/features/customise/customise_screen.dart`) with Desktop/Phone frame switch, draggable greeting height with snap guides, dock/dial preview, Glass/Opacity/Blur pop-over sliders, theme presets, "Not shown" hide/restore tray, Undo/Redo, and wallpaper right-click/long-press quick menu.
- Deep UmbrelOS restyling for **Files** (`mod_files`: brand-tinted custom folder tiles, grouped white-4% container, item count) and **System / Live Usage** (`mod_system`: Live Usage edge cards, CPU sparkline, service usage bars).

### Fixed
- Replaced deprecated Pillow `Image.getdata()` with `get_flattened_data()` in `server/harrbor-api/app.py`.

## [0.3.0] - 2026-12-20

### Added
- UmbrelOS 2.0 dark-glass design tokens (`umbrel-tokens.json`), bundled `InterVariable.ttf` (SIL OFL), dynamic wallpaper-derived brand color with 600ms theme cross-fade, and new primitives (`HarrborBrandMark`, `HarrborEdgeCard`, `HarrborGroupedCard`, `HarrborIconTile`, `HarrborSheetScaffold`, `HarrborModalWindow`, `HarrborNotificationDeck`, `HarrborOpenModulesBar`).
- Bottom 74px liquid-glass dock button and animated half-circle fan dial (`HarrborHalfDial`) with inner/outer rings, accent arc, floating name pill, and mouse-wheel outer-ring scrolling.
- Real Google Drive photo wallpaper sync (`harrbor-api` `v0.4.0` `/api/v1/look/wallpapers`, synchronized 30-minute rotation, and server-side dominant hue extraction) with local cache-first display.
- Windowed Home shell keeping the wallpaper underneath (`Settings` & `Files` as bottom sheets, `System` as wide centered modal, `Photos`/`Foto Scale`/`Portfolio` with floating open-modules capsule bar).
- Two-column Umbrel-style **Settings** sheet (profile preview, overlapping avatar, live Google Drive/VPS meters with tabular figures, pinned tab bar + search, wallpaper picker, logo mark picker, Home style, Window glass, Opening animation play button).
- Custom **Desktop & Android Apps** launcher manager (`InstalledAppsStore`) supporting paired Windows/Android apps (`Nextcloud`, `ONLYOFFICE`, `Topaz Gigapixel`, plus custom user entries and Android APK install), showing platform mismatch notifications when opened on the other OS.
- Versioned GitHub Release asset filenames (`harrbor-vX.Y.Z-windows-x64.zip` and `harrbor-vX.Y.Z-android-universal.apk`) and `Harrbor`-only naming on Windows (`Harrbor.exe`) and Android.

## [0.2.1] - 2026-12-20

### Added
- Layer 0 `HarrborUpdateController` (`packages/harrbor_core/lib/src/app_updater.dart`) with semver comparison, GitHub Releases latest check, atomic redirected downloads, and subtle Settings update badge dot in the app shell.
- In-place platform self-updater (`app/lib/services/platform_updater.dart`) + **App updates** card in Settings → Health (Windows auto-extract, replace & relaunch; Android `FileProvider` + `MethodChannel` native installer).
- Persistent Android release signing support in `app/android/app/build.gradle.kts` and `.github/workflows/release.yml` so future Android updates install in-place without uninstalling.

### Fixed
- `HarrborApiClient` skips `Content-Type` on bodyless `GET` requests and retries once on transient `TimeoutException`, `SocketException`, `HandshakeException`, or pre-header `HttpException` drops.
- Switched `server/cloudflared/docker-compose.yml` to `--protocol http2` to prevent Oracle Cloud QUIC stalls.
- Upgraded `server/nextcloud-work/docker-compose.yml` to `nextcloud:33-apache` and pinned `mariadb:11.8`.
- Fixed `restic` SFTP arguments (`sftp.args`), `sftp://` URL format, and read-only SQLite snapshot in `server/backups/nightly-backup.sh`.

## [0.2.0] - 2026-12-20

### Added
- Upgraded `server/harrbor-api` to `v0.3.0` with live encrypted Google Drive file browsing (`/api/v1/files/list`, `/mkdir`, `/quota`), multipart photo upload with automatic WebP q82 thumbnails & streaming (`/api/v1/photos/upload`, `/scan`, `/thumb`, `/file`), kernel-enforced Personal RW / Work RO mounts, and live Gold XAU/USD → PKR/gram & PKR/tola quotes.
- Added `HarrborConnectionController` and full typed `HarrborApiClient` methods in `packages/harrbor_core`, wired with instant local fallback across all 5 Layer 1 modules (`mod_system`, `mod_files`, `mod_photos`, `mod_fotosuper`, `mod_portfolio`) and `JsonFileSettingsPersistence` in `app/lib/bootstrap.dart`.
- Added Windows queue worker scaffold in `tools/gigapixel_worker/` and prepared Hetzner Storage Box ed25519 SSH key auth + `0 3 * * *` cron inside `server/backups/nightly-backup.sh`.
- Upgraded `server/harrbor-api` to `v0.2.0` with SQLite persistence (`/data/harrbor.db`), SHA-256 photo index & stacking endpoints (replacing Immich Server), cross-platform Foto Scale job queue, zero-custody portfolio config/state + live BTC/USD & USD/PKR quotes, structured logs, and fixed `getumbrel/umbrel-apps` commit tracking.
- Added isolated `server/nextcloud-work/` stack (`mariadb:11`, `redis:7-alpine`, `nextcloud:30-apache`, no ONLYOFFICE server, `/Work-Nextcloud` only).
- Added `server/cloudflared/` tunnel kit (`api.harrbor.com` + `work.harrbor.com`, reserving `harrbor.com`) and `server/backups/` (`rclone-gdrive.service` + nightly encrypted Hetzner `restic` script).
- Added `HarrborApiClient` (`packages/harrbor_core/lib/src/api_client.dart`) with loopback HTTP server tests and live **Server sync (`harrbor-api`)** controls in `SettingsScreen`.
- Design analysis in `docs/design/06_portfolio_dashboard.md`.
- Pure Dart `PortfolioEngine` and responsive dashboard in `packages/mod_portfolio` covering configurable 35/25/20/20 allocation targets, 80/20 monthly DCA calculator, Dip Reserve 10–15% cap warning, Tier 1/Tier 2 rolling drawdown alerts with cooldown deduplication, ±5% drift detection, dividend recycler, and market news summaries.
- Design analysis in `docs/design/05_photos_and_fotosuper.md` and `HarrborCompareSlider` in `packages/harrbor_design`.
- Upgraded `packages/mod_photos` with date-grouped timeline, Aves-style variable zoom density slider, swipe-only `PageView` viewer (no side arrows, direct Back exit), and stacked before/after comparison slider.
- Upgraded `packages/mod_fotosuper` into a cross-platform media queue with Wonder 4 / 6x / WebP q90 defaults, compress-only mode, retry/clear actions, startup-mode dropdown, and desktop-only execution notice on Android.
- Design analysis in `docs/design/04_files_explorer.md`.
- Swappable cloud file explorer in `packages/mod_files` with desktop 3-column split, mobile root chips + bottom-sheet inspector, clickable breadcrumbs, filename search, Grid/List toggle, read-only `/Work-Nextcloud` isolation, and Layer 0 `StorageProvider` handoff.
- Design analysis in `docs/design/03_system_telemetry.md` and telemetry primitives (`HarrborMetricGaugeCard`, `HarrborLogConsole`) in `packages/harrbor_design`.
- Bento System telemetry dashboard in `packages/mod_system` with KPI gauge cards (CPU, Memory, VPS SSD, Google Drive), filterable copyable monospace logs, backup summary, and upstream Umbrel release watcher.
- Lean no-KVM backend scaffold in `server/harrbor-api/` (FastAPI health, bearer-protected settings sync, host telemetry, cached GitHub release watcher, Dockerfile, docker-compose, and tests).
- Design analysis notes in `docs/design/02_settings_and_app_manager.md`.
- Local JSON settings persistence (`SettingsStore.importSnapshot`, `toJsonString`, `loadJsonString`, `SettingsPersistence`, `JsonFileSettingsPersistence`) in `packages/harrbor_core`.
- Settings UI primitives in `packages/harrbor_design`: `HarrborSectionHeader`, `HarrborSearchField`, `HarrborSidebarNavItem`, and `HarrborWallpaperSwatchCard`.
- Dedicated `SettingsScreen` (`app/lib/features/settings/settings_screen.dart`) with desktop category sidebar, mobile category pills, live search, visual wallpaper swatches, greeting mode editor, per-device override badges + Reset, live module health diagnostics, safe removable-module uninstall confirmation, and JSON snapshot export.
- Typed Hub settings keys (`HarrborSettingKeys`, `HubLauncherLayout`, `HubGreetingMode`) in `packages/harrbor_core`.
- Dark-glass design system primitives in `packages/harrbor_design`: `HarrborGlassSurface` (with blur and lite fallback), `HarrborWallpaperBackdrop` (4 built-in dark presets with legibility scrims), `HarrborUnderlineMorphText`, `HarrborBootOverlay`, `HarrborRadialDial` (smooth reflow + center preview hub), and `HarrborFloatingDock`.
- Phase 1 Step 1 `HubScreen` (`app/lib/features/hub/hub_screen.dart`) with top status bar, time-of-day/custom greeting, Dial/Grid launcher toggle, floating capsule dock, and Hub appearance controls in Settings.
- Expanded widget tests across `packages/harrbor_design` and `app/` covering desktop (`1440×900`), mobile (`390×844`), boot overlay, radial dial reflow, and device-specific Hub layout overrides.

## [0.1.0] - 2026-12-19

### Added
- Clean modular Flutter monorepo scaffold for Windows and Android (`app/` + `packages/`).
- `packages/harrbor_core` with `HarrborModule` contract, `SettingsStore` (Shared vs. Device-Specific overrides), non-removable `StorageProvider` fallback, and `ModuleRegistry` with core protection guards.
- `packages/harrbor_design` with `HarrborThemeTokens`, `HarrborTheme.dark()`, semantic `HarrborSurface` and `HarrborWindowFrame` variants, and reusable `HarrborSettingsRow`, `HarrborStatusBadge`, and `HarrborEmptyState` components.
- Starter Layer 1 module packages: `mod_system`, `mod_files`, `mod_photos`, `mod_fotosuper`, and `mod_portfolio`.
- Adaptive Harrbor Hub shell in `app/` with side-rail desktop layout (`>= 900px`), bottom-bar mobile layout (`< 600px`), and **Settings > App & Module Manager** with Desktop/Android scope toggles.
- Dual documentation structure (`docs/user/`, `docs/technical/`), `AGENTS.md` contributor handbook, and extended `tests/test_no_secrets.py` scanner.
- GitHub Actions CI (`ci.yml`) and tagged release (`release.yml`) workflows for automated analysis, tests, Android APK, and Windows builds.
