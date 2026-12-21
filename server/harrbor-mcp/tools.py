"""Full-control host tools and secret-safe audit logging for Harrbor MCP."""

from __future__ import annotations

import base64
import json
import os
import platform
import shutil
import signal
import stat as stat_mod
import subprocess
import threading
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

MAX_CMD_OUTPUT_BYTES = 1 * 1024 * 1024  # 1 MB per stream
MAX_CMD_TIMEOUT_SECONDS = 30 * 60  # 30 minutes
MAX_READ_BYTES = 5 * 1024 * 1024  # 5 MB per read_file call
MAX_JOB_OUTPUT_BYTES = 1 * 1024 * 1024  # 1 MB per job_output call
JOBS_ROOT = Path(os.environ.get("HARRBOR_MCP_JOBS_DIR", "/tmp/harrbor-mcp-jobs"))


class AuditLogger:
    """Appends one JSON line per tool call; never records file contents or secrets."""

    def __init__(self, log_path: Path) -> None:
        self.log_path = Path(log_path)
        self._lock = threading.Lock()

    def log(
        self,
        *,
        tool: str,
        args_summary: str,
        ok: bool,
        exit_code: int | None = None,
        duration_ms: int = 0,
    ) -> None:
        entry = {
            "ts": datetime.now(timezone.utc).isoformat(),
            "tool": tool,
            "args": args_summary[:240],
            "ok": ok,
            "exit_code": exit_code,
            "duration_ms": duration_ms,
        }
        line = json.dumps(entry, ensure_ascii=False) + "\n"
        with self._lock:
            try:
                self.log_path.parent.mkdir(parents=True, exist_ok=True)
                with self.log_path.open("a", encoding="utf-8") as fh:
                    fh.write(line)
            except OSError:
                pass


def _truncate_bytes(data: bytes, limit: int) -> tuple[bytes, bool]:
    if len(data) <= limit:
        return data, False
    return data[:limit], True


def _decode_stream(data: bytes, limit: int) -> tuple[str, bool]:
    sliced, truncated = _truncate_bytes(data, limit)
    text = sliced.decode("utf-8", errors="replace")
    if truncated:
        text += f"\n\n[TRUNCATED: output exceeded {limit} bytes (original {len(data)} bytes)]"
    return text, truncated


def _build_env(extra: dict[str, str] | None) -> dict[str, str]:
    merged = os.environ.copy()
    # Strip MCP's own master key from child processes unless explicitly overridden.
    merged.pop("HARRBOR_MCP_MASTER_KEY", None)
    if extra:
        for k, v in extra.items():
            merged[str(k)] = str(v)
    return merged


