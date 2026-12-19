# Design Analysis — System Telemetry Dashboard

## Visual References & Patterns Researched
- **Dark NOC / server monitor bento layout:**
  - Deep obsidian canvas (`#0A0B0D`), elevated card surfaces (`#14161A`), subtle hairline borders (`#262A33`).
  - Top row of 4 balanced KPI cards (`CPU`, `Memory`, `Storage`, `Host Status`) using tabular numerals and muted semantic status colors (green healthy, amber warning, red error).
  - Dedicated monospace log console card with level filter chips (`All`, `Info`, `Warn`, `Error`), inline search field, color-coded severity rows, and a one-click `Copy log` action.
  - Lower row pairing encrypted backup status with upstream `getumbrel/umbrel` release watcher notes.

## Decisions Applied in Harrbor
1. **No-KVM Guarantee:** All telemetry and `harrbor-api` endpoints run cleanly in standard Linux userspace without virtualization requirements.
2. **Storage Clarity:** Storage card distinguishes VPS SSD capacity (databases, Redis, Immich thumbnails) from 5 TB Google Drive (bulk originals and documents).
3. **Calm Log Inspection:** Copyable monospace logs filter locally with zero network round-trips.
4. **Umbrel Watcher Without Running UmbrelOS:** Displays latest upstream releases from `getumbrel/umbrel` and `getumbrel/umbrel-apps` strictly for reference.
