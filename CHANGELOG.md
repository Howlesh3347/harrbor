# Changelog

Newest first. Add a line for every change, and run `tools/set-version.py <version>` (kit and Studio share one version).
Each heading is `## <version> — <date> — <short description>`: Studio's Updates tab shows that description
for every kit installed (history and saved versions), so keep it short.

## 2.38.1 — 2026-12-13 — Fix pill Close/Home black screen, Immich Upscale UI visibility, Foto Scale worker button & multi-crypto tracking
- **Window Manager Home & Close Fix (`studio.js`, `tests/test_local_first.js`):** Stopped `wmHomeClick()` and `wmClose()` from calling `history.back()` into child iframe history; clicking **Home** or closing the last open app (`×`) on Desktop or Android now clears `studioWin` history state via `replaceState` and immediately hides the app overlay (eliminating stuck black screens and returning to the dashboard instead of the last viewed image).
- **Immich Upscale / Compress / Compare Toolbar & Menu (`immich-extras.{js,css}`, `tests/test_immich_extras.py`):** Mounted Upscale, Compress WebP, and Compare inline inside Immich's `[data-testid="asset-viewer-navbar-actions"]` top toolbar, injected matching actions into Immich's `...` dropdown menu, added `#immich-asset-viewer` DOM fallback ID detection + periodic route polling, and raised z-index layers above `z-10000`.
- **Foto Scale Settings (`foto-scale/`):** Added **Start PC Worker** button and live worker status badge directly inside the **Output & worker** settings card.
- **Multi-Crypto Portfolio Tracking (`portfolio/`, `wealthfolio-extras.js`):** Added configurable **Crypto Watchlist** (`crypto_tickers`, default `BTC`; add `ETH`, `SOL`, `BNB`, `XRP`, etc.) across Binance/CoinGecko/Kraken feeds, drawdown radar, news matching, and Wealthfolio Custom Provider endpoints.

## 2.38.0 — 2026-12-12 — Wealthfolio portfolio tracker, PKR action planner, dip radar & live news
- **Wealthfolio + Harrbor Portfolio Companion (`portfolio/`, `steps/2-custom/47-portfolio.sh`):** Deployed Wealthfolio from Umbrel App Store paired with a modular Python/FastAPI companion (`harrbor-portfolio:local`, internal `8095`) and read-only SQLite sync (`wealthfolio_sync.py`).
- **Unified In-App Workspace (`umbrel-studio/app_router.py`, `wealthfolio-extras.{js,css}`):** Injected a single **Strategy & Alerts** workspace inside Wealthfolio (`/__studio_router/portfolio/*` session-guarded proxy) featuring the PKR **Action Planner** (80/20 split & Rebalance-Weighted modes), **Dip Radar** (rolling 90-day high + 52w reference, Tier 1/2 triggers & cooldowns), **News & Brief** (official PSX DPS filings + Business Recorder/Dawn/Google News/Cointelegraph RSS + deterministic suggestions), full **Settings**, and **System Health** watchdog.
- **Resilient Feeds, Watchdog, Backups & Tests (`offsite.py`, `tests/test_portfolio.py`):** Added multi-source PSX/KSE-100/BTC/Gold-PKR adapters with sanity guards, Wealthfolio Custom Market Data endpoints (`/api/market/latest|history/{symbol}`), optional Telegram bot commands, nightly Hetzner `restic` SQLite `.backup()` snapshots (`portfolio.db` + Wealthfolio `app.db`), and comprehensive `pytest` + contract tests (10/10 suites passing).

## 2.37.3 — 2026-12-11 — UI copy polish across Studio, Foto Scale, Immich, Worker & Android
- **Neutral, product-grade UI copy (`studio.js`, `foto-scale`, `immich-extras.js`, `worker.py`, `ShareActivity.java`):** Removed personal assistant references and internal jargon in Studio Settings, diagnostics, and update dialogs; removed the obsolete Topaz-Web tab and MP downscaler settings from Foto Scale UI; updated Windows worker tray mode label to `Automatic` / `Assisted`.

## 2.37.2 — 2026-12-11 — Gigapixel Worker transparent icon, startup modes & queue-gated start
- **Windows Gigapixel Worker (`gigapixel-worker/worker.py`, `install-windows.ps1`):** Fixed dark/black corners on tray icon via antialiased 256->64 RGBA transparency; added `run_mode` dropdown (`system_startup`, `harrbor_startup`, `foto_scale_only`) synced with Foto Scale and `harrbor-worker://` URI handler; worker now starts only when the upscale queue is non-empty (`--if-queued`) and exits cleanly once idle.
- **Foto Scale & Harrbor Desktop (`foto-scale/`, `harrbor/windows-chromium/main.js`):** Added `worker_run_mode` dropdown in Settings, **Start PC Worker** button on Queue, `GET /api/ext/worker/pending-count`, and `harrbor_startup` launch hook in Harrbor Desktop (`main.js`).

## 2.37.1 — 2026-12-11 — Fix Harrbor 6-hourly automatic rebuild loop
- **Harrbor rebuild fix (`lib/harrbor.py`):** `cmd_build()` now saves `src_hash`, `kit`, and `checked` to `/var/lib/server-kit/harrbor/state.json` after every successful build so `harrbor.py check` no longer triggers spurious 6-hourly rebuilds when nothing changed (`test_build_records_src_hash_and_check_skips_rebuild`).

## 2.37.0 — 2026-12-10 — Foto Scale Send-to-Immich rework, Gigapixel PC worker & Immich stack comparison slider
- **Reworked Foto Scale (`foto-scale/`, `steps/2-custom/46-foto-scale.sh`):** Simplified browser extension & Android Share sheet to direct **Send to Immich** (removing pre-downscaling / MP limit). Added persistent `upscale_jobs` / `workers` SQLite tables, Immich API endpoints (`/api/upscale/*`), and authenticated PC worker endpoints (`/api/ext/worker/*`) with WebP q90 conversion and automatic `stack_on_top` stacking.
- **Immich Native UI (`umbrel-studio/static/immich-extras.{js,css}`, `app_router.py`):** Added **Compress WebP** (`POST /api/upscale/compress`, server-side WebP conversion with configurable quality `50–100` defaulting to `90` and optional stacking) alongside Injected **Upscale** button/modal (single photo + multi-select batch, defaulting to `Wonder 4 · 6x`, live floating queue pill) and original/maximum-resolution **Stack Comparison Slider** (draggable before/after split, synchronized zoom & pan, stack picker & swap) via `app_router.py` (`/__studio_router/upscale/*` session-guarded proxy).
- **Windows PC Gigapixel Worker (`gigapixel-worker/`):** System-tray + Startup daemon connecting `D:\Programs\Topaz Gigapixel\Topaz Gigapixel.exe` (`auto` UIA + `assisted` toast fallback, up to 2 concurrent cloud jobs) with output folder watching, local WebP q90 conversion, retry/backoff upload, and cleanup (`install-windows.ps1`, `build-exe.ps1`).
- **Tests & Secret Hygiene:** Added `tests/test_foto_scale_upscale.py`, `tests/test_immich_extras.py`, and `tests/test_no_secrets.py`; 9/9 test suites passing.

## 2.36.0 — 2026-12-10 — Remove legacy Server rebuild kit; Harrbor Setup for Windows only
- **Removed legacy `Server rebuild kit`:** Removed `GET /studio/api/installers`, `build_installers()`, and the Backup/Help/Search UI entries for the old zip rebuild kit (`studio.js`, `server.py`, `steps/2-custom/17-update-guard.sh`).
- **One rebuild installer (`Harrbor Setup for Windows`):** `GET /studio/api/setup-exe` builds `Harrbor-Setup-<version>.exe` from `/opt/server-kit` (including all 22 modules, Studio, Supercharge, Harrbor bundles, and regression tests) and prunes superseded `.exe` builds in `/opt/server-kit-builds/`.
- **Tests:** Added regression assertions in `tests/test_harrbor_shell.js` ensuring legacy `/studio/api/installers` stays removed and `/studio/api/setup-exe` remains active.

## 2.35.0 — 2026-12-10 — Harrbor apps carry the dashboard, Immich and Foto Scale built in
- **Built-in UI bundle ("Local-First Ships"):** Windows and Android Chromium builds now bundle the dashboard UI (`umbrel:/opt/umbreld/ui` excluding `onboarding/` and `whats-new/`), Studio files/media/app-icons, **Immich**, and **Foto Scale** inside the app as deduplicated SHA-16 blobs (`bundle/bundle.json` + `bundle/f/<h>`), excluding Nextcloud and ONLYOFFICE.
- **Zero-latency protocol & WebView interception:** Windows Electron (`bundle.js`, `main.js` `protocol.handle("https")` + `net.fetch(..., {bypassCustomProtocolHandlers:true})`) and Android WebView (`Bundle.java` `shouldInterceptRequest` + `ServiceWorkerController`) serve content-hashed immutable assets directly from local disk/APK assets, Studio `?v=` assets when matching `studio_v`, and mutable assets whenever unchanged vs. the server.
- **Live manifest & automatic rebuild trigger:** `GET /studio/harrbor/bundle.json` (`server.py` + `lib/harrbor.py bundle-manifest`) serves `bundle-live.json` (mutable hashes only, regenerated in the background every 15 minutes); `harrbor.py check` triggers rebuilds when dashboard or app shell files change.
- **Offline HTML fallback & kill switch:** HTML navigation requests fall back to the bundled app/dashboard root when offline or unreachable; `hbPrefetch` skips redundant service-worker prefetch when `HarrborBundle/` is active; creating `%LOCALAPPDATA%\Harrbor\no-bundle.txt` disables built-in interception on Windows.
- **Tests:** Added `tests/test_harrbor_bundle.py` and `tests/test_harrbor_shell.js`; `tests/run.sh` now archives `harrbor` alongside `umbrel-studio` and `tests` (6 suites total).

## 2.34.0 — 2026-12-10 — Local-first dashboard, instant dial & menus, offline mode, MCP 2026-07-28
- **Instant Local-First ("Ships") dashboard & opening animation:** `#studio-intro` renders at `0 ms` from cached config (`umbrel-studio-config`) and never swaps mid-play; updated intro styles save silently in the background for the next launch.
- **0 ms App Dial & background arc reflow:** `dialOpen()` renders synchronously from `umbrel-studio-dial-apps`, prefetches on load and dock `pointerdown`/`touchstart`, fades new/removed icons while reflowing rings smoothly (`is-reflowing`, `is-entering`, `is-leaving`), and cleans up stale icons if uninstalled remotely.
- **Virtual tRPC WebSocket cache & graceful diffs:** `VirtualTrpcSocket` replays cached Umbrel tRPC queries at `0 ms` (`umbrel-studio-trpc-cache`) across Settings, Files, Photos, App Store, Machines, MCP, and Live Usage, skips stale replay on live telemetry within 4 s (`TRPC_TELEMETRY`), uses synthetic `focus` resync so WebSocket subscriptions stay open, and plays an underline-drop morph if the welcome greeting name changes.
- **Instant Studio menus & offline mode:** Updates, Tested versions, Restore points, Backup, Off-site, Supercharge + Activity, Harrbor Apps, and Speed Test results render synchronously from `umbrel-studio-cache-*` with smooth row enter/leave diffs, persistent `#studio-offline-pill` when offline, and `"Needs a connection"` guards for remote app launches/mutations.
- **Service Worker & same-origin app icons:** Added `GET /studio/api/app-icon/<id>` server cache (`server.py`, `data/app-icons/`), slimmed Harrbor prefetch manifest (excluding `onboarding/` and `whats-new/`), and updated `sw.js` (`/generated-tabler-icons/`, `/studio/api/app-icon/`, `/trpc/system.status`, `>= 7 day` stale offline fallback).
- **Speed Test "Time until visible":** Added `menu_visible_ms` and `dial_ms` metrics alongside smoothness FPS.
- **Supercharge MCP `2026-07-28` & in-codebase tests:** Updated `_ping_headers` in `supercharge.py`, fixed file handle warnings in `ai_console.py`, and added unified `/opt/server-kit/tests/run.sh` (`test_modules.sh`, `test_supercharge.py`, `test_updateguard.py`, `test_local_first.js`).

