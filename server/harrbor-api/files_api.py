"""Files API for Harrbor: streaming, resumable uploads, file operations, trash,
search, thumbnails, archives and document previews.

Everything goes through the same logical paths as `/api/v1/files/list`
(`/Personal-Harrbor/...` read-write, `/Work-Nextcloud/...` read-only). Writes
to the work root are always refused here, on top of the read-only mount.

The router is built by `create_files_router(...)` so app.py stays the single
owner of auth, path resolution and logging.
"""

from __future__ import annotations

import hashlib
import json
import mimetypes
import os
import shutil
import sqlite3
import subprocess
import threading
import time
import uuid
import zipfile
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Iterator

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from fastapi.responses import FileResponse, JSONResponse

TRASH_DIR_NAME = ".harrbor-trash"
TRASH_RETENTION_DAYS = 30
MAX_TEXT_BYTES = 2 * 1024 * 1024
UPLOAD_CHUNK_MAX = 64 * 1024 * 1024
THUMB_SIZES = (128, 256, 512)

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp", ".tif", ".tiff", ".heic", ".heif", ".avif"}
VIDEO_EXTS = {".mp4", ".mkv", ".webm", ".mov", ".avi", ".m4v"}
AUDIO_EXTS = {".mp3", ".m4a", ".flac", ".wav", ".ogg", ".opus", ".aac"}
PDF_EXTS = {".pdf"}
OFFICE_EXTS = {".doc", ".docx", ".xls", ".xlsx", ".ppt", ".pptx", ".odt", ".ods", ".odp", ".rtf"}
TEXT_EXTS = {
    ".txt", ".md", ".markdown", ".csv", ".tsv", ".json", ".yaml", ".yml", ".xml",
    ".log", ".ini", ".toml", ".py", ".dart", ".js", ".ts", ".html", ".css",
    ".sh", ".ps1", ".bat", ".sql", ".kt", ".java", ".c", ".cpp", ".h", ".go", ".rs",
}
ARCHIVE_EXTS = {".zip", ".7z", ".rar", ".tar", ".gz", ".tgz"}

Resolver = Callable[[str], "tuple[Path, bool, str]"]


def seven_zip_binary() -> str:
    """Name of the installed 7-Zip command (`7z` from p7zip or 7zip, `7zz` from 7zip)."""
    for name in ("7z", "7zz"):
        if shutil.which(name):
            return name
    return "7z"


def viewer_kind(path: Path) -> str:
    """Which built-in viewer opens this file."""
    if path.is_dir():
        return "folder"
    ext = path.suffix.lower()
    if ext in IMAGE_EXTS:
        return "image"
    if ext in VIDEO_EXTS:
        return "video"
    if ext in AUDIO_EXTS:
        return "audio"
    if ext in PDF_EXTS:
        return "pdf"
    if ext in OFFICE_EXTS:
        return "office"
    if ext in TEXT_EXTS:
        return "text"
    if ext in ARCHIVE_EXTS:
        return "archive"
    return "other"


@dataclass
class FilesConfig:
    resolve: Resolver
    require_auth: Callable[..., Any]
    log_event: Callable[[str, str, str], None]
    personal_root: Path
    work_root: Path
    data_dir: Path
    gotenberg_url: str = ""
    index_interval_hours: float = 6.0
    index_enabled: bool = True


