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

## Semantic Surfaces & Frames

Instead of styling containers ad hoc:

- `HarrborSurface(variant: ...)`
  - `standard`: Default card background and subtle border.
  - `elevated`: Raised panels and dialogs.
  - `subtle`: Inset sections and quiet containers.
  - `framedAccent`: Dark surface with gold accent border (`accentFrameBorder`).
- `HarrborGlassSurface`
  - Frosted dark-glass surface (`BackdropFilter` blur + translucent fill + 1px hairline border + soft shadow).
  - Supports `liteMode: true` to switch cleanly to a solid dark tint without blur.
- `HarrborWindowFrame(variant: ...)`
  - Wraps module panels/windows with consistent header bar, radius, padding, and border behavior.

## Hub Shell Primitives

- `HarrborWallpaperBackdrop`: Ambient dark wallpaper presets (`HarrborWallpapers`) with radial color refraction orbs, smooth crossfade, and top/bottom legibility scrims.
- `HarrborUnderlineMorphText`: Smooth underline-drop swap transition when a synced name/label changes after initial render.
- `HarrborBootOverlay`: Instant local opening emblem animation with tap-to-skip and clean fade dismissal.
- `HarrborRadialDial`: Responsive dark-glass radial App Dial (`280–440px`) with concentric ring guides, active arc indicator, center preview hub, hover/focus states, and smooth node reflow when modules are added or removed.
- `HarrborFloatingDock`: Centered translucent capsule dock with hover scaling, prominent central toggle button, and horizontal scroll safety on narrow screens.

## Reusable Components

- `HarrborSettingsRow`: Label, optional concise subtitle, optional badge, and trailing control.
- `HarrborStatusBadge`: Semantic status pill (`healthy`, `warning`, `error`, `neutral`).
- `HarrborEmptyState`: Icon, short heading, neutral one-line explanation, optional action button.

## Copy Guidelines

- Prefer short, direct, neutral descriptions ("Manage installed modules and device overrides.").
- Avoid personal commentary, exclamation marks, or internal code names in user-facing strings.
