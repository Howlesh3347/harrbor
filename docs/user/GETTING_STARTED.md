# Getting Started with Harrbor Native

Harrbor Native is a single personal app for **Windows** and **Android**. It gives you one hub to open your personal tools while keeping work apps separate.

## Main Areas

- **Hub:** Dark-glass home screen with ambient wallpaper presets, greeting animation, a radial **App Dial** (toggleable to **Grid**), and a floating capsule dock for pinned modules and Settings.
- **Settings & App Manager:** Categorized sidebar on desktop (chips on mobile) with live search, visual wallpaper swatches, greeting mode controls, lite glass mode, module health checks, safe removable-module uninstall, and **Shared vs. Desktop/Android override** scope controls.

## Included Modules

| Module | What It Does | Can Be Removed? |
| :--- | :--- | :--- |
| **System** | CPU, memory, VPS SSD, and Google Drive gauges; filterable copyable logs; backup summary; upstream Umbrel release watcher. | Core protected |
| **Files** | Cloud file explorer with `/Personal-Harrbor` (read/write) and `/Work-Nextcloud` (read-only), breadcrumbs, search, Grid/List toggle, and inspector. | Yes (falls back to system Explorer/Files) |
| **Photos** | Date-grouped gallery backed directly by Google Drive + `_thumbs/` (no Immich Server needed), variable zoom density, arrow-free swipe viewer (direct Back exit), and Before/After comparison slider. | Yes |
| **Foto Scale** | Cross-platform queue for Wonder 4 / 6x / WebP q90 upscaling, compress-only jobs, and Desktop worker startup mode settings. | Yes |
| **Portfolio** | Zero-custody PKR allocation tracker (35/25/20/20 defaults), interactive 80/20 DCA calculator, Dip Reserve cap warning, drawdown alerts, drift checks, dividend recycler, and news summaries. | Yes |

## Desktop vs. Android Settings

Some settings apply to every device (such as display name or wallpaper). Others can differ between desktop and phone (such as `Dial` vs. `Grid` layout or lite glass mode).

- **Shared:** Synced between your PC and phone through `harrbor-api`.
- **Device override:** Applies only to Desktop or only to Android. Use **Reset** anytime to inherit the shared value again.

## Work Separation

**Nextcloud** and **ONLYOFFICE Desktop** stay completely outside Harrbor as standalone apps on both Windows and Android (no Android Work Profile required). Personal data lives in `/Personal-Harrbor` on Google Drive; team work lives in `/Work-Nextcloud`.
