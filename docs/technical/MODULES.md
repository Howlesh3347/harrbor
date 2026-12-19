# Modules & Adapters

## The `HarrborModule` Contract

Defined in `packages/harrbor_core/lib/src/module_contract.dart`:

- `id`: Stable unique identifier (e.g., `mod_files`).
- `displayName` / `description`: Concise, neutral copy shown in the Hub and App Manager.
- `category`: `ModuleCategory` (`system`, `files`, `media`, `utility`, `finance`).
- `icon`: Material `IconData`.
- `supportedDevices`: Set of `DeviceKind` values (`desktop`, `android`).
- `enabledByDefault`: Initial state before user overrides.
- `isCoreProtected`: When `true`, `ModuleRegistry.uninstall()` refuses removal so essential shell functions stay intact.
- `buildHome(BuildContext context, ModuleHost host)`: Primary view rendered inside the Harrbor window.
- `buildSettings(BuildContext context, ModuleHost host)`: Optional module settings section.
- `runHealthCheck()`: Returns `ModuleHealthReport` (`healthy`, `degraded`, `unavailable`, concise summary).

## Swapping `mod_files` and `mod_photos`

Both `mod_files` and `mod_photos` have `isCoreProtected: false`.

- Disabling or uninstalling `mod_files` removes its Hub tile and falls back to `SystemFallbackStorageProvider` (opening the OS file manager or picker).
- Disabling or uninstalling `mod_photos` leaves the Immich server intact so you can switch seamlessly to the official Immich desktop/mobile app or re-enable `mod_photos` later.

## Cross-Platform Sub-Apps

`mod_fotosuper` supports both `DeviceKind.desktop` and `DeviceKind.android`. On Android it queues upscale/compression jobs and monitors status; on Windows it also coordinates the Layer 2 Gigapixel runner when pending jobs exist.