## 2.33.0 — 2026-12-08 — Engine choice for Harrbor, speed test, guide for any AI
- **Studio > Apps > Engine: Firefox (Gecko) or Chromium.** The next build uses it; installed apps update to it
  like any other update. Windows bundles Chromium through Electron (harrbor/windows-chromium: main.js, preload.js
  draws the same slide-down translucent bar inside the page so it blurs the dashboard; launcher.nsi). Android uses
  the phone's own Chromium, Android System WebView (harrbor/android-chromium/MainActivity.java), because no maintained
  library bundles Chromium inside an app the way GeckoView does. Both keep Harrbor's features: Studio's Update and
  notification hooks, other sites outside, downloads (blob: ones too on Android), file picking, notices (a small
  bridge on Android, as WebView has no web notifications), back closing panels first, its own profile and cache
  size. The 6-hourly check rebuilds when the engine setting changes or the engine has a new release.
- **Speed test** (Apps > Speed test > Run / Results), in any Harrbor or browser: 4 full dashboard loads (median of the
  repeat visits: dashboard ready, first and largest paint, page parsed), Studio's panel animation, a glass-cards
  animation like the dashboard's (frames per second, slow frames, worst frame) and building a large page. Results are
  kept on the server (the last 40) and shown side by side per engine and device.
- **Supercharge > Guide for any AI > Download**: one Markdown document (made fresh) that explains the whole setup to
  any AI: the setup in one page, this server's live state (versions, modules, jobs, backups, Harrbor, Supercharge
  tools), the owner's working rules, Studio's API, how an AI connects, then the full technical handover and developer
  notes. Anything shaped like a password, token or key is taken out.
- New module "harrbor" (steps/2-custom/18-harrbor.sh): checks both engines' files and reports the chosen engine and
  whether the apps still need a build to switch.
- Windows scripts (updater, notifications, installer) recognise both engines' processes.
- Tests: rtest/test_harrbor_engine.py (new, 53), test_ai.py (+12), settings_test.js (+3), test_modules.sh (+7).

## 2.32.0 — 2026-12-08 — Server Backups folder removed completely
- The Server Backups folder is gone, not just retired: `lib/vault.py`, Studio's folder row, its Retire button, the
  `/studio/api/vault` endpoints, the calls that refreshed it (Studio backups, kit uploads, installer downloads, saved
  versions, Harrbor builds, updates), the extra copies it kept (`/var/lib/server-kit/kits`, `installers`), its timer
  job and the help entry. The off-site backup holds everything it held.
- Module "offsite" removes what older kits left on a server: the job, cron line, state files, kept kits and
  installers, and the folder in Files (the folder only once an off-site backup has finished).
- Tests: test_modules.sh (+3, the cleanup), settings_test.js (Server Backups gone, its API answers 404); test_vault.sh
  and vt_test.js removed with the folder.

## 2.31.0 — 2026-12-08 — Server Backups folder retired; signing key download
- **Server Backups folder: Retire.** The off-site backup now keeps everything the folder held (encrypted, every
  night), so Harrbor backups > Server Backups folder has a **Retire** button once an off-site backup has finished. It
  removes the folder from Files (where anyone with the dashboard login could read Keys and Secrets) and its 6-hourly
  job; from then on nothing brings it back (Studio, Harrbor builds and updates call a sync that does nothing). The
  server's own copies stay where they are. `vault.py retire` / `vault.py unretire` (brings it back).
- **Android signing key: Download.** Apps > Android signing key > Download: a zip with the key store, its password
  and a README (where the files go on a new server). Needs your PIN (the Supercharge one) every time, with the same
  tries and 15-minute lock; every attempt is in Activity.
- Help ("Your files: what is what") lists the off-site backup and the signing key instead of the folder.
- Module "offsite" also reports whether the Server Backups folder is retired (or can be).
- Tests: rtest/test_vault.sh (new, 12), test_ai.py (+9), settings_test.js (+4), test_modules.sh (+1).

## 2.30.0 — 2026-12-08 — Off-site backup to a Hetzner Storage Box
- **Hetzner Storage Box (SFTP)** for the off-site backup, next to Object Storage (S3). A BX11 is 1 TB flat ($4/month)
  with unlimited traffic, so restores cost nothing extra. Harrbor backups > Off-site now starts with a choice: Storage
  Box (first) or Object Storage (S3).
- Storage Box: server address, username and the box's password. The box password is used once, to put the server's
  own SSH key on the box (Hetzner's `install-ssh-key`, password passed to ssh through SSH_ASKPASS from memory: never on a
  command line or in a file) and is not saved. From then on restic reaches the box only with that key, on port 23,
  with its own known_hosts and BatchMode (never a password prompt). Reconnecting later needs no box password.
- Clear messages for the usual mistakes: wrong address or username, wrong box password, box not reachable (SSH support
  or External reachability off), a box that already holds backups made with another password.
- New module "offsite" (steps/2-custom/19-offsite.sh): installs restic and the SSH client if missing and says whether
  the off-site backup is connected.
- Tests: test_offsite.sh (+16, with stand-ins for ssh and ssh-keygen), settings_test.js (+5), test_modules.sh (+7).

## 2.29.0 — 2026-12-07 — Version lock and update guard (phase 6)
- **Update guard.** UmbrelOS was already locked (pinned by fingerprint; Umbrel refuses OS updates inside Docker) and
  Ubuntu's automatic updates don't touch Docker. App updates were the way around the lock:
  - Umbrel's own Update buttons (App Store, the app's page, Update all) now ask first: from → to, whether that version
    was tested with the kit; on Update the kit's guarded update runs (restore point, update, health check). Studio holds
    Umbrel's `apps.update` message and answers its page itself, so the buttons never hang.
  - AI agents' `update_app` (Umbrel's MCP) goes through the same guard while Supercharge is on, and is refused with the
    reason while it's off (Umbrel's app permissions are never skipped).
  - `apps.update` sent straight to Umbrel's HTTP API is refused by the app router.
- **Version lock.** Settings > Software update > More > **Tested versions**: UmbrelOS, every app and Docker against
  versions.lock (tested / not tested / not in the lock). A guarded update that ends with the app running records the
  new version as tested. `maintenance.py lock [--text]`, `maintenance.py guard <app>`; Studio's rebuild kit now also
  writes DOCKER_VERSION.
- versions.lock refreshed to the versions running on Talha's server (cloudflared 2026.11.2, Foto Scale 0.2.6, Docker 29.10.1).
- New module "updateguard" (steps/2-custom/17-update-guard.sh): checks the guard is in place, records Docker in a lock
  that lacks it, prints the lock status.
- Tests: rtest/test_updateguard.py (new), test_supercharge.py (+8), settings_test.js (+5), test_modules.sh (+7).

## 2.28.0 — 2026-12-07 — Supercharge upgrades: HTTP file transfer and patches
Talha's rule: when an AI hits a limit of the MCP connection, the limit is fixed in Supercharge so it doesn't happen again.
- Limit: files only travelled as text inside tool results (base64 in 256 KB parts), so a 1 MB program or kit could not
  be moved sensibly. Fix: `GET /mcp/server/download?path=` and `POST /mcp/server/upload?path=&mode=` on the dashboard's
  /mcp address, any file on the server, same token as the MCP connection (Umbrel checks it), only while Supercharge is
  on; uploads land atomically and answer with their sha256. Every transfer is in Activity.
- Limit: changing files meant writing a base64 file and running base64/gunzip/patch by hand. Fix: `server_apply_patch`
  (a unified diff, all or nothing after a dry run, no .orig/.rej left), and `server_write_file` can append in parts,
  takes gzip+base64 and answers with size and sha256.
- server_status and the connection's instructions tell agents about the transfer addresses.
- Limit found while delivering Harrbor Setup.exe: an AI's browser can't always save a download to your disk. Fix on the
  dashboard side: Harrbor backups > Rebuild on a new server > **Harrbor Setup for Windows** > Download (built once per
  kit version, kept in /opt/server-kit-builds; `GET /studio/api/setup-exe`, signed in only).
- Tests: rtest/test_supercharge.py (+16: patches, parts, HTTP upload/download, their refusals and Activity),
  rtest/test_setup_exe.py (new), settings_test.js (the new row and its error).

## 2.27.0 — 2026-12-07 — Setup wizard and Harrbor Setup.exe (phase 5)
- **Harrbor Setup.exe** (setup-windows/, built on a server with `bash setup-windows/build.sh`): one Windows file that
  sets up a server. It asks for the IP, opens one window where you type the server's root password into Windows' own
  ssh (the program never sees it), copies the kit over that connection and opens the Setup wizard in your browser
  through it. A reinstalled server is recognised and only trusted again after you confirm.
- **Setup wizard** (lib/wizard.py, wizard/index.html; `bash setup.sh wizard`): the installers as a page. Server
  settings (checked like the terminal questions), the Cloudflare token (checked with Cloudflare first), modules as
  cards with their state (ticking one ticks what it needs), your Umbrel name and password (straight to Umbrel, never
  saved or logged), then the install with progress per module and the full log. Listens only on the server's own
  127.0.0.1, with a one-time key; refuses other host names and form posts from other sites.
- setup.sh: `settings-json`, `settings-set KEY=value...`, `cloudflare-token-set` (token on stdin) - the same checks
  without questions; `modules --json` now lists each module's needs.
- Tests: rtest/test_wizard.py (API, safety, the real setup.sh commands, the page in Chrome),
  rtest/test_setup_windows.sh (launcher rules, the build and what goes in the exe).

## 2.26.0 — 2026-12-07 — One AI access: Umbrel's AI agents, supercharged with your PIN
- AI agents have one way in: Umbrel's own MCP connection (Settings > AI agents). The separate access key and the
  "instructions for an AI" are gone; the console's web addresses now answer only the signed-in owner.
- Supercharge (in the AI agents window, was Full server access) is the PIN switch with a timer. While it is on, the
  same MCP connection also offers root tools for the whole server: server_run (commands, background jobs),
  server_job, server_job_stop, server_read_file, server_write_file, server_status. Off, they answer that
  Supercharge is off and do nothing. The app router adds them to Umbrel's tool list and answers them itself, only
  for an agent whose token Umbrel accepts (new file umbrel-studio/supercharge.py).
- Supercharge part "Terminal opens the server's shell" (off by default): while Supercharge is on, Umbrel's own
  Terminal becomes a root shell on the server itself, after Umbrel has checked its sign-in; it closes when
  Supercharge ends. App terminals stay Umbrel's.
- Everything done through it lands in the Activity list (who: AI agent (Umbrel MCP), Terminal).
- Umbrel tells agents to use http://<domain>/mcp (it only sees the router's plain http); the router now gives
  them https:// addresses, so a token is never sent unencrypted.
- The message Umbrel's AI agents window gives you to paste into an AI (and its address everywhere on that page)
  now says https://<domain>/mcp: Umbrel writes http:// whatever the page is; Studio fixes it on screen and in
  what you copy.
- New module "supercharge" (steps/2-custom/15-supercharge.sh, Setup wizard group Advanced, needs studio): checks
  the parts are in place and the router loaded them, and puts lost files back.

## 2.25.0 — 2026-12-07 — Settings tidied: unused Umbrel settings hidden, one Backups window, Your look in Appearance
- Umbrel's settings that do nothing on this server are hidden: Wallpaper (Appearance replaces it), File sharing,
  Migration Assistant, Wi-Fi, and in Advanced settings the Beta Program, Network, Thunderbolt and Remote Tor access.
  Settings search still finds them, and Speed and diagnostics > Show all of Umbrel's settings brings them all back.
- Harrbor backups is one window: the Hetzner off-site backup, then Rebuild on a new server (rebuild kit, Server
  Backups folder until Hetzner replaces it). No more mode cards or disk donut; restore points are in All updates.
- Appearance > Your look: Export look (one file), Import look, Undo and Restore everything to Umbrel. The saved
  backups list is gone from here (the server still keeps a daily copy; Harrbor classic still shows it).
