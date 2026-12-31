"""Pictures for Harrbor's Photos.

The app only knows pictures, albums and stacks. Where they are kept is up to one
class with the methods of `Library`: own_library.py.
"""

from __future__ import annotations

import gzip
import hashlib
import io
import json
import os
import shutil
import threading
import time
import uuid
import zipfile
from collections.abc import Callable, Iterator
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Protocol

import httpx
import pyvips
from fastapi import APIRouter, Depends, Header, HTTPException, Request, Response
from fastapi.responses import FileResponse, StreamingResponse
from PIL import Image, ImageOps
from pydantic import BaseModel, Field

Image.MAX_IMAGE_PIXELS = None  # his own pictures, of 100 megapixels

ID = r"^[0-9a-f-]{36}$"
KEEP = {"Cache-Control": "private, max-age=31536000, immutable"}
# The longest edge of what is made here. The rest comes from the library.
TILE, LARGE, PART = 640, 4096, 1024
PIECE = 16 * 1024 * 1024
VIDEOS = {".mp4", ".mov", ".mkv", ".webm", ".avi", ".m4v", ".3gp", ".mts", ".m2ts", ".wmv", ".flv", ".mpg", ".mpeg"}


class Library(Protocol):
    def pictures(self, album: str | None) -> list[list[Any]]:
        """Newest first: id, width / height, when (local time as seconds), kind
        (0 picture, 1 video), how many in its stack, favourite, version, and how
        many seconds a video is long."""

    def albums(self) -> list[dict[str, Any]]:
        """id, name, count, cover, cover_version."""

    def picture(self, picture: str) -> dict[str, Any]:
        """name, width, height, bytes, when, camera, albums, video, and `stack`:
        its pictures, the one on top first, each id, name, width, height, bytes."""

    def small(self, picture: str) -> tuple[bytes, str]: ...

    def screen(self, picture: str) -> tuple[bytes, str]: ...

    def original(self, picture: str, part: str | None) -> tuple[int, dict[str, str], Iterator[bytes]]: ...

    def playback(self, video: str, part: str | None) -> tuple[int, dict[str, str], Iterator[bytes]]:
        """A video as every device can play it, where that is another file."""

    def texts(self) -> dict[str, str]:
        """What can be searched for, by the picture that is shown: names of all
        versions, albums, tags, camera, place and description."""

    def versions(self, pictures: list[str]) -> list[list[dict[str, Any]]]:
        """For each, all versions as in `stack` of `picture`, or only itself."""

    def there(self, picture: str) -> bool:
        """Whether it exists and is not in the trash."""

    # Changes. With `whole`, a picture stands for all of its versions.

    def trash(self, pictures: list[str], whole: bool) -> dict[str, Any]:
        """Can be taken back: what it answers is for `restore`."""

    def add(self, file: Path, name: str, modified: float, like: str | None = None) -> tuple[str, bool]:
        """A new file: its id, and whether it was not there before. `like`: with
        the date of this one."""

    def restore(self, pictures: list[str], stacks: list[list[str]]) -> None: ...

    def delete(self, pictures: list[str]) -> int:
        """For good, and only what is in the trash. How many."""

    def favourite(self, pictures: list[str], on: bool) -> None: ...

    def add_album(self, name: str, pictures: list[str]) -> str: ...

    def rename_album(self, album: str, name: str) -> None: ...

    def delete_album(self, album: str) -> None: ...

    def put_in_album(self, album: str, pictures: list[str], inside: bool) -> None: ...

    def copy_albums(self, source: str, target: str) -> None:
        """`target` into every album `source` is in."""

    def stack(self, pictures: list[str], top: str | None = None) -> str:
        """Makes one of them, `top` or else the largest on top. The one on top."""

    def unstack(self, picture: str, only: bool) -> None:
        """All of its stack, or only this one."""

    def put_on_top(self, picture: str) -> None: ...


# Instead of an album.
FAVOURITES, TRASH = "favourites", "trash"
# What Automation can do.
MODES = {"upscale_reduce": "Upscale and reduce size", "upscale": "Upscale", "reduce": "Reduce size"}


@dataclass(frozen=True)
class PhotosConfig:
    require_auth: Callable[..., Any]
    library: Library
    cache_dir: Path
    cache_bytes: int = 3 * 1024**3
    ahead_every: float = 0
    """Seconds between looks for new pictures, to have their tiles ready."""
    worker: Any = None
    """Does what Automation is asked for, see worker.py."""


