# Harrbor Native

Harrbor Native is a modular Flutter application for **Windows** and **Android** built from a single codebase. It brings together personal tools (hub, app manager, file explorer, photos client, media queue, portfolio tracking, and system health) in a layered architecture while keeping work tools (`Nextcloud` and `ONLYOFFICE Desktop`) completely separate.

## Architecture Overview

- **Layer 0 — Core Ship (`app/`, `packages/harrbor_core`, `packages/harrbor_design`):** Hub shell, adaptive navigation, Shared vs. Device-Specific settings store, App & Module Manager, reusable design tokens and surface/frame primitives, and a non-removable `StorageProvider` fallback.
- **Layer 1 — Swappable Modules (`packages/mod_*`):**
  - `mod_system` — System telemetry, diagnostics, and release watcher
  - `mod_files` — Swappable file explorer backed by Layer 0 `StorageProvider`
  - `mod_photos` — Swappable Immich photos client
  - `mod_fotosuper` — Cross-platform Foto Scale and Gigapixel queue sub-app
  - `mod_portfolio` — Portfolio allocation, DCA calculator, and dip alerts
- **Layer 2 — External App Adapters (planned in Phase 3):** Windows headless Topaz runner (`Harrbor\apps\topaz\` or existing install), portable EXE launcher, and Android `PackageInstaller` app manager with optional Shizuku silent updates.
- **Layer 3 — Storage & No-KVM Server (planned in Phases 2–5):** 5 TB Google Drive for originals/files, Immich server on VPS SSD for DB/thumbnails, lean `harrbor-api` for auth and settings sync, isolated Team Nextcloud, and encrypted nightly backups.

## Documentation

- **User Guide:** [docs/user/GETTING_STARTED.md](docs/user/GETTING_STARTED.md)
- **Technical Architecture:** [docs/technical/ARCHITECTURE.md](docs/technical/ARCHITECTURE.md)
- **Modules & Adapters:** [docs/technical/MODULES.md](docs/technical/MODULES.md)
- **Design System:** [docs/technical/DESIGN_SYSTEM.md](docs/technical/DESIGN_SYSTEM.md)
- **Contributor / AI Handbook:** [AGENTS.md](AGENTS.md)
- **Changelog:** [CHANGELOG.md](CHANGELOG.md)

## Quick Start

### Prerequisites
- Flutter SDK (stable channel)
- Python 3 (for repository secret scanning)

### Verify Locally

```powershell
# Scan repository for accidental secrets
py -3 tests\test_no_secrets.py

# Analyze and test core packages
cd packages\harrbor_core; flutter pub get; flutter analyze; flutter test
cd ..\harrbor_design; flutter pub get; flutter analyze; flutter test

# Analyze and test the main app
cd ..\..\app; flutter pub get; flutter analyze; flutter test
```

## Public Repository Safety

This repository is public. Never commit `.env` files, API tokens, OAuth secrets, signing keystores, or personal data. Automated secret scanning runs on every push via GitHub Actions.
