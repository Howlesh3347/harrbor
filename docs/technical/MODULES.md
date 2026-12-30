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
| `mod_photos` | `PhotosModule` | No | `PhotoLibrary` (all it knows about where pictures are kept), `ServerPhotoLibrary` (Harrbor's server, keeps what was seen on the device), `GridLayout`, `PhotoGrid`, `PhotoViewer`, `CompareView`, `SharpParts` (every pixel), `PhotoActions`; zooming by `aves_magnifier`. Server: `photos.py`, whose `Library` is Immich today |
| `mod_files` | `FilesModule` | No | `DriveRepository`, `SignedOutDriveRepository` (nothing shown until sign-in), `SampleDriveRepository` (tests only), viewers, uploads, search, Trash, 3-column desktop / mobile sheet, read-only work root |
| `mod_photos` | `PhotosModule` | No | `PhotoLibrarySource`, `SampleImmichPhotoSource`, zoom density grid, swipe viewer, compare slider |
| `mod_fotosuper` | `FotoSuperModule` | No | `FotoQueueController`, `GigapixelModel`, `GigapixelScale`, `WorkerStartupMode`, retry/clear actions |