def shrink(source: io.BytesIO, edge: int, quality: int, kind: str = "WEBP", strict: bool = False) -> bytes:
    """`strict`: not when the end is missing. libvips reads a picture of 100 megapixels already smaller, or line by
    line, where Pillow needs 2 GB for it. Pillow is for what libvips lacks."""
    try:
        if strict:  # all of it is read, so a missing end is noticed
            small = pyvips.Image.new_from_buffer(source.getvalue(), "", access="sequential", fail_on="truncated")
            small = small.thumbnail_image(edge, height=edge, size="down", no_rotate=True).copy_memory().autorot()
        else:
            small = pyvips.Image.thumbnail_buffer(source.getvalue(), edge, height=edge, size="down")
        if kind == "JPEG":
            return small.jpegsave_buffer(Q=quality, keep="icc")
        return small.webpsave_buffer(Q=quality, effort=2, keep="icc")
    except pyvips.Error:
        source.seek(0)
    with Image.open(source) as image:
        # JPEG and WebP: reads only as much as is needed.
        image.draft("RGB", (edge, edge))
        icc = image.info.get("icc_profile")
        image = ImageOps.exif_transpose(image)
        if image.mode not in ("RGB", "RGBA"):
            image = image.convert("RGBA" if "transparency" in image.info or image.mode in ("LA", "PA") else "RGB")
        image.thumbnail((edge, edge), Image.Resampling.LANCZOS, reducing_gap=2.0)
        out = io.BytesIO()
        if kind == "JPEG":
            image.convert("RGB").save(out, "JPEG", quality=quality, icc_profile=icc)
        else:
            image.save(out, "WEBP", quality=quality, method=2, icc_profile=icc)
        return out.getvalue()


def cut(source: io.BytesIO, path: Path) -> None:
    """All of a picture in squares of [PART] pixels, in one file."""
    image = pyvips.Image.new_from_buffer(source.getvalue(), "", access="sequential").autorot()
    if image.hasalpha():
        image = image.flatten()
    image.dzsave(str(path), basename="part", container="zip", depth="one", tile_size=PART, overlap=0, suffix=".jpg[Q=90]")


class Made:
    """What is made here, kept until there is too much."""

    def __init__(self, folder: Path, limit: int) -> None:
        self.folder, self.limit = folder, limit
        self._one = {kind: threading.Semaphore(3 if kind == TILE else 1) for kind in (TILE, LARGE, "jpeg", "parts")}
        self._writes = 0

    def path(self, name: str, kind: int | str) -> Path:
        end = {"jpeg": "jpg", "parts": "zip"}.get(str(kind), "webp")
        return self.folder / str(kind) / f"{name}.{end}"

    def get(self, name: str, kind: int | str, make: Callable[[Path], None]) -> Path:
        path = self.path(name, kind)
        if self._used(path):
            return path
        with self._one[kind]:
            if self._used(path):
                return path
            path.parent.mkdir(parents=True, exist_ok=True)
            temp = path.with_name(f"{threading.get_ident()}-{path.name}")
            try:
                make(temp)
                os.replace(temp, path)
            finally:
                temp.unlink(missing_ok=True)
            self._writes += 1
            if self._writes % 50 == 0:
                self.trim()
            return path

    def has(self, name: str, kind: int | str) -> bool:
        return self.path(name, kind).exists()

    @staticmethod
    def _used(path: Path) -> bool:
        try:
            os.utime(path)
            return True
        except OSError:
            return False

    def trim(self) -> None:
        files = sorted(((f, f.stat()) for f in self.folder.rglob("*.*")), key=lambda x: x[1].st_mtime)
        total = sum(s.st_size for _, s in files)
        for file, stat in files:
            if total <= self.limit:
                break
            file.unlink(missing_ok=True)
            total -= stat.st_size


class Pictures(BaseModel):
    pictures: list[str] = Field(default_factory=list, max_length=5000)
    whole: bool = True
    on: bool = True
    stacks: list[list[str]] = Field(default_factory=list)
    name: str = Field(default="", max_length=200)
    mode: str = ""
    album: str = ""
    drop_original: bool = False


class Upload(BaseModel):
    name: str = Field(min_length=1, max_length=250)
    size: int = Field(gt=0, le=20 * 1024**3)
    modified: float = Field(gt=0)