- Appearance: the App windows sliders only show when Window background is Umbrel's blur; "Fast (no blur)" is gone
  from the ready-made looks, and Umbrel original, Clear glass, Frosted and Midnight now set Window background too;
  the dial's ring spacing, button spacing and button position are folded under Fine-tune.
- The opening animation moved to Harrbor Apps (it follows the app icon chosen there).
- Harrbor classic left the Settings list: it's in Speed and diagnostics > Troubleshooting with the ?studio=off tip
  (search still finds it).

## 2.24.1 — 2026-12-07 — Dial button in the ring's design, Lighter effects folded in
- The dial button now has the ring's own design: its dark glass and fine edge line, no lighter fill.
- Lighter effects is no longer a separate setting in Speed and diagnostics: Window background decides the windows
  everywhere, and phones always get the light version (no live blur on the dock, menus and App Store glows) unless
  Umbrel's own blur is chosen.
- The notifications setting describes Umbrel's toasts (top right) instead of the old cards.

## 2.24.0 — 2026-12-07 — Off-site backups to Hetzner, notices as Umbrel's toasts
- Off-site backups (new, lib/offsite.py): the whole server, encrypted, to a Hetzner Object Storage bucket every night
  at 03:17 with restic. Saved: every app's data, Files, Umbrel's settings and database, Studio, the kit's state and
  secrets. Databases (Postgres, MariaDB/MySQL, found by image) are dumped first so the copy is consistent; their raw
  folders, Immich's model cache and Redis are left out. Only changes upload. Keeps 7 daily, 4 weekly, 6 monthly; a
  monthly check reads part of the data back. Without your backup password nobody can open it.
- Umbrel's Backups row: Set up gets "Hetzner (off-site)", Restore gets "From Hetzner (off-site)". Both open Harrbor
  backups on its new fourth choice, Off-site: connect (endpoint, bucket, keys, password; they go to the server only),
  then the status card with Back up now, the versions as a timeline, and Restore, which copies the parts you tick
  into Files > Home > Restored from backup (nothing on the server is overwritten). Whole-app and whole-server
  restore come with the new-server setup.
- A failed off-site backup, or none for two nights, shows as a notice.
- Harrbor's notices are now Umbrel's own toasts (its corner, look, colours and "View"), found in Umbrel's code by
  shape, so they survive Umbrel's renamed files; the old cards only come back if Umbrel ever stops offering them.
  Closing a toast = later (a day); View opens the matching Harrbor window (AI Access opens Umbrel's AI agents).
- The dial button now looks like the dial's other buttons (dark glass, soft white edge, white symbol), and the space
  round it is clear again, as before.

## 2.23.1 — 2026-12-07 — One Backups row, one updates row, Harrbor Apps moved
- No more double rows: Harrbor backups is now a "More backups" button on Umbrel's own Backups row, and Harrbor
  updates is an "All updates" button on the umbrelOS row (both with the gold outline). They open the same windows.
  When a search hides Umbrel's row, Harrbor backups still shows as a row of its own, also when the search matches
  no Umbrel setting at all (Umbrel's "No settings found" line hides then). The buttons also work when Umbrel draws
  those rows as plain rows with just an arrow (no Set up / Check for update buttons), without opening Umbrel's page.
- "Harrbor apps and updates" is now "Harrbor Apps (Desktop / Android)" and sits under the umbrelOS row in System.
- Switches in Harrbor's windows have Umbrel's size again (the knob ran off the end).
- AI agents window: a little room between the Full server access description and its card, as in Umbrel's sections.

## 2.23.0 — 2026-12-07 — New window designs for every Harrbor window
- AI agents window: Full server access is now one card in the same style as Umbrel's Permissions, lined up with it:
  a switch (turning it on asks for the PIN and how long), Turns off at, Access key, Instructions for an AI, PIN and
  Server commands as rows. Activity opens in its own window, like Manage tokens.
- Harrbor apps and updates: Windows and Android as two tiles side by side (version, size, Download); building and
  settings as grouped lists; the build log opens in its own window and follows a running build.
- Harrbor updates: one status card on top in the shape of Umbrel's umbrelOS row (green dot, Check for updates),
  then Ubuntu and Docker, umbrelOS, apps and the Harrbor kit as rows with a status dot. Update history and Saved
  versions open in their own windows.
- Harrbor backups: Storage-Manager style. Three cards at the top (Studio backups, Restore points, New server) with
  the chosen one in teal, a donut of the server disk with the space the backups take, and only the chosen part below.
- Appearance: big title on top without the side column, a small icon chip on each section, the transparency
  sliders in one card, and themes chosen by clicking their picture (teal ring on the one in use, no Apply buttons).
- Speed and diagnostics: the last network test as three tiles (latency, download, upload).

## 2.22.5 — 2026-12-07 — Outlined icons, rows in their right category, dial centre
- Settings icons: a white symbol with no tile behind it, outlined in gold for Harrbor's rows and with a soft white
  line for Umbrel's. (Umbrel shades its icon tiles from bright to near black down each group; that is why some
  looked different.)
- The category tabs (Account, Storage, System, Troubleshoot) show only that category's Harrbor rows, inside the
  same light card as Umbrel's. Before, rows from other categories piled up under System without the card.
- Search results keep every Harrbor row inside a card too.
- Harrbor updates sits right after the umbrelOS row again (Umbrel renamed "Software update").
- The dial: the round space around the button is filled with the same dark glass as the rest of the dial.

## 2.22.4 — 2026-12-07 — One dark, readable look for every window and the dial
- Every window now looks the same: Umbrel's Settings, Storage Manager, App settings, Troubleshoot, Files and
  App Store, Harrbor's windows and Harrbor classic. Each window is one dark tile (93 %, and 97 % for a window that
  opens on top of another, so nothing shows through), and the page around it gets the same 50 % shade everywhere.
- The blocky background is gone: it came from Umbrel's small 480 px wallpaper copy, which only looks right blurred.
  Window background "Dark, no blur" now hides that copy (your sharp wallpaper shows behind instead), and
  "Dark + soft blur" keeps Umbrel's blurred copy behind the same dark tiles. Neither uses "blur behind" layers, so
  scrolling costs almost nothing.
- Storage Manager and other dialogs no longer let the Settings window show through them.
- The dial uses the same dark glass, without blur.

