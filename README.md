# Harrbor Native

Harrbor Native is a modular Flutter application for **Windows** and **Android** built from a single codebase. It brings together personal tools (hub, settings, app manager, file explorer, portfolio tracking, and system health) in a layered architecture while keeping work tools (`Nextcloud` and `ONLYOFFICE Desktop`) completely separate.

## Architecture Overview

- **Layer 0 — Core Ship (`app/`, `packages/harrbor_core`, `packages/harrbor_design`):** Dark-glass Hub shell (UmbrelOS-inspired half-circle fan dial + Menu layout toggle + liquid-glass dock button), two-column Settings & App Manager, live drag-and-drop Customise canvas, Shared vs. Device-Specific settings store with JSON persistence & auto-sync, reusable design tokens and semantic surface/frame primitives, and a non-removable `StorageProvider` fallback.
- **Layer 1 — Swappable Modules (`packages/mod_*`):**
  - `mod_system` (protected) — Live Usage telemetry dashboard, filterable copyable log console, backup summary, and upstream Umbrel release watcher
  - `mod_files` (removable) — Cloud file explorer with desktop 3-column split, mobile inspector sheet, `/Personal-Harrbor` RW vs. `/Work-Nextcloud` read-only isolation, offline caching, and Layer 0 `StorageProvider` fallback
  - `mod_portfolio` (removable) — Pure Dart PKR portfolio engine & dashboard (configurable 35/25/20/20 targets, 80/20 monthly DCA calculator, Dip Reserve 10–15% cap warning, Tier 1/2 drawdown alerts with cooldown deduplication, ±5% drift detection, dividend recycler, and news summaries)
- **Layer 2 — Custom App Launchers:** Configurable Desktop & Android app launcher list (`Settings → Apps`, empty by default so apps are added incrementally) and Android `PackageInstaller` APK helper.
- **Layer 3 — Storage & No-KVM Server (`server/`):**
  - `server/harrbor-api/` (`v0.5.0`) — FastAPI + SQLite service for password + optional TOTP 2FA auth, preference sync, live encrypted Google Drive file browsing, wallpaper sync, live BTC/USD/PKR/Gold quotes, telemetry, logs, and Umbrel release/commit watcher
  - `server/nextcloud-work/` — Isolated Team Nextcloud (`mariadb:11.8`, `redis:7-alpine`, `nextcloud:33-apache`, `/Work-Nextcloud` only)
  - `server/cloudflared/` — Zero-open-port Cloudflare Tunnel kit (`--protocol http2`)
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
