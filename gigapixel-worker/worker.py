"""Harrbor Gigapixel Worker — Windows system-tray daemon for Foto Scale + Topaz Gigapixel 1.5.1.

Claims pending Gigapixel Cloud Upscale jobs from Foto Scale when this PC is online,
opens each original in Topaz Gigapixel, watches for the auto-downloaded cloud output,
converts locally to WebP (q90), and uploads back to Foto Scale for Immich stacking.
"""

from __future__ import annotations

import argparse
import json
import logging
import os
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
RUN_MODES = ("system_startup", "harrbor_startup", "foto_scale_only")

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
    "run_mode": "system_startup",  # "system_startup", "harrbor_startup", "foto_scale_only"
    "max_concurrent": 2,
    "webp_quality": 90,
    "poll_seconds": 10,
    "heartbeat_seconds": 20,
    "idle_exit_seconds": 30,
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
    if cfg.get("run_mode") not in RUN_MODES:
        cfg["run_mode"] = "system_startup"
    return cfg


def save_config(cfg: dict) -> None:
    p = config_path()
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    os.replace(tmp, p)


def startup_shortcut_path() -> Path:
    appdata = Path(os.environ.get("APPDATA", Path.home() / "AppData" / "Roaming"))
    return appdata / "Microsoft" / "Windows" / "Start Menu" / "Programs" / "Startup" / "Harrbor Gigapixel Worker.lnk"


def sync_startup_shortcut(run_mode: str) -> None:
    """Keep Windows Startup shortcut present iff run_mode == 'system_startup'."""
    if os.name != "nt":
        return
    lnk = startup_shortcut_path()
    try:
        if run_mode != "system_startup":
            if lnk.exists():
                lnk.unlink()
            return
        lnk.parent.mkdir(parents=True, exist_ok=True)
        if getattr(sys, "frozen", False):
            target = sys.executable
            args = "--if-queued"
            workdir = str(Path(sys.executable).parent)
        else:
            pyw = Path(sys.executable).with_name("pythonw.exe")
            target = str(pyw if pyw.exists() else Path(sys.executable))
            worker_file = Path(os.environ.get("LOCALAPPDATA", "")) / "HarrborGigapixelWorker" / "worker.py"
            script = str(worker_file if worker_file.exists() else Path(__file__).resolve())
            args = f'"{script}" --if-queued'
            workdir = str(Path(script).parent)
        ps = (
            '$w = New-Object -ComObject WScript.Shell; '
            f'$s = $w.CreateShortcut("{str(lnk)}"); '
            f'$s.TargetPath = "{target}"; '
            f'$s.Arguments = \'{args}\'; '
            f'$s.WorkingDirectory = "{workdir}"; '
            '$s.Description = "Harrbor Gigapixel Cloud Upscale Worker"; '
            '$s.Save()'
        )
        subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps],
            check=False,
            capture_output=True,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
    except Exception as e:
        log.warning("Could not sync startup shortcut: %s", e)