class FileIndex:
    """Name index of both drive roots in its own SQLite file for fast search."""

    def __init__(self, db_path: Path, roots: dict[str, Path]) -> None:
        self.db_path = db_path
        self.roots = roots
        self._lock = threading.Lock()
        db_path.parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as conn:
            conn.execute(
                """CREATE TABLE IF NOT EXISTS files_index (
                    path TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    name_lower TEXT NOT NULL,
                    parent TEXT NOT NULL,
                    is_dir INTEGER NOT NULL,
                    size INTEGER NOT NULL,
                    mtime REAL NOT NULL
                )"""
            )
            conn.execute("CREATE INDEX IF NOT EXISTS idx_files_name ON files_index(name_lower)")
            conn.execute(
                "CREATE TABLE IF NOT EXISTS files_index_meta (key TEXT PRIMARY KEY, value TEXT)"
            )

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(str(self.db_path), timeout=30)
        conn.row_factory = sqlite3.Row
        try:
            with conn:
                yield conn
        finally:
            conn.close()

    def rebuild(self) -> int:
        rows: list[tuple[Any, ...]] = []
        for logical_root, real_root in self.roots.items():
            if not real_root.exists():
                continue
            for dirpath, dirnames, filenames in os.walk(real_root):
                dirnames[:] = [d for d in dirnames if not d.startswith(".harrbor-")]
                rel_dir = Path(dirpath).relative_to(real_root)
                logical_dir = "/" + "/".join([logical_root, *rel_dir.parts])
                for name in dirnames + filenames:
                    full = Path(dirpath) / name
                    try:
                        st = full.stat()
                    except OSError:
                        continue
                    is_dir = name in dirnames
                    rows.append(
                        (
                            f"{logical_dir}/{name}",
                            name,
                            name.lower(),
                            logical_dir,
                            1 if is_dir else 0,
                            0 if is_dir else st.st_size,
                            st.st_mtime,
                        )
                    )
        with self._lock, self._connect() as conn:
            conn.execute("DELETE FROM files_index")
            conn.executemany("INSERT OR REPLACE INTO files_index VALUES (?,?,?,?,?,?,?)", rows)
            conn.execute(
                "INSERT OR REPLACE INTO files_index_meta VALUES ('indexed_at', ?)",
                (str(time.time()),),
            )
        return len(rows)

    def upsert(self, logical: str, real: Path) -> None:
        try:
            st = real.stat()
        except OSError:
            return
        name = real.name
        parent = logical.rsplit("/", 1)[0] or "/"
        with self._lock, self._connect() as conn:
            conn.execute(
                "INSERT OR REPLACE INTO files_index VALUES (?,?,?,?,?,?,?)",
                (logical, name, name.lower(), parent, 1 if real.is_dir() else 0,
                 0 if real.is_dir() else st.st_size, st.st_mtime),
            )

    def remove_tree(self, logical: str) -> None:
        with self._lock, self._connect() as conn:
            conn.execute(
                "DELETE FROM files_index WHERE path = ? OR path LIKE ?",
                (logical, logical.rstrip("/") + "/%"),
            )

    def search(self, query: str, root: str | None, limit: int) -> list[dict[str, Any]]:
        words = [w for w in query.lower().split() if w]
        if not words:
            return []
        clauses = " AND ".join(["name_lower LIKE ?"] * len(words))
        params: list[Any] = [f"%{w}%" for w in words]
        if root:
            clauses += " AND path LIKE ?"
            params.append(f"/{root}/%")
        params.append(limit)
        with self._connect() as conn:
            rows = conn.execute(
                f"SELECT * FROM files_index WHERE {clauses} ORDER BY is_dir DESC, length(name), name_lower LIMIT ?",
                params,
            ).fetchall()
        return [dict(r) for r in rows]

    def indexed_at(self) -> float | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT value FROM files_index_meta WHERE key='indexed_at'"
            ).fetchone()
        return float(row["value"]) if row else None


def _entry(logical: str, real: Path, read_only: bool) -> dict[str, Any]:
    st = real.stat()
    is_dir = real.is_dir()
    return {
        "path": logical,
        "name": real.name,
        "kind": viewer_kind(real),
        "is_dir": is_dir,
        "size_bytes": 0 if is_dir else st.st_size,
        "modified": st.st_mtime,
        "read_only": read_only,
        "mime": None if is_dir else (mimetypes.guess_type(real.name)[0] or "application/octet-stream"),
    }


def _unique_destination(dest_dir: Path, name: str) -> Path:
    candidate = dest_dir / name
    if not candidate.exists():
        return candidate
    stem, suffix = Path(name).stem, Path(name).suffix
    for i in range(2, 1000):
        candidate = dest_dir / f"{stem} ({i}){suffix}"
        if not candidate.exists():
            return candidate
    raise HTTPException(status.HTTP_409_CONFLICT, "Too many files with this name")


