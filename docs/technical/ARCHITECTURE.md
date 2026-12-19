# Architecture

Harrbor Native uses a 4-layer architecture designed for native speed on Windows and Android, clean modularity, and zero KVM dependency on the server.

## Layer 0 — Core Ship

Owned packages: `app/`, `packages/harrbor_core`, `packages/harrbor_design`.

- **Hub Shell & Adaptive Navigation:** Side navigation rail at `>= 900px` width; bottom navigation bar at `< 600px`.
- **SettingsStore:** Resolves every configuration key using two scopes:
  1. Device-specific override (`DeviceKind.desktop` or `DeviceKind.android`) if set.
  2. Shared value if no override exists.
  3. Caller fallback default.
  Only lightweight settings and decisions sync through the server; working data stays on Google Drive or Immich.
- **ModuleRegistry:** Manages module registration, per-device enable/disable state, uninstall guards (`isCoreProtected`), and aggregated health checks.
- **StorageProvider (Non-Removable):** Minimal file-access interface exposed by `harrbor_core` with `SystemFallbackStorageProvider`. Removing `mod_files` never breaks Harrbor or dependent modules.
- **Design System (`harrbor_design`):** Single source of truth for tokens, semantic surfaces, window frames, spacing, radii, and motion timings.

## Layer 1 — Swappable Modules

Each module is an isolated Dart/Flutter package under `packages/mod_*` implementing `HarrborModule`:

- `mod_system` (protected) — App & Module Manager, diagnostics, live usage, release watcher.
- `mod_files` (removable) — File explorer layered on `StorageProvider`.
- `mod_photos` (removable) — Immich client module. Can be disabled/removed if using the official Immich client.
- `mod_fotosuper` (removable) — Cross-platform Foto Scale and Gigapixel queue UI (available on both Windows and Android).
- `mod_portfolio` (removable) — Portfolio allocation, DCA calculator, alerts, and market news summaries.

## Layer 2 — External App Adapters (Phase 3)

- **Topaz Gigapixel (Windows):** Prefer locating under `Harrbor\apps\topaz\` if supported by the Topaz installer; otherwise reference the existing `D:\Programs` installation. Starts only when pending jobs exist, honoring the configured startup mode.
- **Portable Windows Launcher:** Manages standalone portable tools inside `Harrbor\apps\<app>\`. Shows a desktop-only notice on Android.
- **Android Companion APKs:** Uses Android's `PackageInstaller` API for in-app installs/updates, optional Shizuku for silent updates, and custom CI forks with the `LAUNCHER` intent category removed so companion apps do not clutter the phone app drawer.

## Layer 3 — Storage & No-KVM Server

- **5 TB Google Drive:** Primary storage for `/Personal-Harrbor` (personal files & photo originals) and `/Work-Nextcloud` (team files).
- **Immich Server (VPS):** Databases, Redis, and fast thumbnails on VPS SSD; originals mounted from Google Drive via `rclone` VFS.
- **`harrbor-api`:** Lightweight FastAPI service for auth, revocation, settings sync, Telegram alerts, and upstream Umbrel release checks.
- **Team Nextcloud:** Isolated instance scoped solely to `/Work-Nextcloud`. No ONLYOFFICE Document Server required since teammates edit locally with ONLYOFFICE Desktop.
- **Backups:** Encrypted nightly `restic` / `rclone` snapshots pushed off-site.
- **No-KVM Guarantee:** Every server component runs in standard Docker/Linux userspace with zero KVM requirement.
