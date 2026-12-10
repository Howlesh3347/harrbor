"""Harrbor Gigapixel Worker — Windows system-tray daemon for Foto Scale + Topaz Gigapixel 1.5.1.

Claims pending Gigapixel Cloud Upscale jobs from Foto Scale when this PC is online,
opens each original in Topaz Gigapixel, watches for the auto-downloaded cloud output,
converts locally to WebP (q90), and uploads back to Foto Scale for Immich stacking.
"""

from __future__ import annotations

import json
import logging
import os
import queue
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.parse
from pathlib import Path

import requests
from PIL import Image, ImageDraw

try:
    import pystray
except Exception:  # pragma: no cover - headless test environment
    pystray = None

try:
    from pywinauto import Application
except Exception:
    Application = None

Image.MAX_IMAGE_PIXELS = None
WEBP_MAX_SIDE = 16383
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".tif", ".tiff", ".bmp"}

LOG_DIR = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "HarrborGigapixelWorker" / "logs"
LOG_DIR.mkdir(parents=True, exist_ok=True)
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[
        logging.FileHandler(LOG_DIR / "worker.log", encoding="utf-8"),
        logging.StreamHandler(sys.stdout),
    ],
)
log = logging.getLogger("gigapixel-worker")


def config_path() -> Path:
    base = Path(os.environ.get("APPDATA", Path.home() / "AppData" / "Roaming"))
    return base / "HarrborGigapixelWorker" / "config.json"


DEFAULT_CONFIG = {
    "server_url": "https://howlesh-foto-scale.harrbor.com",
    "token": "",
    "gigapixel_exe": r"D:\Programs\Topaz Gigapixel\Topaz Gigapixel.exe",
    "work_dir": r"D:\Harrbor-Upscale\work",
    "extra_output_dir": "",
    "mode": "auto",  # "auto" (UIA) or "assisted"
    "max_concurrent": 2,
    "webp_quality": 90,
    "poll_seconds": 10,
    "heartbeat_seconds": 20,
}


def load_config() -> dict:
    p = config_path()
    p.parent.mkdir(parents=True, exist_ok=True)
    cfg = dict(DEFAULT_CONFIG)
    if p.exists():
        try:
            saved = json.loads(p.read_text(encoding="utf-8"))
            if isinstance(saved, dict):
                cfg.update({k: v for k, v in saved.items() if k in DEFAULT_CONFIG})
        except Exception as e:
            log.warning("Could not parse config.json: %s", e)
    else:
        p.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    return cfg


def save_config(cfg: dict) -> None:
    p = config_path()
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    os.replace(tmp, p)


def convert_to_webp_q90(src_path: str | Path, dst_path: str | Path, quality: int = 90) -> Path:
    """Convert downloaded image to WebP q90 locally to save ~85-90% upload bandwidth."""
    src_path = Path(src_path)
    dst_path = Path(dst_path)
    with Image.open(src_path) as im:
        icc = im.info.get("icc_profile")
        exif = im.info.get("exif")
        if im.mode in ("LA", "PA") or (im.mode == "P" and "transparency" in im.info):
            im = im.convert("RGBA")
        elif im.mode not in ("RGB", "RGBA"):
            im = im.convert("RGB")
        if max(im.size) > WEBP_MAX_SIDE:
            # Exceeds WebP max pixel side (16383); save high-quality JPEG fallback for server handling
            jpg_dst = dst_path.with_suffix(".jpg")
            rgb = im.convert("RGB") if im.mode != "RGB" else im
            kw = {"quality": 95, "subsampling": 0, "optimize": True}
            if icc:
                kw["icc_profile"] = icc
            rgb.save(jpg_dst, "JPEG", **kw)
            return jpg_dst
        kw = {"quality": int(quality), "method": 4}
        if icc:
            kw["icc_profile"] = icc
        if exif:
            kw["exif"] = exif
        tmp = dst_path.with_suffix(".webp.part")
        im.save(tmp, "WEBP", **kw)
        os.replace(tmp, dst_path)
        return dst_path


