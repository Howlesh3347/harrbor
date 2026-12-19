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

- Do **not** hardcode hex colors, border widths, corner radii, or one-off window styles inside module screens.
- Add semantic tokens to `HarrborThemeTokens` in `packages/harrbor_design/lib/src/tokens.dart`.
- Express visual roles as reusable variants (`HarrborSurfaceVariant`, `HarrborWindowFrameVariant`). If a screen needs a black surface with a gold border, use `HarrborWindowFrame(variant: HarrborWindowFrameVariant.framedAccent)` — or define a new semantic variant in `harrbor_design` so every screen using that role stays consistent.
- Follow adaptive layout rules:
  - Desktop (`>= 900px`): side navigation rail, multi-column grids/cards.
  - Mobile (`< 600px`): bottom navigation bar, single-column stacked cards, Back exits viewers directly.

## 3. Copy & Tone Standard

- Keep every visible string concise, neutral, and factual.
- Describe what a button or setting does directly. Avoid overly personal remarks, jokes, emojis in system UI, or internal debug terminology.

## 4. How to Add, Edit, or Remove a Layer 1 Module

### Adding a Module
1. Create `packages/mod_<name>/` with `pubspec.yaml`, `analysis_options.yaml`, and `lib/mod_<name>.dart`.
2. Depend only on `flutter`, `harrbor_core`, and `harrbor_design`.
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
