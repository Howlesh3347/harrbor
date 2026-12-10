# Harrbor

Harrbor is this server's dashboard as an app of its own, for Windows and Android, with the browser engine
built in: nothing else to install. Studio > **Apps** builds it on the server and offers the downloads; the
installed apps show a "Harrbor update ready" notice (Studio checks the feed every 30 minutes) and update,
keeping their data, only when you press Update.

## How it is put together (three layers, so the engine can be swapped)

1. **Shell** (ours, small): the window, notifications, downloads, file uploads, the updater.
   - Android: `android/` (Java, one activity around GeckoView; the notice's Update button loads `harrbor:update`,
     which `Updater.java` answers by installing the new APK with Android's PackageInstaller; after Harrbor has
     installed one of its own updates, Android 12+ lets later ones through without the extra system tap).
     Since kit 2.15 Studio also talks to it through `harrbor:settings?keepalive=1&key=hk_...` (switches set in
     Apps > This device) and `harrbor:bars?top=#rrggbb&bottom=#rrggbb` (wallpaper colours behind Android's bars);
     only Harrbor 2.15+ gets these. `KeepAlive.java` keeps the dashboard loaded in the background (a quiet
     foreground notification, type specialUse); `NoticeJob.java` reads the notices every 30 minutes while the
     app is closed, with a per-phone key (`/studio/api/notices/phone?key=`, read-only; Apps > Stop phone
     notices drops them all); `MainActivity` shows a picture of the last screen at a fresh start until the
     page's first paint, and on Android 15+ keeps the page clear of the system bars and the keyboard.
   - Windows: `windows/` (`launcher.nsi` = Harrbor.exe, `installer.nsi` = the per-user setup,
     `update.ps1` = the updater (at launch: settings and a background download; `-Install`, started by
     `harrbor.cfg` when the notice's button requests `/studio/harrbor/update-now`: close, install, reopen), `harrbor.cfg`/`autoconfig.js`/`userChrome.css` = the engine's
     settings: no tabs or address bar, no Firefox updater, Harrbor's user agent).
2. **Engine adapter**: `lib/harrbor.py` `ENGINES` (what the newest engine is and what the Android build
   needs) plus the packaging in `build.sh`. Today: **Gecko** (GeckoView on Android, a private copy of
   Firefox on Windows, regular Firefox releases).
3. **What runs on the device** (engine-independent web standards, in Studio): the saved copy
   (`umbrel-studio/static/sw.js`) has no size cap inside Harrbor and downloads every file of Umbrel's
   dashboard code ahead of time (`/studio/api/harrbor/manifest`); photos and documents are kept by the
   engine's own cache, sized from the storage limit.

Swapping the engine = a new `ENGINES` entry, its packaging steps in `build.sh`, and a shell that hosts it;
layer 3 stays as it is.

## Share to Harrbor (Android, kit 2.18.24)

Share pictures (one or many) or a link from any app to **Harrbor**: a small sheet asks *Send to Immich* or
*Process (upscale with Topaz)* and an album, and Foto Scale does the rest. Set up once: open Foto Scale in Harrbor,
**Devices > Connect Harrbor** (it loads `harrbor:fotoscale?address=https://...&token=fs_...`; Harrbor only accepts
a Foto Scale on this dashboard's own addresses, over https, and asks before saving it).
- `ShareActivity.java`: the sheet. It copies the pictures into Harrbor's own storage first (the sharing app's
  permission ends when the sheet closes); links go as links (Foto Scale fetches X and Pixiv originals itself).
- `ShareService.java`: sends in the background (foreground service, type dataSync), one at a time; the waiting
  list is `files/share/queue.jsonl` (saved whole or not at all), so nothing is lost when Android stops Harrbor.
  Busy or unreachable: three more tries (2, 6, 15 s), then a notification with **Retry**. Wrong token or address:
  kept until Harrbor is connected again. Refused by Foto Scale (too large, album gone): dropped, with the reason.
- kit 2.18.25: each picture then has a notification of its own that follows it through Foto Scale (preview, progress
  bar, Topaz's percent, finished or failed): `ShareService` keeps followed pictures in the same list with Foto
  Scale's job number and asks `/api/ext/jobs?ids=...` (previews from `/api/ext/jobs/<id>/thumb` for links).
- `ShareCore.java`: everything that does not need Android (tested by `rtest/test_harrbor_share.py` against a fake
  and the real Foto Scale).

## On the server

- `python3 /opt/server-kit/lib/harrbor.py state|build android|windows|all|check|settings '{...}'`
- Builder: Docker image `harrbor-builder` (`builder/Dockerfile`: JDK 21, Android SDK tools, Gradle, NSIS,
  7-Zip, rsvg, icoutils) plus the `harrbor-gradle` volume; kept between builds.
- Output and state: `/var/lib/server-kit/harrbor/` (`feed.json`, `state.json`, `log.txt`, `work/out/`).
- Signing key (Android): `/root/.server-kit/harrbor/` (made at the first build). Never in any download.
  **Keep a copy**: Android only installs updates signed with the same key.
- Automatic rebuilds: `/etc/cron.d/harrbor` runs `harrbor.py check` every 6 hours: a new Firefox release or
  a kit that changed `harrbor/` starts a rebuild (Studio > Apps can switch this off).
- Public addresses (the apps need them without a login): `/studio/harrbor/feed.json` and
  `/studio/harrbor/files/<versioned file>`.

## Versions

Harrbor's version is the kit's version plus a build number (`2.13.0-4`); the build number only goes up
(Android needs that) and is shared by both apps. The feed carries the dashboard's address, so a domain
move reaches installed apps on their own.

## Known rough edges

- Windows: Mozilla has no official embedding library there, so Harrbor runs its own copy of Firefox with a
  private profile and the toolbars hidden. Back and forward are Alt+Left / Alt+Right; links to other
  websites open inside Harrbor. The installer is not code-signed, so Windows SmartScreen asks once.
- Android: 64-bit phones only (keeps the app about 60 MB smaller).
