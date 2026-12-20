# Harrbor Native

Harrbor Native is a modular Flutter application for **Windows** and **Android** built from a single codebase. It brings together personal tools (hub, settings, app manager, file explorer, photos client, media queue, portfolio tracking, and system health) in a layered architecture while keeping work tools (`Nextcloud` and `ONLYOFFICE Desktop`) completely separate.

## Architecture Overview

- **Layer 0 — Core Ship (`app/`, `packages/harrbor_core`, `packages/harrbor_design`):** Dark-glass Hub shell (radial App Dial + Grid toggle + floating capsule dock), categorized Settings & App Manager, Shared vs. Device-Specific settings store with JSON persistence, reusable design tokens and semantic surface/frame primitives, and a non-removable `StorageProvider` fallback.
- **Layer 1 — Swappable Modules (`packages/mod_*`):**
  - `mod_system` (protected) — Bento telemetry dashboard, filterable copyable log console, backup summary, and upstream Umbrel release watcher
  - `mod_files` (removable) — Cloud file explorer with desktop 3-column split, mobile inspector sheet, `/Personal-Harrbor` RW vs. `/Work-Nextcloud` read-only isolation, and Layer 0 `StorageProvider` fallback
  - `mod_photos` (removable) — Date-grouped Immich timeline, Aves-style variable zoom grid, arrow-free swipe viewer with direct Back exit, and stacked Before/After comparison slider
  - `mod_fotosuper` (removable) — Cross-platform Foto Scale and Gigapixel queue (Wonder 4 / 6x / WebP q90 defaults, compress-only mode, worker startup mode dropdown, desktop execution notice on Android)
  - `mod_portfolio` (removable) — Pure Dart PKR portfolio engine & dashboard (configurable 35/25/20/20 targets, 80/20 monthly DCA calculator, Dip Reserve 10–15% cap warning, Tier 1/2 drawdown alerts with cooldown deduplication, ±5% drift detection, dividend recycler, and news summaries)
- **Layer 2 — External App Adapters (`tools/gigapixel_worker/`):** Windows Topaz Gigapixel queue worker (polls `api.harrbor.com`, launches Topaz only when pending jobs exist, cleans staging dirs, converts to WebP q90), portable EXE launcher, and Android `PackageInstaller` app manager.
- **Layer 3 — Storage & No-KVM Server (`server/`):**
  - `server/harrbor-api/` (`v0.3.0`) — FastAPI + SQLite service for preference sync, live encrypted Google Drive file browsing, photo upload/auto-WebP thumbnails/streaming (**no Immich Server required**), Foto Scale queue, live BTC/USD/PKR/Gold quotes, telemetry, logs, and Umbrel release/commit watcher
  - `server/nextcloud-work/` — Isolated Team Nextcloud (`mariadb:11`, `redis:7-alpine`, `nextcloud:30-apache`, no ONLYOFFICE server, `/Work-Nextcloud` only)
  - `server/cloudflared/` — Zero-open-port Cloudflare Tunnel kit (`api.harrbor.com` + `work.harrbor.com`, leaving `harrbor.com` free)
  - `server/backups/` — `rclone` Google Drive mount service + nightly encrypted Hetzner `restic` backup script

## Documentation

- **User Guide:** [docs/user/GETTING_STARTED.md](docs/user/GETTING_STARTED.md)
- **Technical Architecture:** [docs/technical/ARCHITECTURE.md](docs/technical/ARCHITECTURE.md)
- **Modules & Adapters:** [docs/technical/MODULES.md](docs/technical/MODULES.md)
- **Design System:** [docs/technical/DESIGN_SYSTEM.md](docs/technical/DESIGN_SYSTEM.md)
- **Screen Design Analyses:**
  - [01 — Hub & Radial Dial](docs/design/01_hub_and_dial.md)
  - [02 — Settings & App Manager](docs/design/02_settings_and_app_manager.md)
  - [03 — System Telemetry](docs/design/03_system_telemetry.md)
  - [04 — Cloud File Explorer](docs/design/04_files_explorer.md)
  - [05 — Photos & Foto Scale Queue](docs/design/05_photos_and_fotosuper.md)
  - [06 — Portfolio Dashboard](docs/design/06_portfolio_dashboard.md)
- **Contributor / AI Handbook:** [AGENTS.md](AGENTS.md)
- **Changelog:** [CHANGELOG.md](CHANGELOG.md)

## Quick Start

```powershell
# Scan repository for accidental secrets
py -3 tests\test_no_secrets.py

# Analyze and test all packages and the main app
cd packages\harrbor_core; flutter analyze; flutter test
cd ..\..\app; flutter analyze; flutter test
```

## Public Repository Safety

This repository is public. Never commit `.env` files, API tokens, OAuth secrets, signing keystores, or personal data. Automated secret scanning runs on every push via GitHub Actions.
