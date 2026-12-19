# Changelog

All notable changes to Harrbor Native are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-19

### Added
- Clean modular Flutter monorepo scaffold for Windows and Android (`app/` + `packages/`).
- `packages/harrbor_core` with `HarrborModule` contract, `SettingsStore` (Shared vs. Device-Specific overrides), non-removable `StorageProvider` fallback, and `ModuleRegistry` with core protection guards.
- `packages/harrbor_design` with `HarrborThemeTokens`, `HarrborTheme.dark()`, semantic `HarrborSurface` and `HarrborWindowFrame` variants, and reusable `HarrborSettingsRow`, `HarrborStatusBadge`, and `HarrborEmptyState` components.
- Starter Layer 1 module packages: `mod_system`, `mod_files`, `mod_photos`, `mod_fotosuper`, and `mod_portfolio`.
- Adaptive Harrbor Hub shell in `app/` with side-rail desktop layout (`>= 900px`), bottom-bar mobile layout (`< 600px`), and **Settings > App & Module Manager** with Desktop/Android scope toggles.
- Dual documentation structure (`docs/user/`, `docs/technical/`), `AGENTS.md` contributor handbook, and extended `tests/test_no_secrets.py` scanner.
- GitHub Actions CI (`ci.yml`) and tagged release (`release.yml`) workflows for automated analysis, tests, Android APK, and Windows builds.
