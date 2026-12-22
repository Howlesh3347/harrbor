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

## Current Layer 1 Modules

| Package | Class | Protected | Key Components |
| :--- | :--- | :--- | :--- |
| `mod_system` | `SystemModule` | Yes | `SystemDataSource`, `PreviewSystemDataSource`, bento gauges, log console, backup & Umbrel watcher |
| `mod_files` | `FilesModule` | No | `DriveRepository`, `SignedOutDriveRepository` (nothing shown until sign-in), `SampleDriveRepository` (tests only), viewers, uploads, search, Trash, 3-column desktop / mobile sheet, read-only work root |
| `mod_photos` | `PhotosModule` | No | `PhotoLibrarySource`, `SampleImmichPhotoSource`, zoom density grid, swipe viewer, compare slider |
| `mod_fotosuper` | `FotoSuperModule` | No | `FotoQueueController`, `GigapixelModel`, `GigapixelScale`, `WorkerStartupMode`, retry/clear actions |
| `mod_portfolio` | `PortfolioModule` | No | `PortfolioConfig`, `PortfolioEngine`, DCA calculator, drift & drawdown cooldowns, dividend recycler |

## Swapping `mod_files` and `mod_photos`

Both `mod_files` and `mod_photos` have `isCoreProtected: false`.

- Disabling or uninstalling `mod_files` removes its Hub tile and falls back to `SystemFallbackStorageProvider` (opening the OS file manager or picker).
- Disabling or uninstalling `mod_photos` leaves the Immich server intact so you can switch seamlessly to the official Immich desktop/mobile app or re-enable `mod_photos` later.
