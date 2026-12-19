# Design Analysis — Cloud File Explorer (`mod_files`)

## Visual References & Patterns Researched
- **Desktop 3-column dark cloud explorer:**
  - Left root sidebar separating `/Personal-Harrbor` (read/write) from `/Work-Nextcloud` (read-only reference), plus a compact Google Drive capacity bar.
  - Center workspace with clickable breadcrumbs, live filename search, and instant `Grid` / `List` view switcher.
  - Right collapsible inspector panel displaying metadata, path, isolation status, and quick actions (`Open with system handler`).
- **Mobile adaptive translation:**
  - Root sidebar collapses into horizontal scope chips (`Personal`, `Work (Read-only)`).
  - Compact scrollable breadcrumbs and touch-friendly rows; tapping a file opens a modal bottom sheet inspector.

## Decisions Applied in Harrbor
1. **One-Way Isolation Visible:** `/Work-Nextcloud` clearly renders a `Read-only` badge so personal and team work boundaries stay unmistakable.
2. **Swappable Safety:** Every external handoff routes through Layer 0 `StorageProvider`, keeping the explorer safely removable.
3. **Neutral Microcopy:** Clear file metadata and concise action labels without debug clutter.
