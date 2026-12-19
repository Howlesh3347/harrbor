# Design System

`packages/harrbor_design` enforces the **systems and behaviors, never hardcoding** principle across every Harrbor screen.

## Tokens (`HarrborThemeTokens`)

Exposed via `Theme.of(context).extension<HarrborThemeTokens>()` and provided by `HarrborTheme.dark()`:

- **Surfaces:** `canvas`, `surface`, `surfaceElevated`, `surfaceSubtle`
- **Glass & Scrims:** `glassFill`, `glassFillLite`, `glassBorder`, `glassHighlight`, `scrimTop`, `scrimBottom`, `glassBlurSigma`
- **Borders:** `borderSubtle`, `borderStrong`, `accentFrameBorder`
- **Text:** `textPrimary`, `textSecondary`, `textMuted`
- **Accents & Status:** `accent`, `statusHealthy`, `statusWarning`, `statusError`
- **Spacing & Radii:** `spaceXs` (4), `spaceSm` (8), `spaceMd` (16), `spaceLg` (24), `spaceXl` (32), `radiusSm` (8), `radiusMd` (12), `radiusLg` (16)
- **Motion:** `motionFast` (150ms), `motionNormal` (240ms), `motionSlow` (420ms)

## Reusable Primitives

### Surfaces & Layout
- `HarrborSurface(variant: standard | elevated | subtle | framedAccent)`
- `HarrborGlassSurface` (frosted blur + `liteMode` solid fallback)
- `HarrborWindowFrame` (standard framed panel with title, subtitle, leading, trailing, divider)
- `HarrborSettingsRow`, `HarrborStatusBadge`, `HarrborEmptyState`

### Hub Shell
- `HarrborWallpaperBackdrop` (4 built-in presets in `HarrborWallpapers`, refraction orbs, crossfade, contrast scrims)
- `HarrborUnderlineMorphText` (underline-drop morph when synced text updates)
- `HarrborBootOverlay` (brief local emblem transition with tap-to-skip)
- `HarrborRadialDial` (responsive ring, center preview hub, tappable nodes & labels, smooth reflow)
- `HarrborFloatingDock` (translucent capsule dock with hover scale and horizontal scroll safety)

### Settings & App Manager
- `HarrborSectionHeader` (tracked uppercase label)
- `HarrborSearchField` (inset dark search field with clear button)
- `HarrborSidebarNavItem` (desktop sidebar active-fill navigation row)
- `HarrborWallpaperSwatchCard` (visual gradient+orb preview tile with selection check)

### System Telemetry & Logs
- `HarrborMetricGaugeCard` (tabular KPI figure, threshold-colored progress bar, status pill)
- `HarrborLogConsole` (monospace container, level filter chips, search box, Copy log action)

### Media Comparison
- `HarrborCompareSlider` (draggable vertical split divider comparing Before vs. After media with side labels)

## Copy Guidelines

- Prefer short, direct, neutral descriptions ("Manage installed modules and device overrides.").
- Avoid personal commentary, exclamation marks, or internal code names in user-facing strings.
