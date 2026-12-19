# Getting Started with Harrbor Native

Harrbor Native is a single personal app for **Windows** and **Android**. It gives you one hub to open your personal tools while keeping work apps separate.

## Main Areas

- **Hub:** Shows the modules currently enabled on this device.
- **Settings > App & Module Manager:** Lets you turn modules on or off, check module health, and choose whether a setting applies to **All devices (Shared)** or only **Desktop** / **Android**.

## Included Modules (Phase 0 Foundation)

| Module | What It Does | Can Be Removed? |
| :--- | :--- | :--- |
| **System** | Live server usage, logs, backup status, and upstream release checks. | Core protected |
| **Files** | Unified file explorer for your Google Drive personal folder and work browse view. | Yes (falls back to system Explorer/Files) |
| **Photos** | Native photos client connected to your Immich server. | Yes (swap with official Immich anytime) |
| **Foto Scale** | Cross-platform image compressor (WebP q90) and Gigapixel queue controller. | Yes |
| **Portfolio** | Investment allocation targets, monthly split calculator, and dip alerts. | Yes |

## Desktop vs. Android Settings

Some settings make sense on every device (for example, display name or portfolio targets). Others belong to one device (for example, default module layout or startup behavior).

- **Shared:** Synced between your PC and phone through the lightweight server.
- **Device override:** Applies only to Desktop or only to Android. You can reset an override back to the shared value anytime.

## Work Separation

**Nextcloud** and **ONLYOFFICE Desktop** are intentionally kept outside Harrbor as standalone apps on both Windows and Android. Your personal Harrbor data stays in `/Personal-Harrbor` on Google Drive; team work stays in `/Work-Nextcloud`.
