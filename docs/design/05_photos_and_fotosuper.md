# Design Analysis — Photos (`mod_photos`) & Foto Scale (`mod_fotosuper`)

## Visual References & Patterns Researched
- **Photo timeline, zoom grid & viewer (Immich / Aves / mobile gallery patterns):**
  - Chronological date-grouped sections with variable-density zoom controls (`1–6` columns desktop, `1–5` columns mobile) so users can scan dense contact sheets or large previews smoothly.
  - Stacked images display a clear stack badge (`2x` / `Stacked`) indicating an original + upscaled pair.
  - Immersive swipe-only `PageView` lightbox with **no left/right arrow clutter**. The **Back** button exits straight back to the timeline rather than stepping through previously swiped photos.
  - Original-quality **Before / After comparison slider** with draggable handle and clear side labels (`Original` vs. `Upscaled 6x`).
- **Batch upscaler & queue processor (Foto Scale / Gigapixel Queuer):**
  - Desktop Master-Detail layout: global model/scale/startup configuration panel on the left, live status card queue on the right.
  - Mobile stacked layout: compact summary + queue cards with collapsible controls.
  - Distinct state badges (`Queued`, `Processing`, `Completed`, `Failed`), ETA/scale metadata, and quick actions (`Retry`, `Clear completed`).

## Decisions Applied in Harrbor
1. **Consistent Defaults:** `Wonder 4`, `6x`, `WebP q90`, plus a dedicated `Compress WebP q90` action for size-only reductions.
2. **Smart Startup Control:** Dropdown for `System startup`, `Harrbor startup`, or `Foto Scale only`, explicitly stating that the worker starts only when pending jobs exist.
3. **Cross-Platform Sub-App:** Both desktop and Android open the queue; Android displays a clear notice that Topaz execution runs on Desktop Harrbor.