class BackgroundJobManager:
    """Manages detached long-running shell jobs with persistent output logs."""

    def __init__(self, jobs_root: Path = JOBS_ROOT) -> None:
        self.jobs_root = Path(jobs_root)
        self._lock = threading.Lock()
        self._procs: dict[str, subprocess.Popen[bytes]] = {}

    def start(
        self,
        command: str,
        *,
        cwd: str | None = None,
        env: dict[str, str] | None = None,
    ) -> dict[str, Any]:
        job_id = f"job_{uuid.uuid4().hex[:12]}"
        job_dir = self.jobs_root / job_id
        job_dir.mkdir(parents=True, exist_ok=True)
        out_path = job_dir / "output.log"
        meta_path = job_dir / "meta.json"
        started_at = datetime.now(timezone.utc).isoformat()
        out_fh = out_path.open("wb")
        try:
            proc = subprocess.Popen(
                ["/bin/bash", "-lc", command],
                cwd=cwd or None,
                env=_build_env(env),
                stdout=out_fh,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            )
        except Exception:
            out_fh.close()
            raise
        out_fh.close()
        meta = {
            "job_id": job_id,
            "pid": proc.pid,
            "command": command[:240],
            "cwd": cwd or os.getcwd(),
            "started_at": started_at,
            "output_path": str(out_path),
            "exit_code": None,
            "finished_at": None,
        }
        meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
        with self._lock:
            self._procs[job_id] = proc
        return {"job_id": job_id, "pid": proc.pid, "status": "running", "started_at": started_at}

    def _load_meta(self, job_id: str) -> dict[str, Any]:
        meta_path = self.jobs_root / job_id / "meta.json"
        if not meta_path.exists():
            raise FileNotFoundError(f"Unknown job_id: {job_id}")
        return json.loads(meta_path.read_text(encoding="utf-8"))

    def _save_meta(self, job_id: str, meta: dict[str, Any]) -> None:
        meta_path = self.jobs_root / job_id / "meta.json"
        meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")

    def status(self, job_id: str) -> dict[str, Any]:
        meta = self._load_meta(job_id)
        with self._lock:
            proc = self._procs.get(job_id)
        running = False
        exit_code = meta.get("exit_code")
        if proc is not None:
            rc = proc.poll()
            if rc is None:
                running = True
            else:
                exit_code = rc
                if meta.get("exit_code") is None:
                    meta["exit_code"] = rc
                    meta["finished_at"] = datetime.now(timezone.utc).isoformat()
                    self._save_meta(job_id, meta)
        else:
            pid = int(meta["pid"])
            if exit_code is None:
                try:
                    os.kill(pid, 0)
                    running = True
                except OSError:
                    running = False
        out_path = Path(meta["output_path"])
        output_bytes = out_path.stat().st_size if out_path.exists() else 0
        return {
            "job_id": job_id,
            "pid": meta["pid"],
            "status": "running" if running else "exited",
            "exit_code": exit_code,
            "started_at": meta["started_at"],
            "finished_at": meta.get("finished_at"),
            "output_bytes": output_bytes,
            "command": meta["command"],
        }

    def output(
        self,
        job_id: str,
        *,
        offset: int | None = None,
        length: int = 65536,
        tail_bytes: int | None = None,
    ) -> dict[str, Any]:
        meta = self._load_meta(job_id)
        out_path = Path(meta["output_path"])
        if not out_path.exists():
            return {"job_id": job_id, "output": "", "total_bytes": 0, "offset": 0, "truncated": False}
        total = out_path.stat().st_size
        capped_len = max(1, min(int(length), MAX_JOB_OUTPUT_BYTES))
        with out_path.open("rb") as fh:
            if tail_bytes is not None:
                tail = max(1, min(int(tail_bytes), MAX_JOB_OUTPUT_BYTES))
                start = max(0, total - tail)
                fh.seek(start)
                raw = fh.read(tail)
                truncated = start > 0
                return {
                    "job_id": job_id,
                    "output": raw.decode("utf-8", errors="replace"),
                    "total_bytes": total,
                    "offset": start,
                    "bytes_read": len(raw),
                    "truncated": truncated,
                }
            start = max(0, int(offset or 0))
            fh.seek(start)
            raw = fh.read(capped_len)
            truncated = (start + len(raw)) < total
            return {
                "job_id": job_id,
                "output": raw.decode("utf-8", errors="replace"),
                "total_bytes": total,
                "offset": start,
                "bytes_read": len(raw),
                "truncated": truncated,
            }

    def kill(self, job_id: str, *, force: bool = False) -> dict[str, Any]:
        meta = self._load_meta(job_id)
        pid = int(meta["pid"])
        sig = signal.SIGKILL if force else signal.SIGTERM
        sent = False
        try:
            pgid = os.getpgid(pid)
            os.killpg(pgid, sig)
            sent = True
        except ProcessLookupError:
            sent = False
        except OSError:
            try:
                os.kill(pid, sig)
                sent = True
            except OSError:
                sent = False
        return {
            "job_id": job_id,
            "pid": pid,
            "signal": sig.name,
            "signal_sent": sent,
        }


def run_command_sync(
    command: str,
    *,
    cwd: str | None = None,
    env: dict[str, str] | None = None,
    timeout_seconds: int = 300,
) -> dict[str, Any]:
    timeout = max(1, min(int(timeout_seconds), MAX_CMD_TIMEOUT_SECONDS))
    t0 = time.monotonic()
    timed_out = False
    try:
        proc = subprocess.run(
            ["/bin/bash", "-lc", command],
            cwd=cwd or None,
            env=_build_env(env),
            capture_output=True,
            timeout=timeout,
            start_new_session=True,
        )
        exit_code = proc.returncode
        raw_out = proc.stdout or b""
        raw_err = proc.stderr or b""
    except subprocess.TimeoutExpired as exc:
        timed_out = True
        exit_code = -1
        raw_out = exc.stdout if isinstance(exc.stdout, bytes) else (exc.stdout or "").encode("utf-8")
        raw_err = exc.stderr if isinstance(exc.stderr, bytes) else (exc.stderr or "").encode("utf-8")
    stdout, out_trunc = _decode_stream(raw_out, MAX_CMD_OUTPUT_BYTES)
    stderr, err_trunc = _decode_stream(raw_err, MAX_CMD_OUTPUT_BYTES)
    return {
        "exit_code": exit_code,
        "timed_out": timed_out,
        "duration_ms": int((time.monotonic() - t0) * 1000),
        "stdout": stdout,
        "stdout_truncated": out_trunc,
        "stderr": stderr,
        "stderr_truncated": err_trunc,
    }