## 2.22.3 — 2026-12-06 — Window background choice in Appearance
- Appearance > Window background: choose how every window (Umbrel's Settings, Storage Manager, App settings,
  Troubleshoot, Files... and Harrbor's, Harrbor classic included) sits on the page:
  - Dark, no blur (default): a dark tint over your wallpaper, no blur at all. The smoothest and lightest.
  - Dark + light blur: the wallpaper picture is blurred once behind a dark tint; nothing is re-blurred while you scroll.
  - Umbrel's blur: Umbrel's own frosted glass, unchanged (three blur layers, the heaviest).
  2.22.2 had only removed one of Umbrel's blur layers, so most Umbrel windows still blurred.
- Without blur, the wallpaper is no longer zoomed to 125 % (that zoom made it look blocky).
- Harrbor updates: the status dot and the title line up again in the three tiles.

## 2.22.2 — 2026-12-06 — Plain dark windows, AI window fixed
- No more blurred backgrounds: every window, Umbrel's own (Settings, App Store...) and Harrbor's, now sits on the same
  plain dark tint over the page, with no blur and no picture. The blurred copies made by 2.22 and 2.22.1 are deleted
  by themselves the next time the dashboard opens.
- AI agents window: the Full server access section stays inside Umbrel's own section column (same side margins),
  right before Authorized tokens, even after Umbrel redraws the window (MCP switched on or off). The access key has
  its own line with the buttons under it, and the Activity list has "Click to scroll" like the other lists.

## 2.22.1 — 2026-12-06 — Smoother blurred backgrounds, darker windows, more spacing

- Blurred window backgrounds are now made at 1280 px with a stronger blur (WebP where the browser can, JPEG otherwise), so big screens no longer show blocks or pixelation. Older 480 px copies are remade by themselves the next time the dashboard opens, and the old files are removed.
- Umbrel's own windows and Harrbor's full-screen windows sit on a slightly darker background (Umbrel windows at 78% brightness, Harrbor sheets with a 50% dark layer instead of 35%).
- Harrbor windows have more room: more space above and below the content, between rows and before section headings, and rows sit on a slightly darker tile.

## 2.22.0 — 2026-12-06 — Pre-blurred backgrounds (smoother windows) and layout fixes
- Every wallpaper now gets a pre-blurred copy (480 px, about 20 KB), made once when it is added and quietly for the
  ones you already have. Umbrel's own windows (Settings, App Store...) and Harrbor's big windows show that copy
  instead of blurring the wallpaper live, which kept the graphics chip busy while scrolling. Umbrel's default
  wallpaper (no Studio wallpaper) keeps Umbrel's own blur.
- "App addresses and windows" is now "Harrbor apps and updates".
- Big windows: space and a soft fade between the title and the content, more room at the bottom, the name in the
  side column wraps instead of running off.
- AI agents window: the Full server access section lines up with Umbrel's sections, the access key has its own
  line, and "Activity" uses the uppercase label style.
- Tests: rtest/fit_test.js checks the pre-blurred copy (made, small JPEG, 480 px, used by Umbrel's windows without
  live blur); rtest/settings_test.js 38 checks. Live: all four wallpapers got their copies, Umbrel's windows use them.

## 2.21.0 — 2026-12-06 — Harrbor windows look like Umbrel's own
- Harrbor rows in Settings use Umbrel's own icon tiles; a thin gold outline marks them as Harrbor's.
- Every Harrbor window is redrawn in Umbrel's style: Appearance and App addresses are big windows with Umbrel's
  side column and the round close button under them (like App settings); Harrbor backups is a big window (like
  Storage Manager); Harrbor updates and Speed and diagnostics are centred windows (like Advanced settings).
  Inside: Umbrel's uppercase section labels, cards, buttons, teal switches and category pills. On phones they open
  as Umbrel's bottom sheets, without blur, so scrolling stays smooth.
- AI: the separate "AI root access" row is gone. Full server access (key, PIN, timer, activity) is now a section
  inside Umbrel's own AI agents (MCP) window, between Permissions and Authorized tokens.
- The safe-mode link in every window is replaced by one "Harrbor classic" row at the end of Settings that opens
  the old all-in-one window.
- Tried on the live dashboard: rows and icons, the AI section in Umbrel's AI window. rtest/settings_test.js now
  36 checks (window kinds, close buttons, classic row, the AI section's place and that it is added once).

## 2.20.0 — 2026-12-06 — Studio moves into Umbrel's own Settings
- No separate "Umbrel Studio" row any more. Studio's parts are rows in Umbrel's Settings, each next to the Umbrel
  setting it belongs with, in Umbrel's own style: **Appearance** (under Wallpaper: wallpapers, themes,
  transparency, icons, dock, layout), **App addresses and windows** (under App settings), **Harrbor backups**
  (under Backups), **Harrbor updates** (under Software update), **AI root access** (under AI agents) and
  **Speed and diagnostics** (under Advanced settings). Each opens a dialog with just that part.
- Rows follow Umbrel's Settings search, and find their place again after Umbrel redraws the page. If an Umbrel
  update moves a neighbour, that row waits in a "Harrbor" group at the bottom instead of disappearing.
- Safe mode: the full Studio window is always one click away ("All Harrbor settings (safe mode)" at the bottom of
  every dialog, or harrbor.com/settings#harrbor-safe). It costs nothing until opened.
- Tried on the live dashboard: all six rows in place, search filtering, rows back in order after clearing a search,
  dialogs opening with only their part.
- New rtest/settings_test.js (30 checks) against a copy of Umbrel's real Settings markup: placement, dialogs,
  safe mode, missing and late neighbours, badges in titles, search, and Umbrel reordering its rows.

## 2.19.0 — 2026-12-06 — Every feature is now a module (groundwork for the Setup wizard)
- Nothing changes on the dashboard yet. Behind the scenes every installer step is now a module that knows what it
  needs (other modules, Umbrel apps, settings, the Cloudflare token) and can tell whether it is installed, out of
  date or missing: `bash setup.sh modules` lists them, `--json` is what the coming Setup wizard reads. Steps that
  finish are recorded with the kit version, so later kits can offer "Update available".
- The team office (Nextcloud, ONLYOFFICE, two-factor, document plugins, copy-unlock) moved from installer 1 to
  installer 2 as optional modules; installer 1 is now only the base (Ubuntu, Docker, umbrelOS, account, apps,
  Cloudflare tunnel). A new step installs the team office apps on its own.
- Checked on the live server (read-only): every module's state matched what is really installed.
- New rtest/test_modules.sh (92 checks): every step is a complete module, each state (available, needs an app, a
  setting, a key or another module, installed, update), the JSON the wizard reads, and that finished steps are
  recorded. Every failure says which file and line to fix.

## 2.18.26 — 2026-12-06 — Dashboard no longer stuck on "Loading" in Chrome
- Cloudflare: Encrypted Client Hello (ECH) is switched off on the dashboard and team zones (`cloudflare.py ech`, also
  part of `all`, so setup and rebuilds keep it off). Cloudflare turns it on by default, and some ISPs (the owner's in
  Pakistan) reset new connections that carry it. The dashboard's live connection needs a new one on every try, so
  Chrome and Edge sat on the black "Loading" screen for up to minutes while Firefox and WARP worked. With ECH off, 30
  reloads in a row loaded instantly or in 1–2 seconds. Cost: the site's name is visible to the network during the
  handshake; everything inside stays encrypted.
- New checks in rtest/test_cloudflare.sh: ECH off on both zones (also without --studio), shown in the output, and a
  second run changes nothing.

## 2.18.25 — 2026-12-05 — Share to Harrbor shows each picture's progress
- Harrbor for Android: every shared picture gets a notification of its own with a small preview of the picture (like
  a video's preview: at the side, and large when opened) and a progress bar that follows it all the way through Foto
  Scale: sending (MB), saved to Immich, shrinking, waiting for Topaz, upscaling (Topaz's own percent), saving, finished
  (with the album) or failed (with the reason). Previews are made on the phone; links get theirs from Foto Scale once
  it has fetched the picture. Several pictures: one question to Foto Scale for all of them (every 3 s while one
  moves, 6 s while they wait), followed for up to 3 hours, and nothing is lost if Android stops Harrbor. Needs Foto
  Scale 0.2.6 (older ones: "Sent to Foto Scale" as before).
- New tests in rtest/test_harrbor_share.py (194 checks): what each state shows and that the bar only moves forward,
  the job status and previews against a fake and the real Foto Scale, 40 pictures followed with one question, static
  checks on the notifications (one per picture, preview, bar, hand-over of the running notification, detached at the
  end). Built and linted on the server's builder.

## 2.18.24 — 2026-12-04 — Share pictures to Harrbor on Android
- Harrbor for Android: share pictures (one or many) or a link from any app to Harrbor. A small sheet asks Send to
  Immich or Process (upscale with Topaz) and an album (the last ones are remembered); Foto Scale does the rest.
  Pictures are copied into Harrbor first and sent in the background one at a time, with a progress notification;
  busy or unreachable: three more tries, then a notification with Retry; nothing is lost when Android stops the app.
  Set up once from Foto Scale (0.2.4+) > Devices > Connect Harrbor, inside Harrbor; Harrbor accepts only a Foto
  Scale on this dashboard's own addresses, over https, and asks before saving it.
- Harrbor for Android: back on Android 16 (gesture or button) goes back inside the dashboard again instead of
  leaving Harrbor: Android no longer reports the back gesture the old way to apps that target it (found by
  Android's lint on the server build).
- New tests: rtest/test_harrbor_share.py (149 checks: the share code without Android, against a fake Foto Scale on
  its bad days (busy, cut connections, redirects, slow, 40 MB pictures, 60 uploads in a row, flaky) and against the
  real Foto Scale app; static checks on the Android shell). The Android app was built and linted on the server's
  builder with these changes.

## 2.18.23 — 2026-12-04 — Community app icons in the dial
- The dial (and Studio's Icons list and app windows) showed community apps like Foto Scale without an icon: Studio
  looked for every icon in Umbrel's own gallery. It now uses each app's icon address from Umbrel's app list (kept
  for next time), and Umbrel's gallery only when an app has none or its icon does not load.

## 2.18.22 — 2026-12-04 — Escape goes back in Harrbor
- Harrbor for Windows: Escape goes back one step, like Android's back button, on the dashboard and in every app.
  Only when Escape has nothing else to do: an open dialog, menu, Studio panel or the dial closes first, it never
  fires while you type in a box or in full screen, and pages that use the key themselves (a connected noVNC view)
  keep it. Nothing to go back to: nothing happens. Shift, Ctrl or Alt with Escape, and Harrbor for Android (it has
  its own back button), are left alone. One block in studio.js; the app router adds the same block to app pages.
- New tests: rtest/test_esc_back.py (16 checks in a real browser with Harrbor's user agent).

## 2.18.21 — 2026-12-04 — Harrbor never opens as a plain Firefox
- Harrbor for Windows: since Firefox 154 the engine makes a "Firefox" shortcut in the Start menu by itself. It opened
  the engine without Harrbor.exe, so without Harrbor's profile (tabs, address bar, signed out), and because it carried
  Harrbor's taskbar id, Windows started calling Harrbor "Firefox". The engine no longer makes it (its browser-icon
  feature and Start menu pinning are off), and Harrbor removes any such shortcut at every launch, every 30 minutes,
  on install and uninstall (shortcuts.ps1); a taskbar pin of it is made to open Harrbor.exe instead.
- Windows is no longer asked to reopen the engine after a restart, and if the engine ever starts on another profile
  it opens Harrbor properly and closes before showing a window. The empty placeholder window it flashed is gone.
- New regression tests: rtest/test_harrbor_win.py (51 checks: the built engine settings run in a stand-in engine, the
  wiring of build, launcher, updater, notifications and installer, and the shortcut rule).

## 2.18.20 — 2026-12-04 — Dial answers right after a menu closes
- Checked with real clicks in Chrome: after an app's right-click menu in the dial closed, the page kept ignoring
  clicks for up to 2.5 seconds before Studio freed it, so a quick click on the dial did nothing. It is now freed
  within half a second.

## 2.18.19 — 2026-12-04 — Dial button always clickable; Harrbor asks where to save
- Umbrel's menus and dialogs make the page ignore the mouse while they are open. If one closed without undoing that
  (an app menu opened from the dial for an app Umbrel no longer knew), no click worked, the dial button included.
  Studio now notices the page is still ignoring the mouse with nothing open and makes it clickable again.
- Harrbor for Windows: every download first shows a "Save where?" box in Studio's style, with a tick "Start in the
  last folder I used". Choose where opens the Windows save window there, or in Downloads with the tick off.

## 2.18.18 — 2026-12-03 — Immich downloads no longer leave a stuck loading bar
- App addresses (e.g. immich.<dashboard>): the app router adds a small helper to the app's pages. Downloads that an
  app sends to a new window (Immich's zip downloads of several photos) go to a hidden frame instead. Where new
  windows open in the same page (the Harrbor app) the page was told it was leaving, so Immich's loading bar started
  and never finished although the file downloaded. Scripts, pictures and API answers pass unchanged.
- Includes 2.18.17 (app updates clear after App Store updates; clearer network diagnostics).

## 2.18.17 — 2026-12-03 — App updates clear after App Store updates
- Updates and the "Updates are ready" notice no longer offer an app update that is already installed (updated from
  Umbrel's App Store since the last check); before, it stayed until the next check, up to 6 hours later.
- Network diagnostics: Immich's machine-learning container is listed as stopped on purpose when IMMICH_ML="off",
  not as a fault. The saved log adds a note when the browser itself refuses every live connection and every other
  website (an embedded or locked-down browser), so that is not mistaken for a server problem.

## 2.18.16 — 2026-12-03 — Typed slider values and dock button position
- Every slider's number can be clicked and typed in (Enter to set, Esc to cancel). The value is kept inside the
  slider's range and snapped to its step, and saves like dragging.
- Layout > Dial: Button left / right and Button height move the dock button. When it is raised, the dark area of the
  open dial carries on straight down to the bottom of the screen, so it never ends in mid-air.
- Updates: the Update buttons sit at the bottom of each tile, the same size; an app's name and versions are on their
  own lines instead of squeezed next to its button.

## 2.18.15 — 2026-12-02 — Opening animation follows the latest setting
- The opening animation no longer relies only on the settings saved on the device (an app left in the background
  can hold old ones, which played Beacon instead of the chosen icon's animation). It asks the server as it starts and
  waits for the answer up to half a second before choosing the animation. Still 3 seconds in all.

## 2.18.14 — 2026-12-02 — Windows updates that finish by themselves
- Harrbor for Windows: Update starts the updater through a Windows task ("Harrbor update", made by the installer),
  so it runs in your Windows session apart from Harrbor and keeps going while Harrbor closes. WMI is now only the
  fallback.
- The updater reports each step to the server, and the "Updating Harrbor" card in Harrbor shows the real download
  progress and any error, instead of guessing after 30 seconds. If the updater does not answer, the card offers
  Try again, or saving the installer to Downloads (it now says where it went: the engine saves without asking).
- Dial: the gold ring lines from 2.18.13 are removed. Button spacing and the longer dark area stay.

## 2.18.13 — 2026-12-02 — Taskbar icon, dial edges and button spacing
- Harrbor for Windows: Harrbor's icon now goes inside the engine itself (firefox.exe), which is where Windows takes
  the taskbar and Alt+Tab icon from. The engine ignores the window icon setting from 2.18.10, so the Firefox logo
  stayed. Windows' icon cache is refreshed when Harrbor installs.
- Dial: the dark area reaches 80 px past the bottom of the screen, so its end no longer shows when the dial
  bounces open.
- Dial: gold lines round the button's hole, between the rings and round the edge (Layout > Dial > Gold ring
  lines, on by default).
- Dial: new Button spacing slider, the room between the dock button and the first ring (Ring spacing still sets the
  gap between rings).

## 2.18.12 — 2026-12-02 — Greeting position and the back button
- Layout: the greeting and logo have their own Height and Size, set separately for Menu and Dock style (and for
  desktop and phone). 0% is the top of the screen, 50% the middle. Reset puts them back.
- Arrange preview: tap inside it to edit (gold outline); until then swiping over it scrolls the window. A tap
  outside, Esc or the back button stops editing.
- Phone back button (browser and Harrbor app): first leaves a gold-outlined box, then closes Studio, then goes back
  through Umbrel's pages. On the home screen the first back shows "Press back again to exit"; a second one within
  2 seconds leaves.

## 2.18.11 — 2026-12-02 — Studio on phones
- The search box is gone from Studio's top bar (browser, Windows and Android). On phones the version now sits
  under the "Umbrel Studio" title, so the top bar fits.
- Icon tiles in Layout > Icons are all the same width, and long labels are shortened instead of stretching a
  column.
- Icon pack: on phones the chooser takes the full width and shows the pack name only.
- Opening animation: the Play button wraps under the menu instead of running off the edge.
- Ready-made themes: the "Your wallpaper" label is a small tag in the preview's corner.

## 2.18.10 — 2026-12-02 — Harrbor's own icon on the Windows taskbar
- Harrbor for Windows: the taskbar and Alt+Tab now show Harrbor's icon (the one chosen in Studio > Apps) instead of
  the Firefox logo. The engine only uses a custom window icon when a hidden setting allows it; Harrbor now turns it
  on and also puts the icon in its profile. Takes effect after Build and push update and the app updating.

## 2.18.9 — 2026-12-02 — Opening animation moved to Visuals
- The opening animation settings moved from Optimizations to Visuals (on/off for this device, the animation, Play).
- Choosing an app icon in Apps sets the animation back to Automatic, so it matches the new icon. Pick another
  animation in Visuals afterwards to override it.

## 2.18.8 — 2026-12-02 — Opening animations for each icon
- The opening animation now lasts 3 seconds on every device.
- Each ready-made Harrbor icon has its own opening animation: the pier rises from the water (Original), the light's
  arcs draw out (Beacon), the lamp lights and sweeps (Lighthouse), the anchor drops and swings (Anchor), the needle
  spins to north (Compass), the gold frame draws and the H shines (Gold H), the boat sails in at sunset (Sunset
  sail), the wave rolls in (Wave), the moon waxes over the water (Night harbour), plus your own logo.
- Optimizations > Animation: Automatic plays the one made for the icon chosen in Apps; pick any other to override
  it. Play shows it right away.
- With no apps on the home screen, the logo and greeting sit in the middle of the screen on desktop (phones keep
  the smaller gap from the top).

## 2.18.7 — 2026-12-02 — Ready-made Harrbor icons
- Studio > Apps > App appearance: click the app icon to pick from ready-made Harrbor icons (Original, Beacon,
  Lighthouse, Anchor, Compass, Gold H, Sunset sail, Wave, Night harbour), your own uploaded image, or upload a new
  one. Ready-made icons have their own background, so the Background colour option only shows for your own image.
  The new icon is used by the next Build and push update.

## 2.18.6 — 2026-12-01 — New dashboard address and greeting position
- The dashboard's address is now harrbor.com (setup default, guides and Cloudflare notes). rememberance.space is
  retired.
- When the home screen shows no apps (Dock style with home icons hidden), the logo and greeting sit lower on the
  page instead of hugging the top. They are not centred.

## 2.18.5 — 2026-12-01 — Opening animation and settings sync
- A short opening animation on the dashboard (browser, Windows and Android): golden arcs draw in like a harbour
  light (or your custom logo), then the dashboard opens out from the centre. At least 0.9 s, at most about 3 s,
  ending as soon as the current settings and wallpaper are in. Optimizations > Opening animation turns it off.
- Harrbor for Android: the loading screen from 2.18.4 is gone; the dark start colour matches the opening.
- Settings changed on another device now reach a dashboard that stays open (the Android app keeps running in the
  background): Studio asks the server again when the page comes back into view and every 2 minutes.

## 2.18.4 — 2026-12-01 — Harrbor opening and phone fixes
- Buttons that ask first (Update, Restore, Delete...) now ask in Studio's own box. The Android app shows no browser
  dialogs, so those buttons did nothing there.
- On phones the search is a magnifier; tapping it opens the search over the version tag, and it folds back when
  left empty.
- Harrbor for Android opens with a short animation (the app's own icon, rings going out like a harbour light, and
  a loading bar) until the dashboard is ready with the current wallpaper, instead of a picture of the last
  session with an old wallpaper and buttons that did not respond. Needs Build and push update.

## 2.18.3 — 2026-12-01 — Arrange by drag and drop
- The Arrange preview's wallpaper fills the whole preview (it was squeezed to a strip).
- One "Not shown" line under the preview holds every hidden icon and the apps further round a turning outer ring.
  It grows to more rows when needed. Drag an icon from the line onto the dial or the home screen to show it (onto
  another icon to put it in that place); drag an icon down into the line to hide it.
- Icons moved to the Layout tab, under the preview.

## 2.18.2 — 2026-12-01 — True-to-life Arrange preview
- Layout > Arrange shows a scaled copy of the real screen: your wallpaper, and either the dial (same disc, rings,
  name bubble, tiles and dock button as on the home screen) or the home screen with greeting, logo, app grid and
  Umbrel's dock. Apps further round a turning outer ring sit underneath, ready to drag.
- Changes move smoothly: icons glide to their new place when you reorder, hide, or drag a slider (the preview
  follows the slider live).
- Dropping an icon no longer makes the settings window jump to the top.

## 2.18.1 — 2026-12-01 — Ubuntu updates that would not go away
- Ubuntu updates count only what an update can install now. Packages Ubuntu holds back on purpose (its phased,
  gradual rollout) are shown apart and no longer keep the "Updates are ready" notice up.
- Update Ubuntu also installs packages apt "kept back" because they need a new package (unless something would
  have to be removed), and recounts at the end, so the tile and the notice clear straight away.

## 2.18.0 — 2026-11-30 — Visuals, Layout and a tidier Backup
- Tabs are now Visuals (wallpaper, transparency, icons, themes), Layout, Optimizations, AI Access, Updates, Backup
  and Apps. Themes and Customizations are gone as tabs; old links still open the right place.
- Day and night themes: each theme card has Day and Night buttons; the switch times sit under the themes. Switching
  starts once one theme is Day and one is Night.
- Backup holds everything for recovery: Studio backups, Restore points (moved from Updates) and Rebuild on a new
  server (rebuild kit and the Server Backups folder). Updates only installs, with a link to the restore points.
- Apps: "This device" is one card with its switches.
- Search box at the top of Studio: finds a setting, opens its tab and outlines it.

## 2.17.0 — 2026-11-30 — Simpler settings
- Settings text rewritten: shorter, neutral and in the style of UmbrelOS's own settings.
- Transparency and blur: "Darkness" is now "Transparency"; at 100% the part is hidden completely.
- Layout: Desktop / Phone, then one style at a time: Menu (home screen and Umbrel's dock) or Dock (the dial).
  Choosing a style applies it and shows only its settings. Greeting and logo are shared by both styles, with a
  custom logo image (PNG, transparent). Arrange shows a small copy of the dock or the dial: drag to reorder, click to
  hide or show. The Menu style's dock follows the same order. The separate "Show, hide and arrange" row and the
  dial section are gone (all inside Layout now).
- Icon packs also set the dock button (dial) icon.
- Optimizations: Faster animations and Lighter effects live here now; "Notices" are "Notifications"; the two
  cache rows are one "Clear cache" button.
- Updates: Ubuntu, UmbrelOS and apps side by side; "Saved versions" are "Restore points", with the note about what
  restoring cannot undo next to them.
- Backup: clearer names (Create backup, Restore from a backup file, Server rebuild kit) and the Server Backups
  folder list no longer catches the mouse wheel.
- Apps: downloads sit under Build and push update; new App appearance: the apps' name, icon and icon background
  colour, used by the next build. The "Installed as an app" section is removed.

## 2.16.8 — 2026-11-30 — Round icons everywhere
- Round icons moved to Icons > Round icons and now covers the home screen apps and the dock as well as the dial
  (2.16.7's dial setting carries over).

## 2.16.7 — 2026-11-30 — Round dial icons
- App dial > Round icons: the dial's icons (apps and the dock's buttons) as circles instead of rounded squares.

## 2.16.6 — 2026-11-30 — Instant dial button, themed tooltips
- Back on the home screen (closing Settings and the like) the dial button is there at once and rises into place,
  instead of turning up a moment later: Studio follows Umbrel's page changes as they happen.
- Hovering an icon on the dial shows its name in a small dark box above it.
- Studio's tooltips (settings, dial, windows) are now a dark box in the settings window's colours with a gold
  outline, instead of the browser's plain ones.

## 2.16.5 — 2026-11-29 — Name bubble in the dial
- The dial's inner ring has a rounded name bubble at its top: it shows the name of the icon under the pointer (or
  the app at the top of the turning ring), and the dock's buttons sit either side of it, half on the left, half on
  the right. (Names: "The app at the top"; with "Every icon" or "None" there is no bubble.)

## 2.16.4 — 2026-11-29 — Harrbor notifications
- Harrbor for Windows and Android tell you when a Harrbor update is out: about every 30 minutes, while Harrbor is
  closed, they ask the server and show a notification with Download, Install and Ignore. Download fetches it in the
  background and then offers Install; Install downloads (if needed) and installs it in the background (Windows: no
  window; Harrbor reopens only if it was open); Ignore skips that version. Switch in Apps > This device.
- Harrbor for Windows can now show Studio's notices as Windows notifications while it is closed, like the phone app
  (Apps > This device; a key that can only read the notices).
- Harrbor for Windows shows its own icon and name on the taskbar instead of the engine's (the shortcuts carry
  Harrbor's app id). Install the new Windows build once by hand for this, the notifications and the 30-minute check.
- The app dial: a few icons gather round the top at natural spacing instead of being spread to the ends; every icon
  sits in the middle of its ring with even room on both sides; the lines between the rings and round the edge run
  on down to the bottom of the screen.

## 2.16.3 — 2026-11-29 — Dial and button as one
- The dial is centred on the button: its dark ring runs on down round the button to the bottom of the screen, so
  the button and the dial are one shape; the name of the app at the top sits just above the button.
- The dock's buttons on the dial get a tile behind them, the same size as the app icons.
- With the dial on, the round dock shows only on the home screen (it no longer sits over Settings and other pages).
- The dial button's icon moved to Customizations > Icons, next to the other dock icons (match the dock, Umbrel
  lines, or any pack).

## 2.16.2 — 2026-11-29 — Dial polish
- The dock is a plain round, see-through button (Umbrel's own glass) with the icon in it; the icon no longer spins.
- Opening the dial darkens only the dial's own background, not the screen.
- Umbrel's Search button is hidden while the dial is on (switch in Dock and app dial; Ctrl+K still opens search).
- No more repeating icons: each app shows once. Apps fill the rings from the inside out, shared evenly; only when
  the outer ring has more apps than room does it turn, and it stops at the first and the last app.
- The scroll wheel (and the arrow keys) turn it smoothly, one app per notch, like dragging.
- Tighter spacing and smaller icons by default (80% of home screen icons); new sliders: apps per ring (at most),
  space between rings, icon size, button size.

## 2.16.1 — 2026-11-29 — Everything in the dial
- The dial holds everything: with it on, the dock is one round button. It opens the dock's buttons (Files,
  Photos, App Store, Settings, Live Usage) on the inner ring, which stays still, and your apps on one to three
  rings around them, which turn. The home screen's app icons can be hidden too, for just the wallpaper and the button.
- Hold an icon and drag it to put it somewhere else (the dock's buttons among themselves, apps among apps); hold
  and let go for its menu: Umbrel's own app menu (open, restart, uninstall...), or Open / Hide for the others.
- Customizations > Dock and app dial: one list for everything, with a switch to show or hide each item and arrows
  to move it (for the dial, or for the dock and home screen with the dial off; this replaces "Hide from the home
  screen" in Layout), the order (yours or A to Z), home screen icons, apps shown at once, app rings, icon size,
  button size, names, the tick on phones and the button's icon. The whole dial switches off with one switch.

## 2.16.0 — 2026-11-29 — App dial
- App dial: a round button in the middle of the dock (the dock's icons move aside, half left, half right) opens your
  apps on a half dial above the dock, in one to three rings. Drag it round, scroll or use the arrow keys; after the
  last app it starts again from the first; tap an app to open it as the home screen does. Customizations > App
  dial: on/off, apps shown at once, rings (1-3), icon size (100% = your home screen icons), app names, order,
  a tick when turning on phones, and the button's icon (one per dock icon pack, Umbrel-style lines, or match the dock).
- Layout: a switch to hide Umbrel's Search button on the home screen (computer and phone separately; Ctrl+K still
  opens search).
- Harrbor for Android (next build): the dashboard runs right up to the top of the screen, with the wallpaper under
  the status bar and the navigation bar (Android 11 and newer); their icons turn dark or light to suit it, and
  Studio's own panels start below the status bar.

## 2.15.2 — 2026-11-29 — Harrbor updates you can see
- Harrbor for Windows: pressing Update opens an "Updating Harrbor" window with a progress bar (download, close,
  install, open again); errors show there with a link to the installer. The updater now runs outside Harrbor's
  processes (closing Harrbor can no longer stop it), downloads much faster (Windows PowerShell's progress display
  slowed it to a crawl), and the background check and Update no longer write the same download file. Every step is
  logged to %LOCALAPPDATA%\Harrbor\update.log.
- Harrbor for Android: a progress panel over the dashboard while an update downloads and installs.
- Studio: pressing Update in "Harrbor update ready" shows a panel at once; if no update window has appeared after
  30 seconds it offers the installer to run by hand.

## 2.15.1 — 2026-11-29 — Immich photos kept in Files
- Immich now keeps all its photos (and its nightly database backups) in Files > Home > Immich, linked from the
  app's storage folder (set up on this server), so they survive anything that happens to the app. Studio shows a
  notice if that link is ever missing. Files > Home > Immich > Import is ready for an Immich external library.

## 2.15.0 — 2026-11-29 — Faster start, daily backups, one timer
- Faster start: a device that is signed in answers the dashboard's "are you signed in?" itself (saved for up to
  7 days, checked with the server alongside; signed out elsewhere or login expired: the page reloads to the
  login screen). Studio opens the dashboard's live connection while Umbrel's code is still loading and hands it
  over, already connected (skipped on a device where it keeps failing).
- Wallpapers get screen-sized WebP copies (1600 and 2560 px) made at upload, and once in the background for
  the ones already there; each device loads the smallest copy that is still sharp on its screen (the original
  for 4K screens, or for wide pictures on a phone).
- Cloudflare: Studio's versioned files are kept a year by browsers (immutable), Early Hints on, Email
  Obfuscation off (it rewrote every page), minimum TLS 1.2. Done by the kit install.
- Backups: the server makes one every day when the setup changed; the backup and installer reminders are gone.
- One timer for the kit's background jobs: the seven cron files become job files run by one cron line every
  5 minutes, one after another at low priority (lib/jobs.py; moved over by the kit install).
- Studio: the "Keep a copy on this device" switch is gone (always on; ?studio=off still skips it). Lighter
  effects moved to Customizations, under the blur settings. Optimizations has a Troubleshooting part: clear this
  device's copy, clear Cloudflare's copy (moved from Updates), network diagnostics. Apps: one "Build and push
  update" for both apps; one app on its own under More; phones that get notices, with "Stop phone notices".
- Harrbor for Android (next build): a picture of the last screen at start until the dashboard has drawn
  itself; kept ready in the background (quiet notification); notices as phone notifications while closed
  (every 30 minutes, with its own read-only key); status and navigation bars in the wallpaper's colours; on
  Android 15 and newer the dashboard stays clear of the bars and the keyboard. Switches: Apps > This device.
- Document editor: the Copy unlock keeps its backup outside the app folder (/var/www/html/config), so
  Nextcloud's integrity check no longer reports an extra file.

## 2.14.0 — 2026-11-28 — Deep check: fixes and speed-ups
- Immich's machine learning stays off: Umbrel started its container again after every restart (about 240 MB of
  memory and some CPU) although the kit switched it off. The automatic check (every 15 minutes) stops it again
  while Immich's own setting is off (`maintenance.py` tidy; noted in /var/lib/server-kit/tidy.log).
- Notices answer about 8 times faster (400 ms to about 50 ms on the server): they no longer probe the inside hops
  or ask fail2ban for its count, and the list of apps is kept 30 seconds.
- The Apps tab's state is kept a few seconds (it asked a separate program on every look).
- Studio's service can queue 64 connections instead of 5 (a phone loading many pictures at once).
- The offline copy no longer re-asks the server for Studio's own files on every load when it already has that
  exact version (they carry a fingerprint).
- New notice when the dashboard's live connection keeps failing on a device (the dashboard then only updates on
  reload), with a pointer to the connection test.
- Harrbor: the server keeps only the current and previous build of each app (older ones were kept forever:
  about 200 MB each). Android: when Android closes Harrbor's screen but keeps the app, coming back no longer
  loads the dashboard again. Windows: the engine's background traffic and history writes are switched off (safe
  browsing lists, connectivity checks, studies, add-on and search updates). Both take effect with the next build.
- A new test clicks every button and switch on every tab (computer and phone width) and checks for errors.

## 2.13.9 — 2026-11-28 — Lists scroll only when chosen; Cloudflare notice fix
- Lists and logs inside Studio (saved versions, history, saved backups, AI activity, update and build logs) no
  longer catch the mouse wheel or a swipe: the window keeps scrolling. Click or tap inside one to scroll it alone;
  it gets a gold outline. Click or tap anywhere else, or press Esc, to give scrolling back. A small "Click to
  scroll" ("Tap to scroll" on phones) shows on lists that hold more than fits.
- Fixed: "Cloudflare keeps more files now" came back again and again. The automatic cache check added a rule for
  files Cloudflare skipped (e.g. urbanscape.space/dist/), but the next check saw those files kept, dropped the
  folder from the rule, found them skipped again and re-added them, with a new notice each time. Folders it added
  now stay in the rule while the files are kept (and 30 days after they were last seen).

## 2.13.8 — 2026-11-28 — Phone pass: shorter texts
- Every tab, screen and setting checked on a 390-pixel-wide phone (and again on a computer).
- Shorter explanations everywhere (same meaning, about half the words): Optimizations, AI Access, Updates, Backup,
  Apps, Customizations, the help page and the server commands.
- Phone fixes: the wallpaper Adjust frame fits the screen; saved themes have equal widths with Apply on its own
  line; Day/Night theme pickers get a full line; Keep testing is a row with its switch, its timings below; rows
  with one button keep it at the right; switches and short drop-downs stay beside their text; headings with a
  button put it under the text; the version stays in the header.
- Backups list only what they hold ("3 wallpapers, 2 themes"); the version shows only for a backup made by
  another version. Engine shown as "Firefox 145.0.2".

## 2.13.7 — 2026-11-28 — One version everywhere, list look
- Saved versions, History and diagnostics (Details opens inside the row, the list keeps its place), Saved backups,
  what the Server Backups folder holds, and the server commands use the AI Access > Activity look: a dark box
  that scrolls, compact rows, buttons on the right.
- The version shows at the top of Studio, next to the help button.
- One version for everything: besides Studio, the server, the app router, the AI console and the edge Worker, the
  kit's tools (maintenance.py, harrbor.py, vault.py, cloudflare.py) and the document plugins now carry the kit's
  version too, and Harrbor builds are <version>-<build>. Updates > Umbrel Studio and the installers says every part
  is at the same version, or names the ones that are not. Saved versions show one version ("version 2.13.7"), or
  Studio and kit separately only when they differ.
- Every tab checked at computer and phone widths: buttons and switches stay on the right of their text (long text
  wraps in its half instead of pushing them underneath; phones stack buttons, switches stay beside the text);
  Lighter effects has its own heading; the connection recorder and the log have rows like the rest; the PIN is a
  row with its button; the app colour shows its code; the hidden-apps chips are grouped under Apps and Dock;
  "Test once" no longer breaks onto two lines; dates use one format everywhere (28 Nov 15:02); counts read
  "1 file, 3 themes" instead of "(s)".

## 2.13.6 — 2026-11-28 — Checks for updates by itself
- Studio > Updates checks for updates by itself: every 6 hours, about two minutes after the server starts, and right
  after every update (Ubuntu, UmbrelOS, an app, a kit, going back), so the page always shows what is still waiting.
  These checks change nothing and add no history entries (`maintenance.py auto-check`, cron `server-kit-check`).
  The page says when the last check was automatic and shows "Checking for updates by itself now..." while one runs.
- Saved versions, saved backups and history keep the text in the left half and the buttons in the right half; long
  names wrap inside their half instead of pushing the buttons underneath (phones still stack them).
- History and diagnostics scrolls in its own box and shows all 40 entries kept (older ones were and are removed
  by themselves, so it never grows).

## 2.13.5 — 2026-11-28 — Server Backups folder
- New folder in Umbrel's Files app, **Home > Server Backups**, with everything worth keeping off the server, kept
  current by the server: Studio Backups, Server Installers, Server Kit Uploads (last 5), App Installers (newest Harrbor
  .exe and .apk), Saved Versions (the server setup saved before updates) and Keys and Secrets (Harrbor's Android
  signing key and its password, the Cloudflare API and Tunnel tokens, the server's settings, Studio's router secret).
  Each folder and the top folder have a README saying what is inside and how to use it.
- It updates by itself: when you make, keep or delete a Studio backup, upload a kit (the zip itself is kept, and the
  installers for the new kit version are made when Studio restarts), download installers, finish a Harrbor build, run
  an update, or keep/delete a saved version; and every 6 hours anyway (`lib/vault.py`, cron `server-backups-folder`).
- Studio > Backup shows the folder: when it was last updated, what each part holds, **Update now** and **Open in Files**.
- Files you put in those folders yourself are moved to "Not from the server" instead of being deleted.
- Saved versions no longer include Studio's saved backups (they are kept on their own), so they stay small.

## 2.13.4 — 2026-11-28 — Saved backups
- Studio > Backup keeps your last 10 backups on the server and lists them, newest first, in a box that scrolls.
  Each one shows when it was made, what is inside and its size, with **Restore this**, **Keep** (kept ones are never
  removed automatically), **Download** and **Delete**.
- **Download backup** now also saves the backup on the server; **Save on server only** saves without downloading.
- **Restore from a file** still takes any backup file of your own. Before any restore, your current setup is saved
  as a backup marked "before restoring", so a restore can always be undone from the list.
- Backups live in `/opt/umbrel-studio/data/backups/` (part of Studio's data, so the kit's Studio reinstall keeps them).

## 2.13.3 — 2026-11-28 — Steadier build log
- Studio > Apps: while a build runs, only the log updates (in place); the panel no longer redraws every 4 seconds,
  so no flicker, and the log keeps its scroll position if you scrolled up.
- The build log uses the server's clock throughout (the builder used UTC, so times jumped by the time-zone gap).
- The Windows step says it compresses the engine for 5 to 10 minutes with a quiet log, so it does not look stuck.

## 2.13.2 — 2026-11-28 — Harrbor updates only when you press Update
- **Updates wait for you**: inside Harrbor, Studio checks the server every 30 minutes (and when you come back to the
  app) and shows a "Harrbor update ready" notice (Studio's notices) with the version and size. Nothing installs until
  you press **Update** (Android: installs over itself, data kept) or **Update and restart** (Windows: Harrbor closes,
  installs the new version and opens again in about a minute, data kept). "Later" and "x" work as on other notices.
- Windows downloads a new version in the background at launch (checked, not installed) so Update is quick.
- Studio > Apps: "Build and push update" (per app) and "Build and push both"; the 6-hourly automatic rebuild stays.
- The load is tiny: one request for a file under 1 KB per device every 30 minutes.
- Note: apps built before 2.13.2 still install the first new build the old way (automatically); from then on they
  wait for the button.

## 2.13.1 — 2026-11-28 — Harrbor: slide-down window bar (Windows), edge tab (Android)
- **Windows**: a slim translucent bar slides down when the pointer touches the top edge of the window, with Windows'
  own minimise, maximise and close buttons and a drag strip (double-click maximises; snap layouts on Windows 11).
  It hides again a moment after the pointer leaves. Dark window chrome so the buttons read on the translucent bar.
  Reaches installed apps by the automatic rebuild (or Studio > Apps > Rebuild for Windows).
- **Android (inside Harrbor)**: the floating button, the pill and the top-right "apps open" pill are replaced by a
  small translucent edge tab. Drag it to any edge at any height (it remembers); tap it for a translucent panel with
  home, the open apps, reload and close; it folds away after a few seconds or a tap elsewhere. Android's back
  gesture goes back inside the app, then to the dashboard. Arrives with Studio (reload); no app update needed.
  Browsers keep the current controls.
- `UmbrelStudio.openWindow(id, url)` opens an app window (for shortcuts and tests).

## 2.13.0 — 2026-11-28 — Harrbor apps for Windows and Android (Studio > Apps)
- **Harrbor**: this dashboard as an app of its own, with the browser engine built in (Gecko, Firefox's engine;
  regular Firefox releases). Studio > **Apps** builds a Windows installer (per-user setup.exe) and an Android app
  (.apk, 64-bit) on the server and offers them for download.
- **Updates itself, keeping its data**: the apps read `/studio/harrbor/feed.json`. Windows downloads the new
  version, waits until Harrbor is closed and installs it silently; Android installs over itself (one confirmation
  the first time; after that Android 12+ lets Harrbor update itself). The server checks every 6 hours for a new
  Firefox engine or a kit that changed Harrbor and rebuilds by itself (switchable in Studio > Apps).
- **Runs on your device as much as it can**: inside Harrbor the saved copy has no size cap and downloads every file
  of Umbrel's dashboard code ahead of time; photos and documents use the engine's cache within a storage limit set
  in Studio > Apps (program files first, then wallpapers, then photos and documents).
- Engine-swappable by design (`harrbor/README.md`): shell, engine adapter (`lib/harrbor.py` ENGINES) and the
  on-device part (web standards in Studio) are separate.
- Builder: Docker image `harrbor-builder` (about 3 GB, kept); Android signing key in `/root/.server-kit/harrbor`
  (never in downloads; keep a copy). The feed carries the dashboard address, so a domain move reaches the apps.

## 2.12.0 — 2026-11-27 — One version number for the kit and Studio
- The kit and every part of Studio (panel, saved-copy worker, server, app router, AI console, edge Worker) now carry
  the same version, the kit's: this is kit 2.12.0 and Studio 2.12.0 (Studio jumps from 1.25). Set with
  `tools/set-version.py <version>` at each release.
- Because Studio's own file changes with every kit, **every kit install now shows "Studio was updated · Reload"**
  on open dashboards (before, only kits that changed Studio's page did).
- Updates tab: one "Version 2.12.0" line; it only names a part if that part differs, and says "reload this page"
  if the page is older than the installed kit.

## 2.11.2 — 2026-11-27 — Cache check reads links correctly
- Automatic cache check: relative links (`css/index.css` on `/welcome/`) are read from the page's own folder, not
  the top of the site; a site that sends visitors to another one (nextcloud.<dashboard> to the team domain) says
  so instead of "could not open".

## 2.11.1 — 2026-11-27 — Cache check reads Nextcloud and the editor; quieter setup.sh
- Automatic cache check: follows a start page's redirects on the same site (Nextcloud sends `/` to `/login`, the
  editor to its welcome page), so those sites are checked too; one summary line per site (files checked, already
  kept, could be kept, not for keeping).
- `setup.sh` no longer prints the firewall rules every time it starts (it was loading `lib/cf-firewall.sh` as a
  helper, which ran its "status"); the firewall script now does nothing when loaded that way.

## 2.11.0 — 2026-11-27 — Automatic Cloudflare caching for new apps
- **Automatic cache check** (`setup.sh autocache`, cloudflare.py `autocache`): opens the start page of the dashboard,
  the team sites and every app with its own login through Cloudflare, and checks each file it loads. A folder gets
  cached when every file in it is one Cloudflare skips (no usual extension) but the app marks public and long-lived;
  one rule per zone (`server-kit: auto-static-files`) that follows the app's own headers, so private/no-store
  answers are still never kept. Never pages, JSON, cookies, API-like folders, or apps behind the Umbrel login.
- Runs with `install speed`, then every 30 minutes **only if the app list changed**, and weekly anyway
  (`/etc/cron.d/server-kit-autocache`). Prints how many of the zone's 10 cache rules are in use; stops (with a
  notice) rather than touching other rules when they are full. The speed step and the check never remove each
  other's rules.
- Studio notices (server 1.11): "Cloudflare keeps more files now", "cache rules are full", "check not running".

## 2.10.1 — 2026-11-27 — Save a Cloudflare token with one command
- `bash /opt/server-kit/setup.sh cloudflare-token` asks for a Cloudflare API token, tests it, and keeps it on the
  server (root only, never in downloads), without running an installer. Then `setup.sh install speed` applies every
  Cloudflare setting by itself.

## 2.10.0 — 2026-11-27 — Notices, one-step reload after updates, Nextcloud caching, Immich step
- **Reload right after a kit install** (Studio 1.25, worker 1.1, server 1.10): the server reports the fingerprint of
  Studio's files (`/studio/api/health` `studio_files`); every open dashboard compares it with the `?v=` it loaded and
  offers "Studio was updated · Reload" within minutes (at once when an update finishes in the Updates tab, or when
  the tab comes back to the front). **Reload** first has the saved copy on the device refreshed straight from the
  server (past Cloudflare's copy), so one reload shows the new version. The saved copy's background refresh also
  goes straight to the server now, so Umbrel updates are noticed on the first visit too.
- **Notices**: small cards at the bottom left when something needs a look, with an action button, **Later** (a day)
  and **x** (not again for that situation): updates ready (from the last check), updates not checked for 7 days,
  Ubuntu asking for a restart, no Studio backup for 14 days, installers older than 30 days or older than the kit,
  disk under 10%, memory under 600 MB, over 1 GB in swap, very high load, an app container not running (with
  "Ignore"; Immich's stopped machine-learning container is ignored), SSH protection (fail2ban) off, the AI Access
  Console left on (with "Turn it off"); from the page itself: a slow connection (with "Run network diagnostics")
  and being offline. Kept on the server, so Later and x apply on every device. Off per device in Optimizations.
  Server: `GET /studio/api/notices`, `POST /studio/api/notices/act`; downloading installers or a backup marks it done.
- **Nextcloud and the document editor**: `cloudflare.py speed` adds two cache rules in the team zone: Nextcloud's
  theme files (sent as "private" for a day, though the same for everyone; versioned) are kept a month at Cloudflare
  and a week in browsers, and the editor's program files, fonts and dictionaries (fonts have no file extension, so
  Cloudflare skipped them) are kept as their year-long headers allow; documents (/cache/) never. Nextcloud's code
  and the editor's program code were already cached (checked: HIT). The by-hand list in cloudflare-ready/ has them too.
- **Installer 2 step `immichlite`**: Immich's face recognition and smart search off (setting `IMMICH_ML`, default off,
  as on this server), so a rebuilt server matches.

## 2.9.0 — 2026-11-27 — Network diagnostics with repeat testing and a log file
- Studio 1.24 / server 1.9: **Optimizations > Network diagnostics** (replaces the simpler connection check). Each test
  times, from the device it runs on: Cloudflare alone (/cdn-cgi/trace, with location, IPv4/6, HTTP version), the edge
  Worker, the dashboard page from Cloudflare's copy and from the server, the app router, Studio, Umbrel (login check,
  status, app list), an Umbrel code file, download (512 KB) and upload (256 KB) speed, the live connection (opening
  it, and one request over it), every app's own address, and the server's own report (load, memory, swap, disk,
  apps that are not running, the hops inside the server). Where the browser allows it, each request is split into
  DNS / connecting / waiting / transfer.
- **Test once**, or **Keep testing** every 15 s / 30 s / 1 min / 5 min for 10 min, 30 min, 1 h, 3 h or until
  stopped, with a running clock; it carries on with Studio closed while the tab is open.
- **Record the dashboard's live connection** (switch; after a reload): logs every connect, failure and reconnect of
  the dashboard's own live connection.
- Every result is kept in the browser (up to 400 tests, survives a reload). **Download the log** saves a text file:
  a summary (count, failures, min, median, 95th percentile, max per check and per app), one line per test, the
  dashboard's live-connection history, and the full data as JSON, to send to Claude.
- Server: `GET /studio/api/diag/server`, `GET /studio/api/diag/blob?kb=N`, `POST /studio/api/diag/echo` (login).

## 2.8.3 — 2026-11-27 — Connection check in Optimizations
- Studio 1.23: **Optimizations > Connection check** times, from the device it runs on, each part of the way:
  which Cloudflare location serves you, Cloudflare alone, Studio on the server, a live Umbrel request, and opening
  the dashboard's live connection (WebSocket). Green/yellow/red, and "Copy result for Claude".
- (Live server, not an installer step) Immich's machine learning (faces, smart search) switched off in Immich's
  settings and its container stopped, to free CPU and memory on the 3-core server. Turn it back on in Immich >
  Administration > Settings > Machine Learning, then start the app's container (or restart Immich in Umbrel).

## 2.8.2 — 2026-11-27 — Updates and Backup as separate tabs again
- Studio 1.22: six tabs: Themes, Customizations, Optimizations, AI Access, Updates, Backup.

## 2.8.1 — 2026-11-27 — fail2ban against SSH password guessing
- Installer 1 ("base") installs **fail2ban**: 5 wrong SSH logins within 10 minutes block that address for 10
  minutes; addresses that keep coming back are blocked for a week. Only SSH is watched. (The live server had about
  60,000 failed root logins in four days; fail2ban is on there too.) Locked out: wait 10 minutes, or
  `fail2ban-client set sshd unbanip <IP>` from the Contabo console.

## 2.8.0 — 2026-11-27 — Studio in 5 tabs; swap file
- **Studio 1.21: five tabs instead of nine**, each one page (no sub-switches): **Themes**; **Customizations**
  (wallpaper, transparency and blur, icons, layout, the installed app's name and colour); **Optimizations**
  (opening apps inside the dashboard, the saved copy on this device, lighter effects); **AI Access**; **Updates and
  Backups**. Old part names still work for links inside Studio (`open("icons")` opens Customizations at Icons).
- Installer 1 ("base") makes a **2 GB swap file** (swappiness 10) if the server has none, and clears apt's download
  cache. (Done by hand on the live server too.)

## 2.7.0 — 2026-11-27 — Apps removed (Firefox web apps instead); cleanup
- **Native app removed again** (2.5/2.6): no app builder, no "Get the app" tab, no `app/` source, no
  `lib/app-builder.sh`, no `umbrel-studio/app_builds.py` (Studio 1.20, server 1.8.1; install.sh deletes the old file).
  The dashboard is used in the browser, installed as a **Firefox web app** (Windows: the web apps button in the
  address bar > Add to taskbar, Firefox 143+; Android: menu > Add app to Home screen). Studio > App says how.
- **Old Android (PWABuilder/TWA) app support removed**: the edge Worker 1.3 no longer serves
  `/.well-known/assetlinks.json` or `/__edge/file/...`; `ANDROID_PACKAGE`/`ANDROID_FINGERPRINTS` are gone from the
  settings; `cloudflare.py edge` removes the old route and the stored pictures; `edge-file` command removed.
  Studio > Help no longer lists the Windows and Android app files.
- **Kit copy on the server stays exact**: `/opt/server-kit` is now replaced by a fresh copy at each kit install
  (files a newer kit dropped no longer linger), keeping `cloudflare-ready/`, `studio-data/`, saved settings and the
  document plugins' downloaded `plugins.js`.
- **Scheduled repairs run from `/opt/server-kit`**: the 10-minute document-plugin and copy-unlock repairs now use the
  kept kit copy (they ran from a hand-unpacked folder before, which could go missing or be outdated).
- Removed duplicates: `cloudflare/tunnel-routes.md` and `cloudflare/office-lockdown.txt` (setup.sh writes filled-in
  versions to `cloudflare-ready/`), `tools/mkpatch.py` (kit installs and the AI Access Console do this now).
- Docs: no more "purge Studio's files in Cloudflare after an update" (versioned addresses since 2.5.1); Firefox
  web-app steps in GUIDE-simple; decision logged in HANDOVER-technical.

## 2.6.0 — 2026-11-27 — Get the app: build and download the Rememberance Android app in Studio
- **Studio > Get the app** (Studio 1.19, server 1.8, new `umbrel-studio/app_builds.py`): install the app builder,
  build the Android app, follow the build live (log, Stop), download finished apps and delete old ones. One job at a
  time, low CPU priority. Downloads go through 30-minute links (`/studio/dl/<pass>/<file>`) handed only to a
  signed-in Studio, so a phone's browser can download with a plain link; files are sent in pieces.
- **The app's source is in the kit** (`app/rememberance`: Flutter, Firefox's engine GeckoView 161 for app pages,
  Umbrel's native sign-in, home screen from Studio's settings). `lib/app-builder.sh build-app android` makes the
  Flutter project once, puts the kit's code in, builds in the dashboard's address and logo, and names the result
  `Rememberance-<version>.apk` with an `info.json`. Every build has a higher build number (installs over the last).
- App size: only 64-bit ARM phones by default and the engine's libraries stored compressed: 102 MB instead of
  558 MB (`ANDROID_ABIS=arm64-v8a,armeabi-v7a` adds older phones). Builds against Android SDK 37.2 (GeckoView needs
  it); the builder adds that SDK platform to itself once instead of downloading it at every build.
- The app uses `package:material_ui` (Flutter 3.47+ moved Material out of Flutter itself).
- Builder containers carry a job label, so Stop also stops the build container.

## 2.5.1 — 2026-11-27 — Kit descriptions in Updates; server commands in AI Access; Studio files never stuck
- Studio > Updates names every kit install with its version and this changelog's short description ("Install kit
  2.5.1 · Kit descriptions in Updates ..."), in the history, the running job and its saved version ("Before installing
  kit 2.5.1: ..."); older entries are named from their logs. The "Umbrel Studio and the installers" row shows what is
  installed now (it showed the versions from the last "Check for updates").
- AI Access: a "Server commands" button lists the `ai-console` commands (with `ssh root@<server-ip>` for PowerShell)
  and a Copy button for each.
- Studio's files are now loaded as `/studio/studio.js?v=<fingerprint>` (install.sh, Studio 1.18.1, worker 1.0.1):
  a new Studio gets a new address, so Cloudflare's 30-day copy of an older version is never used again and nothing
  needs clearing by hand after a kit install (2.5.0 needed a manual purge: the server has no Cloudflare token).
  The 5-minute auto-repair also loads the new address after a live Studio change. Devices show "Your dashboard was
  updated: Reload".

## 2.5.0 — 2026-11-27 — AI Access Console, Android app builder
- **AI Access Console** (Studio 1.18 > AI Access, server 1.7, `umbrel-studio/ai_console.py`): lets an AI (Claude or
  any other) run commands as root and read/write files on the server, only while it is on. On needs the owner's
  8-digit PIN (weak PINs refused) and a time limit (30 min to 12 h); it switches itself off when time is up and
  stops its running jobs; off never needs the PIN. 5 wrong PINs lock it for 15 minutes. While on, an access key
  (`Authorization: Bearer aac_...`) lets any AI use it; a signed-in dashboard works without the key. Long work runs
  as background jobs (Cloudflare cuts requests at 100 s). Activity log in Studio. "Set a new PIN" in Studio; on the
  server `ai-console set-pin | off | reset | unlock | log` (from PowerShell: `ssh root@<server-ip>`). The PIN is kept
  as a salted PBKDF2 hash in `/var/lib/umbrel-studio/ai-console` (root only), never in installers or backups.
- `lib/app-builder.sh`: builds the Android app on the server (Flutter + Android tools in a Docker container, ~15-25 GB
  with caches, low CPU share, one signing key kept in `/var/lib/server-kit/app-builder/signing`). Windows builds need
  Windows (GitHub's Windows machines, next).
- Studio: on narrow screens the tab bar scrolls to the open tab.

## 2.4.2 — 2026-11-27 — Edge Worker hosts files; new Android app key
- Edge Worker 1.2.0: serves small files kept in its Workers KV store at `/__edge/file/<name>` (for pictures
  the server can't serve itself). Put one there with `cloudflare.py edge-file FILE`, or a signed-in
  Umbrel user can PUT one (login checked with the server, like clearing; 2 MB at most).
- Android app 1.0.1: smaller start screen (96 dp logo and the name on black) and an adaptive home-screen icon,
  both hosted that way (`android-splash.png`, `android-maskable.png`). Built with a new signing key: its
  fingerprint was added to `ANDROID_FINGERPRINTS` (the old one kept). Put both in /etc/server-kit.conf,
  comma-separated, so running `cloudflare.py edge` again keeps them.

## 2.4.1 — 2026-11-27 — Floating app button and pill; phones zoom apps 8%
- Studio 1.17.0: open apps get the whole window. The bar above them is gone; a small round button floats
  at the bottom and opens a pill with Home, the open apps, and reload / pop out / close. The pill closes
  again when you go back into the app, press Escape, or tap outside it. Same on desktop and phones.
- On phones (600 px wide or less) apps are shown 8% smaller, so pages a little too wide for the screen
  (Immich) fit and no longer scroll sideways; the pill shows icons only.

## 2.4.0 — 2026-11-27 — Direct Cloudflare connection (fixes the 20-second stalls)
- **Direct connection from Cloudflare** (`ORIGIN_MODE=direct`, `cloudflare.py direct`, installer 2 step
  "direct"): Cloudflare connects to the server itself instead of through the tunnel. Found that Cloudflare's
  Karachi site sometimes needed ~20 s to reach the tunnel (a live connection opened in 0.005 s on the server,
  0.2 s through Cloudflare Frankfurt, 19.7 s through Karachi): that was the dashboard's "Loading" and the
  white app windows. Proxied A records, origin rules for each port (free plan), SSL "Flexible". The tunnel
  stays installed as the fallback: `cloudflare.py dns` switches back.
- `lib/cf-firewall.sh`: only Cloudflare (and the server itself, its Docker apps) may reach the web ports;
  host and Docker ports, IPv4 and IPv6, re-applied at boot by `server-kit-cf-firewall.service`. Keeps the
  office-lockdown rule meaningful. The Contabo firewall needs ports 8790, 8791, 8081, 5672 opened.
- App router 1.3.0: keeps connections open between requests (keep-alive, framed by length or chunks), so
  Cloudflare does not pay a new connection to Germany for every request; each request is still checked on
  its own and goes to the app on a fresh local connection.
- The token needs one more permission: Zone > Origin Rules > Edit.

## 2.3.0 — 2026-11-27 — Desktop app title bar and app windows polish
- Studio 1.16.0 / server 1.6.0, for the installed desktop app:
  - The app may hide its title bar ("window controls overlay"); Studio then draws its own see-through bar
    with the logo and "Umbrel" (the dashboard shows through it). The arrow by the window buttons switches
    back to the normal title bar.
  - The window bar is two floating groups (tabs on the left, reload/pop-out/close on the right) over a
    blurred view of the dashboard, instead of a full-width strip.
  - A new window shows a dark "Opening <app>…" screen with the app's icon until its page has loaded,
    instead of a white frame.

## 2.2.1 — 2026-11-27 — Help (?) button: what each file is
- Studio 1.15.0: a **?** button next to Studio's close button opens "Your files: what is what": the Studio
  backup, the installers, kit updates, saved versions, update reports, the Windows and Android apps (and the
  Android signing key) and Contabo snapshots, each with what it holds, where in Umbrel to get it, and how to
  use it, with buttons to the Backup and Updates tabs.

## 2.2.0 — 2026-11-27 — Edge Worker: dashboard answered from Cloudflare nearby
- **Edge Worker** (`lib/edge-worker.js`, set up by `cloudflare.py edge`, part of installer 2's speed step): the
  Cloudflare server nearest you (Karachi from Pakistan) answers the dashboard page (about 200 ms → 40 ms) and
  the App Store list (about 500 ms → 60 ms) instead of the server in Germany. Helps first visits, new devices
  and the installed apps; repeat visits were already fast thanks to Studio's saved copy. The App Store list
  still needs a login: Umbrel 2.0 accepts a login only as token and login cookie together, so the Worker asks
  the server about exactly that pair (a 24-byte yes/no) before handing out its copy, trusts the pair for 15
  minutes, forgets it at sign-out, and stores only a fingerprint of it. Only 12 addresses are routed to it, so the dashboard's once-a-second status calls
  never touch it (free plan: 100,000 requests a day). Clearing works in every data centre at once through a
  "generation" number in Workers KV.
- The edge Worker also serves the **Android app's ownership file** (`/.well-known/assetlinks.json`; settings
  `ANDROID_PACKAGE`, `ANDROID_FINGERPRINTS`), replacing tonight's single-purpose Worker.
- **App details rewrite** (`/site.webmanifest` → Studio's manifest), so installed apps (PWABuilder, Edge,
  Chrome) get the right name and icons; now made by `cloudflare.py speed` and in the manual instructions.
- `cloudflare.py` recognises the names of the rules made by hand in the dashboard (Nov 2026) and replaces them
  with its own; the token needs three more permissions (Workers Scripts, Workers KV Storage, Workers Routes).
- Settings: `EDGE_WORKER`, `ANDROID_PACKAGE`, `ANDROID_FINGERPRINTS` (advanced questions in `setup.sh settings`).
  Manual steps: `cloudflare-ready/4-edge-worker.txt`.
- Studio 1.14.0: Updates tab clears Cloudflare's saved copy by itself after an UmbrelOS update, a kit file or
  going back (using your login, checked by the server), and has a "Clear it now" button.

## 2.1.2 — 2026-11-26 — Studio switch fixes
- Studio 1.13.2: switches keep their size next to long descriptions (the knob no longer slides off the track),
  line up with each other, and sections and the Name box are spaced properly on phones.

## 2.1.1 — 2026-11-26 — Fix: Ubuntu busy check
- **Fix:** "Ubuntu is busy" is now judged by who holds Ubuntu's package locks, not by process names. Ubuntu
  24.04 always runs `unattended-upgrade-shutdown`, whose short name made Check for updates (and installer 1's
  first step) wait 15 minutes and give up. Found on the live server.
- Studio 1.13.1: the Updates tab shows times in your own time zone (the server's clock is UTC).

## 2.1 — 2026-11-26 — Updates tab: one-button updates and saved versions
- **Studio > Updates** (Studio 1.13, server 1.5, `lib/maintenance.py`): buttons to check for and install Ubuntu updates
  (with a Docker warning and a restart button), a newer UmbrelOS, Umbrel app updates, and new kit files (upload,
  no command line). Every update first **saves a version** of the setup (UmbrelOS pin, Studio and router with
  their data, the kit, settings, services and repair jobs; the last 6 kept plus any marked Keep) and records the
  server's state **before and after**; "Go back to this" restores a saved version. Each job keeps a log, what
  changed, and a **report to copy and share** (no secrets). Same from SSH: `setup.sh report | versions |
  save-version | go-back <id>`.
- **Download installers** now packs the running Studio files, so changes made on the server are always included.

## 2.0 — 2026-11-26 — Two installers (base + customizations)
- **Two installers.** `1-install-base.sh` (Ubuntu, Docker, UmbrelOS, account, Umbrel apps, Cloudflare tunnel,
  Nextcloud, ONLYOFFICE, two-factor) and `2-install-custom.sh` (Studio, app router, app windows, saved copy,
  Studio settings and pictures, document plugins, copy-unlock, Cloudflare speed rules). Both ask for the
  server's details and remember them, and both are safe to run again.
- **UmbrelOS pinned** to the exact tested image (`versions.lock`: umbrelOS 2.0.1,
  `dockurr/umbrel@sha256:e06387aa…`). `setup.sh update-umbrel` moves to a newer one on purpose.
- **Umbrel account and apps by command** (Umbrel's own `umbreld client`): no App Store clicking.
- **Cloudflare by API (optional):** with an API token the installers create the tunnel, give its token to the
  Cloudflare Tunnel app, and set the routes, DNS records, office lock-down rule, cache rules (now five: added
  "umbrel-code-files" for `/assets/`), header rule and speed switches, then purge. Without a token they show
  the same as steps to do by hand.
- **Studio 1.12 / server 1.4:** Studio > Backup > "Download installers" packs the kit with this server's
  versions, settings (no secrets) and Studio data.
- **Built to grow:** every feature is one file in `steps/`; see `DEVELOPING.md`.

## 1.2 — 2026-11-26 — Apps open as windows inside the dashboard
- Apps open as windows inside the dashboard (router 1.2.0, Studio 1.11.0); dashboard route through the router.
- Saved copy of the dashboard on each device (service worker), app identity (manifest), Studio > App tab.

## 1.1 — 2026-11-25 — An address per app; icon packs
- An address per app (`<app>.rememberance.space`) through the app router; icon packs; fixes for phones.

## 1.0 — 2026-11-24 — First kit
- First kit: setup.sh menu, Nextcloud and ONLYOFFICE settings, document plugins, copy-unlock, Umbrel Studio.