def make_tray_icon_image() -> Image.Image:
    """Generate a crisp 64x64 RGBA tray icon with transparent corners (no black edges)."""
    scale = 4
    size = 64 * scale
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pad = 4 * scale
    d.rounded_rectangle((pad, pad, size - pad, size - pad), radius=16 * scale, fill=(66, 80, 175, 255))
    d.polygon(
        [
            (34 * scale, 12 * scale),
            (20 * scale, 34 * scale),
            (32 * scale, 34 * scale),
            (28 * scale, 52 * scale),
            (44 * scale, 28 * scale),
            (32 * scale, 28 * scale),
        ],
        fill=(255, 255, 255, 255),
    )
    return img.resize((64, 64), Image.LANCZOS)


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
    def __init__(self, exit_when_idle: bool = False):
        self.cfg = load_config()
        self.hostname = socket.gethostname()
        self.worker_id = f"win-{self.hostname.lower()}"
        self.stop_event = threading.Event()
        self.paused = False
        self.exit_when_idle = exit_when_idle
        self.idle_since: float | None = None
        self.last_pending: int = 1 if exit_when_idle else 0
        self.pending_run_mode_push: str | None = None
        self.active_lock = threading.Lock()
        self.active_jobs: dict[str, dict] = {}
        self.ui_lock = threading.Lock()
        self.status_text = "Starting"
        self.tray = None
        self.session = requests.Session()
        self.session.headers["User-Agent"] = "HarrborGigapixelWorker/2.37.2"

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

    def _apply_run_mode(self, mode: str, push_to_server: bool = False) -> None:
        if mode not in RUN_MODES:
            return
        changed = mode != self.cfg.get("run_mode")
        self.cfg["run_mode"] = mode
        save_config(self.cfg)
        if changed:
            sync_startup_shortcut(mode)
        if push_to_server:
            self.pending_run_mode_push = mode

    def check_pending_count(self) -> int:
        if not self.cfg.get("token"):
            return 0
        try:
            r = self.session.get(
                self._url("/api/ext/worker/pending-count"),
                headers=self._headers(),
                timeout=12,
            )
            if r.status_code != 200:
                return 0
            data = r.json() or {}
            srv_mode = data.get("run_mode")
            if srv_mode in RUN_MODES and srv_mode != self.cfg.get("run_mode"):
                self._apply_run_mode(srv_mode, push_to_server=False)
            return int(data.get("pending") or 0)
        except Exception:
            return 0

    def send_heartbeat(self) -> bool:
        if not self.cfg.get("token"):
            self.status_text = "Missing Foto Scale token in config.json"
            return False
        with self.active_lock:
            n_active = len(self.active_jobs)
        payload = {
            "worker_id": self.worker_id,
            "hostname": self.hostname,
            "mode": self.cfg.get("mode", "auto"),
            "active_jobs": n_active,
        }
        if self.pending_run_mode_push in RUN_MODES:
            payload["set_run_mode"] = self.pending_run_mode_push
        try:
            r = self.session.post(
                self._url("/api/ext/worker/heartbeat"),
                headers=self._headers(),
                json=payload,
                timeout=15,
            )
            if r.status_code == 401:
                self.status_text = "Token rejected (401)"
                return False
            r.raise_for_status()
            self.pending_run_mode_push = None
            data = r.json() or {}
            srv_mode = data.get("run_mode")
            if srv_mode in RUN_MODES and srv_mode != self.cfg.get("run_mode"):
                self._apply_run_mode(srv_mode, push_to_server=False)
            self.status_text = f"Online · {n_active} active" if not self.paused else "Paused"
            return True
        except Exception as e:
            self.status_text = f"Offline ({type(e).__name__})"
            return False

    def heartbeat_loop(self) -> None:
        while not self.stop_event.is_set():
            self.send_heartbeat()
            if self.exit_when_idle and not self.paused:
                with self.active_lock:
                    n_active = len(self.active_jobs)
                if n_active > 0 or self.last_pending > 0:
                    self.idle_since = None
                else:
                    if self.idle_since is None:
                        self.idle_since = time.time()
                    elif time.time() - self.idle_since >= float(self.cfg.get("idle_exit_seconds", 30)):
                        log.info("Queue idle for %ss; exiting cleanly.", self.cfg.get("idle_exit_seconds", 30))
                        self.stop_event.set()
                        if self.tray is not None:
                            try:
                                self.tray.stop()
                            except Exception:
                                pass
                        return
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

                try:
                    scale_btn = win.child_window(title=scale, control_type="Button")
                    if scale_btn.exists(timeout=1.5):
                        scale_btn.click_input()
                        time.sleep(0.25)
                except Exception:
                    pass

                try:
                    mod_ctrl = win.child_window(title_re=f".*{model}.*")
                    if mod_ctrl.exists(timeout=1.0):
                        mod_ctrl.click_input()
                        time.sleep(0.25)
                except Exception:
                    pass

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
                            self.last_pending = len(jobs)
                            if jobs:
                                self.idle_since = None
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
        return make_tray_icon_image()

    def run(self, no_tray: bool = False) -> None:
        Path(self.cfg.get("work_dir", DEFAULT_CONFIG["work_dir"])).mkdir(parents=True, exist_ok=True)
        threading.Thread(target=self.heartbeat_loop, daemon=True).start()
        threading.Thread(target=self.poll_loop, daemon=True).start()
        log.info(
            "Harrbor Gigapixel Worker started (worker_id=%s, mode=%s, run_mode=%s, exit_when_idle=%s)",
            self.worker_id,
            self.cfg.get("mode"),
            self.cfg.get("run_mode"),
            self.exit_when_idle,
        )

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

        def set_run_mode(target_mode: str):
            def _handler(icon, item):
                self._apply_run_mode(target_mode, push_to_server=True)
                labels = {
                    "system_startup": "Run on system startup",
                    "harrbor_startup": "Run on Harrbor app startup",
                    "foto_scale_only": "Run from Foto Scale only",
                }
                self.notify_user("Run Mode Updated", labels.get(target_mode, target_mode))
            return _handler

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

        run_mode_menu = pystray.Menu(
            pystray.MenuItem(
                "Run on system startup",
                set_run_mode("system_startup"),
                checked=lambda item: self.cfg.get("run_mode") == "system_startup",
                radio=True,
            ),
            pystray.MenuItem(
                "Run on Harrbor app startup",
                set_run_mode("harrbor_startup"),
                checked=lambda item: self.cfg.get("run_mode") == "harrbor_startup",
                radio=True,
            ),
            pystray.MenuItem(
                "Run from Foto Scale only",
                set_run_mode("foto_scale_only"),
                checked=lambda item: self.cfg.get("run_mode") == "foto_scale_only",
                radio=True,
            ),
        )

        menu = pystray.Menu(
            pystray.MenuItem(lambda item: f"Status: {self.status_text}", None, enabled=False),
            pystray.MenuItem(
                lambda item: f"Mode: {'Auto (UIA)' if self.cfg.get('mode') == 'auto' else 'Assisted'}",
                toggle_mode,
            ),
            pystray.MenuItem("Run Mode", run_mode_menu),
            pystray.MenuItem(lambda item: "Resume" if self.paused else "Pause", toggle_pause),
            pystray.MenuItem("Open Work Folder", open_work),
            pystray.MenuItem("Quit", quit_app),
        )
        self.tray = pystray.Icon("HarrborGigapixelWorker", self.make_tray_icon(), "Harrbor Gigapixel Worker", menu)
        self.tray.run()


