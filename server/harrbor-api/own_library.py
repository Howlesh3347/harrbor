"""Harrbor's own picture library.

The original files are ordinary files in a folder on Drive, by year and month.
Everything else about them is in one small database on the server, and a preview
of each is kept beside it. It has the methods of `Library` in photos.py.
"""

from __future__ import annotations

import hashlib
import io
import json
import os
import re
import sqlite3
import subprocess
import threading
import time
import uuid
from collections.abc import Iterator
from datetime import UTC, datetime
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import pyvips
from fastapi import HTTPException
from PIL import ExifTags, Image

from photos import FAVOURITES, TRASH, VIDEOS, shrink

try:
    import pillow_heif

    pillow_heif.register_heif_opener()
except ImportError:  # only for HEIC
    pass

# In the folder with the originals. Without it the Drive is not there, and
# nothing may be written to what is only an empty folder on the server.
MARK = ".harrbor-photos"
SCREEN, SMALL = 1440, 250
KINDS = {
    ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png", ".webp": "image/webp", ".gif": "image/gif",
    ".avif": "image/avif", ".heic": "image/heic", ".heif": "image/heif", ".tif": "image/tiff", ".tiff": "image/tiff",
    ".bmp": "image/bmp", ".jxl": "image/jxl", ".mp4": "video/mp4", ".m4v": "video/mp4", ".mov": "video/quicktime",
    ".webm": "video/webm", ".mkv": "video/x-matroska",
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS pictures (
    id TEXT PRIMARY KEY, path TEXT NOT NULL, name TEXT NOT NULL, sha1 TEXT NOT NULL UNIQUE, bytes INTEGER NOT NULL,
    width INTEGER NOT NULL, height INTEGER NOT NULL, video INTEGER NOT NULL DEFAULT 0, seconds INTEGER NOT NULL DEFAULT 0,
    taken INTEGER NOT NULL, added REAL NOT NULL, camera TEXT NOT NULL DEFAULT '', lens TEXT NOT NULL DEFAULT '',
    about TEXT NOT NULL DEFAULT '', place TEXT NOT NULL DEFAULT '', favourite INTEGER NOT NULL DEFAULT 0,
    trashed REAL, stack TEXT, position INTEGER NOT NULL DEFAULT 0, version TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS by_stack ON pictures (stack, position);
CREATE INDEX IF NOT EXISTS by_time ON pictures (taken DESC);
CREATE TABLE IF NOT EXISTS albums (id TEXT PRIMARY KEY, name TEXT NOT NULL, made REAL NOT NULL);
CREATE TABLE IF NOT EXISTS inside (
    album TEXT NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    picture TEXT NOT NULL REFERENCES pictures (id) ON DELETE CASCADE, PRIMARY KEY (album, picture)) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS by_picture ON inside (picture);
CREATE TABLE IF NOT EXISTS tags (
    picture TEXT NOT NULL REFERENCES pictures (id) ON DELETE CASCADE, name TEXT NOT NULL,
    PRIMARY KEY (picture, name)) WITHOUT ROWID;
"""
# The one that stands for its stack: the first that is not in the trash.
TOP = """p.trashed IS NULL AND (p.stack IS NULL OR NOT EXISTS (
    SELECT 1 FROM pictures q WHERE q.stack = p.stack AND q.trashed IS NULL AND q.position < p.position))"""
TOP_INSIDE = """p.trashed IS NULL AND (p.stack IS NULL OR NOT EXISTS (
    SELECT 1 FROM pictures q JOIN inside j ON j.picture = q.id AND j.album = i.album
    WHERE q.stack = p.stack AND q.trashed IS NULL AND q.position < p.position))"""
"""Of a stack, the highest one that is in the album: the one on top may not be."""
ROW = """p.id, p.width, p.height, p.taken, p.video, CASE WHEN p.stack IS NULL OR p.trashed IS NOT NULL THEN 1 ELSE (
    SELECT COUNT(*) FROM pictures q WHERE q.stack = p.stack AND q.trashed IS NULL) END AS count, p.favourite, p.version, p.seconds"""


def look_at(file: Path, name: str) -> dict[str, Any]:
    """Size, date and camera of a picture or video. Raises ValueError for anything else."""
    if Path(name).suffix.lower() in VIDEOS:
        return _look_at_video(file)
    found = {"video": 0, "seconds": 0, "taken": None, "camera": "", "lens": "", "about": ""}
    try:
        with Image.open(file) as image:
            exif = image.getexif()
            width, height = image.size
    except Exception:
        exif = {}
        try:
            image = pyvips.Image.new_from_file(str(file))
            width, height = image.width, image.height
        except pyvips.Error:
            raise ValueError("not a picture")
    if exif.get(0x0112, 1) in (5, 6, 7, 8):
        width, height = height, width
    more = exif.get_ifd(ExifTags.IFD.Exif) if exif else {}

    def text(value: Any) -> str:
        return "".join(c for c in str(value or "") if c.isprintable()).strip()[:500]

    for moment in (more.get(0x9003), exif.get(0x0132)):
        try:
            found["taken"] = int(datetime.strptime(str(moment)[:19], "%Y:%m:%d %H:%M:%S").replace(tzinfo=UTC).timestamp())
            break
        except ValueError:
            continue
    found |= {"camera": " ".join(x for x in (text(exif.get(0x010F)), text(exif.get(0x0110))) if x),
              "lens": text(more.get(0xA434)), "about": text(exif.get(0x010E))}
    return {**found, "width": width, "height": height}


def _look_at_video(file: Path) -> dict[str, Any]:
    told = subprocess.run(
        ["ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", str(file)],
        capture_output=True, timeout=120)
    try:
        about = json.loads(told.stdout)
        video = next(s for s in about["streams"] if s["codec_type"] == "video")
        width, height = int(video["width"]), int(video["height"])
    except (ValueError, KeyError, StopIteration):
        raise ValueError("not a video")
    turned = next((int(d["rotation"]) for d in video.get("side_data_list") or [] if "rotation" in d), 0)
    if turned % 180:
        width, height = height, width
    made, when = (about["format"].get("tags") or {}).get("creation_time"), None
    try:
        when = datetime.fromisoformat(str(made).replace("Z", "+00:00"))
    except ValueError:
        pass
    return {
        "video": 1, "seconds": round(float(about["format"].get("duration") or 0)), "width": width, "height": height,
        # Cameras without a clock write 1904 or 1970.
        "made_at": when if when and when.year > 1980 else None, "taken": None, "camera": "", "lens": "", "about": "",
    }


def first_look(file: Path, video: bool, seconds: int) -> io.BytesIO:
    """What a preview is made of."""
    if not video:
        return io.BytesIO(file.read_bytes())
    shot = subprocess.run(
        ["ffmpeg", "-v", "error", "-nostdin", "-ss", str(min(1, seconds / 2)), "-i", str(file), "-frames:v", "1",
         "-c:v", "png", "-f", "image2pipe", "-"], capture_output=True, timeout=300)
    if not shot.stdout:
        raise ValueError("no picture in this video")
    return io.BytesIO(shot.stdout)


class OwnLibrary:
    def __init__(self, *, folder: Path, data: Path, timezone: str = "UTC") -> None:
        self.folder, self.data, self.zone = folder, data, ZoneInfo(timezone)
        self._guard = threading.RLock()
        self._making = threading.Semaphore(2)
        data.mkdir(parents=True, exist_ok=True)
        self._db = sqlite3.connect(data / "photos.db", check_same_thread=False)
        self._db.row_factory = sqlite3.Row
        self._db.execute("PRAGMA journal_mode=WAL")
        self._db.execute("PRAGMA foreign_keys=ON")
        self._db.executescript(SCHEMA)

    def close(self) -> None:
        self._db.close()

    def ask(self, sql: str, *values: Any) -> list[sqlite3.Row]:
        with self._guard:
            return self._db.execute(sql, values).fetchall()

    def change(self, *steps: tuple[str, Any]) -> None:
        """All of it or nothing. A list of tuples does a step for each."""
        with self._guard, self._db:
            for sql, values in steps:
                if isinstance(values, list):
                    self._db.executemany(sql, values)
                else:
                    self._db.execute(sql, values)

    def _one(self, picture: str) -> sqlite3.Row:
        found = self.ask("SELECT * FROM pictures WHERE id = ?", picture)
        if not found:
            raise HTTPException(status_code=404, detail="This picture is not there any more.")
        return found[0]

    def _album(self, album: str) -> None:
        if not self.ask("SELECT 1 FROM albums WHERE id = ?", album):
            raise HTTPException(status_code=404, detail="This album is not there any more.")

    # What is there.

    def pictures(self, album: str | None) -> list[list[Any]]:
        order = " ORDER BY p.taken DESC, p.added DESC, p.id"
        if album == TRASH:
            rows = self.ask(f"SELECT {ROW} FROM pictures p WHERE p.trashed IS NOT NULL{order}")
        elif album == FAVOURITES:
            rows = self.ask(f"SELECT {ROW} FROM pictures p WHERE {TOP} AND p.favourite{order}")
        elif album:
            self._album(album)
            rows = self.ask(f"SELECT {ROW} FROM inside i JOIN pictures p ON p.id = i.picture WHERE i.album = ? AND {TOP_INSIDE}{order}", album)
        else:
            rows = self.ask(f"SELECT {ROW} FROM pictures p WHERE {TOP}{order}")
        return [[r["id"], round(r["width"] / r["height"], 4) if r["height"] else 1, r["taken"], r["video"], r["count"],
                 bool(r["favourite"]), r["version"], r["seconds"]] for r in rows]

    def albums(self) -> list[dict[str, Any]]:
        rows = self.ask(f"""
            SELECT a.id, a.name, (SELECT COUNT(*) FROM inside i JOIN pictures p ON p.id = i.picture
                                  WHERE i.album = a.id AND p.trashed IS NULL) AS count,
                   (SELECT p.id FROM inside i JOIN pictures p ON p.id = i.picture WHERE i.album = a.id AND {TOP_INSIDE}
                    ORDER BY p.taken DESC, p.added DESC, p.id LIMIT 1) AS cover
            FROM albums a ORDER BY a.made DESC, a.id""")
        return [{"id": r["id"], "name": r["name"], "count": r["count"], "cover": r["cover"] or ""} for r in rows]

    def _versions(self, one: sqlite3.Row) -> list[sqlite3.Row]:
        """The one on top first. Without those in the trash, unless it is there itself."""
        if not one["stack"] or one["trashed"] is not None:
            return [one]
        return self.ask("SELECT * FROM pictures WHERE stack = ? AND trashed IS NULL ORDER BY position, id", one["stack"])

    @staticmethod
    def _described(p: sqlite3.Row) -> dict[str, Any]:
        return {"id": p["id"], "name": p["name"], "video": bool(p["video"]), "width": p["width"], "height": p["height"],
                "bytes": p["bytes"], "version": p["version"]}

    def picture(self, picture: str) -> dict[str, Any]:
        p = self._one(picture)
        versions = self._versions(p)
        return {
            **self._described(p), "when": p["taken"], "camera": p["camera"], "about": p["about"], "favourite": bool(p["favourite"]),
            "tags": [t["name"] for t in self.ask("SELECT name FROM tags WHERE picture = ? ORDER BY name", picture)],
            "place": p["place"],
            "albums": [a["name"] for a in self.ask(
                "SELECT a.name FROM albums a JOIN inside i ON i.album = a.id WHERE i.picture = ? ORDER BY a.made DESC, a.id", picture)],
            "stack": [self._described(v) for v in versions] if len(versions) > 1 else [],
        }

    def versions(self, pictures: list[str]) -> list[list[dict[str, Any]]]:
        return [[self._described(v) for v in self._versions(self._one(p))] for p in pictures]

    def there(self, picture: str) -> bool:
        return bool(self.ask("SELECT 1 FROM pictures WHERE id = ? AND trashed IS NULL", picture))

    def texts(self) -> dict[str, str]:
        top, found = {}, {}
        for p in self.ask("SELECT id, stack, name, about, camera, lens, place FROM pictures WHERE trashed IS NULL ORDER BY position, id"):
            shown = top.setdefault(p["stack"], p["id"]) if p["stack"] else p["id"]
            top[p["id"]] = shown
            found.setdefault(shown, []).extend(x for x in (p["name"], p["about"], p["camera"], p["lens"], p["place"]) if x)
        for words in ("SELECT i.picture, a.name FROM inside i JOIN albums a ON a.id = i.album", "SELECT picture, name FROM tags"):
            for row in self.ask(words):
                if row["picture"] in top:
                    found[top[row["picture"]]].append(row["name"])
        return {picture: "\n".join(words) for picture, words in found.items()}

    # Files.

    def _drive(self) -> None:
        if not (self.folder / MARK).exists():
            raise HTTPException(status_code=503, detail="Your pictures are not reachable right now. Try again in a minute.")

    def _file(self, p: sqlite3.Row) -> Path:
        path = self.folder / p["path"]
        if not path.exists():
            self._drive()
            raise HTTPException(status_code=404, detail="The file of this picture is not there any more.")
        return path

    def _preview(self, picture: str) -> Path:
        path = self.data / "previews" / picture[:2] / f"{picture}.webp"
        if not path.exists():
            p = self._one(picture)
            self.make_preview(picture, self._file(p), bool(p["video"]), p["seconds"])
        return path

    def make_preview(self, picture: str, file: Path, video: bool, seconds: int, strict: bool = False) -> None:
        path = self.data / "previews" / picture[:2] / f"{picture}.webp"
        path.parent.mkdir(parents=True, exist_ok=True)
        with self._making:
            new = path.with_suffix(f".{threading.get_ident()}")
            new.write_bytes(shrink(first_look(file, video, seconds), SCREEN, 84, strict=strict))
            os.replace(new, path)

    def screen(self, picture: str) -> tuple[bytes, str]:
        return self._preview(picture).read_bytes(), "image/webp"

    def small(self, picture: str) -> tuple[bytes, str]:
        return shrink(io.BytesIO(self._preview(picture).read_bytes()), SMALL, 80), "image/webp"

    def original(self, picture: str, part: str | None) -> tuple[int, dict[str, str], Iterator[bytes]]:
        p = self._one(picture)
        file = self._file(p)
        size, first, last = p["bytes"], 0, p["bytes"] - 1
        asked = re.fullmatch(r"bytes=(\d*)-(\d*)", (part or "").strip())
        if asked and any(asked.groups()):
            if asked[1]:
                first, last = int(asked[1]), min(int(asked[2] or last), last)
            else:
                first = max(0, size - int(asked[2]))
            if first > last:
                return 416, {"content-range": f"bytes */{size}"}, iter(())
        else:
            asked = None

        def body() -> Iterator[bytes]:
            with file.open("rb") as f:
                f.seek(first)
                left = last - first + 1
                while left and (data := f.read(min(left, 256 * 1024))):
                    left -= len(data)
                    yield data

        told = {"content-type": KINDS.get(Path(p["name"]).suffix.lower(), "application/octet-stream"),
                "content-length": str(last - first + 1), "accept-ranges": "bytes"}
        if asked:
            told["content-range"] = f"bytes {first}-{last}/{size}"
        return 206 if asked else 200, told, body()

    # Every video is played as it is: the player in Harrbor knows them all.
    playback = original

    def store(self, file: Path, name: str, taken: int) -> tuple[str, str, int]:
        """The file in its place on Drive: where, its checksum and size."""
        self._drive()
        name = re.sub(r'[\x00-\x1f/\\:*?"<>|]', "_", name).strip(" .")[-180:] or "picture"
        when = datetime.fromtimestamp(taken, UTC)
        folder = self.folder / f"{when:%Y}" / f"{when:%m}"
        folder.mkdir(parents=True, exist_ok=True)
        stem, end = os.path.splitext(name)
        for n in range(1, 10_000):
            path = folder / (name if n == 1 else f"{stem} ({n}){end}")
            try:
                out = path.open("xb")
                break
            except FileExistsError:
                continue
        check, size = hashlib.sha1(), 0
        try:
            with out, file.open("rb") as f:
                while data := f.read(1024 * 1024):
                    check.update(data)
                    size += len(data)
                    out.write(data)
            if path.stat().st_size != size:
                raise OSError("not all of it was written")
        except BaseException:
            path.unlink(missing_ok=True)
            raise
        return str(path.relative_to(self.folder)), check.hexdigest(), size

    def keep(self, about: dict[str, Any]) -> None:
        """Notes a picture whose file is in its place."""
        self.change((f"INSERT INTO pictures ({', '.join(about)}) VALUES ({', '.join('?' * len(about))})", tuple(about.values())))

    # Changes.

    def add(self, file: Path, name: str, modified: float, like: str | None = None) -> tuple[str, bool]:
        check = hashlib.sha1()
        with file.open("rb") as f:
            while data := f.read(1024 * 1024):
                check.update(data)
        with self._guard:
            known = self.ask("SELECT id, trashed FROM pictures WHERE sha1 = ?", check.hexdigest())
            if known:
                if known[0]["trashed"] is not None:
                    self.restore([known[0]["id"]], [])
                return known[0]["id"], False
        try:
            seen = look_at(file, name)
            if not seen["width"] or not seen["height"]:
                raise ValueError("no size")
        except ValueError:
            raise HTTPException(status_code=415, detail="This kind of file is not a picture or video.")
        local = seen.pop("made_at", None) or datetime.fromtimestamp(modified, UTC)
        local = int(local.astimezone(self.zone).replace(tzinfo=UTC).timestamp())
        taken = self._one(like)["taken"] if like else seen["taken"] or local
        picture = str(uuid.uuid4())
        try:
            self.make_preview(picture, file, bool(seen["video"]), seen["seconds"], strict=True)
        except (OSError, ValueError, pyvips.Error, subprocess.SubprocessError):
            raise HTTPException(status_code=415, detail="This picture or video cannot be read.")
        path, sha1, size = self.store(file, name, taken)
        try:
            self.keep({**seen, "taken": taken, "id": picture, "path": path, "name": name, "sha1": sha1, "bytes": size,
                       "added": time.time(), "version": sha1[:8]})
        except sqlite3.IntegrityError:  # the same file came twice at once
            (self.folder / path).unlink(missing_ok=True)
            return self.ask("SELECT id FROM pictures WHERE sha1 = ?", sha1)[0]["id"], False
        return picture, True

    def _whole(self, pictures: list[str]) -> list[str]:
        return list(dict.fromkeys([*pictures, *(v["id"] for p in pictures for v in self._versions(self._one(p)))]))

    def trash(self, pictures: list[str], whole: bool) -> dict[str, Any]:
        with self._guard:
            going = self._whole(pictures) if whole else [self._one(p)["id"] for p in dict.fromkeys(pictures)]
            now = time.time()
            self.change(("UPDATE pictures SET trashed = ? WHERE id = ? AND trashed IS NULL", [(now, p) for p in going]))
        # They keep their place in the stack, so there is nothing more to take back.
        return {"pictures": going, "stacks": []}

    def restore(self, pictures: list[str], stacks: list[list[str]]) -> None:
        self.change(("UPDATE pictures SET trashed = NULL WHERE id = ?", [(p,) for p in pictures]))

    def delete(self, pictures: list[str]) -> int:
        gone = 0
        for picture in dict.fromkeys(pictures):
            found = self.ask("SELECT path FROM pictures WHERE id = ? AND trashed IS NOT NULL", picture)
            if not found:
                continue
            self._drive()
            (self.folder / found[0]["path"]).unlink(missing_ok=True)
            self.change(("DELETE FROM pictures WHERE id = ?", (picture,)))
            (self.data / "previews" / picture[:2] / f"{picture}.webp").unlink(missing_ok=True)
            gone += 1
        return gone

    def empty_old_trash(self, days: int = 30) -> int:
        old = self.ask("SELECT id FROM pictures WHERE trashed < ?", time.time() - days * 86400)
        return self.delete([p["id"] for p in old])

    def favourite(self, pictures: list[str], on: bool) -> None:
        self.change(("UPDATE pictures SET favourite = ? WHERE id = ?", [(int(on), p) for p in pictures]))

    def add_album(self, name: str, pictures: list[str]) -> str:
        album = str(uuid.uuid4())
        with self._guard:
            inside = [(album, p) for p in self._whole(pictures)]
            self.change(("INSERT INTO albums VALUES (?, ?, ?)", (album, name, time.time())), ("INSERT INTO inside VALUES (?, ?)", inside))
        return album

    def rename_album(self, album: str, name: str) -> None:
        self._album(album)
        self.change(("UPDATE albums SET name = ? WHERE id = ?", (name, album)))

    def delete_album(self, album: str) -> None:
        self._album(album)
        self.change(("DELETE FROM albums WHERE id = ?", (album,)))

    def put_in_album(self, album: str, pictures: list[str], inside: bool) -> None:
        self._album(album)
        sql = "INSERT OR IGNORE INTO inside VALUES (?, ?)" if inside else "DELETE FROM inside WHERE album = ? AND picture = ?"
        with self._guard:
            self.change((sql, [(album, p) for p in self._whole(pictures)]))

    def copy_albums(self, source: str, target: str) -> None:
        self._one(target)
        self.change(("INSERT OR IGNORE INTO inside SELECT album, ? FROM inside WHERE picture = ?", (target, source)))

    def _order(self, stack: str | None, pictures: list[str]) -> None:
        self.change(("UPDATE pictures SET stack = ?, position = ? WHERE id = ?", [(stack, n, p) for n, p in enumerate(pictures)]))

    def stack(self, pictures: list[str], top: str | None = None) -> str:
        with self._guard:
            found = {v["id"]: v for p in pictures for v in self._versions(self._one(p))}
            order = sorted(found, key=lambda p: (p != top, -(found[p]["width"] * found[p]["height"])))
            if len(order) < 2:
                raise HTTPException(status_code=400, detail="A stack needs two pictures.")
            self._order(str(uuid.uuid4()), order)
        return order[0]

    def unstack(self, picture: str, only: bool) -> None:
        with self._guard:
            versions = [v["id"] for v in self._versions(self._one(picture))]
            self._order(None, [picture] if only and len(versions) > 2 else versions)

    def put_on_top(self, picture: str) -> None:
        with self._guard:
            one = self._one(picture)
            if one["stack"]:
                self._order(one["stack"], [picture, *(v["id"] for v in self._versions(one) if v["id"] != picture)])