def read_file_impl(
    path: str,
    *,
    offset: int = 0,
    length: int | None = None,
    encoding: str = "text",
) -> dict[str, Any]:
    p = Path(path)
    if not p.exists():
        raise FileNotFoundError(f"File not found: {path}")
    if p.is_dir():
        raise IsADirectoryError(f"Path is a directory: {path}")
    total_size = p.stat().st_size
    start = max(0, int(offset))
    req_len = MAX_READ_BYTES if length is None else max(0, min(int(length), MAX_READ_BYTES))
    with p.open("rb") as fh:
        fh.seek(start)
        raw = fh.read(req_len)
    truncated = (start + len(raw)) < total_size
    if encoding == "base64":
        content = base64.b64encode(raw).decode("ascii")
    elif encoding == "text":
        content = raw.decode("utf-8", errors="replace")
    else:
        raise ValueError("encoding must be 'text' or 'base64'")
    return {
        "path": str(p),
        "encoding": encoding,
        "total_size": total_size,
        "offset": start,
        "bytes_read": len(raw),
        "truncated": truncated,
        "content": content,
    }


def write_file_impl(
    path: str,
    content: str,
    *,
    encoding: str = "text",
    mode: str | int | None = None,
) -> dict[str, Any]:
    p = Path(path)
    existing_mode: int | None = None
    if p.exists() and not p.is_dir():
        existing_mode = stat_mod.S_IMODE(p.stat().st_mode)
    if encoding == "base64":
        raw = base64.b64decode(content.encode("ascii"))
    elif encoding == "text":
        raw = content.encode("utf-8")
    else:
        raise ValueError("encoding must be 'text' or 'base64'")
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_name(f".{p.name}.mcp-tmp-{uuid.uuid4().hex[:8]}")
    try:
        tmp.write_bytes(raw)
        if mode is not None:
            parsed_mode = int(mode, 8) if isinstance(mode, str) else int(mode)
            os.chmod(tmp, parsed_mode)
        elif existing_mode is not None:
            os.chmod(tmp, existing_mode)
        os.replace(tmp, p)
    except Exception:
        if tmp.exists():
            tmp.unlink(missing_ok=True)
        raise
    final_mode = oct(stat_mod.S_IMODE(p.stat().st_mode))
    return {"path": str(p), "bytes_written": len(raw), "mode": final_mode}


def edit_file_impl(path: str, target: str, replacement: str) -> dict[str, Any]:
    p = Path(path)
    if not p.exists():
        raise FileNotFoundError(f"File not found: {path}")
    if not target:
        raise ValueError("target must not be empty")
    original_mode = stat_mod.S_IMODE(p.stat().st_mode)
    text = p.read_text(encoding="utf-8")
    count = text.count(target)
    if count == 0:
        raise ValueError(f"Target string not found in {path}")
    if count > 1:
        raise ValueError(f"Target string is not unique in {path} (found {count} matches)")
    updated = text.replace(target, replacement, 1)
    tmp = p.with_name(f".{p.name}.mcp-tmp-{uuid.uuid4().hex[:8]}")
    try:
        tmp.write_text(updated, encoding="utf-8")
        os.chmod(tmp, original_mode)
        os.replace(tmp, p)
    except Exception:
        if tmp.exists():
            tmp.unlink(missing_ok=True)
        raise
    return {"path": str(p), "replacements": 1, "bytes_written": len(updated.encode("utf-8"))}


