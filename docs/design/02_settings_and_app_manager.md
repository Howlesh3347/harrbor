# Design Analysis — Settings & App Manager

## Visual References & Patterns Researched
- **Desktop utility pattern (Linear / Raycast / macOS Settings):**
  - Deep obsidian canvas (`#0A0B0D`), elevated card surfaces (`#14161A`), subtle hairline borders (`#262A33`) rather than heavy drop shadows.
  - Fixed `240px` left category sidebar with compact icon+label rows and active-pill highlight.
  - Inset live search bar at the top to filter settings and modules immediately without hunting through nested submenus.
  - Small tracked uppercase section labels placed above grouped inset cards.
- **Mobile adaptive translation:**
  - Desktop sidebar collapses into a horizontal scrollable chip bar (`All`, `Appearance`, `Apps & Modules`, `Storage & Sync`, `System & Health`).
  - Grouped cards remain identical with generous `44–48px` tap targets.

## Decisions Applied in Harrbor
1. **Explicit Scope Control:** Every setting respects **Shared** (synced across devices) vs. **Desktop/Android override**, clearly badged with a one-tap **Reset** action.
2. **Visual Wallpaper Selection:** Replace the plain dropdown with miniature gradient+orb swatch tiles (`HarrborWallpaperSwatchCard`) with an accent border on the active preset.
3. **Module Safety & Diagnostics:** App & Module Manager includes a **Run health checks** button surfacing live status badges per module and an explicit **Uninstall** confirmation dialog for removable modules (`mod_files`, `mod_photos`, etc.). Protected core modules cannot be disabled or removed.
4. **Concise Neutral Copy:** Short factual labels and one-line helper text describing what each control does.
