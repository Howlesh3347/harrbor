# Third-party dependencies

Packages Harrbor uses beyond the Flutter SDK, and why. Rules for adding one are in `AGENTS.md` (Third-Party Packages).

| Package | Used in | Why |
|---|---|---|
| `material_ui` | all packages | Decoupled Material library for Flutter 3.50 |
| `cupertino_icons` | `app` | Icon font required by the Flutter template |
| `media_kit`, `media_kit_video`, `media_kit_libs_video` | `harrbor_media` (used by Files and Photos) | Video and audio playback with streaming and seeking (libmpv) |
| `aves_magnifier` (copy in `packages/`) | `mod_photos` | Zooming and swiping of pictures, from the Aves gallery, BSD 3-Clause |
| `equatable`, `vector_math` | `aves_magnifier` | Used by it |
| `pdfrx` | `mod_files` | PDF viewing, and read-only previews of Office files converted to PDF |
| `flutter_markdown_plus` | `mod_files`, `app` | Rendering Markdown files and app descriptions |
| `file_picker` | `mod_files`, `mod_photos` | Choosing files to upload |
| `desktop_drop` | `mod_files`, `mod_photos` | Drag-and-drop upload on Windows |
| `open_filex` | `mod_files` | Opening a file in another app on Android |
| `crypto` | `mod_files`, `app` | Stable cache keys for recently opened files; checking update downloads |
| `archive` | `app` | Unpacking updates inside the app, without starting a console tool |
| `webview_flutter`, `webview_flutter_android` | `app` | Server apps in a Harrbor window on Android |
| `webview_win_floating` | `app` | The same on Windows. Windows draws the page itself with WebView2; `webview_flutter_windows` filmed it into a texture, which stuttered |
| `ffi` | `harrbor_core` | Calling the Windows shell to open files and programs without a console window |

## Server (harrbor-api)

| Package or tool | Why |
|---|---|
| `fastapi`, `uvicorn`, `python-multipart` | API server |
| `Pillow`, `pillow-heif` | Image thumbnails, including iPhone HEIC photos |
| `pyvips` | Smaller versions of pictures of 100 megapixels, without holding them in memory |
| `httpx` | Calls the Gotenberg document converter; test client |
| `ffmpeg` (apt) | Video thumbnails |
| `poppler-utils` (apt) | PDF thumbnails (`pdftoppm`) |
| `7zip` / `p7zip-full` (apt) | Listing and extracting 7z and RAR archives |
| Gotenberg (separate container, optional) | Converts Office files to PDF for read-only previews |
