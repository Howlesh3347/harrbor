# Harrbor Gigapixel Worker (Windows)

Runs in the Windows system tray and links Foto Scale's persistent upscale queue on your Umbrel VPS with **Topaz Gigapixel 1.5.1** on your Windows PC.

## How it works
1. Sends heartbeats every 20s to `/api/ext/worker/heartbeat` (so Immich shows `PC Gigapixel Worker: Online`).
2. Claims up to 2 pending upscale jobs and downloads the originals into `D:\Harrbor-Upscale\work\<job_id>\`.
3. Opens each image in `D:\Programs\Topaz Gigapixel\Topaz Gigapixel.exe` and triggers **Cloud render** (`Auto` UIA mode, falling back cleanly to `Assisted` notification if needed).
4. Watches `D:\Harrbor-Upscale\work\<job_id>\` (and optional `extra_output_dir`) for the finished cloud download, converts locally to **WebP (q90)**, uploads to `/api/ext/worker/jobs/<id>/result` with retry backoff, and cleans up temporary files.

## Configuration
Edit `%APPDATA%\HarrborGigapixelWorker\config.json`:
- `server_url`: Your Foto Scale URL (`https://howlesh-foto-scale.harrbor.com`)
- `token`: Your Foto Scale capture token from **Foto Scale > Devices**
- `gigapixel_exe`: Path to `Topaz Gigapixel.exe`
- `mode`: `"auto"` (UI automation) or `"assisted"` (opens in Gigapixel with a toast reminder)
