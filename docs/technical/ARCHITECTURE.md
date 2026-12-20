# Architecture

Harrbor Native uses a 4-layer architecture designed for native speed on Windows and Android, clean modularity, and zero KVM dependency on the server.

## Layer 0 — Core Ship

Owned packages: `app/`, `packages/harrbor_core`, `packages/harrbor_design`.

- **Hub Shell (`app/lib/features/hub/hub_screen.dart`):** Full-bleed wallpaper backdrop, top status bar, greeting morph animation, radial App Dial / Grid toggle, and floating capsule dock.
- **Settings & App Manager (`app/lib/features/settings/settings_screen.dart`):** Categorized desktop sidebar / mobile chips, live search, visual wallpaper swatches, Shared vs. Device override controls, module health checks, safe uninstall dialogs, and JSON snapshot export.
- **SettingsStore & Persistence (`harrbor_core`):** Resolves device override -> shared -> fallback. Includes `SettingsPersistence` / `JsonFileSettingsPersistence` for local JSON persistence and future `harrbor-api` sync. Only lightweight preferences and decisions sync through the server.
- **ModuleRegistry:** Manages module registration, per-device enable/disable state, uninstall guards (`isCoreProtected`), and aggregated health checks.
- **StorageProvider (Non-Removable):** Minimal file-access interface exposed by `harrbor_core` with `SystemFallbackStorageProvider`. Removing `mod_files` never breaks Harrbor or dependent modules.
- **Design System (`harrbor_design`):** Single source of truth for tokens, glass/surfaces, window frames, settings controls, telemetry gauges, log console, compare slider, dial, and dock.

## Layer 1 — Swappable Modules

Each module is an isolated Dart/Flutter package under `packages/mod_*` implementing `HarrborModule`:

- `mod_system` (protected) — Bento telemetry gauges, filterable copyable log console, backup summary, and upstream Umbrel release watcher.
- `mod_files` (removable) — Cloud file explorer layered on `StorageProvider`, enforcing `/Personal-Harrbor` (RW) vs. `/Work-Nextcloud` (read-only).
- `mod_photos` (removable) — Immich client UI with date-grouped timeline, variable zoom density, arrow-free swipe viewer with direct Back exit, and stacked Before/After compare slider.
- `mod_fotosuper` (removable) — Cross-platform Foto Scale and Gigapixel queue UI (Wonder 4, 6x, WebP q90, compress-only mode, worker startup mode).
- `mod_portfolio` (removable) — Pure Dart PKR portfolio engine & dashboard (35/25/20/20 defaults, 80/20 DCA calculator, Dip Reserve cap warning, Tier 1/2 drawdown alerts with cooldown deduplication, ±5% drift detection, dividend recycler, and news summaries).

## Layer 2 — External App Adapters (Phase 3 Live Integration)

- **Topaz Gigapixel (Windows):** Prefer locating under `Harrbor\apps\topaz\` if supported by the Topaz installer; otherwise reference the existing `D:\Programs` installation. Starts only when pending jobs exist, honoring the configured startup mode.
- **Portable Windows Launcher:** Manages standalone portable tools inside `Harrbor\apps\<app>\`. Shows a desktop-only notice on Android.
- **Android Companion APKs:** Uses Android's `PackageInstaller` API for in-app installs/updates, optional Shizuku for silent updates, and custom CI forks with the `LAUNCHER` intent category removed so companion apps do not clutter the phone app drawer.

## Layer 3 — Storage & No-KVM Server

- **`server/harrbor-api/` (`v0.3.0`):** FastAPI + SQLite service deployed on Oracle Cloud Always Free ARM64 (`me-dubai-1`, 2 OCPUs / 12 GB RAM / 145 GB SSD). Serves preference sync, live encrypted Google Drive file API (`/Personal-Harrbor` RW, `/Work-Nextcloud` RO), photo upload/auto-WebP thumbnails/streaming, cross-platform Foto Scale queue, zero-custody portfolio store & live BTC/USD/PKR/Gold quotes, host telemetry, structured logs, and cached Umbrel release/commit tracking.
- **No Immich Server Required:** Photo originals and `_thumbs/` live directly on 5 TB Google Drive (`/Personal-Harrbor/Photos/`), indexed by `harrbor-api` SQLite and cached locally on Windows/Android.
- **Isolated Team Nextcloud (`server/nextcloud-work/`):** `mariadb:11`, `redis:7-alpine`, and `nextcloud:30-apache` bound to `127.0.0.1:8081`, mounting only `/mnt/gdrive/Work-Nextcloud` (no ONLYOFFICE Document Server).
- **Cloudflare Tunnel (`server/cloudflared/`):** Routes `api.harrbor.com` (`127.0.0.1:8080`) and `work.harrbor.com` (`127.0.0.1:8081`) with zero open inbound ports, leaving `harrbor.com` reserved.
- **Backups (`server/backups/`):** `rclone-gdrive.service` mounts Google Drive with a 25 GB VFS cap; `nightly-backup.sh` creates atomic SQLite + MariaDB dumps encrypted client-side with `restic` to Hetzner Storage Box.
- **No-KVM Guarantee:** Every server component runs in standard Docker/Linux userspace with zero KVM requirement.
