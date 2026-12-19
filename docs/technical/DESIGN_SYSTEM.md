# Design System

`packages/harrbor_design` enforces the **systems and behaviors, never hardcoding** principle across every Harrbor screen.

## Tokens (`HarrborThemeTokens`)

Exposed via `Theme.of(context).extension<HarrborThemeTokens>()` and provided by `HarrborTheme.dark()`:

- **Surfaces:** `canvas`, `surface`, `surfaceElevated`, `surfaceSubtle`
- **Borders:** `borderSubtle`, `borderStrong`, `accentFrameBorder`
- **Text:** `textPrimary`, `textSecondary`, `textMuted`
- **Accents & Status:** `accent`, `statusHealthy`, `statusWarning`, `statusError`
- **Spacing & Radii:** `spaceXs` (4), `spaceSm` (8), `spaceMd` (16), `spaceLg` (24), `spaceXl` (32), `radiusSm` (8), `radiusMd` (12), `radiusLg` (16)
- **Motion:** `motionFast` (150ms), `motionNormal` (240ms)

## Semantic Surfaces & Frames

Instead of styling containers ad hoc:

- `HarrborSurface(variant: ...)`
  - `standard`: Default card background and subtle border.
  - `elevated`: Raised panels and dialogs.
  - `subtle`: Inset sections and quiet containers.
  - `framedAccent`: Dark surface with gold accent border (`accentFrameBorder`).
- `HarrborWindowFrame(variant: ...)`
  - Wraps module panels/windows with consistent header bar, radius, padding, and border behavior.

## Reusable Components

- `HarrborSettingsRow`: Label, optional concise subtitle, optional badge, and trailing control.
- `HarrborStatusBadge`: Semantic status pill (`healthy`, `warning`, `error`, `neutral`).
- `HarrborEmptyState`: Icon, short heading, neutral one-line explanation, optional action button.

## Copy Guidelines

- Prefer short, direct, neutral descriptions ("Manage installed modules and device overrides.").
- Avoid personal commentary, exclamation marks, or internal code names in user-facing strings.