def list_dir_impl(path: str, *, depth: int = 1) -> dict[str, Any]:
    root = Path(path)
    if not root.exists():
        raise FileNotFoundError(f"Directory not found: {path}")
    if not root.is_dir():
        raise NotADirectoryError(f"Path is not a directory: {path}")
    max_depth = max(1, min(int(depth), 5))
    entries: list[dict[str, Any]] = []

    def _walk(cur: Path, cur_depth: int) -> None:
        if len(entries) >= 2000:
            return
        try:
            children = sorted(cur.iterdir(), key=lambda item: (not item.is_dir(), item.name.lower()))
        except PermissionError:
            entries.append({"path": str(cur), "error": "permission denied"})
            return
        for child in children:
            if len(entries) >= 2000:
                return
            try:
                st = child.lstat()
                is_dir = stat_mod.S_ISDIR(st.st_mode)
                is_link = stat_mod.S_ISLNK(st.st_mode)
                entries.append(
                    {
                        "name": child.name,
                        "path": str(child),
                        "type": "symlink" if is_link else ("dir" if is_dir else "file"),
                        "size": st.st_size,
                        "mode": oct(stat_mod.S_IMODE(st.st_mode)),
                        "mtime": datetime.fromtimestamp(st.st_mtime, tz=timezone.utc).isoformat(),
                    }
                )
                if is_dir and not is_link and cur_depth < max_depth:
                    _walk(child, cur_depth + 1)
            except OSError as exc:
                entries.append({"name": child.name, "path": str(child), "error": str(exc)})

    _walk(root, 1)
    return {"path": str(root), "depth": max_depth, "count": len(entries), "entries": entries}


def stat_impl(path: str) -> dict[str, Any]:
    p = Path(path)
    st = p.lstat()
    if stat_mod.S_ISLNK(st.st_mode):
        ftype = "symlink"
    elif stat_mod.S_ISDIR(st.st_mode):
        ftype = "dir"
    elif stat_mod.S_ISREG(st.st_mode):
        ftype = "file"
    else:
        ftype = "other"
    result: dict[str, Any] = {
        "path": str(p),
        "type": ftype,
        "size": st.st_size,
        "mode": oct(stat_mod.S_IMODE(st.st_mode)),
        "uid": st.st_uid,
        "gid": st.st_gid,
        "mtime": datetime.fromtimestamp(st.st_mtime, tz=timezone.utc).isoformat(),
        "atime": datetime.fromtimestamp(st.st_atime, tz=timezone.utc).isoformat(),
    }
    if ftype == "symlink":
        result["target"] = os.readlink(p)
    return result


def system_info_impl() -> dict[str, Any]:
    uname = platform.uname()
    meminfo: dict[str, int] = {}
    mem_path = Path("/proc/meminfo")
    if mem_path.exists():
        for line in mem_path.read_text(encoding="utf-8", errors="replace").splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[1].isdigit():
                meminfo[parts[0].rstrip(":")] = int(parts[1]) * 1024
    load_avg = list(os.getloadavg()) if hasattr(os, "getloadavg") else []
    disks: dict[str, dict[str, int]] = {}
    for mount in ("/", "/mnt/gdrive"):
        mp = Path(mount)
        if mp.exists():
            try:
                usage = shutil.disk_usage(mp)
                disks[mount] = {"total": usage.total, "used": usage.used, "free": usage.free}
            except OSError:
                pass
    docker_out = ""
    try:
        dp = subprocess.run(
            ["docker", "ps", "--format", "{{.Names}}\t{{.Image}}\t{{.Status}}"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        if dp.returncode == 0:
            docker_out = dp.stdout.strip()
        else:
            dp2 = subprocess.run(
                ["sudo", "-n", "docker", "ps", "--format", "{{.Names}}\t{{.Image}}\t{{.Status}}"],
                capture_output=True,
                text=True,
                timeout=10,
            )
            docker_out = (dp2.stdout or dp2.stderr).strip()
    except Exception as exc:
        docker_out = f"unavailable: {exc}"
    services: dict[str, str] = {}
    for svc in ("harrbor-mcp", "rclone-gdrive"):
        try:
            sp = subprocess.run(
                ["systemctl", "is-active", svc],
                capture_output=True,
                text=True,
                timeout=5,
            )
            services[svc] = (sp.stdout or sp.stderr).strip()
        except Exception as exc:
            services[svc] = f"unavailable: {exc}"
    return {
        "os": f"{uname.system} {uname.release} ({uname.machine})",
        "hostname": uname.node,
        "cpu_count": os.cpu_count(),
        "load_avg": load_avg,
        "memory_total_bytes": meminfo.get("MemTotal"),
        "memory_available_bytes": meminfo.get("MemAvailable"),
        "disks": disks,
        "docker_ps": docker_out.splitlines() if docker_out else [],
        "systemd_services": services,
    }