def create_photos_router(config: PhotosConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1/library", dependencies=[Depends(config.require_auth)])
    library, made = config.library, Made(config.cache_dir, config.cache_bytes)
    known: dict[str, tuple[float, str, bytes]] = {}

    def packed(name: str, ask: Callable[[], Any], seen: str | None) -> Response:
        """The whole list each time, but only when it is another one."""
        found = known.get(name)
        if not found or time.monotonic() - found[0] > 5:
            raw = json.dumps(ask(), separators=(",", ":"), ensure_ascii=False).encode()
            found = (time.monotonic(), f'"{hashlib.sha1(raw).hexdigest()[:16]}"', gzip.compress(raw, 5))
            if len(known) > 50:
                known.clear()
            known[name] = found
        # Cloudflare marks a tag of something packed as weak.
        if seen and seen.removeprefix("W/") == found[1]:
            return Response(status_code=304, headers={"ETag": found[1]})
        return Response(found[2], media_type="application/json", headers={
            "ETag": found[1], "Content-Encoding": "gzip", "Cache-Control": "private, no-cache, no-transform"})

    def tile(picture: str, version: str) -> Path:
        return made.get(f"{picture}-{version}", TILE, lambda to: to.write_bytes(
            shrink(io.BytesIO(library.screen(picture)[0]), TILE, 80)) and None)

    def whole(picture: str) -> io.BytesIO:
        all_of_it = io.BytesIO()
        for part in library.original(picture, None)[2]:
            all_of_it.write(part)
        return all_of_it

    def large(picture: str, version: str, kind: str = "WEBP") -> Path:
        where = LARGE if kind == "WEBP" else "jpeg"
        return made.get(f"{picture}-{version}", where, lambda to: to.write_bytes(
            shrink(whole(picture), LARGE, 88 if kind == "WEBP" else 92, kind)) and None)

    def ahead() -> None:
        time.sleep(20)
        while True:
            try:
                pictures = library.pictures(None)
                # First what the grid shows, then what looking closely needs.
                for edge, make in ((TILE, tile), (LARGE, large)):
                    for picture, _, _, video, _, _, version, _ in pictures:
                        if video and edge == LARGE:
                            continue
                        if not made.has(f"{picture}-{version}", edge):
                            try:
                                make(picture, version)
                            except (HTTPException, OSError, ValueError):
                                pass  # no preview yet, or RAW
                            time.sleep(0.1 if edge == TILE else 2)  # others first
            except (HTTPException, httpx.HTTPError, OSError):
                pass  # restarting, or not connected
            time.sleep(config.ahead_every)

    if config.ahead_every:
        threading.Thread(target=ahead, name="photos-ahead", daemon=True).start()

    def checked(picture: str) -> str:
        if len(picture) != 36 or set(picture) - set("0123456789abcdef-"):
            raise HTTPException(status_code=404, detail="There is no such picture.")
        return picture

    @router.get("/pictures")
    def pictures(album: str = "", if_none_match: str | None = Header(default=None)) -> Response:
        which = album if album in (FAVOURITES, TRASH) else checked(album) if album else None
        return packed(f"pictures {album}", lambda: {"pictures": library.pictures(which)}, if_none_match)

    @router.get("/albums")
    def albums(if_none_match: str | None = Header(default=None)) -> Response:
        return packed("albums", lambda: {"albums": library.albums()}, if_none_match)

    texts: dict[str, Any] = {"at": 0.0}

    @router.get("/search")
    def search(q: str, if_none_match: str | None = Header(default=None)) -> Response:
        """Pictures with every word in their names, albums, dates and so on."""
        words = q.lower().split()[:12]

        def found() -> dict[str, Any]:
            if time.monotonic() - texts["at"] > 60 or "all" not in texts:
                texts.update(all={i: t.lower() for i, t in library.texts().items()}, at=time.monotonic())
            rows = []
            for row in library.pictures(None) if words else []:
                day = datetime.fromtimestamp(row[2], UTC)
                about = f"{texts['all'].get(row[0], '')}\n{day:%A %-d %B %Y %b %Y-%m-%d}\n{'video' if row[3] else 'picture'}".lower()
                if all(w in about for w in words):
                    rows.append(row)
            return {"pictures": rows}

        return packed(f"search {' '.join(words)}", found, if_none_match)

    # New files, in pieces: a large one goes on where it stopped, and no piece is
    # too large for Cloudflare.

    def waiting(upload: str) -> tuple[Path, dict[str, Any]]:
        file = config.cache_dir / "uploads" / checked(upload)
        try:
            return file, json.loads(file.with_name(f"{upload}-about").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            raise HTTPException(status_code=404, detail="This upload is not known any more. Start it again.")

    @router.post("/uploads", status_code=201)
    def start(asked: Upload) -> dict[str, Any]:
        folder = config.cache_dir / "uploads"
        folder.mkdir(parents=True, exist_ok=True)
        for old in folder.iterdir():
            if time.time() - old.stat().st_mtime > 2 * 86400:
                old.unlink(missing_ok=True)
        if shutil.disk_usage(folder).free < asked.size + 5 * 1024**3:
            raise HTTPException(status_code=507, detail="There is not enough room on the server for this file.")
        upload = str(uuid.uuid4())
        (folder / upload).touch()
        (folder / f"{upload}-about").write_text(asked.model_dump_json(), encoding="utf-8")
        return {"id": upload, "piece": PIECE}

    @router.get("/uploads/{upload}")
    def at(upload: str) -> dict[str, int]:
        return {"at": waiting(upload)[0].stat().st_size}

    @router.put("/uploads/{upload}")
    async def piece(upload: str, offset: int, request: Request) -> dict[str, int]:
        file, about = waiting(upload)
        if offset != file.stat().st_size:
            raise HTTPException(status_code=409, detail="Another piece is expected.")
        with file.open("ab") as f:
            try:
                async for part in request.stream():
                    if f.tell() + len(part) > about["size"]:
                        raise HTTPException(status_code=413, detail="This is more than the file was said to have.")
                    f.write(part)
            except BaseException:
                f.truncate(offset)
                raise
        return {"at": file.stat().st_size}

    @router.post("/uploads/{upload}/done")
    def done(upload: str, asked: Pictures) -> dict[str, Any]:
        file, about = waiting(upload)
        if file.stat().st_size != about["size"]:
            raise HTTPException(status_code=409, detail="The file is not complete.")
        if asked.mode and asked.mode not in MODES:
            raise HTTPException(status_code=400, detail="Automation does not know this choice.")
        album = next((a for a in library.albums() if a["id"] == asked.album), None)
        name = "".join(c for c in about["name"] if c.isprintable() and c not in "/\\")
        try:
            picture, new = library.add(file, name, about["modified"])
        except HTTPException as error:
            if error.status_code == 404:
                raise HTTPException(status_code=415, detail="This kind of file is not a picture or video.")
            raise
        file.unlink(missing_ok=True)
        file.with_name(f"{upload}-about").unlink(missing_ok=True)
        if album:
            library.put_in_album(album["id"], [picture], True)
        if asked.mode and Path(name).suffix.lower() not in VIDEOS:
            order([picture], asked.mode, album, None, asked.drop_original)
        texts.pop("all", None)
        return after({"picture": picture, "new": new})

    @router.get("/pictures/{picture}")
    def one(picture: str) -> dict[str, Any]:
        about = library.picture(checked(picture))
        try:
            about["work"] = config.worker.state(picture).capitalize() if config.worker else ""
        except HTTPException:
            about["work"] = ""
        return about

    @router.get("/pictures/{picture}/{size}")
    def image(picture: str, size: str, v: str = "") -> Response:
        """`v` is the version of the picture, so a changed one is another address."""
        checked(picture)
        version = "".join(c for c in v if c.isalnum())[:16]
        if size in ("small", "screen"):
            data, kind = getattr(library, size)(picture)
            return Response(data, media_type=kind, headers=KEEP)
        if size == "tile":
            path = tile(picture, version)
        elif size == "large":
            try:
                path = large(picture, version)
            except (OSError, ValueError):
                # A kind that cannot be read here, such as RAW: the library's own.
                data, kind = library.screen(picture)
                return Response(data, media_type=kind, headers=KEEP)
        else:
            raise HTTPException(status_code=404, detail="There is no such size.")
        return FileResponse(path, media_type="image/webp", headers=KEEP)

    @router.get("/pictures/{picture}/part/{column}/{row}")
    def part(picture: str, column: int, row: int, v: str = "") -> Response:
        """One square of the whole picture, for looking at every pixel."""
        version = "".join(c for c in v if c.isalnum())[:16]
        try:
            path = made.get(f"{checked(picture)}-{version}", "parts", lambda to: cut(whole(picture), to))
            with zipfile.ZipFile(path) as parts:
                name = next(n for n in parts.namelist() if n.endswith(f"/0/{column}_{row}.jpg"))
                return Response(parts.read(name), media_type="image/jpeg", headers=KEEP)
        except (pyvips.Error, StopIteration):
            raise HTTPException(status_code=404, detail="There is no such part.")

    @router.get("/pictures/{picture}/file/jpeg")
    def jpeg(picture: str, v: str = "") -> FileResponse:
        try:
            path = large(checked(picture), "".join(c for c in v if c.isalnum())[:16], "JPEG")
        except (OSError, ValueError):
            raise HTTPException(status_code=422, detail="This kind of picture cannot be made into a JPEG.")
        return FileResponse(path, media_type="image/jpeg")

    @router.get("/pictures/{picture}/file/playback")
    def playback(picture: str, range: str | None = Header(default=None)) -> StreamingResponse:
        status, told, body = library.playback(checked(picture), range)
        return StreamingResponse(body, status_code=status, headers={**told, "Cache-Control": "private, no-transform"})

    @router.get("/pictures/{picture}/file/original")
    def original(picture: str, range: str | None = Header(default=None)) -> StreamingResponse:
        status, told, body = library.original(checked(picture), range)
        return StreamingResponse(body, status_code=status, headers={**told, "Cache-Control": "private, no-transform"})

    # Changes. Every list is asked for again afterwards.

    def these(asked: Pictures) -> list[str]:
        if not asked.pictures:
            raise HTTPException(status_code=400, detail="No pictures were chosen.")
        return [checked(p) for p in asked.pictures]

    def named(asked: Pictures) -> str:
        if not asked.name.strip():
            raise HTTPException(status_code=400, detail="Give the album a name.")
        return asked.name.strip()

    def after(answer: Any = None) -> dict[str, Any]:
        known.clear()
        return answer if isinstance(answer, dict) else {"done": True}

    @router.post("/trash")
    def trash(asked: Pictures) -> dict[str, Any]:
        return after(library.trash(these(asked), asked.whole))

    @router.post("/restore")
    def restore(asked: Pictures) -> dict[str, Any]:
        return after(library.restore(these(asked), [[checked(p) for p in s] for s in asked.stacks]))

    @router.post("/delete")
    def delete(asked: Pictures) -> dict[str, Any]:
        return after({"deleted": library.delete(these(asked))})

    @router.post("/favourite")
    def favourite(asked: Pictures) -> dict[str, Any]:
        return after(library.favourite(these(asked), asked.on))

    @router.post("/albums")
    def add_album(asked: Pictures) -> dict[str, Any]:
        return after({"id": library.add_album(named(asked), [checked(p) for p in asked.pictures])})

    @router.put("/albums/{album}")
    def rename_album(album: str, asked: Pictures) -> dict[str, Any]:
        return after(library.rename_album(checked(album), named(asked)))

    @router.delete("/albums/{album}")
    def delete_album(album: str) -> dict[str, Any]:
        return after(library.delete_album(checked(album)))

    @router.post("/albums/{album}/pictures")
    def put_in_album(album: str, asked: Pictures) -> dict[str, Any]:
        return after(library.put_in_album(checked(album), these(asked), asked.on))

    @router.post("/stacks")
    def stack(asked: Pictures) -> dict[str, Any]:
        return after({"top": library.stack(these(asked))})

    @router.post("/pictures/{picture}/unstack")
    def unstack(picture: str, asked: Pictures) -> dict[str, Any]:
        return after(library.unstack(checked(picture), not asked.whole))

    @router.post("/pictures/{picture}/top")
    def top(picture: str) -> dict[str, Any]:
        return after(library.put_on_top(checked(picture)))

    def order(pictures: list[str], mode: str, album: dict[str, Any] | None, largest: bool | None, drop: bool) -> None:
        """Of a stack the largest or the smallest version; None: exactly these."""
        chosen = []
        for picture, versions in zip(pictures, library.versions(pictures)):
            if largest is None:
                chosen.append(next(v for v in versions if v["id"] == picture))
            else:
                chosen.append((max if largest else min)(versions, key=lambda v: v["width"] * v["height"] or (0 if largest else 1 << 60)))
        config.worker.order([{"id": v["id"], "name": v["name"]} for v in chosen if not v["video"]], mode,
                            {"id": album["id"], "name": album["name"]} if album else None, drop)

    @router.get("/work")
    def work() -> dict[str, Any]:
        return {"choices": [{"id": i, "label": label} for i, label in MODES.items()]}

    @router.post("/work")
    def send(asked: Pictures) -> dict[str, Any]:
        if asked.mode not in MODES:
            raise HTTPException(status_code=400, detail="Automation does not know this choice.")
        name, album = asked.name.strip(), None
        if name:
            album = next((a for a in library.albums() if a["name"].casefold() == name.casefold()), None)
            album = album or {"id": library.add_album(name, []), "name": name}
        # Of a stack: enlarging starts with the original, making smaller with the large one.
        order(these(asked), asked.mode, album, (asked.mode == "reduce") if asked.whole else None, asked.drop_original)
        return after()

    return router
