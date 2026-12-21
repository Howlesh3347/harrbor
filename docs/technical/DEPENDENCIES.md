# Third-party dependencies

Packages Harrbor uses beyond the Flutter SDK, and why. Rules for adding one are in `AGENTS.md` (Third-Party Packages).

| Package | Used in | Why |
|---|---|---|
| `material_ui` | all packages | Decoupled Material library for Flutter 3.50 |
| `cupertino_icons` | `app` | Icon font required by the Flutter template |

## Server (harrbor-api)

| Package or tool | Why |
|---|---|
| `fastapi`, `uvicorn`, `python-multipart` | API server |
| `Pillow`, `pillow-heif` | Image thumbnails, including iPhone HEIC photos |
| `httpx` | Calls the Gotenberg document converter; test client |
| `ffmpeg` (apt) | Video thumbnails |
| `poppler-utils` (apt) | PDF thumbnails (`pdftoppm`) |
| `7zip` / `p7zip-full` (apt) | Listing and extracting 7z and RAR archives |
| Gotenberg (separate container, optional) | Converts Office files to PDF for read-only previews |
