# Design Analysis — Hub Home Screen & Radial App Dial

## Visual References & Patterns Researched
- **Dark glassmorphism launcher pattern:**
  - Deep ambient gradient wallpapers with soft radial refraction orbs behind translucent frosted panels (avoiding busy photographic backgrounds that break text legibility).
  - Top and bottom contrast scrims keeping crisp white headings legible regardless of the selected preset.
  - Translucent dark-glass surfaces (`BackdropFilter` blur + hairline white border + soft drop shadow) with a **Lite glass mode** solid-tint fallback for low-power devices.
- **Radial dial & floating dock:**
  - Concentric hairline guides and an active accent arc pointing to the hovered/focused module.
  - Center status hub displaying active module icon, title, category pill, and one-line summary (or idle module count).
  - Touch-friendly nodes (`54–62px`) with tappable labels beneath each icon and smooth `AnimatedPositioned` reflow when modules are enabled/disabled.
  - Centered translucent capsule dock with pinned quick-launch modules, prominent central Dial/Grid toggle, Settings trigger, and horizontal scroll safety on narrow screens.

## Decisions Applied in Harrbor
1. **Four Built-in Dark Presets:** `Midnight Anchor`, `Obsidian Gold`, `Deep Nebula`, and `Slate Horizon`.
2. **Underline-Drop Sync Transition:** Greeting display name updates play a calm underline expand/slide/retract morph (`HarrborUnderlineMorphText`) with zero layout jump.
3. **Instant Local Boot Animation:** Brief anchor emblem fade/scale overlay (`HarrborBootOverlay`) with tap-to-skip and a toggle in Settings.
4. **Device-Scoped Launcher Mode:** Users can set `Dial` on Android and `Grid` on Desktop independently via `SettingsStore`.