def find_completed_output(job_dir: Path, input_path: Path, extra_dir: Path | None, job_id: str) -> Path | None:
    """Locate Gigapixel's newly created output in the job folder (or shared custom output folder)."""
    candidates: list[Path] = []
    search_roots = [(job_dir, False)]
    if extra_dir and extra_dir.is_dir():
        search_roots.append((extra_dir, True))

    prefix = f"fs_{job_id}_"
    for root, require_prefix in search_roots:
        if not root.exists():
            continue
        for entry in root.iterdir():
            if not entry.is_file():
                continue
            if entry.resolve() == input_path.resolve():
                continue
            if entry.name.startswith("output.") or entry.name.endswith(".part"):
                continue
            if entry.suffix.lower() not in IMAGE_EXTS:
                continue
            if require_prefix and not entry.name.startswith(prefix):
                continue
            candidates.append(entry)
    if not candidates:
        return None
    candidates.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    return candidates[0]


def wait_file_stable(path: Path, settle_seconds: float = 2.5, timeout: float = 120.0) -> bool:
    """Return True once file size > 0 stays unchanged and the file can be opened read-only."""
    deadline = time.time() + timeout
    prev_size = -1
    while time.time() < deadline:
        try:
            st = path.stat()
            size = st.st_size
            if size > 0 and size == prev_size:
                with open(path, "rb"):
                    return True
            prev_size = size
        except OSError:
            prev_size = -1
        time.sleep(settle_seconds)
    return False