def handle_uri(uri: str, worker: GigapixelWorker) -> tuple[bool, bool]:
    """Handle harrbor-worker:// URIs. Returns (should_exit_now, exit_when_idle)."""
    u = urllib.parse.urlsplit(uri.strip())
    action = (u.netloc or u.path.strip("/")).lower()
    if action == "configure":
        q = urllib.parse.parse_qs(u.query)
        mode = (q.get("mode") or [""])[0]
        if mode in RUN_MODES:
            worker._apply_run_mode(mode, push_to_server=False)
            log.info("Configured run_mode=%s via URI.", mode)
        return True, False
    if action == "start":
        pending = worker.check_pending_count()
        if pending <= 0:
            log.info("URI start requested, but queue is empty; exiting immediately.")
            return True, False
        return False, True
    return False, worker.exit_when_idle


def main() -> None:
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument("--no-tray", action="store_true")
    ap.add_argument("--if-queued", action="store_true")
    ap.add_argument("--uri", default="")
    args, _ = ap.parse_known_args()

    worker = GigapixelWorker(exit_when_idle=bool(args.if_queued))
    if args.uri:
        should_exit, exit_idle = handle_uri(args.uri, worker)
        if should_exit:
            return
        worker.exit_when_idle = exit_idle
    elif args.if_queued:
        pending = worker.check_pending_count()
        if pending <= 0:
            log.info("Queue is empty on startup; not keeping worker running.")
            return
    worker.run(no_tray=bool(args.no_tray))


if __name__ == "__main__":
    main()