def _valid_name(name: str) -> str:
    cleaned = name.strip()
    if (
        not cleaned
        or cleaned in {".", ".."}
        or "/" in cleaned
        or "\\" in cleaned
        or cleaned.startswith(".harrbor-")
        or len(cleaned) > 255
    ):
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Invalid file name")
    return cleaned


def create_files_router(cfg: FilesConfig) -> tuple[APIRouter, FileIndex]:
    router = APIRouter(prefix="/api/v1/files", dependencies=[Depends(cfg.require_auth)])
    uploads_dir = cfg.data_dir / "uploads"
    thumbs_dir = cfg.data_dir / "thumbs"
    previews_dir = cfg.data_dir / "previews"
    for d in (uploads_dir, thumbs_dir, previews_dir):
        d.mkdir(parents=True, exist_ok=True)

    index = FileIndex(
        cfg.data_dir / "files_index.db",
        {"Personal-Harrbor": cfg.personal_root, "Work-Nextcloud": cfg.work_root},
    )

    def resolve_writable(logical: str) -> tuple[Path, str]:
        real, read_only, normalized = cfg.resolve(logical)
        if read_only:
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                "The work folder is read-only in Harrbor",
            )
        return real, normalized

    def resolve_existing(logical: str) -> tuple[Path, bool, str]:
        real, read_only, normalized = cfg.resolve(logical)
        if not real.exists():
            raise HTTPException(status.HTTP_404_NOT_FOUND, "File not found")
        return real, read_only, normalized

    def is_root(normalized: str) -> bool:
        return normalized.count("/") == 1

    # ------------------------------------------------------------------ read

    @router.get("/stat")
    def stat_file(path: str = Query(...)) -> dict[str, Any]:
        real, read_only, normalized = resolve_existing(path)
        return _entry(normalized, real, read_only)

    @router.get("/download")
    def download(
        path: str = Query(...),
        inline: bool = Query(default=True),
    ) -> FileResponse:
        """Streams a file. Supports HTTP Range so video seeks without a full download."""
        real, _, _ = resolve_existing(path)
        if real.is_dir():
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Cannot download a folder")
        media_type = mimetypes.guess_type(real.name)[0] or "application/octet-stream"
        return FileResponse(
            str(real),
            media_type=media_type,
            filename=real.name,
            content_disposition_type="inline" if inline else "attachment",
        )

    @router.get("/text")
    def read_text(path: str = Query(...)) -> dict[str, Any]:
        real, read_only, normalized = resolve_existing(path)
        if real.is_dir():
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Not a file")
        size = real.stat().st_size
        if size > MAX_TEXT_BYTES:
            raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "File is too large to open as text")
        data = real.read_bytes()
        try:
            text = data.decode("utf-8")
            encoding = "utf-8"
        except UnicodeDecodeError:
            text = data.decode("latin-1")
            encoding = "latin-1"
        return {
            "path": normalized,
            "text": text,
            "encoding": encoding,
            "modified": real.stat().st_mtime,
            "read_only": read_only,
        }

    # ----------------------------------------------------------------- write

    @router.put("/text")
    def write_text(payload: dict[str, Any]) -> dict[str, Any]:
        real, normalized = resolve_writable(str(payload.get("path", "")))
        text = str(payload.get("text", ""))
        expected = payload.get("expected_modified")
        if real.exists() and expected is not None and abs(real.stat().st_mtime - float(expected)) > 0.001:
            raise HTTPException(status.HTTP_409_CONFLICT, "The file changed since it was opened")
        if len(text.encode("utf-8")) > MAX_TEXT_BYTES:
            raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "Text is too large")
        tmp = real.with_name(f".{real.name}.harrbor-tmp")
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, real)
        index.upsert(normalized, real)
        cfg.log_event("files", "INFO", f"Saved {normalized}.")
        return {"ok": True, "modified": real.stat().st_mtime}

    @router.post("/rename")
    def rename(payload: dict[str, Any]) -> dict[str, Any]:
        real, normalized = resolve_writable(str(payload.get("path", "")))
        if not real.exists() or is_root(normalized):
            raise HTTPException(status.HTTP_404_NOT_FOUND, "File not found")
        new_name = _valid_name(str(payload.get("new_name", "")))
        target = real.with_name(new_name)
        if target.exists():
            raise HTTPException(status.HTTP_409_CONFLICT, "A file with that name already exists")
        real.rename(target)
        new_logical = normalized.rsplit("/", 1)[0] + "/" + new_name
        index.remove_tree(normalized)
        index.upsert(new_logical, target)
        cfg.log_event("files", "INFO", f"Renamed {normalized} to {new_name}.")
        return {"ok": True, "path": new_logical}

    def _transfer(payload: dict[str, Any], copy: bool) -> dict[str, Any]:
        paths = payload.get("paths") or []
        if not isinstance(paths, list) or not paths:
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "No files selected")
        dest_real, dest_logical = resolve_writable(str(payload.get("destination", "")))
        if not dest_real.is_dir():
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Destination is not a folder")
        results = []
        for raw in paths:
            if copy:
                src, _, src_logical = resolve_existing(str(raw))
            else:
                src, src_logical = resolve_writable(str(raw))
                if not src.exists():
                    raise HTTPException(status.HTTP_404_NOT_FOUND, f"{raw} not found")
            if is_root(src_logical):
                raise HTTPException(status.HTTP_400_BAD_REQUEST, "Cannot move a drive root")
            if src.is_dir() and (dest_real == src or src in dest_real.parents):
                raise HTTPException(status.HTTP_400_BAD_REQUEST, "Cannot put a folder inside itself")
            target = _unique_destination(dest_real, src.name)
            if copy:
                if src.is_dir():
                    shutil.copytree(src, target)
                else:
                    shutil.copy2(src, target)
            else:
                shutil.move(str(src), str(target))
                index.remove_tree(src_logical)
            new_logical = f"{dest_logical}/{target.name}"
            index.upsert(new_logical, target)
            results.append({"from": src_logical, "to": new_logical})
        cfg.log_event("files", "INFO", f"{'Copied' if copy else 'Moved'} {len(results)} item(s) to {dest_logical}.")
        return {"ok": True, "items": results}

    @router.post("/move")
    def move(payload: dict[str, Any]) -> dict[str, Any]:
        return _transfer(payload, copy=False)

    @router.post("/copy")
    def copy(payload: dict[str, Any]) -> dict[str, Any]:
        return _transfer(payload, copy=True)

    # ----------------------------------------------------------------- trash

    trash_root = cfg.personal_root / TRASH_DIR_NAME

    def purge_trash(max_age_days: float = TRASH_RETENTION_DAYS) -> int:
        if not trash_root.exists():
            return 0
        cutoff = time.time() - max_age_days * 86400
        removed = 0
        for item in trash_root.iterdir():
            meta = item / "meta.json"
            try:
                deleted_at = json.loads(meta.read_text())["deleted_at"]
            except (OSError, ValueError, KeyError):
                deleted_at = item.stat().st_mtime
            if deleted_at < cutoff:
                shutil.rmtree(item, ignore_errors=True)
                removed += 1
        return removed

    @router.post("/delete")
    def delete(payload: dict[str, Any]) -> dict[str, Any]:
        """Moves items to Trash. They can be restored for 30 days."""
        paths = payload.get("paths") or []
        if not isinstance(paths, list) or not paths:
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "No files selected")
        trash_root.mkdir(parents=True, exist_ok=True)
        trashed = []
        for raw in paths:
            src, src_logical = resolve_writable(str(raw))
            if not src.exists():
                raise HTTPException(status.HTTP_404_NOT_FOUND, f"{raw} not found")
            if is_root(src_logical):
                raise HTTPException(status.HTTP_400_BAD_REQUEST, "Cannot delete a drive root")
            trash_id = uuid.uuid4().hex[:12]
            slot = trash_root / trash_id
            slot.mkdir()
            shutil.move(str(src), str(slot / src.name))
            (slot / "meta.json").write_text(
                json.dumps(
                    {
                        "id": trash_id,
                        "original_path": src_logical,
                        "name": src.name,
                        "deleted_at": time.time(),
                    }
                )
            )
            index.remove_tree(src_logical)
            trashed.append({"id": trash_id, "path": src_logical})
        cfg.log_event("files", "INFO", f"Moved {len(trashed)} item(s) to Trash.")
        return {"ok": True, "trashed": trashed}

    @router.get("/trash")
    def list_trash() -> dict[str, Any]:
        purge_trash()
        items = []
        if trash_root.exists():
            for slot in sorted(trash_root.iterdir()):
                try:
                    meta = json.loads((slot / "meta.json").read_text())
                except (OSError, ValueError):
                    continue
                content = slot / meta.get("name", "")
                size = 0
                if content.is_file():
                    size = content.stat().st_size
                meta["is_dir"] = content.is_dir()
                meta["size_bytes"] = size
                meta["expires_at"] = meta["deleted_at"] + TRASH_RETENTION_DAYS * 86400
                items.append(meta)
        items.sort(key=lambda m: m["deleted_at"], reverse=True)
        return {"items": items, "retention_days": TRASH_RETENTION_DAYS}

    @router.post("/trash/restore")
    def restore(payload: dict[str, Any]) -> dict[str, Any]:
        ids = payload.get("ids") or []
        restored = []
        for trash_id in ids:
            trash_id = str(trash_id)
            if not trash_id.isalnum():
                raise HTTPException(status.HTTP_400_BAD_REQUEST, "Invalid trash id")
            slot = trash_root / trash_id
            try:
                meta = json.loads((slot / "meta.json").read_text())
            except (OSError, ValueError):
                raise HTTPException(status.HTTP_404_NOT_FOUND, "Item is no longer in Trash")
            original = str(meta["original_path"])
            parent_logical = original.rsplit("/", 1)[0]
            parent_real, parent_logical = resolve_writable(parent_logical)
            parent_real.mkdir(parents=True, exist_ok=True)
            target = _unique_destination(parent_real, meta["name"])
            shutil.move(str(slot / meta["name"]), str(target))
            shutil.rmtree(slot, ignore_errors=True)
            new_logical = f"{parent_logical}/{target.name}"
            index.upsert(new_logical, target)
            restored.append(new_logical)
        cfg.log_event("files", "INFO", f"Restored {len(restored)} item(s) from Trash.")
        return {"ok": True, "restored": restored}

    @router.post("/trash/empty")
    def empty_trash(payload: dict[str, Any] | None = None) -> dict[str, Any]:
        ids = (payload or {}).get("ids")
        removed = 0
        if trash_root.exists():
            for slot in trash_root.iterdir():
                if ids is None or slot.name in {str(i) for i in ids}:
                    shutil.rmtree(slot, ignore_errors=True)
                    removed += 1
        cfg.log_event("files", "WARN", f"Permanently deleted {removed} item(s) from Trash.")
        return {"ok": True, "removed": removed}

    # --------------------------------------------------------------- uploads

    def upload_meta_path(upload_id: str) -> Path:
        if not upload_id.isalnum():
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Invalid upload id")
        return uploads_dir / f"{upload_id}.json"

    def load_upload(upload_id: str) -> dict[str, Any]:
        meta_path = upload_meta_path(upload_id)
        if not meta_path.exists():
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Upload not found")
        meta = json.loads(meta_path.read_text())
        part = uploads_dir / f"{upload_id}.part"
        meta["offset"] = part.stat().st_size if part.exists() else 0
        return meta

    @router.post("/uploads")
    def start_upload(payload: dict[str, Any]) -> dict[str, Any]:
        """Starts a resumable upload into a folder. Send chunks with PUT, then complete."""
        folder_real, folder_logical = resolve_writable(str(payload.get("folder", "")))
        if not folder_real.is_dir():
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Destination is not a folder")
        name = _valid_name(str(payload.get("name", "")))
        size = int(payload.get("size", -1))
        if size < 0:
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "File size is required")
        free = shutil.disk_usage(str(uploads_dir)).free
        if size > free - 512 * 1024 * 1024:
            raise HTTPException(status.HTTP_507_INSUFFICIENT_STORAGE, "Not enough space on the server for this upload")
        upload_id = uuid.uuid4().hex
        meta = {
            "id": upload_id,
            "folder": folder_logical,
            "name": name,
            "size": size,
            "created_at": time.time(),
        }
        upload_meta_path(upload_id).write_text(json.dumps(meta))
        (uploads_dir / f"{upload_id}.part").touch()
        return {**meta, "offset": 0}

    @router.get("/uploads/{upload_id}")
    def upload_status(upload_id: str) -> dict[str, Any]:
        return load_upload(upload_id)

    @router.put("/uploads/{upload_id}")
    async def upload_chunk(upload_id: str, request: Request, offset: int = Query(...)) -> dict[str, Any]:
        meta = load_upload(upload_id)
        if offset != meta["offset"]:
            return JSONResponse(
                status_code=status.HTTP_409_CONFLICT,
                content={"detail": "Offset mismatch", "offset": meta["offset"]},
            )
        body = await request.body()
        if len(body) > UPLOAD_CHUNK_MAX:
            raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "Chunk is too large")
        if meta["offset"] + len(body) > meta["size"]:
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Chunk goes past the file size")
        with open(uploads_dir / f"{upload_id}.part", "ab") as fh:
            fh.write(body)
        return {"id": upload_id, "offset": meta["offset"] + len(body), "size": meta["size"]}

    @router.post("/uploads/{upload_id}/complete")
    def complete_upload(upload_id: str) -> dict[str, Any]:
        meta = load_upload(upload_id)
        if meta["offset"] != meta["size"]:
            raise HTTPException(status.HTTP_409_CONFLICT, "Upload is not finished")
        folder_real, folder_logical = resolve_writable(meta["folder"])
        target = _unique_destination(folder_real, meta["name"])
        shutil.move(str(uploads_dir / f"{upload_id}.part"), str(target))
        upload_meta_path(upload_id).unlink(missing_ok=True)
        logical = f"{folder_logical}/{target.name}"
        index.upsert(logical, target)
        cfg.log_event("files", "INFO", f"Uploaded {logical}.")
        return {"ok": True, "path": logical, "entry": _entry(logical, target, False)}

    @router.delete("/uploads/{upload_id}")
    def cancel_upload(upload_id: str) -> dict[str, Any]:
        upload_meta_path(upload_id).unlink(missing_ok=True)
        (uploads_dir / f"{upload_id}.part").unlink(missing_ok=True)
        return {"ok": True}

    def purge_stale_uploads(max_age_hours: float = 48) -> None:
        cutoff = time.time() - max_age_hours * 3600
        for meta_path in uploads_dir.glob("*.json"):
            if meta_path.stat().st_mtime < cutoff:
                part = meta_path.with_suffix(".part")
                if not part.exists() or part.stat().st_mtime < cutoff:
                    meta_path.unlink(missing_ok=True)
                    part.unlink(missing_ok=True)

    # ---------------------------------------------------------------- search

    @router.get("/search")
    def search(
        q: str = Query(..., min_length=1),
        root: str | None = Query(default=None),
        limit: int = Query(default=100, ge=1, le=500),
    ) -> dict[str, Any]:
        if root not in (None, "Personal-Harrbor", "Work-Nextcloud"):
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Unknown root")
        rows = index.search(q, root, limit)
        return {
            "query": q,
            "indexed_at": index.indexed_at(),
            "results": [
                {
                    "path": r["path"],
                    "name": r["name"],
                    "parent": r["parent"],
                    "is_dir": bool(r["is_dir"]),
                    "size_bytes": r["size"],
                    "modified": r["mtime"],
                    "kind": "folder" if r["is_dir"] else viewer_kind(Path(r["name"])),
                    "read_only": r["path"].startswith("/Work-Nextcloud"),
                }
                for r in rows
            ],
        }

    @router.post("/search/reindex")
    def reindex() -> dict[str, Any]:
        count = index.rebuild()
        return {"ok": True, "indexed": count}

    # ------------------------------------------------------------ thumbnails

    def thumb_cache_path(real: Path, size: int) -> Path:
        st = real.stat()
        key = hashlib.sha1(f"{real}|{st.st_mtime}|{st.st_size}|{size}".encode()).hexdigest()
        return thumbs_dir / key[:2] / f"{key}.webp"

    def make_image_thumb(src: Path, out: Path, size: int) -> None:
        from PIL import Image, ImageOps

        try:
            import pillow_heif  # type: ignore

            pillow_heif.register_heif_opener()
        except ImportError:
            pass
        with Image.open(src) as im:
            im = ImageOps.exif_transpose(im)
            im.thumbnail((size, size))
            if im.mode not in ("RGB", "RGBA"):
                im = im.convert("RGB")
            out.parent.mkdir(parents=True, exist_ok=True)
            im.save(out, "WEBP", quality=80)

    def run_tool(args: list[str], timeout: int = 60) -> None:
        try:
            subprocess.run(args, check=True, capture_output=True, timeout=timeout)
        except FileNotFoundError:
            raise HTTPException(status.HTTP_501_NOT_IMPLEMENTED, f"{args[0]} is not installed on the server")
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Could not make a preview of this file")

    @router.get("/thumb")
    def thumbnail(path: str = Query(...), size: int = Query(default=256)) -> FileResponse:
        if size not in THUMB_SIZES:
            raise HTTPException(status.HTTP_400_BAD_REQUEST, f"size must be one of {THUMB_SIZES}")
        real, _, _ = resolve_existing(path)
        kind = viewer_kind(real)
        out = thumb_cache_path(real, size)
        if not out.exists():
            out.parent.mkdir(parents=True, exist_ok=True)
            if kind == "image":
                try:
                    make_image_thumb(real, out, size)
                except Exception:
                    raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Could not read this image")
            elif kind == "video":
                frame = out.with_suffix(".jpg")
                run_tool(["ffmpeg", "-y", "-ss", "2", "-i", str(real), "-frames:v", "1",
                          "-vf", f"scale={size}:-2", str(frame)])
                make_image_thumb(frame, out, size)
                frame.unlink(missing_ok=True)
            elif kind == "pdf":
                base = out.with_suffix("")
                run_tool(["pdftoppm", "-f", "1", "-l", "1", "-singlefile", "-jpeg",
                          "-scale-to", str(size), str(real), str(base)])
                make_image_thumb(base.with_suffix(".jpg"), out, size)
                base.with_suffix(".jpg").unlink(missing_ok=True)
            else:
                raise HTTPException(status.HTTP_404_NOT_FOUND, "No thumbnail for this file type")
        return FileResponse(str(out), media_type="image/webp", headers={"Cache-Control": "private, max-age=86400"})

    # -------------------------------------------------------------- archives

    @router.get("/archive")
    def archive_list(path: str = Query(...)) -> dict[str, Any]:
        real, _, normalized = resolve_existing(path)
        ext = real.suffix.lower()
        entries: list[dict[str, Any]] = []
        if ext == ".zip":
            with zipfile.ZipFile(real) as zf:
                for info in zf.infolist()[:5000]:
                    entries.append({"name": info.filename, "size_bytes": info.file_size, "is_dir": info.is_dir()})
        else:
            try:
                proc = subprocess.run([seven_zip_binary(), "l", "-slt", "-ba", str(real)], capture_output=True, text=True, timeout=60, check=True)
            except FileNotFoundError:
                raise HTTPException(status.HTTP_501_NOT_IMPLEMENTED, "7-Zip is not installed on the server")
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Could not read this archive")
            current: dict[str, Any] = {}
            for line in proc.stdout.splitlines() + [""]:
                if not line.strip():
                    if "Path" in current:
                        entries.append({
                            "name": current["Path"],
                            "size_bytes": int(current.get("Size") or 0),
                            "is_dir": current.get("Folder") == "+",
                        })
                    current = {}
                    continue
                if " = " in line:
                    k, v = line.split(" = ", 1)
                    current[k] = v
        return {"path": normalized, "entries": entries, "truncated": len(entries) >= 5000}

    @router.post("/archive/extract")
    def archive_extract(payload: dict[str, Any]) -> dict[str, Any]:
        real, _, normalized = resolve_existing(str(payload.get("path", "")))
        dest_real, dest_logical = resolve_writable(str(payload.get("destination", "")))
        if not dest_real.is_dir():
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Destination is not a folder")
        target = _unique_destination(dest_real, real.stem)
        target.mkdir()
        members = payload.get("members")
        if real.suffix.lower() == ".zip":
            with zipfile.ZipFile(real) as zf:
                names = members or zf.namelist()
                for name in names:
                    dest = (target / name).resolve()
                    if target.resolve() not in dest.parents and dest != target.resolve():
                        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Archive contains unsafe paths")
                    zf.extract(name, target)
        else:
            args = [seven_zip_binary(), "x", "-y", f"-o{target}", str(real)]
            if members:
                args.extend(str(m) for m in members)
            run_tool(args, timeout=1800)
            for p in target.rglob("*"):
                if target.resolve() not in p.resolve().parents:
                    shutil.rmtree(target, ignore_errors=True)
                    raise HTTPException(status.HTTP_400_BAD_REQUEST, "Archive contains unsafe paths")
        logical = f"{dest_logical}/{target.name}"
        index.upsert(logical, target)
        cfg.log_event("files", "INFO", f"Extracted {normalized} to {logical}.")
        return {"ok": True, "path": logical}

    # --------------------------------------------------------- office preview

    @router.get("/preview")
    def office_preview(path: str = Query(...)) -> FileResponse:
        """Read-only PDF preview of Office documents, converted by Gotenberg."""
        real, _, _ = resolve_existing(path)
        if viewer_kind(real) != "office":
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Not an Office document")
        if not cfg.gotenberg_url:
            raise HTTPException(status.HTTP_501_NOT_IMPLEMENTED, "Document previews are not set up on the server")
        st = real.stat()
        key = hashlib.sha1(f"{real}|{st.st_mtime}|{st.st_size}".encode()).hexdigest()
        out = previews_dir / f"{key}.pdf"
        if not out.exists():
            import httpx

            try:
                with open(real, "rb") as fh:
                    resp = httpx.post(
                        cfg.gotenberg_url.rstrip("/") + "/forms/libreoffice/convert",
                        files={"files": (real.name, fh)},
                        timeout=180,
                    )
                resp.raise_for_status()
            except httpx.HTTPError:
                raise HTTPException(status.HTTP_502_BAD_GATEWAY, "The document preview service did not respond")
            tmp = out.with_suffix(".tmp")
            tmp.write_bytes(resp.content)
            os.replace(tmp, out)
        return FileResponse(str(out), media_type="application/pdf", headers={"Cache-Control": "private, max-age=3600"})

    # ------------------------------------------------------------ background

    def maintenance_loop() -> None:
        while True:
            try:
                index.rebuild()
                purge_trash()
                purge_stale_uploads()
            except Exception as exc:  # pragma: no cover - background safety net
                cfg.log_event("files", "WARN", f"File index refresh failed: {exc}")
            time.sleep(max(0.25, cfg.index_interval_hours) * 3600)

    if cfg.index_enabled:
        threading.Thread(target=maintenance_loop, name="harrbor-files-maintenance", daemon=True).start()

    router.purge_trash = purge_trash  # type: ignore[attr-defined]
    return router, index