class GigapixelWorker:
    def __init__(self):
        self.cfg = load_config()
        self.hostname = socket.gethostname()
        self.worker_id = f"win-{self.hostname.lower()}"
        self.stop_event = threading.Event()
        self.paused = False
        self.active_lock = threading.Lock()
        self.active_jobs: dict[str, dict] = {}
        self.ui_lock = threading.Lock()
        self.status_text = "Starting"
        self.tray = None
        self.session = requests.Session()
        self.session.headers["User-Agent"] = "HarrborGigapixelWorker/2.37.0"

    def _headers(self) -> dict:
        return {"X-Foto-Scale-Token": self.cfg.get("token", "")}

    def _url(self, path: str) -> str:
        return self.cfg["server_url"].rstrip("/") + path

    def notify_user(self, title: str, msg: str) -> None:
        log.info("[%s] %s", title, msg)
        if self.tray is not None:
            try:
                self.tray.notify(msg[:240], title[:60])
            except Exception:
                pass

    def send_heartbeat(self) -> bool:
        if not self.cfg.get("token"):
            self.status_text = "Missing Foto Scale token in config.json"
            return False
        with self.active_lock:
            n_active = len(self.active_jobs)
        try:
            r = self.session.post(
                self._url("/api/ext/worker/heartbeat"),
                headers=self._headers(),
                json={
                    "worker_id": self.worker_id,
                    "hostname": self.hostname,
                    "mode": self.cfg.get("mode", "auto"),
                    "active_jobs": n_active,
                },
                timeout=15,
            )
            if r.status_code == 401:
                self.status_text = "Token rejected (401)"
                return False
            r.raise_for_status()
            self.status_text = f"Online · {n_active} active" if not self.paused else "Paused"
            return True
        except Exception as e:
            self.status_text = f"Offline ({type(e).__name__})"
            return False

    def heartbeat_loop(self) -> None:
        while not self.stop_event.is_set():
            self.send_heartbeat()
            self.stop_event.wait(max(5, int(self.cfg.get("heartbeat_seconds", 20))))

    def report_progress(self, jid: str, status: str, error: str = "") -> None:
        try:
            self.session.post(
                self._url(f"/api/ext/worker/jobs/{urllib.parse.quote(jid)}/progress"),
                headers=self._headers(),
                json={"worker_id": self.worker_id, "status": status, "error": error},
                timeout=20,
            )
        except Exception:
            pass

    def _automate_gigapixel(self, input_path: Path, model: str, scale: str) -> bool:
        """Open file in Topaz Gigapixel and click scale/model/Cloud render via UIA if available."""
        exe = self.cfg.get("gigapixel_exe", "")
        if not exe or not os.path.isfile(exe):
            raise FileNotFoundError(f"Topaz Gigapixel.exe not found at {exe}")

        with self.ui_lock:
            subprocess.Popen([exe, str(input_path)], close_fds=True)
            time.sleep(3.0)
            if self.cfg.get("mode", "auto") != "auto" or Application is None:
                self.notify_user(
                    "Gigapixel Assisted Mode",
                    f"Opened {input_path.name}. Set {model} {scale} and click Cloud render.",
                )
                return False
            try:
                try:
                    app = Application(backend="uia").connect(title_re=".*Topaz Gigapixel.*", timeout=10)
                except Exception:
                    app = Application(backend="uia").connect(path=exe, timeout=8)
                win = app.top_window()
                win.set_focus()
                time.sleep(0.8)

                # Select scale button (6x, 4x, 2x, 1x) if exposed by QML UIA
                try:
                    scale_btn = win.child_window(title=scale, control_type="Button")
                    if scale_btn.exists(timeout=1.5):
                        scale_btn.click_input()
                        time.sleep(0.25)
                except Exception:
                    pass

                # Select requested model if exposed directly or inside version dropdown
                try:
                    mod_ctrl = win.child_window(title_re=f".*{model}.*")
                    if mod_ctrl.exists(timeout=1.0):
                        mod_ctrl.click_input()
                        time.sleep(0.25)
                except Exception:
                    pass

                # Click "Cloud render"
                cloud_btn = win.child_window(title_re=".*Cloud render.*")
                if cloud_btn.exists(timeout=4.0):
                    cloud_btn.click_input()
                    log.info("Triggered Cloud render via UIA for %s", input_path.name)
                    return True
            except Exception as e:
                log.warning("UIA automation fallback for %s: %s", input_path.name, e)

            self.notify_user(
                "Click Cloud render in Gigapixel",
                f"Loaded {input_path.name} ({model} · {scale}). Click 'Cloud render' to process.",
            )
            return False

    def run_job(self, job: dict) -> None:
        jid = job["id"]
        work_root = Path(self.cfg.get("work_dir", DEFAULT_CONFIG["work_dir"]))
        job_dir = work_root / jid
        job_dir.mkdir(parents=True, exist_ok=True)
        extra_dir = Path(self.cfg["extra_output_dir"]) if self.cfg.get("extra_output_dir") else None

        try:
            orig_name = job.get("original_filename") or f"{jid}.png"
            stem = Path(orig_name).stem or "image"
            ext = Path(orig_name).suffix or ".png"
            safe_stem = "".join(c if c.isalnum() or c in "._- " else "_" for c in stem)[:80] or "image"
            input_path = job_dir / f"fs_{jid}_{safe_stem}{ext}"

            log.info("Job %s: downloading source (%s · %s)", jid, job["model"], job["scale"])
            with self.session.get(
                self._url(f"/api/ext/worker/jobs/{urllib.parse.quote(jid)}/source"),
                headers=self._headers(),
                stream=True,
                timeout=180,
            ) as r:
                r.raise_for_status()
                with open(input_path, "wb") as fp:
                    for chunk in r.iter_content(chunk_size=65536):
                        if chunk:
                            fp.write(chunk)

            self.report_progress(jid, "upscaling")
            self._automate_gigapixel(input_path, job["model"], job["scale"])

            # Wait up to 45 minutes for Cloud render to download output into job_dir or extra_dir
            deadline = time.time() + 2700
            last_ping = time.time()
            out_img: Path | None = None
            while not self.stop_event.is_set() and time.time() < deadline:
                cand = find_completed_output(job_dir, input_path, extra_dir, jid)
                if cand and wait_file_stable(cand):
                    out_img = cand
                    break
                if time.time() - last_ping > 180:
                    self.report_progress(jid, "upscaling")
                    last_ping = time.time()
                self.stop_event.wait(2.5)

            if self.stop_event.is_set():
                return
            if out_img is None:
                self.report_progress(jid, "failed", "Timed out waiting for Gigapixel output")
                return

            log.info("Job %s: converting %s -> WebP q%s", jid, out_img.name, self.cfg.get("webp_quality", 90))
            self.report_progress(jid, "uploading")
            webp_path = convert_to_webp_q90(out_img, job_dir / "output.webp", int(self.cfg.get("webp_quality", 90)))

            # Upload result with exponential retry if connection briefly drops
            for wait_s in (0, 5, 15, 30, 60):
                if wait_s:
                    self.stop_event.wait(wait_s)
                if self.stop_event.is_set():
                    return
                try:
                    with open(webp_path, "rb") as fp:
                        res = self.session.post(
                            self._url(f"/api/ext/worker/jobs/{urllib.parse.quote(jid)}/result"),
                            headers=self._headers(),
                            files={"file": (webp_path.name, fp, "image/webp")},
                            timeout=300,
                        )
                    if res.status_code == 200:
                        log.info("Job %s: uploaded and stacked in Immich", jid)
                        self.notify_user("Upscale Finished", f"{orig_name} ({job['model']} {job['scale']}) stacked in Immich.")
                        shutil.rmtree(job_dir, ignore_errors=True)
                        return
                    if 400 <= res.status_code < 500:
                        self.report_progress(jid, "failed", f"Server rejected result ({res.status_code})")
                        return
                except Exception as e:
                    log.warning("Job %s upload retry due to %s", jid, e)
            self.report_progress(jid, "failed", "Upload failed after retries")
        except Exception as e:
            log.exception("Job %s error", jid)
            self.report_progress(jid, "failed", str(e))
        finally:
            with self.active_lock:
                self.active_jobs.pop(jid, None)

    def poll_loop(self) -> None:
        while not self.stop_event.is_set():
            if not self.paused and self.cfg.get("token"):
                max_c = max(1, min(4, int(self.cfg.get("max_concurrent", 2))))
                with self.active_lock:
                    free_slots = max_c - len(self.active_jobs)
                if free_slots > 0:
                    try:
                        r = self.session.post(
                            self._url("/api/ext/worker/claim"),
                            headers=self._headers(),
                            json={
                                "worker_id": self.worker_id,
                                "hostname": self.hostname,
                                "mode": self.cfg.get("mode", "auto"),
                                "active_jobs": len(self.active_jobs),
                                "limit": free_slots,
                            },
                            timeout=20,
                        )
                        if r.status_code == 200:
                            jobs = (r.json() or {}).get("jobs") or []
                            for j in jobs:
                                jid = j["id"]
                                with self.active_lock:
                                    if jid in self.active_jobs:
                                        continue
                                    self.active_jobs[jid] = j
                                threading.Thread(target=self.run_job, args=(j,), daemon=True).start()
                    except Exception:
                        pass
            self.stop_event.wait(max(3, int(self.cfg.get("poll_seconds", 10))))

    def make_tray_icon(self) -> Image.Image:
        img = Image.new("RGBA", (64, 64), (24, 27, 36, 255))
        d = ImageDraw.Draw(img)
        d.rounded_rectangle((4, 4, 60, 60), radius=14, fill=(66, 80, 175, 255))
        d.polygon([(34, 12), (20, 34), (32, 34), (28, 52), (44, 28), (32, 28)], fill=(255, 255, 255, 255))
        return img

    def run(self, no_tray: bool = False) -> None:
        Path(self.cfg.get("work_dir", DEFAULT_CONFIG["work_dir"])).mkdir(parents=True, exist_ok=True)
        threading.Thread(target=self.heartbeat_loop, daemon=True).start()
        threading.Thread(target=self.poll_loop, daemon=True).start()
        log.info("Harrbor Gigapixel Worker started (worker_id=%s, mode=%s)", self.worker_id, self.cfg.get("mode"))

        if no_tray or pystray is None:
            try:
                while not self.stop_event.is_set():
                    time.sleep(1)
            except KeyboardInterrupt:
                self.stop_event.set()
            return

        def toggle_mode(icon, item):
            self.cfg["mode"] = "assisted" if self.cfg.get("mode") == "auto" else "auto"
            save_config(self.cfg)
            self.notify_user("Mode Switched", f"Worker mode is now {self.cfg['mode']}.")

        def toggle_pause(icon, item):
            self.paused = not self.paused
            self.send_heartbeat()

        def open_work(icon, item):
            wd = self.cfg.get("work_dir", DEFAULT_CONFIG["work_dir"])
            os.makedirs(wd, exist_ok=True)
            os.startfile(wd)

        def quit_app(icon, item):
            self.stop_event.set()
            icon.stop()

        menu = pystray.Menu(
            pystray.MenuItem(lambda item: f"Status: {self.status_text}", None, enabled=False),
            pystray.MenuItem(
                lambda item: f"Mode: {'Auto (UIA)' if self.cfg.get('mode') == 'auto' else 'Assisted'}",
                toggle_mode,
            ),
            pystray.MenuItem(lambda item: "Resume" if self.paused else "Pause", toggle_pause),
            pystray.MenuItem("Open Work Folder", open_work),
            pystray.MenuItem("Quit", quit_app),
        )
        self.tray = pystray.Icon("HarrborGigapixelWorker", self.make_tray_icon(), "Harrbor Gigapixel Worker", menu)
        self.tray.run()


def main() -> None:
    no_tray = "--no-tray" in sys.argv
    GigapixelWorker().run(no_tray=no_tray)


if __name__ == "__main__":
    main()
